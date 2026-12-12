package credentials

import (
	"fmt"
	"net"
	"net/url"
	"os"
	"strings"

	"github.com/koltyakov/decide/internal/fault"
)

// ValidateEndpoint never includes the supplied URL in diagnostics.
func ValidateEndpoint(endpoint string) error {
	u, err := url.Parse(endpoint)
	if err != nil || u.Hostname() == "" || u.User != nil || strings.ContainsAny(endpoint, "?#") || (u.Scheme != "https" && u.Scheme != "http") {
		return fault.New(fault.Usage, "endpoint must be an absolute HTTPS URL without credentials, query, or fragment")
	}
	if u.Scheme == "http" {
		ip := net.ParseIP(u.Hostname())
		if u.Hostname() != "localhost" && (ip == nil || !ip.IsLoopback()) {
			return fault.New(fault.Usage, "HTTP endpoints are allowed only on loopback; use HTTPS")
		}
	}
	return nil
}

// Target identifies the decision endpoint, including for its derived model catalog.
// Older stores recorded only overrides. Their implicit keys are valid only for
// a fixed provider default, never for a URL supplied by the environment.
type Target struct {
	Provider, KeyEnv, Endpoint, DefaultEndpoint string
}

func (t Target) check(saved Connection) error {
	bound := saved.KeyEndpoint
	if bound == "" {
		bound = saved.Endpoint
	}
	if bound == "" {
		bound = t.DefaultEndpoint
	}
	if bound == "" || bound != t.Endpoint {
		return fault.New(fault.Auth, "saved API key belongs to a different endpoint; use providers connect with --key-stdin to replace it")
	}
	return nil
}

// KeyFor allows a process credential to override the stored key for this call.
func (s Store) KeyFor(t Target) (key, source string, err error) {
	key, source, err = s.lookupTarget(t, false)
	if err == nil && key == "" {
		err = fault.New(fault.Auth, fmt.Sprintf("%s API key missing; set %s or run decide providers connect %s", t.Provider, t.KeyEnv, t.Provider))
	}
	return key, source, err
}

// ConnectionKey checks the stored binding even if an environment key would
// mask it during verification. A missing key allows connect to prompt for one.
func (s Store) ConnectionKey(t Target) (key, source string, err error) {
	return s.lookupTarget(t, true)
}

func (s Store) lookupTarget(t Target, connecting bool) (key, source string, err error) {
	env := strings.TrimSpace(os.Getenv(t.KeyEnv))
	if !connecting && env != "" {
		return env, "environment", nil
	}
	// Read the binding and key from the same atomic store snapshot.
	root, keys, err := s.load()
	if err != nil {
		return "", "", err
	}
	if key = strings.TrimSpace(keys[t.Provider]); key != "" {
		c, err := connections(root)
		if err != nil {
			return "", "", err
		}
		if err := t.check(c.Providers[t.Provider]); err != nil {
			return "", "", err
		}
		source = "store"
	}
	if env != "" {
		return env, "environment", nil
	}
	return key, source, nil
}
