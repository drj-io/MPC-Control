package main

// The name of the chord that is held, for the keyboard page (render.go, pianoPage).

import (
	"slices"
	"strings"
)

// chordShapes are the chords that are named, as semitones above the root, with what is written
// after the root's letter. The longer ones come first only for reading: a chord is named when
// its notes are exactly a shape's, whatever the octaves.
var chordShapes = []struct {
	suffix string
	notes  []int
}{
	{"", []int{0, 4, 7}}, {"m", []int{0, 3, 7}}, {"dim", []int{0, 3, 6}}, {"aug", []int{0, 4, 8}},
	{"sus2", []int{0, 2, 7}}, {"sus4", []int{0, 5, 7}}, {"5", []int{0, 7}},
	{"6", []int{0, 4, 7, 9}}, {"m6", []int{0, 3, 7, 9}},
	{"7", []int{0, 4, 7, 10}}, {"maj7", []int{0, 4, 7, 11}}, {"m7", []int{0, 3, 7, 10}},
	{"m(maj7)", []int{0, 3, 7, 11}}, {"dim7", []int{0, 3, 6, 9}}, {"m7b5", []int{0, 3, 6, 10}},
	{"7sus4", []int{0, 5, 7, 10}}, {"aug7", []int{0, 4, 8, 10}},
	{"add9", []int{0, 2, 4, 7}}, {"m add9", []int{0, 2, 3, 7}}, {"add11", []int{0, 4, 5, 7}},
	{"6/9", []int{0, 2, 4, 7, 9}},
	{"9", []int{0, 2, 4, 7, 10}}, {"maj9", []int{0, 2, 4, 7, 11}}, {"m9", []int{0, 2, 3, 7, 10}},
	{"7b9", []int{0, 1, 4, 7, 10}}, {"7#9", []int{0, 3, 4, 7, 10}},
	{"11", []int{0, 2, 4, 5, 7, 10}}, {"m11", []int{0, 2, 3, 5, 7, 10}},
	{"13", []int{0, 2, 4, 7, 9, 10}}, {"maj13", []int{0, 2, 4, 7, 9, 11}},
	// Without the fifth, as they are often played.
	{"7", []int{0, 4, 10}}, {"maj7", []int{0, 4, 11}}, {"m7", []int{0, 3, 10}},
	{"9", []int{0, 2, 4, 10}}, {"maj9", []int{0, 2, 4, 11}}, {"m9", []int{0, 2, 3, 10}},
}

// chordName names the chord of the notes (MIDI numbers, in any order), spelled with `names`
// (twelve note names from C): "C add9", "Dm7", "C/E" for a C chord over an E. One note is its
// own name, two a fifth apart a "5" chord. "" when the notes are no chord that is known: the
// keyboard then shows the notes alone.
//
// A set of notes can be more than one chord (C6 is Am7 over C). The lowest note decides: a
// chord rooted on it is taken first, and only then one rooted on another of the notes, written
// with the lowest after a slash.
func chordName(notes []int, names []string) string {
	name, _ := chordOf(notes, names)
	return name
}

// chordOf is chordName with the chord's root as well: 0 (C) to 11 (B), -1 when no chord is
// named. One note is its own root.
func chordOf(notes []int, names []string) (string, int) {
	if len(notes) == 0 || len(names) != 12 {
		return "", -1
	}
	bass := slices.Min(notes)
	var classes []int // the notes without their octaves
	for _, n := range notes {
		if c := mod12(n); !slices.Contains(classes, c) {
			classes = append(classes, c)
		}
	}
	if len(classes) == 1 {
		return names[classes[0]], classes[0]
	}
	// The roots to try: the lowest note, then the others from the bottom up.
	sorted := slices.Clone(notes)
	slices.Sort(sorted)
	var roots []int
	for _, n := range sorted {
		if c := mod12(n); !slices.Contains(roots, c) {
			roots = append(roots, c)
		}
	}
	for _, root := range roots {
		above := make([]int, len(classes))
		for i, c := range classes {
			above[i] = mod12(c - root)
		}
		slices.Sort(above)
		for _, shape := range chordShapes {
			if !slices.Equal(above, shape.notes) {
				continue
			}
			name := names[root] + shape.suffix
			if strings.HasPrefix(shape.suffix, "add") || strings.HasPrefix(shape.suffix, "sus") || strings.HasPrefix(shape.suffix, "aug") ||
				strings.HasPrefix(shape.suffix, "dim") || strings.HasPrefix(shape.suffix, "maj") {
				name = names[root] + " " + shape.suffix // "C add9", not "Cadd9": the letter stands apart
			}
			if root != mod12(bass) {
				name += "/" + names[mod12(bass)]
			}
			return name, root
		}
	}
	return "", -1
}
