// Tiny service for the supply-chain POC: build → sign → attest → verify at
// admission. Two endpoints so the running pod can prove which release it is.
package main

import (
	"encoding/json"
	"log"
	"net/http"
	"os"
)

// version is stamped at build time via -ldflags "-X main.version=v0.1.0".
var version = "dev"

func main() {
	mux := http.NewServeMux()
	mux.HandleFunc("/health", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})
	mux.HandleFunc("/version", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]string{
			"service": "supply-chain-poc",
			"version": version,
		})
	})

	addr := ":" + envOr("PORT", "8080")
	log.Printf("supply-chain-poc %s listening on %s", version, addr)
	log.Fatal(http.ListenAndServe(addr, mux))
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
