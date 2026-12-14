package main

// Which of a drum pad's four zones play each of its first four layers, for the Push 2 script's
// "Load to zone" (push2.lua). The MPC shows that on its Track Edit screen, Tune/Mix page: an
// icon of four corners for each layer, a corner lit for each zone that plays the layer. A
// script can switch a corner by tapping it, but nothing tells it whether a corner is lit. So
// while the script has that page up it asks ("zones": an id, in its state), and this program
// reads the sixteen corners off the MPC's screen and writes them to a file in the MPC's
// memory-only /tmp, as Lua, because loadfile is the one way a script can read a file:
//
//	return { id = 7, layers = { { true, false, false, false }, { false, true, false, false },
//	  { true, true, true, true }, { true, true, true, true } } }
//
// or `return { id = 7, failed = "..." }` when the screen doesn't show the icons. The corners
// are in the order top left, top right, bottom left, bottom right.
//
// The screen is read from the display driver (screen_linux.go). It is only read: nothing is
// drawn on it and nothing about the display is changed. The script checks that the MPC shows
// the page before it asks (the Q-Links' names say so); this program checks again that the
// picture looks like it, and says no rather than guess.
//
// It also keeps the pad of the Push that was hit last where the script can read it (padFile:
// `return 13, 7`, the pad from 0 at the bottom left, and how many hits there have been, so
// that a second hit of the same pad is a new one). The script is told nothing about a pad it
// has handed to the MPC, and "Load to zone" goes to the zone hit last.

import (
	"bytes"
	"fmt"
	"image/color"
	"os"
	"strings"
)

const (
	zonesFile = "/tmp/push2-zones.lua"
	padFile   = "/tmp/push2-pad.lua"

	// The MPC's screen the right way up, as its software draws it.
	zoneScreenWidth, zoneScreenHeight = 1280, 800

	zoneLayers = 4
	// The icons' middles, measured on an MPC Live III (MPC OS 3.10.1, 2026-12-13): one under
	// the other, a layer every 145 pixels. A corner's two strokes meet 40 pixels across and 40
	// up or down from the middle; 20 across, there is only its stroke along the top or bottom.
	zoneIconX, zoneIconY, zoneIconStep = 416, 228, 145
	zoneReach, zoneAlong               = 40, 20
)

// Zones is the script's question: which zones play which layer, now?
type Zones struct {
	ID int64 `json:"id"`
}

// screen is the MPC's screen as the display driver holds it: a picture of 800 x 1280 with four
// bytes to a pixel (blue, green, red and one unused), which is the upright screen turned a
// quarter turn. Which way depends on the MPC (screenTurn).
type screen struct {
	mem           []byte
	width, height int // of the picture in mem
	pitch         int // bytes from one of its lines to the next
	release       func()
}

func (s *screen) close() {
	if s.release != nil {
		s.release()
		s.release = nil
	}
}

// check says whether the picture is laid out the one way this program knows.
func (s *screen) check() error {
	if s.width != zoneScreenHeight || s.height != zoneScreenWidth || s.pitch < 4*s.width || len(s.mem) < s.pitch*s.height {
		return fmt.Errorf("the MPC's screen is %d x %d here (%d bytes a line, %d in all), not a layout this program knows",
			s.width, s.height, s.pitch, len(s.mem))
	}
	return nil
}

// at is the pixel at (x, y) of the upright screen. clockwise: the picture is the upright
// screen turned a quarter turn clockwise (the MPC XL); otherwise anticlockwise (the MPC
// Live III).
func (s *screen) at(x, y int, clockwise bool) color.RGBA {
	px, py := y, s.height-1-x
	if clockwise {
		px, py = s.width-1-y, x
	}
	o := py*s.pitch + px*4
	return color.RGBA{s.mem[o+2], s.mem[o+1], s.mem[o], 255}
}

const modelFile = "/proc/device-tree/model"

// screenTurn says which way this MPC's screen is turned, by the MPC's model. (Seen 2026-12:
// the MPC XL's picture is the upright screen turned clockwise, the MPC Live III's the other
// way.) An MPC that is neither is not guessed at.
func screenTurn(model string) (clockwise bool, err error) {
	model = strings.TrimRight(model, "\x00\n ")
	switch {
	case strings.Contains(model, "MPC XL"):
		return true, nil
	case strings.Contains(model, "MPC Live III"):
		return false, nil
	}
	return false, fmt.Errorf("which way the screen of %q is turned is not known", model)
}

// A lit corner is white, an unlit one a dark grey (69, 69, 76), and the screen behind the icon
// darker still (23, 23, 23).
func zoneLit(c color.RGBA) bool { return c.R >= 200 && c.G >= 200 && c.B >= 200 }
func zoneUnlit(c color.RGBA) bool {
	return c.R >= 45 && c.R <= 110 && c.G >= 45 && c.G <= 110 && c.B >= 45 && c.B <= 120
}
func zoneBehind(c color.RGBA) bool { return c.R <= 40 && c.G <= 40 && c.B <= 40 }

