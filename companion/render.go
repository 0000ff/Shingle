package main

// Turning a character's sign into Discord messages, laid out to be scanned:
//
//   a header card     who you are, the house rule, professions and cooldowns
//   a card a heading  the profession window's categories ("Elixirs", "Potions", ...)
//                     in its order, or headings by role; each lists its recipes
//                     in two short lines, level first:
//
//                       `50` Flask of the Titans — +1200 max health · 2 hours   `15g`
//                       ↳ 30 Gromsblood · 10 Stonescale Oil · 1 Black Lotus · 1 Crystal Vial
//
// Prices only appear when you set one; the house rule covers the rest.

import (
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
)

type EmbedField struct {
	Name   string `json:"name"`
	Value  string `json:"value"`
	Inline bool   `json:"inline,omitempty"`
}

type EmbedFooter struct {
	Text string `json:"text"`
}

type EmbedAuthor struct {
	Name    string `json:"name"`
	IconURL string `json:"icon_url,omitempty"`
}

type EmbedImage struct {
	URL string `json:"url"`
}

type Embed struct {
	Author      *EmbedAuthor `json:"author,omitempty"`
	Title       string       `json:"title,omitempty"`
	URL         string       `json:"url,omitempty"`
	Description string       `json:"description,omitempty"`
	Color       int          `json:"color,omitempty"`
	Thumbnail   *EmbedImage  `json:"thumbnail,omitempty"`
	Fields      []EmbedField `json:"fields,omitempty"`
	Footer      *EmbedFooter `json:"footer,omitempty"`
	Timestamp   string       `json:"timestamp,omitempty"`
}

type Message struct {
	Embeds []Embed `json:"embeds"`
}

type RenderOpts struct {
	Audience string // "guild" or "public"
	LinkBase string // e.g. https://www.wowhead.com/forever/ ; "" = no links
	Trigger  string
	Now      int64
	Icons    *Icons // nil = no pictures
	ShopURL  string // the web shop, linked from the sign card
	SignOnly bool   // just the sign card (the recipes are in the web shop)
}

var classColors = map[string]int{
	"WARRIOR": 0xC69B6D, "PALADIN": 0xF48CBA, "HUNTER": 0xAAD372, "ROGUE": 0xFFF468, "PRIEST": 0xFFFFFF,
	"SHAMAN": 0x0070DD, "MAGE": 0x3FC7EB, "WARLOCK": 0x8788EE, "DRUID": 0xFF7C0A,
}

const brass = 0xD9A441

var profEmoji = map[string]string{
	"Alchemy": "⚗️", "Blacksmithing": "⚒️", "Enchanting": "✨", "Engineering": "⚙️", "Leatherworking": "🧤",
	"Tailoring": "🧵", "Cooking": "🍳", "First Aid": "🩹", "Fishing": "🎣", "Mining": "⛏️", "Herbalism": "🌿",
	"Skinning": "🔪", "Jewelcrafting": "💎", "Inscription": "📜",
}

func emojiFor(prof string) string {
	if e, ok := profEmoji[prof]; ok {
		return e
	}
	return "🛠️"
}

// Headings, in the order they're listed. Keys match Groups.lua.
type group struct {
	Key, Label, Emoji string
	Color             int
}

var groups = []group{
	{"tank", "Tanking & survival", "🛡️", 0x8C9BAB},
	{"phys", "Physical damage", "⚔️", 0xC69B6D},
	{"caster", "Spellcasting", "🔮", 0x8788EE},
	{"heal", "Healing & mana", "❤️", 0x3FC77E},
	{"resist", "Resistances", "🔥", 0xE8743B},
	{"utility", "Utility", "🌊", 0x3FA9F5},
	{"offense", "Offensive", "💥", 0xC0392B},
	{"food", "Food & drink", "🍖", 0xE6B35C},
	{"bandage", "Bandages", "🩹", 0xE8E8E8},
	{"transmute", "Transmutes", "✨", brass},
	{"reagent", "Crafting reagents", "🧪", 0x9B8B70},
	{"other", "Other", "📦", 0x777777},
}

