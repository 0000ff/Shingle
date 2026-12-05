package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

const now = 1796400000

func loadFixture(t *testing.T) *DB {
	t.Helper()
	data, err := os.ReadFile("testdata/Shingle.lua")
	if err != nil {
		t.Fatal(err)
	}
	vars, err := ParseSavedVariables(string(data))
	if err != nil {
		t.Fatal(err)
	}
	return LoadDB(vars)
}

func TestParser(t *testing.T) {
	vars, err := ParseSavedVariables(`
X = {
["a"] = "q\"uote\\ \n \65",
[3] = -1.5e2,
["t"] = true, ["n"] = nil,
1, -- [1]
nil, -- [2]
"x", -- [3]
key = 0x1F,
}
Y = "two"`)
	if err != nil {
		t.Fatal(err)
	}
	x := tbl(vars["X"])
	if str(x["a"]) != "q\"uote\\ \n A" {
		t.Errorf("string escapes: %q", x["a"])
	}
	if num(x["1"]) != 1 || str(x["3"]) != "x" {
		t.Errorf("positional: %v", x)
	}
	if num(x["key"]) != 31 || x["t"] != true {
		t.Errorf("hex/bool: %v", x)
	}
	if str(vars["Y"]) != "two" {
		t.Errorf("second variable")
	}
	if _, err := ParseSavedVariables(`X = { ["a"] = `); err == nil {
		t.Error("truncated file should fail")
	}
}

func TestModel(t *testing.T) {
	db := loadFixture(t)
	c := db.Chars["Shadow Cabinet"]
	if c == nil || c.Level != 60 || c.ClassFile != "MAGE" || c.RuleGuild != "Your mats, free for guildies" {
		t.Fatalf("char: %+v", c)
	}
	if got := c.ProfList(); strings.Join(got, ",") != "Alchemy,Engineering,Herbalism" {
		t.Errorf("prof order %v", got)
	}
	if db.Chars["Triffid Md"].HasSign() {
		t.Error("hidden sign")
	}
	if db.Guild["Kael Dawn"].Note != `Weapon "crafter" \ smith` {
		t.Errorf("peer note %q", db.Guild["Kael Dawn"].Note)
	}
	for in, want := range map[string]string{"15": "15g", "2.5 g": "2.5g", "free": "free", "": "", "1e5": "1e5", "10G": "10g"} {
		if got := FormatPrice(in); got != want {
			t.Errorf("FormatPrice(%q)=%q want %q", in, got, want)
		}
	}
}

func allJSON(v any) string {
	var b strings.Builder
	enc := json.NewEncoder(&b)
	enc.SetEscapeHTML(false)
	enc.Encode(v)
	return b.String()
}

func fakeIcons() *Icons {
	ic := &Icons{Names: map[string]string{}, failed: map[string]time.Time{}}
	ic.fetch = func(u string) ([]byte, int, error) {
		if strings.Contains(u, "/item/13510") {
			return []byte(`{"name":"Flask of the Titans","quality":1,"icon":"inv_potion_62"}`), 200, nil
		}
		if strings.Contains(u, "/item/12360") && strings.Contains(u, "/forever/") {
			return []byte(`{"error":"not found"}`), 404, nil
		}
		if strings.Contains(u, "/item/12360") {
			return []byte(`{"icon":"inv_misc_stonetablet_05"}`), 200, nil
		}
		return []byte(`{}`), 404, nil
	}
	return ic
}

func TestLevelTag(t *testing.T) {
	if levelTag(50) != "`50`" || levelTag(8) != "`\u20078`" || levelTag(0) != "`--`" {
		t.Errorf("%q %q %q", levelTag(50), levelTag(8), levelTag(0))
	}
}

