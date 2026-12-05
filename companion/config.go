package main

// Settings: where WoW is, the GitHub token, and the gist the shop lives in.

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
)

type Config struct {
	WoWPath     string `json:"wowPath,omitempty"`
	LinkBase    string `json:"linkBase"`
	ShopBase    string `json:"shopBase,omitempty"` // the shop page, e.g. https://you.github.io/Shingle/
	Token       string `json:"token,omitempty"`    // GitHub token that can write gists
	GistID      string `json:"gistId,omitempty"`   // made on the first publish
	PollSeconds int    `json:"pollSeconds,omitempty"`
	// Windows: run with no window and start with Windows
	Background      bool `json:"background,omitempty"`
	BackgroundAsked bool `json:"backgroundAsked,omitempty"`

	// Shingle 1.x kept a list of places to publish (Discord channels and the
	// web shop). Read once to keep the shop's token and link, then dropped.
	Targets []legacyTarget `json:"targets,omitempty"`

	path string
}

type legacyTarget struct {
	Type   string `json:"type,omitempty"`
	Token  string `json:"token,omitempty"`
	GistID string `json:"gistId,omitempty"`
}

// Published: what's in the gist now, so an unchanged shop isn't sent again.
type State struct {
	Hash string `json:"hash,omitempty"`
	path string
}

const defaultLinkBase = "https://www.wowhead.com/forever/"

// The settings live next to the program if a shingle-companion.json is there
// (portable use), otherwise in the user's config folder.
func defaultConfigPath() string {
	if exe, err := os.Executable(); err == nil {
		p := filepath.Join(filepath.Dir(exe), "shingle-companion.json")
		if _, err := os.Stat(p); err == nil {
			return p
		}
	}
	dir, err := os.UserConfigDir()
	if err != nil {
		dir = "."
	}
	return filepath.Join(dir, "Shingle", "config.json")
}

func LoadConfig(path string) (*Config, error) {
	cfg := &Config{LinkBase: defaultLinkBase, path: path}
	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return cfg, nil
	}
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(data, cfg); err != nil {
		return nil, err
	}
	cfg.path = path
	if cfg.LinkBase == "" {
		cfg.LinkBase = defaultLinkBase
	}
	if len(cfg.Targets) > 0 {
		for _, t := range cfg.Targets {
			if t.Type == "web" && cfg.Token == "" {
				cfg.Token, cfg.GistID = t.Token, t.GistID
			}
		}
		cfg.Targets = nil
		if err := cfg.Save(); err != nil {
			return nil, err
		}
	}
	return cfg, nil
}

func (c *Config) Save() error {
	if err := os.MkdirAll(filepath.Dir(c.path), 0o755); err != nil {
		return err
	}
	data, _ := json.MarshalIndent(c, "", "  ")
	return writeFileAtomic(c.path, data, 0o600) // the token is a secret
}

func (c *Config) Poll() int {
	if c.PollSeconds < 1 {
		return 2
	}
	return c.PollSeconds
}

// ShopURL: the address people open ("" until the first publish).
func (c *Config) ShopURL() string { return ShopURL(c.ShopBase, c.GistID) }

func LoadState(path string) *State {
	s := &State{}
	if data, err := os.ReadFile(path); err == nil {
		_ = json.Unmarshal(data, s)
	}
	s.path = path
	return s
}

func (s *State) Save() error {
	if err := os.MkdirAll(filepath.Dir(s.path), 0o755); err != nil {
		return err
	}
	data, _ := json.MarshalIndent(s, "", "  ")
	return writeFileAtomic(s.path, data, 0o600)
}

func writeFileAtomic(path string, data []byte, perm os.FileMode) error {
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, perm); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}
