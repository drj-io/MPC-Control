# Launchpad Pro MK3: the MIDI the script uses

From Novation's *Launchpad Pro [MK3] Programmer's Reference Manual* (LPP3_prog_ref_guide_200415).
What the MPC adds is noted where it was seen. Numbers are decimal unless they end in `h`.

## Ports

USB `1235:0123`, class-compliant. On the MPC Live III (2026-12-18), `/proc/asound/seq/clients`
shows:

| Port | Carries | The script |
|---|---|---|
| `Launchpad Pro MK3 LPProMK3 MIDI` | Note, Chord, Custom and Sequencer modes; lights in Custom/Programmer | Not bound: the MPC plays it on the current track |
| `Launchpad Pro MK3 LPProMK3 DIN` | The MIDI sockets | Not bound |
| `Launchpad Pro MK3 LPProMK3 DAW` | Session, DAW faders, drum rack, layout reports | **Bound** (`input=`/`output=` match the full name: the MPC matches from the start) |

The APC mini mk2 seemed to give its script both of its ports even with an exact match
([protocol-apc-mini-mk2.md](protocol-apc-mini-mk2.md)). So the script unmaps the grid's
notes while the Launchpad shows its own Note, Chord or Custom layouts. Whether the MIDI port
reaches the script at all is checklist item 1.

## SysEx

Header `F0 00 20 29 02 0E`, then a command. The MPC's `SendMIDISysex` adds the `F0`/`F7`.

| Command | Bytes after the header | Does |
|---|---|---|
| Layout | `00 <layout> <page> 00` | Show a layout; the Launchpad **sends the same back whenever its layout changes** |
| Fader set-up | `01 <bank> <orientation> {<index> <0 uni / 1 bi> <CC> <colour>}×8` | Banks 0 volumes, 1 pans, 2 sends, 3 devices; orientation 0 vertical |
| LEDs | `03 {<type> <index> <data>}…` | Up to 106 entries. Type 0: palette (1 byte); 1: flash (B, A); 2: pulse (1 byte); 3: RGB (3 bytes, 0–127) |
| Live/Programmer | `0E <0/1>` | Not used |
| Drum rack | `0F <0 note / 1 drum rack>` | What Note shows (DAW mode only) |
| DAW mode | `10 <0 standalone / 1 DAW>` | Software should send 0 as it lets go |
| Note colour | `17 <colour>` | Note mode's colour; 0 is the default green |
| Stop faders | `19 <bank>` | Not used |

Layouts: 0 Session, 1 Faders (pages 0–3 = the banks), 2 Chord, 3 Custom, 4 Note/Drum,
5 Scale settings, 6–16 Sequencer views, 17 Programmer, 18 Settings, 19 Custom settings.

Device inquiry: `F0 7E 7F 06 01 F7`; the answer is `F0 7E 00 06 02 00 20 29 13 01 00 00
<4 version digits> F7` (`11` in place of `01` from the bootloader).

## The DAW port

From the Launchpad:

| Channel | |
|---|---|
| 1 | Session: grid notes, button CCs (and aftertouch) |
| 5 | Fader moves, as CCs |
| 9 | Drum rack notes 36–99 (and aftertouch) |

To the Launchpad:

| Channel | |
|---|---|
| 1 / 2 / 3 | Session LEDs: static / flashing / pulsing palette colour (note = grid, CC = button) |
| 5 | Fader positions (CC) |
| 6 | Fader colours (CC) |
| 9 / 10 / 11 | Drum rack LEDs: static / flashing / pulsing |

Flashing and pulsing follow MIDI beat clock, or 120 BPM without it. A flash runs at a beat
a period, between the static colour and the flash's; a pulse runs at two beats.

## Numbering (Session layout)

```
 CC90 | CC91 CC92 CC93 CC94 CC95 CC96 CC97 CC98 | CC99 (logo)
 CC80 |  81   82   83   84   85   86   87   88  | CC89
 CC70 |  71   …                             78  | CC79
  …   |  …                                   …  |  …
 CC10 |  11   12   13   14   15   16   17   18  | CC19
      | CC101 …                           CC108 |
      | CC1   …                           CC8   |
```

Silkscreen, as the script names them:

- Top row: ◄ ► Session Note Chord Custom Sequencer Projects. CC 90 is Shift.
- Left column, top to bottom: ▲ ▼ Clear Duplicate Quantise Fixed Length Play Record.
- Right column: the scene buttons.
- Lower row: Record Arm, Mute, Solo, Volume, Pan, Sends, Device, Stop Clip. The row above
  it is track select.

The drum rack is four 4×4 blocks, each counted from its bottom left. The script maps them
onto the MPC's banks:

| Block | Notes | MPC pads |
|---|---|---|
| Bottom left | 36–51 | A01–A16 |
| Top left | 52–67 | B01–B16 |
| Bottom right | 68–83 | C01–C16 |
| Top right | 84–99 | D01–D16 |

## Palette

128 entries. The script's `PALETTE` table was sampled from the guide's colour chart, with
the chart's grey "off" floor taken out. The script uses it to find the entry nearest a
colour: for pulsing and flashing, which take palette colours only, and as the fallback for
the RGB lights. The entries it names:

| Entry | Colour |
|---|---|
| 0 | off |
| 1 | dim white |
| 3 | white |
| 5 | red |
| 7 | dim red |
| 9 | orange |
| 13 | yellow |
| 15 | dim yellow |
| 21 | green |
| 23 | dim green |
| 37 | cyan |
| 45 | blue |
| 47 | dim blue |
| 53 | magenta |

## What the script sends

- **OnLoad:**
  1. the inquiry;
  2. DAW mode;
  3. Session;
  4. every LED, the four fader set-ups and their positions;
  5. drum rack or note, and the note colour.

  The same again after a second if the Launchpad hasn't answered.
- **Each 20 ms tick:** only the LEDs that changed.
  - A static colour goes out as its nearest palette colour on channel 1, then as RGB in
    one LED sysex (24 LEDs a message).
  - Fader positions go out as they change. A position the Launchpad has just sent is not
    sent back.
- **Sequencer pressed** (the Launchpad reports a sequencer layout, 6–16): the script sends
  Session (`00 00 00 00`) and draws the step view on it. The Launchpad's answering Session
  report, within 0.3 s, is ignored and all the lights are sent again; a later Session report
  closes the step view. Pressing Session while the Launchpad already shows Session sends no
  layout report, so the script takes **CC 93** as the way back to the clips (expected from
  the guide; on 2026-12-20 the script still ignored CC 93 on Session, so "nothing arrived"
  then was the script's doing). A sequencer report while the step view is open (Sequencer
  again) sends the Launchpad back to Session and keeps the step view; with Shift held
  (CC 90) it leaves the Launchpad on its own sequencer, as Shift + Sequencer from the clips
  does.
- **The mode buttons' lights** (Session to Projects, CC 93–98) are the Launchpad's own in DAW
  mode: neither a palette colour on channel 1 nor the RGB sysex, sent at once or 0.2 s after
  a layout switch, changed Session or Sequencer (2026-12-21). So Session stays lit in the
  step view. CC 93 does arrive when Session is pressed on Session.
- **In the step view**, notes of the 16 pads (rows 5–8, columns 1–4 of the grid) are routed
  straight to the MPC's virtual pads (`AddNoteToVirtualPad` on channel 1), so the script no
  longer hears them; the other grid notes still come to the script.
