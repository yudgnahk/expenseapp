package parse

import (
	"context"
	"errors"
	"time"
)

// Kind is what the user gave us. It matches `kind` in POST /v1/parse.
type Kind string

const (
	KindText         Kind = "text"
	KindVoice        Kind = "voice"
	KindReceipt      Kind = "receipt"
	KindScreenshot   Kind = "screenshot"
	KindNotification Kind = "notification"
	KindApplePay     Kind = "applepay"
)

func (k Kind) Valid() bool {
	switch k {
	case KindText, KindVoice, KindReceipt, KindScreenshot, KindNotification, KindApplePay:
		return true
	}
	return false
}

// Image is a downscaled photo sent only for the duration of one request.
// It is never stored on the server.
type Image struct {
	MediaType string // image/jpeg or image/png
	Base64    string
}

// CategoryOption is a category the user has, identified by its system key.
type CategoryOption struct {
	Key  string `json:"key"`
	Name string `json:"name"`
}

// Request is everything a Provider needs to extract transactions.
type Request struct {
	Kind            Kind
	Text            string
	Images          []Image
	Locale          string // e.g. "vi-VN"
	TimeZone        *time.Location
	PrimaryCurrency string
	Categories      []CategoryOption
	Now             time.Time
}

// Suggestion is one proposed transaction. Amount is a decimal string as the
// model wrote it ("35000", "12.50"); the service converts it to minor units.
type Suggestion struct {
	Kind        string     `json:"kind"`
	Amount      string     `json:"amount"`
	Currency    string     `json:"currency"`
	OccurredAt  string     `json:"occurred_at"` // RFC 3339 with offset, or ""
	Merchant    string     `json:"merchant"`
	Note        string     `json:"note"`
	CategoryKey string     `json:"category_key"`
	Confidence  Confidence `json:"confidence"`
}

// Confidence per field, 0 to 1.
type Confidence struct {
	Amount     float64 `json:"amount"`
	Currency   float64 `json:"currency"`
	Category   float64 `json:"category"`
	OccurredAt float64 `json:"occurred_at"`
}

// Usage is what one call cost, for the ai_usage and ai_requests tables.
type Usage struct {
	Model     string
	TokensIn  int64
	TokensOut int64
}

// Provider is an LLM backend. Claude is the default; others can be added
// behind this interface and chosen with the eval set, not by list price.
type Provider interface {
	Name() string
	Extract(ctx context.Context, req Request) ([]Suggestion, Usage, error)
}

var (
	// ErrRefused means the model declined the request.
	ErrRefused = errors.New("provider refused the request")
	// ErrBadOutput means the model's reply did not match the schema.
	ErrBadOutput = errors.New("provider returned output that does not match the schema")
)
