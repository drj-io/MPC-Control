package main

// core is the helper's whole behaviour with no device and no MIDI port: input reports in, MIDI
// out; the script's sysex in, light reports out. bridge.go feeds it from the JAM (or the
// simulator) and the MPC's sequencer; the tests feed it bytes.

import (
	"fmt"
	"math"
	"time"
)

// Where core's MIDI goes.
type port byte

const (
	toControl port = iota // "Maschine JAM Control": the script
	toKeys                // "JAM Keys": the current track
)

type core struct {
	m        *jamMap
	dec      *decoder
	velocity byte

	want  lights         // what the script asked for
	anim  [rgbCount]byte // how it asked for each colour light to be shown
	sent  lights         // what the JAM was last sent
	fresh [3]bool        // a report must be sent whatever was sent before
	bpm   float64        // for pulses and blinks
	epoch time.Time      // when the beats are counted from
	hello time.Time      // when the script said it had started; zero: not yet
	start time.Time      // when the JAM was found, for the greeting
	meter [2]int         // what cmdMeter set, for the greeting's end

	keys   keyboard
	strum  strummer
	follow [stripCount]follower
	snaps  *snapshots

	out func(port, midiMsg)
	log func(string)
}

const (
	greetingFor = 900 * time.Millisecond // the sweep shown when the JAM is found
	waitScript  = 6 * time.Second        // after this with no word from the script, say so on the pads
)

func newCore(m *jamMap, snaps *snapshots, out func(port, midiMsg), log func(string), now time.Time) *core {
	c := &core{m: m, dec: newDecoder(m), velocity: 100, bpm: 120, epoch: now, start: now, snaps: snaps, out: out, log: log}
	c.fresh = [3]bool{true, true, true}
	c.keys.reset()
	c.strum.reset()
	return c
}

// input handles one report from the JAM.
func (c *core) input(report []byte) {
	for _, e := range c.dec.decode(report) {
		if e.kind == evButton && e.bit >= bitPad && e.bit < bitPad+64 {
			for _, m := range c.keys.pad(e.bit-bitPad, e.down, c.velocity) {
				c.out(toKeys, m)
			}
		}
		if e.kind == evStrip {
			if e.finger == 0 && e.pos != 0 {
				c.follow[e.strip].level = e.pos
			}
			for _, m := range c.strum.touch(e) {
				c.out(toKeys, m)
			}
		}
		for _, m := range toMidi(e, c.velocity) {
			c.out(toControl, m)
		}
	}
}

