package main

// The web shop's data: shingle.json, which the shop page (docs/index.html)
// reads from a GitHub gist. Every recipe of the professions in the shop, by
// the profession window's categories, with what the page needs to draw them:
// icons, levels, effects, materials, cooldowns and prices.

import (
	"encoding/json"
	"fmt"
	"sort"
	"strconv"
	"strings"
)

type ShopReagent struct {
	Item int `json:"item"`
	Qty  int `json:"qty"`
}

type ShopRecipe struct {
	ID       int           `json:"id"`
	Name     string        `json:"name"`
	Item     int           `json:"item,omitempty"`
	Icon     string        `json:"icon,omitempty"`
	Quality  int           `json:"quality"`
	Level    int           `json:"level,omitempty"`
	Effect   []string      `json:"effect,omitempty"`
	Short    string        `json:"short,omitempty"`
	Reagents []ShopReagent `json:"reagents,omitempty"`
	Cooldown int64         `json:"cooldown,omitempty"` // seconds; -1: has one, length unknown
	Price    string        `json:"price,omitempty"`
	MatsIncl bool          `json:"matsIncluded,omitempty"`
}

type ShopCategory struct {
	Name    string       `json:"name"`
	Order   int          `json:"order"`
	Recipes []ShopRecipe `json:"recipes"`
}

type ShopProfession struct {
	Name       string         `json:"name"`
	Skill      int            `json:"skill"`
	Max        int            `json:"max"`
	Icon       string         `json:"icon,omitempty"`
	Categories []ShopCategory `json:"categories"`
}

type ShopCharacter struct {
	Name        string           `json:"name"`
	Title       string           `json:"title"`
	Guild       string           `json:"guild,omitempty"`
	Rule        string           `json:"rule,omitempty"`
	Note        string           `json:"note,omitempty"`
	Updated     int64            `json:"updated"`
	Professions []ShopProfession `json:"professions"`
}

type ShopItem struct {
	Name    string `json:"name"`
	Quality int    `json:"quality"`
	Icon    string `json:"icon,omitempty"`
}

type Shop struct {
	Format     int                 `json:"format"`
	Generator  string              `json:"generator"`
	LinkBase   string              `json:"linkBase,omitempty"`
	Characters []ShopCharacter     `json:"characters"`
	Items      map[string]ShopItem `json:"items"`
}

var profIconName = map[string]string{
	"Alchemy": "trade_alchemy", "Blacksmithing": "trade_blacksmithing", "Enchanting": "trade_engraving",
	"Engineering": "trade_engineering", "Leatherworking": "inv_misc_armorkit_17", "Tailoring": "trade_tailoring",
	"Cooking": "inv_misc_food_15", "First Aid": "spell_holy_sealofsacrifice",
}

// ShopChars: the characters in the shop, in order.
func ShopChars(db *DB) []*Char {
	var out []*Char
	for _, c := range db.Chars {
		if c.InShop() {
			out = append(out, c)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Key < out[j].Key })
	return out
}

// BuildShop gathers everything the shop page shows.
func BuildShop(db *DB, linkBase string, icons *Icons) Shop {
	shop := Shop{Format: 2, Generator: "Shingle companion " + Version, LinkBase: linkBase, Items: map[string]ShopItem{}}
	iconOf := func(kind string, id int) string {
		if icons == nil {
			return ""
		}
		return icons.Name(kind, id)
	}
	addItem := func(id int) {
		key := strconv.Itoa(id)
		if _, ok := shop.Items[key]; ok || id <= 0 {
			return
		}
		it := ShopItem{Name: itemName(db, id), Quality: 1, Icon: iconOf("item", id)}
		if info := db.Items[id]; info != nil && info.Quality >= 0 {
			it.Quality = info.Quality
		}
		shop.Items[key] = it
	}

	for _, c := range ShopChars(db) {
		sc := ShopCharacter{Name: c.Key, Title: shopTitle(c), Guild: c.Guild, Rule: c.Rule, Note: c.Note, Updated: c.Updated}
		for _, prof := range c.ShopProfs() {
			p := c.Profs[prof]
			sp := ShopProfession{Name: prof, Skill: p.Skill, Max: p.Max, Icon: profIconName[prof]}
			cats := map[string]*ShopCategory{}
			for _, r := range p.Recipes {
				if r.Name == "" {
					continue
				}
				cat := r.Cat
				if cat == "" {
					cat = "Other"
				}
				sCat := cats[cat]
				if sCat == nil {
					order := r.CatOrder
					if order < 0 {
						order = 99999
					}
					sCat = &ShopCategory{Name: cat, Order: order}
					cats[cat] = sCat
				}
				var fx []string
				sr := ShopRecipe{ID: r.ID, Name: r.Name, Item: r.Item, Quality: 1, Cooldown: r.Cooldown}
				if r.Item > 0 {
					if it := db.Items[r.Item]; it != nil {
						fx = it.Fx
						if it.Quality >= 0 {
							sr.Quality = it.Quality
						}
					}
					sr.Icon = iconOf("item", r.Item)
				} else {
					fx = db.Spells[r.ID]
					sr.Icon = iconOf("spell", r.ID)
				}
				for _, l := range fx {
					sr.Effect = append(sr.Effect, cleanGrammar(l))
				}
				sr.Short = ShortEffect(fx, r.Item == 0)
				sr.Level = requiredLevel(fx)
				for _, rg := range r.Reagents {
					sr.Reagents = append(sr.Reagents, ShopReagent{Item: rg.Item, Qty: max(rg.Qty, 1)})
					addItem(rg.Item)
				}
				if pr, ok := c.Prices[r.ID]; ok {
					sr.Price = FormatPrice(pr.Text)
					sr.MatsIncl = pr.Incl && sr.Price != ""
				}
				sCat.Recipes = append(sCat.Recipes, sr)
			}
			for _, sCat := range cats {
				sort.SliceStable(sCat.Recipes, func(i, j int) bool {
					a, b := sCat.Recipes[i], sCat.Recipes[j]
					if a.Level != b.Level {
						return a.Level > b.Level
					}
					return a.Name < b.Name
				})
				sp.Categories = append(sp.Categories, *sCat)
			}
			sort.Slice(sp.Categories, func(i, j int) bool {
				if sp.Categories[i].Order != sp.Categories[j].Order {
					return sp.Categories[i].Order < sp.Categories[j].Order
				}
				return sp.Categories[i].Name < sp.Categories[j].Name
			})
			sc.Professions = append(sc.Professions, sp)
		}
		shop.Characters = append(shop.Characters, sc)
	}
	return shop
}

func (s Shop) JSON() []byte {
	var b strings.Builder
	enc := json.NewEncoder(&b)
	enc.SetEscapeHTML(false)
	_ = enc.Encode(s)
	return []byte(b.String())
}

// shopTitle: the name the crafter gave the shop, or "<name>'s Apothecary"
// for alchemists and "<name>'s Workshop" for everyone else.
func shopTitle(c *Char) string {
	if c.Title != "" {
		return c.Title
	}
	if p := c.Profs["Alchemy"]; p != nil && !p.Hide {
		return c.Key + "'s Apothecary"
	}
	return c.Key + "'s Workshop"
}

func itemName(db *DB, item int) string {
	if it := db.Items[item]; it != nil && it.Name != "" {
		return it.Name
	}
	return fmt.Sprintf("item %d", item)
}
