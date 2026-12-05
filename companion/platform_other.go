//go:build !windows

package main

// Elsewhere the companion runs in its terminal window as before.

const backgroundSupported = false

func attachConsole()                {}
func installAutostart(string) error { return nil }
func removeAutostart() error        { return nil }
func autostartInstalled() bool      { return false }
func spawnBackground(string) error  { return nil }
