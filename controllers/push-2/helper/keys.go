package main

// The keys' keyboard. In Note mode the Push's pads are a keyboard in a scale and layout chosen
// on the Push, but a pad always sends the same note, and a controller script can neither change
// a note nor send one to a track. So this program is also a MIDI keyboard on the MPC, called
// "Push 2 Keys": it hears the Push's pads itself, beside the MPC software, and for each pad
// plays the note the script's state names for it ("play"). The script keeps the pads to itself
// meanwhile, so the MPC software plays nothing of its own for them.
//
// To the MPC this is a keyboard like any other, so its notes go to the current track as they
// are. The MPC's Pad Perform (which changes what the MPC's own pads play) has no say in them.
//
// Hearing the pads also tells this program what is being played, in any layout: the display
// names the notes (or the drum pads) that are held, and for a moment after they are let go
// (heard, below; render.go draws them).
//
// The script uses the keyboard only while it knows it is there: every two seconds, while the
// keyboard is listening to the Push, the time is written to a file in the MPC's memory-only
// /tmp (keyboardFile). Without a fresh time there the script plays the keys through the MPC's
// pads instead.

import (
	"errors"
	"fmt"
	"os"
	"runtime"
	"slices"
	"sync"
	"time"
)

// errNoMidi is what opening the port says where there is no MIDI of the MPC's kind at all.
var errNoMidi = errors.New("it needs the MPC's MIDI")

const (
	padBase, padCount = 36, 64 // the Push's pads send the notes 36 to 99, from the bottom left
	keyboardFile      = "/tmp/push2-keys.lua"
	keyboardEvery     = 2 * time.Second // how often the Push is looked for and the time written
	keyboardRetry     = 10 * time.Second
	heardFor          = 1500 * time.Millisecond // how long what was played stays named after it is let go
)

// Play is what the keyboard is to play, from the script's state.
type Play struct {
	Notes []int `json:"notes"` // the note of each pad, from the bottom left; -1 for none
}

type midiKind byte

const (
	noteOn midiKind = iota
	noteOff
)

// midiMsg is a message from the Push or to the MPC: a note and its velocity.
type midiMsg struct {
	kind    midiKind
	channel byte
	number  byte
	value   byte
}

// keymap turns the Push's pad notes into the notes to play. It remembers what each held pad
// sounds, so that a note ends as the note it began, whatever has changed in between.
type keymap struct {
	notes    [padCount]int // what each pad plays, -1 for nothing
	playing  bool
	held     [padCount]int // the note each pad sounds, -1 while it is up
	sounding [128]int      // how many held pads sound each note

	// For the display, whatever the pads play: which are down, and which have been since none
	// was (a chord let go a finger at a time is still that chord).
	down   [padCount]bool
	count  int              // how many are down
	recent []int            // pads pressed since none was down
	last   int              // the pad that went down last, -1 before any has
	hits   int              // how many times a pad has gone down
	upAt   time.Time        // when the last one came up
	now    func() time.Time // the clock (a test has its own)
}

// heard is what the display names: the pads that are down, or, for a moment after the last has
// come up, the ones that were.
type heard struct {
	pads []int // from the bottom left, 0 to 63, lowest first
	held bool  // down now
}

func newKeymap() *keymap {
	k := &keymap{now: time.Now, last: -1}
	for i := range k.held {
		k.held[i] = -1
	}
	return k
}

// set takes the script's word for what to play; nil is nothing. Notes that are held stay as
// they are until their pads are let go.
func (k *keymap) set(p *Play) {
	if p == nil || len(p.Notes) != padCount {
		k.playing = false
		return
	}
	for i, n := range p.Notes {
		if n < 0 || n > 127 {
			n = -1
		}
		k.notes[i] = n
	}
	k.playing = true
}

