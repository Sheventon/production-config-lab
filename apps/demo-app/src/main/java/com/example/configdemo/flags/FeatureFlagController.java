package com.example.configdemo.flags;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
class FeatureFlagController {
    record Update(@NotNull Boolean enabled) {}
    private final FeatureFlagService flags;

    FeatureFlagController(FeatureFlagService flags) { this.flags = flags; }

    @GetMapping("/internal/admin/flags/report-generation-enabled")
    FeatureFlagService.Flag get() { return flags.get(); }

    @PutMapping("/internal/admin/flags/report-generation-enabled")
    FeatureFlagService.Flag put(@Valid @RequestBody Update update) { return flags.set(update.enabled()); }
}
