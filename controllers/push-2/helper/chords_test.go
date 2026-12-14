package main

import "testing"

func TestChordName(t *testing.T) {
	for _, c := range []struct {
		notes []int
		want  string
	}{
		{nil, ""},
		{[]int{60}, "C"},
		{[]int{60, 72}, "C"},              // octaves are one note
		{[]int{60, 67}, "C5"},             // a fifth
		{[]int{60, 64, 67}, "C"},          // C major
		{[]int{67, 60, 64}, "C"},          // in any order
		{[]int{60, 64, 67, 72, 76}, "C"},  // doubled notes
		{[]int{64, 67, 72}, "C/E"},        // first inversion
		{[]int{55, 60, 64}, "C/G"},        // second inversion
		{[]int{62, 65, 69}, "Dm"},         // D minor
		{[]int{62, 65, 69, 72}, "Dm7"},    //
		{[]int{60, 62, 64, 67}, "C add9"}, // the picture this page was asked for with
		{[]int{60, 64, 67, 74}, "C add9"}, // the ninth an octave up
		{[]int{60, 64, 67, 71}, "C maj7"}, //
		{[]int{60, 64, 67, 70}, "C7"},     //
		{[]int{60, 64, 70}, "C7"},         // without its fifth
		{[]int{60, 64, 67, 69}, "C6"},     // C6 with C at the bottom ...
		{[]int{57, 60, 64, 67}, "Am7"},    // ... is A minor 7 with A there
		{[]int{60, 63, 66}, "C dim"},      //
		{[]int{60, 63, 66, 69}, "C dim7"}, //
		{[]int{60, 64, 68}, "C aug"},      //
		{[]int{60, 65, 67}, "C sus4"},     //
		{[]int{60, 62, 67}, "C sus2"},     //
		{[]int{61, 65, 68}, "D♭"},         // spelled as the names given
		{[]int{60, 61}, ""},               // two notes that are no chord
		{[]int{60, 61, 62, 63}, ""},       // a cluster
	} {
		if got := chordName(c.notes, flatNames); got != c.want {
			t.Errorf("%v: got %q, want %q", c.notes, got, c.want)
		}
	}
	if got := chordName([]int{61, 65, 68}, sharpNames); got != "C♯" {
		t.Errorf("with sharps: %q", got)
	}
	// The root, for the keyboard's colour: the chord's, not the lowest note's.
	for _, c := range []struct {
		notes []int
		root  int
	}{{[]int{60, 64, 67}, 0}, {[]int{64, 67, 72}, 0}, {[]int{57, 60, 64, 67}, 9}, {[]int{62}, 2}, {[]int{60, 61}, -1}, {nil, -1}} {
		if _, root := chordOf(c.notes, flatNames); root != c.root {
			t.Errorf("%v: root %d, want %d", c.notes, root, c.root)
		}
	}
}
