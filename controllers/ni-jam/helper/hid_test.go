package main

import (
	"bytes"
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestButtonsDownAndUp(t *testing.T) {
	d := newDecoder(nil)
	if got := d.decode(buttonsReport(0)); len(got) != 0 {
		t.Fatalf("a first report with nothing held: %v", got)
	}
	got := d.decode(buttonsReport(0, bitShift, bitPad))
	want := []event{{kind: evButton, bit: bitPad, down: true}, {kind: evButton, bit: bitShift, down: true}}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	got = d.decode(buttonsReport(0, bitShift))
	if !reflect.DeepEqual(got, []event{{kind: evButton, bit: bitPad, down: false}}) {
		t.Fatalf("release: %v", got)
	}
	if !d.held(bitShift) || d.held(bitPad) {
		t.Fatal("held() is wrong")
	}
}

func TestEveryBitIsSomething(t *testing.T) {
	seen := map[int]string{}
	add := func(bit int, what string) {
		if was, ok := seen[bit]; ok {
			t.Errorf("bit %d is %s and %s", bit, was, what)
		}
		seen[bit] = what
	}
	for _, c := range controls {
		add(c.bit, c.name)
	}
	for i := 0; i < 8; i++ {
		add(bitScene+i, "scene")
		add(bitGroup+i, "group")
	}
	for i := 0; i < 64; i++ {
		add(bitPad+i, "pad")
	}
	for bit := 0; bit < 117; bit++ {
		if _, ok := seen[bit]; !ok {
			t.Errorf("bit %d is nothing", bit)
		}
	}
	// Every button but the pads, scenes and groups has a CC; no two share one.
	ccs := map[byte]int{}
	for bit, cc := range ccFor {
		if other, ok := ccs[cc]; ok {
			t.Errorf("CC %d is bit %d and bit %d", cc, other, bit)
		}
		ccs[cc] = bit
		strip := cc >= ccStripBase && cc < ccStrip2Base+8 || cc >= ccTouchBase && cc < ccTouchBase+8 ||
			cc >= ccTouch2Base && cc < ccTouch2Base+8
		if strip || cc == ccEncoder {
			t.Errorf("bit %d's CC %d is a strip's or the encoder's", bit, cc)
		}
	}
	for _, c := range controls {
		if _, ok := ccFor[c.bit]; !ok {
			t.Errorf("%s has no CC", c.name)
		}
	}
}

func TestEncoderWraps(t *testing.T) {
	d := newDecoder(nil)
	d.decode(buttonsReport(14))
	var deltas []int
	for _, pos := range []int{15, 0, 1, 0, 15, 13} {
		for _, e := range d.decode(buttonsReport(pos)) {
			deltas = append(deltas, e.delta)
		}
	}
	if want := []int{1, 1, 1, -1, -1, -2}; !reflect.DeepEqual(deltas, want) {
		t.Fatalf("deltas %v, want %v", deltas, want)
	}
	d = newDecoder(&jamMap{EncoderReversed: true})
	d.decode(buttonsReport(3))
	if e := d.decode(buttonsReport(4)); len(e) != 1 || e[0].delta != -1 {
		t.Fatalf("reversed: %v", e)
	}
}

func TestStripsTwoFingers(t *testing.T) {
	d := newDecoder(nil)
	var f [stripCount][2]int
	f[2][0] = 100
	got := d.decode(stripsReport(f))
	if !reflect.DeepEqual(got, []event{{kind: evStrip, strip: 2, finger: 0, pos: 100, landed: true}}) {
		t.Fatalf("landing: %v", got)
	}
	f[2][0], f[2][1] = 120, 900
	got = d.decode(stripsReport(f))
	want := []event{{kind: evStrip, strip: 2, finger: 0, pos: 120}, {kind: evStrip, strip: 2, finger: 1, pos: 900, landed: true}}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("moving and a second finger: %v", got)
	}
	f[2] = [2]int{}
	got = d.decode(stripsReport(f))
	if len(got) != 2 || got[0].pos != 0 || got[1].pos != 0 {
		t.Fatalf("lifting: %v", got)
	}
	// Only the 10 bits count: the high byte's upper bits are something else.
	r := stripsReport([stripCount][2]int{})
	r[1+2], r[1+3] = 0xFF, 0xFF
	if got := newDecoder(nil).decode(r); len(got) != 1 || got[0].pos != 1023 {
		t.Fatalf("masking: %v", got)
	}
	inv := newDecoder(&jamMap{StripsFromTop: true})
	f = [stripCount][2]int{}
	f[0][0] = 1
	if got := inv.decode(stripsReport(f)); got[0].pos != 1023 {
		t.Fatalf("from the top: %v", got)
	}
}

