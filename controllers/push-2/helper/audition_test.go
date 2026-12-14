package main

import (
	"bytes"
	"image/color"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestAuditionSource(t *testing.T) {
	places := []browsePlace{{"Internal", "/nvme"}, {"Factory tracks", "/usr/share/Akai/SME0/Factory Tracks"}}
	for _, ok := range []string{"/nvme/Kits/Snare.wav", "/media/Drive/a b/Kick.AIF", "/usr/share/Akai/SME0/Factory Tracks/x/Hat.mp3"} {
		if err := auditionSource(ok, places, "/media"); err != nil {
			t.Errorf("%s: %v", ok, err)
		}
	}
	for _, bad := range []string{
		"Kits/Snare.wav",                          // not a whole path
		"/nvme/Kits/../../etc/Snare.wav",          // not clean
		"/nvme/Kits/Trap.xtd",                     // not a sample
		"/nvme/Project.xpj",                       // a project, above all
		"/etc/Snare.wav",                          // not a place Browse lists
		"/nvme/Push 2 Preview/Push 2 Preview.wav", // the preview folder itself
	} {
		if err := auditionSource(bad, places, "/media"); err == nil {
			t.Errorf("%s must be refused", bad)
		}
	}
}

func TestPutAudition(t *testing.T) {
	dir := t.TempDir()
	defer func(d string) { auditionDir = d }(auditionDir)
	auditionDir = filepath.Join(dir, "Push 2 Preview")
	src := filepath.Join(dir, "Snare.WAV")
	if err := os.WriteFile(src, []byte("RIFF sample"), 0o644); err != nil {
		t.Fatal(err)
	}
	// A silence first: the folder is made, with one file.
	got, err := putAudition("-")
	if err != nil || filepath.Base(got) != "Push 2 Preview.wav" {
		t.Fatalf("silence: %q, %v", got, err)
	}
	if data, _ := os.ReadFile(got); !bytes.HasPrefix(data, []byte("RIFF")) || len(data) != 44+2205*4 {
		t.Errorf("the silence is not a WAV of 2205 frames: %d bytes", len(data))
	}
	// A sample of another ending takes its place: still one file.
	if err := os.WriteFile(filepath.Join(dir, "Hat.aif"), []byte("FORM sample"), 0o644); err != nil {
		t.Fatal(err)
	}
	got, err = putAudition(filepath.Join(dir, "Hat.aif"))
	if err != nil || filepath.Base(got) != "Push 2 Preview.aif" {
		t.Fatalf("aif: %q, %v", got, err)
	}
	got, err = putAudition(src)
	if err != nil || filepath.Base(got) != "Push 2 Preview.wav" {
		t.Fatalf("wav: %q, %v", got, err)
	}
	names, _ := os.ReadDir(auditionDir)
	if len(names) != 1 || names[0].Name() != "Push 2 Preview.wav" {
		t.Errorf("the folder should hold the one file, has %v", names)
	}
	// Its access time is in the past until the MPC reads it (here: the test, next).
	if auditionRead(got) {
		t.Error("a file just put there counts as read")
	}
	if data, _ := os.ReadFile(got); string(data) != "RIFF sample" {
		t.Errorf("the copy reads %q", data)
	}
	if err := os.Chtimes(got, time.Now(), time.Now()); err != nil {
		t.Fatal(err)
	}
	if !auditionRead(got) {
		t.Error("a read is not seen")
	}
	// A file that is too long, or not there, leaves no part behind.
	if _, err := putAudition(filepath.Join(dir, "missing.wav")); err == nil {
		t.Error("a missing file should fail")
	}
	names, _ = os.ReadDir(auditionDir)
	if len(names) != 1 {
		t.Errorf("a failed copy left %v", names)
	}
}

func TestBrowserLook(t *testing.T) {
	screen := func(play, row color.RGBA) func(x, y int) color.RGBA {
		return func(x, y int) color.RGBA {
			switch [2]int{x, y} {
			case browserPlayAt:
				return play
			case browserRowAt:
				return row
			}
			return browserDark
		}
	}
	play, row := browserLook(screen(browserLit, browserDark))
	if play == nil || !*play || row == nil || *row {
		t.Errorf("▶ on, no row: got %s, %s", luaBool(play), luaBool(row))
	}
	play, row = browserLook(screen(browserDark, browserLit))
	if play == nil || *play || row == nil || !*row {
		t.Errorf("▶ off, the row chosen: got %s, %s", luaBool(play), luaBool(row))
	}
	play, row = browserLook(screen(color.RGBA{220, 40, 60, 255}, color.RGBA{120, 120, 120, 255}))
	if play != nil || row != nil {
		t.Errorf("another screen must read as unknown: got %s, %s", luaBool(play), luaBool(row))
	}
}

func TestAuditionLua(t *testing.T) {
	yes, no := true, false
	if got := string(auditionLua(7, nil, &no, &yes, true)); !strings.HasSuffix(got, "return { id = 7, ok = true, play = false, row = true, read = true }\n") {
		t.Errorf("got %q", got)
	}
	got := string(auditionLua(8, os.ErrNotExist, nil, nil, false))
	if !strings.Contains(got, `return { id = 8, ok = false, failed = "file does not exist", play = nil, row = nil, read = false }`) {
		t.Errorf("got %q", got)
	}
}
