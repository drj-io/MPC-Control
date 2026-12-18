package main

import (
	"reflect"
	"strings"
	"testing"
	"time"
)

type sentMsg struct {
	to port
	m  midiMsg
}

var t0 = time.Date(2026, 12, 18, 12, 0, 0, 0, time.UTC)

func testCore(t *testing.T) (*core, *[]sentMsg, *[]string) {
	t.Helper()
	var sent []sentMsg
	var logs []string
	c := newCore(nil, nil, func(p port, m midiMsg) { sent = append(sent, sentMsg{p, m}) },
		func(s string) { logs = append(logs, s) }, t0)
	return c, &sent, &logs
}

func script(cmd byte, data ...byte) midiMsg {
	d := append([]byte{0xF0}, sysexHeader...)
	d = append(d, cmd)
	d = append(d, data...)
	return midiMsg{kind: sysex, data: append(d, 0xF7)}
}

func TestToMidi(t *testing.T) {
	cases := []struct {
		e    event
		want []midiMsg
	}{
		{event{kind: evButton, bit: bitPad, down: true}, []midiMsg{{kind: noteOn, channel: 0, number: 22, value: 90}}},
		{event{kind: evButton, bit: bitPad + 63, down: false}, []midiMsg{{kind: noteOff, channel: 0, number: 85}}},
		{event{kind: evButton, bit: bitScene + 2, down: true}, []midiMsg{{kind: noteOn, channel: 1, number: 2, value: 127}}},
		{event{kind: evButton, bit: bitGroup + 7, down: true}, []midiMsg{{kind: noteOn, channel: 1, number: 15, value: 127}}},
		{event{kind: evButton, bit: bitPlay, down: true}, []midiMsg{{kind: controller, number: 108, value: 127}}},
		{event{kind: evButton, bit: bitShift, down: false}, []midiMsg{{kind: controller, number: 81, value: 0}}},
		{event{kind: evEncoder, delta: 2}, []midiMsg{{kind: controller, number: 86, value: 2}}},
		{event{kind: evEncoder, delta: -1}, []midiMsg{{kind: controller, number: 86, value: 127}}},
		{event{kind: evStrip, strip: 3, pos: 1023, landed: true}, []midiMsg{
			{kind: controller, number: 53, value: 127}, {kind: controller, number: 11, value: 127}}},
		{event{kind: evStrip, strip: 3, pos: 1}, []midiMsg{{kind: controller, number: 11, value: 0}}},
		{event{kind: evStrip, strip: 0, finger: 1, pos: 512}, []midiMsg{{kind: controller, number: 16, value: 64}}},
		{event{kind: evStrip, strip: 7, pos: 0}, []midiMsg{{kind: controller, number: 57, value: 0}}},
		{event{kind: evStrip, strip: 7, finger: 1, pos: 0}, []midiMsg{{kind: controller, number: 77, value: 0}}},
	}
	for _, c := range cases {
		if got := toMidi(c.e, 90); !reflect.DeepEqual(got, c.want) {
			t.Errorf("%v: got %+v, want %+v", c.e, got, c.want)
		}
	}
}

func TestInputGoesToTheScript(t *testing.T) {
	c, sent, _ := testCore(t)
	c.input(buttonsReport(0))
	c.input(buttonsReport(0, bitPad+9))
	want := []sentMsg{{toControl, midiMsg{kind: noteOn, number: 31, value: 100}}}
	if !reflect.DeepEqual(*sent, want) {
		t.Fatalf("got %+v", *sent)
	}
	*sent = nil
	c.fromScript(script(cmdVelocity, 40), t0)
	c.input(buttonsReport(0))
	c.input(buttonsReport(0, bitPad+9))
	if got := (*sent)[1].m.value; got != 40 {
		t.Fatalf("the script's velocity: %d", got)
	}
}

