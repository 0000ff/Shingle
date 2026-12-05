package main

// The data Shingle saves (ShingleDB), in Go shapes. Mirrors Data.lua.

import (
	"regexp"
	"sort"
	"strconv"
	"strings"
)

type Reagent struct {
	Item int
	Qty  int
}

type Recipe struct {
	ID       int
	Name     string
	Item     int
	Diff     int // 0 orange, 1 yellow, 2 green, 3 grey
	Cat      string
	Group    string // heading worked out in game (Groups.lua)
	CatOrder int    // where its category sits in the profession window (-1 unknown)
	Reagents []Reagent
}

// Details the addon read from the game for listed recipes.
type ItemInfo struct {
	Name    string
	Quality int // -1 unknown
	Fx      []string
}

type Prof struct {
	Name    string
	Skill   int
	Max     int
	Hide    bool
	Scanned int64
	Recipes map[int]*Recipe // nil when the profession was never opened
}

type Cooldown struct {
	ID    int
	Name  string
	Prof  string
	Ready int64
	Len   int64
}

type Offer struct {
	Star  bool
	Guild string
	Pub   string
	Mats  string // "", "own", "incl"
	GOnly bool
	Group string // heading chosen in game, overrides the automatic one
}

type Char struct {
	Key        string
	Class      string
	ClassFile  string
	Race       string
	Guild      string
	Level      int
	Updated    int64
	Show       bool
	Note       string
	Title      string // shop name, "" = default
	RuleGuild  string
	RulePublic string
	Profs      map[string]*Prof
	Cds        map[int]*Cooldown
	Offers     map[int]*Offer
	Peer       bool  // a guildmate's sign, received in game
	Seen       int64 // when that sign was last heard from
}

type DB struct {
	Trigger  string
	Headings string // "game" (profession window categories) or "role"
	Chars    map[string]*Char
	Guild    map[string]*Char
	Items    map[int]*ItemInfo
	Spells   map[int][]string // recipe spell -> description lines (enchants)
}

func NewDB() *DB {
	return &DB{Trigger: "!craft", Chars: map[string]*Char{}, Guild: map[string]*Char{}, Items: map[int]*ItemInfo{}, Spells: map[int][]string{}}
}

// list turns a Lua array table ({ [1] = a, [2] = b }) into a slice, in order.
func list(v any) []any {
	m := tbl(v)
	var out []any
	for i := 1; ; i++ {
		x, ok := m[strconv.Itoa(i)]
		if !ok {
			return out
		}
		out = append(out, x)
	}
}

func strList(v any) []string {
	var out []string
	for _, x := range list(v) {
		if s := str(x); s != "" {
			out = append(out, s)
		}
	}
	return out
}

func tbl(v any) map[string]any {
	m, _ := v.(map[string]any)
	return m
}
func str(v any) string {
	s, _ := v.(string)
	return s
}
func num(v any) float64 {
	switch n := v.(type) {
	case float64:
		return n
	case string:
		f, _ := strconv.ParseFloat(n, 64)
		return f
	}
	return 0
}
func boolean(v any) bool {
	b, _ := v.(bool)
	return b
}

func charFrom(key string, m map[string]any, peer bool) *Char {
	c := &Char{
		Key: key, Class: str(m["class"]), ClassFile: str(m["classFile"]), Race: str(m["race"]),
		Guild: str(m["guild"]), Level: int(num(m["level"])), Updated: int64(num(m["updated"])),
		Show: true, Profs: map[string]*Prof{}, Cds: map[int]*Cooldown{}, Offers: map[int]*Offer{}, Peer: peer,
		Seen: int64(num(m["seen"])),
	}
	if sign := tbl(m["sign"]); sign != nil {
		if v, ok := sign["show"].(bool); ok {
			c.Show = v
		}
		c.Note = str(sign["note"])
		c.Title = strings.TrimSpace(str(sign["title"]))
		if rule := tbl(sign["rule"]); rule != nil {
			c.RuleGuild, c.RulePublic = str(rule["guild"]), str(rule["public"])
		}
	}
	for name, pv := range tbl(m["profs"]) {
		pm := tbl(pv)
		if pm == nil {
			continue
		}
		p := &Prof{Name: name, Skill: int(num(pm["skill"])), Max: int(num(pm["max"])), Hide: boolean(pm["hide"]), Scanned: int64(num(pm["scanned"]))}
		if rs := tbl(pm["recipes"]); rs != nil {
			p.Recipes = map[int]*Recipe{}
			for idText, rv := range rs {
				id, err := strconv.Atoi(idText)
				rm := tbl(rv)
				if err != nil || rm == nil {
					continue
				}
				r := &Recipe{ID: id, Name: str(rm["n"]), Item: int(num(rm["item"])), Cat: str(rm["cat"]), Group: str(rm["grp"]), Diff: 1, CatOrder: -1}
				if co, ok := rm["co"].(float64); ok {
					r.CatOrder = int(co)
				}
				if d, ok := rm["d"].(float64); ok {
					r.Diff = int(d)
				}
				for _, rg := range list(rm["rg"]) {
					pair := list(rg)
					if len(pair) >= 2 && num(pair[0]) > 0 {
						r.Reagents = append(r.Reagents, Reagent{Item: int(num(pair[0])), Qty: int(num(pair[1]))})
					}
				}
				p.Recipes[id] = r
			}
		}
		c.Profs[name] = p
	}
	for idText, cv := range tbl(m["cds"]) {
		id, err := strconv.Atoi(idText)
		cm := tbl(cv)
		if err != nil || cm == nil {
			continue
		}
		c.Cds[id] = &Cooldown{ID: id, Name: str(cm["n"]), Prof: str(cm["prof"]), Ready: int64(num(cm["ready"])), Len: int64(num(cm["len"]))}
	}
	for idText, ov := range tbl(m["offers"]) {
		id, err := strconv.Atoi(idText)
		om := tbl(ov)
		if err != nil || om == nil {
			continue
		}
		c.Offers[id] = &Offer{Star: boolean(om["star"]), Guild: str(om["g"]), Pub: str(om["p"]), Mats: str(om["mats"]), GOnly: boolean(om["gonly"]), Group: str(om["grp"])}
	}
	return c
}

