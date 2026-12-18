package main

// The simulator: a JAM in a web browser, for working on the JAM's side of things without one.
//
//	jam-helper sim [-listen 127.0.0.1:8740]
//
// The page (sim/index.html, inside this program) draws a JAM. Pressing its buttons, turning its
// encoder and sliding its strips sends the same input reports a JAM sends, and the light
// reports this program writes are drawn on it, byte for byte. Everything else is the real thing:
// the decoding, the MIDI ports, the script, the MPC. So the whole JAM can be tried on an MPC with
// no JAM, and someone with a JAM can open the page beside it to see where the two differ.
//
// It listens on 127.0.0.1 only: nobody else on the network can reach it. From a computer, go
// through SSH: deploy.sh --sim does (ssh -L 8740:127.0.0.1:8740 root@<mpc>).
//
//	GET  /         the page
//	GET  /lights   the light reports, as server-sent events: "data: <report in hex>"
//	POST /input    an input report, in hex
//	POST /plug     "1" plugs the simulated JAM in, "0" pulls it out
//	GET  /state    whether it is plugged in

import (
	_ "embed"
	"encoding/hex"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"
)

//go:embed sim/index.html
var simPage []byte

type simJam struct {
	mu      sync.Mutex
	plugged bool
	session int             // counts plug-ins; a device of an old one is gone
	input   chan []byte     // reports from the page
	shown   map[byte][]byte // the last report of each kind written
	watch   map[chan []byte]bool
}

func newSim() *simJam {
	return &simJam{plugged: true, input: make(chan []byte, 256), shown: map[byte][]byte{}, watch: map[chan []byte]bool{}}
}

// simDevice is one plug-in of the simulated JAM.
type simDevice struct {
	s       *simJam
	session int
}

func (s *simJam) find() func() (jamDevice, error) {
	served := -1
	return func() (jamDevice, error) {
		s.mu.Lock()
		defer s.mu.Unlock()
		if !s.plugged || served == s.session {
			return nil, nil
		}
		served = s.session
		return &simDevice{s: s, session: s.session}, nil
	}
}

func (d *simDevice) String() string { return "simulated JAM (jam-helper sim)" }

func (d *simDevice) gone() bool {
	d.s.mu.Lock()
	defer d.s.mu.Unlock()
	return !d.s.plugged || d.s.session != d.session
}

func (d *simDevice) read() ([]byte, error) {
	if d.gone() {
		return nil, errGone
	}
	select {
	case r := <-d.s.input:
		return r, nil
	case <-time.After(readTimeoutSim):
		return nil, nil
	}
}

const readTimeoutSim = 200 * time.Millisecond

func (d *simDevice) write(report []byte) error {
	if d.gone() {
		return errGone
	}
	d.s.show(report)
	return nil
}

func (d *simDevice) close() {}

func (s *simJam) show(report []byte) {
	s.mu.Lock()
	defer s.mu.Unlock()
	r := append([]byte(nil), report...)
	s.shown[r[0]] = r
	for w := range s.watch {
		select {
		case w <- r:
		default: // a page that doesn't keep up misses a frame; the next one has everything
		}
	}
}

func (s *simJam) plug(on bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if on && !s.plugged {
		s.session++
	}
	s.plugged = on
	if !on {
		s.shown = map[byte][]byte{}
		for w := range s.watch {
			select {
			case w <- []byte{0}: // "unplugged": the page goes dark
			default:
			}
		}
	}
}

func (s *simJam) handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.Write(simPage)
	})
	mux.HandleFunc("GET /lights", func(w http.ResponseWriter, r *http.Request) {
		flusher, ok := w.(http.Flusher)
		if !ok {
			http.Error(w, "no streaming", http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "text/event-stream")
		w.Header().Set("Cache-Control", "no-store")
		ch := make(chan []byte, 64)
		s.mu.Lock()
		s.watch[ch] = true
		var first [][]byte
		for _, r := range s.shown {
			first = append(first, r)
		}
		s.mu.Unlock()
		defer func() {
			s.mu.Lock()
			delete(s.watch, ch)
			s.mu.Unlock()
		}()
		for _, r := range first {
			fmt.Fprintf(w, "data: %x\n\n", r)
		}
		flusher.Flush()
		keepAlive := time.NewTicker(15 * time.Second)
		defer keepAlive.Stop()
		for {
			select {
			case <-r.Context().Done():
				return
			case rep := <-ch:
				fmt.Fprintf(w, "data: %x\n\n", rep)
				flusher.Flush()
			case <-keepAlive.C:
				fmt.Fprint(w, ": still here\n\n")
				flusher.Flush()
			}
		}
	})
	mux.HandleFunc("POST /input", func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(io.LimitReader(r.Body, 256))
		report, err := hex.DecodeString(strings.TrimSpace(string(body)))
		if err != nil || len(report) == 0 || (report[0] != reportButtons && report[0] != reportStrips) {
			http.Error(w, "not an input report", http.StatusBadRequest)
			return
		}
		select {
		case s.input <- report:
		default:
			http.Error(w, "too many reports at once", http.StatusServiceUnavailable)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})
	mux.HandleFunc("POST /plug", func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(io.LimitReader(r.Body, 8))
		s.plug(strings.TrimSpace(string(body)) == "1")
		w.WriteHeader(http.StatusNoContent)
	})
	mux.HandleFunc("GET /state", func(w http.ResponseWriter, r *http.Request) {
		s.mu.Lock()
		defer s.mu.Unlock()
		fmt.Fprintf(w, `{"plugged":%t}`, s.plugged)
	})
	return mux
}

// serveSim listens on address (which must be on this machine) and serves the page.
func serveSim(s *simJam, address string) error {
	host, _, err := net.SplitHostPort(address)
	if err != nil {
		return err
	}
	if ip := net.ParseIP(host); host != "localhost" && (ip == nil || !ip.IsLoopback()) {
		return fmt.Errorf("-listen %s: the simulator only listens on this machine (127.0.0.1)", address)
	}
	l, err := net.Listen("tcp", address)
	if err != nil {
		return err
	}
	logf("the simulated JAM is at http://%s/ (from a computer: deploy.sh --sim)", address)
	return http.Serve(l, s.handler())
}

// nullMidi stands in for the MPC's MIDI where there is none (sim on a computer): what the JAM
// does goes nowhere, and nothing comes back. Enough to look at the page and the greeting.
type nullMidi struct{ block chan struct{} }

func (nullMidi) open() error              { return nil }
func (nullMidi) close()                   {}
func (nullMidi) send(port, midiMsg) error { return nil }
func (n nullMidi) read() ([]midiMsg, error) {
	<-n.block
	return nil, nil
}
