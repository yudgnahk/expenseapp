// Package config reads settings from environment variables. Secrets are
// never committed: locally they come from a .env you keep out of git, in
// production from Secret Manager mounted as env vars on Cloud Run.
package config

import (
	"errors"
	"fmt"
	"os"
	"strconv"
	"time"
)

type Config struct {
	Env  string // "dev", "staging", "prod"
	Port string

	DatabaseURL string // Postgres, used from week 2

	// JWT signing key for access tokens (HS256, at least 32 bytes).
	JWTSigningKey  []byte
	AccessTokenTTL time.Duration

	AppleBundleID string // aud of Sign in with Apple identity tokens

	LLMProvider      string // "claude" or "fake"
	LLMModel         string // default model
	LLMFallbackModel string // for hard images when confidence is low (week 5)
	LLMEffort        string
	// ANTHROPIC_API_KEY is read by the SDK itself and is not stored here.

	AIDailyCostCapUSD float64 // switch AI off for everyone above this (week 3)

	RevenueCatWebhookAuth string // shared secret RevenueCat sends in Authorization
}

// Load reads the environment. In "dev" it fills safe defaults so the server
// starts with no setup; elsewhere missing secrets are an error.
func Load() (Config, error) {
	c := Config{
		Env:                   getenv("APP_ENV", "dev"),
		Port:                  getenv("PORT", "8080"),
		DatabaseURL:           os.Getenv("DATABASE_URL"),
		JWTSigningKey:         []byte(os.Getenv("JWT_SIGNING_KEY")),
		AppleBundleID:         getenv("APPLE_BUNDLE_ID", "com.example.expenseapp"),
		LLMProvider:           getenv("LLM_PROVIDER", "claude"),
		LLMModel:              getenv("LLM_MODEL", "claude-haiku-5-5"),
		LLMFallbackModel:      getenv("LLM_FALLBACK_MODEL", "claude-sonnet-5-5"),
		LLMEffort:             getenv("LLM_EFFORT", "low"),
		RevenueCatWebhookAuth: os.Getenv("REVENUECAT_WEBHOOK_AUTH"),
	}
	var err error
	if c.AccessTokenTTL, err = time.ParseDuration(getenv("ACCESS_TOKEN_TTL", "15m")); err != nil {
		return c, fmt.Errorf("ACCESS_TOKEN_TTL: %w", err)
	}
	if c.AIDailyCostCapUSD, err = strconv.ParseFloat(getenv("AI_DAILY_COST_CAP_USD", "5"), 64); err != nil {
		return c, fmt.Errorf("AI_DAILY_COST_CAP_USD: %w", err)
	}

	if c.Env == "dev" {
		if len(c.JWTSigningKey) == 0 {
			c.JWTSigningKey = []byte("dev-only-signing-key-change-me-0123456789")
		}
		if os.Getenv("LLM_PROVIDER") == "" && os.Getenv("ANTHROPIC_API_KEY") == "" {
			c.LLMProvider = "fake"
		}
		return c, nil
	}

	var errs []error
	if len(c.JWTSigningKey) < 32 {
		errs = append(errs, errors.New("JWT_SIGNING_KEY must be at least 32 bytes"))
	}
	if c.RevenueCatWebhookAuth == "" {
		errs = append(errs, errors.New("REVENUECAT_WEBHOOK_AUTH is required"))
	}
	if c.LLMProvider == "claude" && os.Getenv("ANTHROPIC_API_KEY") == "" {
		errs = append(errs, errors.New("ANTHROPIC_API_KEY is required when LLM_PROVIDER=claude"))
	}
	return c, errors.Join(errs...)
}

func getenv(k, def string) string {
	if v, ok := os.LookupEnv(k); ok && v != "" {
		return v
	}
	return def
}
