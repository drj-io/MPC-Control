package main

// Hearing a sample from the Push 2's Browse page with the MPC's own audition (push2.lua,
// "Preview"). The MPC software holds the only sound device, so nothing but the MPC can play a
// file. Its Browser does it natively: with its ▶ switch on, it plays the chosen file straight
// from disk, without loading it into the project. So the script parks the MPC's Browser in one
// folder of its own on the internal drive, holding one file, and this program puts the sample
// to be heard into that file. Then the script switches ▶ off and on, and the MPC plays it.
// (Found on an MPC Live III, OS 3.10.1, 2026-12-13: each time ▶ goes on, the MPC reads the
// chosen file afresh from disk.)
//
// The script asks with its state: "audition": an id and a path, which is
//
//	a sample   put it in the folder, as "Push 2 Preview.<its ending>"
//	"-"        put a short silence there (the folder is then the newest on the drive, which
//	           is how the script finds it in the MPC's Browser, sorted by date)
//	""         nothing: only look at the MPC's screen
//
// and the answer is a file in the MPC's memory-only /tmp, as Lua, because loadfile is the one
// way a script can read a file:
//
//	return { id = 7, ok = true, play = false, row = true, read = false }
//
// play: the MPC Browser's ▶ is on; row: its first row is chosen (both read off the MPC's
// screen, and missing when the screen doesn't show the Browser); read: the MPC has read the file
// since it was last put there, i.e. it has played it. The answer is written again when read
// becomes true, for up to auditionWatch after the question.
//
// That a file has been read is told by its access time: after a file is put there, its access
// time is set far into the past, and the drive (exFAT, mounted relatime) sets it to the present
// at the next read. Only samples are ever copied, only from the places Browse lists, and only up
// to auditionMost bytes. Nothing else on the drive is touched.

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"image/color"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const (
	auditionAnswer = "/tmp/push2-audition.lua"
	auditionName   = "Push 2 Preview"
	auditionMost   = 64 << 20 // bytes: a longer file is not copied for a preview
	auditionWatch  = 3 * time.Second
	auditionEvery  = 20 * time.Millisecond
)

// auditionDir is the folder on the MPC's internal drive ("User" in the MPC's Browser).
var auditionDir = "/nvme/" + auditionName

// auditionPast is what the access time is set to after a file is put in the folder: any read
// moves it on. (exFAT keeps dates from 1980.)
var auditionPast = time.Date(1981, 1, 1, 0, 0, 0, 0, time.UTC)

// Audition is the script's question.
type Audition struct {
	ID   int64  `json:"id"`
	Path string `json:"path"`
}

// auditionKinds are the endings of the files the MPC's Browser auditions.
var auditionKinds = map[string]bool{".wav": true, ".aif": true, ".aiff": true, ".mp3": true, ".flac": true, ".ogg": true}

// auditionSource checks a path the script asks to hear: a sample, in one of the places Browse
// lists, and not in the preview folder itself.
func auditionSource(path string, places []browsePlace, drives string) error {
	if !filepath.IsAbs(path) || filepath.Clean(path) != path {
		return errors.New("not a whole path")
	}
	if !auditionKinds[strings.ToLower(filepath.Ext(path))] {
		return errors.New("not a sample")
	}
	if strings.HasPrefix(path, auditionDir+"/") {
		return errors.New("in the preview folder itself")
	}
	inside := strings.HasPrefix(path, drives+"/")
	for _, p := range places {
		inside = inside || strings.HasPrefix(path, p.path+"/")
	}
	if !inside {
		return errors.New("not in a place Browse lists")
	}
	return nil
}

// silence is a WAV file of a twentieth of a second of nothing: 44.1 kHz, 16 bits, stereo.
func silence() []byte {
	const frames = 2205
	data := frames * 4
	var b bytes.Buffer
	b.WriteString("RIFF")
	binary.Write(&b, binary.LittleEndian, uint32(36+data))
	b.WriteString("WAVEfmt ")
	for _, v := range []any{uint32(16), uint16(1), uint16(2), uint32(44100), uint32(44100 * 4), uint16(4), uint16(16)} {
		binary.Write(&b, binary.LittleEndian, v)
	}
	b.WriteString("data")
	binary.Write(&b, binary.LittleEndian, uint32(data))
	b.Write(make([]byte, data))
	return b.Bytes()
}

// putAudition puts the sample (or, for "-", a silence) in the folder as its one file, removing
// a file of another ending that was there, and sets its access time into the past. It returns
// the file's path.
func putAudition(source string) (string, error) {
	if err := os.MkdirAll(auditionDir, 0o755); err != nil {
		return "", err
	}
	ext := ".wav"
	if source != "-" {
		ext = strings.ToLower(filepath.Ext(source))
	}
	target := filepath.Join(auditionDir, auditionName+ext)
	part := filepath.Join(auditionDir, auditionName+".part") // an ending the Browser doesn't list
	err := func() error {
		out, err := os.Create(part)
		if err != nil {
			return err
		}
		defer out.Close()
		if source == "-" {
			_, err = out.Write(silence())
			return err
		}
		in, err := os.Open(source)
		if err != nil {
			return err
		}
		defer in.Close()
		info, err := in.Stat()
		if err != nil {
			return err
		}
		if !info.Mode().IsRegular() {
			return errors.New("not a file")
		}
		if info.Size() > auditionMost {
			return fmt.Errorf("too long to preview (%d MB)", info.Size()>>20)
		}
		_, err = io.Copy(out, in)
		return err
	}()
	if err != nil {
		os.Remove(part)
		return "", err
	}
	if err := os.Rename(part, target); err != nil {
		os.Remove(part)
		return "", err
	}
	// The one file: any other "Push 2 Preview.*" goes (only those, and only in this folder).
	if names, err := os.ReadDir(auditionDir); err == nil {
		for _, e := range names {
			name := e.Name()
			if name != filepath.Base(target) && strings.HasPrefix(name, auditionName+".") && auditionKinds[strings.ToLower(filepath.Ext(name))] {
				os.Remove(filepath.Join(auditionDir, name))
			}
		}
	}
	return target, os.Chtimes(target, auditionPast, time.Now())
}

