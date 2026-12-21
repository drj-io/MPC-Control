# Testing the MPK mini Plus

Two layers: checks that run on a computer with no MPC, and a hands-on checklist on the
MPC. The script is in [`controllers/mpk-mini-plus/`](../controllers/mpk-mini-plus/README.md).

## On a computer

```
tests/run.sh mpk-mini-plus
```

Checks that `mpkMiniPlusTransport.lua` is valid Lua, that its signed `.ini` is there, and
runs `tests/mpk-mini-plus/transport_test.lua`: the real script against a small stand-in for
the MPC of its own. It covers:
- the default mappings (CC 115–119 to the script, knobs CC 70–77 to Q-Link indices 12, 8,
  4, 0, 13, 9, 5, 1), and that no note is mapped;
- each button: Play (and Play while playing), Stop, Rec as Overdub or Record, << and >> by
  beat or bar, the fall-back to a bar jump, another channel ignored, releases ignored;
- unloading: every mapping removed, nothing acting afterwards;
- `settings.txt`: another channel, CCs, a button turned off, relative knobs, a short or
  bad `qlinks` list, a knob on a transport CC, nonsense values ignored and logged;
- `debug = true`: the Q-Links listed and their changes logged.

The stand-in only knows what the MPC was seen to offer, so it can't prove a call works on
the MPC. That is what the checklist is for.

## On the MPC

Install it (`./install.sh --device mpk-mini-plus <mpc>`), restart the MPC software, plug in
the MPK, and watch the journal: `ssh root@<mpc> 'journalctl -u acvs -f | grep mpkMiniPlus'`.

| # | Test | Expect |
|---|---|---|
| 1 | Restart the MPC software | Journal: `script file loaded`, then the settings line |
| 2 | Plug in the MPK | Journal: `ready` |
| 3 | Play on the MPK; Play again | The MPC plays; the second Play changes nothing |
| 4 | Stop | The MPC stops |
| 5 | << and >>, stopped and playing | The playhead moves back / forward a beat |
| 6 | Rec, playing | The MPC overdubs |
| 7 | `recButton = record` in `settings.txt`, replug, Rec then Play | Rec primes; Play starts recording |
| 8 | `stepBy = bar`, replug, << and >> | Moves a bar |
| 9 | Turn K1–K4 with a plugin's Q-Links on screen | Q1–Q4 move, the knob's position straight away |
| 10 | Turn K5–K8 | Q5–Q8 move |
| 11 | `debug = true`, replug, turn the MPC's own Q-Links | Journal: each index and its target, then each change |
| 12 | Play keys and pads | They play the current track, as without the script |
| 13 | Unplug the MPK | No errors in the journal; the MPC's own transport and Q-Links still work |

## Results

| Date | Who | MPC, OS | MPK firmware | Item | Result |
|---|---|---|---|---|---|
| 2026-12-15 | Elratauru (author, [PR #1](https://github.com/drj-io/MPC-Control/pull/1)) | MPC One+, 3.11.0.12 | v1.13 | Transport, Q-Links (3–6, 9, 10) | ✅ Transport buttons and Q-Links work. The Q-Link index layout (Q1–Q4 = 12, 8, 4, 0; Q5–Q8 = 13, 9, 5, 1) was found with `debug = true` (11). A partial port name (`MPK mini Plus`) loaded the script but never attached it; the full names do |
| 2026-12-21 | maintainer review | none (no MPK here) | | Computer checks | ✅ All tests pass; the signature matches MPC OS 3.11.0.12. Not tried on hardware by anyone else yet. Not reported: 7, 8, 12, 13; the MPC XL and Live III |
