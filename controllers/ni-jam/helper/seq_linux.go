package main

// The JAM's MIDI ports: clients of the kernel's MIDI sequencer (ALSA, /dev/snd/seq), which is
// where the MPC software finds its MIDI devices. It needs no C library. Adapted from the Push 2
// helper's seq_linux.go (controllers/push-2/helper), which found that the MPC software takes
// every port of every client there as a device, by itself, within a second and a half.
//
// Two clients, so that the MPC sees two devices:
//
//	"Maschine JAM"   port "Control" (readable)  the JAM's controls: the script's input=
//	                 port "Lights"  (writable)  what the script sends back: its output=
//	"JAM"            port "Keys"    (readable)  what the helper plays: the MPC gives it to the
//	                                            current track (no script binds it)
//
// The ports exist only while a JAM is plugged in (open/close), so the MPC software loads the
// script when a JAM arrives and unloads it when the JAM goes; the clients stay.

import (
	"encoding/binary"
	"errors"
	"fmt"
	"sync"
	"syscall"
	"unsafe"
)

const (
	seqDevice    = "/dev/snd/seq"
	seqEventSize = 28 // struct snd_seq_event on 64-bit Linux

	seqNoteOn, seqNoteOff, seqController, seqSysex = 6, 7, 10, 130 // event types

	seqCapRead, seqCapWrite, seqCapSubsRead, seqCapSubsWrite = 1 << 0, 1 << 1, 1 << 5, 1 << 6
	seqTypeMidiGeneric, seqTypeApplication                   = 1 << 1, 1 << 20

	seqQueueDirect    = 253
	seqSubscribers    = 254
	seqUnknown        = 253
	seqFilterUseEvent = 1 << 31
	seqLengthMask     = 3 << 2
	seqLengthVariable = 1 << 2

	seqIoctlClientID   = 0x80045301
	seqIoctlGetClient  = 0xc0bc5310
	seqIoctlSetClient  = 0x40bc5311
	seqIoctlCreatePort = 0xc0a85320
	seqIoctlDeletePort = 0x40a85321

	seqClientInfoSize = 188
	seqPortInfoSize   = 168
)

// struct snd_seq_client_info
type seqClientInfo struct {
	Client      int32
	Type        int32
	Name        [64]byte
	Filter      uint32
	Multicast   [8]byte
	EventFilter [32]byte
	NumPorts    int32
	EventLost   int32
	Card        int32
	Pid         int32
	MidiVersion uint32
	GroupFilter uint32
	_           [48]byte
}

// struct snd_seq_port_info
type seqPortInfo struct {
	Client, Port byte
	Name         [64]byte
	_            [2]byte
	Capability   uint32
	Type         uint32
	MidiChannels int32
	MidiVoices   int32
	SynthVoices  int32
	ReadUse      int32
	WriteUse     int32
	Kernel       uintptr
	Flags        uint32
	TimeQueue    byte
	_            [59]byte
}

var errNoMidi = errors.New("it needs the MPC's MIDI (Linux)")

func seqIoctl(fd int, request uintptr, arg unsafe.Pointer) error {
	for {
		_, _, errno := syscall.Syscall(syscall.SYS_IOCTL, uintptr(fd), request, uintptr(arg))
		if errno == 0 {
			return nil
		}
		if errno != syscall.EINTR {
			return errno
		}
	}
}

type seqClient struct {
	fd     int
	client byte
	mu     sync.Mutex // ports and writes
	ports  map[string]byte
}

