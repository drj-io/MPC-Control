package main

import (
	"image"
	"image/color"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// The script escapes a quote in a name as a JSON unicode escape; the sample is written with ' and
// converted, so that this file holds no escape sequence itself.
var sample = strings.ReplaceAll(`{"v":1,"alive":true,"pads":"keys","row":"mute","encoders":"volume","keyBase":48,"bpm":93.5000,"playing":true,"recording":false,"overdub":false,"tracks":[{"index":0,"name":"Drums","colour":"FF0000","current":true,"mute":false,"solo":false,"arm":true},{"index":1,"name":"Bass 'A'","colour":"00A0FF","current":false,"mute":true,"solo":false,"arm":false},null,null,null,null,null,null],"values":[0.7071,1.0000,null,null,null,null,null,null]}`, "'", "\\u00"+"22")

func TestParseState(t *testing.T) {
	s, err := parseState([]byte(sample))
	if err != nil {
		t.Fatal(err)
	}
	if !s.Alive || s.Pads != "keys" || s.Row != "mute" || s.KeyBase != 48 || *s.BPM != 93.5 || !s.Playing {
		t.Errorf("status read as %+v", s)
	}
	if len(s.Tracks) != 8 || s.Tracks[1].Name != `Bass "A"` || !s.Tracks[1].Mute || s.Tracks[2] != nil {
		t.Errorf("tracks read wrongly")
	}
	if len(s.Values) != 8 || s.Values[0].Position != 0.7071 || s.Values[0].QLink || s.Values[2] != nil {
		t.Errorf("values read wrongly")
	}

	q, err := parseState([]byte(`{"v":1,"alive":true,"encoders":"qlink","values":[{"name":"Cutoff","text":"52%"},null]}`))
	if err != nil {
		t.Fatal(err)
	}
	if v := q.Values[0]; !v.QLink || v.Name != "Cutoff" || v.Text != "52%" {
		t.Errorf("Q-Link read as %+v", v)
	}
	if _, err := parseState([]byte(`{"v":2,"alive":true}`)); err == nil {
		t.Error("an unknown version must be refused")
	}
	if _, err := parseState([]byte(`{"v":1,"alive":tr`)); err == nil {
		t.Error("half a file must be refused")
	}
}

func load(t *testing.T, name string) *State {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("testdata", name))
	if err != nil {
		t.Fatal(err)
	}
	s, err := parseState(data)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func differ(a, b *image.RGBA, r image.Rectangle) int {
	n := 0
	for y := r.Min.Y; y < r.Max.Y; y++ {
		for x := r.Min.X; x < r.Max.X; x++ {
			if a.RGBAAt(x, y) != b.RGBAAt(x, y) {
				n++
			}
		}
	}
	return n
}

// Every theme must draw every kind of state, and show the same things in the same places.
func TestThemes(t *testing.T) {
	if len(themes) != 21 || themes[0].ID != defaultTheme {
		t.Fatalf("there should be twenty-one themes, %s first", defaultTheme)
	}
	seen := map[string]bool{}
	for _, th := range themes {
		if seen[th.ID] || th.ID == "" || th.Label == "" {
			t.Errorf("theme %q: needs a name and a label of its own", th.ID)
		}
		seen[th.ID] = true
		empty := render(&State{Version: 1, Alive: true}, th)
		for _, file := range []string{"volume.json", "pan.json", "qlinks.json"} {
			s := load(t, file)
			img := render(s, th)
			if img.Bounds() != image.Rect(0, 0, displayWidth, displayHeight) {
				t.Fatalf("%s %s: picture is %v", th.ID, file, img.Bounds())
			}
			for col := 0; col < columns; col++ {
				x := col * columnWidth
				value := differ(img, empty, image.Rect(x+2, topHeight+4, x+columnWidth-2, flagTop-2)) > 0
				name := differ(img, empty, image.Rect(x+2, trackTop, x+columnWidth-2, trackBottom)) > 0
				hasValue := s.Values[col] != nil && (!s.Values[col].QLink || s.Values[col].Text != "")
				if value != hasValue {
					t.Errorf("%s %s column %d: value drawn %v, want %v", th.ID, file, col+1, value, hasValue)
				}
				if name != (s.Tracks[col] != nil) {
					t.Errorf("%s %s column %d: track drawn %v, want %v", th.ID, file, col+1, name, s.Tracks[col] != nil)
				}
			}
		}
		// The line under the names is in the colour of what the lower buttons do.
		for row, want := range map[string]color.RGBA{"mute": th.Mute, "solo": th.Solo, "stop": th.Stop} {
			img := render(&State{Version: 1, Alive: true, Row: row}, th)
			if c := img.RGBAAt(500, ruleTop+1); c != want {
				t.Errorf("%s: the %s line is %v, want %v", th.ID, row, c, want)
			}
		}
	}
	if themeByID("no such theme") != themes[0] || themeByID("") != themes[0] {
		t.Error("an unknown theme should give the default")
	}
}

func TestRenderStudio(t *testing.T) {
	s, err := parseState([]byte(sample))
	if err != nil {
		t.Fatal(err)
	}
	th := themeByID("studio")
	img := render(s, th)
	if c := img.RGBAAt(60, 4); c != th.Accent {
		t.Errorf("the chosen encoder mode (Volume, column 1) should have a border in the accent colour, got %v", c)
	}
	if c := img.RGBAAt(20, 15); c == th.Accent || c != render(&State{Version: 1, Alive: true}, th).RGBAAt(20, 15) {
		t.Errorf("inside the border the ground should show, got %v", c)
	}
	if c := img.RGBAAt(60, trackTop+3); c.R != 255 || c.G != 0 {
		t.Errorf("the current track should be a box in its colour, got %v", c)
	}
	if c := img.RGBAAt(120+20, trackTop+1); c.G != 0xA0 || c.B != 0xFF {
		t.Errorf("another track should carry a strip in its colour, got %v", c)
	}
	// 0.7071 of the bar is lit in the track's colour, the rest is not.
	if c := img.RGBAAt(14+30, barTop+4); c.R != 255 || c.G != 0 {
		t.Errorf("the lit part of the bar should be in the track's colour, got %v", c)
	}
	if c := img.RGBAAt(14+85, barTop+4); c != th.Faint {
		t.Errorf("the rest of the bar should be faint, got %v", c)
	}
}

func TestFit(t *testing.T) {
	for _, th := range themes {
		st := th.name()
		long := st.shaped("Electric Piano Long Name")
		got := st.fit(long, 100)
		if st.width(got) > 100 || got == "" || got == long {
			t.Errorf("%s: %q does not fit 100 pixels as %q (%d)", th.ID, long, got, st.width(got))
		}
		if st.fit("Bass", 100) != "Bass" {
			t.Errorf("%s: a short name must be left alone", th.ID)
		}
	}
}

func TestPlayedNames(t *testing.T) {
	keys, err := readState("testdata/keys.json")
	if err != nil {
		t.Fatal(err)
	}
	if keys.Play == nil {
		keys.Play = &Play{Notes: make([]int, padCount)}
		for i := range keys.Play.Notes {
			keys.Play.Notes[i] = 36 + i%8 + 5*(i/8) // chromatic, rows a fourth apart
		}
	}
	keys.Play.Notes[63] = -1
	keys.Play.Notes[5] = 41 // the same note as pad 8: named once
	if got := playedNames(keys, []int{0, 4, 5, 7, 8, 13, 63}); !reflect.DeepEqual(got, []string{"C1", "E1", "F1", "G1", "B♭1"}) {
		t.Errorf("keys: the note of each pad, lowest first, and none for a pad without one: %v", got)
	}
	noKeyboard := *keys
	noKeyboard.Play = nil
	if got := playedNames(&noKeyboard, []int{0}); got != nil {
		t.Errorf("keys the helper doesn't play are not named: %v", got)
	}

	bank := 2
	drum := &State{Version: 1, Alive: true, Pads: "drum", Bank: &bank}
	if got := playedNames(drum, []int{0, 3, 8, 27, 4, 32}); !reflect.DeepEqual(got, []string{"C01", "C04", "C05", "C16"}) {
		t.Errorf("drum pads: the sixteen at the bottom left, by the MPC's names: %v", got)
	}
	drum.Bank = nil
	if got := playedNames(drum, []int{1}); !reflect.DeepEqual(got, []string{"02"}) {
		t.Errorf("without a bank, the number: %v", got)
	}
	if got := playedNames(&State{Version: 1, Alive: true, Pads: "clip"}, []int{0, 1}); got != nil {
		t.Errorf("Session: nothing is named: %v", got)
	}
	if got := playedNames(nil, []int{0}); got != nil {
		t.Errorf("no state: %v", got)
	}
}

// What is played is drawn in place of what the pads are, and brighter while it is held.
func TestPlayedIsDrawn(t *testing.T) {
	state, err := readState("testdata/volume.json")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { playedNow = Played{} }()
	look := themeByID("studio")
	plain := render(state, look)
	playedNow = Played{Names: []string{"C1", "E1"}, Held: true}
	held := render(state, look)
	playedNow.Held = false
	after := render(state, look)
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
	corner := [4]int{7 * columnWidth, 15, displayWidth, 30}
	if !differs(plain, held, corner[0], corner[1], corner[2], corner[3]) {
		t.Error("the notes are not drawn under the tempo")
	}
	if !differs(held, after, corner[0], corner[1], corner[2], corner[3]) {
		t.Error("held and let go look the same")
	}
	if differs(plain, held, 0, 0, 7*columnWidth, displayHeight) || differs(plain, held, 0, 31, displayWidth, displayHeight) {
		t.Error("something else changed")
	}
}

// While the Push waits for the MPC, a box is drawn over the page, in every theme.
func TestWaitBox(t *testing.T) {
	state, err := readState("testdata/volume.json")
	if err != nil {
		t.Fatal(err)
	}
	for _, look := range themes {
		plain := render(state, look)
		waiting := *state
		waiting.Wait = &Wait{Title: "Loading to zone 2", Text: "Reading the pad's zones · pad A03 · please wait"}
		boxed := render(&waiting, look)
		if plain.RGBAAt(displayWidth/2, displayHeight/2) == boxed.RGBAAt(displayWidth/2, displayHeight/2) &&
			plain.RGBAAt(20, 20) == boxed.RGBAAt(20, 20) {
			t.Errorf("%s: no box is drawn", look.ID)
		}
		other := waiting
		other.Wait = &Wait{Title: "Loading to zone 2", Text: "Putting in the sample · pad A03 · please wait"}
		changed := render(&other, look)
		same := true
		for y := 90; y < 130 && same; y++ {
			for x := 220; x < displayWidth-220; x++ {
				if changed.RGBAAt(x, y) != boxed.RGBAAt(x, y) {
					same = false
					break
				}
			}
		}
		if same {
			t.Errorf("%s: the box's line doesn't show the step", look.ID)
		}
	}
}
