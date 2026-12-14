// Command server is the ExpenseApp API: one binary, run on Cloud Run.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	_ "time/tzdata" // time zones inside the binary; the runtime image has none

	"expenseapp/backend/internal/config"
	"expenseapp/backend/internal/httpapi"
	"expenseapp/backend/internal/parse"
)

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	cfg, err := config.Load()
	if err != nil {
		log.Error("config", slog.String("error", err.Error()))
		os.Exit(1)
	}

	var provider parse.Provider
	switch cfg.LLMProvider {
	case "claude":
		provider = parse.NewClaudeProvider(cfg.LLMModel, cfg.LLMEffort)
	case "fake":
		provider = parse.FakeProvider{}
	default:
		log.Error("unknown LLM_PROVIDER", slog.String("value", cfg.LLMProvider))
		os.Exit(1)
	}
	log.Info("starting", slog.String("env", cfg.Env), slog.String("port", cfg.Port), slog.String("llm", provider.Name()))

	srv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           httpapi.New(cfg, log, &parse.Service{Provider: provider}).Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      60 * time.Second, // LLM calls on images can take a while
	}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	go func() {
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Error("listen", slog.String("error", err.Error()))
			os.Exit(1)
		}
	}()
	<-ctx.Done()
	// Cloud Run sends SIGTERM and allows 10 seconds.
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	_ = srv.Shutdown(shutdownCtx)
}