func TestShortEffect(t *testing.T) {
	cases := map[string]string{
		"Use: Raises maximum health by 1200 for 2 hours. Only one flask's effect can be active at a time.": "+1200 max health · 2 hours",
		"Use: Increases spell damage by up to 20 for 30 min.":                                              "+20 spell damage · 30 min",
		"Use: Increases Agility by 25 and chance to get a critical hit by 2% for 1 hour.":                  "+25 Agility & +2% crit · 1 hour",
		"Use: Increases armor by 250 for 1 |4hour:hrs;.":                                                   "+250 armor · 1 hour",
		"Use: Increases armor by 2,000 for 2 min.":                                                         "+2,000 armor · 2 min",
		"Use: Allows the Imbiber to breathe water for 30 min.":                                             "Allows the Imbiber to breathe water · 30 min",
		"Use: Restores 700 to 900 mana.":                                                                   "Restores 700–900 mana",
		"Use: Increases Rage by 30 to 60.":                                                                 "+30–60 Rage",
		"Use: Slightly increases your stealth detection for 10 min.":                                       "Slightly increases your stealth detection · 10 min",
		"Use: Regenerate 6 health every 5 sec for 1 |4hour:hrs;.":                                          "Regenerate 6 health every 5 sec · 1 hour",
		"Equip: Increases your chance to hit by 1%.":                                                       "Equip: +1% chance to hit",
		"\"Crafted by alchemists.\"":                                                                       "",
	}
	for in, want := range cases {
		if got := ShortEffect([]string{"Requires Level 40", in}, false); got != want {
			t.Errorf("%q\n  got  %q\n  want %q", in, got, want)
		}
	}
	if got := ShortEffect([]string{"Permanently enchant gloves to +7 Herbalism."}, true); got != "Permanently enchant gloves to +7 Herbalism" {
		t.Errorf("enchant: %q", got)
	}
}

func TestRender(t *testing.T) {
	db := loadFixture(t)
	c := db.Chars["Shadow Cabinet"]
	pub := RenderMessages(c, db, RenderOpts{Audience: "public", LinkBase: defaultLinkBase, Trigger: "!craft", Now: now, Icons: fakeIcons()})
	guild := RenderMessages(c, db, RenderOpts{Audience: "guild", LinkBase: defaultLinkBase, Trigger: "!craft", Now: now})
	if len(pub) != 1 || len(pub[0].Embeds) != 3 {
		t.Fatalf("public: want header + 2 heading cards, got %d/%d\n%s", len(pub), len(pub[0].Embeds), indent(pub))
	}
	p, g := allJSON(pub), allJSON(guild)
	for _, want := range []string{
		"Free with your mats unless specified",
		"classicon_mage", "⚗️ Flasks", "⚗️ Other",
		"`50` **[Flask of the Titans](https://www.wowhead.com/forever/item=13510)** — +1200 max health · 2 hours  `25g`",
		"↳ *30 Gromsblood · 10 Stonescale Oil · 1 Black Lotus · 1 item 8925*",
		"`--` **[Transmute: Arcanite](https://www.wowhead.com/forever/item=12360)**  `tip`",
	} {
		if !strings.Contains(p, want) {
			t.Errorf("public sign missing %s", want)
		}
	}
	for _, bad := range []string{"Mongoose", "free for guildies", "15g", "Minor Healing", "your mats"} {
		if strings.Contains(strings.ReplaceAll(p, "Free with your mats", ""), bad) {
			t.Errorf("public sign shows %q", bad)
		}
	}
	for _, want := range []string{"`15g`", "Mongoose](https://www.wowhead.com/forever/item=13452)** 🔒", "free for guildies"} {
		if !strings.Contains(g, want) {
			t.Errorf("guild sign missing %q", want)
		}
	}
	// game categories in the window's order; unknown categories last
	if strings.Index(p, "⚗️ Flasks") > strings.Index(p, "⚗️ Other") {
		t.Error("category order")
	}
	// headings by role instead
	db.Headings = "role"
	role := allJSON(RenderMessages(c, db, RenderOpts{Audience: "guild", Now: now}))
	for _, want := range []string{"🛡️ Tanking & survival", "⚔️ Physical damage", "✨ Transmutes"} {
		if !strings.Contains(role, want) {
			t.Errorf("role headings missing %q", want)
		}
	}
	if strings.Index(role, "🛡️ Tanking") > strings.Index(role, "✨ Transmutes") {
		t.Error("role heading order")
	}
	db.Headings = ""
	last := pub[0].Embeds[len(pub[0].Embeds)-1]
	if last.Footer == nil || last.Timestamp != time.Unix(1796400000, 0).UTC().Format(time.RFC3339) {
		t.Errorf("footer/timestamp on the last card")
	}
	t.Logf("public sign:\n%s", indent(pub))
}

