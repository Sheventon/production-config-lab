package com.example.configdemo.config;

import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import com.example.configdemo.flags.FeatureFlagCache;
import com.example.configdemo.flags.FeatureFlagService;
import com.example.configdemo.report.ReportGenerationJob;
import com.example.configdemo.report.ReportService;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.cloud.context.scope.refresh.RefreshScope;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.concurrent.ThreadPoolTaskScheduler;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

class SchedulingIsolationTest {
    @Test
    @DisplayName("Отдельный flag scheduler продолжает poll во время занятого batch, RefreshScope сохраняет оба scheduler и cache")
    void flagPollCannotBeStarvedByBatch() {
        var admitted = new CountDownLatch(1);
        var finish = new CountDownLatch(1);
        var polls = new AtomicInteger();
        var source = mock(FeatureFlagService.class);
        var reports = mock(ReportService.class);
        when(source.get()).thenAnswer(call -> {
            polls.incrementAndGet();
            return new FeatureFlagService.Flag(FeatureFlagService.NAME, true, 1, Instant.EPOCH);
        });
        when(reports.generateNextBatch()).thenAnswer(call -> {
            admitted.countDown();
            finish.await(5, TimeUnit.SECONDS);
            return 1;
        });
        new ApplicationContextRunner()
                .withInitializer(context -> context.getBeanFactory().setConversionService(
                        new org.springframework.boot.convert.ApplicationConversionService()))
                .withUserConfiguration(JobSchedulingConfiguration.class, TestBeans.class)
                .withBean(FeatureFlagService.class, () -> source)
                .withBean(ReportService.class, () -> reports)
                .withPropertyValues("demo.flags.poll-interval=1s", "demo.jobs.interval=100ms")
                .run(context -> {
                    try {
                        assertThat(context).hasNotFailed();
                        assertThat(admitted.await(3, TimeUnit.SECONDS)).isTrue();
                        int before = polls.get();
                        long end = System.nanoTime()+Duration.ofSeconds(3).toNanos();
                        while (polls.get()<=before && System.nanoTime()<end) Thread.sleep(20);
                        assertThat(polls.get()).isGreaterThan(before);
                        var flagScheduler=context.getBean("flagScheduler", ThreadPoolTaskScheduler.class);
                        var reportScheduler=context.getBean("reportScheduler", ThreadPoolTaskScheduler.class);
                        var cache=context.getBean(FeatureFlagCache.class);
                        context.getBean(RefreshScope.class).refreshAll();
                        assertThat(context.getBean("flagScheduler")).isSameAs(flagScheduler);
                        assertThat(context.getBean("reportScheduler")).isSameAs(reportScheduler);
                        assertThat(context.getBean(FeatureFlagCache.class)).isSameAs(cache);
                        assertThat(cache.state().effectiveEnabled()).isTrue();
                    } finally { finish.countDown(); }
                });
    }

    @Configuration(proxyBeanMethods=false)
    static class TestBeans {
        @Bean MeterRegistry meters() { return new SimpleMeterRegistry(); }
        @Bean FeatureFlagCache cache(FeatureFlagService source, MeterRegistry meters, java.time.Clock clock) {
            return new FeatureFlagCache(source, meters, clock, Duration.ofSeconds(15));
        }
        @Bean ReportGenerationJob job(FeatureFlagCache cache, ReportService reports, MeterRegistry meters) {
            return new ReportGenerationJob(cache, reports, meters);
        }
        @Bean static RefreshScope refreshScope() { return new RefreshScope(); }
    }
}
