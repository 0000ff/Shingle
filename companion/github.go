package main

// Publishing the shop's data to a GitHub gist. The token only needs
// permission to write gists (a classic token with the "gist" scope, or a
// fine-grained token with Account permissions > Gists: Read and write).

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

const shopFile = "shingle.json"

type GitHub struct {
	token  string
	api    string
	client *http.Client
}

func NewGitHub(token string) *GitHub {
	return &GitHub{token: strings.TrimSpace(token), api: "https://api.github.com", client: &http.Client{Timeout: 30 * time.Second}}
}

type ghError struct {
	Status  int
	Message string
}

func (e *ghError) Error() string { return fmt.Sprintf("GitHub said %d: %s", e.Status, e.Message) }

func (g *GitHub) do(method, path string, body any, out any) error {
	_, err := g.doH(method, path, body, out)
	return err
}

func (g *GitHub) doH(method, path string, body any, out any) (http.Header, error) {
	var rd io.Reader
	if body != nil {
		data, err := json.Marshal(body)
		if err != nil {
			return nil, err
		}
		rd = bytes.NewReader(data)
	}
	req, err := http.NewRequest(method, g.api+path, rd)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+g.token)
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("X-GitHub-Api-Version", "2022-11-28")
	req.Header.Set("User-Agent", "ShingleCompanion/"+Version)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := g.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	data, _ := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if resp.StatusCode >= 300 {
		var m struct {
			Message string `json:"message"`
		}
		_ = json.Unmarshal(data, &m)
		if m.Message == "" {
			m.Message = truncate(string(data), 200)
		}
		return resp.Header, &ghError{resp.StatusCode, m.Message}
	}
	if out != nil {
		return resp.Header, json.Unmarshal(data, out)
	}
	return resp.Header, nil
}

// Login checks the token and returns the account name, and whether it can
// write gists: "yes", "no", or "" when GitHub doesn't say (fine-grained tokens).
func (g *GitHub) Login() (login, canGist string, err error) {
	var u struct {
		Login string `json:"login"`
	}
	h, err := g.doH("GET", "/user", nil, &u)
	if err != nil {
		return "", "", err
	}
	if h != nil && h.Get("X-OAuth-Scopes") != "" || strings.HasPrefix(g.token, "ghp_") {
		canGist = "no"
		for _, sc := range strings.Split(h.Get("X-OAuth-Scopes"), ",") {
			if strings.TrimSpace(sc) == "gist" {
				canGist = "yes"
			}
		}
	}
	return u.Login, canGist, nil
}

// TokenHelp is what to do when a token can't write gists.
const TokenHelp = `The token can't create gists. On GitHub: Settings > Developer settings >
Personal access tokens > Tokens (classic) > Generate new token (classic), tick "gist"
(nothing else is needed), generate it and paste it here.
(A fine-grained token works too if it has Account permissions > Gists: Read and write.)`

type gistFiles map[string]map[string]string

// CreateGist makes a secret (unlisted) gist holding the shop data and returns its id.
func (g *GitHub) CreateGist(content []byte) (string, error) {
	var out struct {
		ID string `json:"id"`
	}
	err := g.do("POST", "/gists", map[string]any{
		"description": "Shingle shop (made by the Shingle companion app)",
		"public":      false,
		"files":       gistFiles{shopFile: {"content": string(content)}},
	}, &out)
	if err != nil {
		return "", err
	}
	return out.ID, nil
}

func (g *GitHub) UpdateGist(id string, content []byte) error {
	return g.do("PATCH", "/gists/"+id, map[string]any{
		"files": gistFiles{shopFile: {"content": string(content)}},
	}, nil)
}

// ShopURL is the address people open: the shop page with this gist.
func ShopURL(base, gistID string) string {
	if base == "" || gistID == "" {
		return ""
	}
	if !strings.HasSuffix(base, "/") {
		base += "/"
	}
	return base + "?shop=" + gistID
}
