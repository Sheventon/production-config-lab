package com.example.configdemo.orders;

import java.time.Instant;
import java.util.UUID;

import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.server.ResponseStatusException;

@Service
class OrderService {

    record OrderView(UUID orderId, Order.Category category, int quantity, long amountMinor, Instant createdAt) {}

    private final OrderRepository orders;
    private final MeterRegistry metrics;

    OrderService(OrderRepository orders, MeterRegistry metrics) {
        this.orders = orders;
        this.metrics = metrics;
        metrics.counter("demo.orders.committed");
    }

    @Transactional(timeout = 5)
    public OrderView create(Order.Category category, int quantity, long amountMinor) {
        var order = orders.save(new Order(category, quantity, amountMinor));
        // The HTTP caller receives the result only after this proxy commits the transaction.
        TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
            @Override
            public void afterCommit() {
                metrics.counter("demo.orders.committed").increment();
            }
        });
        return view(order);
    }

    @Transactional(readOnly = true, timeout = 5)
    public OrderView find(UUID id) {
        return view(orders.findById(id)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND)));
    }

    private OrderView view(Order order) {
        return new OrderView(order.id(), order.category(), order.quantity(), order.amountMinor(), order.createdAt());
    }
}
