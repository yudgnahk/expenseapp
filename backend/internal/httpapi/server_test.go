package httpapi

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"expenseapp/backend/internal/config"
	"expenseapp/backend/internal/parse"
)

func newTestServer(t *testing.T) (*Server, http.Handler) {
	t.Helper()
	cfg := config.Config{
		Env: "test", JWTSigningKey: []byte("test-key-test-key-test-key-test-key"),
		AccessTokenTTL: time.Minute, RevenueCatWebhookAuth: "rc-secret",
	}
	s := New(cfg, slog.New(slog.NewTextHandler(io.Discard, nil)), &parse.Service{Provider: parse.FakeProvider{}})
	return s, s.Handler()
}

func do(h http.Handler, method, path, token string, body any) *httptest.ResponseRecorder {
	var rd io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		rd = bytes.NewReader(b)
	}
	req := httptest.NewRequest(method, path, rd)
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

func errorCode(t *testing.T, rec *httptest.ResponseRecorder) string {
	t.Helper()
	var b errorBody
	if err := json.Unmarshal(rec.Body.Bytes(), &b); err != nil {
		t.Fatalf("not an error envelope: %s", rec.Body.String())
	}
	return b.Error.Code
}

func TestHealth(t *testing.T) {
	_, h := newTestServer(t)
	rec := do(h, "GET", "/healthz", "", nil)
	if rec.Code != 200 || rec.Header().Get("X-Request-Id") == "" {
		t.Fatalf("code=%d headers=%v", rec.Code, rec.Header())
	}
}

func TestUnknownRouteUsesErrorEnvelope(t *testing.T) {
	_, h := newTestServer(t)
	rec := do(h, "GET", "/nope", "", nil)
	if rec.Code != 404 || errorCode(t, rec) != "not_found" {
		t.Fatalf("code=%d body=%s", rec.Code, rec.Body)
	}
}

func TestProtectedRoutesNeedToken(t *testing.T) {
	_, h := newTestServer(t)
	for _, r := range routes {
		if r.public {
			continue
		}
		method, path, _ := strings.Cut(r.pattern, " ")
		rec := do(h, method, path, "", nil)
		if rec.Code != 401 || errorCode(t, rec) != "unauthorized" {
			t.Errorf("%s: code=%d", r.pattern, rec.Code)
		}
	}
}

func TestParseWithRules(t *testing.T) {
	s, h := newTestServer(t)
	tok, _ := s.signer.Issue("user-1", "")
	rec := do(h, "POST", "/v1/parse", tok, map[string]any{
		"kind": "text", "text": "ăn trưa 45k, grab 32k", "locale": "vi-VN",
		"timezone": "Asia/Ho_Chi_Minh", "primary_currency": "VND",
	})
	if rec.Code != 200 {
		t.Fatalf("code=%d body=%s", rec.Code, rec.Body)
	}
	var out parseResponse
	_ = json.Unmarshal(rec.Body.Bytes(), &out)
	if out.Source != "rules" || len(out.Transactions) != 2 || out.Transactions[1].AmountMinor != 32000 {
		t.Fatalf("out=%+v", out)
	}
}

func TestParseRejectsBadInput(t *testing.T) {
	s, h := newTestServer(t)
	tok, _ := s.signer.Issue("user-1", "")
	cases := map[string]map[string]any{
		"bad kind":     {"kind": "poem", "text": "x", "primary_currency": "VND"},
		"empty":        {"kind": "text", "text": " ", "primary_currency": "VND"},
		"bad currency": {"kind": "text", "text": "x 5k", "primary_currency": "XXX"},
		"bad image":    {"kind": "receipt", "images": []map[string]string{{"media_type": "image/gif", "data": "AA=="}}, "primary_currency": "VND"},
	}
	for name, body := range cases {
		if rec := do(h, "POST", "/v1/parse", tok, body); rec.Code != 400 {
			t.Errorf("%s: code=%d body=%s", name, rec.Code, rec.Body)
		}
	}
}

func TestBillingWebhookAuth(t *testing.T) {
	_, h := newTestServer(t)
	body := map[string]any{"event": map[string]any{"id": "evt_1", "type": "INITIAL_PURCHASE", "app_user_id": "u1"}}
	if rec := do(h, "POST", "/v1/billing/webhook", "", body); rec.Code != 401 {
		t.Errorf("no secret: %d", rec.Code)
	}
	if rec := do(h, "POST", "/v1/billing/webhook", "rc-secret", body); rec.Code != 200 {
		t.Errorf("with secret: %d %s", rec.Code, rec.Body)
	}
}

func TestCategoryDefaults(t *testing.T) {
	_, h := newTestServer(t)
	rec := do(h, "GET", "/v1/categories/defaults?locale=vi", "", nil)
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), "Ăn uống") {
		t.Fatalf("code=%d body=%s", rec.Code, rec.Body)
	}
}

// TestRoutesMatchOpenAPI keeps docs/openapi.yaml and the route table in step.
func TestRoutesMatchOpenAPI(t *testing.T) {
	b, err := os.ReadFile(filepath.Join("..", "..", "..", "docs", "openapi.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	spec := parseOpenAPIOperations(string(b))
	inCode := map[string]bool{}
	for _, r := range routes {
		inCode[r.pattern] = true
		if !spec[r.pattern] {
			t.Errorf("route %q is not in docs/openapi.yaml", r.pattern)
		}
	}
	for op := range spec {
		if !inCode[op] && !strings.Contains(op, "/v1/sync/") { // sync is 1.1
			t.Errorf("docs/openapi.yaml has %q but no handler", op)
		}
	}
}

// parseOpenAPIOperations reads "METHOD /path" pairs from the paths section
// with plain string handling, so the repo needs no YAML dependency.
func parseOpenAPIOperations(spec string) map[string]bool {
	ops := map[string]bool{}
	inPaths, path := false, ""
	for _, line := range strings.Split(spec, "\n") {
		switch {
		case line == "paths:":
			inPaths = true
		case inPaths && len(line) > 0 && line[0] != ' ' && line[0] != '#':
			inPaths = false
		case inPaths && strings.HasPrefix(line, "  /") && strings.HasSuffix(line, ":"):
			path = strings.TrimSuffix(strings.TrimSpace(line), ":")
		case inPaths && path != "" && strings.HasPrefix(line, "    ") && !strings.HasPrefix(line, "     "):
			m := strings.TrimSuffix(strings.TrimSpace(line), ":")
			switch m {
			case "get", "post", "put", "patch", "delete":
				ops[strings.ToUpper(m)+" "+path] = true
			}
		}
	}
	return ops
}