// auditionRead says whether the file has been read since putAudition (or the last replay).
func auditionRead(path string) bool {
	if path == "" {
		return false
	}
	at, err := accessTime(path)
	return err == nil && at.After(auditionPast.Add(24*time.Hour))
}

// What the MPC's Browser shows, measured on an MPC Live III (OS 3.10.1, 2026-12-13), in pixels of
// the upright screen: its ▶ button (on: a pale blue, off: the dark of the screen) and its first
// row (chosen: the same pale blue).
var (
	browserPlayAt = [2]int{260, 770}
	browserRowAt  = [2]int{800, 334}
	browserLit    = color.RGBA{199, 205, 225, 255}
	browserDark   = color.RGBA{23, 23, 23, 255}
)

func near(a, b color.RGBA) bool {
	d := func(x, y uint8) bool { return x > y+24 || y > x+24 }
	return !d(a.R, b.R) && !d(a.G, b.G) && !d(a.B, b.B)
}

// browserLook reads the ▶ button and the first row through `at` (a pixel of the upright
// screen): each true, false, or unknown (nil) when it is neither colour.
func browserLook(at func(x, y int) color.RGBA) (play, row *bool) {
	read := func(p [2]int) *bool {
		c := at(p[0], p[1])
		lit, dark := near(c, browserLit), near(c, browserDark)
		if lit == dark {
			return nil
		}
		return &lit
	}
	return read(browserPlayAt), read(browserRowAt)
}

// lookAtBrowser reads them off the MPC's screen as it is now.
func lookAtBrowser() (play, row *bool) {
	model, err := os.ReadFile(modelFile)
	if err != nil {
		return nil, nil
	}
	clockwise, err := screenTurn(string(model))
	if err != nil {
		return nil, nil
	}
	s, err := readScreen()
	if err != nil {
		return nil, nil
	}
	defer s.close()
	if s.check() != nil {
		return nil, nil
	}
	return browserLook(func(x, y int) color.RGBA { return s.at(x, y, clockwise) })
}

func luaBool(b *bool) string {
	if b == nil {
		return "nil"
	}
	return fmt.Sprint(*b)
}

// auditionLua is the answer as the script reads it.
func auditionLua(id int64, err error, play, row *bool, read bool) []byte {
	var b bytes.Buffer
	b.WriteString("-- The MPC Browser's preview, as the Push 2's display helper left it for the Push 2 script.\n")
	if err != nil {
		fmt.Fprintf(&b, "return { id = %d, ok = false, failed = %s, play = %s, row = %s, read = false }\n", id, luaString(err.Error()), luaBool(play), luaBool(row))
		return b.Bytes()
	}
	fmt.Fprintf(&b, "return { id = %d, ok = true, play = %s, row = %s, read = %t }\n", id, luaBool(play), luaBool(row), read)
	return b.Bytes()
}

// auditioner answers the script's questions, apart from the drawing: a drive can be slow.
type auditioner struct {
	asked chan Audition
	last  Audition
}

func startAudition(stop <-chan struct{}) *auditioner {
	a := &auditioner{asked: make(chan Audition, 1)}
	go func() {
		var (
			file   string // the file put in the folder last, "" for none yet
			source string // what it is a copy of
			said   string
		)
		say := func(err error) {
			if err != nil && err.Error() != said {
				said = err.Error()
				fmt.Println("audition:", err)
			}
		}
		for {
			var ask Audition
			select {
			case <-stop:
				os.Remove(auditionAnswer)
				return
			case ask = <-a.asked:
			}
			var err error
			switch {
			case ask.Path == "":
			case ask.Path != "-" && ask.Path == source && file != "":
				err = os.Chtimes(file, auditionPast, time.Now()) // the same again: heard again
			default:
				if ask.Path != "-" {
					err = auditionSource(ask.Path, browsePlaces, browseDrives)
				}
				if err == nil {
					var put string
					if put, err = putAudition(ask.Path); err == nil {
						file, source = put, ask.Path
					}
				}
			}
			say(err)
			play, row := lookAtBrowser()
			read := err == nil && auditionRead(file)
			say(writeWhole(auditionAnswer, auditionLua(ask.ID, err, play, row, read)))
			if err != nil || read || ask.Path == "" {
				continue
			}
			// Watch for the MPC's read, until a new question comes.
			until := time.Now().Add(auditionWatch)
			for time.Now().Before(until) {
				select {
				case <-stop:
					os.Remove(auditionAnswer)
					return
				case next := <-a.asked:
					a.asked <- next // to be handled at once, above
					until = time.Now()
					continue
				case <-time.After(auditionEvery):
				}
				if auditionRead(file) {
					play, row = lookAtBrowser()
					say(writeWhole(auditionAnswer, auditionLua(ask.ID, nil, play, row, true)))
					break
				}
			}
		}
	}()
	return a
}

// set takes a new state from the script: a question in it that was not asked before is asked.
func (a *auditioner) set(s *State) {
	if s == nil || !s.Alive || s.Audition == nil || *s.Audition == a.last {
		return
	}
	a.last = *s.Audition
	select {
	case <-a.asked: // an older question nobody is waiting for any more
	default:
	}
	select {
	case a.asked <- a.last:
	default:
	}
}
