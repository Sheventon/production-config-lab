package com.example.configdemo.report;

import java.util.concurrent.atomic.AtomicInteger;
import com.example.configdemo.flags.FeatureFlagCache;
import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.Timer;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.event.ContextClosedEvent;
import org.springframework.context.event.EventListener;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Component
public class ReportGenerationJob {
    public record State(long started, long rowsProcessed, int inFlight, Double backlog, boolean stopping) {}
    private static final Logger log = LoggerFactory.getLogger(ReportGenerationJob.class);
    private final FeatureFlagCache flags;
    private final ReportService reports;
    private final MeterRegistry registry;
    private final AtomicInteger inFlight = new AtomicInteger();
    private final Counter started;
    private final Counter rows;
    private volatile double backlog = Double.NaN;
    private volatile boolean stopping;

    public ReportGenerationJob(FeatureFlagCache flags, ReportService reports, MeterRegistry registry) {
        this.flags = flags;
        this.reports = reports;
        this.registry = registry;
        started = registry.counter("demo.report.batches.started");
        rows = registry.counter("demo.report.rows.processed");
        for (var outcome : new String[]{"SUCCESS", "EMPTY", "ERROR"}) registry.counter("demo.report.batches.completed", "outcome", outcome);
        for (var reason : new String[]{"disabled", "stale", "uninitialized", "unknown", "shutdown", "busy"}) registry.counter("demo.report.jobs.skipped", "reason", reason);
        Gauge.builder("demo.report.batches.inflight", inFlight, AtomicInteger::get).register(registry);
        Gauge.builder("demo.report.backlog", this, job -> job.backlog).register(registry);
    }

    @Scheduled(fixedDelayString = "${demo.jobs.interval:500ms}", scheduler = "reportScheduler")
    public void execute() {
        // Poll publication and admission share this short lock. SQL runs outside it.
        synchronized (flags) {
            var flag = flags.state();
            String skip = stopping ? "shutdown" : !flag.effectiveEnabled() ? flag.reason()
                    : inFlight.get() != 0 ? "busy" : null;
            if (skip != null) {
                registry.counter("demo.report.jobs.skipped", "reason", skip).increment();
                return;
            }
            inFlight.incrementAndGet();
            started.increment();
        }
        var timer = Timer.start(registry);
        String outcome = "ERROR";
        try {
            int processed = reports.generateNextBatch(); // Returns after the transaction proxy commits.
            rows.increment(processed);
            outcome = processed == 0 ? "EMPTY" : "SUCCESS";
        } catch (RuntimeException failure) {
            log.warn("Report batch rolled back");
        } finally {
            registry.counter("demo.report.batches.completed", "outcome", outcome).increment();
            timer.stop(registry.timer("demo.report.batch.duration", "outcome", outcome));
            inFlight.decrementAndGet();
        }
    }

    @Scheduled(fixedDelayString = "${demo.jobs.backlog-interval:15s}", scheduler = "reportScheduler")
    public void sampleBacklog() {
        try {
            backlog = reports.pendingOrders();
        } catch (RuntimeException failure) {
            backlog = Double.NaN;
            registry.counter("demo.report.backlog.errors").increment();
        }
    }

    @EventListener(ContextClosedEvent.class)
    public void stop() { synchronized (flags) { stopping = true; } }

    public State state() {
        return new State((long) started.count(), (long) rows.count(), inFlight.get(),
                Double.isNaN(backlog) ? null : backlog, stopping);
    }
}
