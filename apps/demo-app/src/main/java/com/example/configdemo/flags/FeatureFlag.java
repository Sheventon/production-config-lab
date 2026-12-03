package com.example.configdemo.flags;

import java.time.Instant;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.Version;

@Entity
@Table(name = "feature_flags")
class FeatureFlag {
    @Id
    private String name;
    private boolean enabled;
    @Version
    private long revision;
    private Instant updatedAt;

    protected FeatureFlag() {}

    String name() { return name; }
    boolean enabled() { return enabled; }
    long revision() { return revision; }
    Instant updatedAt() { return updatedAt; }

    void change(boolean enabled, Instant databaseTime) {
        this.enabled = enabled;
        this.updatedAt = databaseTime;
    }
}