func LoadDB(vars map[string]any) *DB {
	db := NewDB()
	root := tbl(vars["ShingleDB"])
	if root == nil {
		return db
	}
	if opts := tbl(root["opts"]); opts != nil {
		if str(opts["trigger"]) != "" {
			db.Trigger = str(opts["trigger"])
		}
		db.Headings = str(opts["headings"])
	}
	for key, v := range tbl(root["chars"]) {
		if m := tbl(v); m != nil {
			db.Chars[key] = charFrom(key, m, false)
		}
	}
	for key, v := range tbl(root["guild"]) {
		if m := tbl(v); m != nil {
			db.Guild[key] = charFrom(key, m, true)
		}
	}
	for idText, v := range tbl(root["items"]) {
		id, err := strconv.Atoi(idText)
		m := tbl(v)
		if err != nil || m == nil {
			continue
		}
		q := -1
		if f, ok := m["q"].(float64); ok {
			q = int(f)
		}
		db.Items[id] = &ItemInfo{Name: str(m["n"]), Quality: q, Fx: strList(m["fx"])}
	}
	for idText, v := range tbl(root["spells"]) {
		id, err := strconv.Atoi(idText)
		if m := tbl(v); err == nil && m != nil {
			db.Spells[id] = strList(m["fx"])
		}
	}
	return db
}

// Merge several accounts' files: newest copy of each character wins.
func (db *DB) Merge(other *DB) {
	for k, c := range other.Chars {
		if old, ok := db.Chars[k]; !ok || c.Updated > old.Updated {
			db.Chars[k] = c
		}
	}
	for k, c := range other.Guild {
		if old, ok := db.Guild[k]; !ok || c.Updated > old.Updated {
			db.Guild[k] = c
		}
	}
	for id, it := range other.Items {
		if old, ok := db.Items[id]; !ok || len(it.Fx) >= len(old.Fx) {
			db.Items[id] = it
		}
	}
	for id, fx := range other.Spells {
		db.Spells[id] = fx
	}
	if db.Trigger == "" || db.Trigger == "!craft" {
		db.Trigger = other.Trigger
	}
	if db.Headings == "" {
		db.Headings = other.Headings
	}
}

//----------------------------------------------------------------------------
// The same rules as Util.lua / Sign.lua
//----------------------------------------------------------------------------

var gathering = map[string]bool{"Mining": true, "Herbalism": true, "Skinning": true, "Fishing": true}

var goldRe = regexp.MustCompile(`^(\d+\.?\d*)\s*[gG]?$`)

// A bare number is gold ("15" -> "15g"); anything else ("free", "tip") is kept.
func FormatPrice(s string) string {
	s = strings.TrimSpace(s)
	if s == "" {
		return ""
	}
	if m := goldRe.FindStringSubmatch(s); m != nil {
		return m[1] + "g"
	}
	return s
}

func (o *Offer) Featured() bool {
	return o != nil && (o.Star || strings.TrimSpace(o.Guild) != "" || strings.TrimSpace(o.Pub) != "")
}

// visible, price
func (o *Offer) For(audience string) (bool, string) {
	if o == nil {
		return true, ""
	}
	if audience != "guild" && o.GOnly {
		return false, ""
	}
	if audience == "guild" {
		if p := FormatPrice(o.Guild); p != "" {
			return true, p
		}
	}
	return true, FormatPrice(o.Pub)
}

var matsText = map[string]string{"own": "your mats", "incl": "mats incl."}

func (c *Char) ProfList() []string {
	var out []string
	for name, p := range c.Profs {
		if !p.Hide {
			out = append(out, name)
		}
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := out[i], out[j]
		if gathering[a] != gathering[b] {
			return !gathering[a]
		}
		if c.Profs[a].Skill != c.Profs[b].Skill {
			return c.Profs[a].Skill > c.Profs[b].Skill
		}
		return a < b
	})
	return out
}

func (c *Char) RecipeList(prof, audience string) []*Recipe {
	p := c.Profs[prof]
	if p == nil {
		return nil
	}
	var out []*Recipe
	for _, r := range p.Recipes {
		if ok, _ := c.Offers[r.ID].For(audience); ok && r.Name != "" {
			out = append(out, r)
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Diff != out[j].Diff {
			return out[i].Diff < out[j].Diff
		}
		return out[i].Name < out[j].Name
	})
	return out
}

func (c *Char) CooldownList() []*Cooldown {
	var out []*Cooldown
	for _, cd := range c.Cds {
		if p := c.Profs[cd.Prof]; p != nil && p.Hide {
			continue
		}
		if cd.Name == "" {
			continue
		}
		out = append(out, cd)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

func (c *Char) HasSign() bool {
	return c.Show && len(c.Profs) > 0
}
