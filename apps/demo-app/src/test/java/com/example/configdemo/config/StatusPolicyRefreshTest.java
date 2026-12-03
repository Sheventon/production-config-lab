package com.example.configdemo.config;

import java.time.Duration;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.cloud.context.scope.refresh.RefreshScope;
import org.springframework.cloud.context.scope.refresh.RefreshScopeRefreshedEvent;
import org.springframework.cloud.context.environment.EnvironmentChangeEvent;
import org.springframework.cloud.context.refresh.ContextRefresher;
import org.springframework.cloud.autoconfigure.RefreshAutoConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Import;
import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.MapPropertySource;
import org.springframework.test.util.AopTestUtils;

import static org.assertj.core.api.Assertions.assertThat;

class StatusPolicyRefreshTest {

    private static final String REMOTE = "configserver:http://gitea/config-demo.git/production-config-demo-prod.yml";
    private static final String PREFIX = "demo.status-policy.";
    private static final String SHA1 = "1".repeat(40);
    private static final String SHA2 = "2".repeat(40);
    private static final String SHA3 = "3".repeat(40);

    @Test
    @DisplayName("RefreshScope invalidates the target before applying one complete snapshot")
    void appliesAfterInvalidationAndIgnoresDuplicate() {
        contextRunner().run(context -> {
            var scope = context.getBean(RefreshScope.class);
            var proxy = context.getBean(StatusPolicyCandidate.class);
            var oldTarget = AopTestUtils.getTargetObject(proxy);
            var policy = context.getBean(EffectiveStatusPolicy.class);
            var inFlight = policy.snapshot();

            putRemote(context.getEnvironment(), 2, "1s", 1, SHA2);
            assertThat(policy.snapshot()).isSameAs(inFlight);
            scope.refreshAll();

            assertThat(context.getBean(StatusPolicyCandidate.class)).isSameAs(proxy);
            assertThat((Object) AopTestUtils.getTargetObject(proxy)).isNotSameAs(oldTarget);
            assertThat(inFlight.readTimeout()).isEqualTo(Duration.ofSeconds(4));
            assertThat(policy.snapshot().readTimeout()).isEqualTo(Duration.ofSeconds(1));
            assertThat(policy.snapshot().maxAttempts()).isEqualTo(1);
            assertThat(policy.state().receivedGitSha()).isEqualTo(SHA2);
            assertThat(policy.state().effectiveGitSha()).isEqualTo(SHA2);
            assertThat(policy.state().generation()).isEqualTo(1);
            var applied = policy.state();

            scope.refreshAll();
            assertThat(policy.state().generation()).isEqualTo(1);
            assertThat(policy.state().lastApplied()).isEqualTo(applied.lastApplied());
            assertThat(policy.state().appliedUpdates()).isEqualTo(1);
            assertThat(policy.state().duplicates()).isEqualTo(1);
        });
    }

    @Test
    @DisplayName("Malformed, partial and stale candidates preserve the last known good state until correction")
    void retainsLastKnownGood() {
        contextRunner().run(context -> {
            var policy = context.getBean(EffectiveStatusPolicy.class);
            var scope = context.getBean(RefreshScope.class);
            var environment = context.getEnvironment();
            var initial = policy.state();

            putRemote(environment, 2, "-1s", 1, SHA2);
            scope.refreshAll();
            assertThat(policy.state().lastError()).isEqualTo("INVALID_POLICY");
            assertThat(policy.state().receivedRevision()).isEqualTo(2);
            assertThat(policy.state().receivedGitSha()).isEqualTo(SHA2);
            assertThat(policy.state().effectiveGitSha()).isEqualTo(SHA1);
            assertThat(policy.state().snapshot()).isSameAs(initial.snapshot());

            putRemote(environment, 3, "1s", 1, SHA3);
            var incomplete = properties(3, "1s", 1);
            incomplete.remove(PREFIX + "retry-backoff");
            environment.getPropertySources().replace(REMOTE, new MapPropertySource(REMOTE, incomplete));
            environment.getPropertySources().addLast(new MapPropertySource("local-values",
                    Map.of(PREFIX + "retry-backoff", "100ms")));
            scope.refreshAll();
            assertThat(policy.state().lastError()).isEqualTo("INCOMPLETE_POLICY");
            assertThat(policy.state().generation()).isZero();
            assertThat(policy.state().lastApplied()).isEqualTo(initial.lastApplied());

            putRemote(environment, 3, "1s", 1, SHA3);
            scope.refreshAll();
            assertThat(policy.state().snapshot().revision()).isEqualTo(3);
            assertThat(policy.state().lastError()).isNull();
            assertThat(policy.state().generation()).isEqualTo(1);
            assertThat(policy.state().rejectedUpdates()).isEqualTo(2);

            putRemote(environment, 2, "4s", 2, SHA2);
            scope.refreshAll();
            assertThat(policy.state().snapshot().revision()).isEqualTo(3);
            assertThat(policy.state().lastError()).isEqualTo("STALE_REVISION");
        });
    }

