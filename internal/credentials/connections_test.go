package credentials

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/koltyakov/decide/internal/fault"
)

func TestVerifiedBindingAndConcurrentReconnect(t *testing.T) {
	s := Store{Path: filepath.Join(t.TempDir(), "credentials.json")}
	t.Setenv("TEST_KEY", "")
	a := Target{Provider: "cloudflare", KeyEnv: "TEST_KEY", Endpoint: "https://example.org/account-a"}
	b := a
	b.Endpoint = "https://example.org/account-b"
	if err := s.SaveVerified(a, "first", Connection{}); err != nil {
		t.Fatal(err)
	}
	if _, _, err := s.KeyFor(b); fault.Code(err) != fault.Auth {
		t.Fatal("implicit account change reused stored key", err)
	}
	t.Setenv("TEST_KEY", "temporary")
	if key, source, err := s.KeyFor(b); err != nil || key != "temporary" || source != "environment" {
		t.Fatal("temporary environment override failed", err)
	}
	if err := s.SaveVerified(b, "second", Connection{}); err != nil {
		t.Fatal(err)
	}
	if err := s.SaveVerified(a, "", Connection{}); fault.Code(err) != fault.Auth {
		t.Fatal("stale verification changed the binding", err)
	}
	t.Setenv("TEST_KEY", "")
	if key, _, err := s.KeyFor(b); err != nil || key != "second" {
		t.Fatal("replacement was not preserved", err)
	}
}

func TestLegacyKeyOnlyMatchesFixedDefault(t *testing.T) {
	s := Store{Path: filepath.Join(t.TempDir(), "credentials.json")}
	t.Setenv("TEST_KEY", "")
	if err := os.WriteFile(s.Path, []byte(`{"providers":{"official":"legacy"}}`), 0600); err != nil {
		t.Fatal(err)
	}
	target := Target{Provider: "official", KeyEnv: "TEST_KEY", DefaultEndpoint: "https://example.org/systemone"}
	target.Endpoint = target.DefaultEndpoint
	if key, _, err := s.KeyFor(target); err != nil || key != "legacy" {
		t.Fatal("legacy default no longer works", err)
	}
	target.Endpoint = "https://override.example.org/systemone"
	if _, _, err := s.KeyFor(target); fault.Code(err) != fault.Auth {
		t.Fatal("legacy key followed override", err)
	}
}

func TestConnectionLifecycle(t *testing.T) {
	s := Store{Path: filepath.Join(t.TempDir(), "credentials.json")}
	if err := s.SaveConnection("custom", "key", Connection{Endpoint: "https://example.com/v1/systemone", Model: "model"}); err != nil {
		t.Fatal(err)
	}
	if err := s.SaveConnection("official", "other", Connection{}); err != nil {
		t.Fatal(err)
	}
	c, err := s.Connections()
	if err != nil || c.Default != "custom" || len(c.Providers) != 2 {
		t.Fatalf("%v %v", c, err)
	}
	if err = s.Use("official"); err != nil {
		t.Fatal(err)
	}
	if err = s.Disconnect("official"); err != nil {
		t.Fatal(err)
	}
	c, err = s.Connections()
	if err != nil || c.Default != "" || len(c.Providers) != 1 {
		t.Fatalf("%v %v", c, err)
	}
	if _, _, err = s.Get("official", "UNSET_DECIDE_TEST_KEY"); err == nil {
		t.Fatal("disconnected key retained")
	}
	if key, _, err := s.Get("custom", "UNSET_DECIDE_TEST_KEY"); err != nil || key != "key" {
		t.Fatal("another connection was damaged")
	}
}
