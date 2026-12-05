// Shingle companion: keeps your Shingle web shop up to date.
//
// It reads what the Shingle addon saves (WTF/Account/*/SavedVariables/Shingle.lua)
// and publishes it to a GitHub gist, which the shop page reads, whenever WoW
// saves: when you log out, or click "Update shop now" in game. On Windows it
// sets itself up once, then runs with no window and starts with Windows.
package main

import (
	"bufio"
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

var Version = "2.0.0"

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

// On Windows a double-clicked console closes at once; keep messages readable.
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

// setup asks for the GitHub token and where the shop page is.
func setup(cfg *Config) {
	fmt.Println()
	fmt.Println("Your shop's data goes in a GitHub gist (unlisted: only people with the link find it).")
	fmt.Println("Make a token that can only write gists:")
	fmt.Println("  github.com > Settings > Developer settings > Personal access tokens > Tokens (classic)")
	fmt.Println("  > Generate new token (classic): tick only \"gist\", set no expiry or a long one, Generate.")
	fmt.Println()
	token, login := askToken()
	if token == "" {
		if cfg.Token == "" {
			fatal("No token, so there's nowhere to publish the shop. Run me again when you have one.")
		}
		return
	}
	cfg.Token = token
	def := cfg.ShopBase
	if def == "" {
		def = "https://" + strings.ToLower(login) + ".github.io/Shingle/"
	}
	fmt.Println()
	fmt.Println("Where is your shop page? With the Shingle repository on GitHub and Pages turned on")
	fmt.Println("(Settings > Pages > Deploy from a branch > main, /docs), it's:")
	if a := ask("  " + def + "  [Enter to accept, or paste another]: "); a != "" {
		def = a
	}
	cfg.ShopBase = def
	if err := cfg.Save(); err != nil {
		fatal("Couldn't save settings to %s: %v", cfg.path, err)
	}
	fmt.Printf("\nSaved to %s\n", cfg.path)
}

func main() {
	var (
		configPath = flag.String("config", "", "settings file (default: next to the program, else your user config folder)")
		wowPath    = flag.String("wow", "", "World of Warcraft folder (found automatically if not given)")
		once       = flag.Bool("once", false, "update the shop once and exit")
		doSetup    = flag.Bool("setup", false, "give a new GitHub token, or change where the shop page is")
		version    = flag.Bool("version", false, "print the version")
		exportShop = flag.String("export-shop", "", "write the shop's data (shingle.json) to this file and exit")
		stopFlag   = flag.Bool("stop", false, "stop the copy running in the background")
		uninstall  = flag.Bool("uninstall", false, "stop the background copy and don't start with Windows any more")
	)
	flag.BoolVar(&background, "background", false, "run with no window (used when starting with Windows)")
	flag.BoolVar(&noPause, "no-pause", false, "don't wait for Enter before closing (Windows)")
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
		fmt.Println("Shingle companion " + Version + " - your web shop, kept up to date")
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
		if cfg.Token == "" {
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

	files := SavedFiles(forever)
	if len(files) == 0 && !background {
		fmt.Println("\nNo Shingle data yet. Install the Shingle addon, log in, open your professions once,")
		fmt.Println("then log out (or click \"Update shop now\" in the Shingle window). I'll keep watching.")
	}

	icons := LoadIcons(filepath.Join(filepath.Dir(cfg.path), "icons.json"), logf)

	if *exportShop != "" {
		db, err := readDB(files)
		if err != nil {
			fatal("Couldn't read Shingle data: %v", err)
		}
		data := BuildShop(db, cfg.LinkBase, icons).JSON()
		if err := os.WriteFile(*exportShop, data, 0o644); err != nil {
			fatal("Couldn't write %s: %v", *exportShop, err)
		}
		icons.Save()
		fmt.Printf("Wrote %s (%d bytes)\n", *exportShop, len(data))
		return
	}

	if *doSetup || cfg.Token == "" {
		if cfg.Token == "" {
			fmt.Println("\nFirst run: let's connect your web shop.")
		}
		setup(cfg)
	}

	pub := NewPublisher(cfg, LoadState(filepath.Join(filepath.Dir(cfg.path), "state.json")), icons, logf)

	var lastSig string
	runOnce := func() {
		files = SavedFiles(forever)
		sig := signature(files)
		if sig == lastSig {
			return
		}
		time.Sleep(700 * time.Millisecond) // let WoW finish writing
		db, err := readDB(files)
		if err != nil {
			logf("Couldn't read Shingle data yet (%v); trying again shortly.", err)
			return
		}
		lastSig = sig
		pub.Publish(db)
	}

	runOnce()
	// GitHub refused the token: offer to fix it right here
	if pub.TokenProblem() && !background {
		fmt.Println()
		fmt.Println(TokenHelp)
		if tok, _ := askToken(); tok != "" {
			pub.NewToken(tok)
			_ = cfg.Save()
			lastSig = ""
			runOnce()
		}
	}
	if u := cfg.ShopURL(); u != "" {
		logf("Your shop: %s", u)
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
			fmt.Println("Done. Shingle is running in the background and starts with Windows.")
			fmt.Println("Your shop updates whenever WoW saves (when you log out, or click \"Update shop now\").")
			fmt.Println("What it's doing is written to " + logPath)
			fmt.Println("(Double-click it again to change settings; run it with --uninstall to stop it for good.)")
			pause()
			return
		}
	}

	if background {
		logf("Watching for WoW to save.")
	} else {
		fmt.Println()
		logf("Watching for changes. Your shop updates when WoW saves (log out, or \"Update shop now\").")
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
