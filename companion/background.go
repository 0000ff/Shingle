package main

// Running quietly: one copy at a time, a log file instead of a window, and a
// tiny local control line so a newly started copy can ask the running one
// for its version or tell it to stop (for example to update it).

import (
	"bufio"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const controlAddr = "127.0.0.1:47613"

var exitFn = os.Exit

// claimInstance takes the control line; nil means another copy is running.
func claimInstance() net.Listener {
	l, err := net.Listen("tcp", controlAddr)
	if err != nil {
		return nil
	}
	return l
}

// serveControl answers "version" and "quit" from later copies.
func serveControl(l net.Listener, logf func(string, ...any)) {
	for {
		conn, err := l.Accept()
		if err != nil {
			return
		}
		go func(c net.Conn) {
			defer c.Close()
			_ = c.SetDeadline(time.Now().Add(3 * time.Second))
			line, _ := bufio.NewReader(c).ReadString('\n')
			switch strings.TrimSpace(line) {
			case "version":
				fmt.Fprintln(c, Version)
			case "quit":
				fmt.Fprintln(c, "bye")
				logf("Stopping (asked by another copy of Shingle).")
				go func() { time.Sleep(200 * time.Millisecond); exitFn(0) }()
			}
		}(conn)
	}
}

// control sends one command to the running copy and returns its answer.
func control(cmd string) (string, error) {
	c, err := net.DialTimeout("tcp", controlAddr, time.Second)
	if err != nil {
		return "", err
	}
	defer c.Close()
	_ = c.SetDeadline(time.Now().Add(3 * time.Second))
	fmt.Fprintln(c, cmd)
	line, err := bufio.NewReader(c).ReadString('\n')
	return strings.TrimSpace(line), err
}

// stopRunning asks the running copy to stop and waits until it has.
func stopRunning() bool {
	if _, err := control("quit"); err != nil {
		return false
	}
	for i := 0; i < 30; i++ {
		time.Sleep(200 * time.Millisecond)
		if l := claimInstance(); l != nil {
			l.Close()
			return true
		}
	}
	return false
}

// logTo sends log lines to a file next to the settings (kept under ~1 MB).
func logTo(dir string) (string, io.Writer) {
	path := filepath.Join(dir, "companion.log")
	_ = os.MkdirAll(dir, 0o755)
	if fi, err := os.Stat(path); err == nil && fi.Size() > 1<<20 {
		_ = os.Remove(path + ".old")
		_ = os.Rename(path, path+".old")
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o644)
	if err != nil {
		return path, io.Discard
	}
	return path, f
}