func TestIconsFallback(t *testing.T) {
	ic := fakeIcons()
	if ic.Name("item", 13510) != "inv_potion_62" || ic.Name("item", 12360) != "inv_misc_stonetablet_05" {
		t.Errorf("icons: %v", ic.Names)
	}
	if ic.Name("item", 1) != "" {
		t.Error("unknown icon")
	}
}

func TestRenderFitsLimits(t *testing.T) {
	db := loadFixture(t)
	c := db.Chars["Shadow Cabinet"]
	p := c.Profs["Alchemy"]
	for i := 0; i < 120; i++ {
		id := 90000 + i
		p.Recipes[id] = &Recipe{ID: id, Name: "Extraordinarily Long Potion Name Number " + itoa(i), Item: 1000 + i, Diff: 1,
			Group: groups[i%len(groups)].Key, Reagents: []Reagent{{1, 2}, {3, 4}, {5, 6}, {7, 8}, {9, 10}}}
		db.Items[1000+i] = &ItemInfo{Name: "Potion", Quality: 2, Fx: []string{strings.Repeat("Use: a long effect text. ", 20)}}
		c.Offers[id] = &Offer{Star: true, Guild: "1", Pub: "2", Mats: "incl"}
	}
	msgs := RenderMessages(c, db, RenderOpts{Audience: "guild", LinkBase: defaultLinkBase, Now: now})
	for _, m := range msgs {
		if len(m.Embeds) > 10 || messageSize(m) > 6000 {
			t.Fatalf("message too big: %d cards, %d chars", len(m.Embeds), messageSize(m))
		}
		for _, e := range m.Embeds {
			if len([]rune(e.Description)) > 4096 {
				t.Fatal("description too long")
			}
		}
	}
	t.Logf("%d messages", len(msgs))
}

func itoa(i int) string { return strings.TrimSpace(strings.Repeat(" ", 0) + jsonNum(i)) }
func jsonNum(i int) string {
	b, _ := json.Marshal(i)
	return string(b)
}
func indent(v any) string {
	b, _ := json.MarshalIndent(v, "", "  ")
	return string(b)
}

// a fake Discord
type fakeDiscord struct {
	mu       sync.Mutex
	msgs     map[string]map[string]any
	nextID   int
	calls    []string
	limitOne bool
}

func (f *fakeDiscord) handler(w http.ResponseWriter, r *http.Request) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls = append(f.calls, r.Method+" "+r.URL.Path)
	if f.limitOne {
		f.limitOne = false
		w.WriteHeader(429)
		io.WriteString(w, `{"retry_after": 0.01}`)
		return
	}
	body, _ := io.ReadAll(r.Body)
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	switch {
	case r.Method == "GET":
		io.WriteString(w, `{"name":"Shingle","channel_id":"1"}`)
	case r.Method == "POST":
		f.nextID++
		id := jsonNum(f.nextID)
		var m map[string]any
		json.Unmarshal(body, &m)
		f.msgs[id] = m
		io.WriteString(w, `{"id":"`+id+`"}`)
	case r.Method == "PATCH" || r.Method == "DELETE":
		id := parts[len(parts)-1]
		if _, ok := f.msgs[id]; !ok {
			w.WriteHeader(404)
			io.WriteString(w, `{"message":"Unknown Message","code":10008}`)
			return
		}
		if r.Method == "DELETE" {
			delete(f.msgs, id)
			w.WriteHeader(204)
			return
		}
		var m map[string]any
		json.Unmarshal(body, &m)
		f.msgs[id] = m
		io.WriteString(w, `{"id":"`+id+`"}`)
	}
}

