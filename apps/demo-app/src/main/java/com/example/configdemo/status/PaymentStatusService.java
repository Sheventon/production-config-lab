package com.example.configdemo.status;

import java.io.IOException;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import com.example.configdemo.common.MockResponse;
import com.example.configdemo.config.EffectiveStatusPolicy;
import feign.Client;
import feign.Request;
import feign.RequestTemplate;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.Timer;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import tools.jackson.databind.json.JsonMapper;

@Service
class PaymentStatusService {

    private static final Logger log = LoggerFactory.getLogger(PaymentStatusService.class);

    enum Outcome { KNOWN, UNKNOWN }

    record StatusResult(String externalId, Outcome status, int attempts, long effectiveRevision, long elapsedMs) {}

    private final EffectiveStatusPolicy policy;
    private final Client transport;
    private final JsonMapper json;
    private final MeterRegistry metrics;
    private final String mockUrl;
    private final AtomicInteger inflight = new AtomicInteger();

    PaymentStatusService(EffectiveStatusPolicy policy, Client transport, JsonMapper json, MeterRegistry metrics,
                  @Value("${demo.mock.base-url}") String mockUrl) {
        this.policy = policy;
        this.transport = transport;
        this.json = json;
        this.metrics = metrics;
        this.mockUrl = mockUrl;
        metrics.gauge("demo.status.inflight", inflight);
    }

    StatusResult lookup(String externalId) {
        var snapshot = policy.snapshot();
        var options = new Request.Options(snapshot.connectTimeout().toMillis(), TimeUnit.MILLISECONDS,
                snapshot.readTimeout().toMillis(), TimeUnit.MILLISECONDS, false);
        var request = Request.create(Request.HttpMethod.GET, mockUrl + "/provider/status/" + externalId,
                Map.of(), null, StandardCharsets.UTF_8, new RequestTemplate());
        long start = System.nanoTime();
        var timer = Timer.start(metrics);
        inflight.incrementAndGet();
        try {
            int attempts = 0;
            Outcome outcome = Outcome.UNKNOWN;
            while (attempts < snapshot.maxAttempts()) {
                attempts++;
                var result = attempt(request, options);
                metrics.counter("demo.status.attempts", "outcome", result.metric).increment();
                log.debug("Status revision={} attempt={} result={}", snapshot.revision(), attempts, result);
                if (result == Attempt.KNOWN) {
                    outcome = Outcome.KNOWN;
                    break;
                }
                if (result == Attempt.STOP || attempts == snapshot.maxAttempts()) {
                    break;
                }
                try {
                    Thread.sleep(snapshot.retryBackoff());
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    break;
                }
            }
            metrics.counter("demo.status.requests", "outcome", outcome.name()).increment();
            timer.stop(metrics.timer("demo.status.request.duration", "outcome", outcome.name()));
            return new StatusResult(externalId, outcome, attempts, snapshot.revision(),
                    TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start));
        } finally {
            inflight.decrementAndGet();
        }
    }

    private Attempt attempt(Request request, Request.Options options) {
        try (var response = transport.execute(request, options)) {
            if (response.status() == 200 && MockResponse.hasField(response, json, "status", "KNOWN")) {
                return Attempt.KNOWN;
            }
            return switch (response.status()) {
                case 500, 502, 503, 504 -> Attempt.RETRY;
                default -> Attempt.STOP;
            };
        } catch (SocketTimeoutException timeout) {
            return Attempt.TIMEOUT;
        } catch (IOException unavailable) {
            return Attempt.RETRY;
        }
    }

    private enum Attempt {
        KNOWN("SUCCESS"), TIMEOUT("TIMEOUT"), RETRY("ERROR"), STOP("ERROR");

        private final String metric;

        Attempt(String metric) {
            this.metric = metric;
        }
    }
}
