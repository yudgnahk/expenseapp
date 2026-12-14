// Command devtoken prints an access token for local testing with curl.
// It uses the same JWT_SIGNING_KEY as the server (the dev default if unset).
//
//	TOKEN=$(go run ./cmd/devtoken)
//	curl -H "Authorization: Bearer $TOKEN" ...
package main

import (
	"flag"
	"fmt"
	"os"

	"expenseapp/backend/internal/auth"
	"expenseapp/backend/internal/config"
)

func main() {
	user := flag.String("user", "dev-user", "user id to put in the token")
	flag.Parse()
	cfg, err := config.Load()
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	if cfg.Env == "prod" {
		fmt.Fprintln(os.Stderr, "refusing to mint tokens with APP_ENV=prod")
		os.Exit(1)
	}
	tok, err := auth.NewSigner(cfg.JWTSigningKey, cfg.AccessTokenTTL).Issue(*user, "dev-device")
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Println(tok)
}
