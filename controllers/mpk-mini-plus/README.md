# Akai MPK mini Plus: transport and Q-Links

A small script that lets the MPK mini Plus's **transport buttons** drive the MPC's
sequencer, and turns its **eight knobs into Q-Links Q1–Q8**. The keys and pads are not
touched: they reach the MPC the way they always have.

> **Status: 🟡 tested by its author on an MPC One+, MPC OS 3.11.0.12** (2026-12-15):
> transport buttons and Q-Links. See [Caveats](#caveats) and the checklist in
> [`docs/testing-mpk-mini-plus.md`](../../docs/testing-mpk-mini-plus.md). Its signature is valid on MPC OS 3.10.1.12 and 3.11.0.12; only an edit to the
> script needs signing again (see [Signing](#signing-it-for-your-mpc)).

## What it does

| MPK control | Sends (default) | On the MPC |
|---|---|---|
| `<<` | CC 115 | Back one beat (`stepBy = bar`: one bar) |
| `>>` | CC 116 | Forward one beat (or one bar) |
| Stop | CC 117 | Stop |
| Play | CC 118 | Play. Does nothing while already playing, like the MPC's own Play |
| Rec | CC 119 | Overdub, like the MPC's Overdub button (`recButton = record`: the MPC's Rec, which primes recording for Play to start) |
| Knobs K1–K4 | CC 70–73 | Q-Links Q1–Q4 (the MPC's four knobs, first bank), set straight to the knob's position |
| Knobs K5–K8 | CC 74–77 | Q-Links Q5–Q8 (second bank) |
| Keys, pads | | Unchanged |

A button acts on its press (any value above 0); the release is ignored. A Q-Link
controls whatever the MPC's Q-Link mode says (Project, Program, Pad, Screen…), the same
as turning the MPC's own knob.

**How the MPC numbers its Q-Links.** A script addresses the 16 Q-Links by an index from 0
to 15, laid out as a 4×4 grid with each column one bank of the MPC's four knobs: Q1–Q4
are indices 12, 8, 4, 0, Q5–Q8 are 13, 9, 5, 1, and so on (found on the MPC One+ with
`debug = true`, below). The `qlinks` setting takes these indices.

## Settings

Every number can be changed **without re-signing**: put a `settings.txt` beside the
script on the MPC (`/storage/MPC Documents/Devices/MPK mini Plus Transport/settings.txt` on an MPC One+).
Any line can be left out:

```
channel = 1                -- the MPK's MIDI channel, 1-16
prevCC = 115
nextCC = 116
stopCC = 117
playCC = 118
recCC = 119                -- or off, to leave that button alone
knobs = { 70, 71, 72, 73, 74, 75, 76, 77 } -- the knobs' CCs, K1 to K8
qlinks = { 12, 8, 4, 0, 13, 9, 5, 1 }      -- the Q-Link index each knob drives (Q1-Q8)
knobMode = absolute        -- or relative, if the knobs are set to send endless/relative
stepBy = beat              -- or bar
recButton = overdub        -- or record
debug = false              -- true: log every Q-Link's index, target and value changes
```

It is read when the MPK is plugged in, so after an edit unplug and replug it. What the
script is using goes to the MPC's journal (`journalctl -u acvs | grep mpkMiniPlus`).

**Check your knob CCs.** CC 70–77 is the usual default for the MPK minis' knobs, but a
preset on the MPK can change them. `python3 tools/mpc_midi.py capture <mpc> "MPK mini Plus" 10`
prints what the MPK sends while you turn them.

## Signing it for your MPC

The MPC loads a script only if the `checksum=` in its `.ini` matches the `.lua` and a
secret value inside the MPC program. The `.ini` here is signed, and valid on MPC OS
3.10.1.12 and 3.11.0.12, which use the same value. After an edit to the `.lua`, or for
an MPC OS that changes the value, sign it again:

1. Turn on Developer SSH (see the main [README](../../README.md#1-turn-on-ssh-access-on-the-mpc)).
   On an MPC One+ the script's folder is `/storage/MPC Documents/Devices/MPK mini Plus Transport/`
   (there is no `/nvme`); the installers find it by themselves.
2. Copy the MPC program to your computer, **outside this repo**:
   `scp root@<mpc address>:/usr/bin/MPC ~/MPC`
3. `python3 tools/sign_scripts.py --binary ~/MPC controllers/mpk-mini-plus`
   (or `--img` with a firmware image). This writes `mpkMiniPlusTransport.ini`.
4. Install: `install.bat -Device mpk-mini-plus` (or `./install.sh --device mpk-mini-plus`),
   then restart the MPC software.

The signer looks for the value where MPC OS 3.10.1 keeps it, then anywhere else in the
program: 3.11 keeps it elsewhere. If a later MPC OS changes the value itself or how it
is hidden, step 3 says it couldn't find it, and the signer needs updating first.

## If it doesn't work

- **Port names must be exact.** On the MPC One+ the MPK is two ports, `MPK mini Plus MIDI 1`
  and `MPK mini Plus MIDI 2`, and the `.ini` names both in full. A partial name
  (`MPK mini Plus`) loaded the script but never attached it to the MPK: no `ready`.

- **Nothing at all:** check the journal for `mpkMiniPlusTransport: script file loaded`.
  Missing means the MPC didn't accept the script (signature, or the folder). Present but
  no `ready` when you plug in the MPK means the port name didn't match: list the ports
  (`python3 tools/mpc_midi.py ports <mpc>`) and put the **full** names shown in the `.ini`'s
  `input=` and `output=` lines (no re-signing needed).
- **Buttons do nothing but the journal says `ready`:** the MPK may send them on another
  channel or other CCs. Capture them (above) and set `settings.txt` to match.
- **Every other press is ignored:** the button is set to *toggle* on the MPK (it sends
  127, then 0). Set it to momentary in the MPK's editor.
- **Akai's own MPK scripts** (`/usr/share/Akai/SME0/Devices/Akai/`) don't get in the way:
  MPC OS 3.11 has one for the MPK mini **Plus II** and one for the MPK mini IV, and each
  claims only its own device's ports. If a later MPC OS adds one for this MPK, which
  script gets the CCs isn't known.

## Caveats

**Where it has been tried**

- Only on an **MPC One+, MPC OS 3.11.0.12**, with MPK mini Plus firmware **v1.13**, by
  the script's author. The MPC XL, Live III and other models are untested; please report.
- Tried: the transport buttons and knobs K1–K8. Not reported yet: `recButton = record`,
  `stepBy = bar`, the keys and pads with the script loaded, and unplugging
  ([checklist](../../docs/testing-mpk-mini-plus.md)).

**Limits**

- **The Q-Link layout was found on the MPC One+.** Q1–Q4 are indices 12, 8, 4, 0 there. On
  an MPC whose Q-Link knobs are laid out differently the indices may differ: check with
  `debug = true` and set `qlinks` to match.
- The knobs always drive Q1–Q8, whichever Q-Link bank the MPC shows: a script can't read
  which bank that is.
- No lights: the script doesn't light the MPK's Play or Rec buttons.
- `<<` / `>>` jump by beat or bar; the MPC's "step" by the timing-correct value isn't in
  the script interface as far as is known.
