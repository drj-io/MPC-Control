package main

// The Maschine JAM, as it is on USB: what each bit of its input reports is, what each byte of its
// light reports lights, and its colours.
//
// The JAM is not a MIDI device. On a computer, NI's own software makes a MIDI port for it; on the
// MPC there is no such software, so this program talks to the JAM's HID interface directly (see
// usb_linux.go) and is its MIDI port (bridge.go).
//
// The layout below was read from two open-source drivers that agree on all of it (shaduzlabs'
// cabl, MIT; styyle14's maschine-jam-linux, a kernel driver, GPL: neither's code is used here,
// only the facts). docs/protocol-ni-jam.md has it as tables. `jam-helper probe` checks it on a
// real JAM and can correct it (jam-map.json, mapfile.go).

const (
	jamVendor  = "17cc"
	jamProduct = "1500"
	jamIface   = 0 // the HID interface; interface 1 is the firmware updater, never touched

	// Input reports.
	reportButtons  = 0x01 // 17 bytes: id, encoder, 15 bytes of button bits
	reportStrips   = 0x02 // 49 bytes: id, 8 strips x (u16 time, u16 finger 1, u16 finger 2)
	buttonsLen     = 17
	stripsLen      = 49
	buttonBits     = 120
	stripCount     = 8
	stripMax       = 1023 // a finger's position is 10 bits; 0 means no finger
	stripLedsEach  = 11
	encoderNibbles = 16

	// Light reports: the id, then one byte for each light.
	reportMono   = 0x80 // the single-colour lights: buttons and the two level meters
	reportRGB    = 0x81 // the colour lights: scene buttons, pads, group buttons
	reportStrip  = 0x82 // the touch strips' lights
	monoCount    = 53
	rgbCount     = 80
	stripLedsAll = stripCount * stripLedsEach // 88

	// Where things are in the colour report.
	rgbScene = 0  // 8 scene buttons
	rgbPad   = 8  // 64 pads, row by row from the top left
	rgbGroup = 72 // 8 group buttons A to H
)

// Bits of the buttons report (report 0x01, bytes 2 to 16, bit n at byte 2+n/8, 1<<(n%8)).
const (
	bitSong       = 0
	bitScene      = 1 // 1-8
	bitStep       = 9
	bitPadMode    = 10
	bitClear      = 11
	bitDuplicate  = 12
	bitUp         = 13
	bitLeft       = 14
	bitRight      = 15
	bitDown       = 16
	bitNoteRepeat = 17
	bitPad        = 18 // 18-81: pads row by row from the top left
	bitGroup      = 82 // 82-89: groups A to H
	bitMst        = 90
	bitGrp        = 91
	bitIn         = 92
	bitCue        = 93
	bitBrowse     = 94
	bitMacro      = 95
	bitLevel      = 96
	bitAux        = 97
	bitControl    = 98
	bitAuto       = 99
	bitPerform    = 100
	bitNotes      = 101
	bitLock       = 102
	bitTune       = 103
	bitSwing      = 104
	bitShift      = 105
	bitPlay       = 106
	bitRec        = 107
	bitPageLeft   = 108
	bitPageRight  = 109
	bitTempo      = 110
	bitGrid       = 111
	bitSolo       = 112
	bitMute       = 113
	bitSelect     = 114
	bitEncTouch   = 115
	bitEncPush    = 116
	// 117 to 119 are not known (perhaps the footswitch): passed on as CC 114 to 116 so that the
	// probe, and anyone curious, can see them.
)

// Indices of the single-colour lights (report 0x80).
const (
	monoSong       = 0
	monoStep       = 1
	monoPadMode    = 2
	monoClear      = 3
	monoDuplicate  = 4
	monoUp         = 5
	monoLeft       = 6
	monoRight      = 7
	monoDown       = 8
	monoNoteRepeat = 9
	monoMst        = 10
	monoGrp        = 11
	monoIn         = 12
	monoCue        = 14
	monoBrowse     = 16
	monoMacro      = 17
	monoLevel      = 18
	monoAux        = 19
	monoControl    = 20
	monoAuto       = 21
	monoPerform    = 22
	monoNotes      = 23
	monoLock       = 24
	monoTune       = 25
	monoSwing      = 26
	monoShift      = 27
	monoPlay       = 28
	monoRec        = 29
	monoPageLeft   = 30
	monoPageRight  = 31
	monoTempo      = 32
	monoGrid       = 33
	monoSolo       = 34
	monoMute       = 35
	monoSelect     = 36
	monoMeterLeft  = 37 // 37-44, from the bottom
	monoMeterRight = 45 // 45-52, from the bottom
	meterLeds      = 8
)

// control is one of the JAM's buttons, as this program names it and passes it on.
type control struct {
	name string
	bit  int
	mono int // its light in report 0x80, or -1 (none, or a colour light)
}

