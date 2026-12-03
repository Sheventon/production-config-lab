package com.example.configdemo.config;

import java.time.Instant;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicReference;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.cloud.context.scope.refresh.RefreshScopeRefreshedEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

@Component
public class EffectiveStatusPolicy {

    private static final Logger log = LoggerFactory.getLogger(EffectiveStatusPolicy.class);

    public record State(StatusPolicy snapshot, Long receivedRevision, String receivedGitSha,
                        String effectiveGitSha, long generation, Instant lastApplied, String lastError,
                        long appliedUpdates, long rejectedUpdates, long duplicates) {}

    private final StatusPolicyCandidate source;
    private final AtomicReference<State> current;

    public EffectiveStatusPolicy(StatusPolicyCandidate source) {
        this.source = source;
        var initial = source.candidate();
        if (initial.error() != null) {
            throw new IllegalStateException("Required status policy rejected: " + initial.error());
        }
        current = new AtomicReference<>(new State(initial.snapshot(), initial.receivedRevision(), initial.gitSha(),
                initial.gitSha(), 0, Instant.now(), null, 0, 0, 0));
    }

    public StatusPolicy snapshot() {
        return current.get().snapshot();
    }

    public State state() {
        return current.get();
    }

    @EventListener(RefreshScopeRefreshedEvent.class)
    synchronized void applyRefresh() {
        var old = current.get();
        var candidate = source.candidate();
        String error = candidate.error();
        if (error == null && candidate.snapshot().revision() < old.snapshot().revision()) {
            error = "STALE_REVISION";
        }
        if (error == null && candidate.snapshot().revision() == old.snapshot().revision()
                && !candidate.snapshot().equals(old.snapshot())) {
            error = "REVISION_REUSED";
        }
        if (error != null) {
            current.set(new State(old.snapshot(), candidate.receivedRevision(), candidate.gitSha(),
                    old.effectiveGitSha(), old.generation(), old.lastApplied(), error,
                    old.appliedUpdates(), old.rejectedUpdates() + 1, old.duplicates()));
            log.warn("Status policy rejected receivedRevision={} receivedGitSha={} effectiveRevision={} code={}",
                    candidate.receivedRevision(), candidate.gitSha(), old.snapshot().revision(), error);
        } else if (candidate.snapshot().equals(old.snapshot())) {
            current.set(new State(old.snapshot(), candidate.receivedRevision(), candidate.gitSha(),
                    old.effectiveGitSha(), old.generation(), old.lastApplied(), null,
                    old.appliedUpdates(), old.rejectedUpdates(), old.duplicates() + 1));
        } else {
            current.set(new State(candidate.snapshot(), candidate.receivedRevision(), candidate.gitSha(),
                    candidate.gitSha(), old.generation() + 1, Instant.now(), null,
                    old.appliedUpdates() + 1, old.rejectedUpdates(), old.duplicates()));
            log.info("Status policy applied revision={} gitSha={} generation={}",
                    candidate.snapshot().revision(), candidate.gitSha(), old.generation() + 1);
        }
    }

    // Local transport tests can publish a validated policy without running Config Server.
    synchronized void publish(StatusPolicy snapshot) {
        var old = current.get();
        if (old.effectiveGitSha() != null) {
            throw new IllegalStateException("Prod policy is owned by Config Server");
        }
        current.set(new State(Objects.requireNonNull(snapshot), snapshot.revision(), null, null,
                0, old.lastApplied(), null, 0, 0, 0));
    }
}
