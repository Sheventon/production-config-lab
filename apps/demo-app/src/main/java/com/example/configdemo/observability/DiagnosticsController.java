package com.example.configdemo.observability;

import java.time.Instant;
import com.example.configdemo.flags.FeatureFlagCache;
import com.example.configdemo.report.ReportGenerationJob;

import com.example.configdemo.config.EffectiveStatusPolicy;
import com.example.configdemo.config.PodIdentity;
import com.example.configdemo.config.ReportPolicy;
import com.example.configdemo.config.StatusPolicy;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
class DiagnosticsController {

    record State(String podUid, String podName, Instant jvmStartedAt, long maxHeapBytes, String configMode,
                 long effectiveRevision, StatusPolicy statusPolicy, ReportPolicy reportPolicy,
                 String receivedGitSha, Long receivedRevision, String effectiveGitSha, long refreshGeneration,
                 Instant lastPolicyApply, String lastPolicyError, Instant flagLastSuccessfulSync,
                 String flagState, FeatureFlagCache.State flag, ReportGenerationJob.State reportJob) {}

    private final EffectiveStatusPolicy statusPolicy;
    private final ReportPolicy reportPolicy;
    private final PodIdentity identity;
    private final FeatureFlagCache flags;
    private final ReportGenerationJob job;

    DiagnosticsController(EffectiveStatusPolicy statusPolicy, ReportPolicy reportPolicy, PodIdentity identity,
                          FeatureFlagCache flags, ReportGenerationJob job) {
        this.statusPolicy = statusPolicy;
        this.reportPolicy = reportPolicy;
        this.identity = identity;
        this.flags = flags;
        this.job = job;
    }

    @GetMapping("/internal/demo/state")
    State state() {
        var state = statusPolicy.state();
        var snapshot = state.snapshot();
        var flag = flags.state();
        return new State(identity.uid(), identity.name(), identity.jvmStartedAt(), identity.maxHeapBytes(),
                state.effectiveGitSha() == null ? "local" : "config_server", snapshot.revision(), snapshot, reportPolicy,
                state.receivedGitSha(), state.receivedRevision(), state.effectiveGitSha(), state.generation(),
                state.lastApplied(), state.lastError(), flag.lastSuccessfulSync(), flag.reason(), flag, job.state());
    }
}
