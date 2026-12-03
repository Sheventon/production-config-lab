package com.example.configdemo.config;

import java.lang.management.ManagementFactory;
import java.time.Instant;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties("demo.pod")
public record PodIdentity(String uid, String name) {

    public Instant jvmStartedAt() {
        return Instant.ofEpochMilli(ManagementFactory.getRuntimeMXBean().getStartTime());
    }

    public long maxHeapBytes() {
        return Runtime.getRuntime().maxMemory();
    }
}
