package com.example.configdemo.config;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Objects;

import org.springframework.boot.context.properties.bind.Bindable;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.boot.context.properties.source.MapConfigurationPropertySource;
import org.springframework.cloud.context.config.annotation.RefreshScope;
import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.Profiles;
import org.springframework.core.env.PropertySource;
import org.springframework.stereotype.Component;

@Component
@RefreshScope
public class StatusPolicyCandidate {

    static final String PREFIX = "demo.status-policy";
    private static final List<String> FIELDS = List.of("revision", "connect-timeout", "read-timeout",
            "max-attempts", "retry-backoff");

    record Read(StatusPolicy snapshot, Long receivedRevision, String gitSha, String error) {}

    private final Read candidate;

    public StatusPolicyCandidate(ConfigurableEnvironment environment) {
        candidate = read(environment);
    }

    Read candidate() {
        return candidate;
    }

    private static Read read(ConfigurableEnvironment environment) {
        boolean prod = environment.acceptsProfiles(Profiles.of("prod"));
        PropertySource<?> remote = null;
        String sha = null;
        if (prod) {
            for (var source : environment.getPropertySources()) {
                if (source.getName().startsWith("configserver:")
                        && source.getName().endsWith("/production-config-demo-prod.yml")) {
                    remote = source;
                    break;
                }
            }
            var version = environment.getPropertySources().get("configClient");
            var rawSha = version == null ? null : version.getProperty("config.client.version");
            if (rawSha instanceof String value && value.matches("[a-f0-9]{40}")) {
                sha = value;
            }
            if (remote == null || sha == null) {
                return new Read(null, null, sha, "MISSING_REMOTE_SOURCE");
            }
        }

        var values = new LinkedHashMap<String, Object>();
        for (String field : FIELDS) {
            String key = PREFIX + "." + field;
            values.put(key, prod ? remote.getProperty(key) : environment.getProperty(key));
        }
        Long revision = revision(values.get(PREFIX + ".revision"));
        for (var entry : values.entrySet()) {
            if (entry.getValue() == null) {
                return new Read(null, revision, sha, "INCOMPLETE_POLICY");
            }
            if (prod && !Objects.equals(entry.getValue().toString(), environment.getProperty(entry.getKey()))) {
                return new Read(null, revision, sha, "UNEXPECTED_OVERRIDE");
            }
        }
        try {
            var snapshot = new Binder(new MapConfigurationPropertySource(values))
                    .bind(PREFIX, Bindable.of(StatusPolicy.class)).get();
            return new Read(snapshot, revision, sha, null);
        } catch (RuntimeException invalid) {
            // Binding exceptions may contain original values. Report a bounded diagnostic code.
            return new Read(null, revision, sha, "INVALID_POLICY");
        }
    }

    private static Long revision(Object value) {
        try {
            return value == null ? null : Long.valueOf(value.toString());
        } catch (NumberFormatException invalid) {
            return null;
        }
    }
}