    @Test
    @DisplayName("Prod fails startup when a higher priority source overrides status policy")
    void rejectsUnexpectedPrecedence() {
        contextRunner().withPropertyValues(PREFIX + "read-timeout=2s")
                .run(context -> assertThat(context).hasFailed()
                        .getFailure().hasRootCauseMessage("Required status policy rejected: UNEXPECTED_OVERRIDE"));
    }

    @Test
    @DisplayName("Конкурентные повторные apply публикуют одну generation и сохраняют целый immutable snapshot")
    void serializesConcurrentApply() {
        contextRunner().run(context -> {
            var policy = context.getBean(EffectiveStatusPolicy.class);
            var old = policy.snapshot();
            putRemote(context.getEnvironment(), 2, "1s", 1, SHA2);
            context.getBean(RefreshScope.class).refreshAll();
            try (var executor = Executors.newFixedThreadPool(8)) {
                var futures = new java.util.ArrayList<java.util.concurrent.Future<?>>();
                for (int index = 0; index < 32; index++) {
                    futures.add(executor.submit(policy::applyRefresh));
                }
                for (var future : futures) {
                    future.get(5, TimeUnit.SECONDS);
                }
            }
            assertThat(policy.state().generation()).isEqualTo(1);
            assertThat(policy.state().duplicates()).isEqualTo(32);
            assertThat(policy.snapshot().revision()).isEqualTo(2);
            assertThat(policy.snapshot().maxAttempts()).isEqualTo(1);
            assertThat(old.revision()).isEqualTo(1);
            assertThat(old.maxAttempts()).isEqualTo(2);
        });
    }

    @Test
    @DisplayName("Повтор semantic revision с другим содержимым отклоняется и сохраняет LKG")
    void rejectsReusedRevision() {
        contextRunner().run(context -> {
            var policy = context.getBean(EffectiveStatusPolicy.class);
            var old = policy.snapshot();
            putRemote(context.getEnvironment(), 1, "1s", 1, SHA2);
            context.getBean(RefreshScope.class).refreshAll();
            assertThat(policy.snapshot()).isSameAs(old);
            assertThat(policy.state().lastError()).isEqualTo("REVISION_REUSED");
            assertThat(policy.state().receivedGitSha()).isEqualTo(SHA2);
            assertThat(policy.state().effectiveGitSha()).isEqualTo(SHA1);
        });
    }

    @Test
    @DisplayName("Штатный ContextRefresher публикует EnvironmentChangeEvent перед инвалидацией scope и применением новой policy")
    void verifiesRealRefreshEventOrder() {
        contextRunner().run(context -> {
            var policy = context.getBean(EffectiveStatusPolicy.class);
            var sequence = new java.util.ArrayList<String>();
            var source = context.getSourceApplicationContext();
            source.addApplicationListener(event -> {
                if (event instanceof EnvironmentChangeEvent) {
                    sequence.add("environment");
                    assertThat(policy.snapshot().revision()).isEqualTo(1);
                }
                if (event instanceof RefreshScopeRefreshedEvent) {
                    sequence.add("scope");
                }
            });
            var refresher = new ContextRefresher(source, context.getBean(RefreshScope.class),
                    new RefreshAutoConfiguration.RefreshProperties()) {
                @Override
                protected void updateEnvironment() {
                    putRemote(source.getEnvironment(), 2, "1s", 1, SHA2);
                }
            };
            refresher.refresh();
            assertThat(sequence).containsExactly("environment", "scope");
            assertThat(policy.snapshot().revision()).isEqualTo(2);
            assertThat(policy.snapshot().maxAttempts()).isEqualTo(1);
        });
    }

    private ApplicationContextRunner contextRunner() {
        return new ApplicationContextRunner().withUserConfiguration(BusinessPolicyContext.class)
                .withInitializer(context -> {
                    context.getEnvironment().setActiveProfiles("prod");
                    putRemote(context.getEnvironment(), 1, "4s", 2, SHA1);
                });
    }

    private static void putRemote(ConfigurableEnvironment environment, long rev, String timeout, int attempts, String sha) {
        var sources = environment.getPropertySources();
        var remote = new MapPropertySource(REMOTE, properties(rev, timeout, attempts));
        var version = new MapPropertySource("configClient", Map.of("config.client.version", sha));
        if (sources.contains(REMOTE)) {
            sources.replace(REMOTE, remote);
            sources.replace("configClient", version);
        } else {
            sources.addLast(remote);
            sources.addLast(version);
        }
    }

    private static HashMap<String, Object> properties(long rev, String timeout, int attempts) {
        return new HashMap<>(Map.of(PREFIX + "revision", rev, PREFIX + "connect-timeout", "500ms",
                PREFIX + "read-timeout", timeout, PREFIX + "max-attempts", attempts, PREFIX + "retry-backoff", "100ms"));
    }

    @Configuration(proxyBeanMethods = false)
    @Import({EffectiveStatusPolicy.class, StatusPolicyCandidate.class})
    static class BusinessPolicyContext {
        @Bean
        static RefreshScope refreshScope() {
            return new RefreshScope();
        }
    }
}
