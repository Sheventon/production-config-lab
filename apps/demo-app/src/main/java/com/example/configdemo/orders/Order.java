package com.example.configdemo.orders;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

@Entity
@Table(name = "orders")
class Order {

    enum Category { BOOKS, ELECTRONICS, HOME }

    @Id
    private UUID id;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 16)
    private Category category;

    @Column(nullable = false)
    private int quantity;

    @Column(nullable = false)
    private long amountMinor;

    @Column(nullable = false)
    private Instant createdAt;

    @Column(nullable = false)
    private boolean reportProcessed;

    protected Order() {}

    Order(Category category, int quantity, long amountMinor) {
        this.id = UUID.randomUUID();
        this.category = category;
        this.quantity = quantity;
        this.amountMinor = amountMinor;
        this.createdAt = Instant.now();
    }

    UUID id() { return id; }
    Category category() { return category; }
    int quantity() { return quantity; }
    long amountMinor() { return amountMinor; }
    Instant createdAt() { return createdAt; }
}
