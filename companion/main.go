// Shingle companion: keeps your web shop and Discord sign up to date.
//
// It reads what the Shingle addon saves (WTF/Account/*/SavedVariables/Shingle.lua)
// and publishes it whenever WoW saves: when you log out, or press "Save for
// Discord" in game. On Windows it sets itself up once, then runs with no window
// and starts with Windows, so updating the shop takes nothing but playing.
package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

var Version = "1.6.0"

var logOut io.Writer = os.Stdout

func logf(format string, a ...any) {
	fmt.Fprintf(logOut, "%s  %s\n", time.Now().Format("2006-01-02 15:04:05"), fmt.Sprintf(format, a...))
}

// background mode: no window, so nothing to show and nobody to ask
var background bool

func fatal(format string, a ...any) {
	if background {
		logf(format, a...)
		os.Exit(1)
	}
	fmt.Fprintf(os.Stderr, "\n"+format+"\n", a...)
	pause()
	os.Exit(1)
}

// On Windows a double-clicked console closes at once; keep errors readable.
var noPause bool

func pause() {
	if runtime.GOOS == "windows" && !noPause {
		fmt.Print("\nPress Enter to close.")
		bufio.NewReader(os.Stdin).ReadString('\n')
	}
}

var in *bufio.Reader

func ask(prompt string) string {
	if background {
		return ""
	}
	if in == nil {
		in = bufio.NewReader(os.Stdin)
	}
	fmt.Print(prompt)
	s, _ := in.ReadString('\n')
	return strings.TrimSpace(s)
}

func readDB(files []string) (*DB, error) {
	db := NewDB()
	for _, f := range files {
		data, err := os.ReadFile(f)
		if err != nil {
			return nil, err
		}
		vars, err := ParseSavedVariables(string(data))
		if err != nil {
			return nil, fmt.Errorf("%s: %v", f, err)
		}
		db.Merge(LoadDB(vars))
	}
	return db, nil
}

// signature changes whenever WoW rewrites any of the files
func signature(files []string) string {
	var b strings.Builder
	for _, f := range files {
		if fi, err := os.Stat(f); err == nil {
			fmt.Fprintf(&b, "%s:%d:%d;", f, fi.ModTime().UnixNano(), fi.Size())
		}
	}
	return b.String()
}

// askToken asks for a GitHub token until one works and can write gists ("" to give up).
func askToken() (token, login string) {
	for {
		token = ask("Paste the token (or press Enter to skip): ")
		if token == "" {
			return "", ""
		}
		var can string
		var err error
		if login, can, err = NewGitHub(token).Login(); err != nil {
			fmt.Println("  " + err.Error())
			continue
		}
		if can == "no" {
			fmt.Println("  Signed in as " + login + ", but this token doesn't have the gist box ticked.")
			fmt.Println(TokenHelp)
			continue
		}
		fmt.Printf("  Signed in as %s\n", login)
		if can == "" {
			fmt.Println("  (A fine-grained token: it needs Account permissions > Gists: Read and write.)")
		}
		return token, login
	}
}

// setup asks what to add: a Discord channel or the web shop.
func setup(cfg *Config, forever string) {
	fmt.Println()
	fmt.Println("What would you like to add?")
	fmt.Println("  1) A Discord channel   - a sign card (and recipes, if you like) kept up to date")
	fmt.Println("  2) The web shop        - a page like your profession window, published through GitHub")
	if a := ask("Choose 1 or 2 [1]: "); a == "2" {
		setupWeb(cfg)
		return
	}
	setupDiscord(cfg, forever)
}

func setupWeb(cfg *Config) {
	fmt.Println()
	fmt.Println("Set up the web shop")
	fmt.Println("-------------------")
	fmt.Println("Your shop data goes in a GitHub gist (an unlisted one: only people with the link find it).")
	fmt.Println("Make a token that can only write gists:")
	fmt.Println("  github.com > Settings > Developer settings > Personal access tokens > Tokens (classic)")
	fmt.Println("  > Generate new token (classic): tick only \"gist\", set no expiry or a long one, Generate.")
	fmt.Println()
	token, login := askToken()
	if token == "" {
		return
	}
	// a web shop already set up: just give it the new token (it keeps its link)
	for i := range cfg.Targets {
		if cfg.Targets[i].IsWeb() {
			cfg.Targets[i].Token = token
			if err := cfg.Save(); err != nil {
				fatal("Couldn't save settings to %s: %v", cfg.path, err)
			}
			fmt.Println("Updated the web shop's token.")
			return
		}
	}
	def := cfg.ShopBase
	if def == "" {
		def = "https://" + strings.ToLower(login) + ".github.io/Shingle/"
	}
	fmt.Println()
	fmt.Println("Where is your shop page? If you put the Shingle repository on GitHub with Pages turned on")
	fmt.Println("(Settings > Pages > Deploy from a branch > main, /docs), it's:")
	if a := ask("  " + def + "  [enter to accept, or paste another]: "); a != "" {
		def = a
	}
	cfg.ShopBase = def
	t := Target{Type: "web", Name: "web shop", Audience: "guild", Token: token}
	fmt.Println()
	fmt.Println("The shop shows your guild prices and guild-only recipes (it's for your guildmates).")
	cfg.Targets = append(cfg.Targets, t)
	if err := cfg.Save(); err != nil {
		fatal("Couldn't save settings to %s: %v", cfg.path, err)
	}
	fmt.Printf("\nSaved to %s\n", cfg.path)
	fmt.Println("Your Discord sign will now link to the shop instead of listing recipes.")
	fmt.Println("(To list them in Discord as well, set \"listing\": \"full\" on the Discord channel in that file.)")
}

