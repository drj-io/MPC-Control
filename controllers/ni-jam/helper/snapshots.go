package main

// LOCK's snapshots, kept across a power-off. A controller script can't write a file, so it sends
// each snapshot it takes to the helper (cmdSave), and the helper keeps them all in
// snapshots.txt beside the script, as Lua the script reads back with loadfile:
//
//	-- Maschine JAM: LOCK snapshots (written by jam-helper)
//	return {
//	  [3] = { { track = 0, volume = 0.8125, pan = 0.5, sends = { 0, 0.25, 0, 0 }, mute = false, solo = false }, ... },
//	}
//
// cmdSave's data: <slot 0-63>, then for each track 15 bytes: the track's index (two 7-bit
// bytes, high first), then volume, pan and sends 1 to 4 as 14-bit values (0-16383 for 0-1, two
// bytes each, high first), then flags (1 mute, 2 solo).

import (
	"fmt"
	"os"
	"sort"
	"strings"
	"sync"
	"time"
)

const (
	snapshotSlots = 64
	trackBytes    = 15
	saveAfter     = time.Second // snapshots taken in a burst are written once
)

type trackSnap struct {
	track      int
	volume     float64
	pan        float64
	sends      [4]float64
	mute, solo bool
}

type snapshots struct {
	path  string
	mu    sync.Mutex
	slots map[int][]trackSnap
	timer *time.Timer
	log   func(string)
}

func newSnapshots(path string, log func(string)) *snapshots {
	return &snapshots{path: path, slots: map[int][]trackSnap{}, log: log}
}

func fourteen(hi, lo byte) float64 { return float64(int(hi&0x7F)<<7|int(lo&0x7F)) / 16383 }

// put keeps a snapshot (cmdSave's data) and writes the file a moment later.
func (s *snapshots) put(data []byte) error {
	slot := int(data[0])
	if slot >= snapshotSlots {
		return fmt.Errorf("slot %d is not one of 0 to %d", slot, snapshotSlots-1)
	}
	body := data[1:]
	if len(body)%trackBytes != 0 || len(body) == 0 {
		return fmt.Errorf("slot %d: %d bytes of tracks, not a multiple of %d", slot, len(body), trackBytes)
	}
	var tracks []trackSnap
	for at := 0; at < len(body); at += trackBytes {
		b := body[at : at+trackBytes]
		t := trackSnap{track: int(b[0])<<7 | int(b[1]), volume: fourteen(b[2], b[3]), pan: fourteen(b[4], b[5])}
		for i := range t.sends {
			t.sends[i] = fourteen(b[6+2*i], b[7+2*i])
		}
		t.mute, t.solo = b[14]&1 != 0, b[14]&2 != 0
		tracks = append(tracks, t)
	}
	s.mu.Lock()
	s.slots[slot] = tracks
	s.mu.Unlock()
	s.later()
	return nil
}

func (s *snapshots) forget(slot int) {
	s.mu.Lock()
	delete(s.slots, slot)
	s.mu.Unlock()
	s.later()
}

func (s *snapshots) later() {
	if s.path == "" {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.timer != nil {
		s.timer.Stop()
	}
	s.timer = time.AfterFunc(saveAfter, func() {
		if err := s.write(); err != nil && s.log != nil {
			s.log("snapshots not written: " + err.Error())
		}
	})
}

// flush writes the file now, if a write is waiting: when the helper stops.
func (s *snapshots) flush() error {
	s.mu.Lock()
	waiting := s.timer != nil && s.timer.Stop()
	s.mu.Unlock()
	if !waiting {
		return nil
	}
	return s.write()
}

func (s *snapshots) write() error {
	s.mu.Lock()
	text := s.text()
	s.mu.Unlock()
	return writeAtomically(s.path, []byte(text))
}

func num(f float64) string {
	return strings.TrimRight(strings.TrimRight(fmt.Sprintf("%.4f", f), "0"), ".")
}

// text is the file's contents.
func (s *snapshots) text() string {
	var b strings.Builder
	b.WriteString("-- Maschine JAM: LOCK snapshots (written by jam-helper; deleting this file forgets them)\nreturn {\n")
	slots := make([]int, 0, len(s.slots))
	for slot := range s.slots {
		slots = append(slots, slot)
	}
	sort.Ints(slots)
	for _, slot := range slots {
		fmt.Fprintf(&b, "  [%d] = {\n", slot)
		for _, t := range s.slots[slot] {
			fmt.Fprintf(&b, "    { track = %d, volume = %s, pan = %s, sends = { %s, %s, %s, %s }, mute = %t, solo = %t },\n",
				t.track, num(t.volume), num(t.pan), num(t.sends[0]), num(t.sends[1]), num(t.sends[2]), num(t.sends[3]), t.mute, t.solo)
		}
		b.WriteString("  },\n")
	}
	b.WriteString("}\n")
	return b.String()
}

// load reads the file the helper wrote before, so that a save keeps the snapshots it didn't
// change. A file it can't read is left as it is until the first save.
func (s *snapshots) load() {
	if s.path == "" {
		return
	}
	b, err := os.ReadFile(s.path)
	if err != nil {
		return
	}
	slots := map[int][]trackSnap{}
	slot := -1
	for _, line := range strings.Split(string(b), "\n") {
		line = strings.TrimSpace(line)
		var n int
		if _, err := fmt.Sscanf(line, "[%d] = {", &n); err == nil {
			slot = n
			continue
		}
		var t trackSnap
		_, err := fmt.Sscanf(line, "{ track = %d, volume = %g, pan = %g, sends = { %g, %g, %g, %g }, mute = %t, solo = %t },",
			&t.track, &t.volume, &t.pan, &t.sends[0], &t.sends[1], &t.sends[2], &t.sends[3], &t.mute, &t.solo)
		if err == nil && slot >= 0 && slot < snapshotSlots {
			slots[slot] = append(slots[slot], t)
		}
	}
	s.mu.Lock()
	s.slots = slots
	s.mu.Unlock()
}
