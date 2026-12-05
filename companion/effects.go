package main

// Tooltip text, tidied for the shop page: grammar codes resolved, the level
// a recipe needs, and a short one-line effect for searching.

import (
	"regexp"
	"strconv"
	"strings"
)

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

//----------------------------------------------------------------------------
// Effects, shortened to one line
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
