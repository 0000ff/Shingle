package main

// A reader for WoW SavedVariables files: a list of `Name = value` lines where
// value is a Lua literal (tables, strings, numbers, booleans, nil).
// Tables become map[string]any; numeric keys become their decimal text ("17635").

import (
	"fmt"
	"strconv"
	"strings"
)

type luaParser struct {
	s   string
	pos int
}

func ParseSavedVariables(src string) (map[string]any, error) {
	p := &luaParser{s: src}
	out := map[string]any{}
	for {
		p.skip()
		if p.pos >= len(p.s) {
			return out, nil
		}
		name := p.ident()
		if name == "" {
			return nil, p.errf("expected a variable name")
		}
		p.skip()
		if !p.eat('=') {
			return nil, p.errf("expected '=' after %s", name)
		}
		v, err := p.value()
		if err != nil {
			return nil, err
		}
		out[name] = v
	}
}

func (p *luaParser) errf(format string, a ...any) error {
	line := 1 + strings.Count(p.s[:min(p.pos, len(p.s))], "\n")
	return fmt.Errorf("line %d: %s", line, fmt.Sprintf(format, a...))
}

// skip whitespace and comments
func (p *luaParser) skip() {
	for p.pos < len(p.s) {
		c := p.s[p.pos]
		switch {
		case c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == ';':
			p.pos++
		case strings.HasPrefix(p.s[p.pos:], "--[["):
			end := strings.Index(p.s[p.pos+4:], "]]")
			if end < 0 {
				p.pos = len(p.s)
			} else {
				p.pos += 4 + end + 2
			}
		case strings.HasPrefix(p.s[p.pos:], "--"):
			end := strings.IndexByte(p.s[p.pos:], '\n')
			if end < 0 {
				p.pos = len(p.s)
			} else {
				p.pos += end
			}
		default:
			return
		}
	}
}

func (p *luaParser) eat(c byte) bool {
	if p.pos < len(p.s) && p.s[p.pos] == c {
		p.pos++
		return true
	}
	return false
}

func isIdent(c byte, first bool) bool {
	return c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (!first && c >= '0' && c <= '9')
}

func (p *luaParser) ident() string {
	start := p.pos
	for p.pos < len(p.s) && isIdent(p.s[p.pos], p.pos == start) {
		p.pos++
	}
	return p.s[start:p.pos]
}

func (p *luaParser) value() (any, error) {
	p.skip()
	if p.pos >= len(p.s) {
		return nil, p.errf("unexpected end of file")
	}
	c := p.s[p.pos]
	switch {
	case c == '{':
		return p.table()
	case c == '"' || c == '\'':
		return p.str()
	case c == '-' || c == '.' || (c >= '0' && c <= '9'):
		return p.number()
	default:
		word := p.ident()
		switch word {
		case "true":
			return true, nil
		case "false":
			return false, nil
		case "nil":
			return nil, nil
		case "inf":
			return 1e308, nil
		case "nan":
			return 0.0, nil
		}
		return nil, p.errf("unexpected %q", word)
	}
}

func (p *luaParser) number() (any, error) {
	start := p.pos
	if p.s[p.pos] == '-' {
		p.pos++
		// WoW can write -inf / -nan
		if strings.HasPrefix(p.s[p.pos:], "inf") {
			p.pos += 3
			return -1e308, nil
		}
		if strings.HasPrefix(p.s[p.pos:], "nan") {
			p.pos += 3
			return 0.0, nil
		}
	}
	if strings.HasPrefix(p.s[p.pos:], "0x") || strings.HasPrefix(p.s[p.pos:], "0X") {
		p.pos += 2
		for p.pos < len(p.s) && strings.IndexByte("0123456789abcdefABCDEF", p.s[p.pos]) >= 0 {
			p.pos++
		}
		n, err := strconv.ParseInt(strings.Replace(strings.Replace(p.s[start:p.pos], "0x", "", 1), "0X", "", 1), 16, 64)
		if err != nil {
			return nil, p.errf("bad number %q", p.s[start:p.pos])
		}
		return float64(n), nil
	}
	for p.pos < len(p.s) && strings.IndexByte("0123456789.eE+-", p.s[p.pos]) >= 0 {
		// a '-' or '+' only belongs to the number right after an exponent
		if (p.s[p.pos] == '-' || p.s[p.pos] == '+') && !(p.pos > start && (p.s[p.pos-1] == 'e' || p.s[p.pos-1] == 'E')) {
			break
		}
		p.pos++
	}
	f, err := strconv.ParseFloat(p.s[start:p.pos], 64)
	if err != nil {
		return nil, p.errf("bad number %q", p.s[start:p.pos])
	}
	return f, nil
}

