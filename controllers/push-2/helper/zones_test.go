package main

import (
	"image/color"
	"strings"
	"testing"
)

var (
	zoneWhite = color.RGBA{255, 255, 255, 255}
	zoneGrey  = color.RGBA{69, 69, 76, 255}
	zoneDark  = color.RGBA{23, 23, 23, 255}
)

// A picture of the Tune/Mix page as zoneLayout looks at it: the screen behind everything, and
// each corner's strokes lit or not.
func zonePicture(lit [zoneLayers][4]bool) func(x, y int) color.RGBA {
	return func(x, y int) color.RGBA {
		for layer := 0; layer < zoneLayers; layer++ {
			cy := zoneIconY + layer*zoneIconStep
			for corner := 0; corner < 4; corner++ {
				dx, dy := -1, -1
				if corner%2 == 1 {
					dx = 1
				}
				if corner >= 2 {
					dy = 1
				}
				// the stroke along the top or bottom of the corner: from 44 to 5 across
				if y >= cy+dy*zoneReach-4 && y <= cy+dy*zoneReach+3 && (x-zoneIconX)*dx >= 5 && (x-zoneIconX)*dx <= 44 {
					if lit[layer][corner] {
						return zoneWhite
					}
					return zoneGrey
				}
			}
		}
		return zoneDark
	}
}

func TestZoneLayout(t *testing.T) {
	want := [zoneLayers][4]bool{{true, false, false, false}, {false, true, false, false}, {true, true, true, true}, {false, false, false, false}}
	got, err := zoneLayout(zonePicture(want))
	if err != nil || got != want {
		t.Errorf("read %v, %v; want %v", got, err, want)
	}
	// Another page of the MPC's: nothing where a corner should be, or something in an icon's middle.
	if _, err := zoneLayout(func(x, y int) color.RGBA { return zoneDark }); err == nil {
		t.Error("a screen without the icons must not be read as zones")
	}
	if _, err := zoneLayout(func(x, y int) color.RGBA { return zoneWhite }); err == nil {
		t.Error("a white screen must not be read as zones")
	}
	// A corner half covered (a message of the MPC's over the lower rows): not guessed at.
	picture := zonePicture(want)
	covered := func(x, y int) color.RGBA {
		if y > zoneIconY+3*zoneIconStep && x > zoneIconX {
			return color.RGBA{140, 140, 150, 255}
		}
		return picture(x, y)
	}
	if _, err := zoneLayout(covered); err == nil {
		t.Error("a covered corner must not be read")
	}
}

// The driver's picture is the upright screen turned a quarter turn, one way on the MPC XL and
// the other on the MPC Live III.
func TestScreenTurn(t *testing.T) {
	for model, want := range map[string]bool{"Akai Professional MPC XL\x00": true, "Akai Professional MPC Live III\x00": false} {
		if got, err := screenTurn(model); err != nil || got != want {
			t.Errorf("%q: clockwise %v, %v; want %v", model, got, err, want)
		}
	}
	if _, err := screenTurn("Akai Professional MPC One"); err == nil {
		t.Error("an MPC that is not known must not be guessed at")
	}

	// A picture of 800 x 1280 with one pixel set, where each turn puts the upright (100, 30).
	const w, h = zoneScreenHeight, zoneScreenWidth
	for _, clockwise := range []bool{true, false} {
		s := &screen{mem: make([]byte, w*h*4), width: w, height: h, pitch: w * 4}
		if err := s.check(); err != nil {
			t.Fatal(err)
		}
		px, py := 30, h-1-100 // anticlockwise: the upright x runs up the picture
		if clockwise {
			px, py = w-1-30, 100 // clockwise: the upright x runs down it
		}
		o := py*s.pitch + px*4
		s.mem[o], s.mem[o+1], s.mem[o+2] = 3, 2, 1 // blue, green, red
		if got := s.at(100, 30, clockwise); got != (color.RGBA{1, 2, 3, 255}) {
			t.Errorf("clockwise %v: the pixel read %v", clockwise, got)
		}
		if got := s.at(101, 30, clockwise); got != (color.RGBA{0, 0, 0, 255}) {
			t.Errorf("clockwise %v: its neighbour read %v", clockwise, got)
		}
	}
	if err := (&screen{mem: make([]byte, 16), width: 1280, height: 800, pitch: 5120}).check(); err == nil {
		t.Error("a picture of another shape must be refused")
	}
}

func TestZonesLua(t *testing.T) {
	layers := [zoneLayers][4]bool{{true, false, false, false}, {false, true, false, false}, {false, false, true, false}, {false, false, false, true}}
	got := string(zonesLua(7, layers, nil))
	want := "return { id = 7, layers = { { true, false, false, false }, { false, true, false, false }, { false, false, true, false }, { false, false, false, true } } }\n"
	if !strings.HasSuffix(got, want) {
		t.Errorf("got %q", got)
	}
	_, err := zoneLayout(func(x, y int) color.RGBA { return zoneDark })
	if got := string(zonesLua(8, layers, err)); !strings.Contains(got, `return { id = 8, failed = "the MPC's screen doesn't show the layers' zones`) {
		t.Errorf("a failure reads %q", got)
	}
}

// The pad hit last is the one that went down last, whatever is still held.
func TestLastPad(t *testing.T) {
	k := newKeymap()
	if k.last != -1 || k.hits != 0 {
		t.Errorf("before any pad: %d, %d hits", k.last, k.hits)
	}
	nothing := func(midiMsg) {}
	k.handle(midiMsg{kind: noteOn, number: padBase + 5, value: 90}, nothing)
	k.handle(midiMsg{kind: noteOn, number: padBase + 60, value: 90}, nothing)
	k.handle(midiMsg{kind: noteOff, number: padBase + 60}, nothing)
	if k.last != 60 || k.hits != 2 {
		t.Errorf("after pads 5 and 60: %d, %d hits", k.last, k.hits)
	}
	k.handle(midiMsg{kind: noteOn, number: 3, value: 90}, nothing) // an encoder's touch is not a pad
	if k.last != 60 || k.hits != 2 {
		t.Errorf("after an encoder's touch: %d, %d hits", k.last, k.hits)
	}
	k.handle(midiMsg{kind: noteOn, number: padBase + 60, value: 90}, nothing)
	if k.last != 60 || k.hits != 3 {
		t.Errorf("the same pad again is a new hit: %d, %d hits", k.last, k.hits)
	}
	if got := string(padLua(13, 7)); got != "return 13, 7\n" {
		t.Errorf("the file reads %q", got)
	}
}
