package com.example.configdemo.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties("demo.report")
public record ReportPolicy(long revision, int maxPageSize) {

    public ReportPolicy {
        if (revision < 1 || maxPageSize < 1 || maxPageSize > 1000) {
            throw new IllegalArgumentException("Invalid report policy bounds");
        }
    }
}