// controls lists every button but the pads, scene and group buttons (which are numbered), in
// the order the probe asks for them. The names are the JAM's own labels.
var controls = []control{
	{"SONG", bitSong, monoSong},
	{"STEP", bitStep, monoStep},
	{"PAD MODE", bitPadMode, monoPadMode},
	{"CLEAR", bitClear, monoClear},
	{"DUPLICATE", bitDuplicate, monoDuplicate},
	{"NOTE REPEAT", bitNoteRepeat, monoNoteRepeat},
	{"UP", bitUp, monoUp},
	{"DOWN", bitDown, monoDown},
	{"LEFT", bitLeft, monoLeft},
	{"RIGHT", bitRight, monoRight},
	{"MST", bitMst, monoMst},
	{"GRP", bitGrp, monoGrp},
	{"IN 1", bitIn, monoIn},
	{"CUE (headphones)", bitCue, monoCue},
	{"BROWSE", bitBrowse, monoBrowse},
	{"MACRO", bitMacro, monoMacro},
	{"LEVEL", bitLevel, monoLevel},
	{"AUX", bitAux, monoAux},
	{"CONTROL", bitControl, monoControl},
	{"AUTO", bitAuto, monoAuto},
	{"PERFORM", bitPerform, monoPerform},
	{"NOTES", bitNotes, monoNotes},
	{"LOCK", bitLock, monoLock},
	{"TUNE", bitTune, monoTune},
	{"SWING", bitSwing, monoSwing},
	{"SHIFT", bitShift, monoShift},
	{"PLAY", bitPlay, monoPlay},
	{"REC", bitRec, monoRec},
	{"PAGE LEFT", bitPageLeft, monoPageLeft},
	{"PAGE RIGHT", bitPageRight, monoPageRight},
	{"TEMPO", bitTempo, monoTempo},
	{"GRID", bitGrid, monoGrid},
	{"SOLO", bitSolo, monoSolo},
	{"MUTE", bitMute, monoMute},
	{"SELECT", bitSelect, monoSelect},
	{"ENCODER TOUCH", bitEncTouch, -1},
	{"ENCODER PUSH", bitEncPush, -1},
}

// The colours of the colour lights. A light's value is hue<<2 | level: hues 1 to 16 are colours,
// 17 is white, and 0 is off. Level 0 is dim, 1 darker than full, 2 full and 3 full and paler.
// The RGB values are how a light looks (cabl's table): the simulator draws them, and
// nearestColour picks from them. The order of the hues is NI's.
const (
	hueRed = 1 + iota
	hueOrange
	hueLightOrange
	hueWarmYellow
	hueYellow
	hueLime
	hueGreen
	hueMint
	hueCyan
	hueTurquoise
	hueBlue
	huePlum
	hueViolet
	huePurple
	hueMagenta
	hueFuchsia
	hueWhite
	hueCount = hueWhite
)

var hueNames = [hueCount + 1]string{"off", "red", "orange", "light orange", "warm yellow", "yellow", "lime",
	"green", "mint", "cyan", "turquoise", "blue", "plum", "violet", "purple", "magenta", "fuchsia", "white"}

// palette is what each colour value looks like, 0 to 71.
var palette = [72][3]byte{
	{0, 0, 0}, {0, 0, 0}, {0, 0, 0}, {0, 0, 0},
	{32, 0, 0}, {64, 0, 0}, {255, 0, 0}, {255, 32, 16},
	{32, 16, 0}, {64, 16, 0}, {255, 32, 0}, {255, 64, 32},
	{32, 48, 8}, {64, 64, 0}, {255, 96, 0}, {255, 128, 48},
	{40, 56, 0}, {64, 96, 0}, {255, 224, 0}, {128, 255, 64},
	{24, 40, 0}, {96, 176, 0}, {96, 255, 0}, {112, 255, 64},
	{16, 40, 0}, {56, 112, 0}, {72, 255, 0}, {64, 255, 64},
	{0, 40, 0}, {0, 96, 0}, {0, 255, 0}, {48, 255, 48},
	{0, 40, 16}, {0, 112, 32}, {0, 255, 48}, {56, 255, 40},
	{0, 40, 40}, {0, 112, 96}, {0, 255, 226}, {64, 255, 255},
	{0, 24, 48}, {0, 64, 112}, {0, 96, 255}, {40, 160, 255},
	{0, 0, 40}, {0, 0, 128}, {0, 0, 255}, {40, 104, 255},
	{8, 0, 44}, {32, 0, 128}, {40, 0, 255}, {48, 88, 255},
	{24, 0, 40}, {72, 0, 128}, {104, 0, 255}, {88, 80, 255},
	{32, 0, 48}, {96, 0, 96}, {255, 0, 128}, {255, 64, 160},
	{32, 0, 16}, {90, 0, 48}, {255, 0, 64}, {255, 40, 104},
	{40, 0, 8}, {112, 0, 16}, {255, 0, 16}, {255, 48, 56},
	{40, 40, 40}, {96, 96, 96}, {226, 226, 226}, {160, 255, 255},
}

func colour(hue, level int) byte { return byte(hue<<2 | level&3) }

// rgbOf is what a colour value looks like; values past the palette are off.
func rgbOf(v byte) [3]byte {
	if int(v) < len(palette) {
		return palette[v]
	}
	return [3]byte{}
}
