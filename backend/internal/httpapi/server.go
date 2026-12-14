// Package httpapi is the HTTP layer. Routes follow docs/openapi.yaml; change
// that file first, in its own task, then the handlers (see AGENTS.md).
package httpapi

import (
	"log/slog"
	"net/http"

	"expenseapp/backend/internal/auth"
	"expenseapp/backend/internal/config"
	"expenseapp/backend/internal/parse"
)

type Server struct {
	cfg    config.Config
	log    *slog.Logger
	signer *auth.Signer
	parser *parse.Service
}

func New(cfg config.Config, log *slog.Logger, parser *parse.Service) *Server {
	return &Server{
		cfg:    cfg,
		log:    log,
		signer: auth.NewSigner(cfg.JWTSigningKey, cfg.AccessTokenTTL),
		parser: parser,
	}
}

// route is one entry in the API table. Public routes need no access token.
type route struct {
	pattern string // Go 1.22 ServeMux pattern: "METHOD /path"
	public  bool
	handler func(*Server, http.ResponseWriter, *http.Request)
}

// routes is the single list of endpoints. A test checks it against docs/openapi.yaml.
var routes = []route{
	{"GET /healthz", true, (*Server).handleHealth},

	{"POST /v1/auth/apple", true, notImplemented("week 2: verify Apple identity token, issue tokens")},
	{"POST /v1/auth/refresh", true, notImplemented("week 2: rotate refresh token")},
	{"POST /v1/auth/logout", false, notImplemented("week 2: revoke this device's refresh token")},

	{"GET /v1/me", false, notImplemented("week 2")},
	{"PATCH /v1/me", false, notImplemented("week 2")},
	{"DELETE /v1/me", false, notImplemented("week 7: delete account + Apple token revoke")},

	{"POST /v1/attest/challenge", false, notImplemented("week 3: App Attest")},
	{"POST /v1/attest/verify", false, notImplemented("week 3: App Attest")},

	{"POST /v1/parse", false, (*Server).handleParse},
	{"POST /v1/parse/feedback", false, notImplemented("week 6")},
	{"GET /v1/usage", false, notImplemented("week 3: quota")},

	{"GET /v1/fx", true, notImplemented("week 2: daily FX rates")},
	{"GET /v1/categories/defaults", true, (*Server).handleCategoryDefaults},

	{"POST /v1/billing/webhook", true, (*Server).handleBillingWebhook},
}

// Handler returns the full middleware-wrapped handler.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	for _, r := range routes {
		h := http.Handler(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) { r.handler(s, w, req) }))
		if !r.public {
			h = s.requireAuth(h)
		}
		mux.Handle(r.pattern, h)
	}
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		writeError(w, http.StatusNotFound, "not_found", "no such endpoint")
	})
	return requestID(s.recoverer(s.requestLog(mux)))
}
