package main

import (
	"encoding/json"
	"fmt"
)

// State is what the Push 2 controller script (push2.lua, "Display" section) writes to
// /tmp/push2-display.json: everything the screen shows.
type State struct {
	Version   int       `json:"v"`
	Alive     bool      `json:"alive"`    // false: the script is unloaded, show nothing
	Page      string    `json:"page"`     // mix; scale: the scale page is open; piano: the keyboard; menu: a choice is
	Menu      *Menu     `json:"menu"`     // what is being chosen, while page is menu
	Pads      string    `json:"pads"`     // clip, drum, keys
	Row       string    `json:"row"`      // what the lower buttons do: select, mute, solo, stop
	Encoders  string    `json:"encoders"` // volume, pan, send1..send4, qlink
	Theme     string    `json:"theme"`    // the look (theme.go); absent or unknown: the default
	KeyBase   int       `json:"keyBase"`  // note of the bottom-left pad in the keys layout
	Root      int       `json:"root"`     // the keys' root note, 0 (C) to 11 (B)
	Layout    string    `json:"layout"`   // the keys' layout: inkey, chromatic, colour, colourdim, piano
	Rows      string    `json:"rows"`     // how far apart its rows are: fourths, thirds, sequential
	Scale     *Scale    `json:"scale"`    // the keys' scale; nil from a script without scales
	Play      *Play     `json:"play"`     // what the helper's keyboard plays for each pad (keys.go); nil: nothing
	Bank      *int      `json:"bank"`     // the MPC's pad bank the drum pads play, 0 for A; nil: not said
	Browse    *Browse   `json:"browse"`   // the folder the script's Browse page asks for (browse.go); nil: none
	Zones     *Zones    `json:"zones"`    // the script asks which zones play a pad's layers (zones.go); nil: no
	Audition  *Audition `json:"audition"` // a sample to hear through the MPC's Browser (audition.go); nil: none
	Wait      *Wait     `json:"wait"`     // the Push is waiting for the MPC: a box over the page; nil: none
	BPM       *float64  `json:"bpm"`
	Playing   bool      `json:"playing"`
	Recording bool      `json:"recording"`
	Overdub   bool      `json:"overdub"`
	Tracks    []*Track  `json:"tracks"` // eight window columns; nil where there is no track
	Values    []*Value  `json:"values"` // what each encoder is on; nil where there is nothing
}

// Menu is a choice the script offers on the upper buttons (Add Track's track types). The
// script names everything, so that a new menu needs nothing here.
//
// A menu with a list is drawn as a list page (render.go, listPage): the names the script gives
// (the MPC's instruments, a plugin's presets, a folder's files).
type Menu struct {
	Title string   `json:"title"`
	Hint  string   `json:"hint"`  // how to leave it; on a list page, what the list is of (the track)
	Items []string `json:"items"` // by upper button, left to right; "" (or null) for a button without one
	// A page of settings (the script's Setup): what each item is set to, by the same columns;
	// "" (or null) for none. The encoder over a column changes it.
	Values []string `json:"values"`
	Side   []string `json:"side"` // a list page's right margin, line by line: what turns the list
	List   *List    `json:"list"`
}

// List is a few names of a longer list, around the chosen one.
type List struct {
	Rows []string `json:"rows"` // "" where the list has ended
	At   int      `json:"at"`   // which of them is chosen, from 0
}

// Wait is what the box says while the Push waits for the MPC (the script's Load to zone).
type Wait struct {
	Title string `json:"title"`
	Text  string `json:"text"`
}

// Scale is the scale as the script knows it, so that the helper needs no list of its own.
type Scale struct {
	Name  string `json:"name"`
	Notes []int  `json:"notes"` // semitones above the root
	Prev  string `json:"prev"`  // the scales before and after it in the script's list
	Next  string `json:"next"`
}

type Track struct {
	Index   int    `json:"index"`
	Name    string `json:"name"`
	Colour  string `json:"colour"` // RRGGBB
	Current bool   `json:"current"`
	Mute    bool   `json:"mute"`
	Solo    bool   `json:"solo"`
	Arm     bool   `json:"arm"`
}

// Value is a knob position from 0 to 1 (a track parameter), or a Q-Link's own name and value
// text.
type Value struct {
	Position float64
	QLink    bool
	Name     string
	Text     string
}

func (v *Value) UnmarshalJSON(data []byte) error {
	if err := json.Unmarshal(data, &v.Position); err == nil {
		return nil
	}
	var q struct {
		Name string `json:"name"`
		Text string `json:"text"`
	}
	if err := json.Unmarshal(data, &q); err != nil {
		return fmt.Errorf("a value must be a number or a Q-Link: %s", data)
	}
	v.QLink, v.Name, v.Text = true, q.Name, q.Text
	return nil
}

func parseState(data []byte) (*State, error) {
	var s State
	if err := json.Unmarshal(data, &s); err != nil {
		return nil, err
	}
	if s.Version != 1 {
		return nil, fmt.Errorf("state version %d is not one this helper knows", s.Version)
	}
	return &s, nil
}
