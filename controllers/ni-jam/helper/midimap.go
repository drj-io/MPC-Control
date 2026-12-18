package main

// The MIDI the helper speaks to the MPC.
//
// "Maschine JAM Control" (to the MPC; the script's input) carries the JAM's controls with the
// numbers NI's own MIDI mode uses (its Bitwig template), so anyone who has mapped a JAM before
// knows them, and the MPC's MIDI Learn can take any control the script leaves alone:
//
//	pads 1-64           notes 22-85, channel 1, from the top left, row by row; the velocity is
//	                    the one the script chose (the JAM's pads only know on and off)
//	scene buttons 1-8   notes 0-7, channel 2
//	group buttons A-H   notes 8-15, channel 2
//	other buttons       a CC each on channel 1, 127 down and 0 up (ccFor)
//	encoder             CC 86, relative: 1-7 clockwise, 121-127 anticlockwise
//	strip 1-8           CC 8-15 the first finger's place, 0-127 bottom to top
//	                    CC 16-23 the second finger's place
//	                    CC 50-57 127 when the first finger lands, 0 when it lifts
//	                    CC 70-77 the same for the second finger
//
// "Maschine JAM Lights" (from the MPC; the script's output) carries sysex for the lights and for
// what the helper plays itself (sysexHeader and the commands below).

// The MIDI clients and ports the helper makes (seq_linux.go). The MPC software names a port
// "<client> <port>": "Maschine JAM Control", "Maschine JAM Lights", "JAM Keys".
const (
	seqMainClient, seqControlPort, seqLightsPort = "Maschine JAM", "Control", "Lights"
	seqKeysClient, seqKeysPort                   = "JAM", "Keys"
)

const (
	chMain, chButtons = 0, 1 // MIDI channels 1 and 2, counted from 0
	padNoteBase       = 22
	sceneNoteBase     = 0
	groupNoteBase     = 8
	ccEncoder         = 86
	ccStripBase       = 8
	ccStrip2Base      = 16
	ccTouchBase       = 50
	ccTouch2Base      = 70
)

// ccFor is the CC of each button that is not a pad, scene or group button.
var ccFor = map[int]byte{
	bitSong: 30, bitStep: 31, bitPadMode: 32, bitNoteRepeat: 33,
	bitUp: 40, bitDown: 41, bitLeft: 42, bitRight: 43,
	bitBrowse: 44, bitPerform: 45, bitNotes: 46, bitLock: 47, bitTune: 48, bitSwing: 49,
	bitMst: 60, bitGrp: 61, bitIn: 62, bitCue: 63,
	bitSelect: 80, bitShift: 81,
	bitEncPush: 87, bitEncTouch: 88,
	bitMacro: 90, bitLevel: 91, bitAux: 92,
	bitClear: 95, bitDuplicate: 96, bitControl: 97, bitAuto: 98,
	bitPageRight: 104, bitPageLeft: 107, bitPlay: 108, bitRec: 109, bitTempo: 110,
	bitSolo: 111, bitMute: 112, bitGrid: 113,
	117: 114, 118: 115, 119: 116,
}

// Sysex from the script: F0 7D 4A 4D <command> <data> F7. 7D is the ID MIDI keeps for
// non-commercial use; "JM" for JAM.
var sysexHeader = []byte{0x7D, 0x4A, 0x4D}