func TestSync(t *testing.T) {
	fake := &fakeDiscord{msgs: map[string]map[string]any{}}
	srv := httptest.NewServer(http.HandlerFunc(fake.handler))
	defer srv.Close()

	dir := t.TempDir()
	cfg := &Config{LinkBase: defaultLinkBase, path: filepath.Join(dir, "config.json"), Targets: []Target{
		{Name: "guild", Webhook: "https://discord.com/api/webhooks/123/abc", Audience: "guild", GuildDirectory: true},
		{Name: "public", Webhook: "https://discord.com/api/webhooks/123/abc", Audience: "public"},
	}}
	state := LoadState(filepath.Join(dir, "state.json"))
	var logs []string
	s := NewSyncer(cfg, state, nil, func(f string, a ...any) { logs = append(logs, f) })
	s.now = func() int64 { return now }
	s.newHook = func(raw string) (*Webhook, error) {
		w, err := NewWebhook(raw)
		if err != nil {
			return nil, err
		}
		w.base = srv.URL + "/api/webhooks/123/abc"
		w.sleep = func(time.Duration) {}
		return w, nil
	}

	db := loadFixture(t)
	next := s.Sync(db)
	// guild: Shadow Cabinet + Kael Dawn (directory); public: Shadow Cabinet
	if len(fake.msgs) != 3 {
		t.Fatalf("want 3 messages, got %d (%v)", len(fake.msgs), fake.calls)
	}
	if next != 1796410920 {
		t.Errorf("next wake %d", next)
	}
	for _, m := range fake.msgs {
		if am, _ := m["allowed_mentions"].(map[string]any); am == nil {
			t.Error("mentions not disabled")
		}
	}

	// nothing changed: no calls
	before := len(fake.calls)
	s.Sync(db)
	if len(fake.calls) != before {
		t.Errorf("unchanged data made %d calls", len(fake.calls)-before)
	}

	// a public price changes: only the public post is edited
	db.Chars["Shadow Cabinet"].Offers[17635].Pub = "30"
	before = len(fake.calls)
	s.Sync(db)
	edits := 0
	for _, c := range fake.calls[before:] {
		if strings.HasPrefix(c, "PATCH") {
			edits++
		}
	}
	if edits != 1 { // only the public post shows the public price
		t.Errorf("edits: %v", fake.calls[before:])
	}

	// someone deleted a post in Discord: it comes back
	fake.mu.Lock()
	for id := range fake.msgs {
		delete(fake.msgs, id)
		break
	}
	fake.mu.Unlock()
	db.Chars["Shadow Cabinet"].Note = "changed"
	db.Guild["Kael Dawn"].Note = "changed too"
	fake.limitOne = true // and Discord rate limits once
	s.Sync(db)
	if len(fake.msgs) != 3 {
		t.Errorf("deleted post not recreated: %d", len(fake.msgs))
	}

	// a sign is turned off: its post goes away
	db.Chars["Shadow Cabinet"].Show = false
	s.Sync(db)
	if len(fake.msgs) != 1 {
		t.Errorf("want only Kael's directory post left, got %d", len(fake.msgs))
	}

	// state survives a restart
	st2 := LoadState(filepath.Join(dir, "state.json"))
	if len(st2.Messages) == 0 {
		t.Error("state not saved")
	}
	s.RemoveAll()
	if len(fake.msgs) != 0 {
		t.Errorf("remove left %d", len(fake.msgs))
	}
}