// handle takes a message from the Push and sends what is to be played for it.
func (k *keymap) handle(m midiMsg, send func(midiMsg)) {
	if m.channel != 0 {
		return
	}
	pad := int(m.number) - padBase
	if pad < 0 || pad >= padCount {
		return // an encoder's or the touch strip's touch
	}
	k.touch(pad, m.kind == noteOn && m.value > 0)
	k.release(pad, send) // a note-off; or a second note-on, whose first never ended
	if m.kind != noteOn || m.value == 0 || !k.playing || k.notes[pad] < 0 {
		return
	}
	note, velocity := k.notes[pad], m.value
	if k.sounding[note] > 0 { // another pad has this note: start it again
		send(midiMsg{kind: noteOff, number: byte(note)})
	}
	k.held[pad] = note
	k.sounding[note]++
	send(midiMsg{kind: noteOn, number: byte(note), value: velocity})
}

// release ends a pad's note, unless another held pad sounds the same one.
func (k *keymap) release(pad int, send func(midiMsg)) {
	note := k.held[pad]
	if note < 0 {
		return
	}
	k.held[pad] = -1
	if k.sounding[note]--; k.sounding[note] == 0 {
		send(midiMsg{kind: noteOff, number: byte(note)})
	}
}

// releaseAll ends every note: the Push is gone, or the helper is stopping.
func (k *keymap) releaseAll(send func(midiMsg)) {
	for pad := range k.held {
		k.release(pad, send)
		k.touch(pad, false)
	}
}

// touch notes that a pad went down or came up, for the display.
func (k *keymap) touch(pad int, down bool) {
	if down == k.down[pad] {
		return
	}
	k.down[pad] = down
	if !down {
		if k.count--; k.count == 0 {
			k.upAt = k.now()
		}
		return
	}
	if k.count == 0 {
		k.recent = k.recent[:0]
	}
	k.last = pad
	k.hits++
	k.count++
	if !slices.Contains(k.recent, pad) {
		k.recent = append(k.recent, pad)
	}
}

// heardNow is what the display is to name at this moment.
func (k *keymap) heardNow() heard {
	var h heard
	switch {
	case k.count > 0:
		h.held = true
		for pad, down := range k.down {
			if down {
				h.pads = append(h.pads, pad)
			}
		}
	case len(k.recent) > 0 && k.now().Sub(k.upAt) < heardFor:
		h.pads = slices.Sorted(slices.Values(k.recent))
	}
	return h
}

// midiPort is the keyboard's connection to the MPC's MIDI (seq_linux.go).
type midiPort interface {
	listen() (heard bool, err error) // look for the Push and listen to it
	hurry() error                    // let the calling thread run ahead of ordinary work
	read() ([]midiMsg, error)        // waits for the Push's next messages
	send(midiMsg) error
	close()
}

// keyboard is the keymap with its MIDI port.
type keyboard struct {
	mu      sync.Mutex
	keys    *keymap
	port    midiPort
	said    string
	stopped bool
}

// startKeyboard makes the keyboard and keeps it going. It never fails: without a MIDI port
// (anywhere but on the MPC) there is no keyboard, the time is never written, and the script
// plays the keys through the MPC's pads.
func startKeyboard() *keyboard {
	k := &keyboard{keys: newKeymap()}
	go k.run()
	return k
}

func (k *keyboard) say(text string) {
	if text != k.said {
		k.said = text
		fmt.Println("keys:", text)
	}
}

// out sends a message to the MPC. The caller holds the lock.
func (k *keyboard) out(m midiMsg) {
	if k.port == nil {
		return
	}
	if err := k.port.send(m); err != nil {
		fmt.Println("keys: not sent:", err)
	}
}

func (k *keyboard) run() {
	for {
		port, err := openMidiPort()
		if err != nil {
			k.say("no keyboard: " + err.Error())
			if err == errNoMidi {
				return
			}
			time.Sleep(keyboardRetry)
			continue
		}
		k.mu.Lock()
		if k.stopped {
			k.mu.Unlock()
			port.close()
			return
		}
		k.port = port
		k.mu.Unlock()
		k.say(`the keyboard "Push 2 Keys" is there`)
		gone := make(chan error, 1)
		go k.hear(port, gone)
		k.watch(port, gone)
		k.mu.Lock()
		k.keys.releaseAll(k.out)
		k.port = nil
		stopped := k.stopped
		k.mu.Unlock()
		os.Remove(keyboardFile)
		port.close()
		if stopped {
			return
		}
		time.Sleep(keyboardRetry)
	}
}

