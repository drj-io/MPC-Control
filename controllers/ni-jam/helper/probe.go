package main

// The probe: run on an MPC with a JAM plugged in, by someone in front of it. Everything it prints
// goes into the report the installer saves (install.sh --probe), which is all we need back.
//
//	jam-helper probe [-dir FOLDER]
//
//  1. What the JAM is on USB: its descriptors, the HID report descriptor, the driver that has it.
//  2. Learn: it names a control, you press it, it notes the bit that moved. Every bit that is not
//     where jam.go has it is written to FOLDER/jam-map.json, which the helper then uses.
//  3. Lights: it lights the JAM in a few ways and asks what you see.
//
// The helper must not be running meanwhile (only one program can have the JAM): the installer
// stops it first and starts it again after.

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

type prober struct {
	in      *bufio.Reader
	dev     jamDevice
	reports chan []byte
	failed  chan error
	answers []string
	m       jamMap
}

func (p *prober) say(format string, args ...any) { fmt.Printf(format+"\n", args...) }

// ask prints a question and returns the answer line (lower case, trimmed).
func (p *prober) ask(question string) string {
	fmt.Printf("%s ", question)
	line, _ := p.in.ReadString('\n')
	line = strings.TrimSpace(line)
	p.answers = append(p.answers, fmt.Sprintf("%s -> %q", question, line))
	return strings.ToLower(line)
}

func yes(answer string) bool { return strings.HasPrefix(answer, "y") }

func runProbe(dir string) error {
	p := &prober{in: bufio.NewReader(os.Stdin)}
	p.say("== Maschine JAM probe (jam-helper %s)", version)
	p.say("time: %s", time.Now().Format(time.RFC3339))
	if b, err := os.ReadFile("/proc/device-tree/model"); err == nil {
		p.say("MPC: %s", strings.TrimRight(string(b), "\x00\n"))
	}
	if b, err := os.ReadFile("/proc/sys/kernel/osrelease"); err == nil {
		p.say("kernel: %s", strings.TrimSpace(string(b)))
	}

	jam := findJam()
	if jam == "" {
		p.say("\nNo JAM found on USB (looked for %s:%s). Is it plugged straight into the MPC?", jamVendor, jamProduct)
		p.say("USB devices seen:")
		vendors, _ := filepath.Glob("/sys/bus/usb/devices/*/idVendor")
		for _, v := range vendors {
			d := filepath.Dir(v)
			p.say("  %s:%s %s %s", readTrimmed(v), readTrimmed(d+"/idProduct"), readTrimmed(d+"/manufacturer"), readTrimmed(d+"/product"))
		}
		return fmt.Errorf("no JAM")
	}
	p.say("\n== 1. USB")
	for _, f := range []string{"manufacturer", "product", "serial", "version", "speed", "bMaxPower", "bNumInterfaces", "bcdDevice"} {
		value := readTrimmed(filepath.Join(jam, f))
		if f == "serial" && len(value) > 4 { // not needed whole
			value = "…" + value[len(value)-4:]
		}
		p.say("%-15s %s", f+":", value)
	}
	p.say("%-15s %s", "driver:", interfaceDriver(jam))
	ifaces, _ := filepath.Glob(jam + "/" + filepath.Base(jam) + ":*")
	for _, iface := range ifaces {
		p.say("interface %s: class %s/%s, endpoints:", filepath.Base(iface), readTrimmed(iface+"/bInterfaceClass"), readTrimmed(iface+"/bInterfaceSubClass"))
		eps, _ := filepath.Glob(iface + "/ep_*")
		for _, ep := range eps {
			p.say("  %s %s %s max %s interval %s", filepath.Base(ep), readTrimmed(ep+"/type"), readTrimmed(ep+"/direction"),
				readTrimmed(ep+"/wMaxPacketSize"), readTrimmed(ep+"/interval"))
		}
		if descs, _ := filepath.Glob(iface + "/*/report_descriptor"); len(descs) > 0 {
			if b, err := os.ReadFile(descs[0]); err == nil {
				p.say("  HID report descriptor (%d bytes):", len(b))
				for at := 0; at < len(b); at += 32 {
					end := min(at+32, len(b))
					p.say("    %x", b[at:end])
				}
			}
		}
	}

	dev, err := openJam(jam)
	if err != nil {
		p.say("\nCould not take the JAM: %v", err)
		p.say("(Is the helper still running? sh jam-helper.sh stop, in the JAM's folder.)")
		return err
	}
	p.dev = dev
	defer dev.close()
	p.say("opened: %s", dev)
	p.reports, p.failed = make(chan []byte, 256), make(chan error, 1)
	go func() {
		for {
			r, err := dev.read()
			if err != nil {
				p.failed <- err
				return
			}
			if r != nil {
				p.reports <- r
			}
		}
	}()
	// The JAM sends its state when it is first read; let that pass.
	p.drain(300 * time.Millisecond)

	if err := p.learn(); err != nil {
		return err
	}
	p.lights()

	p.say("\n== Result")
	if p.m.empty() {
		p.say("The JAM matches the layout the helper has built in.")
		os.Remove(filepath.Join(dir, mapFileName))
	} else {
		path := filepath.Join(dir, mapFileName)
		if err := p.m.save(path); err != nil {
			p.say("corrections found but not saved (%v): %s", err, p.m.String())
		} else {
			p.say("Corrections saved to %s, which the helper now uses: %s", path, p.m.String())
		}
	}
	p.say("\nAnswers:")
	for _, a := range p.answers {
		p.say("  %s", a)
	}
	var off lights
	for _, r := range [][]byte{monoReport(&off), rgbReport(&off), stripReport(&off)} {
		dev.write(r)
	}
	p.say("\nThank you! That's the whole probe.")
	return nil
}

