package main

// The bridge: a JAM (real or simulated) on one side, the MPC's MIDI on the other, core in the
// middle. It waits for a JAM, makes the MIDI ports while it is there, and takes them away when it
// goes, so that the MPC software loads and unloads the script with the JAM.

import (
	"errors"
	"fmt"
	"log"
	"runtime"
	"sync"
	"time"
)

// jamDevice is a JAM: the real one (usb_linux.go) or the simulator's (sim.go).
type jamDevice interface {
	read() ([]byte, error) // the next input report; nil, nil when nothing came for a while
	write([]byte) error    // a light report
	close()
	String() string
}

var errGone = errors.New("the JAM was unplugged")

// midiIO is the MPC's side (seq_linux.go).
type midiIO interface {
	open() error // make the ports: a JAM is here
	close()      // take them away
	send(port, midiMsg) error
	read() ([]midiMsg, error) // what the script sent; always sleeps or fails
}

const (
	lookEvery  = time.Second           // how often a missing JAM is looked for
	frameEvery = 10 * time.Millisecond // how often the lights are brought up to date
)

type bridge struct {
	midi    midiIO
	jamMap  *jamMap
	snaps   *snapshots
	find    func() (jamDevice, error) // the next JAM, or nil, nil for none yet
	mu      sync.Mutex
	current *core
	stop    chan struct{}
}

func logf(format string, args ...any) { log.Printf(format, args...) }

// run serves one JAM after another until stop is closed.
func (b *bridge) run() error {
	go b.fromScript()
	for {
		dev, err := b.find()
		if err != nil {
			logf("%v", err)
		}
		if dev == nil {
			select {
			case <-b.stop:
				return nil
			case <-time.After(lookEvery):
			}
			continue
		}
		if err := b.serve(dev); err != nil {
			logf("%v", err)
		}
		select {
		case <-b.stop:
			return nil
		default:
		}
	}
}

// serve runs one JAM until it goes away or the bridge stops.
func (b *bridge) serve(dev jamDevice) error {
	defer dev.close()
	logf("found the %s", dev)
	now := time.Now()
	c := newCore(b.jamMap, b.snaps, func(p port, m midiMsg) {
		if err := b.midi.send(p, m); err != nil {
			logf("sending to the MPC: %v", err)
		}
	}, func(s string) { logf("%s", s) }, now)
	b.mu.Lock()
	b.current = c
	b.mu.Unlock()
	defer func() {
		b.mu.Lock()
		b.current = nil
		b.mu.Unlock()
		b.midi.close()
		logf("the MIDI ports are gone")
	}()
	if err := b.midi.open(); err != nil {
		return fmt.Errorf("making the MIDI ports: %w", err)
	}
	logf(`the MIDI ports are there: "%s %s", "%s %s" and "%s %s"`, seqMainClient, seqControlPort,
		seqMainClient, seqLightsPort, seqKeysClient, seqKeysPort)

	done := make(chan error, 1)
	go func() { // the JAM's reports, on a real-time thread: a pad press waits for nothing
		runtime.LockOSThread()
		if err := hurry(); err != nil {
			logf("reading the JAM at normal priority: %v", err)
		}
		for {
			report, err := dev.read()
			if err != nil {
				done <- err
				return
			}
			if report == nil {
				continue
			}
			b.mu.Lock()
			c.input(report)
			b.mu.Unlock()
		}
	}()
	tick := time.NewTicker(frameEvery)
	defer tick.Stop()
	for {
		select {
		case err := <-done:
			if errors.Is(err, errGone) {
				logf("the JAM went away")
				return nil
			}
			return fmt.Errorf("reading the JAM: %w", err)
		case <-b.stop:
			b.dark(dev)
			return nil
		case t := <-tick.C:
			b.mu.Lock()
			reports := c.frame(t)
			b.mu.Unlock()
			for _, r := range reports {
				if err := dev.write(r); err != nil {
					if errors.Is(err, errGone) {
						logf("the JAM went away")
						return nil
					}
					logf("lighting the JAM: %v", err)
					break
				}
			}
		}
	}
}

// dark switches every light off: the helper is stopping.
func (b *bridge) dark(dev jamDevice) {
	var off lights
	for _, r := range [][]byte{monoReport(&off), rgbReport(&off), stripReport(&off)} {
		dev.write(r)
	}
}

// fromScript passes what the script sends on to the JAM being served.
func (b *bridge) fromScript() {
	for {
		msgs, err := b.midi.read()
		if err != nil {
			logf("reading the MPC's MIDI: %v", err)
			time.Sleep(time.Second)
			continue
		}
		now := time.Now()
		b.mu.Lock()
		if b.current != nil {
			for _, m := range msgs {
				b.current.fromScript(m, now)
			}
		}
		b.mu.Unlock()
	}
}

// usbJams finds the real JAM, one at a time.
func usbJams() func() (jamDevice, error) {
	reported := ""
	return func() (jamDevice, error) {
		dir := findJam()
		if dir == "" {
			if reported != "none" {
				logf("waiting for a JAM to be plugged in")
				reported = "none"
			}
			return nil, nil
		}
		dev, err := openJam(dir)
		if err != nil {
			if reported != err.Error() {
				reported = err.Error()
				return nil, err
			}
			return nil, nil
		}
		reported = ""
		return dev, nil
	}
}