func TestLightsFromTheScript(t *testing.T) {
	c, _, logs := testCore(t)
	now := t0.Add(greetingFor + time.Millisecond)
	c.fromScript(script(cmdHello, '1', '.', '0'), now)
	if len(*logs) == 0 || !strings.Contains((*logs)[0], "1.0") {
		t.Fatalf("hello not logged: %v", *logs)
	}
	reports := c.frame(now)
	if len(reports) != 3 {
		t.Fatalf("the first frame sends all three reports, sent %d", len(reports))
	}
	if reports := c.frame(now); len(reports) != 0 {
		t.Fatalf("nothing changed, but %d reports were sent", len(reports))
	}
	rgb := make([]byte, rgbCount)
	rgb[rgbPad] = colour(hueRed, 2)
	rgb[rgbGroup+7] = colour(hueBlue, 3)
	c.fromScript(script(cmdRGB, rgb...), now)
	reports = c.frame(now)
	if len(reports) != 1 || reports[0][0] != reportRGB || reports[0][1+rgbPad] != colour(hueRed, 2) ||
		reports[0][1+rgbGroup+7] != colour(hueBlue, 3) || len(reports[0]) != 1+rgbCount {
		t.Fatalf("colour report: %x", reports)
	}
	c.fromScript(script(cmdPart, partMono, monoPlay, 127, 64), now)
	reports = c.frame(now)
	if len(reports) != 1 || reports[0][0] != reportMono || reports[0][1+monoPlay] != 127 || reports[0][1+monoRec] != 64 {
		t.Fatalf("mono part: %x", reports)
	}
	c.fromScript(script(cmdMeter, 3, 8), now)
	reports = c.frame(now)
	m := reports[0][1:]
	if m[monoMeterLeft+2] != 127 || m[monoMeterLeft+3] != 0 || m[monoMeterRight+7] != 127 {
		t.Fatalf("meters: %x", m[monoMeterLeft:])
	}
	// Sysex that isn't ours, or too short, changes nothing.
	c.fromScript(midiMsg{kind: sysex, data: []byte{0xF0, 0x47, 0x7F, 0x4F, 0x01, 0xF7}}, now)
	c.fromScript(midiMsg{kind: sysex, data: []byte{0xF0, 0x7D, 0x4A, 0x4D, cmdPart, 1, 0xF7}}, now)
	c.fromScript(midiMsg{kind: controller, number: 1, value: 2}, now)
	if reports := c.frame(now); len(reports) != 0 {
		t.Fatalf("foreign messages changed the lights: %x", reports)
	}
}

func TestPulseFollowsTheTempo(t *testing.T) {
	c, _, _ := testCore(t)
	now := t0.Add(greetingFor)
	c.fromScript(script(cmdHello), now)
	c.fromScript(script(cmdTempo, 0, 46, 112), now) // 6000 = 60.00 bpm: a beat a second, from now
	c.fromScript(script(cmdPart, partRGB, rgbPad, colour(hueGreen, 2)), now)
	c.fromScript(script(cmdPart, partAnim, rgbPad, animPulse), now)
	at := func(ms int) byte {
		r := c.frame(now.Add(time.Duration(ms) * time.Millisecond))
		for _, rep := range r {
			if rep[0] == reportRGB {
				return rep[1+rgbPad]
			}
		}
		return c.sent.rgb[rgbPad]
	}
	if v := at(100); v != colour(hueGreen, 2) {
		t.Errorf("start of the beat: %d", v)
	}
	if v := at(600); v != colour(hueGreen, 1) {
		t.Errorf("past half the beat: %d", v)
	}
	if v := at(900); v != colour(hueGreen, 0) {
		t.Errorf("end of the beat: %d", v)
	}
	if v := at(1010); v != colour(hueGreen, 2) {
		t.Errorf("next beat: %d", v)
	}
	if animate(colour(hueRed, 2), animBlink, 0.3) != 0 || animate(colour(hueRed, 2), animBlink, 0.1) != colour(hueRed, 2) {
		t.Error("blink")
	}
	if animate(0, animPulse, 0.9) != 0 {
		t.Error("off stays off")
	}
}

