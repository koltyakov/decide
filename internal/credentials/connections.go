package credentials

import (
	"encoding/json"
	"strings"

	"github.com/koltyakov/decide/internal/fault"
	"github.com/koltyakov/decide/internal/store"
)

type Connection struct {
	Endpoint string `json:"endpoint,omitempty"`
	Model    string `json:"model,omitempty"`
	// Keep the verified URL separate from overrides, since some providers
	// derive the endpoint from the current account and model.
	KeyEndpoint string `json:"keyEndpoint,omitempty"`
}

type Connections struct {
	Default   string                `json:"defaultProvider,omitempty"`
	Providers map[string]Connection `json:"connections"`
	// Presence is independent of saved settings and endpoint eligibility.
	StoredKeys map[string]bool `json:"-"`
}

func connections(root map[string]json.RawMessage) (Connections, error) {
	c := Connections{Providers: map[string]Connection{}}
	if value, ok := root["defaultProvider"]; ok {
		if json.Unmarshal(value, &c.Default) != nil {
			return c, fault.New(fault.Auth, "invalid saved default provider")
		}
	}
	if value, ok := root["connections"]; ok {
		if json.Unmarshal(value, &c.Providers) != nil || c.Providers == nil {
			return c, fault.New(fault.Auth, "invalid saved provider connections")
		}
	}
	return c, nil
}

func (s Store) Connections() (Connections, error) {
	root, keys, err := s.load()
	if err != nil {
		return Connections{}, err
	}
	c, err := connections(root)
	if err != nil {
		return Connections{}, err
	}
	c.StoredKeys = make(map[string]bool, len(keys))
	for name, key := range keys {
		c.StoredKeys[name] = strings.TrimSpace(key) != ""
	}
	return c, nil
}

// SaveConnection stores a fixed override or a provider's implicit default.
func (s Store) SaveConnection(name, key string, connection Connection) error {
	target := Target{Provider: name, Endpoint: connection.Endpoint}
	if target.Endpoint == "" {
		return s.saveConnection(target, key, connection)
	}
	return s.SaveVerified(target, key, connection)
}

// SaveVerified commits the verified route, settings and first default together.
// Only an explicitly entered replacement key can change an existing binding.
func (s Store) SaveVerified(target Target, key string, connection Connection) error {
	if connection.Endpoint != "" && connection.Endpoint != target.Endpoint {
		return fault.New(fault.Usage, "connection endpoint differs from the verified endpoint")
	}
	if err := ValidateEndpoint(target.Endpoint); err != nil {
		return err
	}
	return s.saveConnection(target, key, connection)
}

func (s Store) saveConnection(target Target, key string, connection Connection) error {
	name := target.Provider
	key = strings.TrimSpace(key)
	if strings.ContainsAny(key, "\r\n") {
		return fault.New(fault.Usage, "API key must be one line")
	}
	return s.editConnections(func(c *Connections, keys map[string]string) error {
		if key != "" {
			keys[name] = key
		} else if keys[name] != "" {
			// Recheck after verification in case another process reconnected.
			if err := target.check(c.Providers[name]); err != nil {
				return err
			}
		}
		connection.KeyEndpoint = ""
		if keys[name] != "" {
			connection.KeyEndpoint = target.Endpoint
		}
		c.Providers[name] = connection
		if c.Default == "" {
			c.Default = name
		}
		return nil
	})
}

func (s Store) Use(name string) error {
	return s.editConnections(func(c *Connections, _ map[string]string) error {
		c.Default = name
		return nil
	})
}

func (s Store) Disconnect(name string) error {
	return s.editConnections(func(c *Connections, keys map[string]string) error {
		delete(c.Providers, name)
		delete(keys, name)
		if c.Default == name {
			c.Default = ""
		}
		return nil
	})
}

func (s Store) editConnections(edit func(*Connections, map[string]string) error) error {
	unlock, err := store.Lock(s.Path)
	if err != nil {
		return err
	}
	defer unlock()
	root, keys, err := s.load()
	if err != nil {
		return err
	}
	c, err := connections(root)
	if err != nil {
		return err
	}
	if err := edit(&c, keys); err != nil {
		return err
	}
	root["defaultProvider"], err = json.Marshal(c.Default)
	if err != nil {
		return err
	}
	root["connections"], err = json.Marshal(c.Providers)
	if err != nil {
		return err
	}
	root["providers"], err = json.Marshal(keys)
	if err != nil {
		return err
	}
	b, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return store.Write(s.Path, append(b, '\n'))
}
