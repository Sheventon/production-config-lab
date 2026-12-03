package com.example.configdemo.config;

import java.time.Duration;
import java.util.Map;

import org.springframework.boot.context.properties.bind.Bindable;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.cloud.config.client.ConfigClientProperties;
import org.springframework.core.env.MapPropertySource;
import org.springframework.core.env.StandardEnvironment;
import org.springframework.core.env.SystemEnvironmentPropertySource;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.cloud.context.scope.refresh.RefreshScope;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Import;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;

class PolicyTest {

    @Test
    @DisplayName("GitOps startup env overrides the Config Client YAML read timeout through actual Spring binding")
    void bindsGitHubStartupTimeoutFromEnvironment() {
        var environment = new StandardEnvironment();
        environment.getPropertySources().addLast(new MapPropertySource("client-yaml",
                Map.of("spring.cloud.config.request-read-timeout", "5000")));
        environment.getPropertySources().addFirst(new SystemEnvironmentPropertySource(
                "prod-startup", Map.of("SPRING_CLOUD_CONFIG_REQUEST_READ_TIMEOUT", "15000")));
        var properties = new ConfigClientProperties(environment);
        Binder.get(environment).bind("spring.cloud.config",
                Bindable.ofInstance(properties));
        assertThat(properties.getRequestReadTimeout()).isEqualTo(15000);
    }


    @Test
    @DisplayName("Spring связывает полные настройки с типизированными snapshot")
    void bindsLocalPolicy() {
        contextRunner().run(context -> {
            assertThat(context).hasNotFailed();
            assertThat(context.getBean(EffectiveStatusPolicy.class).snapshot().readTimeout()).isEqualTo(Duration.ofSeconds(4));
            assertThat(context.getBean(ReportPolicy.class).maxPageSize()).isEqualTo(500);
        });
    }

    @Test
    @DisplayName("Spring отклоняет недопустимый timeout при первоначальной загрузке")
    void rejectsInvalidStartupPolicy() {
        contextRunner().withPropertyValues("demo.status-policy.read-timeout=-1s")
                .run(context -> assertThat(context).hasFailed());
    }

    @Test
    @DisplayName("Политика отклоняет слишком длинную серию попыток даже в допустимых индивидуальных пределах")
    void rejectsOverBudget() {
        assertThatIllegalArgumentException().isThrownBy(() -> new StatusPolicy(1,
                Duration.ofMillis(500), Duration.ofSeconds(4), 3, Duration.ofMillis(100)));
    }

    @ParameterizedTest
    @ValueSource(ints = {0, 1001})
    @DisplayName("Snapshot отчётов ограничивает max-page-size диапазоном 1–1000")
    void rejectsInvalidPageSize(int pageSize) {
        assertThatIllegalArgumentException().isThrownBy(() -> new ReportPolicy(1, pageSize));
    }

    private ApplicationContextRunner contextRunner() {
        return new ApplicationContextRunner().withUserConfiguration(PolicyConfiguration.class)
                .withPropertyValues("demo.status-policy.revision=1", "demo.status-policy.connect-timeout=500ms",
                        "demo.status-policy.read-timeout=4s", "demo.status-policy.max-attempts=2",
                        "demo.status-policy.retry-backoff=100ms", "demo.report.revision=1",
                        "demo.report.max-page-size=500");
    }

    @Configuration(proxyBeanMethods = false)
    @EnableConfigurationProperties(ReportPolicy.class)
    @Import({StatusPolicyCandidate.class, EffectiveStatusPolicy.class})
    static class PolicyConfiguration {
        @Bean
        static RefreshScope refreshScope() {
            return new RefreshScope();
        }
    }
}
