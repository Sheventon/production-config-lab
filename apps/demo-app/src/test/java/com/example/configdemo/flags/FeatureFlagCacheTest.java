package com.example.configdemo.flags;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.http.HttpStatus;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

class FeatureFlagCacheTest {
    private final FeatureFlagService source = mock(FeatureFlagService.class);
    private final Clock clock = mock(Clock.class);
    private final AtomicLong nanos = new AtomicLong();
    private final Instant now = Instant.parse("2026-12-02T00:00:00Z");
    private final SimpleMeterRegistry registry = new SimpleMeterRegistry();
    private final FeatureFlagCache cache = new FeatureFlagCache(source, registry, clock, Duration.ofSeconds(15), nanos::get);

    private FeatureFlagService.Flag flag(boolean enabled, long revision) {
        return new FeatureFlagService.Flag(FeatureFlagService.NAME, enabled, revision, Instant.EPOCH);
    }

    @Test
    @DisplayName("До первого DB sync флаг OFF, business reads не обращаются к источнику")
    void coldStartDoesNotReadDatabase() {
        for (int i = 0; i < 100; i++) {
            assertThat(cache.state().effectiveEnabled()).isFalse();
            assertThat(cache.state().reason()).isEqualTo("uninitialized");
            assertThat(cache.state().ageSeconds()).isNull();
        }
        verifyNoInteractions(source);
    }

    @Test
    @DisplayName("Успешное чтение той же revision обновляет freshness и фактическое время sync")
    void unchangedReadRefreshesAge() {
        when(source.get()).thenReturn(flag(true, 1));
        when(clock.instant()).thenReturn(now, now.plusSeconds(3));
        cache.poll();
        nanos.set(Duration.ofSeconds(3).toNanos());
        assertThat(cache.state().ageSeconds()).isEqualTo(3);
        cache.poll();
        assertThat(cache.state().ageSeconds()).isZero();
        assertThat(cache.state().lastSuccessfulSync()).isEqualTo(now.plusSeconds(3));
        assertThat(cache.state().effectiveEnabled()).isTrue();
        assertThat(registry.counter("demo.flag.sync", "outcome", "SUCCESS").count()).isEqualTo(2);
    }

    @Test
    @DisplayName("Ошибка DB не обновляет freshness, stale выключает job, валидный poll восстанавливает ON")
    void failureStaleAndRecovery() {
        when(source.get()).thenReturn(flag(true, 4)).thenThrow(new IllegalStateException()).thenReturn(flag(true, 4));
        when(clock.instant()).thenReturn(now, now.plusSeconds(20));
        cache.poll();
        nanos.set(Duration.ofSeconds(16).toNanos());
        cache.poll();
        assertThat(cache.state().lastSuccessfulSync()).isEqualTo(now);
        assertThat(cache.state().desiredEnabled()).isTrue();
        assertThat(cache.state().effectiveEnabled()).isFalse();
        assertThat(cache.state().reason()).isEqualTo("stale");
        cache.poll();
        assertThat(cache.state().effectiveEnabled()).isTrue();
        assertThat(cache.state().ageSeconds()).isZero();
    }

    @Test
    @DisplayName("Исчезнувший DB flag немедленно effective OFF с сохранением последнего snapshot и времени")
    void missingFlagFailsClosed() {
        when(source.get()).thenReturn(flag(true, 5)).thenThrow(new ResponseStatusException(HttpStatus.NOT_FOUND));
        when(clock.instant()).thenReturn(now);
        cache.poll();
        cache.poll();
        assertThat(cache.state().reason()).isEqualTo("unknown");
        assertThat(cache.state().effectiveEnabled()).isFalse();
        assertThat(cache.state().revision()).isEqualTo(5);
        assertThat(cache.state().lastSuccessfulSync()).isEqualTo(now);
    }

    @Test
    @DisplayName("Старая revision и переиспользованная revision не заменяют snapshot и не обновляют его возраст")
    void rejectsRevisionRegressionAndReuse() {
        when(source.get()).thenReturn(flag(true, 5), flag(false, 4), flag(false, 5));
        when(clock.instant()).thenReturn(now);
        cache.poll();
        nanos.set(Duration.ofSeconds(7).toNanos());
        cache.poll();
        cache.poll();
        assertThat(cache.state().revision()).isEqualTo(5);
        assertThat(cache.state().desiredEnabled()).isTrue();
        assertThat(cache.state().ageSeconds()).isEqualTo(7);
        assertThat(cache.state().lastError()).isEqualTo("INVALID_REVISION");
    }

    @Test
    @DisplayName("Запоздавший concurrent poll не публикует старую revision поверх новой")
    void delayedPollCannotOverwriteNewerRevision() throws Exception {
        var fetching = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var calls = new AtomicInteger();
        when(clock.instant()).thenReturn(now);
        when(source.get()).thenAnswer(invocation -> {
            if (calls.incrementAndGet() == 1) {
                fetching.countDown();
                assertThat(release.await(3, TimeUnit.SECONDS)).isTrue();
                return flag(false, 1);
            }
            return flag(true, 2);
        });
        var delayed = CompletableFuture.runAsync(cache::poll);
        assertThat(fetching.await(3, TimeUnit.SECONDS)).isTrue();
        cache.poll();
        release.countDown();
        delayed.get(3, TimeUnit.SECONDS);
        assertThat(cache.state().revision()).isEqualTo(2);
        assertThat(cache.state().effectiveEnabled()).isTrue();
    }

    @Test
    @DisplayName("Возраст использует monotonic clock и становится stale при переводе wall clock назад")
    void clockAdjustmentDoesNotExtendFreshness() {
        when(source.get()).thenReturn(flag(true, 1));
        when(clock.instant()).thenReturn(now);
        cache.poll();
        when(clock.instant()).thenReturn(now.minusSeconds(100));
        nanos.set(Duration.ofSeconds(16).toNanos());
        assertThat(cache.state().effectiveEnabled()).isFalse();
        assertThat(cache.state().ageSeconds()).isEqualTo(16);
    }
}