func TestGreetingThenWaiting(t *testing.T) {
	c, _, _ := testCore(t)
	r := c.frame(t0.Add(greetingFor / 2))
	lit := 0
	for _, rep := range r {
		if rep[0] == reportRGB {
			for _, v := range rep[1:] {
				if v != 0 {
					lit++
				}
			}
		}
	}
	if lit == 0 {
		t.Fatal("no greeting")
	}
	c.frame(t0.Add(greetingFor + time.Millisecond))
	if c.sent.rgb != ([rgbCount]byte{}) {
		t.Fatal("the greeting didn't end")
	}
	c.frame(t0.Add(waitScript + time.Second))
	if c.sent.rgb[rgbPad+27] == 0 {
		t.Fatal("no sign that the script is missing")
	}
	c.fromScript(script(cmdHello), t0.Add(waitScript+time.Second))
	c.frame(t0.Add(waitScript + 2*time.Second))
	if c.sent.rgb[rgbPad+27] != 0 {
		t.Fatal("the sign stayed after the script started")
	}
}

func TestStripLightsFromTheTop(t *testing.T) {
	c, _, _ := testCore(t)
	c.m = &jamMap{StripLedsFromTop: true}
	now := t0.Add(greetingFor)
	c.fromScript(script(cmdHello), now)
	c.fromScript(script(cmdPart, partStrip, 0, colour(hueRed, 2)), now)
	for _, r := range c.frame(now) {
		if r[0] == reportStrip && (r[1+10] != colour(hueRed, 2) || r[1] != 0) {
			t.Fatalf("strip 1's first light should be sent last: %x", r[1:12])
		}
	}
}

func TestKeyboard(t *testing.T) {
	c, sent, _ := testCore(t)
	notes := make([]byte, 64)
	for i := range notes {
		notes[i] = noNote
	}
	notes[5] = 60
	c.fromScript(script(cmdKeys, append([]byte{1, 2}, notes...)...), t0)
	c.input(buttonsReport(0))
	c.input(buttonsReport(0, bitPad+5))
	// Changing the keys while the pad is held: the note that started is the one that ends.
	notes[5] = 72
	c.fromScript(script(cmdKeys, append([]byte{1, 2}, notes...)...), t0)
	c.input(buttonsReport(0))
	want := []sentMsg{
		{toKeys, midiMsg{kind: noteOn, channel: 2, number: 60, value: 100}},
		{toControl, midiMsg{kind: noteOn, channel: 0, number: 27, value: 100}},
		{toKeys, midiMsg{kind: noteOff, channel: 2, number: 60}},
		{toControl, midiMsg{kind: noteOff, channel: 0, number: 27}},
	}
	if !reflect.DeepEqual(*sent, want) {
		t.Fatalf("got %+v", *sent)
	}
	// Turned off while held: the note ends at once.
	*sent = nil
	c.input(buttonsReport(0, bitPad+5))
	c.fromScript(script(cmdKeys, 0), t0)
	if last := (*sent)[len(*sent)-1]; last.to != toKeys || last.m.kind != noteOff || last.m.number != 72 {
		t.Fatalf("turning off: %+v", *sent)
	}
	// A pad with no note plays nothing on the keys.
	*sent = nil
	c.input(buttonsReport(0))
	c.input(buttonsReport(0, bitPad+6))
	for _, s := range *sent {
		if s.to == toKeys {
			t.Fatalf("a pad without a note played: %+v", s)
		}
	}
}

func strumData(chords [8][]int) []byte {
	d := []byte{1, 0, 99, colour(hueCyan, 2)}
	for _, chord := range chords {
		for n := 0; n < chordNotes; n++ {
			if n < len(chord) {
				d = append(d, byte(chord[n]))
			} else {
				d = append(d, noNote)
			}
		}
	}
	return d
}

func keysNotes(sent []sentMsg) []string {
	var out []string
	for _, s := range sent {
		if s.to != toKeys {
			continue
		}
		if s.m.kind == noteOn {
			out = append(out, "+"+itoa(int(s.m.number)))
		} else {
			out = append(out, "-"+itoa(int(s.m.number)))
		}
	}
	return out
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	s := ""
	for ; n > 0; n /= 10 {
		s = string(rune('0'+n%10)) + s
	}
	return s
}