func groupIndex(key string) int {
	for i, g := range groups {
		if g.Key == key {
			return i
		}
	}
	return len(groups) - 1 // other
}

const (
	maxDescription = 3900 // Discord allows 4096 per card
	maxMessageSize = 5800 // and 6000 across a message's cards
	maxCards       = 10
)

var mdEscaper = strings.NewReplacer(`\`, `\\`, `*`, `\*`, `_`, `\_`, `~`, `\~`, "`", "\\`", `|`, `\|`, `[`, `(`, `]`, `)`)

func md(s string) string { return mdEscaper.Replace(s) }

func (o RenderOpts) recipeLink(r *Recipe) string {
	if o.LinkBase == "" {
		return ""
	}
	base := strings.TrimRight(o.LinkBase, "/")
	if r.Item > 0 {
		return fmt.Sprintf("%s/item=%d", base, r.Item)
	}
	return fmt.Sprintf("%s/spell=%d", base, r.ID)
}

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	r := []rune(s)
	for len(string(r)) > n-1 {
		r = r[:len(r)-1]
	}
	return string(r) + "…"
}

func sortByName(rs []*Recipe) {
	sort.SliceStable(rs, func(i, j int) bool { return rs[i].Name < rs[j].Name })
}

func embedSize(e Embed) int {
	n := len([]rune(e.Title)) + len([]rune(e.Description))
	if e.Author != nil {
		n += len([]rune(e.Author.Name))
	}
	for _, f := range e.Fields {
		n += len([]rune(f.Name)) + len([]rune(f.Value))
	}
	if e.Footer != nil {
		n += len([]rune(e.Footer.Text))
	}
	return n
}

func messageSize(m Message) int {
	n := 0
	for _, e := range m.Embeds {
		n += embedSize(e)
	}
	return n
}

func shortCd(name string) string { return strings.TrimPrefix(name, "Transmute: ") }

//----------------------------------------------------------------------------
// Effects, shortened for a one-line listing
//----------------------------------------------------------------------------

var (
	grammarRe   = regexp.MustCompile(`(\d[\d,]*)(\s*)\|4([^:;|]*):([^;|]*);`)
	grammar2Re  = regexp.MustCompile(`\|4([^:;|]*):([^;|]*);`)
	sentenceRe  = regexp.MustCompile(`^(.+?[a-z0-9%)])\.\s+[A-Z(]`)
	increaseRe  = regexp.MustCompile(`(?i)^(?:increases|raises|improves|boosts) (?:the player's |your |the imbiber's |the )?(.+?) by (?:up to )?([\d,]+%?)(?: to ([\d,]+%?))?(.*)$`)
	critRe      = regexp.MustCompile(`(?i) and (?:your )?chance to get a critical hit by ([\d,]+%)`)
	durationRe  = regexp.MustCompile(`(?i) for (\d[\d,.]*\s*(?:sec|secs|seconds|min|mins|minutes|hour|hours|hr|hrs))\.?$`)
	restoresRe  = regexp.MustCompile(`(?i)\b([\d,]+) to ([\d,]+)\b`)
	requiresRe  = regexp.MustCompile(`^Requires Level (\d+)`)
	triggerList = []string{"Use:", "Equip:", "Chance on hit:"}
)

func cleanGrammar(s string) string {
	s = grammarRe.ReplaceAllStringFunc(s, func(m string) string {
		p := grammarRe.FindStringSubmatch(m)
		if p[1] == "1" {
			return p[1] + p[2] + p[3]
		}
		return p[1] + p[2] + p[4]
	})
	return grammar2Re.ReplaceAllString(s, "$2")
}

// ShortEffect turns tooltip lines into one short phrase:
// "Use: Raises maximum health by 1200 for 2 hours. Only one flask..." -> "+1200 max health · 2 hours"
func ShortEffect(fx []string, isSpell bool) string {
	text, prefix := "", ""
	for _, l := range fx {
		l = strings.TrimSpace(cleanGrammar(l))
		for _, t := range triggerList {
			if strings.HasPrefix(l, t) {
				text = strings.TrimSpace(strings.TrimPrefix(l, t))
				if t != "Use:" {
					prefix = t + " "
				}
				break
			}
		}
		if text != "" {
			break
		}
	}
	if text == "" && isSpell && len(fx) > 0 {
		text = strings.TrimSpace(cleanGrammar(fx[0]))
	}
	if text == "" {
		return ""
	}
	if m := sentenceRe.FindStringSubmatch(text); m != nil {
		text = m[1]
	}
	text = strings.TrimSuffix(text, ".")
	dur := ""
	if m := durationRe.FindStringSubmatch(text); m != nil {
		dur = m[1]
		text = strings.TrimSpace(text[:len(text)-len(m[0])])
	}
	if m := increaseRe.FindStringSubmatch(text); m != nil {
		stat, n, upto, rest := m[1], m[2], m[3], m[4]
		stat = strings.Replace(stat, "maximum health", "max health", 1)
		amount := "+" + n
		if upto != "" {
			amount += "–" + upto
		}
		rest = critRe.ReplaceAllString(rest, " & +$1 crit")
		text = strings.TrimSpace(amount + " " + stat + rest)
	} else {
		text = restoresRe.ReplaceAllString(text, "$1–$2")
	}
	if dur != "" {
		text += " · " + dur
	}
	return truncate(prefix+text, 110)
}

func requiredLevel(fx []string) int {
	for _, l := range fx {
		if m := requiresRe.FindStringSubmatch(l); m != nil {
			n, _ := strconv.Atoi(m[1])
			return n
		}
	}
	return 0
}

//----------------------------------------------------------------------------
// The header card
//----------------------------------------------------------------------------

func headerCard(c *Char, o RenderOpts) Embed {
	e := Embed{Title: "🪧 " + c.Key, Color: classColors[c.ClassFile]}
	if e.Color == 0 {
		e.Color = brass
	}
	if c.ClassFile != "" && o.Icons != nil {
		e.Thumbnail = &EmbedImage{URL: IconURL("classicon_" + strings.ToLower(c.ClassFile))}
	}

	var desc []string
	var who []string
	if c.Level > 0 {
		who = append(who, fmt.Sprintf("Level %d", c.Level))
	}
	if c.Race != "" {
		who = append(who, c.Race)
	}
	if c.Class != "" {
		who = append(who, c.Class)
	}
	line := strings.Join(who, " ")
	if c.Guild != "" {
		if line != "" {
			line += " · "
		}
		line += "<" + c.Guild + ">"
	}
	if line != "" {
		desc = append(desc, "*"+md(line)+"*")
	}
	rule := strings.TrimSpace(c.RulePublic)
	if o.Audience == "guild" && strings.TrimSpace(c.RuleGuild) != "" {
		rule = strings.TrimSpace(c.RuleGuild)
	}
	if rule != "" {
		desc = append(desc, "", "> **"+md(rule)+"**")
	}
	if note := strings.TrimSpace(c.Note); note != "" {
		desc = append(desc, md(note))
	}
	if o.ShopURL != "" {
		e.URL = o.ShopURL
		n := 0
		for _, prof := range c.ProfList() {
			if p := c.Profs[prof]; p != nil && !gathering[prof] {
				n += len(c.RecipeList(prof, o.Audience))
			}
		}
		desc = append(desc, "", fmt.Sprintf("🛒 **[Browse the shop](%s)**: %d recipes, with materials and prices", o.ShopURL, n))
	}
	e.Description = strings.Join(desc, "\n")

	var profs []string
	for _, prof := range c.ProfList() {
		p := c.Profs[prof]
		l := emojiFor(prof) + " " + prof
		if p.Skill > 0 {
			l += fmt.Sprintf(" **%d**", p.Skill)
		}
		profs = append(profs, l)
	}
	if len(profs) > 0 {
		e.Fields = append(e.Fields, EmbedField{Name: "Professions", Value: truncate(strings.Join(profs, "\n"), 1024), Inline: true})
	}
	var cds []string
	for _, cd := range c.CooldownList() {
		if cd.Ready <= o.Now {
			cds = append(cds, "✅ "+md(shortCd(cd.Name))+" · **ready**")
		} else {
			cds = append(cds, fmt.Sprintf("⏳ %s · <t:%d:R>", md(shortCd(cd.Name)), cd.Ready))
		}
	}
	if len(cds) > 0 {
		name := "Cooldowns"
		if allTransmutes(c) {
			name = "Transmutes"
		}
		e.Fields = append(e.Fields, EmbedField{Name: name, Value: truncate(strings.Join(cds, "\n"), 1024), Inline: true})
	}
	return e
}

func allTransmutes(c *Char) bool {
	n := 0
	for _, cd := range c.CooldownList() {
		if !strings.HasPrefix(cd.Name, "Transmute") {
			return false
		}
		n++
	}
	return n > 0
}

//----------------------------------------------------------------------------
// One recipe: two lines
//----------------------------------------------------------------------------

type listed struct {
	r     *Recipe
	prof  string
	head  string // sort key of its heading
	label string // the heading as shown
	color int
	level int
	fx    []string
}

// palette for the game-category cards, one colour per heading in turn
var catColors = []int{0x8788EE, 0x3FC77E, 0xE8743B, 0x3FA9F5, 0xC69B6D, 0xD9A441, 0xC0392B, 0x9B8B70, 0x8C9BAB, 0xF48CBA}

// heading for a recipe: the profession window's category (default) or its role
func heading(c *Char, prof string, r *Recipe, db *DB) (key, label string, color int) {
	if db.Headings == "role" {
		gi := groupIndex(groupOf(c, r))
		g := groups[gi]
		return fmt.Sprintf("%03d", gi), g.Emoji + " " + g.Label, g.Color
	}
	cat := r.Cat
	if cat == "" {
		cat = "Other"
	}
	order := r.CatOrder
	if order < 0 {
		order = 99999
	}
	return fmt.Sprintf("%s|%05d|%s", prof, order, cat), emojiFor(prof) + " " + cat, 0
}

func reagentName(db *DB, item int) string {
	if it := db.Items[item]; it != nil && it.Name != "" {
		return it.Name
	}
	return fmt.Sprintf("item %d", item)
}

// the level a recipe needs, as a fixed-width tag that lines up down the card
func levelTag(level int) string {
	if level <= 0 {
		return "`--`"
	}
	return "`" + strings.Replace(fmt.Sprintf("%2d", level), " ", " ", 1) + "`"
}

func recipeEntry(c *Char, l listed, db *DB, o RenderOpts) string {
	r := l.r
	name := "**" + md(r.Name) + "**"
	if link := o.recipeLink(r); link != "" {
		name = "**[" + md(r.Name) + "](" + link + ")**"
	}
	name = levelTag(l.level) + " " + name
	offer := c.Offers[r.ID]
	if offer != nil && offer.GOnly && o.Audience == "guild" {
		name += " 🔒"
	}
	var bits []string
	if eff := ShortEffect(l.fx, r.Item == 0); eff != "" {
		bits = append(bits, md(eff))
	}
	if cd := c.Cds[r.ID]; cd != nil {
		if cd.Ready > o.Now {
			bits = append(bits, fmt.Sprintf("⏳ <t:%d:R>", cd.Ready))
		} else {
			bits = append(bits, "✅ ready")
		}
	}
	line := name
	if len(bits) > 0 {
		line += " — " + strings.Join(bits, " · ")
	}
	// a price only when one is set; the house rule covers everything else
	if _, price := offer.For(o.Audience); price != "" {
		tag := "`" + strings.ReplaceAll(price, "`", "'") + "`"
		if offer.Mats == "incl" {
			tag += " incl. mats"
		}
		line += "  " + tag
	}
	if len(r.Reagents) > 0 {
		var parts []string
		for _, rg := range r.Reagents {
			parts = append(parts, fmt.Sprintf("%d %s", max(rg.Qty, 1), md(reagentName(db, rg.Item))))
		}
		line += "\n↳ *" + strings.Join(parts, " · ") + "*"
	}
	return line
}