// hear plays what the Push sends, until the port fails. A note must not wait: the helper as a
// whole runs at low priority so as never to disturb the MPC's sound, but this one thread, which
// sleeps until a pad is touched and then passes on one note, runs ahead of ordinary work.
func (k *keyboard) hear(port midiPort, gone chan<- error) {
	runtime.LockOSThread()
	if err := port.hurry(); err != nil {
		fmt.Println("keys: the pads are heard at ordinary priority:", err)
	}
	for {
		msgs, err := port.read()
		if err != nil {
			gone <- err
			return
		}
		k.mu.Lock()
		for _, m := range msgs {
			k.keys.handle(m, k.out)
		}
		k.mu.Unlock()
	}
}

// watch looks for the Push every two seconds (it may be plugged in later, or again), and
// writes the time for the script while the keyboard is listening to it. It returns when the
// port fails or the helper stops.
func (k *keyboard) watch(port midiPort, gone <-chan error) {
	tick := time.NewTicker(keyboardEvery)
	defer tick.Stop()
	listening := false
	for {
		heard, err := port.listen()
		if err != nil {
			k.say("can't listen to the Push: " + err.Error())
		} else if heard {
			k.say("listening to the Push's pads")
		} else {
			k.say("no Push to listen to")
		}
		if heard {
			if err := writeKeyboardTime(keyboardFile, time.Now()); err != nil {
				k.say("can't write " + keyboardFile + ": " + err.Error())
			}
		} else if listening {
			os.Remove(keyboardFile)
			k.mu.Lock()
			k.keys.releaseAll(k.out)
			k.mu.Unlock()
		}
		listening = heard
		select {
		case err := <-gone:
			k.say("the keyboard stopped: " + err.Error())
			return
		case <-tick.C:
		}
		k.mu.Lock()
		stopped := k.stopped
		k.mu.Unlock()
		if stopped {
			return
		}
	}
}

// heard is what is being played on the Push, for the display.
func (k *keyboard) heard() heard {
	k.mu.Lock()
	defer k.mu.Unlock()
	return k.keys.heardNow()
}

// lastPad is the pad of the Push that was hit last (0 to 63 from the bottom left; -1 if none
// has been since the helper started), and how many hits there have been.
func (k *keyboard) lastPad() (pad, hits int) {
	k.mu.Lock()
	defer k.mu.Unlock()
	return k.keys.last, k.keys.hits
}

// set takes a new state from the script.
func (k *keyboard) set(s *State) {
	var p *Play
	if s != nil && s.Alive && s.Pads == "keys" {
		p = s.Play
	}
	k.mu.Lock()
	k.keys.set(p)
	k.mu.Unlock()
}

// stop ends every note and takes the time away, so that the script stops counting on the
// keyboard at once.
func (k *keyboard) stop() {
	k.mu.Lock()
	k.stopped = true
	k.keys.releaseAll(k.out)
	k.mu.Unlock()
	os.Remove(keyboardFile)
}

// keyboardTime is the file's contents: Lua, because loadfile is the one way a script can read
// a file, returning the time as the script's timer.Now() counts it (the low 32 bits of the
// milliseconds since 1970).
func keyboardTime(now time.Time) string {
	return fmt.Sprintf("return %d\n", uint32(now.UnixMilli()))
}

// writeKeyboardTime replaces the file in one step, so that the script never reads half of it.
func writeKeyboardTime(path string, now time.Time) error {
	if err := os.WriteFile(path+".new", []byte(keyboardTime(now)), 0o644); err != nil {
		return err
	}
	return os.Rename(path+".new", path)
}
