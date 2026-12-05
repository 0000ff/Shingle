package main

// What the Shingle addon saves (ShingleDB), in Go shapes. Mirrors Data.lua.
// Saves from Shingle 1.x (sign/offers) are read too, until the addon has
// converted them on the next login.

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
	CatOrder int   // where its category sits in the profession window (-1 unknown)
	Cooldown int64 // seconds; -1: has one, length unknown; 0: none
	Reagents []Reagent
}

// Details the addon read from the game: item name, quality and tooltip lines.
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
	Recipes map[int]*Recipe // nil when the profession was never opened
}

type Price struct {
	Text string // "15", "free", "2g + mats"
	Incl bool   // materials included
}

type Char struct {
	Key     string
	Guild   string
	Updated int64
	Show    bool
	Title   string // shop name, "" = default
	Rule    string
	Note    string
	Profs   map[string]*Prof
	Prices  map[int]Price
}

type DB struct {
	Chars  map[string]*Char
	Items  map[int]*ItemInfo
	Spells map[int][]string // recipe spell -> description (recipes that make no item)
}

func NewDB() *DB {
	return &DB{Chars: map[string]*Char{}, Items: map[int]*ItemInfo{}, Spells: map[int][]string{}}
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

func charFrom(key string, m map[string]any) *Char {
	c := &Char{Key: key, Guild: str(m["guild"]), Updated: int64(num(m["updated"])), Show: true,
		Profs: map[string]*Prof{}, Prices: map[int]Price{}}
	if shop := tbl(m["shop"]); shop != nil {
		if v, ok := shop["show"].(bool); ok {
			c.Show = v
		}
		c.Title, c.Rule, c.Note = str(shop["title"]), str(shop["rule"]), str(shop["note"])
	} else if sign := tbl(m["sign"]); sign != nil { // 1.x
		if v, ok := sign["show"].(bool); ok {
			c.Show = v
		}
		c.Title, c.Note = str(sign["title"]), str(sign["note"])
		if rule := tbl(sign["rule"]); rule != nil {
			c.Rule = strings.TrimSpace(str(rule["guild"]))
			if c.Rule == "" {
				c.Rule = str(rule["public"])
			}
		}
	}
	c.Title, c.Rule, c.Note = strings.TrimSpace(c.Title), strings.TrimSpace(c.Rule), strings.TrimSpace(c.Note)

	for name, pv := range tbl(m["profs"]) {
		pm := tbl(pv)
		if pm == nil {
			continue
		}
		p := &Prof{Name: name, Skill: int(num(pm["skill"])), Max: int(num(pm["max"])), Hide: boolean(pm["hide"])}
		if rs := tbl(pm["recipes"]); rs != nil {
			p.Recipes = map[int]*Recipe{}
			for idText, rv := range rs {
				id, err := strconv.Atoi(idText)
				rm := tbl(rv)
				if err != nil || rm == nil {
					continue
				}
				r := &Recipe{ID: id, Name: str(rm["n"]), Item: int(num(rm["item"])), Cat: str(rm["cat"]), Diff: 1, CatOrder: -1}
				if co, ok := rm["co"].(float64); ok {
					r.CatOrder = int(co)
				}
				if d, ok := rm["d"].(float64); ok {
					r.Diff = int(d)
				}
				switch cd := rm["cd"].(type) {
				case float64:
					r.Cooldown = int64(cd)
				case bool:
					if cd {
						r.Cooldown = -1
					}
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

	for idText, pv := range tbl(m["prices"]) {
		id, err := strconv.Atoi(idText)
		if pm := tbl(pv); err == nil && pm != nil && strings.TrimSpace(str(pm["price"])) != "" {
			c.Prices[id] = Price{Text: strings.TrimSpace(str(pm["price"])), Incl: boolean(pm["incl"])}
		}
	}
	for idText, ov := range tbl(m["offers"]) { // 1.x: the guild price, else the public one
		id, err := strconv.Atoi(idText)
		om := tbl(ov)
		if err != nil || om == nil {
			continue
		}
		text := strings.TrimSpace(str(om["g"]))
		if text == "" {
			text = strings.TrimSpace(str(om["p"]))
		}
		if _, set := c.Prices[id]; text != "" && !set {
			c.Prices[id] = Price{Text: text, Incl: str(om["mats"]) == "incl"}
		}
	}
	return c
}

func LoadDB(vars map[string]any) *DB {
	db := NewDB()
	root := tbl(vars["ShingleDB"])
	if root == nil {
		return db
	}
	for key, v := range tbl(root["chars"]) {
		if m := tbl(v); m != nil {
			db.Chars[key] = charFrom(key, m)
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

// Merge several accounts' files: the newest copy of each character wins.
func (db *DB) Merge(other *DB) {
	for k, c := range other.Chars {
		if old, ok := db.Chars[k]; !ok || c.Updated > old.Updated {
			db.Chars[k] = c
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
}

// Professions with nothing to craft: never in the shop.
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

// ShopProfs: the professions this character shows in the shop, highest skill first.
func (c *Char) ShopProfs() []string {
	var out []string
	for name, p := range c.Profs {
		if !p.Hide && !gathering[name] && len(p.Recipes) > 0 {
			out = append(out, name)
		}
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := c.Profs[out[i]], c.Profs[out[j]]
		if a.Skill != b.Skill {
			return a.Skill > b.Skill
		}
		return out[i] < out[j]
	})
	return out
}

// InShop: the character is listed and has something to show.
func (c *Char) InShop() bool {
	return c.Show && len(c.ShopProfs()) > 0
}
