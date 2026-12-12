package cli

import (
	"bytes"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/koltyakov/decide/internal/credentials"
	"github.com/koltyakov/decide/internal/fault"
	"github.com/koltyakov/decide/internal/jev"
	"github.com/koltyakov/decide/internal/testutil"
)

func TestSavedKeyRequiresExplicitEndpointReplacement(t *testing.T) {
	client := testutil.Client(t)
	t.Setenv("DECIDE_API_KEY", "")
	var calls atomic.Int32
	api := testutil.API(t, func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		want := "Bearer first-key"
		if r.URL.Path == "/new/systemone" {
			want = "Bearer replacement-key"
		}
		if r.Header.Get("Authorization") != want {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		testutil.Reply(t, w, jev.Object{"answers": jev.Object{"answer": jev.Object{"noul": 0.8}}})
	})
	first, second := api.URL+"/old/systemone", api.URL+"/new/systemone"
	connect := []string{"providers", "connect", "custom"}
	if _, _, err := execute(t, []byte("first-key"), append(connect, "--key-stdin", "--endpoint", first)...); err != nil {
		t.Fatal(err)
	}
	if _, _, err := execute(t, nil, connect...); err != nil {
		t.Fatal("same endpoint reconnect failed", err)
	}
	before, err := os.ReadFile(client.Credentials.Path)
	if err != nil {
		t.Fatal(err)
	}
	for _, env := range []string{"", "replacement-key"} {
		t.Setenv("DECIDE_API_KEY", env)
		out, _, err := execute(t, []byte("implicit-input"), append(connect, "--endpoint", second)...)
		if fault.Code(err) != fault.Auth || !strings.Contains(err.Error(), "--key-stdin") || out != "" {
			t.Fatalf("endpoint changed without explicit replacement: %s %v", out, err)
		}
	}
	t.Setenv("DECIDE_API_KEY", "")
	t.Setenv("DECIDE_ENDPOINT", second)
	for _, args := range [][]string{
		{"providers", "test", "custom"}, {"models"}, {"noul", "--instructions", "Q?", "--state", "text"},
	} {
		if _, _, err := execute(t, nil, args...); fault.Code(err) != fault.Auth {
			t.Fatalf("override reused stored key: %v %v", args, err)
		}
	}
	out, _, err := execute(t, nil, "providers", "status")
	if err != nil || !strings.Contains(out, `"ready":false`) || strings.Contains(out, "first-key") {
		t.Fatalf("incorrect status: %s %v", out, err)
	}
	recipe := writeRecipe(t, `{"questions":{"answer":{"type":"noul"}}}`)
	out, _, err = execute(t, []byte("\"one\"\n"), "batch", recipe)
	if fault.Code(err) != fault.Batch || !strings.Contains(out, `"code":3`) || calls.Load() != 2 {
		t.Fatalf("unexpected calls after mismatch: %d %s %v", calls.Load(), out, err)
	}
	if _, _, err = execute(t, []byte("invalid-key"), append(connect, "--key-stdin")...); fault.Code(err) != fault.Auth {
		t.Fatal("invalid replacement succeeded", err)
	}
	if after, err := os.ReadFile(client.Credentials.Path); err != nil || !bytes.Equal(before, after) {
		t.Fatal("failed or implicit replacement changed the store")
	}
	if _, _, err = execute(t, []byte("replacement-key"), append(connect, "--key-stdin")...); err != nil {
		t.Fatal(err)
	}
	t.Setenv("DECIDE_ENDPOINT", "")
	if _, _, err = execute(t, nil, "providers", "test"); err != nil || calls.Load() != 5 {
		t.Fatalf("new saved route failed: calls=%d err=%v", calls.Load(), err)
	}
	if _, _, err = execute(t, nil, "providers", "test", "--endpoint", first); fault.Code(err) != fault.Auth || calls.Load() != 5 {
		t.Fatal("replacement key sent to previous route", err)
	}
}

func TestInvalidEndpointsAreNotPrintedOrInstalled(t *testing.T) {
	client := testutil.Client(t)
	project := t.TempDir()
	for _, endpoint := range []string{
		"https://private-value:pass@example.org/systemone", "https://example.org/systemone?key=private-value",
		"https://example.org/systemone#private-value", "http://private-value.example.org/systemone",
	} {
		t.Setenv("DECIDE_ENDPOINT", endpoint)
		out, diagnostic, err := execute(t, nil, "providers", "status", "custom")
		if err != nil || !strings.Contains(out, `"ready":false`) || !strings.Contains(out, `"configurationError"`) || strings.Contains(out+diagnostic, "private-value") {
			t.Fatalf("invalid status: %s %s %v", out, diagnostic, err)
		}
		for _, args := range [][]string{
			{"providers", "connect", "custom", "--key-stdin"},
			{"install-mcp", "codex", "--project", project, "--endpoint", endpoint},
		} {
			out, diagnostic, err := execute(t, []byte("dummy-key"), args...)
			if fault.Code(err) != fault.Usage || out != "" || strings.Contains(diagnostic+err.Error(), "private-value") {
				t.Fatalf("invalid endpoint accepted or printed: %s %s %v", out, diagnostic, err)
			}
		}
	}
	for _, path := range []string{client.Credentials.Path, filepath.Join(project, ".codex")} {
		if _, err := os.Stat(path); !os.IsNotExist(err) {
			t.Fatalf("invalid endpoint caused a write at %s", path)
		}
	}
}

