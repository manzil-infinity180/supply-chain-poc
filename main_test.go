package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
)

func TestHealth(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/health", nil)
	rec := httptest.NewRecorder()

	newRouter().ServeHTTP(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("health = %d, want 200", rec.Code)
	}
	if got := rec.Body.String(); got != "ok" {
		t.Fatalf("health body = %q, want %q", got, "ok")
	}
}

func TestVersion(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/version", nil)
	rec := httptest.NewRecorder()

	newRouter().ServeHTTP(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("version = %d, want 200", rec.Code)
	}
	var body map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("version body is not JSON: %v", err)
	}
	if body["service"] != "supply-chain-poc" {
		t.Fatalf("version service = %q, want %q", body["service"], "supply-chain-poc")
	}
	if body["version"] == "" {
		t.Fatal("version field is empty")
	}
}

func TestID(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/id", nil)
	rec := httptest.NewRecorder()

	newRouter().ServeHTTP(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("id = %d, want 200", rec.Code)
	}
	var body map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("id body is not JSON: %v", err)
	}
	if _, err := uuid.Parse(body["id"]); err != nil {
		t.Fatalf("id %q is not a valid UUID: %v", body["id"], err)
	}
}
