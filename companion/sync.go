package main

// Keeping each Discord channel's posts in step with the saved data:
// each character's sign is one or more messages, edited in place, created
// when missing, and deleted when the sign is turned off.

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"
)

type Syncer struct {
	cfg          *Config
	state        *State
	icons        *Icons
	hooks        map[string]*Webhook
	broken       map[string]string // webhook or token -> reason we stopped using it
	now          func() int64
	logf         func(format string, a ...any)
	newHook      func(string) (*Webhook, error)
	newGitHub    func(token string) *GitHub
	tokenProblem bool
}

func NewSyncer(cfg *Config, state *State, icons *Icons, logf func(string, ...any)) *Syncer {
	return &Syncer{
		cfg: cfg, state: state, icons: icons, hooks: map[string]*Webhook{}, broken: map[string]string{},
		now: func() int64 { return time.Now().Unix() }, logf: logf, newHook: NewWebhook, newGitHub: NewGitHub,
	}
}

// syncWeb publishes the shop data to the target's gist, making the gist the first time.
func (s *Syncer) syncWeb(i int, db *DB, now int64) bool {
	t := &s.cfg.Targets[i]
	if _, bad := s.broken["web:"+t.Token]; bad {
		return false
	}
	audience := t.Audience
	if audience == "" {
		audience = "guild"
	}
	data := BuildShop(db, SignsFor(db, *t, now), audience, s.cfg.LinkBase, s.icons).JSON()
	sum := sha256.Sum256(data)
	h := hex.EncodeToString(sum[:8])
	if t.GistID != "" && s.state.Web[t.GistID] == h {
		return false
	}
	gh := s.newGitHub(t.Token)
	if t.GistID != "" {
		err := gh.UpdateGist(t.GistID, data)
		if err == nil {
			s.state.Web[t.GistID] = h
			s.logf("web shop: updated")
			return true
		}
		var ge *ghError
		if !(errors.As(err, &ge) && ge.Status == 404) {
			s.reportWeb(t, err)
			return false
		}
		s.logf("web shop: its gist is gone; making a new one (the shop link changes)")
	}
	id, err := gh.CreateGist(data)
	if err != nil {
		s.reportWeb(t, err)
		return false
	}
	t.GistID = id
	s.state.Web[id] = h
	if err := s.cfg.Save(); err != nil {
		s.logf("couldn't save settings: %v", err)
	}
	if u := s.cfg.ShopURL(); u != "" {
		s.logf("web shop: published. Your shop: %s", u)
	} else {
		s.logf("web shop: published to gist %s", id)
	}
	return true
}

func (s *Syncer) reportWeb(t *Target, err error) {
	var ge *ghError
	if errors.As(err, &ge) && (ge.Status == 401 || ge.Status == 403 || ge.Status == 404) {
		// 404 on making a gist is GitHub's answer to a token without gist permission
		s.broken["web:"+t.Token] = err.Error()
		s.tokenProblem = true
		if ge.Status == 401 {
			s.logf("web shop: GitHub doesn't accept the token any more (expired or deleted).")
		} else {
			s.logf("web shop: GitHub won't let this token create gists (%d %s).", ge.Status, ge.Message)
		}
		return
	}
	s.logf("web shop: %v (will try again on the next save)", err)
}

// TokenProblem: the web shop's token was refused (it needs replacing).
func (s *Syncer) TokenProblem() bool { return s.tokenProblem }

// ResetWeb forgets a refused token, after a new one is given.
func (s *Syncer) ResetWeb() {
	s.tokenProblem = false
	for k := range s.broken {
		if strings.HasPrefix(k, "web:") {
			delete(s.broken, k)
		}
	}
}

func (s *Syncer) hook(t Target) (*Webhook, error) {
	if w, ok := s.hooks[t.Webhook]; ok {
		return w, nil
	}
	w, err := s.newHook(t.Webhook)
	if err != nil {
		return nil, err
	}
	s.hooks[t.Webhook] = w
	return w, nil
}

func targetLabel(t Target) string {
	if t.Name != "" {
		return t.Name
	}
	return t.Audience + " channel"
}

// SignsFor lists the characters a target shows, in posting order.
func SignsFor(db *DB, t Target, now int64) []*Char {
	want := map[string]bool{}
	for _, k := range t.Characters {
		want[strings.ToLower(strings.TrimSpace(k))] = true
	}
	var own []*Char
	guilds := map[string]bool{}
	for _, c := range db.Chars {
		// the guild directory follows the guilds your characters are in,
		// whether or not their own sign is shown
		if c.Guild != "" {
			guilds[c.Guild] = true
		}
		if !c.HasSign() {
			continue
		}
		if len(want) > 0 && !want[strings.ToLower(c.Key)] {
			continue
		}
		own = append(own, c)
	}
	sort.Slice(own, func(i, j int) bool { return own[i].Key < own[j].Key })
	if !(t.GuildDirectory && t.Audience == "guild") {
		return own
	}
	var peers []*Char
	for _, c := range db.Guild {
		if c.HasSign() && guilds[c.Guild] && now-c.Seen < 30*86400 {
			peers = append(peers, c)
		}
	}
	sort.Slice(peers, func(i, j int) bool { return peers[i].Key < peers[j].Key })
	return append(own, peers...)
}

// one channel can carry both a guild and a public post
func stateKey(w *Webhook, t Target) string { return w.Key() + "|" + t.Audience }

func hashMessage(m Message) string {
	data, _ := json.Marshal(m)
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:8])
}

