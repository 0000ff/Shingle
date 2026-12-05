package main

// Finding WoW: Forever and the Shingle.lua files it saves.

import (
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
)

const flavor = "_forever_"

// forever folder for a path that is the WoW root, the _forever_ folder, or anything inside it
func foreverDir(p string) string {
	if p == "" {
		return ""
	}
	p = filepath.Clean(p)
	for dir := p; ; dir = filepath.Dir(dir) {
		if strings.EqualFold(filepath.Base(dir), flavor) {
			return dir
		}
		if fi, err := os.Stat(filepath.Join(dir, flavor)); err == nil && fi.IsDir() {
			return filepath.Join(dir, flavor)
		}
		if filepath.Dir(dir) == dir {
			return ""
		}
	}
}

func candidateRoots() []string {
	var out []string
	if exe, err := os.Executable(); err == nil {
		out = append(out, filepath.Dir(exe))
	}
	if wd, err := os.Getwd(); err == nil {
		out = append(out, wd)
	}
	home, _ := os.UserHomeDir()
	switch runtime.GOOS {
	case "windows":
		for d := 'C'; d <= 'Z'; d++ {
			drive := string(d) + `:\`
			if _, err := os.Stat(drive); err != nil {
				continue
			}
			for _, sub := range []string{
				`World of Warcraft`, `Program Files (x86)\World of Warcraft`, `Program Files\World of Warcraft`,
				`Games\World of Warcraft`, `Battle.net\World of Warcraft`, `Blizzard\World of Warcraft`,
				`Program Files (x86)\Battle.net\World of Warcraft`,
			} {
				out = append(out, filepath.Join(drive, sub))
			}
		}
	case "darwin":
		out = append(out, "/Applications/World of Warcraft", filepath.Join(home, "Applications/World of Warcraft"))
	default:
		for _, sub := range []string{
			"Games/battlenet/drive_c/Program Files (x86)/World of Warcraft",
			"Games/world-of-warcraft/drive_c/Program Files (x86)/World of Warcraft",
			".wine/drive_c/Program Files (x86)/World of Warcraft",
		} {
			out = append(out, filepath.Join(home, sub))
		}
	}
	return out
}

// FindForever returns the _forever_ folder: the configured one, or the first found.
func FindForever(configured string) string {
	if configured != "" {
		return foreverDir(configured)
	}
	for _, c := range candidateRoots() {
		if d := foreverDir(c); d != "" {
			if _, err := os.Stat(filepath.Join(d, "WTF")); err == nil {
				return d
			}
		}
	}
	return ""
}

// SavedFiles lists WTF/Account/<account>/SavedVariables/Shingle.lua, one per account.
func SavedFiles(forever string) []string {
	if forever == "" {
		return nil
	}
	matches, _ := filepath.Glob(filepath.Join(forever, "WTF", "Account", "*", "SavedVariables", "Shingle.lua"))
	sort.Strings(matches)
	return matches
}

func accountOf(file string) string {
	return filepath.Base(filepath.Dir(filepath.Dir(file)))
}
