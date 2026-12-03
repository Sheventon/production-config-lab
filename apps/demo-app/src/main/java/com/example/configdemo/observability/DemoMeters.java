package com.example.configdemo.observability;

import com.example.configdemo.config.EffectiveStatusPolicy;
import com.example.configdemo.config.PodIdentity;
import com.example.configdemo.config.ReportPolicy;
import io.micrometer.core.instrument.FunctionCounter;
import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.binder.MeterBinder;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration(proxyBeanMethods = false)
class DemoMeters {

    @Bean
    MeterBinder policyMeters(PodIdentity identity, EffectiveStatusPolicy status, ReportPolicy report) {
        return registry -> {
            registry.gauge("demo.jvm.max.heap.bytes", identity, PodIdentity::maxHeapBytes);
            registry.gauge("demo.status.read.timeout.seconds", status,
                    policy -> policy.snapshot().readTimeout().toNanos() / 1_000_000_000.0);
            registry.gauge("demo.status.max.attempts", status, policy -> policy.snapshot().maxAttempts());
            registry.gauge("demo.report.max.page.size", report, ReportPolicy::maxPageSize);
            if (status.state().effectiveGitSha() != null) {
                Gauge.builder("demo.config.effective.revision", status, policy -> policy.snapshot().revision())
                        .tag("source", "config_server").register(registry);
                Gauge.builder("demo.config.refresh.generation", status, policy -> policy.state().generation())
                        .tag("source", "config_server").register(registry);
                Gauge.builder("demo.config.last.apply.timestamp.seconds", status,
                                policy -> policy.state().lastApplied().toEpochMilli() / 1000.0)
                        .tag("source", "config_server").register(registry);
                FunctionCounter.builder("demo.config.apply", status, policy -> policy.state().appliedUpdates())
                        .tags("source", "config_server", "outcome", "SUCCESS").register(registry);
                FunctionCounter.builder("demo.config.duplicates", status, policy -> policy.state().duplicates())
                        .tag("source", "config_server").register(registry);
                FunctionCounter.builder("demo.config.apply", status, policy -> policy.state().rejectedUpdates())
                        .tags("source", "config_server", "outcome", "REJECTED").register(registry);
            }
        };
    }
}