// fromScript handles a message from the script, on the Lights port.
func (c *core) fromScript(m midiMsg, now time.Time) {
	if m.kind != sysex {
		return
	}
	d := m.data
	if len(d) > 0 && d[0] == 0xF0 {
		d = d[1:]
	}
	if len(d) > 0 && d[len(d)-1] == 0xF7 {
		d = d[:len(d)-1]
	}
	if len(d) < len(sysexHeader)+1 || string(d[:len(sysexHeader)]) != string(sysexHeader) {
		return
	}
	cmd, data := d[len(sysexHeader)], d[len(sysexHeader)+1:]
	switch cmd {
	case cmdRGB:
		copy(c.want.rgb[:], data)
	case cmdStrip:
		copy(c.want.strip[:], data)
	case cmdMono:
		copy(c.want.mono[:], data)
	case cmdAnim:
		copy(c.anim[:], data)
	case cmdPart:
		if len(data) < 2 {
			return
		}
		at := int(data[1])
		var to []byte
		switch data[0] {
		case partRGB:
			to = c.want.rgb[:]
		case partStrip:
			to = c.want.strip[:]
		case partMono:
			to = c.want.mono[:]
		case partAnim:
			to = c.anim[:]
		}
		if at < len(to) {
			copy(to[at:], data[2:])
		}
	case cmdTempo:
		if len(data) >= 3 {
			bpm := float64(int(data[0])<<14|int(data[1])<<7|int(data[2])) / 100
			if bpm >= 20 && bpm <= 999 && bpm != c.bpm {
				c.bpm, c.epoch = bpm, now
			}
		}
	case cmdVelocity:
		if len(data) >= 1 && data[0] > 0 {
			c.velocity = data[0]
		}
	case cmdKeys:
		for _, m := range c.keys.set(data) {
			c.out(toKeys, m)
		}
	case cmdStrum:
		for _, m := range c.strum.set(data) {
			c.out(toKeys, m)
		}
	case cmdFollow:
		for s := 0; s < stripCount && 4*s+3 < len(data); s++ {
			f := &c.follow[s]
			f.style, f.colour = data[4*s], data[4*s+1]
			if data[4*s+2] != 0 { // the script knows the level; else the bar stays as it was
				f.level = 1 + int(data[4*s+3])*(stripMax-1)/127
			}
		}
	case cmdMeter:
		if len(data) >= 2 {
			c.meter = [2]int{int(data[0]), int(data[1])}
			setMeters(&c.want, c.meter[0], c.meter[1])
		}
	case cmdSave:
		if c.snaps != nil && len(data) >= 1 {
			if err := c.snaps.put(data); err != nil {
				c.log("snapshot not kept: " + err.Error())
			}
		}
	case cmdForget:
		if c.snaps != nil && len(data) >= 1 {
			c.snaps.forget(int(data[0]))
		}
	case cmdHello:
		c.log(fmt.Sprintf("the script has started (version %s)", printable(data)))
		c.hello = now
		c.want, c.anim, c.follow = lights{}, [rgbCount]byte{}, [stripCount]follower{}
		c.fresh = [3]bool{true, true, true}
		for _, m := range c.keys.set(nil) {
			c.out(toKeys, m)
		}
		for _, m := range c.strum.set(nil) {
			c.out(toKeys, m)
		}
	}
}

func printable(b []byte) string {
	s := make([]byte, 0, len(b))
	for _, c := range b {
		if c >= 0x20 && c < 0x7F {
			s = append(s, c)
		}
	}
	return string(s)
}

// frame returns the light reports that differ from what the JAM shows, as they are to be at
// `now`: with pulses and blinks worked out, and the greeting or the strum strips laid over.
func (c *core) frame(now time.Time) [][]byte {
	show := c.want
	beats := now.Sub(c.epoch).Seconds() * c.bpm / 60
	for i := range show.rgb {
		show.rgb[i] = animate(show.rgb[i], c.anim[i], beats)
	}
	for s := range c.follow {
		c.follow[s].draw(&show, s, c.dec.fingers[s][0] != 0)
	}
	c.strum.draw(&show)
	since := now.Sub(c.start)
	switch {
	case since < greetingFor:
		greet(&show, float64(since)/float64(greetingFor))
	case c.hello.IsZero() && since > waitScript:
		waiting(&show, beats)
	}
	if c.m != nil && c.m.StripLedsFromTop {
		for s := 0; s < stripCount; s++ {
			led := show.strip[s*stripLedsEach : (s+1)*stripLedsEach]
			for i, j := 0, len(led)-1; i < j; i, j = i+1, j-1 {
				led[i], led[j] = led[j], led[i]
			}
		}
	}
	var reports [][]byte
	if c.fresh[0] || show.mono != c.sent.mono {
		reports = append(reports, monoReport(&show))
	}
	if c.fresh[1] || show.rgb != c.sent.rgb {
		reports = append(reports, rgbReport(&show))
	}
	if c.fresh[2] || show.strip != c.sent.strip {
		reports = append(reports, stripReport(&show))
	}
	c.sent, c.fresh = show, [3]bool{}
	return reports
}

// resend makes the next frame send every report: after the JAM was plugged in again.
func (c *core) resend(now time.Time) {
	c.fresh = [3]bool{true, true, true}
	c.start = now
	c.dec = newDecoder(c.m)
}

