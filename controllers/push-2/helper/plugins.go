package main

// The MPC's instruments, for the Push 2 script's own list of plugins. The MPC gives a
// controller script no list of its plugins, and a script can't look at the MPC's disk. This
// program can: each of the MPC's plugins is a folder there,
//
//	<root>/<maker> - MPC - <name>/Presets/000-<preset>.xpl
//
// and each preset file names its plugin in its first lines:
//
//	<PLUGIN name="Hype" format="MPC" category="Synth" manufacturer="AIR Music Technology"
//	        ... isInstrument="1" .../>
//
// So the instruments are listed from those folders, each with its first preset file, and the
// list is left where the script can read it (pluginsFile, as Lua). The script hands the chosen
// plugin's file to the MPC (mpc.project.Load), which puts that plugin on the current track.
// The folders are only read. Seen on the MPC Live III, MPC OS 3.10.1, 2026-12-11.
//
// Each instrument's presets come with their categories (see presetCategories): the MPC's preset
// files are named "<number>-<category>-<name>.xpl" ("0199-Bass Hard-House Bass.xpl" in Hype),
// and the presets of a category are next to each other.

import (
	"bytes"
	"fmt"
	"html"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
)

const (
	pluginsFile  = "/tmp/push2-plugins.lua"
	pluginsEvery = 2 * time.Minute // how often the folders are looked at again
	presetHead   = 4096            // the plugin is named well within this much of a preset file
)

// pluginRoots are the folders that hold a folder for each plugin: the ones that come with the
// MPC's software, the ones on its own drive, and any on a drive that is plugged in.
var pluginRoots = []string{"/usr/share/Akai/Content/Synths", "/synths/Synths", "/media/*/Synths"}

type instrument struct {
	name, maker, path string
	presets           int        // how many preset files it has
	categories        []category // nil: its presets have no categories
}

// A category of an instrument's presets: its name ("" for presets without one), where its
// first preset is in the MPC's list (counting from 0, in the order of the files' names), that
// preset's file (in the same folder as the instrument's path) and that preset's name.
type category struct {
	name  string
	at    int
	file  string
	first string
}

var (
	pluginTag  = regexp.MustCompile(`(?s)<PLUGIN\s[^>]*>`)
	pluginAttr = regexp.MustCompile(`(\w+)="([^"]*)"`)
)

// presetPlugin reads the plugin a preset file is for from the start of the file. An instrument
// is what the file calls one and that takes no audio in: the MPC's AIR Pitch Shifter, an
// effect, is called an instrument in its preset files (seen 2026-12-11), with two inputs.
func presetPlugin(head []byte) (name, maker string, isInstrument, ok bool) {
	tag := pluginTag.Find(head)
	if tag == nil {
		return "", "", false, false
	}
	called, inputs := false, "0"
	for _, m := range pluginAttr.FindAllSubmatch(tag, -1) {
		value := html.UnescapeString(string(m[2]))
		switch string(m[1]) {
		case "name":
			name = value
		case "manufacturer":
			maker = value
		case "isInstrument":
			called = value == "1"
		case "numInputs":
			inputs = value
		}
	}
	return name, maker, called && inputs == "0", name != ""
}

// forPluginTrack says whether an instrument is one for a plugin track. The parts of the MPC's
// drum synth ("DrumSynth:Kick"...) are instruments too, but they belong to drum tracks: the
// MPC's own list of plugins for a plugin track leaves them out.
func forPluginTrack(name string) bool { return !strings.HasPrefix(name, "DrumSynth") }

// presetFiles are the names of the preset files of a plugin's folder, as the MPC orders them
// (by name).
func presetFiles(folder string) []string {
	entries, err := os.ReadDir(filepath.Join(folder, "Presets")) // sorted by name
	if err != nil {
		return nil
	}
	var files []string
	for _, e := range entries {
		if !e.IsDir() && strings.EqualFold(filepath.Ext(e.Name()), ".xpl") {
			files = append(files, e.Name())
		}
	}
	return files
}

var presetNumber = regexp.MustCompile(`^\d+-`)

// presetName splits a preset file's name into its category and the preset's name:
// "0199-Bass Hard-House Bass.xpl" is "Bass Hard" and "House Bass", "0000-Almighty.xpl" has no
// category. The numbers have gaps (Fabric goes from 0183 to 0200), so a preset's place in the
// MPC's list is where its file is among the others, not its number.
func presetName(file string) (cat, name string) {
	name = strings.TrimSuffix(file, filepath.Ext(file))
	if loc := presetNumber.FindStringIndex(name); loc != nil {
		name = name[loc[1]:]
		if c, rest, ok := strings.Cut(name, "-"); ok && c != "" && rest != "" {
			return c, rest
		}
	}
	return "", name
}

