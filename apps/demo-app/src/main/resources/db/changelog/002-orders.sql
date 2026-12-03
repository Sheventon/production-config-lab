CREATE TABLE orders (
    id UUID PRIMARY KEY,
    category VARCHAR(16) NOT NULL CHECK (category IN ('BOOKS', 'ELECTRONICS', 'HOME')),
    quantity INTEGER NOT NULL CHECK (quantity BETWEEN 1 AND 100),
    amount_minor BIGINT NOT NULL CHECK (amount_minor BETWEEN 1 AND 100000000),
    created_at TIMESTAMP WITH TIME ZONE NOT NULL,
    report_processed BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE INDEX orders_pending_idx ON orders (id) WHERE NOT report_processed;

CREATE TABLE sales_summary (
    day DATE NOT NULL,
    category VARCHAR(16) NOT NULL,
    order_count BIGINT NOT NULL CHECK (order_count >= 0),
    sum_amount_minor NUMERIC(30, 0) NOT NULL CHECK (sum_amount_minor >= 0),
    PRIMARY KEY (day, category)
);
