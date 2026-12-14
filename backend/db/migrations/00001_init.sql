-- Server-only tables for 1.0. The server stores no transaction content in 1.0;
-- sync tables arrive in 1.1. Migrations run with goose (week 2).
-- REVIEW GATE 4: every migration is read line by line before merge.

-- +goose Up
CREATE TABLE users (
    id          uuid PRIMARY KEY,
    apple_sub   text NOT NULL UNIQUE,
    email       text,
    locale      text NOT NULL DEFAULT 'vi-VN',
    primary_currency text NOT NULL DEFAULT 'VND',
    created_at  timestamptz NOT NULL DEFAULT now(),
    deleted_at  timestamptz
);

CREATE TABLE devices (
    id             uuid PRIMARY KEY,
    user_id        uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    attest_key_id  text UNIQUE,
    attest_public_key bytea,
    attest_counter bigint NOT NULL DEFAULT 0,
    last_seen_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE refresh_tokens (
    id          uuid PRIMARY KEY,
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    device_id   uuid NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    family_id   uuid NOT NULL,            -- reuse of an old token revokes the family
    token_hash  bytea NOT NULL UNIQUE,    -- SHA-256, never the token itself
    expires_at  timestamptz NOT NULL,
    revoked_at  timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX refresh_tokens_family ON refresh_tokens (family_id);

CREATE TABLE entitlements (
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    product_id  text NOT NULL,
    status      text NOT NULL,            -- active, trial, expired, billing_issue
    expires_at  timestamptz,
    source      text NOT NULL DEFAULT 'revenuecat',
    last_event_id text,
    updated_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, product_id)
);

CREATE TABLE ai_usage (
    user_id        uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    day            date NOT NULL,
    count          integer NOT NULL DEFAULT 0,
    tokens_in      bigint NOT NULL DEFAULT 0,
    tokens_out     bigint NOT NULL DEFAULT 0,
    cost_micro_usd bigint NOT NULL DEFAULT 0,
    PRIMARY KEY (user_id, day)
);

-- Metrics only. Never the text or images the user sent.
CREATE TABLE ai_requests (
    id          uuid PRIMARY KEY,
    user_id     uuid REFERENCES users(id) ON DELETE SET NULL,
    kind        text NOT NULL,
    model       text NOT NULL,
    latency_ms  integer NOT NULL,
    status      text NOT NULL,
    error_code  text,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ai_requests_created ON ai_requests (created_at);

-- Only when the user turned on "help improve AI".
CREATE TABLE parse_feedback (
    id          uuid PRIMARY KEY,
    request_id  uuid NOT NULL REFERENCES ai_requests(id) ON DELETE CASCADE,
    field       text NOT NULL,
    ai_value    text,
    user_value  text,
    created_at  timestamptz NOT NULL DEFAULT now()
);

-- +goose Down
DROP TABLE parse_feedback;
DROP TABLE ai_requests;
DROP TABLE ai_usage;
DROP TABLE entitlements;
DROP TABLE refresh_tokens;
DROP TABLE devices;
DROP TABLE users;
