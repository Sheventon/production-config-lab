package com.example.configdemo.status;

import com.example.configdemo.common.Input;
import jakarta.validation.constraints.Pattern;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RestController;

@RestController
class StatusController {

    private final PaymentStatusService status;

    StatusController(PaymentStatusService status) {
        this.status = status;
    }

    @GetMapping("/api/demo/payment-status/{externalId}")
    ResponseEntity<PaymentStatusService.StatusResult> lookup(@PathVariable @Pattern(regexp = Input.SYNTHETIC_ID) String externalId) {
        var result = status.lookup(externalId);
        return result.status() == PaymentStatusService.Outcome.KNOWN
                ? ResponseEntity.ok(result)
                : ResponseEntity.accepted().body(result);
    }
}
