package com.example.configdemo.workload;

import java.util.concurrent.Semaphore;
import java.util.concurrent.TimeUnit;
import java.util.zip.CRC32C;

import com.example.configdemo.config.PodIdentity;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

@Service
class WorkloadService {

    record WorkResult(String podUid, long maxHeapBytes, long checksum, long elapsedMs) {}

    private static final int ALLOCATION_BYTES = 1024 * 1024;
    private static final int CONCURRENT_OPERATIONS = 16;

    private final PodIdentity identity;
    private final Semaphore capacity = new Semaphore(CONCURRENT_OPERATIONS);

    WorkloadService(PodIdentity identity) {
        this.identity = identity;
    }

    WorkResult run(int durationMs) {
        if (!capacity.tryAcquire()) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS);
        }
        try {
            long start = System.nanoTime();
            var data = new byte[ALLOCATION_BYTES];
            data[0] = (byte) durationMs;
            var checksum = new CRC32C();
            checksum.update(data);
            long deadline = start + TimeUnit.MILLISECONDS.toNanos(durationMs);
            do {
                data[(int) (checksum.getValue() % data.length)]++;
                checksum.update(data);
                if (Thread.currentThread().isInterrupted()) {
                    throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
                }
            } while (System.nanoTime() < deadline);
            return new WorkResult(identity.uid(), identity.maxHeapBytes(), checksum.getValue(),
                    TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start));
        } finally {
            capacity.release();
        }
    }
}
