package main

// In-game icons for Discord. Shingle knows items and spells by ID; Wowhead's
// tooltip data gives each one's icon name, and Wowhead's image server has
// every icon as a picture. Names are cached on disk, so each is looked up once.

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"
)

const iconImageURL = "https://wow.zamimg.com/images/wow/icons/large/%s.jpg"

var iconNameRe = regexp.MustCompile(`^[a-z0-9_\-]+$`)

type Icons struct {
	mu     sync.Mutex
	path   string
	Names  map[string]string `json:"names"` // "item:13510" -> "inv_potion_62"
	failed map[string]time.Time
	dirty  bool
	fetch  func(url string) ([]byte, int, error)
	logf   func(string, ...any)
	off    bool
}

func LoadIcons(path string, logf func(string, ...any)) *Icons {
	ic := &Icons{path: path, Names: map[string]string{}, failed: map[string]time.Time{}, logf: logf}
	client := &http.Client{Timeout: 10 * time.Second}
	ic.fetch = func(u string) ([]byte, int, error) {
		req, _ := http.NewRequest("GET", u, nil)
		req.Header.Set("User-Agent", "ShingleCompanion/"+Version)
		resp, err := client.Do(req)
		if err != nil {
			return nil, 0, err
		}
		defer resp.Body.Close()
		data, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		return data, resp.StatusCode, err
	}
	if data, err := os.ReadFile(path); err == nil {
		_ = json.Unmarshal(data, ic)
		if ic.Names == nil {
			ic.Names = map[string]string{}
		}
	}
	return ic
}

func (ic *Icons) Save() {
	ic.mu.Lock()
	defer ic.mu.Unlock()
	if !ic.dirty || ic.path == "" {
		return
	}
	if err := os.MkdirAll(filepath.Dir(ic.path), 0o755); err != nil {
		return
	}
	data, _ := json.MarshalIndent(ic, "", " ")
	if writeFileAtomic(ic.path, data, 0o644) == nil {
		ic.dirty = false
	}
}

// Name returns the icon name for an item or spell, looking it up if needed ("" if unknown).
func (ic *Icons) Name(kind string, id int) string {
	if ic == nil || id <= 0 {
		return ""
	}
	key := fmt.Sprintf("%s:%d", kind, id)
	ic.mu.Lock()
	if n, ok := ic.Names[key]; ok {
		ic.mu.Unlock()
		return n
	}
	if t, bad := ic.failed[key]; (bad && time.Since(t) < 30*time.Minute) || ic.off {
		ic.mu.Unlock()
		return ""
	}
	ic.mu.Unlock()

	name := ""
	for _, u := range []string{
		fmt.Sprintf("https://nether.wowhead.com/forever/tooltip/%s/%d", kind, id),
		fmt.Sprintf("https://nether.wowhead.com/tooltip/%s/%d", kind, id),
	} {
		data, status, err := ic.fetch(u)
		if err != nil {
			ic.mu.Lock()
			ic.failed[key] = time.Now()
			ic.mu.Unlock()
			return ""
		}
		if status != 200 {
			continue
		}
		var tip struct {
			Icon string `json:"icon"`
		}
		if json.Unmarshal(data, &tip) == nil {
			n := strings.ToLower(strings.TrimSpace(tip.Icon))
			if iconNameRe.MatchString(n) {
				name = n
				break
			}
		}
	}
	ic.mu.Lock()
	defer ic.mu.Unlock()
	if name == "" {
		ic.failed[key] = time.Now()
		return ""
	}
	ic.Names[key] = name
	ic.dirty = true
	return name
}

// URL of an icon picture by name.
func IconURL(name string) string {
	if name == "" {
		return ""
	}
	return fmt.Sprintf(iconImageURL, name)
}

func (ic *Icons) ItemURL(id int) string  { return IconURL(ic.Name("item", id)) }
func (ic *Icons) SpellURL(id int) string { return IconURL(ic.Name("spell", id)) }
