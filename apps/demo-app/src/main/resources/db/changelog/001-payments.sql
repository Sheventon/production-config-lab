CREATE TABLE payments (
    id UUID PRIMARY KEY,
    idempotency_key VARCHAR(128) NOT NULL,
    user_id VARCHAR(64) NOT NULL,
    amount_minor BIGINT NOT NULL CHECK (amount_minor > 0),
    currency VARCHAR(3) NOT NULL CHECK (currency IN ('USD', 'EUR')),
    provider VARCHAR(7) NOT NULL CHECK (provider IN ('PRIMARY', 'NEW')),
    status VARCHAR(8) NOT NULL CHECK (status IN ('PENDING', 'SUCCESS', 'DECLINED', 'UNKNOWN')),
    created_at TIMESTAMP WITH TIME ZONE NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL,
    CONSTRAINT payments_idempotency_key_unique UNIQUE (idempotency_key)
);