func setupDiscord(cfg *Config, forever string) {
	fmt.Println()
	fmt.Println("Add a Discord channel")
	fmt.Println("---------------------")
	fmt.Println("In Discord: Server Settings > Integrations > Webhooks > New Webhook,")
	fmt.Println("pick the channel for your sign, then Copy Webhook URL.")
	fmt.Println("(You need the Manage Webhooks permission, or ask an officer for a URL.)")
	fmt.Println()
	var w *Webhook
	var raw string
	for {
		raw = ask("Paste the webhook URL: ")
		if raw == "" {
			return
		}
		var err error
		if w, err = NewWebhook(raw); err != nil {
			fmt.Println("  " + err.Error())
			continue
		}
		info, err := w.Info()
		if err != nil {
			fmt.Println("  " + err.Error())
			continue
		}
		fmt.Printf("  Connected: webhook %q\n", info.Name)
		break
	}
	fmt.Println()
	fmt.Println("Who reads that channel?")
	fmt.Println("  1) My guild    - shows guild prices and guild-only recipes")
	fmt.Println("  2) Everyone    - shows public prices only")
	t := Target{Webhook: raw, Audience: "guild"}
	if a := ask("Choose 1 or 2 [1]: "); a == "2" {
		t.Audience = "public"
	}
	t.Name = ask("A name for this channel, for the log (e.g. guild #crafting) [enter to skip]: ")
	if t.Audience == "guild" {
		if a := strings.ToLower(ask("Also post signs of guildmates who run Shingle (a guild crafting directory)? y/N: ")); a == "y" || a == "yes" {
			t.GuildDirectory = true
		}
	}
	if db, err := readDB(SavedFiles(forever)); err == nil && len(db.Chars) > 1 {
		var names []string
		for k, c := range db.Chars {
			if c.HasSign() {
				names = append(names, k)
			}
		}
		if len(names) > 1 {
			fmt.Printf("\nCharacters with a sign: %s\n", strings.Join(names, ", "))
			if a := ask("Post all of them here? Y/n: "); strings.HasPrefix(strings.ToLower(a), "n") {
				list := ask("Which ones (comma separated): ")
				for _, n := range strings.Split(list, ",") {
					if n = strings.TrimSpace(n); n != "" {
						t.Characters = append(t.Characters, n)
					}
				}
			}
		}
	}
	cfg.Targets = append(cfg.Targets, t)
	if err := cfg.Save(); err != nil {
		fatal("Couldn't save settings to %s: %v", cfg.path, err)
	}
	fmt.Printf("\nSaved to %s\n", cfg.path)
}

