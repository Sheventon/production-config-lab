package com.example.configdemo.workload;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
class WorkloadController {

    private final WorkloadService workload;

    WorkloadController(WorkloadService workload) {
        this.workload = workload;
    }

    @GetMapping("/api/demo/work")
    WorkloadService.WorkResult work(@RequestParam(defaultValue = "100") @Min(0) @Max(500) int durationMs) {
        return workload.run(durationMs);
    }
}
