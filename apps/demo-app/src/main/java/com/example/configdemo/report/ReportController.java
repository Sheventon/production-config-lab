package com.example.configdemo.report;

import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Max;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
class ReportController {

    private final ReportService reports;

    ReportController(ReportService reports) {
        this.reports = reports;
    }

    @GetMapping("/api/demo/reports")
    ReportService.Report report(@RequestParam(defaultValue = "1000") @Min(1) @Max(1000) int limit) {
        return reports.generate(limit);
    }
}
