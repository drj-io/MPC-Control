-- Launchpad Pro MK3: loads the real launchpadProMk3.lua against the stubbed MPC
-- (tests/lib/mpc_stub.lua) and plays the Launchpad's part on its DAW port.
-- Run from anywhere: lua tests/launchpad-pro-mk3/launchpadProMk3_test.lua   (or tests/run.sh launchpad-pro-mk3)
local root = (arg and arg[0] or ""):match("^(.*)/tests/") or ".";
local stub = dofile(root .. "/tests/lib/mpc_stub.lua");
local suite = stub.suite();
local test, check, equal = suite.test, suite.check, suite.equal;

local SCRIPT = root .. "/controllers/launchpad-pro-mk3/launchpadProMk3.lua";

-- The Launchpad's numbers (Novation's programmer's reference, Session layout).
local CC = { SHIFT = 90, LEFT = 91, RIGHT = 92, SESSION = 93, NOTE = 94, UP = 80, DOWN = 70, CLEAR = 60,
             DUPLICATE = 50, QUANTISE = 40, FIXEDLENGTH = 30, PLAY = 20, RECORD = 10,
             RECARM = 1, MUTE = 2, SOLO = 3, VOLUME = 4, PAN = 5, SENDS = 6, DEVICE = 7, STOPCLIP = 8, SEQUENCER = 97 };
local HEADER = "\0\32\41\2\14";
local FADER_CH, DRUM_CH = 4, 8;
local function pad(col, row) return (8 - row) * 10 + col + 1; end   -- row 0 is the top
local function scene(row) return 89 - row * 10; end
local function select(col) return 101 + col; end
local function faderCC(bank, i) return 20 + bank * 8 + i; end

local function start(options)
  local env = stub.new(options);
  local lp = env:load(SCRIPT, "launchpadProMk3");
  lp.OnLoad();
  env:tick();
  return env, lp;
end

