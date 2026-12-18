package main

// jam-map.json: corrections to the JAM's layout, made by `jam-helper probe` on a real JAM.
//
// The layout in jam.go comes from other people's drivers; nobody here has a JAM. The probe asks
// for each control by name, sees which bit moves, and writes down every one that is not where
// jam.go has it. The helper reads the file beside it at start, so a wrong bit is put right on
// the MPC of whoever found it, without a new build: and the file, sent back, puts it right in
// jam.go for everyone.
//
//	{
//	  "bits": { "SHIFT": 105, "PAD 1": 18 },   // name -> the bit the JAM really sends
//	  "stripsFromTop": false,                   // a finger at the bottom of a strip reads high
//	  "stripLedsFromTop": false,                // a strip's first light is its top one
//	  "encoderReversed": false                  // clockwise counts down
//	}
//
// Positions and lights along a strip are counted from the bottom (the strips stand upright, under
// the group buttons).

import (
	"encoding/json"
	"fmt"
	"os"
	"sort"
	"strings"
)

type jamMap struct {
	Bits             map[string]int `json:"bits,omitempty"`
	StripsFromTop    bool           `json:"stripsFromTop,omitempty"`
	StripLedsFromTop bool           `json:"stripLedsFromTop,omitempty"`
	EncoderReversed  bool           `json:"encoderReversed,omitempty"`
}

// namedBits is every control's name and its bit in jam.go's layout.
func namedBits() map[string]int {
	m := map[string]int{}
	for _, c := range controls {
		m[c.name] = c.bit
	}
	for i := 0; i < 8; i++ {
		m[fmt.Sprintf("SCENE %d", i+1)] = bitScene + i
		m[fmt.Sprintf("GROUP %c", 'A'+i)] = bitGroup + i
	}
	for i := 0; i < 64; i++ {
		m[fmt.Sprintf("PAD %d", i+1)] = bitPad + i
	}
	return m
}

func loadMap(path string) (*jamMap, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var m jamMap
	if err := json.Unmarshal(b, &m); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	known := namedBits()
	for name, bit := range m.Bits {
		if _, ok := known[name]; !ok {
			return nil, fmt.Errorf("%s: no control called %q", path, name)
		}
		if bit < 0 || bit >= buttonBits {
			return nil, fmt.Errorf("%s: %s: bit %d is not one of 0 to %d", path, name, bit, buttonBits-1)
		}
	}
	return &m, nil
}

// apply puts the corrections into a decoder: the bit a control really is on is taken as the bit
// jam.go has for it, and whatever jam.go had on that bit moves to where the control was.
func (m *jamMap) apply(d *decoder) {
	known := namedBits()
	names := make([]string, 0, len(m.Bits))
	for name := range m.Bits {
		names = append(names, name)
	}
	sort.Strings(names) // the same result whatever order the file has
	for _, name := range names {
		physical, logical := m.Bits[name], known[name]
		// Swap: find where `logical` is now and give that place what `physical` had.
		for p, l := range d.bitMap {
			if l == logical {
				d.bitMap[p], d.bitMap[physical] = d.bitMap[physical], logical
				break
			}
		}
	}
	d.invert = m.StripsFromTop
	d.encoderCC = m.EncoderReversed
}

func (m *jamMap) empty() bool {
	return len(m.Bits) == 0 && !m.StripsFromTop && !m.StripLedsFromTop && !m.EncoderReversed
}

func (m *jamMap) save(path string) error {
	b, err := json.MarshalIndent(m, "", "  ")
	if err != nil {
		return err
	}
	return writeAtomically(path, append(b, '\n'))
}

func (m *jamMap) String() string {
	if m.empty() {
		return "as built in"
	}
	var parts []string
	for name, bit := range m.Bits {
		parts = append(parts, fmt.Sprintf("%s=%d", name, bit))
	}
	sort.Strings(parts)
	if m.StripsFromTop {
		parts = append(parts, "strips count from the top")
	}
	if m.StripLedsFromTop {
		parts = append(parts, "strip lights count from the top")
	}
	if m.EncoderReversed {
		parts = append(parts, "encoder reversed")
	}
	return strings.Join(parts, ", ")
}

// writeAtomically writes a file through a .part beside it and a rename, so a reader never sees
// half of it.
func writeAtomically(path string, data []byte) error {
	part := path + ".part"
	if err := os.WriteFile(part, data, 0o644); err != nil {
		return err
	}
	return os.Rename(part, path)
}