func openClient(name string, events []int) (*seqClient, error) {
	if unsafe.Sizeof(seqClientInfo{}) != seqClientInfoSize || unsafe.Sizeof(seqPortInfo{}) != seqPortInfoSize {
		return nil, errNoMidi
	}
	fd, err := syscall.Open(seqDevice, syscall.O_RDWR|syscall.O_CLOEXEC, 0)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", seqDevice, err)
	}
	c := &seqClient{fd: fd, ports: map[string]byte{}}
	fail := func(what string, err error) (*seqClient, error) {
		syscall.Close(fd)
		return nil, fmt.Errorf("%s: %s: %w", seqDevice, what, err)
	}
	var id int32
	if err := seqIoctl(fd, seqIoctlClientID, unsafe.Pointer(&id)); err != nil {
		return fail("client id", err)
	}
	c.client = byte(id)
	var me seqClientInfo
	me.Client = id
	if err := seqIoctl(fd, seqIoctlGetClient, unsafe.Pointer(&me)); err != nil {
		return fail("client info", err)
	}
	me.Name = [64]byte{}
	copy(me.Name[:], name)
	me.Filter |= seqFilterUseEvent
	me.EventFilter = [32]byte{}
	for _, kind := range events {
		me.EventFilter[kind/8] |= 1 << (kind % 8)
	}
	if err := seqIoctl(fd, seqIoctlSetClient, unsafe.Pointer(&me)); err != nil {
		return fail("naming the client", err)
	}
	return c, nil
}

func (c *seqClient) addPort(name string, capability uint32) error {
	c.mu.Lock()
	defer c.mu.Unlock()
	if _, ok := c.ports[name]; ok {
		return nil
	}
	var p seqPortInfo
	p.Client = c.client
	copy(p.Name[:], name)
	p.Capability = capability
	p.Type = seqTypeMidiGeneric | seqTypeApplication
	p.MidiChannels = 16
	if err := seqIoctl(c.fd, seqIoctlCreatePort, unsafe.Pointer(&p)); err != nil {
		return fmt.Errorf("making the port %s: %w", name, err)
	}
	c.ports[name] = p.Port
	return nil
}

func (c *seqClient) removePorts() {
	c.mu.Lock()
	defer c.mu.Unlock()
	for name, n := range c.ports {
		p := seqPortInfo{Client: c.client, Port: n}
		seqIoctl(c.fd, seqIoctlDeletePort, unsafe.Pointer(&p))
		delete(c.ports, name)
	}
}