func (p *prober) drain(d time.Duration) {
	deadline := time.After(d)
	for {
		select {
		case <-p.reports:
		case <-deadline:
			return
		}
	}
}

// waitFor reads reports until one shows what `found` looks for, or the time runs out.
func (p *prober) waitFor(found func([]byte) bool, limit time.Duration) (bool, error) {
	deadline := time.After(limit)
	for {
		select {
		case r := <-p.reports:
			if found(r) {
				return true, nil
			}
		case err := <-p.failed:
			return false, err
		case <-deadline:
			return false, nil
		}
	}
}

// learn asks for controls one at a time.
func (p *prober) learn() error {
	p.say("\n== 2. Controls")
	p.say("I'll name a control; press it once and let go. If nothing happens within 15 seconds I")
	p.say("move on (write down which one, then). Strips and the encoder come last.")
	type ask struct {
		label, name string // what is asked for; its name in jam-map.json
		bit         int
	}
	asks := []ask{}
	for _, c := range controls {
		if c.bit == bitEncTouch { // touched by every encoder question; and it has no label
			continue
		}
		asks = append(asks, ask{c.name, c.name, c.bit})
	}
	asks = append(asks, ask{"SCENE 1", "SCENE 1", bitScene}, ask{"SCENE 8", "SCENE 8", bitScene + 7},
		ask{"GROUP A", "GROUP A", bitGroup}, ask{"GROUP H", "GROUP H", bitGroup + 7},
		ask{"PAD 1 (top left)", "PAD 1", bitPad}, ask{"PAD 8 (top right)", "PAD 8", bitPad + 7},
		ask{"PAD 57 (bottom left)", "PAD 57", bitPad + 56}, ask{"PAD 64 (bottom right)", "PAD 64", bitPad + 63})
	var previous [buttonsLen - 2]byte // nothing is held at the start
	have := true
	for _, a := range asks {
		fmt.Printf("  press %-24s", a.label+":")
		var got = -1
		ok, err := p.waitFor(func(r []byte) bool {
			if r[0] != reportButtons || len(r) < buttonsLen {
				return false
			}
			var now [buttonsLen - 2]byte
			copy(now[:], r[2:buttonsLen])
			defer func() { previous, have = now, true }()
			if !have {
				return false
			}
			for i := range now {
				went := now[i] &^ previous[i]
				for b := 0; b < 8; b++ {
					bit := i*8 + b
					if went&(1<<b) != 0 && bit != bitEncTouch {
						got = bit
						return true
					}
				}
			}
			return false
		}, 15*time.Second)
		if err != nil {
			fmt.Println()
			return fmt.Errorf("the JAM stopped answering: %w", err)
		}
		switch {
		case !ok:
			fmt.Println("nothing (skipped)")
		case got == a.bit:
			fmt.Printf("bit %d, as expected\n", got)
		default:
			fmt.Printf("bit %d, NOT %d as built in: noted\n", got, a.bit)
			if p.m.Bits == nil {
				p.m.Bits = map[string]int{}
			}
			p.m.Bits[a.name] = got
		}
		p.drain(250 * time.Millisecond) // the release
	}

	fmt.Printf("  turn the ENCODER clockwise a few clicks: ")
	first, last := -1, -1
	moves := 0
	p.waitFor(func(r []byte) bool {
		if r[0] != reportButtons || len(r) < 2 {
			return false
		}
		n := int(r[1] & 0x0F)
		if first < 0 {
			first = n
		} else if n != last {
			moves++
		}
		last = n
		return moves >= 3
	}, 15*time.Second)
	switch {
	case moves < 3:
		fmt.Println("not enough movement (skipped)")
	default:
		d := (last-first+24)%16 - 8
		if d > 0 {
			fmt.Printf("counts up (%d to %d), as expected\n", first, last)
		} else {
			fmt.Printf("counts DOWN (%d to %d): noted\n", first, last)
			p.m.EncoderReversed = true
		}
	}

	fmt.Printf("  slide one finger up STRIP 1, from the bottom to the top: ")
	start, end := 0, 0
	p.waitFor(func(r []byte) bool {
		if r[0] != reportStrips || len(r) < stripsLen {
			return false
		}
		pos := (int(r[4])&0x03)<<8 | int(r[3])
		if pos == 0 {
			return start != 0 && end != 0 && abs(end-start) > 200
		}
		if start == 0 {
			start = pos
		}
		end = pos
		return false
	}, 15*time.Second)
	switch {
	case start == 0 || abs(end-start) <= 200:
		fmt.Println("not enough movement (skipped)")
	case end > start:
		fmt.Printf("%d to %d: counts from the bottom, as expected\n", start, end)
	default:
		fmt.Printf("%d to %d: counts from the TOP: noted\n", start, end)
		p.m.StripsFromTop = true
	}

	fmt.Printf("  now hold STRIP 8 with two fingers, apart: ")
	two := false
	p.waitFor(func(r []byte) bool {
		if r[0] != reportStrips || len(r) < stripsLen {
			return false
		}
		at := 1 + 6*7
		f1 := (int(r[at+3])&0x03)<<8 | int(r[at+2])
		f2 := (int(r[at+5])&0x03)<<8 | int(r[at+4])
		if f1 != 0 && f2 != 0 {
			two = true
			fmt.Printf("two fingers seen (%d and %d)\n", f1, f2)
			return true
		}
		return false
	}, 15*time.Second)
	if !two {
		fmt.Println("only one finger seen")
	}
	p.drain(500 * time.Millisecond)
	return nil
}