const (
	cmdRGB      = 0x01 // 80 colour values: scenes, pads, groups (as report 0x81)
	cmdStrip    = 0x02 // 88 colour values: the strips' lights (as report 0x82)
	cmdMono     = 0x03 // 53 brightnesses 0-127: buttons and meters (as report 0x80)
	cmdAnim     = 0x04 // 80 ways of showing the colour lights (anim*)
	cmdPart     = 0x05 // <what: 1 colour, 2 strip, 3 mono, 4 anim> <first> <values...>
	cmdTempo    = 0x06 // the tempo x 100, in three 7-bit bytes, high first
	cmdVelocity = 0x10 // <velocity 1-127>: what the pads play at
	cmdKeys     = 0x11 // <on> <channel> <64 notes, 127 for none>: pads play notes on JAM Keys
	cmdStrum    = 0x12 // <on> <channel> <velocity> <colour> <8 x 6 notes, 127 for none>
	cmdFollow   = 0x13 // 8 x <style 0 none, 1 bar, 2 dot, 3 centre> <colour> <level known 0/1> <level 0-127>
	cmdSave     = 0x20 // <slot 0-63> <tracks...>: a LOCK snapshot to keep (snapshots.go)
	cmdForget   = 0x21 // <slot>: forget a snapshot
	cmdHello    = 0x30 // <version...>: the script has started; begin afresh
	cmdMeter    = 0x31 // <left 0-8> <right 0-8>: shorthand for the two level meters
)

const (
	partRGB = 1 + iota
	partStrip
	partMono
	partAnim
)

// How a colour light shows its colour.
const (
	animSolid  = 0
	animPulse  = 1 // dims and brightens once a beat
	animBlink  = 2 // on and off each eighth
	animFlash  = 3 // on and off each sixteenth
	animBreath = 4 // dim and full each half beat, for what is about to happen
)

type midiKind byte

const (
	noteOn midiKind = iota
	noteOff
	controller
	sysex
)

// midiMsg is one MIDI message: a note, a CC or a sysex (data without F0 and F7).
type midiMsg struct {
	kind    midiKind
	channel byte
	number  byte
	value   byte
	data    []byte
}

// toMidi is what a JAM event sends to the MPC on the Control port. Pads use velocity.
func toMidi(e event, velocity byte) []midiMsg {
	switch e.kind {
	case evButton:
		var ch, n byte
		switch {
		case e.bit >= bitPad && e.bit < bitPad+64:
			ch, n = chMain, byte(padNoteBase+e.bit-bitPad)
		case e.bit >= bitScene && e.bit < bitScene+8:
			ch, n = chButtons, byte(sceneNoteBase+e.bit-bitScene)
		case e.bit >= bitGroup && e.bit < bitGroup+8:
			ch, n = chButtons, byte(groupNoteBase+e.bit-bitGroup)
		default:
			cc, ok := ccFor[e.bit]
			if !ok {
				return nil
			}
			v := byte(0)
			if e.down {
				v = 127
			}
			return []midiMsg{{kind: controller, channel: chMain, number: cc, value: v}}
		}
		if !e.down {
			return []midiMsg{{kind: noteOff, channel: ch, number: n}}
		}
		v := byte(127)
		if ch == chMain {
			v = velocity
		}
		return []midiMsg{{kind: noteOn, channel: ch, number: n, value: v}}
	case evEncoder:
		d := e.delta
		if d == 0 {
			return nil
		}
		if d > 63 {
			d = 63
		} else if d < -63 {
			d = -63
		}
		return []midiMsg{{kind: controller, channel: chMain, number: ccEncoder, value: byte((d + 128) % 128)}}
	case evStrip:
		place, touch := byte(ccStripBase), byte(ccTouchBase)
		if e.finger == 1 {
			place, touch = ccStrip2Base, ccTouch2Base
		}
		place += byte(e.strip)
		touch += byte(e.strip)
		if e.pos == 0 {
			return []midiMsg{{kind: controller, channel: chMain, number: touch, value: 0}}
		}
		at := midiMsg{kind: controller, channel: chMain, number: place, value: stripCC(e.pos)}
		if e.landed {
			return []midiMsg{{kind: controller, channel: chMain, number: touch, value: 127}, at}
		}
		return []midiMsg{at}
	}
	return nil
}

// stripCC is a finger's place, 1-1023, as 0-127.
func stripCC(pos int) byte {
	if pos <= 1 {
		return 0
	}
	return byte(((pos-1)*127 + (stripMax-1)/2) / (stripMax - 1))
}