func (p *luaParser) str() (string, error) {
	q := p.s[p.pos]
	p.pos++
	var b strings.Builder
	for p.pos < len(p.s) {
		c := p.s[p.pos]
		if c == q {
			p.pos++
			return b.String(), nil
		}
		if c == '\\' && p.pos+1 < len(p.s) {
			p.pos++
			e := p.s[p.pos]
			switch e {
			case 'n':
				b.WriteByte('\n')
			case 'r':
				b.WriteByte('\r')
			case 't':
				b.WriteByte('\t')
			case 'a':
				b.WriteByte('\a')
			case 'b':
				b.WriteByte('\b')
			case 'f':
				b.WriteByte('\f')
			case 'v':
				b.WriteByte('\v')
			case '\n':
				b.WriteByte('\n')
			case 'x':
				if p.pos+2 < len(p.s) {
					if n, err := strconv.ParseUint(p.s[p.pos+1:p.pos+3], 16, 8); err == nil {
						b.WriteByte(byte(n))
						p.pos += 2
					}
				}
			default:
				if e >= '0' && e <= '9' {
					end := p.pos
					for end < len(p.s) && end < p.pos+3 && p.s[end] >= '0' && p.s[end] <= '9' {
						end++
					}
					n, _ := strconv.Atoi(p.s[p.pos:end])
					b.WriteByte(byte(n))
					p.pos = end - 1
				} else {
					b.WriteByte(e) // \" \\ \'
				}
			}
			p.pos++
			continue
		}
		b.WriteByte(c)
		p.pos++
	}
	return "", p.errf("unterminated string")
}

func keyText(k any) string {
	switch v := k.(type) {
	case string:
		return v
	case float64:
		if v == float64(int64(v)) {
			return strconv.FormatInt(int64(v), 10)
		}
		return strconv.FormatFloat(v, 'g', -1, 64)
	case bool:
		return strconv.FormatBool(v)
	}
	return fmt.Sprint(k)
}

func (p *luaParser) table() (map[string]any, error) {
	p.pos++ // {
	t := map[string]any{}
	n := 0
	for {
		p.skip()
		if p.pos >= len(p.s) {
			return nil, p.errf("unterminated table")
		}
		if p.eat('}') {
			return t, nil
		}
		var key string
		if p.s[p.pos] == '[' && !strings.HasPrefix(p.s[p.pos:], "[[") {
			p.pos++
			k, err := p.value()
			if err != nil {
				return nil, err
			}
			p.skip()
			if !p.eat(']') {
				return nil, p.errf("expected ']'")
			}
			p.skip()
			if !p.eat('=') {
				return nil, p.errf("expected '='")
			}
			key = keyText(k)
		} else {
			// name = value, or a positional value
			save := p.pos
			id := p.ident()
			p.skip()
			if id != "" && id != "true" && id != "false" && id != "nil" && p.eat('=') {
				key = id
			} else {
				p.pos = save
				n++
				key = strconv.Itoa(n)
			}
		}
		v, err := p.value()
		if err != nil {
			return nil, err
		}
		if v != nil {
			t[key] = v
		}
		p.skip()
		if !p.eat(',') && !p.eat(';') {
			p.skip()
			if p.eat('}') {
				return t, nil
			}
			return nil, p.errf("expected ',' or '}'")
		}
	}
}
