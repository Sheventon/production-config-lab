package com.example.configdemo.flags;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.LongSupplier;
import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.MeterRegistry;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;

@Component
public class FeatureFlagCache {
    public record FlagSnapshot(FeatureFlagService.Flag flag, Instant lastSuccessfulSync, long syncedNanos) {}
    private record Cached(FlagSnapshot snapshot, boolean known, String lastError) {}
    public record State(Boolean desiredEnabled, boolean effectiveEnabled, Long revision, Instant updatedAt,
                        Instant lastSuccessfulSync, Double ageSeconds, String reason, String lastError) {}
    private static final Logger log = LoggerFactory.getLogger(FeatureFlagCache.class);
    private final AtomicReference<Cached> current = new AtomicReference<>(new Cached(null, false, null));
    private final FeatureFlagService source;
    private final Clock clock;
    private final LongSupplier ticker;
    private final Duration staleAfter;
    private final Counter successes;
    private final Counter failures;

    @Autowired
    public FeatureFlagCache(FeatureFlagService source, MeterRegistry registry, Clock clock,
                            @Value("${demo.flags.stale-after:15s}") Duration staleAfter) {
        this(source, registry, clock, staleAfter, System::nanoTime);
    }

    FeatureFlagCache(FeatureFlagService source, MeterRegistry registry, Clock clock, Duration staleAfter,
                     LongSupplier ticker) {
        if (staleAfter.compareTo(Duration.ofSeconds(3)) < 0 || staleAfter.compareTo(Duration.ofSeconds(60)) > 0) {
            throw new IllegalArgumentException("Flag stale interval must be in 3..60 seconds");
        }
        this.source = source;
        this.clock = clock;
        this.ticker = ticker;
        this.staleAfter = staleAfter;
        successes = registry.counter("demo.flag.sync", "outcome", "SUCCESS");
        failures = registry.counter("demo.flag.sync", "outcome", "ERROR");
        Gauge.builder("demo.flag.effective.enabled", this, cache -> cache.state().effectiveEnabled() ? 1 : 0).register(registry);
        Gauge.builder("demo.flag.cached.revision", this, cache -> cache.state().revision() == null ? Double.NaN : cache.state().revision()).register(registry);
        Gauge.builder("demo.flag.cache.age.seconds", this, cache -> cache.state().ageSeconds() == null ? Double.NaN : cache.state().ageSeconds()).register(registry);
        Gauge.builder("demo.flag.last.sync.timestamp.seconds", this, cache -> cache.state().lastSuccessfulSync() == null ? Double.NaN : cache.state().lastSuccessfulSync().toEpochMilli() / 1000.0).register(registry);
    }

    @Scheduled(fixedDelayString = "${demo.flags.poll-interval:3s}", scheduler = "flagScheduler")
    public void poll() {
        try {
            var flag = source.get();
            synchronized (this) {
                var old = current.get().snapshot();
                if (flag.revision() < 1 || (old != null && (flag.revision() < old.flag().revision()
                        || (flag.revision() == old.flag().revision() && !flag.equals(old.flag()))))) {
                    fail("INVALID_REVISION", current.get().known());
                    return;
                }
                current.set(new Cached(new FlagSnapshot(flag, clock.instant(), ticker.getAsLong()), true, null));
                successes.increment();
            }
        } catch (ResponseStatusException missing) {
            synchronized (this) { fail("UNKNOWN", false); }
        } catch (RuntimeException failure) {
            synchronized (this) { fail("SYNC_FAILED", current.get().known()); }
        }
    }

    private void fail(String code, boolean known) {
        current.set(new Cached(current.get().snapshot(), known, code));
        failures.increment();
        log.warn("Flag sync failed code={}", code);
    }

    public State state() {
        var cached = current.get();
        var snapshot = cached.snapshot();
        if (snapshot == null) return new State(null, false, null, null, null, null, "uninitialized", cached.lastError());
        double age = Math.max(0, ticker.getAsLong() - snapshot.syncedNanos()) / 1_000_000_000.0;
        String reason = !cached.known() ? "unknown" : age > staleAfter.toNanos() / 1_000_000_000.0 ? "stale"
                : snapshot.flag().enabled() ? "enabled" : "disabled";
        return new State(snapshot.flag().enabled(), reason.equals("enabled"), snapshot.flag().revision(),
                snapshot.flag().updatedAt(), snapshot.lastSuccessfulSync(), age, reason, cached.lastError());
    }
}
