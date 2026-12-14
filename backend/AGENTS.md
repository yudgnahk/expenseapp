# Backend (Go)

A modular monolith for Cloud Run (asia-southeast1). Standard library `net/http`
routing, `slog` logging, Postgres with goose migrations. sqlc + pgx arrive with
the first real queries (week 2-3).

## Layout

| Package | Job |
|---|---|
| `cmd/server` | Entry point. Wires config, logger, parser, HTTP server. |
| `cmd/eval` | Runs `eval/cases` against the rules or the LLM. |
| `cmd/devtoken` | Prints a dev access token. Refuses in prod. |
| `internal/config` | Every env var, with dev defaults. Fails fast in prod if a secret is missing. |
| `internal/httpapi` | Routes (one table in `server.go`), middleware, handlers. |
| `internal/parse` | Rule parser, `Provider` interface, Claude provider, fake provider, validation. |
| `internal/auth` | Access tokens (REVIEW GATE 4). |
| `internal/billing` | RevenueCat webhook (REVIEW GATE 4). |
| `internal/categories` | Default categories, same keys as the app. |
| `db/migrations` | goose SQL migrations (REVIEW GATE 4). Never edit one that has run in prod. |

## Rules

- New route: add it to `docs/openapi.yaml` and to the `routes` table. Unbuilt routes return 501 `not_implemented`.
- Errors use the envelope `{"error": {"code", "message"}}`. Codes are snake_case and stable.
- The LLM sits behind `parse.Provider`. Swapping models is config (`LLM_MODEL`), not code.
  Everything the model returns goes through `parse.Validate`; never trust it raw.
- Rules first: `/v1/parse` only calls the LLM when `ParseQuickText` can't read the text.
- Tests use the fake provider. Nothing in `go test` may call a paid API.
- Env vars are listed in `.env.example`. Add new ones there and in `internal/config`.