// presetCategories are the runs of presets with the same category, in order. An instrument has
// none (nil) unless at least two categories cover at least half of its presets: in one whose
// files are named without categories, a name with a dash in it ("0003-Lo-Fi Keys.xpl") is not a
// category of its own.
func presetCategories(files []string) []category {
	var runs []category
	named, names := 0, map[string]bool{}
	for i, file := range files {
		cat, name := presetName(file)
		if cat != "" {
			named++
			names[cat] = true
		}
		if len(runs) == 0 || runs[len(runs)-1].name != cat {
			runs = append(runs, category{cat, i, file, name})
		}
	}
	if len(names) < 2 || 2*named < len(files) {
		return nil
	}
	return runs
}

func readHead(path string, n int) []byte {
	f, err := os.Open(path)
	if err != nil {
		return nil
	}
	defer f.Close()
	buf := make([]byte, n)
	got, _ := f.Read(buf)
	return buf[:got]
}

// findInstruments lists the instruments under the roots (patterns, as filepath.Glob takes
// them), by name. A plugin found twice is listed once, from the root named first.
func findInstruments(roots []string) []instrument {
	var found []instrument
	seen := map[string]bool{}
	for _, pattern := range roots {
		dirs, _ := filepath.Glob(pattern)
		sort.Strings(dirs)
		for _, root := range dirs {
			folders, err := os.ReadDir(root)
			if err != nil {
				continue
			}
			for _, folder := range folders {
				files := presetFiles(filepath.Join(root, folder.Name()))
				if len(files) == 0 {
					continue
				}
				preset := filepath.Join(root, folder.Name(), "Presets", files[0])
				name, maker, isInstrument, ok := presetPlugin(readHead(preset, presetHead))
				if !ok || !isInstrument || !forPluginTrack(name) || seen[name] {
					continue
				}
				seen[name] = true
				found = append(found, instrument{name, maker, preset, len(files), presetCategories(files)})
			}
		}
	}
	sort.SliceStable(found, func(i, j int) bool {
		a, b := strings.ToLower(found[i].name), strings.ToLower(found[j].name)
		return a < b || (a == b && found[i].name < found[j].name)
	})
	return found
}

// luaString writes s as a Lua string. Lua reads what is between the quotes as bytes, so only
// the quote, the backslash and what is not printable need writing another way.
func luaString(s string) string {
	var b strings.Builder
	b.WriteByte('"')
	for i := 0; i < len(s); i++ {
		switch c := s[i]; {
		case c == '"' || c == '\\':
			b.WriteByte('\\')
			b.WriteByte(c)
		case c < 0x20 || c == 0x7f:
			fmt.Fprintf(&b, "\\%03d", c)
		default:
			b.WriteByte(c)
		}
	}
	b.WriteByte('"')
	return b.String()
}

// pluginsLua is the list as the script reads it: Lua that returns a table.
func pluginsLua(list []instrument) []byte {
	var b bytes.Buffer
	b.WriteString("-- The MPC's instruments, listed by the Push 2's display helper for the Push 2 script.\nreturn {\n")
	for _, p := range list {
		fmt.Fprintf(&b, "  { name = %s, maker = %s, path = %s, presets = %d", luaString(p.name), luaString(p.maker), luaString(p.path), p.presets)
		if len(p.categories) > 0 {
			b.WriteString(", categories = {\n")
			for _, c := range p.categories {
				fmt.Fprintf(&b, "    { name = %s, at = %d, file = %s, first = %s },\n", luaString(c.name), c.at, luaString(c.file), luaString(c.first))
			}
			b.WriteString("  }")
		}
		b.WriteString(" },\n")
	}
	b.WriteString("}\n")
	return b.Bytes()
}

// keepPlugins writes the list, and again whenever the folders have something else in them
// (a plugin installed, a drive plugged in), until stop is closed.
func keepPlugins(stop <-chan struct{}) {
	var written []byte
	for {
		list := findInstruments(pluginRoots)
		if text := pluginsLua(list); !bytes.Equal(text, written) {
			err := os.WriteFile(pluginsFile+".new", text, 0o644)
			if err == nil {
				err = os.Rename(pluginsFile+".new", pluginsFile)
			}
			if err != nil {
				fmt.Println("plugins: the list could not be written:", err)
			} else {
				written = text
				fmt.Printf("plugins: %d instruments listed in %s\n", len(list), pluginsFile)
			}
		}
		select {
		case <-stop:
			return
		case <-time.After(pluginsEvery):
		}
	}
}

// printPlugins is "push2-helper plugins": the list as the script would be given it, to check
// on an MPC what is found.
func printPlugins() error {
	_, err := os.Stdout.Write(pluginsLua(findInstruments(pluginRoots)))
	return err
}