// zoneLayout reads the sixteen corners from the screen, through `at` (a pixel of the upright
// screen). Each corner is looked at in two places, which must agree, and the middle of each
// icon must be the screen behind it: anything else is not this page.
func zoneLayout(at func(x, y int) color.RGBA) (layers [zoneLayers][4]bool, err error) {
	for layer := 0; layer < zoneLayers; layer++ {
		cy := zoneIconY + layer*zoneIconStep
		if c := at(zoneIconX, cy); !zoneBehind(c) {
			return layers, fmt.Errorf("the MPC's screen doesn't show the layers' zones (layer %d)", layer+1)
		}
		for corner := 0; corner < 4; corner++ {
			dx, dy := -1, -1
			if corner%2 == 1 {
				dx = 1
			}
			if corner >= 2 {
				dy = 1
			}
			a := at(zoneIconX+dx*zoneReach, cy+dy*zoneReach)
			b := at(zoneIconX+dx*zoneAlong, cy+dy*zoneReach)
			switch {
			case zoneLit(a) && zoneLit(b):
				layers[layer][corner] = true
			case zoneUnlit(a) && zoneUnlit(b):
			default:
				return layers, fmt.Errorf("the MPC's screen doesn't show the layers' zones (layer %d, corner %d)", layer+1, corner+1)
			}
		}
	}
	return layers, nil
}

// readZones reads them from the MPC's screen as it is now.
func readZones() ([zoneLayers][4]bool, error) {
	var none [zoneLayers][4]bool
	model, err := os.ReadFile(modelFile)
	if err != nil {
		return none, fmt.Errorf("which MPC this is can't be read: %w", err)
	}
	clockwise, err := screenTurn(string(model))
	if err != nil {
		return none, err
	}
	s, err := readScreen()
	if err != nil {
		return none, err
	}
	defer s.close()
	if err := s.check(); err != nil {
		return none, err
	}
	return zoneLayout(func(x, y int) color.RGBA { return s.at(x, y, clockwise) })
}

// zonesLua is the answer as the script reads it: Lua that returns a table.
func zonesLua(id int64, layers [zoneLayers][4]bool, err error) []byte {
	var b bytes.Buffer
	b.WriteString("-- The zones of a pad's layers, read off the MPC's screen by the Push 2's display helper.\n")
	if err != nil {
		fmt.Fprintf(&b, "return { id = %d, failed = %s }\n", id, luaString(err.Error()))
		return b.Bytes()
	}
	fmt.Fprintf(&b, "return { id = %d, layers = {", id)
	for i, layer := range layers {
		if i > 0 {
			b.WriteString(",")
		}
		fmt.Fprintf(&b, " { %t, %t, %t, %t }", layer[0], layer[1], layer[2], layer[3])
	}
	b.WriteString(" } }\n")
	return b.Bytes()
}

func writeWhole(path string, text []byte) error {
	err := os.WriteFile(path+".new", text, 0o644)
	if err == nil {
		err = os.Rename(path+".new", path) // in one step: never half a file
	}
	return err
}

// zoneReader answers the script's questions, apart from the drawing.
type zoneReader struct {
	asked chan Zones
	last  Zones
	hits  int // how many pad hits padFile was last written for
}

// startZones makes the reader and keeps it going until stop is closed.
func startZones(stop <-chan struct{}) *zoneReader {
	z := &zoneReader{asked: make(chan Zones, 1)}
	os.Remove(padFile)
	go func() {
		said := ""
		for {
			select {
			case <-stop:
				os.Remove(zonesFile)
				os.Remove(padFile)
				return
			case ask := <-z.asked:
				layers, err := readZones()
				if err != nil && err.Error() != said {
					said = err.Error()
					fmt.Println("zones:", err)
				}
				if err := writeWhole(zonesFile, zonesLua(ask.ID, layers, err)); err != nil && err.Error() != said {
					said = err.Error()
					fmt.Println("zones: the answer could not be written:", err)
				}
			}
		}
	}()
	return z
}

// set takes a new state from the script: a question in it that was not asked before is asked.
func (z *zoneReader) set(s *State) {
	if s == nil || !s.Alive || s.Zones == nil || *s.Zones == z.last {
		return
	}
	z.last = *s.Zones
	select {
	case <-z.asked: // an older question nobody is waiting for any more
	default:
	}
	select {
	case z.asked <- z.last:
	default:
	}
}

// hit keeps the pad of the Push that was hit last (0 to 63 from the bottom left) and the
// number of hits in padFile, written at each new hit.
func (z *zoneReader) hit(pad, hits int) {
	if hits == z.hits || pad < 0 {
		return
	}
	z.hits = hits
	if err := writeWhole(padFile, padLua(pad, hits)); err != nil {
		fmt.Println("zones: the pad hit last could not be written:", err)
	}
}

func padLua(pad, hits int) []byte { return []byte(fmt.Sprintf("return %d, %d\n", pad, hits)) }

// printZones is "push2-helper zones": the answer the script would be given, to check on an MPC
// what is read.
func printZones() error {
	layers, err := readZones()
	_, werr := os.Stdout.Write(zonesLua(1, layers, err))
	return werr
}
