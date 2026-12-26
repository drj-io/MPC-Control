# Testing the APC Key 25 mk2

Two layers: checks that run on a computer with no MPC, and a hands-on checklist on the
MPC. The script is in
[`controllers/apc-key-25-mk2/`](../controllers/apc-key-25-mk2/README.md).

## On a computer

```
tests/run.sh apc-key-25-mk2
```

Checks that `apcKey25mk2.lua` is valid Lua, that its signed `.ini` is there, and runs
`tests/apc-key-25-mk2/apcKey25mk2_test.lua`: the real script against
[`tests/lib/mpc_stub.lua`](../tests/lib/mpc_stub.lua), the stand-in for the MPC's script
environment. It covers:
- loading as the MPC loads it: no `io`, no `os`, and no globals left behind;
- the 32 pads mapped to the MPC's virtual pads, the left 4×4 to bank A and the right to
  bank B, bottom row to bottom row;
- the pad lights: an MPC colour turned into the nearest APC palette colour, a colourless
  pad dim white, and a colour changed on the MPC reaching the APC without the timer;
- the top row holding Menu, Main, Undo and Copy down, and letting go on the release;
- the transport: Play, Shift + Play, Rec, Rec Arm, Stop, and the two indicator pads;
- the indicators lighting with the MPC's own playing and overdub state;
- Undo, Redo, tap tempo, and the metronome toggling both ways;
- the eight screen buttons asking for their screens, and blinking while that screen shows;
- the knobs mapped as absolute CCs to Q-Link indices 12, 8, 4, 0, 13, 9, 5, 1;
- `settings.txt`: another channel, other CCs and Q-Links, `knobMode = relative`, another
  refresh rate, and nonsense values ignored and logged;
- unloading: nothing left mapped, lit or held, the timer stopped, and plugging in again;
- an MPC missing some of the calls: each one logged once, the rest still working.

The stand-in only knows what an MPC was seen to offer, so it can't prove a call works on
the MPC. That is what the checklist is for.

## On the MPC

Install it (`./install.sh --device apc-key-25-mk2 <mpc>`), restart the MPC software, plug
in the APC, and watch the journal:
`ssh root@<mpc> 'journalctl -u acvs -f | grep apcKey25mk2'`.

| # | Test | Expect |
|---|---|---|
| 1 | Restart the MPC software | Journal: `script file loaded`, then the settings line |
| 2 | Plug in the APC | Journal: `ready`; the MPC shows "APC Key 25 mk2 loaded" |
| 3 | Look at the pads on a drum track | Left 4×4 = bank A, right 4×4 = bank B, each in its pad's colour; colourless pads dim white |
| 4 | Hit pads in both halves | They play the right MPC pads, with velocity; the bottom row is the bottom row |
| 5 | Change a pad's colour on the MPC | The APC follows within half a second |
| 6 | Play, then Play again | The MPC plays, then stops |
| 7 | Shift + Play | Plays from the start (and stops it if already playing) |
| 8 | Rec, then Rec Arm | Rec primes recording; Rec Arm overdubs |
| 9 | Stop All Clips | The MPC stops |
| 10 | Top-row pads 1 and 2 while playing / recording | Pad 1 bright green while playing, pad 2 bright red while recording |
| 11 | Top-row pads 1 and 2 as buttons | They play and record like the keys |
| 12 | Top-row pads 5–8 | Menu, Main, Undo and Copy, as the MPC's own buttons; held while the pad is held |
| 13 | Up, then Down | Undo, then Redo |
| 14 | Left | The tempo taps |
| 15 | Right | The metronome goes on and off; the button blinks while it is on |
| 16 | Volume / Pan / Send / Device | Track Mixer / Pad Mixer / Track View / Track Edit; the button blinks while its screen shows |
| 17 | Clip Stop / Solo / Mute | Next Sequence / Pad Mute / Track Mute, blinking the same way |
| 18 | Select | Main Mode |
| 19 | Turn K1–K4 with a plugin's Q-Links on screen | Q1–Q4 follow the knob's position, the whole way round |
| 20 | Turn K5–K8 | Q5–Q8 the same |
| 21 | Play the keybed (Keys port set to TRACK, Monitor IN) | It plays the current track, as without the script |
| 22 | Unplug the APC | Its lights go out; no errors in the journal; the MPC's pads and Q-Links still work |
| 23 | `knobMode = relative` in `settings.txt`, replug | The knobs act as endless encoders instead |
| 24 | Pad banks C–H on the MPC | The APC keeps showing A and B (there is no way to reach the others) |

## Results

| Date | Who | MPC, OS | Item | Result |
|---|---|---|---|---|
| 2026-12-23 | Easy_Spite_5119 (author, by Reddit) | MPC Live 1, up to date | Pads, lights, buttons, knobs | ✅ Reported working: the two pad banks with the MPC's colours, the transport, Shift, the undo/redo/tap/metronome row, the four screen pairs, Rec Arm, Select, and the knobs on the Q-Links. He opened the unit and confirmed there is no LED under the Play and Rec keys, which is why the indicators are on the pads. Installed by hand into `/media/az01-internal-sd/MPC Documents/`, with **Unverified Controller Scripts** turned on; the script was unsigned then. Item numbers are this checklist's, written afterwards |
| 2026-12-25 | maintainer review | none (no APC Key 25 here) | Computer checks | ✅ 13 tests pass and the signature matches MPC OS 3.11.0.12, so Gen2 MPCs should load it without the Unverified setting. Untried by anyone on hardware since the knob and Shift + Play changes below. Not reported at all: 5, 10, 23, 24, and every MPC but the Live 1 |

**Changed since the author's test**, and so unconfirmed on hardware:
- the knobs are mapped **absolute** instead of as endless encoders (19, 20, 23);
- **Shift + Play** calls `TogglePlayStart` instead of `PlayStart`, so it stops the MPC if
  it is already playing (7);
- the `.ini` names the port in this repository's two-field form, matching the same
  `APC Key 25 mk2 Control` port (2);
- the script is **signed**, and reads an optional `settings.txt` (1, 23);
- failed MPC calls are logged once each instead of raising, so one missing call on
  another MPC model no longer stops the rest (1);
- the handlers ignore anything that isn't on the APC's MIDI channel, and unloading lets
  go of every MPC button the script was holding, not only Shift (12, 22).