local function noFailures(env)
  local failures = env:failures();
  check(#failures == 0, "the script logged: " .. table.concat(failures, " | "));
  check(#env.routeErrors == 0, "routing: " .. table.concat(env.routeErrors, " | "));
end
local function logged(env, text)
  for _, line in ipairs(env.logs) do if line:find(text, 1, true) then return true; end end
  return false;
end
local function called(env, text)
  for _, c in ipairs(env.calls) do if c == text then return true; end end
  return false;
end

-- The Novation sysexes sent for a command, as strings of the bytes after the command.
local function sysexes(env, cmd)
  local out = {};
  for _, m in ipairs(env.sent) do
    if m.kind == "sysex" and m.bytes:sub(1, 5) == HEADER and m.bytes:byte(6) == cmd then out[#out + 1] = m.bytes:sub(7); end
  end
  return out;
end
local function last(env, cmd) local all = sysexes(env, cmd); return all[#all]; end
-- The last fader set-up sent for a bank (sent at OnLoad, and again when it changes).
local function setupFor(env, bank)
  local found;
  for _, data in ipairs(sysexes(env, 0x01)) do if data:byte(1) == bank then found = data; end end
  return found;
end
-- The RGB the LED sysexes gave an LED last, as "r g b" (0-127), or nil.
local function rgbOf(env, index)
  local found;
  for _, data in ipairs(sysexes(env, 3)) do
    for i = 1, #data, 5 do
      if data:byte(i) == 3 and data:byte(i + 1) == index then
        found = data:byte(i + 2) .. " " .. data:byte(i + 3) .. " " .. data:byte(i + 4);
      end
    end
  end
  return found;
end
-- The last message for a pad note (kind "note") or a button (kind "cc") on a channel: its value.
local function lastOn(env, kind, number, channel)
  for i = #env.sent, 1, -1 do
    local m = env.sent[i];
    if m.kind == kind and m.number == number and m.channel == channel then return m.value; end
  end
end
local function hit(env, note, velocity) env:note(note, velocity or 100, 0); env:note(note, 0, 0); end
local function hold(env, cc) env:cc(cc, 127); end
local function let(env, cc) env:cc(cc, 0); end
local function near(got, want, what) check(math.abs(got - want) < 1e-6, (what or "value") .. ": got " .. got .. ", want " .. want); end

---------------------------------------------------------------------------------------------------

test("loads without io/os, creates no globals, routes nothing before a Launchpad is there", function()
  local env = stub.new();
  env:load(SCRIPT, "launchpadProMk3");
  equal(#env.globals, 0, "globals created (" .. table.concat(env.globals, ",") .. ")");
  equal(env.logs[1], "launchpadProMk3: script file loaded (1.0)", "first log line");
  equal(env:countRoutes(), 0, "routes");
end);

test("OnLoad asks who it is, puts the Launchpad in DAW mode on Session, and routes it all", function()
  local env, lp = start();
  noFailures(env);
  equal(env.sent[1].bytes, "\126\127\6\1", "first: the device inquiry");
  equal(env.sent[1].port, 0, "on the DAW port");
  equal(sysexes(env, 0x10)[1], "\1", "DAW mode on");
  equal(sysexes(env, 0x00)[1], "\0\0\0", "Session layout");
  equal(env.routes["note:0:" .. pad(0, 7)].target, "script", "bottom-left pad (11)");
  equal(env.routes["note:0:" .. pad(7, 0)].target, "script", "top-right pad (88)");
  equal(env.routes["cc:0:" .. scene(0)].target, "script", "scene 1 (89)");
  equal(env.routes["cc:0:" .. scene(7)].target, "script", "scene 8 (19)");
  equal(env.routes["cc:0:" .. CC.SHIFT].target, "script", "Shift");
  equal(env.routes["cc:0:" .. select(7)].target, "script", "track select 8");
  equal(env.routes["cc:4:" .. faderCC(0, 0)].target, "script", "volume fader 1");
  equal(env.routes["cc:4:" .. faderCC(3, 0)].target, "qlink", "device fader 1");
  equal(env.routes["cc:4:" .. faderCC(3, 0)].qlink, 0, "is Q-Link 1");
  equal(env.routes["note:8:36"].target, "virtualPad", "drum rack note 36");
  equal(env.routes["note:8:36"].pad, 0, "is pad A01");
  equal(env.routes["note:8:99"].pad, 63, "note 99 is pad D16");
  check(env.handleSysex, "asks for sysex");
  equal(env.timerMs, 20, "timer");
  check(called(env, "aperture.SetLabel Launchpad Pro"), "the window is labelled");

  local routes, listeners = env:countRoutes(), env.listenerCount;
  lp.OnLoad(); env:tick();
  equal(env:countRoutes(), routes, "routes after a second OnLoad");
  equal(env.listenerCount, listeners, "listeners after a second OnLoad");

  env:clearSent();
  lp.OnUnload();
  equal(env:countRoutes(), 0, "routes after OnUnload");
  equal(env.listenerCount, 0, "listeners after OnUnload");
  equal(env.timerMs, nil, "timer after OnUnload");
  equal(last(env, 0x10), "\0", "back to standalone");
  noFailures(env);
end);

test("the firmware is logged from the inquiry's answer; no second hello once it has answered", function()
  local env = start();
  env:sysex("\126\0\6\2\0\32\41\19\1\0\0\0\4\5\1");
  check(logged(env, "Launchpad Pro MK3, firmware 0451"), "firmware logged");
  for _ = 1, 60 do env:tick(); end
  equal(#sysexes(env, 0x10), 1, "DAW mode said once");
end);

test("no answer within a second: hello again", function()
  local env = start();
  for _ = 1, 60 do env:tick(); end
  equal(#sysexes(env, 0x10), 2, "DAW mode said twice");
  check(logged(env, "no answer yet"), "says why");
end);

test("no clip workflow: red pads, nothing routed", function()
  local env = start({ clipWorkflow = false });
  equal(env:countRoutes(), 0, "routes");
  equal(lastOn(env, "note", pad(0, 0), 0), 5, "top-left pad red");
  check(logged(env, "clip workflow not available"), "says so");
end);

test("clips light in their exact colour; playing pulses, queued flashes, recording is red", function()
  local env = start();
  local c = env.aperture.clipProperties[0][0];
  c.Colour.value = 0xFF00AAFF;
  c.State.value = 2;                                        -- ready
  env:tick();
  equal(rgbOf(env, pad(0, 0)), "0 85 127", "RGB of 00AAFF, halved");
  local palette = lastOn(env, "note", pad(0, 0), 0);
  check(palette and palette > 0, "and a palette colour first, for a Launchpad without RGB");
  c.State.value = 4;                                        -- playing
  env:tick();
  equal(lastOn(env, "note", pad(0, 0), 2), palette, "pulses (channel 3) in the clip's palette colour");
  c.State.value = 3;                                        -- queued
  env:tick();
  equal(lastOn(env, "note", pad(0, 0), 0), palette, "flash: the clip's colour");
  equal(lastOn(env, "note", pad(0, 0), 1), 21, "flashing with green (channel 2)");
  c.State.value = 7;                                        -- recording
  env:tick();
  equal(lastOn(env, "note", pad(0, 0), 2), 5, "pulsing red");
  c.State.value = 1;                                        -- empty
  env:tick();
  equal(lastOn(env, "note", pad(0, 0), 0), 0, "dark");
  noFailures(env);
end);

test("lights are sent once: nothing again on a tick where nothing changed", function()
  local env = start();
  for _ = 1, 3 do env:tick(); end
  env:clearSent();
  env:tick();
  equal(#env.sent, 0, "nothing sent");
end);

test("pads launch clips; Shift selects only; Clear deletes; Duplicate copies pad to pad", function()
  local env = start();
  hit(env, pad(2, 1));
  check(called(env, "aperture.SelectClip 2 1"), "selected");
  check(called(env, "aperture.TriggerClip 2 1"), "launched");
  env.calls = {};
  hold(env, CC.SHIFT); hit(env, pad(3, 0)); let(env, CC.SHIFT);
  check(called(env, "aperture.SelectClip 3 0") and not called(env, "aperture.TriggerClip 3 0"), "Shift: select only");
  hold(env, CC.CLEAR); hit(env, pad(4, 4)); let(env, CC.CLEAR);
  check(called(env, "DeleteClip 4 4"), "Clear + pad deletes");
  env.clips["1:1"] = true;
  hold(env, CC.DUPLICATE); hit(env, pad(1, 1)); hit(env, pad(5, 6)); let(env, CC.DUPLICATE);
  check(called(env, "CopyClip 1 1 5 6"), "Duplicate: first pad to second");
  noFailures(env);
end);

test("scenes launch rows; Shift + scene selects the row, Shift + scene 8 stops everything", function()
  local env = start();
  env:press(scene(2));
  check(called(env, "aperture.TriggerRow 2"), "row 3 launched");
  hold(env, CC.SHIFT); env:press(scene(1)); env:press(scene(7)); let(env, CC.SHIFT);
  check(called(env, "SelectRow 1"), "Shift + scene 2 selects row 2");
  check(called(env, "StopAllClips"), "Shift + scene 8 stops all");
  noFailures(env);
end);

test("arrows move the window by one, with Shift by eight", function()
  local env = start({ matrixColumns = 24, matrixRows = 24 });
  env:press(CC.RIGHT);
  equal(env.aperture.OriginX.value, 1, "right");
  env:press(CC.DOWN);
  equal(env.aperture.OriginY.value, 1, "down");
  hold(env, CC.SHIFT); env:press(CC.RIGHT); let(env, CC.SHIFT);
  equal(env.aperture.OriginX.value, 9, "Shift + right");
  env:press(CC.UP); env:press(CC.LEFT);
  equal(env.aperture.OriginY.value, 0, "up");
  equal(env.aperture.OriginX.value, 8, "left");
  noFailures(env);
end);

test("track select buttons select; Record Arm, Mute, Solo and Stop Clip change what they do", function()
  local env = start();
  env:press(select(3));
  check(called(env, "aperture.SelectTrack 3"), "select");
  env:press(CC.MUTE);
  env:tick();
  equal(lastOn(env, "cc", CC.MUTE, 0), 13, "Mute lit yellow");
  env:press(select(1));
  equal(env.tracks[1].Mute.value, true, "track 2 muted");
  env:tick();
  equal(lastOn(env, "cc", select(1), 0), 15, "its button dims");
  equal(lastOn(env, "cc", select(0), 0), 13, "an unmuted track's button lit");
  env:press(CC.SOLO);
  env:press(select(2));
  equal(env.tracks[2].Solo.value, true, "Solo");
  env:press(CC.RECARM);
  env:press(select(0));
  equal(env.tracks[0].RecArm.value, true, "Record Arm");
  env:press(CC.STOPCLIP);
  env:press(select(4));
  check(called(env, "aperture.StopClipsOnTrack 4"), "Stop Clip");
  env:press(CC.STOPCLIP);                                   -- the same mode again: back to select
  env:press(select(5));
  check(called(env, "aperture.SelectTrack 5"), "select again");
  hold(env, CC.SHIFT); env:press(CC.STOPCLIP); let(env, CC.SHIFT);
  check(called(env, "StopAllClips"), "Shift + Stop Clip stops all");
  noFailures(env);
end);

test("Volume opens the Launchpad's faders in the tracks' colours; they set volume and follow the MPC", function()
  local env = start();
  env:press(CC.VOLUME);
  local setup = setupFor(env, 0);
  equal(#setup, 2 + 8 * 4, "bank, orientation, eight faders");
  equal(setup:byte(1), 0, "bank: volumes");
  equal(setup:byte(2), 0, "vertical");
  equal(setup:byte(3), 0, "fader 1");
  equal(setup:byte(4), 0, "unipolar");
  equal(setup:byte(5), faderCC(0, 0), "its CC");
  equal(setup:byte(6), 5, "red, as track 1 is");
  equal(last(env, 0x00), "\1\0\0", "the fader layout, page 0");
  equal(lastOn(env, "cc", faderCC(0, 0), FADER_CH), 90, "at track 1's volume (0.5 is position 0.707)");
  env:cc(faderCC(0, 0), 127, FADER_CH);
  near(env.tracks[0].Volume.value, 1, "full");
  env:cc(faderCC(0, 0), 64, FADER_CH);
  near(env.tracks[0].Volume.value, (64 / 127) ^ 2, "the fader law");
  env:tick();
  equal(lastOn(env, "cc", faderCC(0, 0), FADER_CH), 90, "not sent back what the Launchpad sent");
  env.tracks[1].Volume.value = 0.25;
  env:tick();
  equal(lastOn(env, "cc", faderCC(0, 1), FADER_CH), 64, "follows the MPC");
  env:tick();
  equal(lastOn(env, "cc", CC.VOLUME, 0), 21, "Volume lit");
  env:press(CC.VOLUME);
  equal(last(env, 0x00), "\0\0\0", "again: back to Session");
  noFailures(env);
end);

test("Pan faders are bipolar; Sends steps through sends 1-4", function()
  local env = start();
  env:press(CC.PAN);
  local setup = setupFor(env, 1);
  equal(setup:byte(1), 1, "bank: pans");
  equal(setup:byte(4), 1, "bipolar");
  env:cc(faderCC(1, 2), 0, FADER_CH);
  near(env.tracks[2].Pan.value, 0, "hard left");
  env:press(CC.SENDS);
  equal(last(env, 0x00), "\1\2\0", "page 2: sends");
  env:cc(faderCC(2, 0), 127, FADER_CH);
  near(env.tracks[0].Send1.value, 1, "send 1");
  env:press(CC.SENDS);
  env:cc(faderCC(2, 0), 127, FADER_CH);
  near(env.tracks[0].Send2.value, 1, "Sends again: send 2");
  check(logged(env, "faders: send 2"), "logged");
  noFailures(env);
end);

test("Device: the faders are the Q-Links, at their values; left and right switch 1-8 / 9-16", function()
  local env = start();
  env.qlinkValues[0] = 1;
  env:press(CC.DEVICE);
  equal(last(env, 0x00), "\1\3\0", "page 3: devices");
  equal(lastOn(env, "cc", faderCC(3, 0), FADER_CH), 127, "Q-Link 1's value");
  env:press(CC.RIGHT);
  equal(env.routes["cc:4:" .. faderCC(3, 0)].qlink, 8, "fader 1 is Q-Link 9");
  equal(env.aperture.OriginX.value, 0, "the window stays");
  env:press(CC.LEFT);
  equal(env.routes["cc:4:" .. faderCC(3, 7)].qlink, 7, "back to 1-8");
  noFailures(env);
end);

test("the Launchpad's own layouts: the grid's notes are left to the MPC until Session is back", function()
  local env = start();
  env:sysex(HEADER .. "\0\4\0\0");                          -- it shows Note
  equal(env:note(pad(0, 7), 100, 0), "through", "a note 11 on channel 1 goes to the track");
  check(logged(env, "Launchpad shows: note"), "logged");
  equal(env:press(CC.PLAY), "script", "the buttons still work");
  env:sysex("\240" .. HEADER .. "\0\0\0\0\247");            -- Session again (with F0/F7 this time)
  equal(env:note(pad(0, 7), 100, 0), "script", "the grid is the clips again");
  env:sysex(HEADER .. "\0\1\2\0");                          -- the Sends faders, chosen on the Launchpad
  env:tick();
  equal(lastOn(env, "cc", CC.SENDS, 0), 45, "Sends lit");
  noFailures(env);
end);

test("Note follows the track: the drum rack in the pads' colours on a drum track, keys otherwise", function()
  local env = start();
  equal(last(env, 0x0F), "\0", "a plugin track: the Launchpad's keys");
  equal(last(env, 0x17), "\3", "in the track's colour (none: white)");
  local virtual = env.mpc.controlSurface.pads.virtual;
  virtual[0].Colour.value = 0xFF00FF00;
  virtual[63].Colour.value = 0xFF0000FF;
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env:tick();
  equal(last(env, 0x0F), "\1", "a drum track: the drum rack");
  equal(lastOn(env, "note", 36, DRUM_CH), 21, "A01 green");
  equal(lastOn(env, "note", 99, DRUM_CH), 45, "D16 blue");
  equal(lastOn(env, "note", 50, DRUM_CH), 1, "a pad with no colour, dim");
  virtual[14].Colour.value = 0xFFFF0000;
  env:tick();
  equal(lastOn(env, "note", 50, DRUM_CH), 5, "a pad's colour changed");
  local target, route = env:note(99, 30, DRUM_CH);
  equal(target, "virtualPad", "a drum pad plays the MPC's pad");
  equal(route.pad, 63, "D16");
  env.mpc.tracks.currentTrack.Colour.value = 0xFF0000FF;
  env.mpc.tracks.currentTrack.Type.value = "Keygroup";
  equal(last(env, 0x0F), "\0", "back to keys");
  equal(last(env, 0x17), "\45", "in blue now");
  noFailures(env);
end);

test("transport: Play, Shift + Play, Record, Shift + Record, Quantise; their lights follow", function()
  local env = start();
  env:press(CC.PLAY);
  check(called(env, "TogglePlay"), "play");
  env:tick();
  equal(lastOn(env, "cc", CC.PLAY, 0), 21, "Play lit green");
  hold(env, CC.SHIFT); env:press(CC.PLAY); let(env, CC.SHIFT);
  check(called(env, "TogglePlayStart"), "from the start");
  env:press(CC.RECORD);
  check(called(env, "Record"), "record");
  hold(env, CC.SHIFT); env:press(CC.RECORD); let(env, CC.SHIFT);
  check(called(env, "Overdub"), "overdub");
  env:tick();
  equal(lastOn(env, "cc", CC.RECORD, 0), 5, "Record lit red");
  env:press(CC.QUANTISE);
  equal(env.mpc.sequencer.quantiser.Enabled.value, true, "quantise on");
  env:tick();
  equal(lastOn(env, "cc", CC.QUANTISE, 0), 37, "Quantise lit");
  noFailures(env);
end);

test("snapshots: Shift + pad keeps the mix; a tap brings it back, at once or over the time chosen", function()
  local env = start();
  local t = env.tracks[0];
  t.Volume.value = 0.25;
  env:press(CC.FIXEDLENGTH);
  env:tick();
  equal(lastOn(env, "cc", CC.FIXEDLENGTH, 0), 13, "Fixed Length lit");
  equal(lastOn(env, "cc", scene(0), 0), 13, "scene 1: no morph, chosen");
  hold(env, CC.SHIFT); hit(env, pad(0, 0)); let(env, CC.SHIFT);
  check(logged(env, "snapshot: kept 1 (8 tracks)"), "kept");
  check(not called(env, "aperture.TriggerClip 0 0"), "no clip launched");
  env:tick();
  equal(lastOn(env, "note", pad(0, 0), 0), 3, "the slot lit (white: the last one)");
  t.Volume.value = 1;
  hit(env, pad(0, 0));
  near(t.Volume.value, 0.25, "at once");

  t.Volume.value = 1;
  env:press(scene(2));                                      -- 4 beats: 2 s at 120 BPM
  hit(env, pad(0, 0));
  for _ = 1, 50 do env:tick(); end
  near(t.Volume.value, 0.75 ^ 2, "half way");
  equal(lastOn(env, "cc", scene(7), 0), 21, "the scenes fill up as it goes");
  for _ = 1, 50 do env:tick(); end
  near(t.Volume.value, 0.25, "there");
  env:tick();
  equal(lastOn(env, "cc", scene(2), 0), 13, "the scenes show the morph times again");

  hold(env, CC.CLEAR); hit(env, pad(0, 0)); let(env, CC.CLEAR);
  check(logged(env, "snapshot: forgot 1"), "Clear + pad forgets");
  env:press(CC.FIXEDLENGTH);
  hit(env, pad(0, 0));
  check(called(env, "aperture.TriggerClip 0 0"), "Fixed Length again: clips");
  noFailures(env);
end);

test("plugging in again starts on Session, with the snapshots kept", function()
  local env, lp = start();
  env:press(CC.MUTE);
  env:press(CC.FIXEDLENGTH);
  hold(env, CC.SHIFT); hit(env, pad(1, 1)); let(env, CC.SHIFT);
  env:press(CC.VOLUME);
  lp.OnUnload();
  lp.OnLoad(); env:tick();
  env:press(select(0));
  check(called(env, "aperture.SelectTrack 0"), "track buttons select");
  equal(last(env, 0x00), "\0\0\0", "Session");
  env:press(CC.FIXEDLENGTH);
  env:tick();
  equal(lastOn(env, "note", pad(1, 1), 0), 3, "the snapshot is still there");
  noFailures(env);
end);

-- The step view. Sequencer pressed: the Launchpad reports one of its sequencer layouts (6-16),
-- the script puts it back on Session, and the Launchpad answers with a Session report.
local SEQUENCER_REPORT, SESSION_REPORT = HEADER .. "\0\7\0\0", HEADER .. "\0\0\0\0";
local function ticks(env, n) for _ = 1, n do env:tick(); end end
local function openSteps(env)
  env:sysex(SEQUENCER_REPORT);
  env:sysex(SESSION_REPORT);
  env:tick();
end
local function stepPad(i) return pad(i % 4, 7 - i // 4); end   -- pad 1 of the bank at the bottom left

local READY = 70;                                             -- ticks until both bars are read
local function maxReadsATick(env, n)
  local most = 0;
  for _ = 1, n do
    local before = env.stepReads;
    env:tick();
    most = math.max(most, env.stepReads - before);
  end
  return most;
end
local function count(env, text)
  local n = 0;
  for _, c in ipairs(env.calls) do if c == text then n = n + 1; end end
  return n;
end

test("Sequencer opens the step view: two bars of the MPC's steps on top, a bank's pads below", function()
  local env = start();
  env.stepNotes[1], env.stepNotes[6] = true, true;
  env.stepBarNotes[1] = { [3] = true };
  env.stepPage = 1;                                           -- left on bar 2 on the MPC
  env.mpc.tracks.currentTrack.Colour.value = 0xFF00FF00;
  env.mpc.controlSurface.pads.virtual[2].Colour.value = 0xFFFF0000;
  env.lastHit = 3;
  env:tick();                                                 -- the colour counts as a track change
  openSteps(env);
  equal(last(env, 0x00), "\0\0\0", "back on the Session layout");
  check(logged(env, "steps: the MPC's step sequencer (Drum Seq), last hit pad 3"), "logged");
  check(not logged(env, "steps: off"), "the Launchpad's Session answer doesn't close it");
  check(maxReadsATick(env, READY) <= 8, "never more than 8 reads a tick");
  equal(env.stepPage, 0, "the MPC's step buttons back on bar 1");
  check(count(env, "stepSeqPrev.Press") >= 2, "Prev pressed until bar 1 surely shows");
  equal(rgbOf(env, pad(0, 0)), "0 127 0", "bar 1 step 1 has a note: the track's colour");
  equal(rgbOf(env, pad(5, 0)), "0 127 0", "step 6 too");
  equal(lastOn(env, "note", pad(4, 0), 0), 1, "step 5, empty, on a beat");
  equal(lastOn(env, "note", pad(1, 0), 0), 103, "step 2, empty, between beats");
  equal(lastOn(env, "note", pad(0, 1), 0), 1, "step 9 is on the second row");
  equal(rgbOf(env, pad(2, 2)), "0 127 0", "bar 2 step 3, on the third row");
  equal(lastOn(env, "note", pad(0, 2), 0), 1, "bar 2 step 1, empty, on a beat");
  equal(lastOn(env, "note", pad(7, 3), 0), 103, "bar 2 step 16 at the end of row 4");
  equal(lastOn(env, "note", pad(5, 5), 0), 0, "right of the pads dark");
  local reads = env.stepReads;
  ticks(env, 10);
  check(env.stepReads - reads <= 3, "then one read every 0.1 s: " .. (env.stepReads - reads));
  local target, route = env:note(stepPad(0), 90, 0);
  equal(target, "virtualPad", "pad 1 plays the MPC's pad");
  equal(route.pad, 0, "A01");
  equal(env.routes["note:0:" .. stepPad(15)].pad, 15, "pad 16 at the top right: A16");
  equal(lastOn(env, "note", stepPad(2), 2), 5, "the last hit pad (A03) pulses in its colour");
  equal(lastOn(env, "cc", scene(0), 0), 3, "scene 1: bank A, shown");
  equal(lastOn(env, "cc", scene(1), 0), 1, "scene 2: bank B");
  equal(lastOn(env, "cc", scene(4), 0), 0, "scene 5 dark");
  equal(lastOn(env, "cc", CC.LEFT, 0), 0, "Left dark: nothing before bar 1");
  equal(lastOn(env, "cc", CC.RIGHT, 0), 0, "Right dark: a clip counts as 2 bars until it plays");
  noFailures(env);
end);

test("a step tapped on the Launchpad taps the MPC's, on its bar: shown at once, read again a moment later", function()
  local env = start();
  openSteps(env);
  ticks(env, READY);
  hit(env, pad(2, 1));
  check(called(env, "stepSequencer.Tap 11"), "bar 1 step 11 tapped on the MPC at once");
  check(env.stepNotes[11], "on bar 1");
  env:tick();
  equal(rgbOf(env, pad(2, 1)), "127 127 127", "shown as a note at once (a track with no colour: white)");
  env.stepNotes[11] = nil;                                   -- the MPC didn't keep it
  ticks(env, 5);
  equal(lastOn(env, "note", pad(2, 1), 0), 103, "the MPC's light wins");
  hit(env, pad(1, 3));                                        -- bar 2 step 10
  check(called(env, "stepSequencer.Tap 10"), "tapped at once");
  env:tick();
  equal(rgbOf(env, pad(1, 3)), "127 127 127", "shown at once");
  check(env.stepBarNotes[1][10], "on bar 2: the page turned first");
  ticks(env, 30);
  equal(env.stepPage, 1, "the step buttons stay on bar 2, tapped last");
  equal(rgbOf(env, pad(1, 3)), "127 127 127", "still a note, as read");
  hit(env, pad(1, 3)); hit(env, pad(2, 3));                   -- two taps in one tick: both, in order
  env:tick();
  check(not env.stepBarNotes[1][10] and env.stepBarNotes[1][11], "both landed on bar 2");
  noFailures(env);
end);

-- The MPC playing on: `pulses` more of the sequence (40 a tick: 120 BPM, a tick 20 ms), which
-- loops its 4 bars; the clip launched at env.launch (counted the same way) following.
local function playOn(env, pulses)
  for _ = 1, pulses // 40 do
    env.abs = env.abs + 40;
    env.playhead = env.abs % env.loopEnd;
    if env.launch and env.abs >= env.launch then env.clipAt = env.abs - env.launch; end
    env:tick();
  end
end
-- Play pressed (stopped at the top): clip (0, 0) plays from the top if it's on.
local function play(env, clipOn)
  env.abs, env.playhead = 0, 0;
  if clipOn then
    env.aperture.clipProperties[0][0].State.value = 4;
    env.playingClips["0:0"], env.launch = true, 0;
  end
  env.mpc.sequencer.Playing.value = true;
end
-- Clip (0, 0) launched while the MPC plays: queued, then playing from the next bar line.
local function launch(env)
  local c = env.aperture.clipProperties[0][0];
  c.State.value = 3;
  env.launch = (env.abs // 3840 + 1) * 3840;
  playOn(env, env.launch - env.abs);
  c.State.value = 4;
  env.playingClips["0:0"] = true;
end
local WHITE = 3;

test("step view: the playhead follows the clip from its launch, not the sequence; its length from the MPC's light", function()
  local env = start();
  env.stepBars = 3;                                           -- a 3-bar clip, in a 4-bar sequence
  env.stepBarNotes[2] = { [5] = true };                       -- bar 3 step 5
  openSteps(env);
  ticks(env, READY);
  env:press(CC.RIGHT);
  check(not logged(env, "steps: bars 3-4"), "Right: nothing yet, bars 3-4 aren't known");
  play(env, false);
  playOn(env, 2000);
  launch(env);                                                -- in the sequence's bar 1: plays from its bar 2
  playOn(env, 960 * 2 + 240 + 120);                           -- the clip's bar 1, beat 3 and a 16th
  equal(lastOn(env, "note", pad(1, 1), 0), WHITE, "the playhead on the clip's bar 1 step 10 (the sequence's bar 2)");
  playOn(env, 3840);
  equal(lastOn(env, "note", pad(1, 3), 0), WHITE, "the clip's bar 2 step 10, on row 4");
  check(lastOn(env, "note", pad(1, 1), 0) ~= WHITE, "bar 1's step 10 no longer");
  playOn(env, 3840);
  equal(lastOn(env, "cc", CC.RIGHT, 0), 1, "Right lit: the light wasn't in bar 1 for two bars, so 3 at least");
  check(not logged(env, "steps: the clip is"), "its length not yet known");
  playOn(env, 3840);                                          -- the light in bar 1 again
  check(logged(env, "steps: the clip is 3 bars"), "3 bars, from the light");
  check(not logged(env, "doesn't fit"), "it all fitted");
  playOn(env, 27960 - env.abs);                               -- the sequence's bar 4 step 5, the clip's bar 1 step 5
  equal(env.playhead // 3840, 3, "(the sequence in its bar 4)");
  equal(lastOn(env, "note", pad(4, 0), 0), WHITE, "the playhead on the clip's bar 1 step 5");
  env:press(CC.RIGHT);
  check(logged(env, "steps: bars 3-4"), "Right: bars 3-4");
  playOn(env, 40 * 40);
  equal(env.stepPage, 2, "the MPC's step buttons rest on bar 3");
  equal(rgbOf(env, pad(4, 0)), "127 127 127", "bar 3 step 5 on the top row");
  equal(lastOn(env, "note", pad(0, 2), 0), 0, "no bar 4: rows 3-4 dark");
  equal(lastOn(env, "cc", CC.RIGHT, 0), 0, "Right dark: nothing after bar 3");
  playOn(env, (3840 * 2 + 960 * 3 + 120 - (env.abs - env.launch)) % 11520);   -- the clip's bar 3 step 13
  equal(lastOn(env, "note", pad(4, 1), 0), WHITE, "the playhead on bar 3 step 13");
  check(not logged(env, "doesn't fit"), "still fits, read on bar 3");
  env.mpc.sequencer.Playing.value = false;
  ticks(env, 3);
  equal(lastOn(env, "note", pad(4, 1), 0), 1, "stopped: no playhead (an empty step on a beat)");
  env:press(CC.LEFT);
  check(logged(env, "steps: bars 1-2"), "Left: bars 1-2");
  ticks(env, 40);
  equal(env.stepPage, 0, "resting on bar 1");
  env.selectedSlot = { 1, 0 };                                -- another clip, never played
  ticks(env, READY);
  check(logged(env, "steps: another clip selected"), "logged");
  equal(lastOn(env, "cc", CC.RIGHT, 0), 0, "Right dark: its length isn't known");
  env.selectedSlot = { 0, 0 };                                -- the first again
  ticks(env, READY);
  equal(lastOn(env, "cc", CC.RIGHT, 0), 1, "Right lit: its 3 bars are remembered");
  noFailures(env);
end);

test("step view: a clip launched before it opened has its playhead at once; Play after Stop starts it again", function()
  local env = start();
  env.stepBars = 2;
  play(env, false);
  playOn(env, 3840 * 2 + 1000);
  launch(env);                                                -- in Session: from the sequence's bar 4
  playOn(env, 3840 + 960 + 120);                              -- the sequence wrapped; the clip's bar 2 beat 2
  openSteps(env);
  ticks(env, 2);
  equal(lastOn(env, "note", pad(4, 2), 0), WHITE, "at once: the clip's bar 2 step 5");
  env.mpc.sequencer.Playing.value = false;                    -- Stop, and Play: the clip queues, and
  ticks(env, 10);                                             -- starts from the next bar line
  env.aperture.clipProperties[0][0].State.value = 3;
  env.playingClips["0:0"] = nil;
  env.mpc.sequencer.Playing.value = true;
  env.launch = nil;
  playOn(env, 400);
  check(lastOn(env, "note", pad(5, 2), 0) ~= WHITE and lastOn(env, "note", pad(6, 2), 0) ~= WHITE, "queued: no playhead");
  env.launch = (env.abs // 3840 + 1) * 3840;
  playOn(env, env.launch - env.abs);
  env.aperture.clipProperties[0][0].State.value = 4;
  env.playingClips["0:0"] = true;
  playOn(env, 960 + 120);
  equal(lastOn(env, "note", pad(4, 0), 0), WHITE, "playing again from its start: bar 1 step 5");
  noFailures(env);
end);

test("step view: opened on a clip that has looped, its length not known: the light puts the playhead in view", function()
  local env = start();
  env.stepBars = 2;
  play(env, true);
  playOn(env, 3840 * 2 + 120);                                -- looped once: its bar 1 again
  openSteps(env);
  ticks(env, 2);
  check(lastOn(env, "note", pad(0, 0), 0) ~= WHITE, "at first it's counted on, out of view (bar 3)");
  playOn(env, 40 * 80);                                       -- the step buttons home and read; a look
  local e = (env.abs // 240) % 32;
  equal(lastOn(env, "note", pad(e % 8, e // 8), 0), WHITE, "in view, where the clip is (16th " .. e .. ")");
  check(not logged(env, "steps: the clip is"), "its length still unknown");
  noFailures(env);
end);

test("step view: Play from the top, a one-bar clip: one bar shown once the light tells", function()
  local env = start();
  env.stepBars = 1;
  env.stepNotes[3] = true;
  openSteps(env);
  ticks(env, READY);
  play(env, true);
  playOn(env, 3840 * 2 + 960);
  check(logged(env, "steps: the clip is 1 bar"), "logged");
  equal(lastOn(env, "note", pad(0, 2), 0), 0, "rows 3-4 dark");
  local taps = count(env, "stepSequencer.Tap 1");
  hit(env, pad(0, 2));
  ticks(env, 2);
  equal(count(env, "stepSequencer.Tap 1"), taps, "a tap there does nothing");
  noFailures(env);
end);

test("step view: the MPC's green light: never taken for a note, and it puts a wrong start right", function()
  local env = start();
  env.stepBars = 2;
  env.stepNotes[1] = true;
  env.mpc.tracks.currentTrack.Colour.value = 0xFF00FF00;      -- notes in green: 0 127 0
  env:tick();
  openSteps(env);
  ticks(env, READY);
  play(env, true);
  env.launch = 960;                                           -- the clip in fact started a beat later
  playOn(env, 3840 * 3);
  check(logged(env, "steps: the playhead, from the MPC's light"), "put right by the light");
  check(logged(env, "steps: the clip is 2 bars"), "and its length");
  local start16 = (env.abs - 960) % 7680 // 240;              -- where the clip is now
  playOn(env, 120);
  for step = 2, 16 do
    local note = pad((step - 1) % 8, (step - 1) // 8);
    check(rgbOf(env, note) ~= "0 127 0", "bar 1 step " .. step .. " is empty, never shown as a note");
  end
  local e = ((env.abs - 960) // 240) % 32;
  local want = pad(e % 8, e // 8);
  equal(lastOn(env, "note", want, 0), WHITE, "the playhead where the clip is (16th " .. e .. ", from " .. start16 .. ")");
  noFailures(env);
end);

test("step view: the light not fitting (a clip started unheard): learnt again, the MPC's step buttons sent home", function()
  local env = start();
  env.stepBars = 2;
  openSteps(env);
  ticks(env, READY);
  play(env, true);
  playOn(env, 3840 * 3);
  check(logged(env, "steps: the clip is 2 bars"), "2 bars");
  env.launch = env.launch + 3840;                             -- started again unheard: a bar out
  local prevs = count(env, "stepSeqPrev.Press");
  playOn(env, 3840 * 4);
  check(logged(env, "doesn't fit"), "noticed");
  check(count(env, "stepSeqPrev.Press") - prevs >= 16, "the step buttons sent back to bar 1");
  local e = ((env.abs - env.launch) // 240) % 32;
  equal(lastOn(env, "note", pad(e % 8, e // 8), 0), WHITE, "the playhead right again");
  noFailures(env);
end);

test("step view: another clip selected on the MPC: its light, before that's noticed, doesn't count for this one", function()
  local env = start();
  env.stepBars = 2;
  openSteps(env);
  ticks(env, READY);
  play(env, true);
  playOn(env, 3840 * 3);
  check(logged(env, "steps: the clip is 2 bars"), "2 bars");
  env.selectedSlot = { 1, 0 };                                -- another clip, a bar out from this one
  env.launch = env.launch + 3840;
  playOn(env, 3840 * 2);
  check(logged(env, "steps: another clip selected"), "noticed");
  check(not logged(env, "doesn't fit"), "its light never taken for the first clip's");
  env.selectedSlot = { 0, 0 };
  ticks(env, 20);
  equal(lastOn(env, "cc", CC.RIGHT, 0), 0, "the first clip's 2 bars still known: Right dark");
  noFailures(env);
end);

test("step view: opened again on the same clip it shows at once, where it was; bars read before show at once", function()
  local env = start();
  env.stepBars = 4;
  env.stepNotes[2] = true;
  env.stepBarNotes[2] = { [5] = true };
  play(env, true);
  openSteps(env);
  playOn(env, 3840 * 4 + 960);
  check(logged(env, "steps: the clip is 4 bars"), "4 bars, known");
  env.mpc.sequencer.Playing.value = false;
  env:press(CC.RIGHT);
  ticks(env, READY);
  equal(rgbOf(env, pad(4, 0)), "127 127 127", "bars 3-4: bar 3 step 5");
  env:press(CC.LEFT);
  equal(rgbOf(env, pad(1, 0)), "127 127 127", "Left: bar 1 step 2 at once, as read before");
  env:press(CC.RIGHT);
  equal(rgbOf(env, pad(4, 0)), "127 127 127", "Right: bar 3 step 5 at once");
  ticks(env, READY);
  env:sysex(SESSION_REPORT);
  check(logged(env, "steps: off"), "left");
  local prevs = count(env, "stepSeqPrev.Press");
  openSteps(env);
  equal(rgbOf(env, pad(4, 0)), "127 127 127", "opened again: bars 3-4, lit at once");
  ticks(env, READY);
  equal(count(env, "stepSeqPrev.Press") - prevs, 1, "not sent to bar 1: one Prev, back from reading bar 4");
  equal(env.stepPage, 2, "on bar 3");
  env.selectedSlot = { 2, 0 };                                -- another clip
  ticks(env, READY);
  equal(env.stepPage, 0, "another clip: its bar 1");
  equal(count(env, "stepSeqPrev.Press") - prevs, 4, "two Prev presses from bar 3 (and one back from bar 2)");
  noFailures(env);
end);

test("step view: scenes and Up / Down choose the bank; the last hit pad pulses and its steps are read", function()
  local env = start();
  openSteps(env);
  ticks(env, READY);
  env:press(scene(1));
  equal(env.routes["note:0:" .. stepPad(0)].pad, 16, "bank B: pad 1 is B01");
  check(logged(env, "steps: pads of bank B"), "logged");
  env:press(CC.DOWN);
  equal(env.routes["note:0:" .. stepPad(0)].pad, 32, "Down: bank C");
  env:press(CC.UP); env:press(CC.UP); env:press(CC.UP);
  equal(env.routes["note:0:" .. stepPad(0)].pad, 0, "Up stops at bank A");
  equal(#env.routeErrors, 0, "no route mapped twice");
  env.lastHit = 20;                                           -- B04 hit on the MPC
  env:press(scene(1));
  local reads = env.stepReads;
  ticks(env, 20);
  equal(lastOn(env, "note", stepPad(3), 2), 3, "B04 pulses (no colour: white)");
  check(env.stepReads - reads >= 32, "both bars read again: " .. (env.stepReads - reads));
  noFailures(env);
end);

test("leaving the step view: Session (the clips), Sequencer again (stays), Shift + Sequencer (the Launchpad's own), a layout, a fader button, unplugging", function()
  local env, lp = start();
  openSteps(env);
  ticks(env, READY);
  env:sysex(SEQUENCER_REPORT);                                -- Sequencer again
  check(not logged(env, "steps: off"), "Sequencer again: still the step view");
  equal(last(env, 0x00), "\0\0\0", "the Launchpad back on Session");
  env:sysex(SESSION_REPORT);                                  -- its answer
  local sent = #env.sent;
  env:tick();
  check(not logged(env, "steps: off"), "its answer doesn't close it");
  check(#env.sent > sent, "the step view lit again after the Launchpad's own sequencer");
  equal(env:note(stepPad(0), 100, 0), "virtualPad", "the pads still play the MPC's");
  ticks(env, 20);
  env:press(CC.SESSION);                                      -- the Launchpad already shows Session: CC 93 only
  check(logged(env, "steps: off"), "Session closes it");
  env:tick();
  equal(env:note(stepPad(0), 100, 0), "script", "the pads are the clips again");
  check(not logged(env, "Launchpad shows: its own sequencer"), "not the Launchpad's own sequencer");
  equal(#env.routeErrors, 0, "no route mapped twice");
  openSteps(env);
  check(logged(env, "steps: the MPC's step sequencer"), "Sequencer from the clips: the step view again");
  ticks(env, 20);
  hold(env, CC.SHIFT);
  env:sysex(SEQUENCER_REPORT);
  check(logged(env, "Launchpad shows: its own sequencer"), "Shift + Sequencer: the Launchpad's own");
  equal(env:note(pad(0, 0), 100, 0), "through", "its notes go to the MPC's track");
  env:sysex(SESSION_REPORT);
  equal(env:note(pad(0, 0), 100, 0), "script", "Session: the clips");
  hold(env, CC.SHIFT);
  env:sysex(SEQUENCER_REPORT);
  equal(env:note(pad(0, 0), 100, 0), "through", "Shift + Sequencer from the clips: the Launchpad's own, not the step view");
  let(env, CC.SHIFT);
  env:sysex(SESSION_REPORT);
  openSteps(env);
  ticks(env, 20);
  env:sysex(HEADER .. "\0\4\0\0");                         -- Note
  check(logged(env, "Launchpad shows: note"), "Note: leaves it for the notes");
  env:sysex(SESSION_REPORT);
  openSteps(env);
  env:press(CC.VOLUME);
  equal(last(env, 0x00), "\1\0\0", "Volume: the faders");
  equal(env:note(stepPad(0), 100, 0), "script", "the pads routed back");
  openSteps(env);
  env:press(CC.FIXEDLENGTH);
  env:tick();
  equal(lastOn(env, "note", pad(0, 0), 0), 0, "Fixed Length: the snapshots (none kept)");
  openSteps(env);
  lp.OnUnload();
  equal(env:countRoutes(), 0, "unplugged in the step view: nothing left routed");
  lp.OnLoad(); env:tick();
  equal(env:note(stepPad(0), 100, 0), "script", "plugged in again: the clips");
  noFailures(env);
end);

suite.finish();
