package httpapi

import (
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"expenseapp/backend/internal/billing"
	"expenseapp/backend/internal/categories"
	"expenseapp/backend/internal/parse"
)

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *Server) handleCategoryDefaults(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "public, max-age=3600")
	writeJSON(w, http.StatusOK, map[string]any{"categories": categories.Defaults(r.URL.Query().Get("locale"))})
}

const (
	maxParseBody = 12 << 20 // 5 downscaled images plus text
	maxImages    = 5
	maxTextLen   = 4000
)

type parseRequest struct {
	Kind   string `json:"kind"`
	Text   string `json:"text"`
	Images []struct {
		MediaType string `json:"media_type"`
		Data      string `json:"data"` // base64
	} `json:"images"`
	Locale          string                 `json:"locale"`
	TimeZone        string                 `json:"timezone"`
	PrimaryCurrency string                 `json:"primary_currency"`
	Categories      []parse.CategoryOption `json:"categories"`
}

type parseResponse struct {
	Transactions   []parse.Transaction `json:"transactions"`
	Source         string              `json:"source"`
	RemainingQuota *int                `json:"remaining_quota"` // null until quota lands (week 3)
}

// handleParse turns text or images into suggested transactions.
// TODO(week 3, gate 4): App Attest assertion, daily quota, daily cost cap,
// and writing ai_usage / ai_requests rows.
func (s *Server) handleParse(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, maxParseBody)
	var in parseRequest
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	req := parse.Request{
		Kind:            parse.Kind(in.Kind),
		Text:            strings.TrimSpace(in.Text),
		Locale:          in.Locale,
		PrimaryCurrency: strings.ToUpper(in.PrimaryCurrency),
		Categories:      in.Categories,
	}
	switch {
	case !req.Kind.Valid():
		writeError(w, http.StatusBadRequest, "bad_request", "unknown kind")
		return
	case len(in.Images) > maxImages:
		writeError(w, http.StatusBadRequest, "too_many_images", "at most 5 images")
		return
	case len(req.Text) > maxTextLen:
		writeError(w, http.StatusBadRequest, "text_too_long", "text is too long")
		return
	case req.Text == "" && len(in.Images) == 0:
		writeError(w, http.StatusBadRequest, "bad_request", "text or images required")
		return
	case !parse.SupportedCurrency(req.PrimaryCurrency):
		writeError(w, http.StatusBadRequest, "bad_request", "unsupported primary_currency")
		return
	}
	for _, img := range in.Images {
		if img.MediaType != "image/jpeg" && img.MediaType != "image/png" {
			writeError(w, http.StatusBadRequest, "bad_request", "images must be jpeg or png")
			return
		}
		req.Images = append(req.Images, parse.Image{MediaType: img.MediaType, Base64: img.Data})
	}
	if loc, err := time.LoadLocation(in.TimeZone); err == nil && in.TimeZone != "" {
		req.TimeZone = loc
	}

	res, err := s.parser.Parse(r.Context(), req)
	if res.Usage != nil {
		s.log.Info("ai_call", slog.String("model", res.Usage.Model),
			slog.Int64("tokens_in", res.Usage.TokensIn), slog.Int64("tokens_out", res.Usage.TokensOut))
	}
	if err != nil {
		if errors.Is(err, parse.ErrRefused) {
			writeError(w, http.StatusUnprocessableEntity, "ai_refused", "could not read this input")
			return
		}
		s.log.Error("parse failed", slog.String("error", err.Error()))
		writeError(w, http.StatusBadGateway, "ai_unavailable", "AI is unavailable, try again or enter manually")
		return
	}
	writeJSON(w, http.StatusOK, parseResponse{Transactions: res.Transactions, Source: res.Source})
}

// handleBillingWebhook receives RevenueCat events. REVIEW GATE 4.
// TODO(week 7): upsert entitlements, de-duplicate by event id.
func (s *Server) handleBillingWebhook(w http.ResponseWriter, r *http.Request) {
	if !billing.Authorized(r.Header.Get("Authorization"), s.cfg.RevenueCatWebhookAuth) {
		writeError(w, http.StatusUnauthorized, "unauthorized", "bad webhook secret")
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, 1<<20)
	ev, err := billing.DecodeEvent(r.Body)
	if err != nil || ev.ID == "" {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid event")
		return
	}
	s.log.Info("billing_event", slog.String("id", ev.ID), slog.String("type", ev.Type), slog.String("env", ev.Environment))
	writeJSON(w, http.StatusOK, map[string]bool{"received": true})
}