func TestWebhookURL(t *testing.T) {
	w, err := NewWebhook("https://discord.com/api/webhooks/1234567890/AbC-_dEf?thread_id=55")
	if err != nil || w.ID != "1234567890" || w.Key() != "1234567890/55" {
		t.Fatalf("parse: %v %+v", err, w)
	}
	if !strings.Contains(w.url("/messages/9", nil), "thread_id=55") {
		t.Error("thread id kept on edits")
	}
	for _, bad := range []string{"", "https://example.com/api/webhooks/1/x", "discord.com/api/webhooks/1/x"} {
		if _, err := NewWebhook(bad); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
}

func TestFindForever(t *testing.T) {
	dir := t.TempDir()
	acct := filepath.Join(dir, "World of Warcraft", "_forever_", "WTF", "Account", "ME", "SavedVariables")
	os.MkdirAll(acct, 0o755)
	os.WriteFile(filepath.Join(acct, "Shingle.lua"), []byte("ShingleDB = {}"), 0o644)
	for _, p := range []string{
		filepath.Join(dir, "World of Warcraft"),
		filepath.Join(dir, "World of Warcraft", "_forever_"),
		filepath.Join(dir, "World of Warcraft", "_forever_", "Interface", "AddOns", "Shingle"),
	} {
		f := FindForever(p)
		if f == "" || len(SavedFiles(f)) != 1 {
			t.Errorf("from %s: %q", p, f)
		}
	}
}

func TestSyncParts(t *testing.T) {
	fake := &fakeDiscord{msgs: map[string]map[string]any{}}
	srv := httptest.NewServer(http.HandlerFunc(fake.handler))
	defer srv.Close()
	dir := t.TempDir()
	cfg := &Config{path: filepath.Join(dir, "config.json"), Targets: []Target{{Webhook: "https://discord.com/api/webhooks/1/a", Audience: "public"}}}
	s := NewSyncer(cfg, LoadState(filepath.Join(dir, "state.json")), nil, func(string, ...any) {})
	s.now = func() int64 { return now }
	s.newHook = func(raw string) (*Webhook, error) {
		w, _ := NewWebhook(raw)
		w.base = srv.URL + "/api/webhooks/1/a"
		w.sleep = func(time.Duration) {}
		return w, nil
	}
	db := loadFixture(t)
	db.Headings = "role"
	c := db.Chars["Shadow Cabinet"]
	for i := 0; i < 25; i++ {
		id := 80000 + i
		c.Profs["Alchemy"].Recipes[id] = &Recipe{ID: id, Name: "Potion " + itoa(100+i), Diff: 1, Group: groups[i%len(groups)].Key}
		c.Offers[id] = &Offer{Star: true}
	}
	s.Sync(db)
	if len(fake.msgs) != 2 { // header + 12 heading cards = 13 cards -> 2 messages
		t.Fatalf("want 2 messages, got %d", len(fake.msgs))
	}
	for i := 0; i < 25; i++ {
		c.Offers[80000+i].Star = false
	}
	s.Sync(db)
	if len(fake.msgs) != 1 {
		t.Fatalf("shrinking sign should delete extra messages, %d left", len(fake.msgs))
	}
	// old single-message state files still load
	os.WriteFile(filepath.Join(dir, "old.json"), []byte(`{"messages":{"1|public":{"X":{"messageId":"9","hash":"h"}}}}`), 0o600)
	st := LoadState(filepath.Join(dir, "old.json"))
	if pc := st.Messages["1|public"]["X"]; pc == nil || len(pc.Parts) != 1 || pc.Parts[0].MessageID != "9" {
		t.Errorf("legacy state: %+v", pc)
	}
}

func TestBuildShop(t *testing.T) {
	db := loadFixture(t)
	chars := SignsFor(db, Target{Audience: "public"}, now)
	shop := BuildShop(db, chars, "public", defaultLinkBase, fakeIcons())
	if len(shop.Characters) != 1 {
		t.Fatalf("chars %d", len(shop.Characters))
	}
	c := shop.Characters[0]
	if c.Rule != "Free with your mats unless specified" || c.ClassFile != "MAGE" || c.Title != "Shadow Cabinet's Apothecary" {
		t.Errorf("char %+v", c)
	}
	if len(c.Professions) != 2 || c.Professions[0].Name != "Alchemy" || len(c.Professions[1].Categories) != 0 || len(c.Gathering) != 1 {
		t.Fatalf("professions %+v", c.Professions)
	}
	cats := c.Professions[0].Categories
	if cats[0].Name != "Flasks" || cats[len(cats)-1].Name != "Other" {
		t.Errorf("category order %v", cats)
	}
	js := string(shop.JSON())
	for _, want := range []string{`"name":"Flask of the Titans"`, `"icon":"inv_potion_62"`, `"level":50`, `"price":"25g"`,
		`"featured":true`, `"short":"+1200 max health · 2 hours"`, `"8846":{"name":"Gromsblood"`, `"cooldownReady":1796410920`,
		`"name":"Minor Healing Potion"`} {
		if !strings.Contains(js, want) {
			t.Errorf("shop missing %s", want)
		}
	}
	for _, bad := range []string{"Mongoose", "15g", "free for guildies"} {
		if strings.Contains(js, bad) {
			t.Errorf("public shop shows %q", bad)
		}
	}
}

func TestBuildShopGuild(t *testing.T) {
	db := loadFixture(t)
	shop := BuildShop(db, SignsFor(db, Target{Audience: "guild"}, now), "guild", defaultLinkBase, nil)
	js := string(shop.JSON())
	for _, want := range []string{`"price":"15g"`, `"name":"Elixir of the Mongoose"`, `"price":"free"`, `"guildOnly":true`,
		`"rule":"Your mats, free for guildies"`} {
		if !strings.Contains(js, want) {
			t.Errorf("guild shop missing %s", want)
		}
	}
}

type fakeGitHub struct {
	mu    sync.Mutex
	gists map[string]string
	calls []string
}

func (f *fakeGitHub) handler(w http.ResponseWriter, r *http.Request) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls = append(f.calls, r.Method+" "+r.URL.Path)
	auth := r.Header.Get("Authorization")
	if auth == "Bearer ghp_noscope" { // valid, but without the gist scope
		if r.URL.Path == "/user" {
			w.Header().Set("X-OAuth-Scopes", "repo, read:user")
			io.WriteString(w, `{"login":"the-woods"}`)
			return
		}
		w.WriteHeader(404)
		io.WriteString(w, `{"message":"Not Found"}`)
		return
	}
	if auth != "Bearer good" && auth != "Bearer ghp_gist" {
		w.WriteHeader(401)
		io.WriteString(w, `{"message":"Bad credentials"}`)
		return
	}
	if r.URL.Path == "/user" && auth == "Bearer ghp_gist" {
		w.Header().Set("X-OAuth-Scopes", "gist")
	}
	var body struct {
		Files map[string]map[string]string `json:"files"`
	}
	json.NewDecoder(r.Body).Decode(&body)
	switch {
	case r.Method == "GET" && r.URL.Path == "/user":
		io.WriteString(w, `{"login":"the-woods"}`)
	case r.Method == "POST" && r.URL.Path == "/gists":
		id := "g" + itoa(len(f.gists)+1)
		f.gists[id] = body.Files[shopFile]["content"]
		io.WriteString(w, `{"id":"`+id+`"}`)
	case r.Method == "PATCH":
		id := strings.TrimPrefix(r.URL.Path, "/gists/")
		if _, ok := f.gists[id]; !ok {
			w.WriteHeader(404)
			io.WriteString(w, `{"message":"Not Found"}`)
			return
		}
		f.gists[id] = body.Files[shopFile]["content"]
		io.WriteString(w, `{}`)
	}
}

