package main

// The JAM's input reports, turned into events, and its lights, turned into reports. Nothing here
// touches a device: decoder and the report builders are plain functions of bytes, so the tests
// can feed them the reports a JAM sends (testdata) and the simulator can share them.

import "fmt"

type eventKind byte

const (
	evButton  eventKind = iota // a button went down or up: bit, down
	evEncoder                  // the encoder turned: delta (clicks, + clockwise)
	evStrip                    // a finger on a strip moved, landed or lifted: strip, finger, pos
)

type event struct {
	kind   eventKind
	bit    int  // evButton: the button's bit (after the map: see mapfile.go)
	down   bool // evButton
	delta  int  // evEncoder
	strip  int  // evStrip: 0-7
	finger int  // evStrip: 0 the first finger, 1 the second
	pos    int  // evStrip: 1-1023, or 0 when the finger lifted
	landed bool // evStrip: the finger was not on the strip before this
}

func (e event) String() string {
	switch e.kind {
	case evButton:
		if e.down {
			return fmt.Sprintf("button %d down", e.bit)
		}
		return fmt.Sprintf("button %d up", e.bit)
	case evEncoder:
		return fmt.Sprintf("encoder %+d", e.delta)
	default:
		return fmt.Sprintf("strip %d finger %d at %d", e.strip+1, e.finger+1, e.pos)
	}
}

// decoder remembers the last report of each kind and tells what changed.
type decoder struct {
	buttons   [buttonsLen - 2]byte
	encoder   int // the last position, 0-15, or -1 before the first report
	fingers   [stripCount][2]int
	bitMap    [buttonBits]int // the physical bit -> the bit it is taken as (identity by default)
	invert    bool            // the strips count from the top (the probe would say so)
	encoderCC bool            // the encoder turns the other way (the probe would say so)
}

func newDecoder(m *jamMap) *decoder {
	d := &decoder{encoder: -1}
	for i := range d.bitMap {
		d.bitMap[i] = i
	}
	if m != nil {
		m.apply(d)
	}
	return d
}

// decode returns the events in one input report, in order: buttons by bit, then the encoder;
// fingers strip by strip. A report of a kind it doesn't know, or too short, gives none.
func (d *decoder) decode(report []byte) []event {
	if len(report) == 0 {
		return nil
	}
	switch report[0] {
	case reportButtons:
		if len(report) < buttonsLen {
			return nil
		}
		return d.decodeButtons(report)
	case reportStrips:
		if len(report) < stripsLen {
			return nil
		}
		return d.decodeStrips(report)
	}
	return nil
}

func (d *decoder) decodeButtons(report []byte) []event {
	var events []event
	for i := range d.buttons {
		now := report[2+i]
		changed := now ^ d.buttons[i]
		if changed == 0 {
			continue
		}
		for b := 0; b < 8; b++ {
			if changed&(1<<b) == 0 {
				continue
			}
			bit := i*8 + b
			if bit >= buttonBits {
				continue
			}
			events = append(events, event{kind: evButton, bit: d.bitMap[bit], down: now&(1<<b) != 0})
		}
		d.buttons[i] = now
	}
	position := int(report[1] & 0x0F)
	if d.encoder >= 0 && position != d.encoder {
		// The shortest way round: the position wraps from 15 to 0.
		delta := (position-d.encoder+encoderNibbles+encoderNibbles/2)%encoderNibbles - encoderNibbles/2
		if d.encoderCC {
			delta = -delta
		}
		events = append(events, event{kind: evEncoder, delta: delta})
	}
	d.encoder = position
	return events
}

func (d *decoder) decodeStrips(report []byte) []event {
	var events []event
	for s := 0; s < stripCount; s++ {
		at := 1 + 6*s
		for f := 0; f < 2; f++ {
			lo, hi := report[at+2+2*f], report[at+3+2*f]
			pos := (int(hi)&0x03)<<8 | int(lo)
			if pos != 0 && d.invert {
				pos = stripMax + 1 - pos
			}
			if pos == d.fingers[s][f] {
				continue
			}
			landed := d.fingers[s][f] == 0
			d.fingers[s][f] = pos
			events = append(events, event{kind: evStrip, strip: s, finger: f, pos: pos, landed: landed})
		}
	}
	return events
}

// held reports whether a button is down, by its bit after the map.
func (d *decoder) held(bit int) bool {
	for physical, logical := range d.bitMap {
		if logical == bit {
			return d.buttons[physical/8]&(1<<(physical%8)) != 0
		}
	}
	return false
}

// lights is everything the JAM shows: the three light reports' contents.
type lights struct {
	mono  [monoCount]byte
	rgb   [rgbCount]byte
	strip [stripLedsAll]byte
}

func monoReport(l *lights) []byte  { return append([]byte{reportMono}, l.mono[:]...) }
func rgbReport(l *lights) []byte   { return append([]byte{reportRGB}, l.rgb[:]...) }
func stripReport(l *lights) []byte { return append([]byte{reportStrip}, l.strip[:]...) }

// buttonsReport and stripsReport build input reports, as a JAM sends them: for the tests and the
// simulator.
func buttonsReport(encoder int, down ...int) []byte {
	r := make([]byte, buttonsLen)
	r[0] = reportButtons
	r[1] = byte(encoder & 0x0F)
	for _, bit := range down {
		r[2+bit/8] |= 1 << (bit % 8)
	}
	return r
}

func stripsReport(fingers [stripCount][2]int) []byte {
	r := make([]byte, stripsLen)
	r[0] = reportStrips
	for s := 0; s < stripCount; s++ {
		at := 1 + 6*s
		for f := 0; f < 2; f++ {
			r[at+2+2*f] = byte(fingers[s][f])
			r[at+3+2*f] = byte(fingers[s][f] >> 8)
		}
	}
	return r
}