func main() {
	var (
		configPath = flag.String("config", "", "settings file (default: next to the program, else your user config folder)")
		wowPath    = flag.String("wow", "", "World of Warcraft folder (found automatically if not given)")
		once       = flag.Bool("once", false, "update Discord once and exit")
		preview    = flag.Bool("preview", false, "print what would be posted, without posting")
		doSetup    = flag.Bool("setup", false, "add a Discord channel")
		remove     = flag.Bool("remove", false, "delete every message this program posted")
		version    = flag.Bool("version", false, "print the version")
		exportShop = flag.String("export-shop", "", "write the web shop's data (shingle.json) to this file and exit")
		stopFlag   = flag.Bool("stop", false, "stop the copy running in the background")
		uninstall  = flag.Bool("uninstall", false, "stop the background copy and don't start with Windows any more")
	)
	flag.BoolVar(&background, "background", false, "run with no window (used when starting with Windows)")
	flag.BoolVar(&noPause, "no-pause", false, "don't wait for Enter on errors (Windows)")
	flag.Parse()
	if !background {
		attachConsole()
	}
	if *version {
		fmt.Println("Shingle companion " + Version)
		return
	}
	exe, _ := os.Executable()

	if *stopFlag || *uninstall {
		if stopRunning() {
			fmt.Println("Stopped the Shingle companion running in the background.")
		} else {
			fmt.Println("No Shingle companion was running.")
		}
		if *uninstall {
			_ = removeAutostart()
			fmt.Println("It won't start with Windows any more.")
		}
		pause()
		return
	}

	// one copy at a time
	ctl := claimInstance()
	if ctl == nil {
		if background {
			return // already running
		}
		running, _ := control("version")
		if running != Version {
			fmt.Printf("Updating the Shingle companion running in the background (%s to %s)...\n", running, Version)
			stopRunning()
		} else {
			fmt.Println("Shingle is already running in the background and keeping your shop up to date.")
			if a := strings.ToLower(ask("Press Enter to close, or type setup to change its settings: ")); a != "setup" {
				return
			}
			stopRunning()
			*doSetup = true
		}
		if ctl = claimInstance(); ctl == nil {
			fatal("Another copy of the Shingle companion is still running. Close it and try again.")
		}
	}

	if !background {
		fmt.Println("Shingle companion " + Version + " - your crafting shop, kept up to date")
	}
	path := *configPath
	if path == "" {
		path = defaultConfigPath()
	}
	cfg, err := LoadConfig(path)
	if err != nil {
		fatal("Couldn't read settings %s: %v", path, err)
	}
	logPath := filepath.Join(filepath.Dir(path), "companion.log")
	if background {
		logPath, logOut = logTo(filepath.Dir(path))
		if len(cfg.Targets) == 0 {
			fatal("Not set up yet: start the Shingle companion by double-clicking it.")
		}
		go serveControl(ctl, logf)
		logf("Shingle companion %s started in the background.", Version)
	}
	if *wowPath != "" {
		cfg.WoWPath = *wowPath
	}

	forever := FindForever(cfg.WoWPath)
	if forever == "" {
		fmt.Println("\nI couldn't find World of Warcraft: Forever.")
		p := ask("Paste your World of Warcraft folder (e.g. C:\\Program Files (x86)\\World of Warcraft): ")
		if forever = FindForever(p); forever == "" {
			fatal("No %s folder there. Run me again with --wow \"<your WoW folder>\".", flavor)
		}
		cfg.WoWPath = p
		_ = cfg.Save()
	}
	if !background {
		fmt.Println("WoW: Forever at " + forever)
	}

	// 1.4.0 set the web shop up with public prices; it's for guildmates, so it shows guild prices
	if !cfg.WebGuild {
		for i := range cfg.Targets {
			if cfg.Targets[i].IsWeb() && cfg.Targets[i].Audience == "public" {
				cfg.Targets[i].Audience = "guild"
			}
		}
		cfg.WebGuild = true
		_ = cfg.Save()
	}

	files := SavedFiles(forever)
	if len(files) == 0 {
		fmt.Println("\nNo Shingle data yet. Install the Shingle addon, log in, open your professions once,")
		fmt.Println("then log out (or click \"Save for Discord\" in the Shingle window). I'll keep watching.")
	} else {
		for _, f := range files {
			if !background {
				fmt.Println("Reading account " + accountOf(f))
			}
		}
	}

	icons := LoadIcons(filepath.Join(filepath.Dir(cfg.path), "icons.json"), logf)

	if *exportShop != "" {
		db, err := readDB(files)
		if err != nil {
			fatal("Couldn't read Shingle data: %v", err)
		}
		audience := "guild"
		for _, t := range cfg.Targets {
			if t.IsWeb() && t.Audience != "" {
				audience = t.Audience
			}
		}
		t := Target{Type: "web", Audience: audience}
		data := BuildShop(db, SignsFor(db, t, time.Now().Unix()), audience, cfg.LinkBase, icons).JSON()
		if err := os.WriteFile(*exportShop, data, 0o644); err != nil {
			fatal("Couldn't write %s: %v", *exportShop, err)
		}
		icons.Save()
		fmt.Printf("Wrote %s (%d bytes)\n", *exportShop, len(data))
		return
	}

	if *preview {
		db, err := readDB(files)
		if err != nil {
			fatal("Couldn't read Shingle data: %v", err)
		}
		targets := cfg.Targets
		if len(targets) == 0 {
			targets = []Target{{Audience: "guild", GuildDirectory: true}, {Audience: "public"}}
		}
		for _, t := range targets {
			fmt.Printf("\n===== %s (%s prices) =====\n", targetLabel(t), t.Audience)
			for _, c := range SignsFor(db, t, time.Now().Unix()) {
				msgs := RenderMessages(c, db, RenderOpts{Audience: t.Audience, LinkBase: cfg.LinkBase, Trigger: db.Trigger, Now: time.Now().Unix(), Icons: icons})
				for i, m := range msgs {
					fmt.Printf("\n--- %s%s\n", c.Key, partLabel(i, len(msgs)))
					enc := json.NewEncoder(os.Stdout)
					enc.SetEscapeHTML(false)
					enc.SetIndent("", "  ")
					_ = enc.Encode(m)
				}
			}
			icons.Save()
		}
		return
	}

	if *doSetup || len(cfg.Targets) == 0 {
		if len(cfg.Targets) == 0 {
			fmt.Println("\nFirst run: let's connect a Discord channel.")
		}
		setup(cfg, forever)
		for len(cfg.Targets) > 0 && strings.HasPrefix(strings.ToLower(ask("\nAdd another channel? y/N: ")), "y") {
			setup(cfg, forever)
		}
		if len(cfg.Targets) == 0 {
			fatal("No channel set up, nothing to do.")
		}
	}

	// existing setups: offer the web shop once (double-clicking can't pass --setup)
	hasWeb := false
	for _, t := range cfg.Targets {
		hasWeb = hasWeb || t.IsWeb()
	}
	if !hasWeb && !cfg.WebOffered && !*once && !*remove && !background {
		cfg.WebOffered = true
		_ = cfg.Save()
		fmt.Println("\nNew: a web shop, a page like your profession window that your Discord sign links to.")
		if a := strings.ToLower(ask("Set it up now? (you need a GitHub account) y/N: ")); strings.HasPrefix(a, "y") {
			setupWeb(cfg)
		} else {
			fmt.Println("OK. Run me with --setup any time to add it.")
		}
	}

	statePath := filepath.Join(filepath.Dir(cfg.path), "state.json")
	state := LoadState(statePath)
	syncer := NewSyncer(cfg, state, icons, logf)

	if *remove {
		syncer.RemoveAll()
		fmt.Println("Done.")
		return
	}

	var lastSig string
	var wake int64
	runOnce := func() bool {
		files = SavedFiles(forever)
		sig := signature(files)
		due := wake > 0 && time.Now().Unix() >= wake
		if sig == lastSig && !due {
			return true
		}
		if sig != lastSig {
			time.Sleep(700 * time.Millisecond) // let WoW finish writing
		}
		db, err := readDB(files)
		if err != nil {
			logf("Couldn't read Shingle data yet (%v); trying again shortly.", err)
			return false
		}
		lastSig = sig
		wake = syncer.Sync(db)
		if wake > 0 {
			wake += 3
		}
		return true
	}

	runOnce()
	// the web shop's token can't make gists: offer to fix it right here
	if syncer.TokenProblem() && !background {
		fmt.Println()
		fmt.Println(TokenHelp)
		if tok, _ := askToken(); tok != "" {
			for i := range cfg.Targets {
				if cfg.Targets[i].IsWeb() {
					cfg.Targets[i].Token = tok
				}
			}
			_ = cfg.Save()
			syncer.ResetWeb()
			lastSig = ""
			runOnce()
		}
	}
	if u := cfg.ShopURL(); u != "" {
		logf("Your shop: %s", u)
	} else {
		hasWeb := false
		for _, t := range cfg.Targets {
			hasWeb = hasWeb || t.IsWeb()
		}
		if !hasWeb {
			logf("Tip: run me with --setup to add the web shop (a page like your profession window).")
		}
	}
	if *once {
		return
	}

	// Windows: hand over to a copy with no window that starts with Windows
	if backgroundSupported && !background {
		if !cfg.BackgroundAsked {
			cfg.BackgroundAsked = true
			fmt.Println()
			fmt.Println("I can run quietly in the background from now on: no window, and starting with Windows,")
			fmt.Println("so your shop updates every time WoW saves without you doing anything.")
			cfg.Background = !strings.HasPrefix(strings.ToLower(ask("Run in the background? Y/n: ")), "n")
			_ = cfg.Save()
		}
		if cfg.Background {
			if err := installAutostart(exe); err != nil {
				fmt.Println("Couldn't set it to start with Windows: " + err.Error())
			}
			ctl.Close()
			if err := spawnBackground(exe); err != nil {
				fatal("Couldn't start in the background: %v", err)
			}
			fmt.Println()
			fmt.Println("Done. Shingle is now running in the background and starts with Windows.")
			fmt.Println("Your shop updates whenever WoW saves (when you log out, or click \"Save for Discord\").")
			fmt.Println("What it's doing is written to " + logPath)
			fmt.Println("(Double-click it again any time to change settings; run it with --uninstall to stop it for good.)")
			pause()
			return
		}
	}

	if background {
		logf("Watching for WoW to save.")
	} else {
		fmt.Println()
		logf("Watching for changes. Your shop updates when WoW saves (log out, or \"Save for Discord\").")
		logf("Leave this window open (minimise it). Ctrl+C to stop.")
	}

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, os.Interrupt)
	tick := time.NewTicker(time.Duration(cfg.Poll()) * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-stop:
			logf("Stopped.")
			return
		case <-tick.C:
			runOnce()
		}
	}
}
