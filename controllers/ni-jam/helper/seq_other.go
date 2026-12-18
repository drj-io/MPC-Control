//go:build !linux

package main

import "errors"

// The MIDI ports need the MPC's sequencer (seq_linux.go). Elsewhere there is none.
var errNoMidi = errors.New("it needs the MPC's MIDI (Linux)")

func openMidi() (midiIO, error) { return nil, errNoMidi }

func hurry() error { return nil }
