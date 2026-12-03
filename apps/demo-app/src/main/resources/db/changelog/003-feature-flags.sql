CREATE TABLE feature_flags (
    name VARCHAR(64) PRIMARY KEY,
    enabled BOOLEAN NOT NULL,
    revision BIGINT NOT NULL CHECK (revision > 0),
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO feature_flags (name, enabled, revision)
VALUES ('report-generation-enabled', TRUE, 1);
