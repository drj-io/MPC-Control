// jam-helper runs on the MPC, beside the MPC software, and makes a Native Instruments Maschine
// JAM a MIDI controller there. The JAM is not a MIDI device (on a computer NI's software makes it
// one); this program reads its buttons, strips and encoder over USB and lights it, and is its MIDI
// port for the MPC software, where the JAM's controller script (niJam.lua) does the rest. It
// also plays the keyboard and the strum strips itself, and keeps LOCK's snapshots.
//
//	jam-helper run [-dir FOLDER]                 be the JAM's MIDI port, until stopped
//	jam-helper sim [-dir FOLDER] [-listen ADDR]  the same with a JAM in a browser (see sim.go)
//	jam-helper probe [-dir FOLDER]               check a real JAM, with someone at it (probe.go)
//	jam-helper version
//
// FOLDER is the JAM's folder on the MPC (the script's): jam-map.json, if the probe wrote one, is
// read from it, and snapshots.txt is kept there. jam-helper.sh passes it.
package main

import (
	"flag"
	"fmt"
	"log"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
)

const (
	version       = "1.0"
	mapFileName   = "jam-map.json"
	snapsFileName = "snapshots.txt"
	defaultListen = "127.0.0.1:8740"
)

func usage() {
	fmt.Fprintln(os.Stderr, `usage:
  jam-helper run [-dir FOLDER]                  be the JAM's MIDI port for the MPC, until stopped
  jam-helper sim [-dir FOLDER] [-listen ADDR]   the same, with a JAM in a web browser
  jam-helper probe [-dir FOLDER]                check a real JAM (asks questions)
  jam-helper version`)
	os.Exit(2)
}

func main() {
	log.SetFlags(0)
	if len(os.Args) < 2 {
		usage()
	}
	command := os.Args[1]
	flags := flag.NewFlagSet(command, flag.ExitOnError)
	dir := flags.String("dir", ".", "the JAM's folder on the MPC: jam-map.json and snapshots.txt")
	listen := flags.String("listen", defaultListen, "sim: where the page is served (this machine only)")
	flags.Parse(os.Args[2:])

	switch command {
	case "version":
		fmt.Println("jam-helper", version)
	case "probe":
		if err := runProbe(*dir); err != nil {
			log.Fatalf("probe: %v", err)
		}
	case "run", "sim":
		if err := run(command == "sim", *dir, *listen); err != nil {
			log.Fatalf("%s: %v", command, err)
		}
	default:
		usage()
	}
}

func run(simulate bool, dir, listen string) error {
	logf("jam-helper %s, folder %s", version, dir)
	var jamMapping *jamMap
	switch m, err := loadMap(filepath.Join(dir, mapFileName)); {
	case err == nil:
		jamMapping = m
		logf("the JAM's layout, corrected by %s: %s", mapFileName, m)
	case os.IsNotExist(err):
	default:
		logf("%v (the layout built in is used)", err)
	}
	snaps := newSnapshots(filepath.Join(dir, snapsFileName), func(s string) { logf("%s", s) })
	snaps.load()

	b := &bridge{jamMap: jamMapping, snaps: snaps, stop: make(chan struct{})}
	midi, err := openMidi()
	if err != nil {
		if !simulate {
			return fmt.Errorf("the MPC's MIDI: %w", err)
		}
		logf("no MIDI here (%v): the JAM's side only", err)
		midi = nullMidi{block: make(chan struct{})}
	}
	b.midi = midi
	if simulate {
		s := newSim()
		b.find = s.find()
		go func() {
			if err := serveSim(s, listen); err != nil {
				log.Fatalf("sim: %v", err)
			}
		}()
	} else {
		b.find = usbJams()
	}

	signals := make(chan os.Signal, 1)
	signal.Notify(signals, syscall.SIGTERM, syscall.SIGINT)
	go func() {
		s := <-signals
		logf("stopping (%v)", s)
		close(b.stop)
	}()
	err = b.run()
	if ferr := snaps.flush(); ferr != nil {
		logf("snapshots not written: %v", ferr)
	}
	return err
}
