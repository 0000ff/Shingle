package main

// Settings (which Discord channels, who reads them) and state (which messages we posted).

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
)

// A place the sign goes: a Discord channel (webhook) or the web shop (a GitHub gist).
type Target struct {
	Name           string   `json:"name,omitempty"`
	Type           string   `json:"type,omitempty"` // "" or "discord", or "web"
	Webhook        string   `json:"webhook,omitempty"`
	Audience       string   `json:"audience"`                 // "guild" or "public"
	Characters     []string `json:"characters,omitempty"`     // empty = every character with a sign
	GuildDirectory bool     `json:"guildDirectory,omitempty"` // also post guildmates' signs (guild audience only)
	// Discord: "full" lists recipes in the channel; "sign" posts just the sign
	// card with a link to the web shop. Empty: "sign" when a web shop is set up.
	Listing string `json:"listing,omitempty"`
	// web shop
	Token  string `json:"token,omitempty"`  // GitHub token that can write gists
	GistID string `json:"gistId,omitempty"` // made on first publish
}

func (t Target) IsWeb() bool { return t.Type == "web" }

type Config struct {
	WoWPath     string `json:"wowPath,omitempty"`
	LinkBase    string `json:"linkBase"`
	PollSeconds int    `json:"pollSeconds,omitempty"`
	ShopBase    string `json:"shopBase,omitempty"`   // the shop page, e.g. https://you.github.io/Shingle/
	WebOffered  bool   `json:"webOffered,omitempty"` // asked once whether to set up the web shop
	WebGuild    bool   `json:"webGuild,omitempty"`   // web shop moved to guild prices (1.4.1)
	// Windows: run with no window and start with Windows
	Background      bool     `json:"background,omitempty"`
	BackgroundAsked bool     `json:"backgroundAsked,omitempty"`
	Targets         []Target `json:"targets"`

	path string
}

// The web shop's address, for links from Discord ("" if there's no shop yet).
func (c *Config) ShopURL() string {
	for _, t := range c.Targets {
		if t.IsWeb() && t.GistID != "" {
			return ShopURL(c.ShopBase, t.GistID)
		}
	}
	return ""
}

type Posted struct {
	MessageID string `json:"messageId"`
	Hash      string `json:"hash"`
}

// A character's sign: one or more messages, in order.
type PostedChar struct {
	Parts []*Posted `json:"parts"`
	// version 1 kept a single message here
	MessageID string `json:"messageId,omitempty"`
	Hash      string `json:"hash,omitempty"`
}

// State: target key -> character -> its messages
type State struct {
	Messages map[string]map[string]*PostedChar `json:"messages"`
	Web      map[string]string                 `json:"web,omitempty"` // gist id -> hash of what's published
	path     string
}

const defaultLinkBase = "https://www.wowhead.com/forever/"

// The config lives next to the program if a shingle-companion.json is there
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
	return cfg, nil
}

func (c *Config) Save() error {
	if err := os.MkdirAll(filepath.Dir(c.path), 0o755); err != nil {
		return err
	}
	data, _ := json.MarshalIndent(c, "", "  ")
	return writeFileAtomic(c.path, data, 0o600) // webhook URLs and tokens are secrets
}

func (c *Config) Poll() int {
	if c.PollSeconds < 1 {
		return 2
	}
	return c.PollSeconds
}

func LoadState(path string) *State {
	s := &State{Messages: map[string]map[string]*PostedChar{}, Web: map[string]string{}, path: path}
	if data, err := os.ReadFile(path); err == nil {
		_ = json.Unmarshal(data, s)
		if s.Messages == nil {
			s.Messages = map[string]map[string]*PostedChar{}
		}
		if s.Web == nil {
			s.Web = map[string]string{}
		}
		for _, chars := range s.Messages {
			for _, pc := range chars {
				if pc.MessageID != "" && len(pc.Parts) == 0 {
					pc.Parts = []*Posted{{MessageID: pc.MessageID, Hash: pc.Hash}}
				}
				pc.MessageID, pc.Hash = "", ""
			}
		}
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
