//go:build !linux

package main

import "errors"

// The JAM is reached through Linux's usbfs (usb_linux.go). Elsewhere there is no JAM, only the
// simulator.

func findJam() string { return "" }

func openJam(string) (jamDevice, error) { return nil, errors.New("a JAM needs the MPC (Linux)") }

func interfaceDriver(string) string { return "" }

func readTrimmed(string) string { return "" }
