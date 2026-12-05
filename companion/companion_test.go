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

func loadFile(t *testing.T, name string) *DB {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("testdata", name))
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
	db := loadFile(t, "Shingle.lua")
	c := db.Chars["Shadow Cabinet"]
	if c == nil || c.Guild != "Bushwood Country Club" || !strings.HasPrefix(c.Rule, "Free with your mats") || c.Note != "Online most evenings." {
		t.Fatalf("char: %+v", c)
	}
	if got := c.ShopProfs(); strings.Join(got, ",") != "Alchemy" {
		t.Errorf("shop professions %v (no gathering, no hidden)", got)
	}
	if db.Chars["Triffid Md"].InShop() {
		t.Error("an unlisted character is in the shop")
	}
	r := c.Profs["Alchemy"].Recipes
	if r[17187].Cooldown != 172800 || r[11480].Cooldown != -1 || r[2330].Cooldown != 0 {
		t.Errorf("cooldowns %d %d %d", r[17187].Cooldown, r[11480].Cooldown, r[2330].Cooldown)
	}
	if p := c.Prices[17635]; p.Text != "15" || !p.Incl {
		t.Errorf("price %+v", p)
	}
	for in, want := range map[string]string{"15": "15g", "2.5 g": "2.5g", "free": "free", "": "", "1e5": "1e5", "10G": "10g"} {
		if got := FormatPrice(in); got != want {
			t.Errorf("FormatPrice(%q)=%q want %q", in, got, want)
		}
	}
}

// A save from Shingle 1.x, before the addon converts it at the next login.
func TestModelOldSave(t *testing.T) {
	db := loadFile(t, "Shingle_v1.lua")
	c := db.Chars["Shadow Cabinet"]
	if c == nil || c.Rule != "Your mats, free for guildies" {
		t.Fatalf("guild rule wanted: %+v", c)
	}
	if p := c.Prices[17635]; p.Text != "15" || p.Incl {
		t.Errorf("guild price wanted: %+v", p)
	}
	if len(BuildShop(db, defaultLinkBase, nil).Characters) == 0 {
		t.Error("old save made an empty shop")
	}
}

func TestBuildShop(t *testing.T) {
	db := loadFile(t, "Shingle.lua")
	shop := BuildShop(db, defaultLinkBase, fakeIcons())
	if len(shop.Characters) != 1 {
		t.Fatalf("characters %d", len(shop.Characters))
	}
	sc := shop.Characters[0]
	if sc.Title != "Shadow Cabinet's Apothecary" || len(sc.Professions) != 1 {
		t.Fatalf("%+v", sc)
	}
	cats := sc.Professions[0].Categories
	var names []string
	for _, c := range cats {
		names = append(names, c.Name)
	}
	if strings.Join(names, ",") != "Flasks,Potions,Transmutes" {
		t.Errorf("category order %v", names)
	}
	flask := cats[0].Recipes[0]
	if flask.Price != "15g" || !flask.MatsIncl || flask.Level != 50 || flask.Icon != "inv_potion_62" || flask.Short != "+1200 max health · 2 hours" {
		t.Errorf("flask %+v", flask)
	}
	if cats[1].Recipes[0].Price != "free" || cats[1].Recipes[0].MatsIncl {
		t.Errorf("potion %+v", cats[1].Recipes[0])
	}
	var arcanite ShopRecipe
	for _, r := range cats[2].Recipes {
		if r.ID == 17187 {
			arcanite = r
		}
	}
	if arcanite.Cooldown != 172800 {
		t.Errorf("cooldown %+v", arcanite)
	}
	js := string(shop.JSON())
	for _, gone := range []string{"featured", "guildOnly", "cooldownReady", "trigger", "audience", "Herbalism", "Cooking"} {
		if strings.Contains(js, gone) {
			t.Errorf("shop still has %q", gone)
		}
	}
	if shop.Items["8846"].Name != "Gromsblood" || shop.Items["13468"].Name != "item 13468" {
		t.Errorf("items %+v", shop.Items)
	}
	var back map[string]any
	if err := json.Unmarshal(shop.JSON(), &back); err != nil {
		t.Fatal(err)
	}
}

