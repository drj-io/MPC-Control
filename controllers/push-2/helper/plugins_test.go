package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// A preset file as the MPC has them: the plugin's tag is broken over lines, with CR LF.
func presetFile(name, maker string, isInstrument bool) string {
	flag := "0"
	if isInstrument {
		flag = "1"
	}
	return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\r\n\r\n<pluginstate>\r\n  <version file=\"1\" date=\"2021-06-23-12-17\"/>\r\n" +
		"  <PLUGIN name=\"" + name + "\" format=\"MPC\" category=\"Synth\" manufacturer=\"" + maker + "\"\r\n" +
		"          version=\"\" file=\"MPC:" + name + "\" uid=\"536d5379\" isInstrument=\"" + flag + "\" fileTime=\"0\"\r\n" +
		"          infoUpdateTime=\"0\" numInputs=\"0\" numOutputs=\"2\" isShell=\"0\"/>\r\n  <state>452.AMjUSEA</state>\r\n</pluginstate>\r\n"
}

func writeFile(t *testing.T, path, text string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestPresetPlugin(t *testing.T) {
	name, maker, isInstrument, ok := presetPlugin([]byte(presetFile("Hype", "AIR Music Technology", true)))
	if !ok || name != "Hype" || maker != "AIR Music Technology" || !isInstrument {
		t.Errorf("an instrument's preset: %q by %q, instrument %v, ok %v", name, maker, isInstrument, ok)
	}
	if _, _, isInstrument, ok := presetPlugin([]byte(presetFile("AIR Reverb", "AIR Music Technology", false))); !ok || isInstrument {
		t.Errorf("an effect's preset: instrument %v, ok %v", isInstrument, ok)
	}
	// An effect that its file calls an instrument: it takes audio in.
	wrong := strings.Replace(presetFile("AIR Pitch Shifter", "Air Music Technology", true), `numInputs="0"`, `numInputs="2"`, 1)
	if _, _, isInstrument, ok := presetPlugin([]byte(wrong)); !ok || isInstrument {
		t.Errorf("an effect called an instrument: instrument %v, ok %v", isInstrument, ok)
	}
	if name, _, _, _ := presetPlugin([]byte(`<PLUGIN name="Rock &amp; Roll &quot;Keys&quot;" isInstrument="1"/>`)); name != `Rock & Roll "Keys"` {
		t.Errorf("a name with XML's escapes reads %q", name)
	}
	for _, text := range []string{"", "not a preset at all", `<PLUGIN name="" isInstrument="1"/>`, `<PLUGIN name="Cut off`} {
		if _, _, _, ok := presetPlugin([]byte(text)); ok {
			t.Errorf("%q should not name a plugin", text)
		}
	}
}

func TestFindInstruments(t *testing.T) {
	dir := t.TempDir()
	builtIn, drive := filepath.Join(dir, "akai", "Synths"), filepath.Join(dir, "media", "Drive", "Synths")
	hype := filepath.Join(drive, "AIR Music Technology - MPC - Hype", "Presets")
	writeFile(t, filepath.Join(hype, "0001-Preview-Staccato.xpl"), presetFile("Hype", "AIR Music Technology", true))
	writeFile(t, filepath.Join(hype, "0000-Almighty.xpl"), presetFile("Hype", "AIR Music Technology", true))
	writeFile(t, filepath.Join(hype, "0000-A note.txt"), "not a preset")
	bassline := filepath.Join(builtIn, "AIR Music Technology - MPC - Bassline", "Presets", "000-Fat Sine.XPL")
	writeFile(t, bassline, presetFile("Bassline", "AIR Music Technology", true))
	writeFile(t, filepath.Join(drive, "WayOutWare - MPC - Odyssey", "Presets", "000-Retro Lead.xpl"), presetFile("Odyssey", "WayOutWare", true))
	// The same plugin on the drive as well: listed once, from the root named first.
	writeFile(t, filepath.Join(drive, "AIR Music Technology - MPC - Bassline", "Presets", "000-Other.xpl"), presetFile("Bassline", "AIR Music Technology", true))
	// Not for a plugin track's list: an effect, a part of the drum synth, a folder without
	// presets, a folder whose presets are not presets, and a file where a folder should be.
	writeFile(t, filepath.Join(builtIn, "AIR Music Technology - MPC - AIR Reverb", "Presets", "000-Init.xpl"), presetFile("AIR Reverb", "AIR Music Technology", false))
	writeFile(t, filepath.Join(builtIn, "AIR Music Technology - MPC - DrumSynthKick", "Presets", "000-Default.xpl"), presetFile("DrumSynth:Kick", "AIR Music Technology", true))
	writeFile(t, filepath.Join(builtIn, "AIR Components", "btn_on.png"), "png")
	writeFile(t, filepath.Join(builtIn, "Broken - MPC - Thing", "Presets", "000-Init.xpl"), "nothing a preset would say")
	writeFile(t, filepath.Join(builtIn, "version.xml"), "<plugincontent/>")

	got := findInstruments([]string{builtIn, filepath.Join(dir, "media", "*", "Synths"), filepath.Join(dir, "none", "Synths")})
	want := []instrument{
		{"Bassline", "AIR Music Technology", bassline, 1, nil},
		{"Hype", "AIR Music Technology", filepath.Join(hype, "0000-Almighty.xpl"), 2, nil},
		{"Odyssey", "WayOutWare", filepath.Join(drive, "WayOutWare - MPC - Odyssey", "Presets", "000-Retro Lead.xpl"), 1, nil},
	}
	if len(got) != len(want) {
		t.Fatalf("found %d instruments, want %d: %+v", len(got), len(want), got)
	}
	for i := range want {
		if fmt.Sprint(got[i]) != fmt.Sprint(want[i]) {
			t.Errorf("instrument %d is %+v, want %+v", i, got[i], want[i])
		}
	}
	// With categories in its files' names: they come with it.
	writeFile(t, filepath.Join(hype, "0002-Preview-Glass.xpl"), presetFile("Hype", "AIR Music Technology", true))
	writeFile(t, filepath.Join(hype, "0005-Bass Hard-Thud.xpl"), presetFile("Hype", "AIR Music Technology", true))
	got = findInstruments([]string{filepath.Join(dir, "media", "*", "Synths")})
	if len(got) != 3 || got[1].presets != 4 || fmt.Sprint(got[1].categories) !=
		"[{ 0 0000-Almighty.xpl Almighty} {Preview 1 0001-Preview-Staccato.xpl Staccato} {Bass Hard 3 0005-Bass Hard-Thud.xpl Thud}]" {
		t.Errorf("Hype with categories: %+v", got)
	}
	if found := findInstruments([]string{filepath.Join(dir, "none")}); len(found) != 0 {
		t.Errorf("no folders: %+v", found)
	}
}

func TestPluginsLua(t *testing.T) {
	text := string(pluginsLua([]instrument{
		{"Hype", "AIR Music Technology", "/synths/Synths/AIR Music Technology - MPC - Hype/Presets/0000-Almighty.xpl", 1529,
			[]category{{"", 0, "0000-Almighty.xpl", "Almighty"}, {"Preview", 1, "0001-Preview-Staccato.xpl", "Staccato"}}},
		{`Say "Hi"`, `Back\slash`, "/media/A\nB/Presets/0.xpl", 1, nil},
	}))
	for _, want := range []string{
		"return {\n",
		`  { name = "Hype", maker = "AIR Music Technology", path = "/synths/Synths/AIR Music Technology - MPC - Hype/Presets/0000-Almighty.xpl", presets = 1529, categories = {` + "\n" +
			`    { name = "", at = 0, file = "0000-Almighty.xpl", first = "Almighty" },` + "\n" +
			`    { name = "Preview", at = 1, file = "0001-Preview-Staccato.xpl", first = "Staccato" },` + "\n" +
			"  } },\n",
		`  { name = "Say \"Hi\"", maker = "Back\\slash", path = "/media/A\010B/Presets/0.xpl", presets = 1 },` + "\n",
	} {
		if !strings.Contains(text, want) {
			t.Errorf("the list lacks %q:\n%s", want, text)
		}
	}
	if !strings.HasSuffix(text, "}\n") {
		t.Errorf("the list does not end as a table:\n%s", text)
	}
	if got := string(pluginsLua(nil)); !strings.HasSuffix(got, "return {\n}\n") {
		t.Errorf("no instruments should be an empty table:\n%s", got)
	}
	if got := luaString("caf\xc3\xa9 \x7f"); got != "\"caf\xc3\xa9 \\127\"" {
		t.Errorf("letters beyond ASCII stay as they are: %s", got)
	}
}

func TestPresetCategories(t *testing.T) {
	for file, want := range map[string]string{
		"0199-Bass Hard-House Bass.xpl":  "Bass Hard|House Bass",
		"0000-Almighty.xpl":              "|Almighty",
		"000-Init.XPL":                   "|Init",
		"0155-Keys-Crystal Pankeys .xpl": "Keys|Crystal Pankeys ",
		"0003-Lo-Fi-Keys.xpl":            "Lo|Fi-Keys",
		"Init.xpl":                       "|Init",
		"0004--Odd.xpl":                  "|-Odd",
		"0005-Dash-.xpl":                 "|Dash-",
	} {
		if cat, name := presetName(file); cat+"|"+name != want {
			t.Errorf("%q: %q and %q, want %q", file, cat, name, want)
		}
	}
	// Fabric's numbers skip from 0183 to 0200: the places are counted, not read.
	cats := presetCategories([]string{"0000-Awakening.xpl", "0001-Preview-A.xpl", "0002-Preview-B.xpl",
		"0183-Pianos-C.xpl", "0200-Electric Pianos-D.xpl", "0201-Electric Pianos-E.xpl", "0300-Init.xpl"})
	if got := fmt.Sprint(cats); got != "[{ 0 0000-Awakening.xpl Awakening} {Preview 1 0001-Preview-A.xpl A} {Pianos 3 0183-Pianos-C.xpl C} "+
		"{Electric Pianos 4 0200-Electric Pianos-D.xpl D} { 6 0300-Init.xpl Init}]" {
		t.Errorf("categories: %s", got)
	}
	// None: no categories at all, only one, or names with dashes among presets without.
	for _, files := range [][]string{
		{"000-Grand.xpl", "001-Upright.xpl"},
		{"000-Init.xpl", "001-Keys-A.xpl", "002-Keys-B.xpl"},
		{"000-Lo-Fi.xpl", "001-Hi-Fi.xpl", "002-Grand.xpl", "003-Upright.xpl", "004-Felt.xpl"},
		nil,
	} {
		if cats := presetCategories(files); cats != nil {
			t.Errorf("%q should have no categories: %v", files, cats)
		}
	}
}
