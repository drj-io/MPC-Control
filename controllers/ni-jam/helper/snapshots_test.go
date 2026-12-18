package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func seven(v int) (byte, byte) { return byte(v >> 7), byte(v & 0x7F) }

func trackBytesFor(track int, volume, pan float64, sends [4]float64, mute, solo bool) []byte {
	var b []byte
	hi, lo := seven(track)
	b = append(b, hi, lo)
	for _, v := range append([]float64{volume, pan}, sends[:]...) {
		hi, lo := seven(int(v*16383 + 0.5))
		b = append(b, hi, lo)
	}
	flags := byte(0)
	if mute {
		flags |= 1
	}
	if solo {
		flags |= 2
	}
	return append(b, flags)
}

func TestSnapshotsFile(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, snapsFileName)
	s := newSnapshots(path, nil)
	data := append([]byte{5}, trackBytesFor(130, 0.8125, 0.5, [4]float64{0, 0.25, 0, 1}, true, false)...)
	data = append(data, trackBytesFor(1, 0, 1, [4]float64{}, false, true)...)
	if err := s.put(data); err != nil {
		t.Fatal(err)
	}
	if err := s.put([]byte{64, 1, 2}); err == nil {
		t.Fatal("slot 64 was taken")
	}
	if err := s.put([]byte{1, 1, 2}); err == nil {
		t.Fatal("a broken track was taken")
	}
	if err := s.flush(); err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	text := string(b)
	for _, want := range []string{
		"[5] = {",
		"{ track = 130, volume = 0.8125, pan = 0.5, sends = { 0, 0.25, 0, 1 }, mute = true, solo = false },",
		"{ track = 1, volume = 0, pan = 1, sends = { 0, 0, 0, 0 }, mute = false, solo = true },",
	} {
		if !strings.Contains(text, want) {
			t.Errorf("%q not in\n%s", want, text)
		}
	}
	// Read back by a new helper, and kept when another slot is saved.
	s2 := newSnapshots(path, nil)
	s2.load()
	s2.put(append([]byte{9}, trackBytesFor(0, 1, 0, [4]float64{}, false, false)...))
	s2.flush()
	b, _ = os.ReadFile(path)
	if !strings.Contains(string(b), "[5] = {") || !strings.Contains(string(b), "[9] = {") || !strings.Contains(string(b), "track = 130") {
		t.Fatalf("an earlier snapshot was lost:\n%s", b)
	}
	s2.forget(5)
	s2.flush()
	b, _ = os.ReadFile(path)
	if strings.Contains(string(b), "[5] = {") {
		t.Fatalf("forgotten snapshot still there:\n%s", b)
	}
}

func TestSimRoundTrip(t *testing.T) {
	s := newSim()
	server := httptest.NewServer(s.handler())
	defer server.Close()
	find := s.find()
	dev, _ := find()
	if dev == nil {
		t.Fatal("the simulated JAM isn't plugged in at first")
	}
	if again, _ := find(); again != nil {
		t.Fatal("the same plug-in was found twice")
	}
	resp, err := http.Post(server.URL+"/input", "text/plain", strings.NewReader("0100000000000000000000000000000000"))
	if err != nil || resp.StatusCode != http.StatusNoContent {
		t.Fatalf("input: %v %v", err, resp)
	}
	r, err := dev.read()
	if err != nil || len(r) != buttonsLen || r[0] != reportButtons {
		t.Fatalf("read: %x %v", r, err)
	}
	for _, bad := range []string{"zz", "80ff", ""} {
		resp, _ := http.Post(server.URL+"/input", "text/plain", strings.NewReader(bad))
		if resp.StatusCode != http.StatusBadRequest {
			t.Errorf("%q was taken", bad)
		}
	}
	// The page sees the lights written.
	req, _ := http.NewRequest("GET", server.URL+"/lights", nil)
	stream, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer stream.Body.Close()
	time.Sleep(50 * time.Millisecond)
	dev.write([]byte{reportMono, 1, 2})
	buf := make([]byte, 64)
	n, _ := stream.Body.Read(buf)
	if got := string(buf[:n]); !strings.Contains(got, "data: 800102") {
		t.Fatalf("stream: %q", got)
	}
	// Unplugged: the device is gone; plugged in again: a new one is found.
	http.Post(server.URL+"/plug", "text/plain", strings.NewReader("0"))
	if _, err := dev.read(); err != errGone {
		t.Fatalf("after unplugging: %v", err)
	}
	if d, _ := find(); d != nil {
		t.Fatal("found while unplugged")
	}
	http.Post(server.URL+"/plug", "text/plain", strings.NewReader("1"))
	if d, _ := find(); d == nil {
		t.Fatal("not found after plugging in again")
	}
	if err := serveSim(s, "0.0.0.0:0"); err == nil || !strings.Contains(err.Error(), "only listens on this machine") {
		t.Fatalf("listening on every address was allowed: %v", err)
	}
}
