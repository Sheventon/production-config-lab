package com.example.configdemo.orders;

import java.net.URI;
import java.util.UUID;

import com.example.configdemo.config.PodIdentity;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.Timer;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
class OrderController {

    record CreateOrder(@NotNull Order.Category category,
                       @NotNull @Min(1) @Max(100000000) Long amountMinor,
                       @NotNull @Min(1) @Max(100) Integer quantity) {}
    record CreatedOrder(UUID orderId, String status, String podUid) {}

    private final OrderService orders;
    private final PodIdentity identity;
    private final MeterRegistry metrics;

    OrderController(OrderService orders, PodIdentity identity, MeterRegistry metrics) {
        this.orders = orders;
        this.identity = identity;
        this.metrics = metrics;
    }

    @PostMapping("/api/orders")
    ResponseEntity<CreatedOrder> create(@Valid @RequestBody CreateOrder request) {
        var timer = Timer.start(metrics);
        try {
            var order = orders.create(request.category(), request.quantity(), request.amountMinor());
            timer.stop(metrics.timer("demo.order.duration", "outcome", "CREATED"));
            return ResponseEntity.created(URI.create("/api/orders/" + order.orderId()))
                    .body(new CreatedOrder(order.orderId(), "CREATED", identity.uid()));
        } catch (RuntimeException failure) {
            timer.stop(metrics.timer("demo.order.duration", "outcome", "ERROR"));
            throw failure;
        }
    }

    @GetMapping("/api/orders/{orderId}")
    OrderService.OrderView find(@PathVariable UUID orderId) {
        return orders.find(orderId);
    }
}
