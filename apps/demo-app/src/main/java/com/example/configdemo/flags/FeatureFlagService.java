package com.example.configdemo.flags;

import java.time.Instant;
import java.time.OffsetDateTime;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class FeatureFlagService {
    public static final String NAME = "report-generation-enabled";
    public record Flag(String name, boolean enabled, long revision, Instant updatedAt) {}
    private final FeatureFlagRepository flags;
    private final JdbcClient jdbc;

    FeatureFlagService(FeatureFlagRepository flags, JdbcClient jdbc) {
        this.flags = flags;
        this.jdbc = jdbc;
    }

    @Transactional(readOnly = true, timeout = 2)
    public Flag get() {
        return view(flags.findById(NAME).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND)));
    }

    @Transactional(timeout = 3)
    public Flag set(boolean enabled) {
        var flag = flags.findForUpdate(NAME)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
        if (flag.enabled() != enabled) {
            var now = jdbc.sql("SELECT clock_timestamp()").query(OffsetDateTime.class).single().toInstant();
            flag.change(enabled, now);
            // Flush obtains the actual @Version value. The HTTP caller returns after proxy commit.
            flags.flush();
        }
        return view(flag);
    }

    private Flag view(FeatureFlag flag) {
        return new Flag(flag.name(), flag.enabled(), flag.revision(), flag.updatedAt());
    }
}