func abs(x int) int {
	if x < 0 {
		return -x
	}
	return x
}

// lights shows patterns and asks about them.
func (p *prober) lights() {
	p.say("\n== 3. Lights")
	p.say("Answer y or n, or describe what you see in a few words, then Enter.")
	show := func(l *lights) {
		for _, r := range [][]byte{monoReport(l), rgbReport(l), stripReport(l)} {
			p.dev.write(r)
		}
	}
	var l lights
	for i := 0; i < 64; i++ {
		l.rgb[rgbPad+i] = colour(hueRed, 2)
	}
	show(&l)
	p.ask("Are all 64 pads red (and nothing else lit)?")

	l = lights{}
	for row := 0; row < 8; row++ {
		for col := 0; col < 8; col++ {
			hue := 1 + col
			if row >= 4 {
				hue = 9 + col
			}
			l.rgb[rgbPad+row*8+col] = colour(hue, row%4)
		}
	}
	show(&l)
	p.say("The pads now show 16 colours, each in 4 brightnesses getting brighter downwards.")
	p.say("Top half, left to right: red, orange, light orange, warm yellow, yellow, lime, green, mint.")
	p.say("Bottom half: cyan, turquoise, blue, plum, violet, purple, magenta, fuchsia.")
	p.ask("Is that roughly what you see (and can you tell all 4 brightnesses apart)?")

	l = lights{}
	for i := 0; i < 8; i++ {
		l.rgb[rgbScene+i] = colour(hueBlue, 2)
		l.rgb[rgbGroup+i] = colour(hueGreen, 2)
	}
	show(&l)
	p.ask("Are the 8 scene buttons (1-8) blue and the 8 group buttons (A-H) green?")

	l = lights{}
	for s := 0; s < stripCount; s++ {
		l.strip[s*stripLedsEach] = colour(hueWhite, 2)
		l.strip[s*stripLedsEach+1] = colour(hueRed, 2)
	}
	show(&l)
	switch a := p.ask("On each strip one light is white with a red one beside it. Is the white one at the BOTTOM?"); {
	case strings.HasPrefix(a, "n"):
		p.m.StripLedsFromTop = true
	}

	l = lights{}
	for _, c := range controls {
		if c.mono >= 0 {
			l.mono[c.mono] = 127
		}
	}
	show(&l)
	p.ask("Are all the labelled buttons lit (all but the pads, scenes and groups)? Name any that aren't.")

	for _, level := range []byte{4, 16, 48, 127} {
		l = lights{}
		for _, c := range controls {
			if c.mono >= 0 {
				l.mono[c.mono] = level
			}
		}
		show(&l)
		p.ask(fmt.Sprintf("Brightness %d of 127: lit at all? Dim, medium or bright?", level))
	}

	l = lights{}
	l.mono[monoMeterLeft] = 127
	l.mono[monoMeterRight+7] = 127
	show(&l)
	p.ask("The level meters: is the LEFT one lit at the bottom and the RIGHT one at the top?")
}