func TestNewProviderConnectionLifecycle(t *testing.T) {
	for _, name := range []string{"digitalocean", "cloudflare", "aimlapi", "clef", "openrouter", "opencode", "opencode-go", "llmgateway", "ngrok"} {
		t.Run(name, func(t *testing.T) {
			client := testutil.Client(t)
			provider, _ := jev.Lookup(name)
			t.Setenv(provider.KeyEnv, "")
			var calls atomic.Int32
			s := testutil.API(t, func(w http.ResponseWriter, r *http.Request) {
				calls.Add(1)
				if r.Header.Get("Authorization") != "Bearer connection-private-key" {
					t.Error("connection didn't use the entered key")
				}
				if name == "digitalocean" {
					if r.Method != http.MethodGet || r.URL.Path != "/v1/models" {
						t.Error("DigitalOcean connection should use model discovery")
					}
					testutil.Reply(t, w, jev.Object{"data": []any{jev.Object{"id": provider.Model}}})
					return
				}
				payload, _ := testutil.Request(t, r)
				if payload["model"] != provider.Model {
					t.Error("wrong provider default model")
				}
				if name == "cloudflare" {
					payload = payload["input"].(map[string]any)
				}
				if payload["state"] != "connection test" {
					t.Error("missing native connection probe")
				}
				result := jev.Object{"answers": jev.Object{"answer": jev.Object{"type": "noul", "noul": 0.9}}}
				if name == "cloudflare" || name == "clef" {
					result = jev.Object{"success": true, "result": result}
				}
				testutil.Reply(t, w, result)
			})
			endpoint := s.URL + "/v1/systemone"
			if name == "aimlapi" {
				endpoint = s.URL + "/v1/decisions"
			}
			if name == "cloudflare" {
				endpoint = s.URL + "/v4/accounts/test/ai/run"
			}
			if name == "openrouter" {
				endpoint = s.URL + "/api/alpha/decisions"
			}
			out, diagnostic, err := execute(t, []byte("connection-private-key"), "providers", "connect", name, "--key-stdin", "--endpoint", endpoint)
			if err != nil || strings.Contains(out+diagnostic, "connection-private-key") {
				t.Fatalf("%s %s %v", out, diagnostic, err)
			}
			saved, err := client.Credentials.Connections()
			if err != nil || saved.Default != name || saved.Providers[name].Endpoint != endpoint {
				t.Fatalf("%+v %v", saved, err)
			}
			before := calls.Load()
			out, _, err = execute(t, nil, "providers", "status", name)
			if err != nil || calls.Load() != before || strings.Contains(out, "connection-private-key") {
				t.Fatalf("status contacted API or exposed a key: %s %v", out, err)
			}
			var status jev.Object
			if err = json.Unmarshal([]byte(out), &status); err != nil {
				t.Fatal(err)
			}
			if status["family"] != provider.Family || status["model"] != provider.Model || status["ready"] != true || status["capabilities"] == nil {
				t.Fatal("incorrect provider status", status)
			}
			if _, _, err = execute(t, nil, "providers", "test", name); err != nil {
				t.Fatal(err)
			}
			if calls.Load() != before+1 {
				t.Error("provider verification did not use the saved connection exactly once")
			}
		})
	}
}

func TestProviderListDistinguishesJevAndClef(t *testing.T) {
	_ = testutil.Client(t)
	out, _, err := execute(t, nil, "providers", "list")
	if err != nil {
		t.Fatal(err)
	}
	var listing struct {
		Providers []jev.Object `json:"providers"`
	}
	if err = json.Unmarshal([]byte(out), &listing); err != nil {
		t.Fatal(err)
	}
	seen := map[string]jev.Object{}
	for _, row := range listing.Providers {
		seen[row["provider"].(string)] = row
	}
	if len(seen) != len(jev.Providers()) || seen["cloudflare"]["family"] != "jev" || seen["cloudflare"]["defaultModel"] != "typesafe/jev" || seen["clef"]["family"] != "clef" {
		t.Fatal(out)
	}
	if seen["digitalocean"]["capabilities"].(map[string]any)["images"] != "none" || seen["aimlapi"]["capabilities"].(map[string]any)["images"] != "base64" {
		t.Fatal("incorrect image capabilities", out)
	}
}

func TestLegacyCloudflareClefConnectionFailsWithoutMutation(t *testing.T) {
	client := testutil.Client(t)
	if err := client.Credentials.SaveConnection("cloudflare", "old-key", credentials.Connection{Model: "clef-flash"}); err != nil {
		t.Fatal(err)
	}
	before, _ := os.ReadFile(client.Credentials.Path)
	out, _, err := execute(t, nil, "noul", "--instructions", "Q?", "--state", "text")
	after, _ := os.ReadFile(client.Credentials.Path)
	if fault.Code(err) != fault.Usage || out != "" || !strings.Contains(err.Error(), "--provider clef") || string(before) != string(after) {
		t.Fatalf("legacy connection silently reinterpreted: %s %v", out, err)
	}
}
