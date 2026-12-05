package main

// Publishing the shop: build shingle.json and put it in the gist, making the
// gist the first time. Nothing is sent when the shop hasn't changed.

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
)

type Publisher struct {
	cfg          *Config
	state        *State
	icons        *Icons
	logf         func(format string, a ...any)
	newGitHub    func(token string) *GitHub
	tokenProblem bool // GitHub refused the token: stop until a new one is given
}

func NewPublisher(cfg *Config, state *State, icons *Icons, logf func(string, ...any)) *Publisher {
	return &Publisher{cfg: cfg, state: state, icons: icons, logf: logf, newGitHub: NewGitHub}
}

// Publish sends the shop if it changed. It reports whether it sent anything.
func (p *Publisher) Publish(db *DB) bool {
	if p.tokenProblem || p.cfg.Token == "" {
		return false
	}
	data := BuildShop(db, p.cfg.LinkBase, p.icons).JSON()
	if p.icons != nil {
		p.icons.Save()
	}
	sum := sha256.Sum256(data)
	hash := hex.EncodeToString(sum[:8])
	if p.cfg.GistID != "" && p.state.Hash == hash {
		return false
	}
	gh := p.newGitHub(p.cfg.Token)
	if p.cfg.GistID != "" {
		err := gh.UpdateGist(p.cfg.GistID, data)
		if err == nil {
			p.saved(hash)
			p.logf("Shop updated.")
			return true
		}
		var ge *ghError
		if !(errors.As(err, &ge) && ge.Status == 404) {
			p.report(err)
			return false
		}
		p.logf("The shop's gist is gone; making a new one (the shop link changes).")
	}
	id, err := gh.CreateGist(data)
	if err != nil {
		p.report(err)
		return false
	}
	p.cfg.GistID = id
	if err := p.cfg.Save(); err != nil {
		p.logf("Couldn't save settings: %v", err)
	}
	p.saved(hash)
	p.logf("Shop published: %s", p.cfg.ShopURL())
	return true
}

func (p *Publisher) saved(hash string) {
	p.state.Hash = hash
	if err := p.state.Save(); err != nil {
		p.logf("Couldn't save state: %v", err)
	}
}

func (p *Publisher) report(err error) {
	var ge *ghError
	if errors.As(err, &ge) && (ge.Status == 401 || ge.Status == 403 || ge.Status == 404) {
		// 404 on making a gist is GitHub's answer to a token without gist permission
		p.tokenProblem = true
		if ge.Status == 401 {
			p.logf("GitHub doesn't accept the token any more (expired or deleted). Double-click the companion to give it a new one.")
		} else {
			p.logf("GitHub won't let this token write gists (%d %s). Double-click the companion to give it a new one.", ge.Status, ge.Message)
		}
		return
	}
	p.logf("Couldn't update the shop: %v (trying again on the next save)", err)
}

// TokenProblem: GitHub refused the token; it needs replacing.
func (p *Publisher) TokenProblem() bool { return p.tokenProblem }

// NewToken starts using a replacement token.
func (p *Publisher) NewToken(token string) {
	p.cfg.Token = token
	p.tokenProblem = false
	p.state.Hash = ""
}