// send sends a note or CC from a port to whoever is connected to it. Nothing if the port isn't
// there (the JAM went away meanwhile).
func (c *seqClient) send(portName string, m midiMsg) error {
	var ev [seqEventSize]byte
	switch m.kind {
	case noteOn:
		ev[0] = seqNoteOn
		ev[16], ev[17], ev[18] = m.channel, m.number, m.value
	case noteOff:
		ev[0] = seqNoteOff
		ev[16], ev[17] = m.channel, m.number
	case controller:
		ev[0] = seqController
		ev[16] = m.channel
		binary.LittleEndian.PutUint32(ev[20:], uint32(m.number))
		binary.LittleEndian.PutUint32(ev[24:], uint32(m.value))
	default:
		return nil
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	p, ok := c.ports[portName]
	if !ok {
		return nil
	}
	ev[3] = seqQueueDirect
	ev[12], ev[13] = c.client, p
	ev[14], ev[15] = seqSubscribers, seqUnknown
	for {
		_, err := syscall.Write(c.fd, ev[:])
		if err != syscall.EINTR {
			return err
		}
	}
}

// reader reads what is sent to a client's ports, putting sysex that comes in parts together.
type seqReader struct {
	c       *seqClient
	buf     [seqEventSize * 512]byte
	partial []byte
}

// read waits for the next messages sent to the port called `to`. It always sleeps or fails.
func (r *seqReader) read(to string) ([]midiMsg, error) {
	var n int
	for lost := 0; ; {
		var err error
		if n, err = syscall.Read(r.c.fd, r.buf[:]); err == nil {
			break
		} else if err == syscall.ENOSPC && lost < 100 { // messages were lost; carry on
			lost++
		} else if err != syscall.EINTR {
			return nil, err
		}
	}
	r.c.mu.Lock()
	want, ok := r.c.ports[to]
	r.c.mu.Unlock()
	var msgs []midiMsg
	for i := 0; i+seqEventSize <= n; i += seqEventSize {
		ev := r.buf[i : i+seqEventSize]
		var data []byte
		if ev[1]&seqLengthMask == seqLengthVariable {
			length := int(binary.LittleEndian.Uint32(ev[16:]))
			start := i + seqEventSize
			if start+length <= n {
				data = r.buf[start : start+length]
			}
			// Its data follows, filled up to whole events.
			i += (length + seqEventSize - 1) / seqEventSize * seqEventSize
		}
		if !ok || ev[15] != want {
			continue
		}
		switch ev[0] {
		case seqNoteOn:
			msgs = append(msgs, midiMsg{kind: noteOn, channel: ev[16], number: ev[17], value: ev[18]})
		case seqNoteOff:
			msgs = append(msgs, midiMsg{kind: noteOff, channel: ev[16], number: ev[17]})
		case seqController:
			msgs = append(msgs, midiMsg{kind: controller, channel: ev[16], number: byte(binary.LittleEndian.Uint32(ev[20:])),
				value: byte(binary.LittleEndian.Uint32(ev[24:]))})
		case seqSysex:
			if m, done := r.sysex(data); done {
				msgs = append(msgs, m)
			}
		}
	}
	return msgs, nil
}

// sysex adds a part of a sysex; a whole one (F0 ... F7) is returned when its last part comes.
func (r *seqReader) sysex(data []byte) (midiMsg, bool) {
	if len(data) > 0 && data[0] == 0xF0 {
		r.partial = r.partial[:0]
	}
	r.partial = append(r.partial, data...)
	if len(r.partial) > 4096 { // never ends: drop it
		r.partial = r.partial[:0]
		return midiMsg{}, false
	}
	if len(r.partial) == 0 || r.partial[len(r.partial)-1] != 0xF7 {
		return midiMsg{}, false
	}
	m := midiMsg{kind: sysex, data: append([]byte(nil), r.partial...)}
	r.partial = r.partial[:0]
	return m, true
}

// hurry puts the calling thread in the lowest real-time class: ahead of all ordinary work on the
// MPC, behind everything the MPC software runs in real time itself.
func hurry() error {
	const schedFIFO = 1
	priority := int32(1)
	_, _, errno := syscall.Syscall(syscall.SYS_SCHED_SETSCHEDULER, 0, schedFIFO, uintptr(unsafe.Pointer(&priority)))
	if errno != 0 {
		return errno
	}
	return nil
}

// midiPorts is both clients, as the bridge uses them.
type midiPorts struct {
	main, keys *seqClient
	reader     *seqReader
}

func openMidi() (midiIO, error) {
	main, err := openClient(seqMainClient, []int{seqNoteOn, seqNoteOff, seqController, seqSysex})
	if err != nil {
		return nil, err
	}
	keys, err := openClient(seqKeysClient, nil) // nothing can be sent to it: its port isn't writable
	if err != nil {
		syscall.Close(main.fd)
		return nil, err
	}
	return &midiPorts{main: main, keys: keys, reader: &seqReader{c: main}}, nil
}

// open makes the ports: the JAM is there.
func (m *midiPorts) open() error {
	if err := m.main.addPort(seqControlPort, seqCapRead|seqCapSubsRead); err != nil {
		return err
	}
	if err := m.main.addPort(seqLightsPort, seqCapWrite|seqCapSubsWrite); err != nil {
		return err
	}
	return m.keys.addPort(seqKeysPort, seqCapRead|seqCapSubsRead)
}

// close takes the ports away: the JAM is gone.
func (m *midiPorts) close() {
	m.main.removePorts()
	m.keys.removePorts()
}

func (m *midiPorts) send(to port, msg midiMsg) error {
	if to == toKeys {
		return m.keys.send(seqKeysPort, msg)
	}
	return m.main.send(seqControlPort, msg)
}

func (m *midiPorts) read() ([]midiMsg, error) { return m.reader.read(seqLightsPort) }