func TestWebShopSync(t *testing.T) {
	gh := &fakeGitHub{gists: map[string]string{}}
	ghSrv := httptest.NewServer(http.HandlerFunc(gh.handler))
	defer ghSrv.Close()
	dc := &fakeDiscord{msgs: map[string]map[string]any{}}
	dcSrv := httptest.NewServer(http.HandlerFunc(dc.handler))
	defer dcSrv.Close()

	dir := t.TempDir()
	cfg := &Config{path: filepath.Join(dir, "config.json"), LinkBase: defaultLinkBase, ShopBase: "https://the-woods.github.io/Shingle/",
		Targets: []Target{
			{Name: "shop-door", Webhook: "https://discord.com/api/webhooks/1/a", Audience: "public"},
			{Type: "web", Audience: "public", Token: "good"},
		}}
	s := NewSyncer(cfg, LoadState(filepath.Join(dir, "state.json")), nil, func(string, ...any) {})
	s.now = func() int64 { return now }
	s.newGitHub = func(token string) *GitHub { g := NewGitHub(token); g.api = ghSrv.URL; return g }
	s.newHook = func(raw string) (*Webhook, error) {
		w, _ := NewWebhook(raw)
		w.base = dcSrv.URL + "/api/webhooks/1/a"
		w.sleep = func(time.Duration) {}
		return w, nil
	}
	db := loadFixture(t)
	s.Sync(db)
	if len(gh.gists) != 1 || cfg.Targets[1].GistID != "g1" {
		t.Fatalf("gist not made: %v %+v", gh.calls, cfg.Targets[1])
	}
	if !strings.Contains(gh.gists["g1"], "Flask of the Titans") {
		t.Error("gist content")
	}
	// the Discord sign is one card linking to the shop
	if len(dc.msgs) != 1 {
		t.Fatalf("discord messages %d", len(dc.msgs))
	}
	var card string
	for _, m := range dc.msgs {
		b, _ := json.Marshal(m)
		card = string(b)
	}
	if !strings.Contains(card, "https://the-woods.github.io/Shingle/?shop=g1") || strings.Count(card, `"title"`) != 1 {
		t.Errorf("sign card: %s", card)
	}
	// nothing changed: no GitHub calls
	n := len(gh.calls)
	s.Sync(db)
	if len(gh.calls) != n {
		t.Error("unchanged shop re-published")
	}
	// a price change updates the same gist
	db.Chars["Shadow Cabinet"].Offers[17635].Pub = "30"
	s.Sync(db)
	if !strings.Contains(gh.gists["g1"], `"price":"30g"`) || len(gh.gists) != 1 {
		t.Error("gist not updated")
	}
	// settings were saved with the gist id
	saved, _ := LoadConfig(cfg.path)
	if saved.Targets[1].GistID != "g1" {
		t.Error("gist id not saved")
	}
	// a bad token stops trying
	cfg.Targets[1].Token = "bad"
	db.Chars["Shadow Cabinet"].Offers[17635].Pub = "31"
	s.Sync(db)
	n = len(gh.calls)
	db.Chars["Shadow Cabinet"].Offers[17635].Pub = "32"
	s.Sync(db)
	if len(gh.calls) != n {
		t.Error("kept using a refused token")
	}
}

