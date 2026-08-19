// Tiny service for the supply-chain POC: build → sign → attest → verify at
// admission. Uses a few real dependencies (router, uuid, structured logging)
// so the SBOM contains a realistic module list, not just stdlib.
package main

import (
	"encoding/json"
	"net/http"
	"os"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
	"github.com/google/uuid"
	"github.com/rs/zerolog"
)

// version is stamped at build time via -ldflags "-X main.version=v0.2.0".
var version = "dev"

func newRouter() *chi.Mux {
	r := chi.NewRouter()
	r.Use(middleware.RequestID)
	r.Use(middleware.Recoverer)

	r.Get("/health", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})
	r.Get("/version", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, map[string]string{"service": "supply-chain-poc", "version": version})
	})
	r.Get("/id", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, map[string]string{"id": uuid.NewString()})
	})

	return r
}

func main() {
	log := zerolog.New(os.Stdout).With().Timestamp().Str("service", "supply-chain-poc").Logger()

	r := newRouter()

	addr := ":" + envOr("PORT", "8080")
	log.Info().Str("addr", addr).Str("version", version).Msg("listening")
	if err := http.ListenAndServe(addr, r); err != nil {
		log.Fatal().Err(err).Msg("server exited")
	}
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(v)
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
