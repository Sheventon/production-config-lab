package com.example.configdemo.report;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import com.example.configdemo.flags.FeatureFlagCache;
import com.example.configdemo.flags.FeatureFlagService;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

class ReportGenerationJobTest {
    private final FeatureFlagService source = mock(FeatureFlagService.class);
    private final ReportService reports = mock(ReportService.class);
    private final SimpleMeterRegistry meters = new SimpleMeterRegistry();
    private final FeatureFlagCache flags = new FeatureFlagCache(source, meters, Clock.systemUTC(), Duration.ofSeconds(15));
    private final ReportGenerationJob job = new ReportGenerationJob(flags, reports, meters);

    @Test
    @DisplayName("Cold OFF пропускает tick без DB batch, успешный commit учитывает только фактические rows")
    void offAndCommitMetrics() {
        job.execute();
        verifyNoInteractions(reports);
        when(source.get()).thenReturn(new FeatureFlagService.Flag(FeatureFlagService.NAME, true, 1, Instant.EPOCH));
        flags.poll();
        when(reports.generateNextBatch()).thenAnswer(call -> {
            assertThat(job.state().inFlight()).isEqualTo(1);
            return 17;
        });
        job.execute();
        assertThat(job.state().started()).isEqualTo(1);
        assertThat(job.state().rowsProcessed()).isEqualTo(17);
        assertThat(job.state().inFlight()).isZero();
    }

    @Test
    @DisplayName("Ошибка транзакции не увеличивает processed rows и освобождает in-flight")
    void rollbackIsNotCountedAsProcessed() {
        when(source.get()).thenReturn(new FeatureFlagService.Flag(FeatureFlagService.NAME, true, 1, Instant.EPOCH));
        flags.poll();
        when(reports.generateNextBatch()).thenThrow(new IllegalStateException());
        job.execute();
        assertThat(job.state().rowsProcessed()).isZero();
        assertThat(job.state().inFlight()).isZero();
        assertThat(meters.counter("demo.report.batches.completed", "outcome", "ERROR").count()).isEqualTo(1);
    }

    @Test
    @DisplayName("OFF запрещает новый batch, уже допущенный виден до drain и завершается, ON возобновляет работу")
    void admittedBatchDrainsAfterOff() throws Exception {
        var admitted = new CountDownLatch(1);
        var finish = new CountDownLatch(1);
        when(source.get()).thenReturn(new FeatureFlagService.Flag(FeatureFlagService.NAME, true, 1, Instant.EPOCH));
        flags.poll();
        when(reports.generateNextBatch()).thenAnswer(call -> {
            admitted.countDown();
            assertThat(finish.await(3, TimeUnit.SECONDS)).isTrue();
            return 10;
        });
        var running = CompletableFuture.runAsync(job::execute);
        assertThat(admitted.await(3, TimeUnit.SECONDS)).isTrue();
        when(source.get()).thenReturn(new FeatureFlagService.Flag(FeatureFlagService.NAME, false, 2, Instant.EPOCH));
        flags.poll();
        job.execute();
        assertThat(job.state().started()).isEqualTo(1);
        assertThat(job.state().inFlight()).isEqualTo(1);
        finish.countDown();
        running.get(3, TimeUnit.SECONDS);
        assertThat(job.state().rowsProcessed()).isEqualTo(10);
        assertThat(job.state().inFlight()).isZero();
        when(source.get()).thenReturn(new FeatureFlagService.Flag(FeatureFlagService.NAME, true, 3, Instant.EPOCH));
        flags.poll();
        when(reports.generateNextBatch()).thenReturn(7);
        job.execute();
        assertThat(job.state().started()).isEqualTo(2);
        assertThat(job.state().rowsProcessed()).isEqualTo(17);
        job.stop();
        job.execute();
        assertThat(job.state().started()).isEqualTo(2);
    }
}