func groupOf(c *Char, r *Recipe) string {
	if o := c.Offers[r.ID]; o != nil && o.Group != "" {
		return o.Group
	}
	if strings.HasPrefix(r.Name, "Transmute") {
		return "transmute"
	}
	if r.Group != "" {
		return r.Group
	}
	return "other"
}

//----------------------------------------------------------------------------
// The whole sign
//----------------------------------------------------------------------------

// RenderMessages builds a character's sign: the header card, then a card per
// heading, packed into as few messages as Discord allows.
func RenderMessages(c *Char, db *DB, o RenderOpts) []Message {
	cards := []Embed{headerCard(c, o)}

	var all []listed
	for _, prof := range c.ProfList() {
		if o.SignOnly {
			break
		}
		for _, r := range c.RecipeList(prof, o.Audience) {
			if off := c.Offers[r.ID]; off == nil || !off.Star {
				continue
			}
			l := listed{r: r, prof: prof}
			l.head, l.label, l.color = heading(c, prof, r, db)
			if r.Item > 0 {
				if it := db.Items[r.Item]; it != nil {
					l.fx = it.Fx
				}
			} else {
				l.fx = db.Spells[r.ID]
			}
			l.level = requiredLevel(l.fx)
			all = append(all, l)
		}
	}
	// by heading, then strongest (highest required level) first, then name
	sort.SliceStable(all, func(i, j int) bool {
		if all[i].head != all[j].head {
			return all[i].head < all[j].head
		}
		if all[i].level != all[j].level {
			return all[i].level > all[j].level
		}
		return all[i].r.Name < all[j].r.Name
	})

	headCount := 0
	for i := 0; i < len(all); {
		title := all[i].label
		color := all[i].color
		if color == 0 {
			color = catColors[headCount%len(catColors)]
		}
		headCount++
		var entries []string
		j := i
		for ; j < len(all) && all[j].head == all[i].head; j++ {
			entries = append(entries, recipeEntry(c, all[j], db, o))
		}
		// one card per heading; a very long heading continues on the next card
		cur := ""
		for _, entry := range entries {
			if cur != "" && len(cur)+len(entry)+2 > maxDescription {
				cards = append(cards, Embed{Title: title, Color: color, Description: cur})
				title = all[i].label + " (continued)"
				cur = ""
			}
			if cur != "" {
				cur += "\n\n"
			}
			cur += entry
		}
		cards = append(cards, Embed{Title: title, Color: color, Description: cur})
		i = j
	}

	trigger := o.Trigger
	if trigger == "" {
		trigger = "!craft"
	}
	last := &cards[len(cards)-1]
	last.Footer = &EmbedFooter{Text: fmt.Sprintf("Whisper \"%s <item>\" in game for anything else · Shingle", trigger)}
	if c.Updated > 0 {
		last.Timestamp = time.Unix(c.Updated, 0).UTC().Format(time.RFC3339)
	}

	var msgs []Message
	cur := Message{}
	for _, card := range cards {
		if len(cur.Embeds) > 0 && (len(cur.Embeds) >= maxCards || messageSize(cur)+embedSize(card) > maxMessageSize) {
			msgs = append(msgs, cur)
			cur = Message{}
		}
		cur.Embeds = append(cur.Embeds, card)
	}
	return append(msgs, cur)
}
