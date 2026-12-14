package main

import (
	"image"
	"image/png"
	"os"
	"testing"
)

// The keyboard page: every theme draws it, the keys that are played are lit, and the chord is
// written under them. (PIANO_PNG=dir writes each theme's picture there, to look at.)
func TestPianoPage(t *testing.T) {
	state, err := parseState([]byte(`{"v":1,"alive":true,"page":"piano","pads":"keys","row":"select","encoders":"volume","keyBase":36,"root":0,"layout":"chromatic","rows":"fourths","scale":{"name":"Major","notes":[0,2,4,5,7,9,11],"prev":"Chromatic","next":"Minor"},"bpm":120,"playing":false,"tracks":[],"values":[]}`))
	if err != nil {
		t.Fatal(err)
	}
	defer func() { playedNow = Played{} }()
	differs := func(a, b *image.RGBA, x0, y0, x1, y1 int) bool {
		for y := y0; y < y1; y++ {
			for x := x0; x < x1; x++ {
				if a.RGBAAt(x, y) != b.RGBAAt(x, y) {
					return true
				}
			}
		}
		return false
	}
	// Where a key is: the white keys are 940 pixels over 37 keys; C3 (60) is the fifteenth.
	white := func(i int) (int, int) { return pianoLeft + i*940/37 + 4, pianoBottom - 8 }
	for _, look := range themes {
		playedNow = Played{}
		idle := render(state, look)
		playedNow = Played{Names: []string{"C3", "D3", "E3", "G3"}, Held: true, Notes: []int{60, 62, 64, 67}}
		held := render(state, look)
		playedNow.Held = false
		after := render(state, look)
		if dir := os.Getenv("PIANO_PNG"); dir != "" {
			f, err := os.Create(dir + "/" + look.ID + ".png")
			if err != nil {
				t.Fatal(err)
			}
			png.Encode(f, held)
			f.Close()
		}
		for _, i := range []int{14, 15, 16, 18} { // C3, D3, E3 and G3 among the white keys
			x, y := white(i)
			if held.RGBAAt(x, y) == idle.RGBAAt(x, y) {
				t.Errorf("%s: white key %d is not lit", look.ID, i)
			}
			if after.RGBAAt(x, y) == held.RGBAAt(x, y) || after.RGBAAt(x, y) == idle.RGBAAt(x, y) {
				t.Errorf("%s: white key %d looks the same let go as held, or as never played", look.ID, i)
			}
		}
		if x, y := white(17); held.RGBAAt(x, y) != idle.RGBAAt(x, y) { // F3 is not played
			t.Errorf("%s: a key that is not played is lit", look.ID)
		}
		if x, y := white(0); idle.RGBAAt(x, y) == idle.RGBAAt(pianoLeft+940/37, pianoTop+10) {
			t.Errorf("%s: a white key and the black key beside it are one colour", look.ID)
		}
		if !differs(idle, held, pianoLeft, pianoChords, 3*columnWidth, displayHeight) {
			t.Errorf("%s: the chord is not written under the keys", look.ID)
		}
	}
	// The chord's root has a colour of its own, wherever it is played; without a chord no key has.
	studio := themeByID("studio")
	playedNow = Played{Held: true, Notes: []int{60, 64, 67, 72}}
	chord := render(state, studio)
	cx, cy := white(14)
	ex, ey := white(16)
	c2x, c2y := white(21)
	if chord.RGBAAt(cx, cy) == chord.RGBAAt(ex, ey) {
		t.Error("the root of C major is lit like its third")
	}
	if chord.RGBAAt(cx, cy) != chord.RGBAAt(c2x, c2y) {
		t.Error("the root an octave up is not in the root's colour")
	}
	playedNow = Played{Held: true, Notes: []int{60, 61, 62}}
	cluster := render(state, studio)
	dx, dy := white(15)
	if cluster.RGBAAt(cx, cy) != cluster.RGBAAt(dx, dy) {
		t.Error("notes that are no chord should all be lit alike")
	}
	// A black key that is played is lit too, and without the keys layout nothing is.
	look := themeByID("studio")
	playedNow = Played{}
	idle := render(state, look)
	playedNow = Played{Held: true, Notes: []int{61}}
	held := render(state, look)
	if x := pianoLeft + 15*940/37; held.RGBAAt(x, pianoTop+20) == idle.RGBAAt(x, pianoTop+20) {
		t.Error("a played black key is not lit")
	}
	if got := playedNotes(state, []int{0, 1}); got != nil {
		t.Errorf("without the keyboard's table there are no notes, got %v", got)
	}
}
