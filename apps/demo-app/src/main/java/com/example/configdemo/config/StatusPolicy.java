package com.example.configdemo.config;

import java.time.Duration;


public record StatusPolicy(long revision, Duration connectTimeout, Duration readTimeout,
                                   int maxAttempts, Duration retryBackoff) {

    public StatusPolicy {
        if (revision < 1 || maxAttempts < 1 || maxAttempts > 3
                || !inRange(connectTimeout, Duration.ofMillis(100), Duration.ofSeconds(10))
                || !inRange(readTimeout, Duration.ofMillis(100), Duration.ofSeconds(10))
                || !inRange(retryBackoff, Duration.ZERO, Duration.ofMillis(500))) {
            throw new IllegalArgumentException("Invalid status policy bounds");
        }
        var budget = connectTimeout.plus(readTimeout).multipliedBy(maxAttempts)
                .plus(retryBackoff.multipliedBy(maxAttempts - 1));
        if (budget.compareTo(Duration.ofSeconds(12)) > 0) {
            throw new IllegalArgumentException("Status policy exceeds the 12s calculated attempt budget");
        }
    }

    private static boolean inRange(Duration value, Duration min, Duration max) {
        return value != null && value.compareTo(min) >= 0 && value.compareTo(max) <= 0;
    }
}