// animate is a colour light's value at a moment, `beats` into the tempo.
func animate(v, anim byte, beats float64) byte {
	if v < 4 || anim == animSolid {
		return v
	}
	hue := v &^ 3
	switch anim {
	case animPulse: // full, then down to dim and back, once a beat
		phase := beats - math.Floor(beats)
		switch {
		case phase < 0.5:
			return hue | 2
		case phase < 0.75:
			return hue | 1
		default:
			return hue
		}
	case animBlink:
		if math.Mod(beats*2, 1) < 0.5 {
			return v
		}
		return 0
	case animFlash:
		if math.Mod(beats*4, 1) < 0.5 {
			return v
		}
		return 0
	case animBreath:
		if math.Mod(beats*2, 1) < 0.5 {
			return hue | 2
		}
		return hue
	}
	return v
}

// setMeters lights the two level meters to a height each (0-8).
func setMeters(l *lights, left, right int) {
	for i := 0; i < meterLeds; i++ {
		l.mono[monoMeterLeft+i], l.mono[monoMeterRight+i] = 0, 0
		if i < left {
			l.mono[monoMeterLeft+i] = 127
		}
		if i < right {
			l.mono[monoMeterRight+i] = 127
		}
	}
}

// greet is the sweep when the JAM is found, before anything else: a band of colour crossing the
// pads from left to right, the meters rising. t runs from 0 to 1. It shows that this program
// has the JAM, whatever the MPC does.
func greet(l *lights, t float64) {
	col := int(t * 10)
	for row := 0; row < 8; row++ {
		for x := 0; x < 8; x++ {
			v := byte(0)
			switch col - x {
			case 0:
				v = colour(hueWhite, 2)
			case 1:
				v = colour(1+(row+x)%16, 2)
			case 2:
				v = colour(1+(row+x)%16, 0)
			}
			l.rgb[rgbPad+row*8+x] = v
		}
	}
	setMeters(l, int(t*9), int(t*9))
}

// waiting is shown while the script has said nothing: the JAM works, the MPC's side doesn't
// (not installed, not signed for this MPC OS, or the MPC software hasn't taken the port).
// Four amber pads in the middle, breathing.
func waiting(l *lights, beats float64) {
	*l = lights{}
	v := colour(hueLightOrange, 2)
	if math.Mod(beats, 1) >= 0.5 {
		v = colour(hueLightOrange, 0)
	}
	for _, i := range []int{27, 28, 35, 36} {
		l.rgb[rgbPad+i] = v
	}
}

// follower lights a strip after the finger on it, where the script doesn't see the finger (the
// strip's CC goes straight to a Q-Link) or would see it too late.
type follower struct {
	style  byte // 0 none, 1 a bar from the bottom, 2 a dot, 3 a bar from the middle
	colour byte
	level  int // the last place, 1-1023 (or set by the script); 0 none yet
}

const (
	followNone = iota
	followBar
	followDot
	followCentre
)

func (f follower) draw(l *lights, strip int, touched bool) {
	if f.style == followNone {
		return
	}
	led := l.strip[strip*stripLedsEach : (strip+1)*stripLedsEach]
	dim := f.colour&^3 | 0
	at := -1
	if f.level > 0 {
		at = (f.level - 1) * stripLedsEach / stripMax
	}
	for i := range led {
		led[i] = 0
		switch f.style {
		case followBar:
			led[i] = dim
			if i <= at {
				led[i] = f.colour
			}
		case followDot:
			if i == at && touched {
				led[i] = colour(hueWhite, 2)
			} else {
				led[i] = dim
			}
		case followCentre:
			mid := stripLedsEach / 2
			led[i] = dim
			if at >= 0 && (i >= at && i <= mid || i <= at && i >= mid) {
				led[i] = f.colour
			}
		}
	}
}
