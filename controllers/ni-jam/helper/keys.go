package main

// What the helper plays itself, on the "JAM Keys" port, which the MPC software takes as a MIDI
// keyboard and sends to the current track:
//
//   - keyboard: in KEYBOARD mode each pad plays a note of the scale the script chose. A script
//     can't send a note to a track, and the notes the MPC's own pads play depend on its Pad
//     Perform setting, which a script can't read; so the helper plays them. (The Push 2's helper
//     does the same: controllers/push-2/helper/keys.go.)
//   - strummer: in NOTES mode each touch strip is a chord. A finger on a strip plays the note
//     under it, and sliding plays each note it crosses, like a harp; a second finger on the
//     same strip plays the whole chord at once. Every note a touch started ends when its finger
//     lifts.
//
// Both end what they started whatever the script changes meanwhile: a note is ended as the note
// it began.

const noNote = 127

type keyboard struct {
	on      bool
	channel byte
	notes   [64]int // the note of each pad, or -1
	playing [64]int // the note each held pad is sounding, or -1
}

func (k *keyboard) reset() {
	*k = keyboard{}
	for i := range k.notes {
		k.notes[i], k.playing[i] = -1, -1
	}
}

// set takes cmdKeys' data: <on> <channel> <64 notes>. nil turns it off. Returns the note-offs
// of held pads whose keyboard went away.
func (k *keyboard) set(data []byte) []midiMsg {
	var offs []midiMsg
	on := len(data) >= 2 && data[0] != 0
	if !on {
		for pad, n := range k.playing {
			if n >= 0 {
				offs = append(offs, midiMsg{kind: noteOff, channel: k.channel, number: byte(n)})
				k.playing[pad] = -1
			}
		}
		k.on = false
		return offs
	}
	k.on, k.channel = true, data[1]&0x0F
	for i := range k.notes {
		k.notes[i] = -1
		if 2+i < len(data) && data[2+i] != noNote {
			k.notes[i] = int(data[2+i])
		}
	}
	return nil
}

// pad is a pad going down or up (0-63, from the top left).
func (k *keyboard) pad(i int, down bool, velocity byte) []midiMsg {
	var msgs []midiMsg
	if was := k.playing[i]; was >= 0 {
		msgs = append(msgs, midiMsg{kind: noteOff, channel: k.channel, number: byte(was)})
		k.playing[i] = -1
	}
	if down && k.on && k.notes[i] >= 0 {
		k.playing[i] = k.notes[i]
		msgs = append(msgs, midiMsg{kind: noteOn, channel: k.channel, number: byte(k.notes[i]), value: velocity})
	}
	return msgs
}

const chordNotes = 6

type strummer struct {
	on       bool
	channel  byte
	velocity byte
	colour   byte
	chords   [stripCount][]int
	at       [stripCount]int          // the part of the strip under the first finger, or -1
	sounding [stripCount]map[int]bool // the notes each strip's touch has started
}

func (s *strummer) reset() {
	*s = strummer{}
	for i := range s.at {
		s.at[i] = -1
		s.sounding[i] = map[int]bool{}
	}
}

// set takes cmdStrum's data: <on> <channel> <velocity> <colour> <8 x 6 notes>. nil turns it off.
func (s *strummer) set(data []byte) []midiMsg {
	offs := s.release()
	if len(data) < 4 || data[0] == 0 {
		s.on = false
		return offs
	}
	s.on, s.channel, s.velocity, s.colour = true, data[1]&0x0F, data[2], data[3]
	if s.velocity == 0 {
		s.velocity = 100
	}
	for strip := 0; strip < stripCount; strip++ {
		s.chords[strip] = nil
		for n := 0; n < chordNotes; n++ {
			at := 4 + strip*chordNotes + n
			if at < len(data) && data[at] != noNote {
				s.chords[strip] = append(s.chords[strip], int(data[at]))
			}
		}
	}
	return offs
}

// release ends every note and forgets every finger.
func (s *strummer) release() []midiMsg {
	var offs []midiMsg
	for strip := range s.sounding {
		offs = append(offs, s.lift(strip)...)
	}
	return offs
}

func (s *strummer) lift(strip int) []midiMsg {
	var offs []midiMsg
	for _, n := range sortedNotes(s.sounding[strip]) {
		offs = append(offs, midiMsg{kind: noteOff, channel: s.channel, number: byte(n)})
	}
	s.sounding[strip] = map[int]bool{}
	s.at[strip] = -1
	return offs
}

func (s *strummer) play(strip, note int) []midiMsg {
	var msgs []midiMsg
	if s.sounding[strip][note] {
		msgs = append(msgs, midiMsg{kind: noteOff, channel: s.channel, number: byte(note)})
	}
	s.sounding[strip][note] = true
	return append(msgs, midiMsg{kind: noteOn, channel: s.channel, number: byte(note), value: s.velocity})
}

// part is which note of a chord of n notes a finger at pos is over.
func part(pos, n int) int {
	p := (pos - 1) * n / stripMax
	if p >= n {
		p = n - 1
	}
	return p
}

// touch handles a finger on a strip.
func (s *strummer) touch(e event) []midiMsg {
	if !s.on || len(s.chords[e.strip]) == 0 {
		if !s.on && e.finger == 0 && e.pos == 0 && len(s.sounding[e.strip]) > 0 {
			return s.lift(e.strip) // turned off while a finger was down
		}
		return nil
	}
	chord := s.chords[e.strip]
	if e.finger == 1 { // the second finger: the whole chord
		if e.pos == 0 || !e.landed {
			return nil
		}
		var msgs []midiMsg
		for _, n := range chord {
			msgs = append(msgs, s.play(e.strip, n)...)
		}
		return msgs
	}
	if e.pos == 0 {
		return s.lift(e.strip)
	}
	now := part(e.pos, len(chord))
	was := s.at[e.strip]
	s.at[e.strip] = now
	if was < 0 {
		return s.play(e.strip, chord[now])
	}
	// Every note between where the finger was and where it is, in the order it crossed them.
	var msgs []midiMsg
	step := 1
	if now < was {
		step = -1
	}
	for p := was + step; p != now+step && was != now; p += step {
		msgs = append(msgs, s.play(e.strip, chord[p])...)
	}
	return msgs
}

// draw lays the strum strips over the lights: each strip's chord in the strum colour, dim, with
// the part under the finger full.
func (s *strummer) draw(l *lights) {
	if !s.on {
		return
	}
	hue := int(s.colour >> 2)
	if hue == 0 {
		hue = hueCyan
	}
	for strip := 0; strip < stripCount; strip++ {
		n := len(s.chords[strip])
		for led := 0; led < stripLedsEach; led++ {
			v := byte(0)
			if n > 0 {
				v = colour(hue, 0)
				p := part(1+led*stripMax/stripLedsEach, n)
				if s.at[strip] >= 0 && p == s.at[strip] {
					v = colour(hueWhite, 2)
				} else if len(s.sounding[strip]) > 0 {
					v = colour(hue, 2)
				}
			}
			l.strip[strip*stripLedsEach+led] = v
		}
	}
}

func sortedNotes(m map[int]bool) []int {
	var notes []int
	for n := range m {
		notes = append(notes, n)
	}
	for i := 1; i < len(notes); i++ {
		for j := i; j > 0 && notes[j] < notes[j-1]; j-- {
			notes[j], notes[j-1] = notes[j-1], notes[j]
		}
	}
	return notes
}
