package com.example.configdemo.config;

import java.time.Clock;
import java.time.Duration;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.concurrent.ThreadPoolTaskScheduler;

@Configuration(proxyBeanMethods = false)
class JobSchedulingConfiguration {
    JobSchedulingConfiguration(@Value("${demo.flags.poll-interval:3s}") Duration poll,
                               @Value("${demo.jobs.interval:500ms}") Duration batchInterval) {
        if (poll.compareTo(Duration.ofSeconds(1)) < 0 || poll.compareTo(Duration.ofSeconds(10)) > 0
                || batchInterval.compareTo(Duration.ofMillis(100)) < 0 || batchInterval.compareTo(Duration.ofSeconds(5)) > 0) {
            throw new IllegalArgumentException("Poll interval must be 1..10s and batch interval 100ms..5s");
        }
    }

    @Bean
    Clock flagClock() { return Clock.systemUTC(); }

    @Configuration(proxyBeanMethods = false)
    @EnableScheduling
    @ConditionalOnProperty(name = "demo.scheduling.enabled", havingValue = "true", matchIfMissing = true)
    static class Schedulers {
        @Bean
        ThreadPoolTaskScheduler flagScheduler() { return scheduler("flag-poll-"); }
        @Bean
        ThreadPoolTaskScheduler reportScheduler() { return scheduler("report-batch-"); }

        private ThreadPoolTaskScheduler scheduler(String prefix) {
            var scheduler = new ThreadPoolTaskScheduler();
            scheduler.setPoolSize(1);
            scheduler.setThreadNamePrefix(prefix);
            scheduler.setWaitForTasksToCompleteOnShutdown(true);
            scheduler.setAwaitTerminationSeconds(10);
            scheduler.setContinueExistingPeriodicTasksAfterShutdownPolicy(false);
            scheduler.setExecuteExistingDelayedTasksAfterShutdownPolicy(false);
            return scheduler;
        }
    }
}