func TestStrum(t *testing.T) {
	c, sent, _ := testCore(t)
	var chords [8][]int
	chords[0] = []int{48, 52, 55, 60}
	c.fromScript(script(cmdStrum, strumData(chords)...), t0)
	touch := func(pos, pos2 int) {
		var f [stripCount][2]int
		f[0] = [2]int{pos, pos2}
		c.input(stripsReport(f))
	}
	touch(10, 0)   // lands on the first part: 48
	touch(900, 0)  // slides past 52 and 55 to 60
	touch(300, 0)  // back down: 55, 52 (again: each ended first)
	touch(300, 50) // a second finger: the whole chord
	touch(0, 0)    // lifted: everything ends
	got := keysNotes(*sent)
	want := []string{"+48", "+52", "+55", "+60", "-55", "+55", "-52", "+52",
		"-48", "+48", "-52", "+52", "-55", "+55", "-60", "+60", "-48", "-52", "-55", "-60"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got  %v\nwant %v", got, want)
	}
	// The strips show the chord, the part under the finger white.
	touch(10, 0)
	c.frame(t0.Add(greetingFor))
	if c.sent.strip[0] != colour(hueWhite, 2) || c.sent.strip[10] != colour(hueCyan, 2) || c.sent.strip[11] != 0 {
		t.Fatalf("strum lights: %v", c.sent.strip[:12])
	}
	// Turned off with a finger down: the note ends.
	*sent = nil
	c.fromScript(script(cmdStrum, 0), t0)
	if got := keysNotes(*sent); !reflect.DeepEqual(got, []string{"-48"}) {
		t.Fatalf("off: %v", got)
	}
	// A strip with no chord plays nothing.
	c.fromScript(script(cmdStrum, strumData(chords)...), t0)
	*sent = nil
	var f [stripCount][2]int
	f[1][0] = 500
	c.input(stripsReport(f))
	if got := keysNotes(*sent); len(got) != 0 {
		t.Fatalf("an empty strip played %v", got)
	}
}

func TestHelloStopsEverything(t *testing.T) {
	c, sent, _ := testCore(t)
	var chords [8][]int
	chords[0] = []int{60}
	c.fromScript(script(cmdStrum, strumData(chords)...), t0)
	var f [stripCount][2]int
	f[0][0] = 5
	c.input(stripsReport(f))
	*sent = nil
	c.fromScript(script(cmdHello), t0)
	if got := keysNotes(*sent); !reflect.DeepEqual(got, []string{"-60"}) {
		t.Fatalf("hello left a note on: %v", got)
	}
}

func TestFollowingStrips(t *testing.T) {
	c, _, _ := testCore(t)
	now := t0.Add(greetingFor)
	c.fromScript(script(cmdHello), now)
	red := colour(hueRed, 2)
	data := make([]byte, 0, 32)
	for s := 0; s < stripCount; s++ {
		switch s {
		case 0:
			data = append(data, followBar, red, 1, 127) // full
		case 1:
			data = append(data, followBar, red, 1, 0) // empty
		case 2:
			data = append(data, followDot, red, 0, 0) // no level given
		default:
			data = append(data, followNone, 0, 0, 0)
		}
	}
	c.fromScript(script(cmdFollow, data...), now)
	c.frame(now)
	strip := func(s int) []byte { return c.sent.strip[s*stripLedsEach : (s+1)*stripLedsEach] }
	if strip(0)[10] != red || strip(1)[0] != red || strip(1)[1] != colour(hueRed, 0) {
		t.Fatalf("set levels: %v %v", strip(0), strip(1))
	}
	// A finger moves strip 2's bar, and lights strip 3's dot only while it is down.
	var f [stripCount][2]int
	f[1][0], f[2][0] = 1023, 512
	c.input(stripsReport(f))
	c.frame(now)
	if strip(1)[10] != red || strip(2)[5] != colour(hueWhite, 2) {
		t.Fatalf("following: %v %v", strip(1), strip(2))
	}
	c.input(stripsReport([stripCount][2]int{}))
	c.frame(now)
	if strip(1)[10] != red || strip(2)[5] == colour(hueWhite, 2) {
		t.Fatalf("after lifting: %v %v", strip(1), strip(2))
	}
}
