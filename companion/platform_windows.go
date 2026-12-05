//go:build windows

package main

// Windows: a console only when there's something to ask, start with Windows
// through the user's Run key, and a background copy with no window at all.

import (
	"os"
	"os/exec"
	"syscall"
)

const backgroundSupported = true

const runKey = `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`
const runValue = "ShingleCompanion"

const (
	createNoWindow   = 0x08000000
	detachedProcess  = 0x00000008
	newProcessGroup  = 0x00000200
	attachParentProc = ^uintptr(0) // ATTACH_PARENT_PROCESS (-1)
)

func hidden(name string, args ...string) *exec.Cmd {
	c := exec.Command(name, args...)
	c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: createNoWindow}
	return c
}

// attachConsole gives this (windowless) program a console for setup:
// the one it was started from, or a new window when double-clicked.
func attachConsole() {
	k := syscall.NewLazyDLL("kernel32.dll")
	if r, _, _ := k.NewProc("AttachConsole").Call(attachParentProc); r == 0 {
		k.NewProc("AllocConsole").Call()
	}
	if f, err := os.OpenFile("CONOUT$", os.O_RDWR, 0); err == nil {
		os.Stdout, os.Stderr = f, f
	}
	if f, err := os.OpenFile("CONIN$", os.O_RDWR, 0); err == nil {
		os.Stdin = f
	}
}

func installAutostart(exe string) error {
	return hidden("reg", "add", runKey, "/v", runValue, "/t", "REG_SZ", "/d", `"`+exe+`" --background`, "/f").Run()
}

func removeAutostart() error {
	return hidden("reg", "delete", runKey, "/v", runValue, "/f").Run()
}

func autostartInstalled() bool {
	return hidden("reg", "query", runKey, "/v", runValue).Run() == nil
}

func spawnBackground(exe string) error {
	c := exec.Command(exe, "--background")
	c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: detachedProcess | newProcessGroup}
	return c.Start()
}