func TestTokenWithoutGistScope(t *testing.T) {
	gh := &fakeGitHub{gists: map[string]string{}}
	srv := httptest.NewServer(http.HandlerFunc(gh.handler))
	defer srv.Close()
	for tok, want := range map[string]string{"ghp_noscope": "no", "ghp_gist": "yes", "good": ""} {
		g := NewGitHub(tok)
		g.api = srv.URL
		login, can, err := g.Login()
		if err != nil || login != "the-woods" || can != want {
			t.Errorf("%s: %q %q %v", tok, login, can, err)
		}
	}
	dir := t.TempDir()
	cfg := &Config{path: filepath.Join(dir, "c.json"), Targets: []Target{{Type: "web", Audience: "guild", Token: "ghp_noscope"}}}
	s := NewSyncer(cfg, LoadState(filepath.Join(dir, "s.json")), nil, func(string, ...any) {})
	s.newGitHub = func(token string) *GitHub { g := NewGitHub(token); g.api = srv.URL; return g }
	s.Sync(loadFixture(t))
	if !s.TokenProblem() || cfg.Targets[0].GistID != "" {
		t.Fatal("404 on making the gist should be a token problem")
	}
	n := len(gh.calls)
	db := loadFixture(t)
	db.Chars["Shadow Cabinet"].Note = "changed"
	s.Sync(db)
	if len(gh.calls) != n {
		t.Error("kept retrying a token without gist permission")
	}
	cfg.Targets[0].Token = "ghp_gist"
	s.ResetWeb()
	s.Sync(db)
	if s.TokenProblem() || cfg.Targets[0].GistID == "" {
		t.Error("new token should publish")
	}
}

func TestControl(t *testing.T) {
	l := claimInstance()
	if l == nil {
		t.Skip("control port busy")
	}
	defer l.Close()
	if claimInstance() != nil {
		t.Fatal("second copy got the control line")
	}
	quit := make(chan int, 1)
	exitFn = func(code int) { quit <- code }
	defer func() { exitFn = os.Exit }()
	go serveControl(l, func(string, ...any) {})
	if v, err := control("version"); err != nil || v != Version {
		t.Fatalf("version: %q %v", v, err)
	}
	if v, _ := control("quit"); v != "bye" {
		t.Fatalf("quit: %q", v)
	}
	select {
	case <-quit:
	case <-time.After(2 * time.Second):
		t.Fatal("didn't stop")
	}
	dir := t.TempDir()
	p, w := logTo(dir)
	fmt.Fprintln(w, "hello")
	if data, _ := os.ReadFile(p); !strings.Contains(string(data), "hello") {
		t.Error("log file")
	}
}