func (s *Syncer) opts(t Target, db *DB, now int64) RenderOpts {
	o := RenderOpts{Audience: t.Audience, LinkBase: s.cfg.LinkBase, Trigger: db.Trigger, Now: now, Icons: s.icons}
	o.ShopURL = s.cfg.ShopURL()
	switch t.Listing {
	case "full":
	case "sign":
		o.SignOnly = true
	default:
		o.SignOnly = o.ShopURL != ""
	}
	return o
}

// Sync brings every target up to date. It returns the next time something
// changes by itself (a cooldown becoming ready), or 0.
func (s *Syncer) Sync(db *DB) int64 {
	now := s.now()
	var next int64
	dirty := false
	// the web shop first, so Discord can link to it from the very first post
	for i := range s.cfg.Targets {
		if s.cfg.Targets[i].IsWeb() && s.syncWeb(i, db, now) {
			dirty = true
		}
	}
	for _, t := range s.cfg.Targets {
		if t.IsWeb() {
			continue
		}
		if _, bad := s.broken[t.Webhook]; bad {
			continue
		}
		w, err := s.hook(t)
		if err != nil {
			s.logf("%s: %v", targetLabel(t), err)
			s.broken[t.Webhook] = err.Error()
			continue
		}
		posted := s.state.Messages[stateKey(w, t)]
		if posted == nil {
			posted = map[string]*PostedChar{}
			s.state.Messages[stateKey(w, t)] = posted
		}
		keep := map[string]bool{}
		for _, c := range SignsFor(db, t, now) {
			keep[c.Key] = true
			for _, cd := range c.CooldownList() {
				if cd.Ready > now && (next == 0 || cd.Ready < next) {
					next = cd.Ready
				}
			}
			pc := posted[c.Key]
			if pc == nil {
				pc = &PostedChar{}
				posted[c.Key] = pc
			}
			if s.syncChar(t, w, c.Key, pc, RenderMessages(c, db, s.opts(t, db, now))) {
				dirty = true
			}
		}
		for key, pc := range posted {
			if keep[key] {
				continue
			}
			if s.trim(t, w, key, pc, 0) {
				dirty = true
			}
			if len(pc.Parts) == 0 {
				delete(posted, key)
				s.logf("%s: removed %s", targetLabel(t), key)
			}
		}
	}
	if dirty {
		if err := s.state.Save(); err != nil {
			s.logf("couldn't save state: %v", err)
		}
	}
	if s.icons != nil {
		s.icons.Save()
	}
	return next
}

// syncChar edits, creates and deletes one character's messages to match msgs.
func (s *Syncer) syncChar(t Target, w *Webhook, key string, pc *PostedChar, msgs []Message) bool {
	changed := false
	for i, m := range msgs {
		h := hashMessage(m)
		if i < len(pc.Parts) {
			p := pc.Parts[i]
			if p.Hash == h {
				continue
			}
			err := w.Edit(p.MessageID, m)
			if err == nil {
				p.Hash = h
				changed = true
				s.logf("%s: updated %s%s", targetLabel(t), key, partLabel(i, len(msgs)))
				continue
			}
			if !errors.Is(err, ErrNotFound) {
				s.report(t, key, err)
				return changed
			}
			// someone deleted that message: post it again
		}
		id, err := w.Create(m)
		if err != nil {
			s.report(t, key, err)
			return changed
		}
		if i < len(pc.Parts) {
			pc.Parts[i] = &Posted{MessageID: id, Hash: h}
		} else {
			pc.Parts = append(pc.Parts, &Posted{MessageID: id, Hash: h})
		}
		changed = true
		s.logf("%s: posted %s%s", targetLabel(t), key, partLabel(i, len(msgs)))
	}
	if s.trim(t, w, key, pc, len(msgs)) {
		changed = true
	}
	return changed
}

// trim deletes messages past the first n.
func (s *Syncer) trim(t Target, w *Webhook, key string, pc *PostedChar, n int) bool {
	changed := false
	for len(pc.Parts) > n {
		last := pc.Parts[len(pc.Parts)-1]
		if err := w.Delete(last.MessageID); err != nil {
			s.report(t, key, err)
			return changed
		}
		pc.Parts = pc.Parts[:len(pc.Parts)-1]
		changed = true
	}
	return changed
}

func partLabel(i, n int) string {
	if n <= 1 {
		return ""
	}
	return fmt.Sprintf(" (part %d of %d)", i+1, n)
}

func (s *Syncer) report(t Target, key string, err error) {
	var api *apiError
	if errors.As(err, &api) && (api.Status == 401 || api.Status == 403) {
		s.broken[t.Webhook] = err.Error()
		s.logf("%s: Discord refused the webhook (%d). Was it deleted? Run with --setup to add a new one.", targetLabel(t), api.Status)
		return
	}
	s.logf("%s: %s: %v", targetLabel(t), key, err)
}

// RemoveAll deletes every message this program posted.
func (s *Syncer) RemoveAll() {
	for _, t := range s.cfg.Targets {
		if t.IsWeb() {
			continue
		}
		w, err := s.hook(t)
		if err != nil {
			continue
		}
		posted := s.state.Messages[stateKey(w, t)]
		for key, pc := range posted {
			s.trim(t, w, key, pc, 0)
			if len(pc.Parts) == 0 {
				delete(posted, key)
				s.logf("%s: removed %s", targetLabel(t), key)
			}
		}
	}
	_ = s.state.Save()
}
