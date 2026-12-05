package main

// The web shop's data: shingle.json, which the shop page (docs/index.html)
// reads from a GitHub gist. It lists every known recipe of the professions on
// the sign, by the profession window's categories, with what the page needs
// to draw them: icons, levels, effects, materials, prices and cooldowns.
// It's written for one audience: normally "guild" (guild prices, guild-only
// recipes included), or "public" (those left out).

import (
	"encoding/json"
	"sort"
	"strconv"
	"strings"
)

type ShopReagent struct {
	Item int `json:"item"`
	Qty  int `json:"qty"`
}

type ShopRecipe struct {
	ID        int           `json:"id"`
	Name      string        `json:"name"`
	Item      int           `json:"item,omitempty"`
	Icon      string        `json:"icon,omitempty"`
	Quality   int           `json:"quality"`
	Level     int           `json:"level,omitempty"`
	Effect    []string      `json:"effect,omitempty"`
	Short     string        `json:"short,omitempty"`
	Reagents  []ShopReagent `json:"reagents,omitempty"`
	Price     string        `json:"price,omitempty"`
	MatsIncl  bool          `json:"matsIncluded,omitempty"`
	Featured  bool          `json:"featured,omitempty"`
	GuildOnly bool          `json:"guildOnly,omitempty"`
	Ready     int64         `json:"cooldownReady,omitempty"`
	Diff      int           `json:"difficulty"`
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

type ShopCooldown struct {
	ID    int    `json:"id"`
	Name  string `json:"name"`
	Prof  string `json:"profession"`
	Ready int64  `json:"ready"`
}

type ShopCharacter struct {
	Name        string           `json:"name"`
	Title       string           `json:"title"`
	Class       string           `json:"class,omitempty"`
	ClassFile   string           `json:"classFile,omitempty"`
	Race        string           `json:"race,omitempty"`
	Level       int              `json:"level,omitempty"`
	Guild       string           `json:"guild,omitempty"`
	Rule        string           `json:"rule,omitempty"`
	Note        string           `json:"note,omitempty"`
	Updated     int64            `json:"updated"`
	Professions []ShopProfession `json:"professions"`
	Gathering   []ShopProfession `json:"gathering,omitempty"`
	Cooldowns   []ShopCooldown   `json:"cooldowns,omitempty"`
}

type ShopItem struct {
	Name    string `json:"name"`
	Quality int    `json:"quality"`
	Icon    string `json:"icon,omitempty"`
}

type Shop struct {
	Format     int                 `json:"format"`
	Generator  string              `json:"generator"`
	Audience   string              `json:"audience"`
	Trigger    string              `json:"trigger"`
	LinkBase   string              `json:"linkBase,omitempty"`
	Characters []ShopCharacter     `json:"characters"`
	Items      map[string]ShopItem `json:"items"`
}

var profIconName = map[string]string{
	"Alchemy": "trade_alchemy", "Blacksmithing": "trade_blacksmithing", "Enchanting": "trade_engraving",
	"Engineering": "trade_engineering", "Leatherworking": "inv_misc_armorkit_17", "Tailoring": "trade_tailoring",
	"Cooking": "inv_misc_food_15", "First Aid": "spell_holy_sealofsacrifice", "Fishing": "trade_fishing",
	"Mining": "trade_mining", "Herbalism": "spell_nature_naturetouchgrow", "Skinning": "inv_misc_pelt_wolf_01",
}

// BuildShop gathers the shop for the characters a target shows.
func BuildShop(db *DB, chars []*Char, audience, linkBase string, icons *Icons) Shop {
	shop := Shop{Format: 1, Generator: "Shingle companion " + Version, Audience: audience, Trigger: db.Trigger,
		LinkBase: linkBase, Items: map[string]ShopItem{}}
	if shop.Trigger == "" {
		shop.Trigger = "!craft"
	}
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
		it := ShopItem{Name: reagentName(db, id), Quality: 1}
		if info := db.Items[id]; info != nil && info.Quality >= 0 {
			it.Quality = info.Quality
		}
		it.Icon = iconOf("item", id)
		shop.Items[key] = it
	}

	for _, c := range chars {
		sc := ShopCharacter{Name: c.Key, Title: shopTitle(c), Class: c.Class, ClassFile: c.ClassFile, Race: c.Race, Level: c.Level,
			Guild: c.Guild, Note: strings.TrimSpace(c.Note), Updated: c.Updated}
		sc.Rule = strings.TrimSpace(c.RulePublic)
		if audience == "guild" && strings.TrimSpace(c.RuleGuild) != "" {
			sc.Rule = strings.TrimSpace(c.RuleGuild)
		}
		for _, prof := range c.ProfList() {
			p := c.Profs[prof]
			sp := ShopProfession{Name: prof, Skill: p.Skill, Max: p.Max, Icon: profIconName[prof]}
			if gathering[prof] {
				sc.Gathering = append(sc.Gathering, sp)
				continue
			}
			cats := map[string]*ShopCategory{}
			for _, r := range c.RecipeList(prof, audience) {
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
				sr := ShopRecipe{ID: r.ID, Name: r.Name, Item: r.Item, Quality: 1, Diff: r.Diff}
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
				offer := c.Offers[r.ID]
				_, sr.Price = offer.For(audience)
				if offer != nil {
					sr.Featured = offer.Star
					sr.GuildOnly = offer.GOnly && audience == "guild"
					sr.MatsIncl = offer.Mats == "incl" && sr.Price != ""
				}
				if cd := c.Cds[r.ID]; cd != nil {
					sr.Ready = cd.Ready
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
		for _, cd := range c.CooldownList() {
			sc.Cooldowns = append(sc.Cooldowns, ShopCooldown{ID: cd.ID, Name: cd.Name, Prof: cd.Prof, Ready: cd.Ready})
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