func TestPublish(t *testing.T) {
	gh := &fakeGitHub{gists: map[string]string{}}
	srv := httptest.NewServer(http.HandlerFunc(gh.handler))
	defer srv.Close()
	dir := t.TempDir()
	cfg := &Config{path: filepath.Join(dir, "config.json"), LinkBase: defaultLinkBase, ShopBase: "https://the-woods.github.io/Shingle/", Token: "good"}
	p := NewPublisher(cfg, LoadState(filepath.Join(dir, "state.json")), nil, func(string, ...any) {})
	p.newGitHub = func(token string) *GitHub { g := NewGitHub(token); g.api = srv.URL; return g }
	db := loadFile(t, "Shingle.lua")
	if !p.Publish(db) || cfg.GistID != "g1" || !strings.Contains(gh.gists["g1"], "Flask of the Titans") {
		t.Fatalf("not published: %v %+v", gh.calls, cfg)
	}
	if cfg.ShopURL() != "https://the-woods.github.io/Shingle/?shop=g1" {
		t.Errorf("shop url %q", cfg.ShopURL())
	}
	if saved, _ := LoadConfig(cfg.path); saved.GistID != "g1" || saved.Token != "good" {
		t.Error("gist id not saved")
	}
	// unchanged: nothing sent, even after a restart
	n := len(gh.calls)
	p2 := NewPublisher(cfg, LoadState(filepath.Join(dir, "state.json")), nil, func(string, ...any) {})
	p2.newGitHub = p.newGitHub
	if p2.Publish(db) || len(gh.calls) != n {
		t.Error("unchanged shop sent again")
	}
	// a price change updates the same gist
	db.Chars["Shadow Cabinet"].Prices[17635] = Price{Text: "30"}
	p.Publish(db)
	if !strings.Contains(gh.gists["g1"], `"price":"30g"`) || len(gh.gists) != 1 {
		t.Error("gist not updated")
	}
	// a refused token stops trying until a new one is given
	cfg.Token = "bad"
	db.Chars["Shadow Cabinet"].Note = "a"
	p.Publish(db)
	n = len(gh.calls)
	db.Chars["Shadow Cabinet"].Note = "b"
	p.Publish(db)
	if !p.TokenProblem() || len(gh.calls) != n {
		t.Error("kept using a refused token")
	}
	p.NewToken("good")
	if !p.Publish(db) || p.TokenProblem() {
		t.Error("new token should publish")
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
	cfg := &Config{path: filepath.Join(dir, "c.json"), Token: "ghp_noscope"}
	p := NewPublisher(cfg, LoadState(filepath.Join(dir, "s.json")), nil, func(string, ...any) {})
	p.newGitHub = func(token string) *GitHub { g := NewGitHub(token); g.api = srv.URL; return g }
	p.Publish(loadFile(t, "Shingle.lua"))
	if !p.TokenProblem() || cfg.GistID != "" {
		t.Fatal("404 on making the gist should be a token problem")
	}
}

// Settings from 1.x: the web shop's token and gist are kept, Discord channels dropped.
func TestConfigFromOldVersion(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "config.json")
	os.WriteFile(path, []byte(`{"linkBase":"https://www.wowhead.com/forever/","shopBase":"https://me.github.io/Shingle/","webGuild":true,
"targets":[{"webhook":"https://discord.com/api/webhooks/1/a","audience":"public","name":"shop-door"},
{"type":"web","audience":"guild","token":"ghp_x","gistId":"abc"}]}`), 0o600)
	cfg, err := LoadConfig(path)
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Token != "ghp_x" || cfg.GistID != "abc" || cfg.ShopURL() != "https://me.github.io/Shingle/?shop=abc" {
		t.Errorf("%+v", cfg)
	}
	data, _ := os.ReadFile(path)
	if strings.Contains(string(data), "discord") || strings.Contains(string(data), "targets") {
		t.Errorf("old targets kept: %s", data)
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

func TestIconsFallback(t *testing.T) {
	ic := fakeIcons()
	if ic.Name("item", 13510) != "inv_potion_62" || ic.Name("item", 12360) != "inv_misc_stonetablet_05" {
		t.Errorf("icons: %v", ic.Names)
	}
	if ic.Name("item", 1) != "" {
		t.Error("unknown icon")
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

func itoa(i int) string { return strings.TrimSpace(strings.Repeat(" ", 0) + jsonNum(i)) }
func jsonNum(i int) string {
	b, _ := json.Marshal(i)
	return string(b)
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