func TestShortOrUnknownReports(t *testing.T) {
	d := newDecoder(nil)
	for _, r := range [][]byte{nil, {}, {0x01, 0}, {0x02}, {0x40, 1, 2, 3}} {
		if got := d.decode(r); got != nil {
			t.Errorf("%x gave %v", r, got)
		}
	}
}

// The reports in testdata are as a JAM sends them (as cabl and the kernel driver read them, until
// a JAM's own are captured by the probe).
func TestGoldenReports(t *testing.T) {
	b, err := os.ReadFile(filepath.Join("testdata", "shift-pad1.hex"))
	if err != nil {
		t.Fatal(err)
	}
	var reports [][]byte
	for _, line := range bytes.Split(bytes.TrimSpace(b), []byte("\n")) {
		if len(line) == 0 || line[0] == '#' {
			continue
		}
		reports = append(reports, unhex(t, string(line)))
	}
	d := newDecoder(nil)
	var got []event
	for _, r := range reports {
		got = append(got, d.decode(r)...)
	}
	want := []event{
		{kind: evButton, bit: bitShift, down: true},
		{kind: evButton, bit: bitPad, down: true},
		{kind: evButton, bit: bitPad, down: false},
		{kind: evButton, bit: bitShift, down: false},
		{kind: evEncoder, delta: 1},
		{kind: evStrip, strip: 0, finger: 0, pos: 512, landed: true},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v\nwant %v", got, want)
	}
}

func unhex(t *testing.T, s string) []byte {
	t.Helper()
	var out []byte
	for i := 0; i+1 < len(s); i += 2 {
		var v byte
		for _, c := range s[i : i+2] {
			v <<= 4
			switch {
			case c >= '0' && c <= '9':
				v |= byte(c - '0')
			case c >= 'a' && c <= 'f':
				v |= byte(c-'a') + 10
			default:
				t.Fatalf("bad hex %q", s)
			}
		}
		out = append(out, v)
	}
	return out
}

func TestMapCorrections(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, mapFileName)
	m := &jamMap{Bits: map[string]int{"SHIFT": 119, "PAD 1": 19, "PAD 2": 18}}
	if err := m.save(path); err != nil {
		t.Fatal(err)
	}
	loaded, err := loadMap(path)
	if err != nil {
		t.Fatal(err)
	}
	d := newDecoder(loaded)
	d.decode(buttonsReport(0))
	got := d.decode(buttonsReport(0, 119, 18))
	want := []event{{kind: evButton, bit: bitPad + 1, down: true}, {kind: evButton, bit: bitShift, down: true}}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	// The bit SHIFT was thought to be on now stands for what was on 119.
	if got := d.decode(buttonsReport(0, 119, 18, bitShift)); len(got) != 1 || got[0].bit != 119 {
		t.Fatalf("the old bit: %v", got)
	}
	os.WriteFile(path, []byte(`{"bits":{"NOPE":3}}`), 0o644)
	if _, err := loadMap(path); err == nil {
		t.Fatal("an unknown name was accepted")
	}
	os.WriteFile(path, []byte(`{"bits":{"SHIFT":120}}`), 0o644)
	if _, err := loadMap(path); err == nil {
		t.Fatal("a bit past the end was accepted")
	}
}
