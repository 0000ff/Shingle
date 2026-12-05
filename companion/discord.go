package main

// A small Discord webhook client: create, edit and delete the webhook's own messages.

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var ErrNotFound = errors.New("message not found")

var webhookRe = regexp.MustCompile(`^https://(?:(?:canary|ptb)\.)?discord(?:app)?\.com/api(?:/v\d+)?/webhooks/(\d+)/([\w-]+)`)

type Webhook struct {
	base   string     // https://discord.com/api/webhooks/{id}/{token}
	query  url.Values // thread_id, kept on every call
	ID     string
	client *http.Client
	sleep  func(time.Duration)
}

func NewWebhook(raw string) (*Webhook, error) {
	raw = strings.TrimSpace(raw)
	u, err := url.Parse(raw)
	if err != nil || !webhookRe.MatchString(raw) {
		return nil, fmt.Errorf("that doesn't look like a Discord webhook URL (https://discord.com/api/webhooks/...)")
	}
	m := webhookRe.FindStringSubmatch(raw)
	q := url.Values{}
	if t := u.Query().Get("thread_id"); t != "" {
		q.Set("thread_id", t)
	}
	return &Webhook{
		base:   strings.TrimRight(m[0], "/"),
		query:  q,
		ID:     m[1],
		client: &http.Client{Timeout: 20 * time.Second},
		sleep:  time.Sleep,
	}, nil
}

// Key identifies where messages live (webhook + thread) in the state file.
func (w *Webhook) Key() string {
	if t := w.query.Get("thread_id"); t != "" {
		return w.ID + "/" + t
	}
	return w.ID
}

func (w *Webhook) url(path string, extra url.Values) string {
	q := url.Values{}
	for k, v := range w.query {
		q[k] = v
	}
	for k, v := range extra {
		q[k] = v
	}
	s := w.base + path
	if len(q) > 0 {
		s += "?" + q.Encode()
	}
	return s
}

type apiError struct {
	Status int
	Body   string
}

func (e *apiError) Error() string {
	return fmt.Sprintf("Discord said %d: %s", e.Status, truncate(e.Body, 300))
}

// do sends a request, waiting out rate limits.
func (w *Webhook) do(method, u string, body any, out any) error {
	var payload []byte
	if body != nil {
		var err error
		if payload, err = json.Marshal(body); err != nil {
			return err
		}
	}
	for attempt := 0; attempt < 6; attempt++ {
		req, err := http.NewRequest(method, u, bytes.NewReader(payload))
		if err != nil {
			return err
		}
		if body != nil {
			req.Header.Set("Content-Type", "application/json")
		}
		req.Header.Set("User-Agent", "ShingleCompanion/"+Version)
		resp, err := w.client.Do(req)
		if err != nil {
			if attempt < 3 {
				w.sleep(time.Duration(2+attempt*3) * time.Second)
				continue
			}
			return err
		}
		data, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		resp.Body.Close()

		if resp.StatusCode == 429 {
			wait := 2.0
			var rl struct {
				RetryAfter float64 `json:"retry_after"`
			}
			if json.Unmarshal(data, &rl) == nil && rl.RetryAfter > 0 {
				wait = rl.RetryAfter
			} else if h := resp.Header.Get("Retry-After"); h != "" {
				if f, err := strconv.ParseFloat(h, 64); err == nil {
					wait = f
				}
			}
			w.sleep(time.Duration(wait*1000+250) * time.Millisecond)
			continue
		}
		if resp.StatusCode >= 500 && attempt < 3 {
			w.sleep(time.Duration(2+attempt*3) * time.Second)
			continue
		}
		if resp.StatusCode == 404 {
			return ErrNotFound
		}
		if resp.StatusCode >= 300 {
			return &apiError{resp.StatusCode, string(data)}
		}
		// be polite when the bucket is empty
		if resp.Header.Get("X-RateLimit-Remaining") == "0" {
			if f, err := strconv.ParseFloat(resp.Header.Get("X-RateLimit-Reset-After"), 64); err == nil && f > 0 {
				w.sleep(time.Duration(f*1000) * time.Millisecond)
			}
		}
		if out != nil && len(data) > 0 {
			return json.Unmarshal(data, out)
		}
		return nil
	}
	return fmt.Errorf("Discord kept rate limiting; will try again later")
}

type WebhookInfo struct {
	Name      string `json:"name"`
	ChannelID string `json:"channel_id"`
	GuildID   string `json:"guild_id"`
}

func (w *Webhook) Info() (*WebhookInfo, error) {
	var info WebhookInfo
	if err := w.do("GET", w.url("", nil), nil, &info); err != nil {
		if errors.Is(err, ErrNotFound) {
			return nil, fmt.Errorf("Discord doesn't know that webhook (deleted, or the URL was cut short)")
		}
		return nil, err
	}
	return &info, nil
}

type messageBody struct {
	Content         string         `json:"content"`
	Username        string         `json:"username,omitempty"`
	Embeds          []Embed        `json:"embeds"`
	AllowedMentions map[string]any `json:"allowed_mentions"`
}

func body(m Message, create bool) messageBody {
	b := messageBody{Embeds: m.Embeds, AllowedMentions: map[string]any{"parse": []string{}}}
	if create {
		b.Username = "Shingle"
	}
	return b
}

func (w *Webhook) Create(m Message) (string, error) {
	var msg struct {
		ID string `json:"id"`
	}
	if err := w.do("POST", w.url("", url.Values{"wait": {"true"}}), body(m, true), &msg); err != nil {
		return "", err
	}
	if msg.ID == "" {
		return "", fmt.Errorf("Discord didn't return a message id")
	}
	return msg.ID, nil
}

func (w *Webhook) Edit(id string, m Message) error {
	return w.do("PATCH", w.url("/messages/"+id, nil), body(m, false), nil)
}

func (w *Webhook) Delete(id string) error {
	err := w.do("DELETE", w.url("/messages/"+id, nil), nil, nil)
	if errors.Is(err, ErrNotFound) {
		return nil
	}
	return err
}
