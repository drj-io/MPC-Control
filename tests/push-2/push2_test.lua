-- Push 2: loads the real push2.lua against the stubbed MPC (tests/lib/mpc_stub.lua).
-- Run from anywhere: lua tests/push-2/push2_test.lua   (or tests/run.sh push-2)
local root = (arg and arg[0] or ""):match("^(.*)/tests/") or ".";
local stub = dofile(root .. "/tests/lib/mpc_stub.lua");
local suite = stub.suite();
local test, check, equal = suite.test, suite.check, suite.equal;

local SCRIPT = root .. "/controllers/push-2/push2.lua";

-- Palette indices and channels the script uses (see push2.lua).
local OFF, GREY, WHITE, GREEN, GREEN_DIM, RED, RED_DIM, ORANGE, ORANGE_DIM, BLUE, BLUE_DIM, PLAY = 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63;
local DIM = 27;      -- an MPC colour's dim copy is this far above it in the palette
local PULSE, BLINK16, BLINK8 = 9, 12, 13;
local READY, WILL_PLAY, PLAYING, WILL_STOP, RECORDING = 2, 3, 4, 5, 7;
local CC = { swing = 15, scale = 58, lower = 20, stopClip = 29, setup = 30, layout = 31, scene = 36, left = 44, right = 45, select = 48, shift = 49,
             note = 50, session = 51, mute = 60, solo = 61, pageRight = 63, encoder = 71, master = 79,
             tempo = 14, play = 85, record = 86, upper = 102, undo = 119, metronome = 9, tapTempo = 3,
             automate = 89,
             -- the MPC keys (masterKey is the Master button; master above is the master encoder)
             masterKey = 28, convert = 35, addDevice = 52, addTrack = 53, repeatKey = 56, accent = 57, user = 59,
             new = 87, duplicate = 88, fixedLength = 90, device = 110, browse = 111, mix = 112, clip = 113,
             delete = 118 };

-- A fake MPC with the script loaded, the Push "plugged in" and the settle timer fired.
local function start(options)
  local env = stub.new(options);
  local push2 = env:load(SCRIPT, "push2");
  push2.OnLoad();
  env:tick();
  return env, push2;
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

local function callsText(env) return table.concat(env.calls, "; "); end

-- The next theme: Setup opens the settings, the button under Theme steps it, Setup closes them.
local function nextTheme(env) env:press(CC.setup); env:press(CC.upper); env:press(CC.setup); end

test("loads without io/os, creates no globals, reports itself", function()
  local env = stub.new();
  env:load(SCRIPT, "push2");
  equal(#env.globals, 0, "globals created (" .. table.concat(env.globals, ",") .. ")");
  check(env.logs[1] == "push2: script file loaded", "first log line: " .. tostring(env.logs[1]));
  equal(env.logs[2], "push2: settings: theme studio, play colour theme, keys C Major, chromatic (no settings.txt)", "second log line");
  equal(env:countRoutes(), 0, "routes before a Push is attached");
end);

test("OnLoad routes the surface; OnUnload and a second OnLoad leave nothing behind", function()
  local env, push2 = start();
  noFailures(env);
  -- 64 pads + 12 touch notes on the script; tap tempo on the MPC's control
  local notes = 0;
  for key, route in pairs(env.routes) do if key:find("^note:") and route.target == "script" then notes = notes + 1; end end
  equal(notes, 76, "notes routed to the script");
  equal(env.routes["cc:0:3"].target, "control", "tap tempo target");
  equal(env.routes["cc:0:3"].control, "Tap Tempo", "tap tempo control name");
  check(env.routes["cc:0:64"] == nil and env.routes["cc:0:69"] == nil, "the pedal CCs must stay unmapped");
  local routes, listeners = env:countRoutes(), env.listenerCount;
  check(listeners > 128, "clip listeners registered");

  push2.OnLoad(); env:tick();           -- plugged in again without an unload
  equal(env:countRoutes(), routes, "routes after a second OnLoad");
  equal(env.listenerCount, listeners, "listeners after a second OnLoad");
  noFailures(env);

  push2.OnUnload();
  equal(env:countRoutes(), 0, "routes after OnUnload");
  equal(env.listenerCount, 0, "listeners after OnUnload");
  equal(env.timerMs, nil, "timer after OnUnload");
  noFailures(env);
end);

test("no clip workflow: red pads, nothing routed, input ignored", function()
  local env, push2 = start({ clipWorkflow = false });
  equal(env:countRoutes(), 0, "routes");
  local _, colour = env:lastSent("note", 36);
  equal(colour, 127, "pad colour (the Push's default red)");
  push2.HandleMIDINoteOn(0, 36, 100);
  push2.HandleMIDICC(0, CC.play, 127);
  equal(#env.calls, 0, "MPC calls");
  push2.OnUnload();
end);

test("palette: 66 entries, 8-bit values split 7+1, then reapplied before the first paint", function()
  local env = stub.new();
  local push2 = env:load(SCRIPT, "push2");
  push2.OnLoad();
  env:clearSent();
  env:tick();
  local header = string.char(0x00, 0x21, 0x1D, 0x01, 0x01);
  local entries, reapplyAt, firstLedAt = {}, nil, nil;
  for i, m in ipairs(env.sent) do
    if m.kind == "sysex" then
      equal(m.bytes:sub(1, 5), header, "sysex header");
      if m.bytes:byte(6) == 0x03 then equal(#m.bytes, 15, "palette message length"); entries[m.bytes:byte(7)] = m.bytes;
      elseif m.bytes:byte(6) == 0x05 then reapplyAt = i; end
    elseif not firstLedAt then firstLedAt = i; end
  end
  local count = 0;
  for index in pairs(entries) do
    count = count + 1;
    check(index >= 45 and index <= 117, "palette index " .. index .. " outside the script's range");
  end
  equal(count, 73, "palette entries (7 soft note colours + 12 fixed colours + 27 MPC colours, full and dim)");
  -- The soft green: 00FF00 a quarter of the way to white (40 FF 40), at 40% (1A 66 1A).
  equal(entries[45]:sub(8), string.char(0x1A, 0, 0x66, 0, 0x1A, 0, 0x60, 0), "the first soft note colour");
  equal(entries[PLAY]:sub(8), string.char(0x7F, 1, 0x7F, 1, 0x7F, 1, 0x7F, 1), "the play colour is white by default");
  check(reapplyAt and firstLedAt and reapplyAt < firstLedAt, "reapply must come before the LEDs");
  -- white = FF FF FF, white FF: each FF is sent as 7F 01
  equal(entries[WHITE]:sub(8), string.char(0x7F, 1, 0x7F, 1, 0x7F, 1, 0x7F, 1), "white entry");
  -- the first MPC colour's dim copy is 27 above it
  check(entries[64] and entries[64 + 27], "MPC colour entries");
end);

test("pads map to the clip window: top-left pad is clip (0,0); Select selects only", function()
  local env = start();
  env:note(92, 100);                    -- top row, first column
  env:note(36, 100);                    -- bottom-left
  env:note(99, 100);                    -- top-right
  local got = table.concat(env.calls, "; ");
  check(got:find("aperture.SelectClip 0 0; aperture.TriggerClip 0 0", 1, true), got);
  check(got:find("aperture.SelectClip 0 7; aperture.TriggerClip 0 7", 1, true), got);
  check(got:find("aperture.SelectClip 7 0; aperture.TriggerClip 7 0", 1, true), got);
  env.calls = {};
  env:cc(CC.select, 127); env:note(37, 100); env:cc(CC.select, 0);
  equal(table.concat(env.calls, "; "), "aperture.SelectClip 1 7", "with Select held");
  env.calls = {};
  env:note(37, 0);                      -- a release does nothing
  equal(#env.calls, 0, "calls on pad release");
end);

test("clip LEDs follow state and colour; unchanged state sends nothing", function()
  local env = start();
  local c = env.aperture.clipProperties[2][7];     -- column 2, bottom row = note 38
  env:clearSent();
  c.Colour.value = 0xFF00FF00;          -- the MPC's second colour -> palette 65
  equal(#env.sent, 0, "an empty slot's colour alone changes nothing");
  c.State.value = READY;
  local channel, colour = env:lastSent("note", 38);
  equal(channel, 0, "ready: channel"); equal(colour, 65, "ready: colour");
  equal(#env.sent, 1, "ready: one message");

  env:clearSent();
  c.State.value = PLAYING;              -- the clip's colour on channel 0, then the pulse to the play colour
  equal(#env.sent, 2, "playing: two messages");
  equal(env.sent[1].channel, 0, "playing: first channel"); equal(env.sent[1].value, 65, "playing: from the clip's colour");
  equal(env.sent[2].channel, PULSE, "playing: animation"); equal(env.sent[2].value, PLAY, "playing: to the play colour");

  env:clearSent();
  c.State.value = WILL_PLAY;            -- queued: blinks between the two
  equal(env.sent[1].value, 65, "queued: from the clip's colour");
  equal(env.sent[2].channel, BLINK8, "queued: animation"); equal(env.sent[2].value, PLAY, "queued: to the play colour");

  c.State.value = WILL_STOP;
  channel, colour = env:lastSent("note", 38);
  equal(channel, BLINK16, "stopping: animation"); equal(colour, PLAY, "stopping: colour");
  c.State.value = RECORDING;
  channel, colour = env:lastSent("note", 38);
  equal(channel, PULSE, "recording: animation"); equal(colour, RED, "recording: colour");

  env:clearSent();
  c.State.value = READY;                -- back to a static colour: a channel-0 message
  equal(#env.sent, 1, "back to ready: one message"); equal(env.sent[1].channel, 0, "back to ready: channel");
  env:clearSent();
  c.Colour.value = 0xFF123456;          -- not an MPC colour: nearest one, and it is logged once
  channel, colour = env:lastSent("note", 38);
  check(colour >= 64 and colour <= 90, "unknown colour maps into the MPC colours, got " .. tostring(colour));
  c.State.value = READY;
  equal(#env.sent, 1, "no resend for an unchanged LED");
  c.Colour.value = 0;                   -- a ready clip with no colour is white, never dark
  channel, colour = env:lastSent("note", 38);
  equal(colour, WHITE, "ready clip without a colour");
end);

test("pad note 36 and scene CC 36 keep separate LED state", function()
  local env = start();
  env:clearSent();
  env.aperture.sceneProperties[7].State.value = PLAYING;     -- bottom scene button = CC 36
  local _, sceneColour = env:lastSent("cc", 36);
  equal(sceneColour, PLAY, "scene button");
  local c = env.aperture.clipProperties[0][7];               -- bottom-left pad = note 36
  c.State.value = READY;
  local _, padColour = env:lastSent("note", 36);
  equal(padColour, WHITE, "pad");
  env:clearSent();
  env.aperture.sceneProperties[7].State.value = WILL_PLAY;
  equal(env.sent[#env.sent].kind, "cc", "the scene change is a CC");
  equal(env.sent[#env.sent].channel, BLINK8, "queued scene blinks");
end);

test("scene buttons launch rows: CC 43 is the top row", function()
  local env = start();
  env.calls = {};
  env:press(43); env:press(36);
  equal(table.concat(env.calls, "; "), "aperture.TriggerRow 0; aperture.TriggerRow 7", "rows");
end);

test("Play: press acts, release doesn't, Shift plays from the start; LED follows the MPC", function()
  local env = start();
  env.calls = {};
  env:cc(CC.play, 127);
  equal(table.concat(env.calls, "; "), "TogglePlay", "press");
  local _, colour = env:lastSent("cc", CC.play);
  equal(colour, GREEN, "LED while playing");
  env:cc(CC.play, 0);
  equal(#env.calls, 1, "release");
  env.mpc.sequencer.Playing.value = false;      -- stopped on the MPC itself
  _, colour = env:lastSent("cc", CC.play);
  equal(colour, GREY, "LED when stopped");
  env:cc(CC.shift, 127); env:press(CC.play); env:cc(CC.shift, 0);
  equal(env.calls[2], "TogglePlayStart", "Shift + Play");
  noFailures(env);
end);

test("Record, Overdub, Metronome, Undo/Redo, Automate", function()
  local env = start();
  env.calls = {};
  env:press(CC.record);
  local channel, colour = env:lastSent("cc", CC.record);
  equal(channel, BLINK8, "primed record blinks"); equal(colour, RED, "record colour");
  env.mpc.sequencer.RecordState.value = 2;
  channel, colour = env:lastSent("cc", CC.record);
  equal(channel, 0, "recording is steady"); equal(colour, RED, "recording colour");
  env.mpc.sequencer.RecordState.value = 0;
  env:cc(CC.shift, 127); env:press(CC.record); env:press(CC.undo); env:cc(CC.shift, 0);
  env:press(CC.undo);
  equal(table.concat(env.calls, "; "), "Record; Overdub; Redo; Undo", "calls");
  _, colour = env:lastSent("cc", CC.record);
  equal(colour, ORANGE, "overdub colour");

  env:press(CC.metronome);
  equal(env.mpc.sequencer.MetronomeEnabled.value, true, "metronome on");
  _, colour = env:lastSent("cc", CC.metronome);
  equal(colour, WHITE, "metronome LED");
  -- Shift + Metronome is the count-in before a recording: the metronome itself is left alone.
  env.calls = {};
  env:cc(CC.shift, 127); env:press(CC.metronome);
  equal(table.concat(env.calls, "; "), "SetCountInEnable false; ShowTUIFeedback Push 2: count-in off", "the count-in is switched off, and the MPC's screen says so");
  env:press(CC.metronome); env:cc(CC.shift, 0);
  equal(env.countIn, true, "and on again");
  check(logged(env, "push2: count-in: on"), "the journal says so");
  equal(env.mpc.sequencer.MetronomeEnabled.value, true, "the metronome is as it was");
  env:press(CC.automate);
  _, colour = env:lastSent("cc", CC.automate);
  equal(colour, GREEN, "automation Read");
  env:press(CC.automate);
  _, colour = env:lastSent("cc", CC.automate);
  equal(colour, RED, "automation Write");
  noFailures(env);
end);

test("tempo encoder: 1 BPM a click, 0.1 with Shift, clamped", function()
  local env = start();
  local bpm = env.mpc.project.BPM;
  env:cc(CC.tempo, 1); equal(bpm.value, 121, "one click up");
  env:cc(CC.tempo, 127); env:cc(CC.tempo, 127); equal(bpm.value, 119, "two clicks down");
  env:cc(CC.tempo, 124); equal(bpm.value, 115, "four at once down");
  env:cc(CC.shift, 127); env:cc(CC.tempo, 3); env:cc(CC.shift, 0);
  check(math.abs(bpm.value - 115.3) < 1e-9, "Shift = tenths, got " .. bpm.value);
  bpm.value = 299.5; env:cc(CC.tempo, 5); equal(bpm.value, 300, "upper limit");
  bpm.value = 31; env:cc(CC.tempo, 120); equal(bpm.value, 30, "lower limit");
  noFailures(env);
end);

test("encoders: volume by default (square law), pan, sends, master, empty columns", function()
  local env = start({ tracks = 3 });
  local t0 = env.tracks[0];
  t0.Volume.value = 0.25;               -- position 0.5
  env:cc(CC.encoder, 10);               -- 10 steps of 1/200
  check(math.abs(t0.Volume.value - 0.55 ^ 2) < 1e-9, "volume up, got " .. t0.Volume.value);
  env:cc(CC.encoder, 118);              -- 10 steps back
  check(math.abs(t0.Volume.value - 0.25) < 1e-9, "volume back, got " .. t0.Volume.value);
  env:cc(CC.shift, 127); env:cc(CC.encoder, 10); env:cc(CC.shift, 0);
  check(math.abs(t0.Volume.value - 0.51 ^ 2) < 1e-9, "Shift = fine, got " .. t0.Volume.value);
  t0.Volume.value = 0.999; env:cc(CC.encoder, 63); equal(t0.Volume.value, 1.0, "stops at the top");
  t0.Volume.value = 0; env:cc(CC.encoder, 65); equal(t0.Volume.value, 0, "stops at the bottom");

  equal(env:cc(CC.encoder + 5, 10), "script", "encoder over an empty column is still taken");
  local master = env.mpc.tracks.masterTracks[0];
  master.Volume.value = 0.25; env:cc(CC.master, 20);
  check(math.abs(master.Volume.value - 0.6 ^ 2) < 1e-9, "master, got " .. master.Volume.value);

  env:press(CC.upper + 1);              -- Pan
  local _, colour = env:lastSent("cc", CC.upper + 1);
  equal(colour, WHITE, "Pan button lit");
  _, colour = env:lastSent("cc", CC.upper);
  equal(colour, GREY, "Volume button dim");
  env:cc(CC.encoder + 1, 20);
  check(math.abs(env.tracks[1].Pan.value - 0.6) < 1e-9, "pan is linear, got " .. env.tracks[1].Pan.value);
  env:press(CC.upper + 4);              -- Send 3
  env:cc(CC.encoder + 2, 40);
  check(math.abs(env.tracks[2].Send3.value - 0.2) < 1e-9, "send 3, got " .. env.tracks[2].Send3.value);
  noFailures(env);
end);

test("Q-Link mode moves the encoder CCs onto Q-Links and back, also on unload", function()
  local env, push2 = start();
  env:press(CC.upper + 6);
  for i = 0, 7 do
    local route = env.routes["cc:0:" .. (CC.encoder + i)];
    equal(route and route.target, "qlink", "encoder " .. i .. " target");
    equal(route.qlink, i, "encoder " .. i .. " Q-Link");
  end
  equal(env:cc(CC.encoder, 5), "qlink", "an encoder turn goes to the MPC, not the script");
  env:cc(CC.shift, 127); equal(env.qlinkFine, true, "Shift = fine adjust");
  env:cc(CC.shift, 0); equal(env.qlinkFine, false, "fine adjust off");
  env:press(CC.upper);                  -- back to Volume
  equal(env.routes["cc:0:71"].target, "script", "back on the script");
  env:press(CC.upper + 6);
  push2.OnUnload();
  equal(env:countRoutes(), 0, "routes after unloading in Q-Link mode");
  noFailures(env);
end);

test("lower row: select, then mute / solo / stop modes, Shift = record arm", function()
  local env = start({ tracks = 4 });
  env.tracks[1].Colour.value = 0xFF00FF00;
  local _, colour = env:lastSent("cc", CC.lower);
  equal(colour, WHITE, "current track (0) is white");
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, 65 + 27, "another track shows its colour, dim");
  _, colour = env:lastSent("cc", CC.lower + 6);
  equal(colour, OFF, "no track: dark");

  env.calls = {};
  env:press(CC.lower + 2);
  equal(env.calls[1], "aperture.SelectTrack 2", "select");
  env.mpc.tracks.currentTrack.Index.value = 2;      -- the MPC reports the new current track
  _, colour = env:lastSent("cc", CC.lower + 2);
  equal(colour, WHITE, "new current track is white");

  env:press(CC.mute);
  _, colour = env:lastSent("cc", CC.mute);
  equal(colour, ORANGE, "Mute button lit");
  env:press(CC.lower + 1);
  equal(env.tracks[1].Mute.value, true, "track 1 muted");
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, ORANGE, "muted track is orange");
  env.tracks[3].Mute.value = true;                  -- muted on the MPC itself
  _, colour = env:lastSent("cc", CC.lower + 3);
  equal(colour, ORANGE, "follows a mute made on the MPC");

  env:press(CC.solo); env:press(CC.lower);
  equal(env.tracks[0].Solo.value, true, "track 0 soloed");
  _, colour = env:lastSent("cc", CC.lower);
  equal(colour, BLUE, "soloed track is blue");

  env:press(CC.stopClip);
  env.calls = {};
  env.aperture.clipProperties[1][3].State.value = PLAYING;
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, RED, "a track with a playing clip is red in stop mode");
  env:press(CC.lower + 1);
  equal(env.calls[1], "aperture.StopClipsOnTrack 1", "stop");
  env:press(CC.stopClip);                           -- the active mode again: back to select
  _, colour = env:lastSent("cc", CC.stopClip);
  equal(colour, RED_DIM, "Stop Clip button dim again");

  env:cc(CC.shift, 127);
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, RED_DIM, "Shift shows record arm");
  env:press(CC.lower + 1);
  equal(env.tracks[1].RecArm.value, true, "armed");
  env.calls = {};
  env:press(CC.stopClip);
  equal(env.calls[1], "StopAllClips", "Shift + Stop Clip");
  env:cc(CC.shift, 0);
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, 65 + 27, "back to the track colour on release");
  noFailures(env);
end);

test("tracks that appear after OnLoad (MPC start-up) are picked up", function()
  local env = stub.new({ tracks = 4 });
  local push2 = env:load(SCRIPT, "push2");
  env.tracks.Count.value = 0;           -- as the MPC reports it while the project is still loading
  push2.OnLoad(); env:tick();
  local _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, OFF, "no tracks yet: dark");
  env.tracks.Count.value = 4;           -- the project has loaded
  _, colour = env:lastSent("cc", CC.lower);
  equal(colour, WHITE, "current track shown once the tracks are there");
  env:press(CC.mute);
  env.tracks[1].Mute.value = true;      -- a mute made on the MPC must reach the lower row
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, ORANGE, "listeners were bound to the new tracks");
  push2.OnUnload();
  equal(env.listenerCount, 0, "listeners after OnUnload");
  noFailures(env);
end);

test("moving the window re-binds the track listeners and repaints", function()
  local env = start({ tracks = 12 });
  local listeners = env.listenerCount;
  env:press(CC.right);
  equal(env.aperture.OriginX.value, 1, "window moved by one");
  equal(env.listenerCount, listeners, "same number of listeners after the move");
  env.tracks[8].Mute.value = true;      -- track 8 is now under column 7
  env:press(CC.mute);
  local _, colour = env:lastSent("cc", CC.lower + 7);
  equal(colour, ORANGE, "column 7 shows track 8");
  env:clearSent();
  env.tracks[0].Mute.value = true;      -- track 0 left the window: no repaint
  equal(#env.sent, 0, "a track outside the window sends nothing");
  env:press(CC.pageRight);
  equal(env.aperture.OriginX.value, 8, "Page moves a whole window (and stops at the edge)");
  noFailures(env);
end);

test("Page and Octave move by up to a window, in single steps", function()
  local env = start({ tracks = 12, matrixColumns = 12, matrixRows = 20 });
  local OCTAVE_DOWN, OCTAVE_UP, PAGE_LEFT = 54, 55, 62;
  env:press(CC.pageRight);
  equal(env.aperture.OriginX.value, 4, "Page right stops at the last column (12 columns)");
  env:press(OCTAVE_DOWN);
  equal(env.aperture.OriginY.value, 8, "Octave down moves eight rows");
  env:press(OCTAVE_DOWN);
  equal(env.aperture.OriginY.value, 12, "then stops at the last row (20 rows)");
  env.calls = {};
  env:press(OCTAVE_UP);
  equal(env.aperture.OriginY.value, 4, "Octave up moves eight rows back");
  env:clearSent();
  env:press(OCTAVE_DOWN);               -- already at the last row but four
  env:press(OCTAVE_DOWN);               -- at the edge: nothing moves, so nothing is sent
  equal(#env.sent > 0, true, "the move to the edge repaints");
  env:clearSent();
  env:press(OCTAVE_DOWN);
  equal(#env.sent, 0, "a press at the edge sends nothing");
  env:press(OCTAVE_UP);
  env:press(PAGE_LEFT);
  equal(env.aperture.OriginX.value, 0, "Page left returns to the first column");
  for _, call in ipairs(env.calls) do
    check(not tostring(call[1]):find("Bank", 1, true), "the MPC's Bank calls are not used");
  end
  noFailures(env);
end);

test("arrows, Page and Octave are lit only where the window can move", function()
  local env = start({ tracks = 12, matrixColumns = 12, matrixRows = 8 });
  local UP, DOWN, OCTAVE_DOWN, OCTAVE_UP, PAGE_LEFT = 46, 47, 54, 55, 62;
  local function lit(cc) local _, colour = env:lastSent("cc", cc); return colour; end
  equal(lit(CC.right), GREY, "right: there are more columns");
  equal(lit(CC.pageRight), GREY, "Page right likewise");
  equal(lit(CC.left), OFF, "left: already at the first column");
  equal(lit(PAGE_LEFT), OFF, "Page left likewise");
  equal(lit(UP), OFF, "up: at the first row");
  equal(lit(DOWN), OFF, "down: only eight rows");
  equal(lit(OCTAVE_UP), OFF, "Octave up likewise");
  equal(lit(OCTAVE_DOWN), OFF, "Octave down likewise");
  env:press(CC.pageRight);
  equal(lit(CC.right), OFF, "right goes dark at the last column");
  equal(lit(CC.left), GREY, "left lights up");
  equal(lit(PAGE_LEFT), GREY, "Page left lights up");
  noFailures(env);
end);

test("Note mode, keys: rows a fourth apart on the MPC's virtual pads; Octave moves them", function()
  local env, push2 = start({ matrixRows = 20 });
  local OCTAVE_DOWN, OCTAVE_UP = 54, 55;
  local function lit(kind, number) local _, colour = env:lastSent(kind, number); return colour; end
  local function pad(note) local r = env.routes["note:0:" .. note]; return r and r.target, r and r.pad; end
  env:press(CC.note);                   -- current track is a Plugin track -> keys
  local target, index = pad(36);
  equal(target, "virtualPad", "bottom-left pad plays an MPC virtual pad"); equal(index, 0, "C1");
  target, index = pad(37);
  equal(index, 1, "one semitone per pad along a row");
  target, index = pad(44);
  equal(index, 5, "the next row starts a fourth up");
  target, index = pad(99);
  equal(index, 42, "top-right pad: 42 semitones above the first");
  equal(env:countRoutes("virtualPad"), 64, "all 64 pads have a note at the lowest octave");
  equal(env:note(5, 100), "script", "encoder touches are still swallowed");
  equal(lit("note", 36), WHITE, "C is bright");
  equal(lit("note", 37), OFF, "C# is dark");
  equal(lit("note", 38), GREY, "D is dim");
  equal(lit("note", 44), GREY, "F, first pad of the second row, is dim");
  equal(lit("cc", OCTAVE_UP), GREY, "Octave up is lit");
  equal(lit("cc", OCTAVE_DOWN), OFF, "Octave down is dark at the lowest octave");

  env:press(OCTAVE_UP);
  target, index = pad(36);
  equal(index, 12, "Octave up: the first pad is C2");
  equal(lit("cc", OCTAVE_DOWN), GREY, "Octave down lights up");
  env:press(OCTAVE_UP);
  equal(select(2, pad(36)), 24, "again: C3");
  equal(lit("cc", OCTAVE_UP), OFF, "Octave up goes dark at the highest octave");
  target, index = pad(99);
  equal(target, "script", "a pad above D#7 goes back to the script (silent)");
  equal(lit("note", 99), OFF, "and is dark");
  equal(select(2, pad(96)), 63, "the last pad in range is D#7");
  equal(env:countRoutes("virtualPad"), 61, "three pads are out of range");
  env:press(OCTAVE_UP);
  equal(select(2, pad(36)), 24, "no further");
  equal(env.aperture.OriginY.value, 0, "the clip window did not move");
  equal(env.mpc.controlSurface.pads.CurrentBank.value, 0, "nor did the pad bank");

  env:press(CC.session);
  equal(env:countRoutes("virtualPad"), 0, "Session: no virtual pad mappings left");
  equal(env:countRoutes("script") >= 64, true, "pads back on the script");
  env:press(OCTAVE_DOWN);
  equal(env.aperture.OriginY.value, 8, "Session mode: Octave moves the clip window");
  env:press(CC.note);
  equal(select(2, pad(36)), 24, "the octave is remembered");
  push2.OnUnload();
  equal(env:countRoutes(), 0, "nothing left after unloading from the keys layout");
  noFailures(env);
end);

test("Note mode, drum pads: Octave steps the MPC's pad bank", function()
  local env = start();
  local OCTAVE_DOWN, OCTAVE_UP = 54, 55;
  local bank = env.mpc.controlSurface.pads.CurrentBank;
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env:press(CC.note);
  local _, colour = env:lastSent("cc", OCTAVE_UP);
  equal(colour, GREY, "Octave up is lit");
  env:press(OCTAVE_UP);
  env:press(OCTAVE_UP);
  equal(bank.value, 2, "two presses up: bank C");
  env:tick();
  local function state() return env.files["/tmp/push2-display.json"]; end
  check(state():find('"pads":"drum"', 1, true), "the state: " .. state());
  check(state():find(',"bank":2', 1, true), "the display is told the bank, to name a pad that is hit: " .. state());
  bank.value = 3;                       -- changed on the MPC itself
  env:tick();
  check(state():find(',"bank":3', 1, true), "and follows it: " .. state());
  bank.value = 2;
  env:press(OCTAVE_DOWN);
  equal(bank.value, 1, "one down: bank B");
  env:press(OCTAVE_DOWN);
  env:press(OCTAVE_DOWN);
  equal(bank.value, 0, "stops at bank A");
  equal(env.aperture.OriginY.value, 0, "the clip window did not move");
  noFailures(env);
end);

-- The drum layout on a drum track, with pad 3 (the Push's note 38) red.
local function drumLayout(options)
  local env, push2 = start(options);
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env:press(CC.note);
  env.mpc.controlSurface.pads[2].Colour.value = 0xFFFF0000;
  return env, push2;
end
local PAD_RED = 66;                    -- the palette index of that red
local function padLight(env, note) local _, colour = env:lastSent("note", note); return colour; end
-- Let the timer fire `times` times; returns the pads whose light was asked for, as text.
local function asked(env, times)
  env.lightAsked = {};
  for _ = 1, times or 1 do env:tick(); end
  return table.concat(env.lightAsked, " ");
end

test("drum pads a sequence plays are green: looked for only while the MPC plays, four pads at a time", function()
  local env = drumLayout();
  local playing = env.mpc.sequencer.Playing;
  equal(asked(env, 3), "", "not playing: no pad's light is asked for");
  equal(env.timerMs, nil, "and the timer rests");

  playing.value = true;
  check(env.timerMs ~= nil, "Play starts the timer");
  equal(asked(env), "1 2 3 4", "playing: four pads");
  equal(asked(env, 3), "5 6 7 8 9 10 11 12 13 14 15 16", "then the others in turn");
  equal(env.timerMs, 25, "every 25 ms");

  local beside = padLight(env, 37);
  env.padLight[3] = 0.71;                -- the sequence plays pad 3: the MPC lights it brighter
  asked(env);
  equal(padLight(env, 38), GREEN, "a pad the sequence sounds is green");
  equal(padLight(env, 37), beside, "the pad beside it is as it was");
  env.padLight[3] = 0.5;
  check((" " .. asked(env) .. " "):find(" 3 ", 1, true), "a pad that was lit is asked about every time: " .. table.concat(env.lightAsked, " "));
  equal(padLight(env, 38), PAD_RED, "the hit is over: the pad's own colour again");
  equal(#env.lightAsked, 4, "still four questions");

  env.padLight[3] = 0.71;
  asked(env);
  equal(padLight(env, 38), GREEN, "hit again");
  env.mpc.controlSurface.pads[2].Colour.value = 0xFF0000FF;
  equal(padLight(env, 38), GREEN, "a colour change meanwhile doesn't put it out");
  env.mpc.controlSurface.pads[2].Colour.value = 0xFFFF0000;
  playing.value = false;
  equal(asked(env), "", "stopped: nothing is asked");
  equal(padLight(env, 38), PAD_RED, "and no pad stays green");
  equal(asked(env, 3), "", "nor later");
  equal(env.timerMs, nil, "the timer rests again");
  noFailures(env);
end);

test("drum pads a sequence plays: pads without a sound are asked about less; a light that stays is not a hit", function()
  local env = drumLayout();
  for pad = 5, 16 do env.padLight[pad] = 0.03; end      -- no sound on these
  env.mpc.sequencer.Playing.value = true;
  asked(env, 4);                                         -- every pad once
  local counts = {};
  asked(env, 96);
  for _, pad in ipairs(env.lightAsked) do counts[pad] = (counts[pad] or 0) + 1; end
  check(counts[1] >= 80 and counts[4] >= 80, "the four pads with a sound: nearly every time (" .. tostring(counts[1]) .. " of 96)");
  for pad = 5, 16 do equal(counts[pad], 1, "a pad without one: one of them every eighth time (pad " .. pad .. ")"); end
  equal(#env.lightAsked, 96 * 4, "four questions a time");

  env.padLight[3] = 0.5 + 0.02;
  asked(env, 2);
  equal(padLight(env, 38), PAD_RED, "a light that is hardly brighter is not a hit");
  env.padLight[3] = 0.9;
  asked(env, 2);
  equal(padLight(env, 38), GREEN, "lit");
  asked(env, 70);                                        -- 1.75 s
  equal(padLight(env, 38), PAD_RED, "lit for more than 1.5 s: the pad's light changed, nothing was hit");
  env.padLight[3] = 0.5;
  asked(env, 2);
  env.padLight[3] = 0.9;
  asked(env, 2);
  equal(padLight(env, 38), GREEN, "and a hit after it went dark again shows");
  noFailures(env);
end);

test("drum pads a sequence plays: the current bank's pads; nothing in Session mode or the keys layout", function()
  local env = drumLayout();
  local bank = env.mpc.controlSurface.pads.CurrentBank;
  env.mpc.sequencer.Playing.value = true;
  asked(env, 4);
  env.padLight[3] = 0.8;
  asked(env, 4);
  equal(padLight(env, 38), GREEN, "bank A, pad 3");
  bank.value = 1;
  equal(asked(env), "17 18 19 20", "bank B: the MPC's pads 17 to 32");
  equal(padLight(env, 38), PAD_RED, "what was lit in bank A is forgotten");
  asked(env, 3);
  env.padLight[19] = 0.8;
  asked(env, 4);
  equal(padLight(env, 38), GREEN, "bank B, pad 3");
  bank.value = 4;
  equal(asked(env, 3), "", "a bank beyond the 64 pads the MPC answers for: nothing is asked");
  equal(padLight(env, 38), PAD_RED, "nothing stays green");
  bank.value = 0;

  env:press(CC.session);
  equal(asked(env, 3), "", "Session mode: nothing is asked");
  env:press(CC.note);
  check(asked(env, 2) ~= "", "back in the drum layout while the MPC plays: asked again");
  env:press(CC.layout);                 -- keys
  equal(asked(env, 3), "", "keys layout: nothing is asked");
  noFailures(env);
end);

test("settings.txt: playbackLights = off leaves the pads a sequence plays alone; a bad value is named", function()
  local env = drumLayout({ settings = "playbackLights = off" });
  env.mpc.sequencer.Playing.value = true;
  env.padLight[3] = 0.8;
  equal(asked(env, 4), "", "nothing is asked");
  equal(padLight(env, 38), PAD_RED, "the pad keeps its colour");
  check(table.concat(env.logs, "\n"):find("keys C Major, chromatic, playback lights off", 1, true), "the journal says so: " .. table.concat(env.logs, " | "));
  noFailures(env);

  env = drumLayout({ settings = "playbackLights = on" });
  env.mpc.sequencer.Playing.value = true;
  check(asked(env, 2) ~= "", "on: asked");
  env = drumLayout({ settings = "playbackLights = sometimes" });
  env.mpc.sequencer.Playing.value = true;
  check(asked(env, 2) ~= "", "a value that isn't known: on, the default");
  check(table.concat(env.logs, "\n"):find("playbackLights must be on or off", 1, true), "and named: " .. table.concat(env.logs, " | "));
end);

test("an MPC that doesn't say how its pads are lit: no pad turns green, nothing is raised", function()
  local env = drumLayout({ without = { "controlSurface.pads.LightBrightness" } });
  env.mpc.sequencer.Playing.value = true;
  for _ = 1, 3 do env:tick(); end
  equal(env.timerMs, nil, "the timer rests");
  equal(padLight(env, 38), PAD_RED, "the pad keeps its colour");
  local said = 0;
  for _, line in ipairs(env.logs) do if line:find("doesn't say how its pads are lit", 1, true) then said = said + 1; end end
  equal(said, 1, "the journal says so, once");
  noFailures(env);
end);

test("Note mode: layout follows the track type, Layout steps through drum pads, pad zones and keys, Session returns", function()
  local env, push2 = start();
  env:press(CC.note);                   -- Plugin track -> keys
  equal(env.routes["note:0:36"].target, "virtualPad", "plugin track -> keys");

  env:press(CC.layout);                 -- drum pads
  local route = env.routes["note:0:36"];
  equal(route.target, "pad", "drum: bottom-left pad plays an MPC pad"); equal(route.pad, 0, "pad 1");
  route = env.routes["note:0:63"];      -- 36 + 3 + 3*8: top-right of the 4x4
  equal(route.target, "pad", "drum: 4x4 corner"); equal(route.pad, 15, "pad 16");
  equal(env.routes["note:0:40"].target, "script", "drum: pads outside the 4x4 stay on the script");
  equal(env:countRoutes("virtualPad"), 0, "drum: no virtual pad mappings left");
  env.calls = {};
  env:note(40, 100);
  equal(#env.calls, 0, "drum: other pads do nothing");
  env.mpc.controlSurface.pads[5].Colour.value = 0xFFFF0000;
  local _, colour = env:lastSent("note", 36 + 1 + 8);
  equal(colour, 66, "drum pad shows the MPC pad's colour");

  -- Layout again: the zones layout. Each of the MPC's sixteen pads is a block of 2 x 2, one
  -- Push pad for each of its zones: top left 0, top right 1, bottom left 2, bottom right 3.
  env.calls = {};
  env:press(CC.layout);
  equal(env:countRoutes("padZone"), 64, "zones: every pad plays a zone");
  equal(env:countRoutes("pad"), 0, "zones: no whole-pad mappings left");
  -- (Zone 1 is the bottom left of a pad, 2 the bottom right, 3 the top left, 4 the top right:
  -- the zone less one goes to the MPC.)
  for note, want in pairs({ [36] = "0 0", [37] = "0 1", [44] = "0 2", [45] = "0 3",          -- MPC pad 1: the bottom-left block
                            [38] = "1 0", [52] = "4 0", [99] = "15 3", [90] = "15 0" }) do    -- pad 2, pad 5, pad 16
    local r = env.routes["note:0:" .. note];
    equal(r.target .. " " .. r.pad .. " " .. r.zone, "padZone " .. want, "zones: Push pad " .. note);
  end
  check(callsText(env):find("ShowTUIFeedback Push 2: pad zones", 1, true), "named on the MPC's screen: " .. callsText(env));
  env.mpc.controlSurface.pads[5].Colour.value = 0xFFFF0000;       -- MPC pad 6: columns 2-3, rows 2-3
  for _, note in ipairs({ 36 + 2 + 16, 36 + 3 + 16, 36 + 2 + 24, 36 + 3 + 24 }) do
    _, colour = env:lastSent("note", note);
    equal(colour, 66, "zones: the block shows its pad's colour (pad " .. note .. ")");
  end
  env.mpc.controlSurface.pads[1].Colour.value = 0xFFFF0000;       -- MPC pad 2, beside pad 1: columns 2-3, rows 0-1
  for _, note in ipairs({ 36 + 2, 36 + 3, 36 + 2 + 8, 36 + 3 + 8 }) do
    _, colour = env:lastSent("note", note);
    equal(colour, 66 + 27, "zones: every other block is dim, so that the blocks show (pad " .. note .. ")");
  end
  env.calls = {};
  env:press(55);
  equal(env.mpc.controlSurface.pads.CurrentBank.value, 1, "zones: Octave steps the MPC's pad bank, as for drum pads");

  env:press(CC.layout);
  equal(env.routes["note:0:36"].target, "virtualPad", "Layout again: back to keys");
  equal(env:countRoutes("pad") + env:countRoutes("padZone"), 0, "keys: no MPC pad mappings left");

  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env.mpc.tracks.currentTrack.Index.value = 1;      -- track change: the layout follows the type
  equal(env.routes["note:0:36"].target, "pad", "drum track -> drum pads");
  env.mpc.tracks.currentTrack.Type.value = "Keygroup";
  env.mpc.tracks.currentTrack.Index.value = 2;
  equal(env.routes["note:0:36"].target, "virtualPad", "keygroup track -> keys");

  env:press(CC.session);
  equal(env.routes["note:0:36"].target, "script", "Session: pads back on the script");
  equal(env:countRoutes("pad"), 0, "no MPC pad mappings left");
  equal(env:countRoutes("virtualPad"), 0, "no virtual pad mappings left");
  env.calls = {};
  env:note(36, 100);
  check(table.concat(env.calls, "; "):find("TriggerClip 0 7", 1, true), "Session: pads launch clips again");

  env:press(CC.note); env:press(CC.layout);         -- unload from drum mode
  push2.OnUnload();
  equal(env:countRoutes(), 0, "routes after unloading in drum mode");
  equal(env.listenerCount, 0, "listeners after unloading in drum mode");
  noFailures(env);
end);

local function has(text, piece, what)
  check(type(text) == "string" and text:find(piece, 1, true), what .. ": no " .. piece .. " in " .. tostring(text));
end

-- Keys: which notes a Push pad plays (through the MPC's virtual pads, 0 = C1 = note 36), as
-- text: "38", or "-" for a pad that plays nothing.
local function plays(env, pad)
  local route = env.routes["note:0:" .. pad];
  if not route or route.target ~= "virtualPad" then return "-"; end
  return tostring(36 + route.pad);
end
-- The notes of a row of pads (row 0 = bottom), as text.
local function rowPlays(env, row)
  local out = {};
  for col = 0, 7 do out[#out + 1] = plays(env, 36 + col + row * 8); end
  return table.concat(out, ",");
end
local function light(env, kind, number) local _, colour = env:lastSent(kind, number); return colour; end
local RED_TRACK, RED_PAD = 0xFFFF0000, 66;        -- an MPC colour and its palette index

test("keys in key: only the scale's notes, rows a fourth, a third or a whole row apart", function()
  local env = start({ settings = "root = D\nscale = dorian\nlayout = inkey\n" });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(rowPlays(env, 0), "38,40,41,43,45,47,48,50", "bottom row: D E F G A B C D, from D1");
  equal(plays(env, 44), "43", "second row starts three scale steps up, on G");
  equal(plays(env, 99), "86", "top-right pad: 28 steps up, D5");
  equal(env:countRoutes("virtualPad"), 64, "every pad has a note");
  equal(light(env, "note", 36), RED_PAD, "the root is in the track's colour");
  equal(light(env, "note", 43), RED_PAD, "and so is the root an octave up");
  equal(light(env, "note", 37), WHITE, "the scale's other notes are white");

  env = start({ settings = "root = D\nscale = dorian\nlayout = inkey\nrows = thirds\n" });
  env:press(CC.note);
  equal(plays(env, 44), "41", "thirds: the second row starts two scale steps up, on F");
  env = start({ settings = "root = D\nscale = dorian\nlayout = inkey\nrows = sequential\n" });
  env:press(CC.note);
  equal(plays(env, 44), "52", "sequential: the second row carries on, from E2");
  equal(plays(env, 99), "-", "sequential: the top rows run past D#7 and are silent");
  equal(light(env, "note", 99), OFF, "and dark");

  env = start({ settings = "scale = minorpentatonic\nlayout = inkey\n" });
  env:press(CC.note);
  equal(rowPlays(env, 0), "36,39,41,43,46,48,51,53", "a five-note scale: C Eb F G Bb, then the next octave");
  noFailures(env);
end);

test("keys chromatic: every semitone, the scale shown in the lights; sequential is all 64 notes", function()
  local env = start({ settings = "root = D\nscale = dorian\n" });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(rowPlays(env, 0), "38,39,40,41,42,43,44,45", "bottom row: semitones from D1");
  equal(plays(env, 44), "43", "second row a fourth up");
  equal(light(env, "note", 36), RED_PAD, "D: root");
  equal(light(env, "note", 37), OFF, "D#: not in D dorian, dark");
  equal(light(env, "note", 38), WHITE, "E: in the scale");
  equal(light(env, "note", 39), WHITE, "F: in the scale");
  equal(light(env, "note", 40), OFF, "F#: dark");

  env = start({ settings = "rows = thirds\n" });
  env:press(CC.note);
  equal(plays(env, 44), "40", "thirds: the second row starts four semitones up");
  env = start({ settings = "rows = sequential\n" });
  env:press(CC.note);
  for pad = 36, 99 do equal(plays(env, pad), tostring(pad), "sequential from C1: pad " .. pad .. " plays its own note"); end

  env = start({ settings = "scale = chromatic\n" });
  env:press(CC.note);
  equal(light(env, "note", 37), GREY, "the chromatic scale lights every pad");
  noFailures(env);
end);

test("keys chromatic colour: every semitone, each note of the scale in its own colour, the rest dark", function()
  -- The MPC's track colours: green, blue, purple, pink, red, orange, yellow.
  local DEGREE = { 65, 83, 84, 88, 66, 68, 71 };
  local env = start({ settings = "layout = colour\n" });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(rowPlays(env, 0), "36,37,38,39,40,41,42,43", "bottom row: semitones from C1, as chromatic");
  equal(plays(env, 44), "41", "second row a fourth up");
  -- C major: C D E F G A B.
  local major = { [0] = 1, [2] = 2, [4] = 3, [5] = 4, [7] = 5, [9] = 6, [11] = 7 };
  for pad = 0, 11 do
    local note = 36 + pad;
    local want = major[pad] and DEGREE[major[pad]] or OFF;
    local which = pad < 8 and 36 + pad or 36 + 8 + (pad - 5);   -- along the bottom row, then the second
    equal(light(env, "note", which), want, "C1 + " .. pad);
  end
  equal(light(env, "note", 36 + 8), DEGREE[4], "the second row starts on F: pink");
  equal(light(env, "note", 36 + 8 + 2), DEGREE[5], "G above it, red, as on the bottom row");

  -- Held: white; let go: its colour again. (With the helper's keyboard, which lets the script
  -- hear the pads.)
  env = start({ settings = "layout = colour\n" });
  env.keyboard = env.now;
  env:press(CC.note);
  env:note(36 + 2, 100);
  equal(light(env, "note", 36 + 2), WHITE, "D held: white");
  equal(light(env, "note", 36 + 8 + 4), DEGREE[6], "A, not held, keeps its colour");
  env:note(36 + 2, 0);
  equal(light(env, "note", 36 + 2), DEGREE[2], "let go: blue again");

  -- The colours go by the scale's notes from the root: D dorian's F is its third, purple.
  env = start({ settings = "root = D\nscale = dorian\nlayout = colour\n" });
  env:press(CC.note);
  equal(light(env, "note", 36), DEGREE[1], "D, the root: green");
  equal(light(env, "note", 37), OFF, "D#: not in the scale, dark");
  equal(light(env, "note", 39), DEGREE[3], "F: the third note, purple");
  equal(light(env, "note", 44 + 5), DEGREE[7], "C (second row, from G): the seventh, yellow");

  -- The scale page steps to it after chromatic, and its label says what it is.
  env = start();
  env:press(CC.note);
  env:press(CC.scale);
  env:press(CC.upper + 6);
  check(logged(env, "C Major, chromatic colour"), "the MPC's screen and the journal name it");
  equal(light(env, "note", 37), OFF, "C#: dark");
  equal(light(env, "note", 38), DEGREE[2], "D: blue");
  env:press(CC.upper + 6);
  check(logged(env, "C Major, chromatic colour dim"), "then the dim one");

  -- Colour dim: the same notes and the same dark pads, in softer colours of their own: each
  -- the colour taken a quarter of the way to white, at 40%. They go to the Push with the
  -- palette, in entries 45 to 51.
  local SOFT = { 45, 46, 47, 48, 49, 50, 51 };
  equal(light(env, "note", 36), SOFT[1], "C: soft green");
  equal(light(env, "note", 37), OFF, "C#: dark");
  equal(light(env, "note", 38), SOFT[2], "D: soft blue");
  equal(light(env, "note", 41), SOFT[4], "F: soft pink");
  equal(plays(env, 37), "37", "every semitone plays, as chromatic");
  env:press(CC.upper + 6);
  check(logged(env, "C Major, piano"), "then piano");
  noFailures(env);
end);

test("keys piano: white keys with the black keys above them; root and scale only change the lights", function()
  local env = start({ settings = "root = D\nscale = dorian\nlayout = piano\n" });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(rowPlays(env, 0), "36,38,40,41,43,45,47,48", "white keys: C to C");
  equal(rowPlays(env, 1), "-,37,39,-,42,44,46,-", "black keys in their gaps");
  equal(rowPlays(env, 2), "48,50,52,53,55,57,59,60", "the next octave on the next pair of rows");
  equal(plays(env, 99), "-", "nothing right of the top row's last black key");
  equal(light(env, "note", 37), RED_PAD, "D is the root");
  equal(light(env, "note", 36), WHITE, "C is in D dorian");
  equal(light(env, "note", 36 + 8 + 1), GREY, "C# is not: dim, so the keyboard still shows");
  equal(light(env, "note", 36 + 8), OFF, "a gap is dark");
  equal(env.routes["note:0:44"].target, "script", "and inert");
  noFailures(env);
end);

test("Octave keeps the root bottom-left; how low it goes depends on the root", function()
  local OCTAVE_DOWN, OCTAVE_UP = 54, 55;
  local env = start({ settings = "root = B\n" });
  env:press(CC.note);
  equal(plays(env, 36), "47", "B: the lowest B in range, B1");
  equal(light(env, "cc", OCTAVE_DOWN), GREY, "one step lower is offered");
  env:press(OCTAVE_DOWN);
  equal(plays(env, 36), "-", "then the first pad would be B0: silent");
  equal(light(env, "note", 36), OFF, "and dark");
  equal(plays(env, 37), "36", "the next pad is C1");
  equal(light(env, "cc", OCTAVE_DOWN), OFF, "no lower");
  env:press(OCTAVE_DOWN);
  equal(plays(env, 37), "36", "a further press does nothing");
  env:press(OCTAVE_UP); env:press(OCTAVE_UP); env:press(OCTAVE_UP);
  equal(plays(env, 36), "71", "three up: B3");
  equal(light(env, "cc", OCTAVE_UP), OFF, "no higher");
  -- Changing to a layout or root where that octave isn't allowed brings it back in.
  env:press(CC.scale);
  env:press(CC.upper + 6);              -- layout: chromatic -> chromatic colour -> colour dim
  env:press(CC.upper + 6);              -- -> piano, which always starts on C
  env:press(CC.upper + 6);
  equal(plays(env, 36), "60", "piano from C3, the highest it goes");
  noFailures(env);
end);

test("scale page: the display rows choose root, layout, rows and scale; Swing scrolls the scales", function()
  local env = start({ filesystem = false });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(light(env, "cc", CC.scale), GREY, "Scale is lit as a button that works");
  equal(light(env, "cc", CC.upper + 7), OFF, "the eighth upper button is dark outside the page");
  env.calls = {};
  env:press(CC.scale);
  equal(light(env, "cc", CC.scale), WHITE, "Scale is bright while the page is open");
  equal(light(env, "cc", CC.upper), WHITE, "C, the root, is bright");
  equal(light(env, "cc", CC.upper + 2), GREY, "D is dim");
  equal(light(env, "cc", CC.lower), GREY, "F is dim");
  equal(light(env, "cc", CC.upper + 7), GREY, "previous scale is lit");
  equal(light(env, "cc", CC.lower + 7), GREY, "next scale is lit");

  local function saved(line) return table.concat(env.logs, "\n"):find("push2: @display save " .. line, 1, true) ~= nil; end
  env.calls = {};
  env:press(CC.upper + 2);              -- D
  equal(plays(env, 36), "38", "root D: the pads move at once");
  equal(light(env, "cc", CC.upper + 2), WHITE, "D is bright"); equal(light(env, "cc", CC.upper), GREY, "C is dim");
  check(saved("root=D"), "the root is saved");
  check(table.concat(env.calls, "; "):find("ShowTUIFeedback Push 2: D Major, chromatic", 1, true), "named on the MPC's screen: " .. table.concat(env.calls, "; "));
  check(not table.concat(env.calls, "; "):find("SelectTrack", 1, true), "a lower-row press on the page selects no track");
  env:press(CC.lower + 1);              -- Bb
  equal(plays(env, 36), "46", "root Bb");
  check(saved("root=Bb"), "saved as Bb");
  env:press(CC.upper + 2);

  env:press(CC.lower + 7);              -- next scale: minor
  env:press(CC.lower + 7);              -- dorian
  check(saved("scale=dorian"), "the scale is saved");
  equal(light(env, "note", 37), OFF, "D dorian, chromatic: D# is dark");
  env:press(CC.upper + 7);              -- back to minor
  check(saved("scale=minor"), "previous scale");
  equal(light(env, "note", 48), OFF, "D minor: B is dark");
  env:cc(CC.swing, 1);                  -- one click clockwise
  equal(light(env, "note", 48), WHITE, "Swing forward: dorian again, B is lit");
  env:cc(CC.swing, 127); env:cc(CC.swing, 127);
  equal(light(env, "note", 40), WHITE, "two clicks back: D major, F# is lit");
  env:cc(CC.swing, 127);
  check(saved("scale=chromatic"), "the list goes round");
  env:cc(CC.swing, 1); env:cc(CC.swing, 1); env:cc(CC.swing, 1);     -- dorian

  env:press(CC.upper + 6);              -- layout: chromatic -> chromatic colour
  check(saved("layout=colour"), "the layout is saved");
  env:press(CC.upper + 6);              -- -> colour dim
  check(saved("layout=colourdim"), "and colour dim");
  env:press(CC.upper + 6);              -- -> piano
  check(saved("layout=piano"), "and the next");
  equal(light(env, "cc", CC.lower + 6), OFF, "rows does nothing for the piano: dark");
  env.logs = {};
  env:press(CC.lower + 6);
  check(not saved("rows="), "and pressing it changes nothing");
  env:press(CC.upper + 6);              -- in key
  check(saved("layout=inkey"), "round to in key");
  equal(rowPlays(env, 0), "38,40,41,43,45,47,48,50", "D dorian in key");
  env:press(CC.lower + 6);              -- rows: thirds
  check(saved("rows=thirds"), "rows are saved");
  equal(plays(env, 44), "41", "thirds");

  env:tick();
  local status;
  for _, line in ipairs(env.logs) do if line:find("@display status", 1, true) then status = line; end end
  has(status, '"page":"scale"', "the display is told the page");
  has(status, '"root":2,"layout":"inkey","rows":"thirds"', "and the choices");
  has(status, '"scale":{"name":"Dorian","notes":[0,2,3,5,7,9,10],"prev":"Minor","next":"Phrygian"}', "and the scale");
  has(status, '"keyBase":38', "and the lowest note");

  env.calls = {};
  env:press(CC.scale);                  -- close
  equal(light(env, "cc", CC.scale), GREY, "Scale goes dim");
  equal(light(env, "cc", CC.upper), WHITE, "the upper row shows the encoder mode again (Volume)");
  equal(light(env, "cc", CC.upper + 7), OFF, "its eighth button is dark again");
  equal(light(env, "cc", CC.lower), WHITE, "the lower row shows tracks again (the current one)");
  env:press(CC.lower + 1);
  check(table.concat(env.calls, "; "):find("SelectTrack 1", 1, true), "and selects them");
  env:cc(CC.swing, 1);
  equal(rowPlays(env, 0), "38,40,41,43,45,47,48,50", "Swing does nothing with the page closed");
  noFailures(env);
end);

test("scale page in Session mode changes the settings without touching the clip pads", function()
  local env = start();
  env:press(CC.scale);
  env:press(CC.upper + 1);              -- G
  equal(env:countRoutes("virtualPad"), 0, "no pad is mapped in Session mode");
  env:press(CC.scale);
  env:press(CC.note);
  equal(plays(env, 36), "43", "Note mode then starts on G");
  noFailures(env);
end);

test("keys: the root follows the track's colour; a white or colourless track leaves white and dim", function()
  local env = start();
  env:press(CC.note);
  equal(light(env, "note", 36), WHITE, "no track colour: root white");
  equal(light(env, "note", 38), GREY, "scale notes dim");
  equal(light(env, "note", 37), OFF, "the rest dark");
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  equal(light(env, "note", 36), RED_PAD, "the track is coloured: the root follows");
  equal(light(env, "note", 38), WHITE, "and the scale notes are white");
  env.mpc.tracks.currentTrack.Colour.value = 0xFF00FF00;
  env.mpc.tracks.currentTrack.Index.value = 1;      -- another track
  equal(light(env, "note", 36), 65, "another track: its colour");
  env.mpc.tracks.currentTrack.Colour.value = 0xFFFFFFFF;
  equal(light(env, "note", 36), WHITE, "a white track: root white"); equal(light(env, "note", 38), GREY, "scale dim");
  noFailures(env);
end);

test("settings.txt: root, scale, layout and rows; a bad value keeps the default and is named", function()
  for text, want in pairs({ ['root = Bb'] = "46", ['root = "F#"'] = "42", ['root = gb'] = "42", ['root = 7'] = "43",
                            ['root = "c#"'] = "37", ['ROOT = D'] = "36" }) do
    local env = start({ settings = text });
    env:press(CC.note);
    equal(plays(env, 36), want, text);
    noFailures(env);
  end
  local env = start({ settings = 'scale = "Lydian"\nlayout = InKey\nrows = Sequential\n' });
  env:press(CC.note);
  equal(rowPlays(env, 0), "36,38,40,42,43,45,47,48", "names are read without regard to capitals");
  equal(plays(env, 44), "50", "sequential");
  check(table.concat(env.logs, "\n"):find("push2: settings: theme studio, play colour theme, keys C Lydian, in key, sequential", 1, true), "the journal names the keys");

  for text, why in pairs({ ["root = H"] = "root must be C, Db, D", ["root = 12"] = "root must be", ["scale = disco"] = "scale must be",
                           ["layout = wide"] = "layout must be inkey, chromatic, colour, colourdim, piano",
                           ["layout = chords"] = "layout must be inkey, chromatic, colour, colourdim, piano",   -- tried, and taken out
                           ["rows = fifths"] = "rows must be fourths, thirds, sequential" }) do
    env = start({ settings = text .. "\ntheme = neon\n" });
    env:press(CC.note);
    equal(rowPlays(env, 0), "36,37,38,39,40,41,42,43", text .. ": the default keys");
    local said = false;
    for _, line in ipairs(env.logs) do
      if line:find("push2: settings: theme neon, play colour theme, keys C Major, chromatic (", 1, true) and line:find(why, 1, true) then said = true; end
    end
    check(said, text .. ": the journal should say '" .. why .. "', got " .. table.concat(env.logs, " | "));
    noFailures(env);
  end
end);

local STATE = "/tmp/push2-display.json";
local BACKLIGHT_ON = string.char(0x00, 0x21, 0x1D, 0x01, 0x01, 0x08, 0x7F, 0x01);
local BACKLIGHT_OFF = string.char(0x00, 0x21, 0x1D, 0x01, 0x01, 0x08, 0x00, 0x00);
local function sentSysex(env, bytes)
  for _, m in ipairs(env.sent) do
    if m.kind == "sysex" and m.bytes == bytes then return true; end
  end
  return false;
end

test("display: the state is written to /tmp as JSON, and the backlight is switched on", function()
  local env, push2 = start({ tracks = 3 });
  local text = env.files[STATE];
  has(text, '{"v":1,"alive":true,', "snapshot");
  has(text, '"theme":"studio","page":"mix","pads":"clip","row":"select","encoders":"volume","keyBase":36,"root":0,"layout":"chromatic","rows":"fourths",', "status");
  has(text, '"scale":{"name":"Major","notes":[0,2,4,5,7,9,11],"prev":"Chromatic","next":"Minor"},"bpm":120.0000,"playing":false', "scale and transport");
  has(text, '{"index":0,"name":"track0","colour":"FF0000","current":true,"mute":false,"solo":false,"arm":false}', "first track");
  has(text, '{"index":2,"name":"track2"', "third track");
  has(text, ',null,null,null,null,null]', "five empty columns");
  has(text, '"values":[0.7071,0.7071,0.7071,null,null,null,null,null]', "volumes as knob positions");
  check(sentSysex(env, BACKLIGHT_ON), "backlight on after the port has settled");
  equal(next(env.files, next(env.files)), nil, "one file only, and none beside the script");

  push2.OnUnload();
  equal(env.files[STATE], '{"v":1,"alive":false}', "unload says so");
  check(sentSysex(env, BACKLIGHT_OFF), "and switches the backlight off");
  noFailures(env);
end);

test("display: changes are written once, a moment later; nothing is written when nothing changed", function()
  local env = start({ tracks = 3 });
  local writes = env.fileWrites;
  env.tracks[1].Name.value = 'Bass "A"';
  env.tracks[1].Mute.value = true;
  env.tracks[0].Volume.value = 1;
  equal(env.fileWrites, writes, "nothing is written straight away");
  env:tick();
  equal(env.fileWrites, writes + 1, "one write for the three changes");
  has(env.files[STATE], '"name":"Bass \\u0022A\\u0022"', "name, with its quotes escaped");
  has(env.files[STATE], '"mute":true', "mute");
  has(env.files[STATE], '"values":[1.0000,0.7071,', "volume");
  env.tracks[2].Pan.value = 0.1;        -- not on the display: the encoders are on Volume
  env:tick();
  equal(env.fileWrites, writes + 1, "a parameter that isn't shown costs nothing");

  env:press(CC.upper + 1);              -- encoders to Pan
  env:tick();
  has(env.files[STATE], '"encoders":"pan"', "encoder mode");
  has(env.files[STATE], '"values":[0.5000,0.5000,0.1000,', "pans");
  env.tracks[2].Pan.value = 0.9;
  env:tick();
  has(env.files[STATE], '0.9000,null', "a pan change made on the MPC arrives now");

  env:press(CC.upper + 6);              -- Q-Links
  env.mpc.controlSurface.qlinks[0].TargetName.value = "Cutoff";
  env.mpc.controlSurface.qlinks[0].ValueString.value = "52%";
  env:tick();
  has(env.files[STATE], '"values":[{"name":"Cutoff","text":"52%"},{"name":"Q2","text":"0%"}', "Q-Link names and values");

  env:press(CC.play);
  env.mpc.project.BPM.value = 93.5;
  env:press(CC.note);
  env:tick();
  has(env.files[STATE], '"pads":"keys"', "pad mode");
  has(env.files[STATE], '"bpm":93.5000,"playing":true', "tempo and transport");
  noFailures(env);
end);

test("display: a relative path into /tmp if the absolute one is refused; the log if no file can be written", function()
  local env = start({ filesystem = "relative" });
  equal(env.files[STATE], nil, "absolute path refused");
  has(env.files["../../../../tmp/push2-display.json"], '"alive":true', "relative path used");

  local push2;
  env, push2 = start({ filesystem = false, tracks = 2 });
  equal(next(env.files), nil, "no file");
  check(sentSysex(env, BACKLIGHT_ON), "backlight on all the same");
  local function said(piece)
    local n = 0;
    for _, line in ipairs(env.logs) do
      if line:find(piece, 1, true) then n = n + 1; end
    end
    return n;
  end
  equal(said("push2: display: state goes to the log"), 1, "the log says where the state goes");
  equal(said('push2: @display status "theme":"studio","page":"mix","pads":"clip"'), 1, "status line");
  equal(said('push2: @display tracks [{"index":0,"name":"track0"'), 1, "tracks line");
  equal(said('push2: @display values [0.7071,0.7071,null'), 1, "values line");
  env.tracks[0].Volume.value = 1;
  env:tick();
  equal(said("@display values"), 2, "a volume change sends the values again");
  equal(said("@display tracks"), 1, "and only the values");
  env:tick();
  equal(said("@display values"), 2, "nothing is repeated when nothing changed");
  push2.OnUnload();
  equal(said("push2: @display off"), 1, "unload says so");
  check(sentSysex(env, BACKLIGHT_OFF), "and switches the backlight off");
  noFailures(env);
end);

-- The RGB a palette entry was last set to, from the sysex the script sent.
local function paletteRGB(env, index)
  local found;
  for _, m in ipairs(env.sent) do
    if m.kind == "sysex" and m.bytes:byte(6) == 0x03 and m.bytes:byte(7) == index then
      local b = function(i) return m.bytes:byte(i) | (m.bytes:byte(i + 1) << 7); end
      found = string.format("%02X%02X%02X", b(8), b(10), b(12));
    end
  end
  return found;
end
-- What a pad shows while its clip plays: the colour it starts from and the one it goes to.
local function playing(env, argb)
  local c = env.aperture.clipProperties[0][7];             -- bottom-left pad = note 36
  c.Colour.value = argb;
  c.State.value = READY;
  env:clearSent();
  c.State.value = PLAYING;
  return env.sent[1].value, env.sent[2].value, env.sent[2].channel;
end

test("display helper: asked for at every plug-in, through os.execute, io.popen or the script's own library", function()
  local function said(env, text)
    local n = 0;
    for _, line in ipairs(env.logs) do if line:find(text, 1, true) then n = n + 1; end end
    return n;
  end
  -- The start script is beside the script, under the name device.conf gives the helper.
  local conf = assert(io.open(root .. "/controllers/push-2/device.conf")):read("a");
  equal(conf:match("\nhelper=([^\n]*)"), "push2-helper", "device.conf names the helper");
  check(io.open(root .. "/controllers/push-2/push2-helper.sh"), "push2-helper.sh is beside the script");
  local want = "sh '" .. root .. "/controllers/push-2/push2-helper.sh' start >/dev/null 2>&1 &";

  -- os.execute, as on the MPC XL: found in package.loaded although the script has no os.
  local ran = {};
  local env, push2 = start({ libraries = { os = { execute = function(command) ran[#ran + 1] = command; return true, "exit", 0; end } } });
  equal(#ran, 1, "run once at OnLoad");
  equal(ran[1], want, "the command: the start script by its full path, quoted, not waited for");
  equal(said(env, "push2: display: helper asked for, through os.execute"), 1, "the journal says how");
  push2.OnLoad(); env:tick();                                  -- the Push is plugged in again
  equal(#ran, 2, "asked for again at a replug (the start script does nothing if it is running)");
  equal(said(env, "push2: display: helper"), 1, "the same outcome is logged once");
  noFailures(env);

  -- io.popen where there is no os.execute; the pipe is closed.
  ran = {};
  local closed = 0;
  env = start({ libraries = { os = {}, io = { popen = function(command)
    ran[#ran + 1] = command;
    return { close = function() closed = closed + 1; end };
  end } } });
  equal(ran[1], want, "the same command through io.popen");
  equal(closed, 1, "the pipe is closed");
  equal(said(env, "push2: display: helper asked for, through io.popen"), 1, "the journal says how");
  noFailures(env);

  -- Neither: the script carries on, and the journal says what there is.
  env = start({ libraries = { string = string, math = math } });
  equal(said(env, "push2: display: helper not started: this MPC gives a script no way to run a program (package.loaded has: math string; push2-helper.so: "), 1, "no way to run a program");
  equal(said(env, "). The installer starts it"), 1, "and who starts it then");
  equal(said(env, "push2: ready"), 1, "the script is ready all the same");
  noFailures(env);
  env = start();
  equal(said(env, "(package.loaded has: nothing; push2-helper.so: "), 1, "an empty package.loaded");

  -- The library, as on the MPC XL, which has neither: loaded once from beside the script, and
  -- its function called with nothing at every plug-in.
  check(io.open(root .. "/controllers/push-2/helper/starter/starter.c"), "the library's source is in the helper's folder");
  local loads, calls = {}, {};
  local function loadlib(path, name)
    loads[#loads + 1] = path .. " " .. name;
    return function(...) calls[#calls + 1] = select("#", ...); end;
  end
  env, push2 = start({ libraries = { string = string }, loadlib = loadlib });
  equal(#loads, 1, "loaded once");
  equal(loads[1], root .. "/controllers/push-2/push2-helper.so push2_start", "the library beside the script, by its full path, and its one function");
  equal(#calls, 1, "called once at OnLoad");
  equal(calls[1], 0, "with no arguments");
  equal(said(env, "push2: display: helper asked for, through push2-helper.so"), 1, "the journal says how");
  push2.OnLoad(); env:tick();
  equal(#loads, 1, "not loaded again at a replug");
  equal(#calls, 2, "but asked for again");
  equal(said(env, "push2: display: helper"), 1, "the same outcome is logged once");
  noFailures(env);

  -- os.execute is used before the library where an MPC has it.
  loads, ran = {}, {};
  env = start({ libraries = { os = { execute = function(command) ran[#ran + 1] = command; return true; end } }, loadlib = loadlib });
  equal(#ran, 1, "os.execute where there is one");
  equal(#loads, 0, "and then no library is loaded");

  -- No library file (Lua's loadlib then returns nil and the reason), and one that raises.
  env = start({ loadlib = function(path) return nil, path .. ": cannot open shared object file", "open"; end });
  equal(said(env, "push2-helper.so: " .. root .. "/controllers/push-2/push2-helper.so: cannot open shared object file). The installer starts it"), 1, "no library: the reason is logged");
  equal(said(env, "push2: ready"), 1, "ready without the library");
  noFailures(env);
  env = start({ loadlib = function() return function() error("it broke"); end; end });
  equal(said(env, "push2: display: helper not started: push2-helper.so failed:"), 1, "the library's function raising");
  equal(said(env, "push2: ready"), 1, "ready after the library raised");

  -- A function that raises, and a package that can't be read: logged, nothing else changes.
  env = start({ libraries = { os = { execute = function() error("not allowed"); end } } });
  equal(said(env, "push2: display: helper not started: os.execute failed:"), 1, "os.execute raising");
  equal(said(env, "push2: ready"), 1, "ready after os.execute raised");
  env = stub.new();
  env.package = setmetatable({}, { __index = function() error("no package"); end });
  push2 = env:load(SCRIPT, "push2");
  push2.OnLoad(); env:tick();
  equal(said(env, "push2: display: helper not started: this MPC gives a script no way"), 1, "package.loaded raising");
  equal(said(env, "push2: ready"), 1, "ready without package.loaded");
end);

test("play colour: a clip like the play colour, and one without a colour, pulse from dim", function()
  local env = start();
  local from, to = playing(env, 0xFFFFFFFF);                -- a white clip (palette 64), white play colour
  equal(from, 64 + DIM, "white clip: from its dim colour"); equal(to, PLAY, "white clip: to the play colour");
  from, to = playing(env, 0);                               -- no colour: shown white when ready
  equal(from, GREY, "clip without a colour: from grey"); equal(to, PLAY, "clip without a colour: to the play colour");
  from, to = playing(env, 0xFFFF0000);                      -- red (palette 66) is nothing like white
  equal(from, 66, "red clip: from its own colour"); equal(to, PLAY, "red clip: to the play colour");
end);

test("settings.txt: playColour green, clip, a hex colour; unknown values keep the default", function()
  local env = start({ settings = "playColour = green\n" });
  equal(paletteRGB(env, PLAY), "00FF00", "green");
  local from, to = playing(env, 0xFF00FF00);                -- a green clip (65) with a green play colour
  equal(from, 65 + DIM, "green on green: from dim"); equal(to, PLAY, "green on green: to the play colour");
  from = playing(env, 0xFFFF0000);
  equal(from, 66, "red clip with a green play colour: from its own colour");

  env = start({ settings = "theme = neon\nplayColour = clip\n" });
  equal(paletteRGB(env, PLAY), "00E5FF", "clip: the scene buttons use the theme's play colour");
  local channel;
  from, to, channel = playing(env, 0xFFFF0000);             -- the clip's own colour, dim to bright
  equal(from, 66 + DIM, "clip: from dim"); equal(to, 66, "clip: to bright"); equal(channel, PULSE, "clip: pulses");
  from, to = playing(env, 0);
  equal(from, GREY, "clip, no colour: from grey"); equal(to, WHITE, "clip, no colour: to white");

  for text, want in pairs({ ['playColour = "ff8800"'] = "FF8800", ['playColour = "#0080FF"'] = "0080FF",
                            ["playColour = FF8800"] = "FF8800", ["playColor = white\ntheme = terminal"] = "FFFFFF",
                            ["playColour = theme\ntheme = Terminal"] = "00FF40" }) do
    env = start({ settings = text });
    equal(paletteRGB(env, PLAY), want, text);
    noFailures(env);
  end

  -- Nothing here is a setting: the defaults stay, and the journal says why.
  for text, why in pairs({ ["playColour = purple"] = "playColour must be", ["playColour = 123456"] = "playColour must be",
                           ["theme = disco"] = "theme must be one of studio, arc, vintage, neon, neondark, terminal, darknet, redroom, pulsar, refinement, paper, aurora, slowops, brutalism, retrofuture, afrofuture, swisspunk, technoindustrial, zine, renaissance, artificer",
                           ["theme = "] = "settings.txt not understood", ["error('x')"] = "settings.txt not understood" }) do
    env = start({ settings = text });
    equal(paletteRGB(env, PLAY), "FFFFFF", text .. ": play colour");
    equal(paletteRGB(env, GREEN), "00FF00", text .. ": theme");
    local said = false;
    for _, line in ipairs(env.logs) do if line:find("push2: settings: theme studio, play colour theme, keys C Major, chromatic (", 1, true) and line:find(why, 1, true) then said = true; end end
    check(said, text .. ": the journal should say '" .. why .. "', got " .. table.concat(env.logs, " | "));
    noFailures(env);
  end
  -- One good setting is kept when the other is not.
  env = start({ settings = "theme = aurora\nplayColour = purple\n" });
  equal(paletteRGB(env, PLAY), "40FFB0", "aurora with a bad play colour: the theme's own");
end);

test("settings.txt is read from the script's folder, at load and again at every plug-in", function()
  local env = stub.new();
  local push2 = env:load(SCRIPT, "push2");
  equal(env.loadfilePaths[1], root .. "/controllers/push-2/settings.txt", "the file asked for");
  local lines = #env.logs;
  push2.OnLoad(); env:tick();
  equal(#env.loadfilePaths, 2, "read again at OnLoad");
  for i = lines + 1, #env.logs do check(not env.logs[i]:find("settings:", 1, true), "the same outcome is logged once"); end
  equal(paletteRGB(env, RED), "FF0000", "default theme");
  env.settings = "theme = vintage";                           -- edited, then the Push plugged in again
  push2.OnLoad(); env:tick();
  equal(paletteRGB(env, RED), "FF1400", "the edit applies");
  equal(paletteRGB(env, PLAY), "FF8C00", "and brings the theme's play colour");
  check(table.concat(env.logs, "\n"):find("push2: settings: theme vintage, play colour theme", 1, true), "the new outcome is logged");
  noFailures(env);
end);

test("settings.txt: octave; the Octave keys ask for it to be saved", function()
  local OCTAVE_DOWN, OCTAVE_UP = 54, 55;
  for text, want in pairs({ ["octave = 1"] = "48", ['octave = "2"'] = "60", ["octave = 0"] = "36",
                            ["root = D\noctave = -1"] = "-", ["octave = -1"] = "36" }) do   -- D0 is too low to play; no C below C1
    local env = start({ settings = text });
    env:press(CC.note);
    equal(plays(env, 36), want, text);
    noFailures(env);
  end
  local env = start({ settings = "root = D\noctave = -1" });
  env:press(CC.note);
  equal(plays(env, 52), "36", "an octave down from D1: the lowest note that plays, C1, is two rows up");
  env = start({ settings = "octave = 1\nroot = D\n" });            -- whichever comes first in the file
  check(logged(env, "push2: settings: theme studio, play colour theme, keys D Major, chromatic, octave +1"), "the journal names the octave");
  for _, text in ipairs({ "octave = 3", "octave = -2", "octave = up", "octave = 0.5", "octave = true" }) do
    env = start({ settings = text });
    env:press(CC.note);
    equal(plays(env, 36), "36", text .. ": the default");
    check(logged(env, "octave must be a whole number from -1 to 2"), text .. ": the journal says what it may be");
    noFailures(env);
  end

  env = start();
  env:press(CC.note);
  env.logs, env.calls = {}, {};
  env:press(OCTAVE_UP);
  check(logged(env, "push2: @display save octave=1"), "Octave up asks for the octave to be saved: " .. table.concat(env.logs, " | "));
  equal(table.concat(env.calls, "; "):match("ShowTUIFeedback [^;]*"), "ShowTUIFeedback Push 2: keys from C2", "the MPC's screen names the new lowest note");
  env:press(OCTAVE_DOWN); env:press(OCTAVE_DOWN);
  check(logged(env, "push2: @display save octave=0"), "and down again");
  check(not logged(env, "octave=-1"), "a press that can't move the keys saves nothing");
  noFailures(env);
end);

test("a choice made on the Push is kept at the next plug-in until settings.txt has it", function()
  local env, push2 = start({ settings = "theme = vintage\nroot = D\n" });
  nextTheme(env);                                             -- vintage -> neon
  env:press(CC.note); env:press(55);                          -- an octave up
  equal(paletteRGB(env, PLAY), "00E5FF", "neon");
  env.logs = {};
  push2.OnLoad(); env:tick();                                 -- plugged in again; the file is as it was: nothing was saved
  equal(paletteRGB(env, PLAY), "00E5FF", "the theme chosen on the Push is kept");
  env:press(CC.note);
  equal(plays(env, 36), "50", "and the octave");
  check(logged(env, "push2: @display save theme=neon") and logged(env, "push2: @display save octave=1"), "both are asked for again: " .. table.concat(env.logs, " | "));
  check(logged(env, "not saved yet, kept from the Push: theme, octave"), "and the journal says so");

  env.settings = 'theme = "neon"\nroot = D\noctave = "1"\n';   -- the helper saved them
  env.logs = {};
  push2.OnLoad(); env:tick();
  equal(paletteRGB(env, PLAY), "00E5FF", "still neon, from the file now");
  check(not logged(env, "@display save"), "nothing more is asked for: " .. table.concat(env.logs, " | "));
  check(not logged(env, "not saved yet"), "nothing is said to be unsaved");

  nextTheme(env);                                             -- neon -> neondark, and then the file is edited by hand
  env.settings = "theme = arc\nroot = D\n";
  env.logs = {};
  push2.OnLoad(); env:tick();
  equal(paletteRGB(env, GREEN), "30FFA0", "a file that has changed wins: arc");
  env:press(CC.note);
  equal(plays(env, 36), "38", "and its octave, none");
  check(not logged(env, "@display save"), "nothing is asked for");

  nextTheme(env);                                             -- arc -> vintage; then the file is taken away
  env.settings = nil;
  push2.OnLoad(); env:tick();
  equal(paletteRGB(env, RED), "FF0000", "no file any more: the defaults, studio");
  nextTheme(env);                                             -- studio -> arc, with no file before or after
  push2.OnLoad(); env:tick();
  equal(paletteRGB(env, GREEN), "30FFA0", "without a file the choice is kept as well");
  noFailures(env);
end);

test("Shift + Note: the display shows a keyboard in place of the mixer, until Shift + Note again", function()
  local env, push2 = start({ keyboard = 0 });        -- the helper's keyboard is there: it plays the keys
  local function page() return (env.files[STATE] or ""):match('"page":"(%a+)"'); end
  env:press(CC.note);
  env:tick();
  equal(page(), "mix", "Note alone: the mixer stays");
  env.calls = {};
  env:cc(CC.shift, 127); env:press(CC.note); env:cc(CC.shift, 0);
  env:tick();
  equal(page(), "piano", "Shift + Note: the keyboard page");
  equal(callsText(env), "ShowTUIFeedback Push 2: keyboard on the display", "said on the MPC's screen, and the pads stay as they are");
  check(logged(env, "push2: display: keyboard"), "and in the journal");
  has(env.files[STATE], '"pads":"keys"', "still the keys layout");
  has(env.files[STATE], '"play":{"notes":[36,', "and the helper still has the notes of the pads, which it lights the keys by");
  -- The scale page and a menu show over it, and it is there again after them.
  env:press(CC.scale); env:tick();
  equal(page(), "scale", "the scale page shows over it");
  env:press(CC.scale); env:tick();
  equal(page(), "piano", "and the keyboard is back after it");
  env:press(CC.session); env:tick();
  equal(page(), "piano", "it stays in Session too (nothing is lit there)");
  env:cc(CC.shift, 127); env:press(CC.note); env:cc(CC.shift, 0);
  env:tick();
  equal(page(), "mix", "Shift + Note again: the mixer");
  has(env.files[STATE], '"pads":"clip"', "and Shift + Note did not change the pad mode");
  -- It is off again when the Push is plugged in.
  env:cc(CC.shift, 127); env:press(CC.note); env:cc(CC.shift, 0);
  push2.OnLoad(); env:tick();
  equal(page(), "mix", "after a replug: the mixer");
  noFailures(env);
end);

test("Setup shows the settings: the button under Theme steps through the themes, with lights, display state and a save line", function()
  local env = start({ filesystem = false });               -- the state goes to the log, as on the MPC
  local _, colour = env:lastSent("cc", CC.setup);
  equal(colour, GREY, "Setup is lit as a button that works");
  env.calls = {};
  equal(env:press(CC.setup), "script", "Setup goes to the script");
  _, colour = env:lastSent("cc", CC.setup);
  equal(colour, WHITE, "and is bright while its page is open");
  equal(callsText(env), "", "opening the page changes nothing");
  local order = { "arc", "vintage", "neon", "neondark", "terminal", "darknet", "redroom", "pulsar", "refinement", "paper", "aurora",
                  "slowops", "brutalism", "retrofuture", "afrofuture", "swisspunk", "technoindustrial", "zine", "renaissance",
                  "artificer", "studio" };
  for _, id in ipairs(order) do
    env:clearSent(); env.logs = {}; env.calls = {};
    env:press(CC.upper);
    local said = table.concat(env.logs, "\n");
    check(said:find("push2: @display save theme=" .. id, 1, true), id .. ": save line, got " .. said);
    check(table.concat(env.calls, "; "):find("ShowTUIFeedback Push 2: theme", 1, true), id .. ": shown on the MPC's screen");
    -- only the 12 fixed entries are rewritten, then applied, then every light is sent again
    local entries, reapplied, leds = 0, false, 0;
    for _, m in ipairs(env.sent) do
      if m.kind == "sysex" and m.bytes:byte(6) == 0x03 then
        entries = entries + 1;
        check(m.bytes:byte(7) <= PLAY, id .. ": an MPC colour entry was rewritten");
        check(not reapplied, id .. ": entries must come before the reapply");
      elseif m.kind == "sysex" and m.bytes:byte(6) == 0x05 then reapplied = true;
      elseif m.kind ~= "sysex" then leds = leds + 1; check(reapplied, id .. ": lights before the palette"); end
    end
    equal(entries, 12, id .. ": palette entries");
    check(leds > 64, id .. ": lights are sent again");
    env:tick();
    check(table.concat(env.logs, "\n"):find('@display status "theme":"' .. id .. '"', 1, true), id .. ": theme in the display state");
  end
  env:clearSent();
  env:cc(CC.shift, 127); env:press(CC.upper); env:cc(CC.shift, 0);
  equal(paletteRGB(env, PLAY), "FF5A18", "with Shift, from studio back to artificer, the last");
  noFailures(env);
end);

test("Setup: a knob to each setting (the theme, auto-zone), named on the display with its value; Setup or Close leaves", function()
  local env, push2 = start();
  local function menu() return (env.files[STATE] or ""):match('"menu":(%b{})') or "(no menu)"; end
  env:press(CC.setup); env:tick();
  equal(menu(), '{"title":"Setup","hint":"Turn the knob over a setting, or press its button",'
    .. '"items":["Theme","Auto-zone",null,null,null,null,null,"Close"],"values":["Studio","Side by side",null,null,null,null,null,null]}',
    "the settings and their values");
  for col = 0, 7 do
    equal(light(env, "cc", CC.upper + col), (col <= 1 or col == 7) and GREY or OFF, "upper button " .. (col + 1));
    equal(light(env, "cc", CC.lower + col), OFF, "lower button " .. (col + 1));
  end
  -- The first encoder is the theme: eight of its steps to one theme (it has no clicks).
  local volume = env.tracks[0].Volume.value;
  for _ = 1, 7 do env:cc(CC.encoder, 1); end
  equal(paletteRGB(env, GREEN), "00FF00", "seven steps: still Studio");
  env:cc(CC.encoder, 1); env:tick();
  equal(paletteRGB(env, GREEN), "30FFA0", "the eighth: Arc");
  has(menu(), '"values":["Arc",', "the display has the new value");
  for _ = 1, 8 do env:cc(CC.encoder, 127); end
  equal(paletteRGB(env, GREEN), "00FF00", "and back");
  equal(env.tracks[0].Volume.value, volume, "the encoder did not move the track's volume");
  -- The second is auto-zone: side by side, stacked, off, and round again. It is saved.
  env.logs = {};
  for _ = 1, 8 do env:cc(CC.encoder + 1, 1); end
  env:tick();
  has(menu(), '"values":["Studio","Stacked",', "eight steps: stacked");
  check(logged(env, "@display save autoZone=stacked"), "saved");
  for _ = 1, 8 do env:cc(CC.encoder + 1, 1); end
  env:tick();
  has(menu(), '"values":["Studio","Off",', "then off");
  env:press(CC.upper + 1); env:tick();
  has(menu(), '"values":["Studio","Side by side",', "its button steps too, round to side by side");
  -- The other encoders do nothing here. (The Swing encoder is still the MPC's swing.)
  env.calls = {};
  for _ = 1, 16 do env:cc(CC.encoder + 2, 1); env:cc(CC.encoder + 4, 1); end
  equal(callsText(env), "", "an encoder without a setting changes nothing");
  -- Setup again, or Close, leaves; the settings stay.
  env:press(CC.setup); env:tick();
  equal(menu(), "(no menu)", "Setup again closes the page");
  equal(light(env, "cc", CC.setup), GREY, "and its light is as before");
  env:press(CC.setup); env:press(CC.upper + 7); env:tick();
  equal(menu(), "(no menu)", "so does Close");
  env:cc(CC.encoder, 1);
  check(env.tracks[0].Volume.value ~= volume, "the encoders are the mixer's again");
  -- A previewPad line left in settings.txt from 2026-12-13 is ignored, without a word.
  env = start({ settings = "previewPad = h16" });
  check(not logged(env, "previewPad"), "not named in the journal");
  noFailures(env);
end);

test("every theme: twenty-one of them, distinct lights, mute / solo / record / play told apart", function()
  local env = start();
  local seen, count, key = {}, 0, nil;
  repeat
    env:clearSent();
    nextTheme(env);
    key = "";
    local rgb = {};
    for index = GREY, PLAY do rgb[index] = paletteRGB(env, index); key = key .. rgb[index]; end
    check(not seen[key], "two themes have the same lights");
    seen[key] = true; count = count + 1;
    for _, pair in ipairs({ { ORANGE, BLUE }, { ORANGE, RED }, { BLUE, RED }, { GREEN, RED }, { GREEN, ORANGE } }) do
      check(rgb[pair[1]] ~= rgb[pair[2]], "colours " .. pair[1] .. " and " .. pair[2] .. " are the same");
    end
    equal(paletteRGB(env, OFF), "000000", "off must stay black");
  until paletteRGB(env, GREEN) == "00FF00" and paletteRGB(env, RED) == "FF0000" or count > 40;   -- back at studio
  equal(count, 21, "themes");
end);

test("Convert has nothing behind it: taken by the script, dark, does nothing", function()
  local env = start();
  env.calls = {};
  local lines = #env.logs;
  equal(env:press(CC.convert), "script", "Convert goes to the script");
  equal(#env.calls, 0, "and does nothing");
  equal(#env.logs, lines, "nor says anything");
  local _, colour = env:lastSent("cc", CC.convert);
  equal(colour, OFF, "its light is off");
  equal(env:cc(64, 127), "through", "the sustain pedal passes through");
end);

-- The MPC keys -------------------------------------------------------------------------------

local function light(env, cc) local _, colour = env:lastSent("cc", cc); return colour; end

test("Shift+Browse, Mix, Clip, Device and Master show the MPC's screens; the one shown is lit", function()
  local env = start();
  equal(light(env, CC.masterKey), WHITE, "Master is lit: the MPC shows Main");
  for _, cc in ipairs({ CC.browse, CC.mix, CC.clip, CC.device }) do equal(light(env, cc), GREY, "CC " .. cc .. " is lit grey"); end
  local function goes(cc, shift, mode, name)
    env.calls = {};
    if shift then env:cc(CC.shift, 127); end
    equal(env:press(cc), "script", name .. " goes to the script");
    if shift then env:cc(CC.shift, 0); end
    equal(callsText(env), "RequestModeChange " .. mode, name);
    equal(env.mpc.engineMode.CurrentMode.value, mode, name .. ": the MPC's mode");
    equal(light(env, cc), WHITE, name .. " is lit while its screen shows");
  end
  goes(CC.browse, true, "Browser", "Shift+Browse");
  equal(light(env, CC.masterKey), GREY, "Master is grey again");
  goes(CC.mix, false, "Track Mixer", "Mix");
  equal(light(env, CC.browse), GREY, "Browse is grey again");
  goes(CC.mix, true, "Pad Mixer", "Shift+Mix");
  goes(CC.clip, false, "Clip Matrix", "Clip");
  goes(CC.clip, true, "Grid View", "Shift+Clip");
  goes(CC.device, false, "Track Edit", "Device");
  goes(CC.masterKey, false, "Main Mode", "Master");
  env.mpc.engineMode.CurrentMode.value = "Browser";       -- changed on the MPC itself
  equal(light(env, CC.browse), WHITE, "Browse follows the MPC's screen");
  noFailures(env);
end);

test("Master is home: the MPC's Main screen, Session on the pads, and every page of the Push's own closed", function()
  local env = start({ keyboard = 0 });
  local function page() return (env.files[STATE] or ""):match('"page":"(%a+)"'); end
  -- From Note mode with the scale page open and the keyboard on the display.
  env:press(CC.note);
  env:cc(CC.shift, 127); env:press(CC.note); env:cc(CC.shift, 0);
  env:press(CC.scale); env:tick();
  equal(page(), "scale", "the scale page is open");
  env.mpc.engineMode.CurrentMode.value = "Track Mixer";
  env.calls = {};
  env:press(CC.masterKey); env:tick();
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "the MPC shows Main");
  equal(page(), "mix", "the display is the mixer: neither the scale page nor the keyboard");
  has(env.files[STATE], '"pads":"clip"', "the pads are Session");
  equal(env.routes["note:0:36"].target, "script", "and launch clips again");
  local _, colour = env:lastSent("cc", CC.session);
  equal(colour, WHITE, "Session is the lit pad mode");
  _, colour = env:lastSent("cc", CC.scale);
  equal(colour, GREY, "Scale is not bright any more");
  env:press(CC.scale); env:press(CC.scale); env:tick();
  equal(page(), "mix", "the keyboard does not come back after the scale page");
  -- From a menu (Browse), in the drum layout.
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env:press(CC.note); env:press(CC.browse); env:tick();
  equal(page(), "menu", "Browse is open");
  env:press(CC.masterKey); env:tick();
  equal(page(), "mix", "Master closes it");
  has(env.files[STATE], '"pads":"clip"', "and the pads are Session");
  equal(env:countRoutes("pad"), 0, "no pad is left on the MPC's pads");
  -- Already home: nothing changes but the MPC's screen is asked for.
  env.calls = {};
  env:press(CC.masterKey);
  equal(callsText(env), "RequestModeChange Main Mode", "at home, Master only shows the MPC's Main screen");
  noFailures(env);
end);

test("screen names: each of a screen's possible names is asked for until one shows it, then only that one", function()
  local env = start({ modes = { "Main Mode", "Grid", "Mixer", "ClipMatrix", "Browser" } });
  local function press(cc, shift)
    env.calls = {};
    if shift then env:cc(CC.shift, 127); end
    env:press(cc);
    if shift then env:cc(CC.shift, 0); end
    return callsText(env);
  end
  equal(press(CC.mix), "RequestModeChange Track Mixer; RequestModeChange Channel Mixer; RequestModeChange Mixer", "Mix: the third name is this MPC's");
  equal(env.mpc.engineMode.CurrentMode.value, "Mixer", "the mixer shows");
  equal(light(env, CC.mix), WHITE, "and Mix is lit");
  check(logged(env, 'push2: buttons: Mix: asked for "Track Mixer": the MPC shows Main Mode'), "the journal has each try: " .. table.concat(env.logs, " | "));
  check(logged(env, 'push2: buttons: Mix: asked for "Mixer": the MPC shows Mixer'), "and what came of it");
  press(CC.masterKey);
  equal(press(CC.mix), "RequestModeChange Mixer", "from then on only the name that worked");
  equal(press(CC.clip), "RequestModeChange Clip Matrix; RequestModeChange Matrix; RequestModeChange ClipMatrix", "Clip: the third");
  equal(press(CC.clip, true), "RequestModeChange Grid View; RequestModeChange Grid", "Shift+Clip");
  -- A screen this MPC has under none of the names: every one is asked for, nothing changes.
  equal(press(CC.device), "RequestModeChange Track Edit; RequestModeChange Program Edit", "Device");
  equal(env.mpc.engineMode.CurrentMode.value, "Grid", "the screen stays");
  -- A name learnt from the MPC itself (the screen opened there) is used at once.
  env.mpc.engineMode.CurrentMode.value = "Pad Mixer";
  equal(press(CC.mix, true), "RequestModeChange Pad Mixer", "Shift+Mix");
  noFailures(env);
end);

test("New and Duplicate: a clip in the selected slot, a copy in the next empty slot below", function()
  local env = start();
  for _, cc in ipairs({ CC.new, CC.duplicate }) do equal(light(env, cc), GREY, "CC " .. cc .. " is lit grey"); end
  env.selectedSlot = { 2, 3 };
  env.calls = {};
  env:press(CC.duplicate);
  check(not callsText(env):find("CopyClip", 1, true), "Duplicate on an empty slot copies nothing");
  check(callsText(env):find("Push 2: Duplicate: select a clip first", 1, true), "and says so: " .. callsText(env));

  env.calls = {};
  env:press(CC.new);
  equal(callsText(env), "CreateClip 2 3", "New makes a clip in the selected empty slot");
  env.calls = {};
  env:press(CC.new);
  check(not callsText(env):find("CreateClip", 1, true), "New on a slot with a clip makes nothing");
  check(callsText(env):find("Push 2: New: that slot has a clip", 1, true), "and says so: " .. callsText(env));

  env.clips["2:4"] = true;                -- the slot below is taken
  env.calls = {};
  env:press(CC.duplicate);
  equal(callsText(env), "CopyClip 2 3 2 5", "Duplicate copies to the first empty slot below");

  env.selectedSlot = { 0, 15 };           -- the last row: nothing below
  env.clips["0:15"] = true;
  env.calls = {};
  env:press(CC.duplicate);
  check(not callsText(env):find("CopyClip", 1, true), "no slot below: nothing copied");

  env.calls = {};
  env:cc(CC.shift, 127); env:press(CC.new); env:cc(CC.shift, 0);
  equal(callsText(env), "InsertRowAndCapture", "Shift+New inserts a scene");
  noFailures(env);
end);

test("Add Track opens a choice of track type on the upper row; a press makes the track and closes it", function()
  local env = start();
  local function status() env:tick(); return env.files["/tmp/push2-display.json"] or ""; end
  equal(light(env, CC.addTrack), GREY, "Add Track is lit grey");
  env.calls = {};
  env:press(CC.addTrack);
  equal(light(env, CC.addTrack), WHITE, "bright while the choice is open");
  check(not callsText(env):find("Create", 1, true), "opening it makes nothing: " .. callsText(env));
  check(status():find('"page":"menu"', 1, true), "the display is told the page: " .. status());
  check(status():find('"menu":{"title":"Add track","hint":"Add Track again to leave","items":["Drum","Keygroup","Plugin","MIDI","Audio","CV",null,null]}', 1, true),
        "and what each button chooses: " .. status());
  for col = 0, 5 do equal(light(env, CC.upper + col), GREY, "upper button " .. (col + 1) .. " is a choice"); end
  equal(light(env, CC.upper + 6), OFF, "upper button 7 is not");
  for col = 0, 7 do equal(light(env, CC.lower + col), OFF, "lower button " .. (col + 1) .. " is dark"); end
  env.calls = {};
  env:press(CC.lower);                    -- the lower row is not the tracks' while it is open
  env:press(CC.upper + 7);                -- nor is a button without a choice anything
  equal(callsText(env), "", "nothing else happens");
  env:press(CC.upper + 4);
  check(callsText(env):find("CreateAudioTrack", 1, true), "the fifth button makes an audio track: " .. callsText(env));
  check(callsText(env):find("Push 2: new Audio track", 1, true), "named on the MPC's screen");
  equal(light(env, CC.addTrack), GREY, "closed again");
  check(status():find('"page":"mix"', 1, true) and not status():find('"menu"', 1, true), "the display is back: " .. status());
  equal(light(env, CC.upper), WHITE, "the upper row is the encoder modes again");
  equal(light(env, CC.lower), WHITE, "the lower row the tracks");

  env:press(CC.addTrack); env:press(CC.addTrack);
  equal(light(env, CC.addTrack), GREY, "Add Track again leaves without making anything");
  env:press(CC.scale); env:press(CC.addTrack);
  check(status():find('"page":"menu"', 1, true), "opening it closes the scale page");
  env:press(CC.scale);
  check(status():find('"page":"scale"', 1, true), "and Scale closes it");
  env:press(CC.scale);
  -- (Plugin goes on to the plugin's list: its own test.)
  for _, kind in ipairs({ "Drum", "Keygroup", "Midi", "Audio", "CV" }) do
    env.calls = {};
    env:press(CC.addTrack); env:press(CC.upper + (({ Drum = 0, Keygroup = 1, Midi = 3, Audio = 4, CV = 5 })[kind]));
    check(callsText(env):find("Create" .. kind .. "Track", 1, true), kind .. ": " .. callsText(env));
  end
  noFailures(env);

  -- Only the kinds this MPC can make are offered.
  env = start({ without = { "clipMatrix.CreateCVTrack", "clipMatrix.CreateKeygroupTrack" } });
  env:press(CC.addTrack);
  check(status():find('"items":["Drum",null,"Plugin","MIDI","Audio",null,null,null]', 1, true), "choices: " .. status());
  equal(light(env, CC.upper + 1), OFF, "no Keygroup button");
  noFailures(env);
end);

test("Delete held and a pad deletes that clip and doesn't launch it; in Note mode it is the MPC's Erase", function()
  local env = start();
  equal(env.routes["cc:0:" .. CC.delete].target, "script", "Session: Delete is the script's");
  equal(light(env, CC.delete), GREY, "Delete is lit grey");
  env.aperture.MoveToColumn(2); env.aperture.MoveToRow(1);
  env.clips["2:1"] = true;                -- under the top-left pad
  env.calls = {};
  env:cc(CC.delete, 127);
  equal(light(env, CC.delete), RED, "red while held");
  env:note(92, 100);                      -- top-left pad
  equal(callsText(env), "DeleteClip 2 1", "the clip under the pad, in the matrix's own coordinates");
  env.calls = {};
  env:note(93, 100);                      -- an empty slot
  equal(callsText(env), "", "an empty slot: nothing deleted, nothing launched");
  env:cc(CC.delete, 0);
  equal(light(env, CC.delete), GREY, "grey again on release");
  env:note(92, 100);
  equal(callsText(env), "aperture.SelectClip 0 0; aperture.TriggerClip 0 0", "without Delete a pad launches as before");

  env:press(CC.note);
  equal(env.routes["cc:0:" .. CC.delete].target, "control", "Note mode: Delete is the MPC's");
  equal(env.routes["cc:0:" .. CC.delete].control, "Erase", "its Erase button");
  equal(light(env, CC.delete), GREY, "lit grey");
  equal(env:press(CC.delete), "control", "a press goes to the MPC");
  env:press(CC.session);
  equal(env.routes["cc:0:" .. CC.delete].target, "script", "Session again: the script's");

  env:cc(CC.delete, 127);                 -- held while the pad mode changes: the hold ends
  env:press(CC.note); env:press(CC.session);
  env.calls = {};
  env:note(92, 100);
  check(not callsText(env):find("DeleteClip", 1, true), "a hold doesn't outlast a mode change: " .. callsText(env));
  noFailures(env);
end);

test("Repeat and User are the MPC's own buttons; Accent is dark", function()
  local env, push2 = start();
  -- A name the MPC knows: the CC is mapped straight to that control.
  for cc, name in pairs({ [CC.user] = "Sixteen Level" }) do
    equal(env.routes["cc:0:" .. cc].target, "control", name .. ": target");
    equal(env.routes["cc:0:" .. cc].control, name, name .. ": the MPC's name");
    equal(light(env, cc), GREY, name .. ": lit grey");
    equal(env:press(cc), "control", name .. ": the MPC handles the press");
  end
  check(logged(env, "push2: buttons: User is the MPC's Sixteen Level (the MPC handles the key)"), "the journal says so");
  -- No such name: the script holds the MPC's button while the key is down.
  for cc, id in pairs({ [CC.repeatKey] = "noteRepeat" }) do
    equal(env.routes["cc:0:" .. cc].target, "script", id .. ": the script's");
    equal(light(env, cc), GREY, id .. ": lit grey");
    env.calls = {};
    env:cc(cc, 127);
    equal(callsText(env), id .. ".Hold", id .. ": held on the key going down");
    equal(light(env, cc), WHITE, id .. ": bright while held");
    env:cc(cc, 127);
    equal(callsText(env), id .. ".Hold", id .. ": not held twice");
    env:cc(cc, 0);
    equal(callsText(env), id .. ".Hold; " .. id .. ".Release", id .. ": released with the key");
    equal(light(env, cc), GREY, id .. ": grey again");
  end
  check(logged(env, "push2: buttons: Repeat is the MPC's noteRepeat button (the script holds it)"), "the journal says so");
  -- Accent is out for now: the script's, dark, and it holds nothing on the MPC.
  equal(env.routes["cc:0:" .. CC.accent].target, "script", "Accent: the script's");
  equal(light(env, CC.accent), OFF, "Accent: dark");
  env.calls = {};
  env:cc(CC.accent, 127); env:cc(CC.accent, 0);
  equal(#env.calls, 0, "Accent does nothing: " .. callsText(env));
  equal(light(env, CC.accent), OFF, "Accent: still dark");

  env:cc(CC.repeatKey, 127);              -- still down when the Push goes away
  push2.OnUnload();
  equal(next(env.heldButtons), nil, "no MPC button is left held after OnUnload");
  equal(env:countRoutes(), 0, "nothing left mapped after OnUnload");
  for _, cc in ipairs({ CC.repeatKey, CC.accent, CC.user, CC.addDevice, CC.delete }) do
    equal(light(env, cc), OFF, "CC " .. cc .. " dark after OnUnload");
  end
  noFailures(env);

  -- An MPC that knows none of the names: every one of them is a held button.
  env = start({ controls = { "Tap Tempo" } });
  equal(env.routes["cc:0:" .. CC.user].target, "script", "User: the script's");
  env.calls = {};
  env:press(CC.user);
  equal(callsText(env), "sixteenLevel.Hold; sixteenLevel.Release", "User holds the MPC's button");
  env:press(CC.note);
  env.calls = {};
  env:cc(CC.delete, 127);
  equal(callsText(env), "erase.Hold", "Note mode: Delete holds the MPC's Erase");
  env:press(CC.session);
  equal(env.heldButtons.erase, nil, "and lets go of it when the pad mode changes");
  noFailures(env);

  -- Neither a name nor a button: dark, and still kept away from the track.
  env = start({ controls = { "Tap Tempo" }, without = { "controlSurface.noteRepeat" } });
  equal(light(env, CC.repeatKey), OFF, "Repeat is dark");
  equal(env:press(CC.repeatKey), "script", "and still goes to the script");
  check(logged(env, "push2: buttons: Repeat stays dark: this MPC has no control and no button for it"), "the journal names it");
  noFailures(env);
end);

test("Fixed Length: dark on an MPC that doesn't offer it; where it does, a switch that is lit while on", function()
  local env = start();
  equal(light(env, CC.fixedLength), OFF, "MPC OS 3.10.1 gives a script no fixed-length property: dark");
  env.calls = {};
  equal(env:press(CC.fixedLength), "script", "it goes to the script");
  equal(#env.calls, 0, "and does nothing");
  check(logged(env, "push2: buttons: without a function on this MPC: Fixed Length"), "the journal names it");
  noFailures(env);

  env = start({ fixedLength = true });
  local fixed = env.mpc.sequencer.recorderProperties.FixedLengthRecording;
  equal(light(env, CC.fixedLength), GREY, "off: grey");
  env:press(CC.fixedLength);
  equal(fixed.value, true, "on");
  equal(light(env, CC.fixedLength), WHITE, "on: white");
  env:press(CC.fixedLength);
  equal(fixed.value, false, "off again");
  fixed.value = true;                     -- switched on the MPC itself
  equal(light(env, CC.fixedLength), WHITE, "the light follows the MPC");
  noFailures(env);
end);

test("the Swing encoder is the MPC's swing, except on the scale page", function()
  local env = start();
  env.calls = {};
  env:cc(CC.swing, 1);
  equal(env.swing, 51, "a click up");
  check(callsText(env):find("Push 2: swing 51%", 1, true), "shown on the MPC's screen: " .. callsText(env));
  env:cc(CC.swing, 127); env:cc(CC.swing, 127);
  equal(env.swing, 50, "not below 50%");
  env.swing = 75;
  env:cc(CC.swing, 1);
  equal(env.swing, 75, "not above 75%");
  env:press(CC.scale);                    -- the scale page: the encoder scrolls the scales
  env:cc(CC.swing, 127);
  equal(env.swing, 75, "untouched while the scale page is open");
  env:press(CC.scale);

  env = start();                          -- an MPC that counts swing as a share of 1
  env.swing = 0.5;
  env:cc(CC.swing, 1);
  check(math.abs(env.swing - 0.51) < 1e-9, "a hundredth a click: " .. tostring(env.swing));
  noFailures(env);
end);

-- Choosing a plugin and a preset; the Browser -----------------------------------------------------

local function menuState(env)
  env:tick();
  return (env.files[STATE] or ""):match('"menu":(%b{})') or "(no menu)";
end
local HYPE = "/synths/Synths/AIR Music Technology - MPC - Hype/Presets/0000-Almighty.xpl";
local PLUGIN_PAGE = '{"title":"Plugin","hint":"track0","items":["Previous","Next",null,null,null,null,"Close","Select"],'
                    .. '"side":["Swing knob","or arrows"],"list":{"rows":';

test("Add Track, Plugin: a list of the MPC's instruments on the Push, then the plugin's presets", function()
  local env = start();
  env:press(CC.addTrack);
  env.calls = {};
  env:press(CC.upper + 2);
  equal(callsText(env), "CreatePluginTrack", "the track is made, and nothing else is touched on the MPC");
  equal(light(env, CC.addTrack), WHITE, "Add Track stays bright");
  equal(menuState(env), PLUGIN_PAGE .. '["Bassline","Electric","Fabric","Hype","Odyssey"],"at":2}}',
        "the display lists the instruments the helper found, by name, at the new track's: the MPC's default (Fabric)");
  check(not menuState(env):find('"mirror"', 1, true), "nothing is read off the MPC's screen");
  equal(env.mpc.engineMode.CurrentPopup.value, "No Popup", "no window is opened on the MPC");
  for col = 0, 7 do
    equal(light(env, CC.upper + col), (col < 2 or col > 5) and GREY or OFF, "upper button " .. (col + 1));
    equal(light(env, CC.lower + col), OFF, "lower button " .. (col + 1));
  end
  for _ = 1, 3 do env:tick(); end
  equal(env.timerMs, nil, "the list is the script's own: there is nothing to keep looking at");

  -- The Swing encoder, the arrows, Previous and Next, and the eight encoders move through it.
  env.calls = {};
  env:cc(CC.swing, 127); env:cc(CC.swing, 127);
  check(menuState(env):find('"rows":["","","Bassline","Electric","Fabric"]', 1, true), "two Swing clicks back: the first: " .. menuState(env));
  env:cc(CC.swing, 1);
  check(menuState(env):find('"rows":["","Bassline","Electric","Fabric","Hype"]', 1, true), "a Swing click is a step down: " .. menuState(env));
  env:cc(CC.swing, 127); env:cc(CC.swing, 127);
  check(menuState(env):find('"rows":["","","Bassline","Electric","Fabric"]', 1, true), "the list stops at its first row: " .. menuState(env));
  equal(light(env, 46), OFF, "at the first row the Up arrow is dark");
  equal(light(env, 47), GREY, "and Down is lit");
  env:press(47); env:press(47);            -- the Down arrow
  env:press(46);                           -- Up
  env:press(CC.upper + 1); env:press(CC.upper + 1); env:press(CC.upper);   -- Next, Next, Previous
  check(menuState(env):find('"rows":["Bassline","Electric","Fabric","Hype","Odyssey"]', 1, true), "the arrows and the two buttons: " .. menuState(env));
  local volume = env.tracks[0].Volume.value;
  env:cc(CC.encoder, 5);
  check(menuState(env):find('"rows":["Bassline","Electric","Fabric",', 1, true), "an encoder without clicks takes eight steps to one");
  env:cc(CC.encoder + 3, 3);
  check(menuState(env):find('"rows":["Electric","Fabric","Hype","Odyssey",""]', 1, true), "then it is a step: " .. menuState(env));
  env:cc(CC.encoder, 40);
  check(menuState(env):find('"rows":["Fabric","Hype","Odyssey","",""]', 1, true), "and the list stops at its last row: " .. menuState(env));
  equal(env.tracks[0].Volume.value, volume, "the encoders are not the tracks' volumes meanwhile");
  equal(env.swing, 50, "nor is Swing the swing");
  env:press(CC.lower); env:press(CC.upper + 3);
  equal(callsText(env), "", "none of this is anything on the MPC");

  -- Select: the plugin's preset file is handed to the MPC, and the presets are next.
  env:press(46);
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "Load " .. HYPE, "Select loads the chosen plugin's first preset file");
  equal(env.plugin, "Hype", "the plugin chosen is the track's");
  equal(menuState(env), '{"title":"Preset","hint":"track0","items":["Previous","Next",null,null,null,null,"Plugin","Done"],'
        .. '"side":["Swing knob","or arrows"],"list":{"rows":["","","Almighty","Melancholy Octaves","Glass"],"at":2}}',
        "the display lists the presets around the chosen one");
  env:tick();
  equal(env.timerMs, 300, "the script keeps looking at which preset the MPC has");
  env.calls = {};
  env:cc(CC.swing, 1);
  equal(callsText(env), "NextPluginPreset", "a Swing click is the next preset");
  check(menuState(env):find('"rows":["","Almighty","Melancholy Octaves","Glass","Low Tide"]', 1, true), "the list moves: " .. menuState(env));
  env:press(CC.upper + 1); env:press(47); env:cc(CC.encoder, 8);
  equal(env.mpc.tracks.currentTrack.PluginPresetName.value, "Brass", "Next, the Down arrow and an encoder step on");
  check(menuState(env):find('"rows":["Glass","Low Tide","Brass","",""]', 1, true), "nothing is listed past the last preset: " .. menuState(env));
  env:press(CC.upper); env:press(46);
  equal(env.mpc.tracks.currentTrack.PluginPresetName.value, "Glass", "Previous and the Up arrow step back");
  -- A preset changed on the MPC itself is followed.
  env.mpc.tracks.currentTrack.SetPluginPresetIndex(0);
  env:tick();
  check(menuState(env):find('"rows":["","","Almighty",', 1, true), "the list follows the MPC: " .. menuState(env));

  -- Plugin: back to the list, which opens at the plugin chosen last. Close leaves it all as it is.
  env.calls = {};
  env:press(CC.upper + 6);
  check(menuState(env):find('"title":"Plugin"', 1, true) and menuState(env):find('"rows":["Electric","Fabric","Hype","Odyssey",""]', 1, true),
        "Plugin shows the list again, at Hype: " .. menuState(env));
  env:cc(CC.swing, 1);
  env:press(CC.upper + 6);
  equal(callsText(env), "", "Close loads nothing");
  equal(menuState(env), "(no menu)", "and the page is left");
  equal(env.plugin, "Hype", "the plugin is the same");
  equal(light(env, CC.addTrack), GREY, "Add Track is grey again");
  equal(light(env, CC.upper), WHITE, "the upper row is the encoder modes again");
  for _ = 1, 3 do env:tick(); end
  equal(env.timerMs, nil, "nothing is left running");
  equal(env.strayPresses, 0, "no dial turn or F key was sent to the MPC");
  noFailures(env);
end);

test("Add Device: the plugin and preset of the current plugin track; the MPC's Sounds on another", function()
  local env = start();
  equal(env.routes["cc:0:" .. CC.addDevice].target, "script", "Add Device is the script's");
  equal(light(env, CC.addDevice), GREY, "lit grey");
  env.calls = {};
  env:press(CC.addDevice);
  equal(callsText(env), "", "nothing is touched on the MPC");
  check(menuState(env):find(PLUGIN_PAGE, 1, true), "the display lists the instruments: " .. menuState(env));
  equal(light(env, CC.addDevice), WHITE, "bright meanwhile");
  equal(light(env, CC.addTrack), GREY, "Add Track is not");
  env:press(CC.addDevice);
  equal(menuState(env), "(no menu)", "Add Device again leaves the page");
  equal(callsText(env), "", "and nothing was loaded");

  -- Shift: the presets straight away.
  env.calls = {};
  env:cc(CC.shift, 127); env:press(CC.addDevice); env:cc(CC.shift, 0);
  equal(callsText(env), "", "nothing is touched on the MPC");
  check(menuState(env):find('"title":"Preset"', 1, true), "the presets are listed: " .. menuState(env));
  env:press(CC.upper + 7);
  equal(menuState(env), "(no menu)", "Done leaves");
  equal(light(env, CC.addDevice), GREY, "grey again");

  -- Scale (or anything else that takes the page) ends the choosing.
  env:press(CC.addDevice);
  env:press(CC.scale);
  env:tick();
  check((env.files[STATE] or ""):find('"page":"scale"', 1, true), "the scale page is open");
  equal(light(env, CC.addDevice), GREY, "Add Device is grey: the choosing is over");
  env:press(CC.scale);
  check(not callsText(env):find("Load", 1, true), "and nothing was loaded: " .. callsText(env));

  -- Another track that isn't a plugin track: the presets' page closes.
  env:cc(CC.shift, 127); env:press(CC.addDevice); env:cc(CC.shift, 0);
  env.mpc.tracks.currentTrack.Type.value = "Audio";
  env:tick();
  equal(menuState(env), "(no menu)", "no presets without a plugin track");
  env.calls = {};
  env:press(CC.addDevice);
  equal(callsText(env), "sounds.Press", "on any other track it is the MPC's Sounds button");
  equal(env.strayPresses, 0, "no dial turn or F key was sent to the MPC");
  noFailures(env);
end);

test("the list of plugins opens at the track's own plugin: on a new track, the MPC's default", function()
  -- The MPC's default plugin is Electric: a new plugin track has its presets.
  local env = start();
  env.presets = { "Ballad EP", "Glass", "Low Tide" };
  env:press(CC.addTrack); env:press(CC.upper + 2);
  check(menuState(env):find('"rows":["","Bassline","Electric","Fabric","Hype"]', 1, true), "at Electric: " .. menuState(env));
  for _ = 1, 3 do env:tick(); end
  equal(env.timerMs, nil, "found at once: nothing to keep looking at");
  env:press(CC.upper + 6);

  -- Add Device on a track whose plugin is Hype: at Hype, though Electric was not chosen there.
  env.presets = { "Almighty", "Glass" };
  env:press(CC.addDevice);
  check(menuState(env):find('"rows":["Electric","Fabric","Hype","Odyssey",""]', 1, true), "at Hype: " .. menuState(env));
  env:press(CC.addDevice);

  -- A plugin the list doesn't have: at the plugin chosen last (Hype, here), else the first.
  env.presets = { "Something Else" };
  env:press(CC.addDevice);
  check(menuState(env):find('"rows":["","","Bassline","Electric","Fabric"]', 1, true), "at the first: " .. menuState(env));
  env:press(CC.addDevice);
  for _ = 1, 10 do env:tick(); end
  equal(env.timerMs, nil, "it stops looking after a while");

  -- The MPC names the new track's presets a moment late: the list moves there when it does.
  env = start();
  env.presetsLate = true;
  env:press(CC.addTrack); env:press(CC.upper + 2);
  check(menuState(env):find('"rows":["","","Bassline","Electric","Fabric"]', 1, true), "at the first meanwhile: " .. menuState(env));
  env:tick();
  equal(env.timerMs, 300, "and it keeps looking");
  env.presetsHidden = false;
  env:tick();
  check(menuState(env):find('"rows":["Bassline","Electric","Fabric","Hype","Odyssey"]', 1, true), "then at Fabric: " .. menuState(env));
  for _ = 1, 3 do env:tick(); end
  equal(env.timerMs, nil, "and stops looking");
  env:press(CC.upper + 6);
  -- Moved by hand before the names come: it stays where it was moved to.
  env:press(CC.addTrack); env:press(CC.upper + 2);
  env:cc(CC.swing, 1);
  env.presetsHidden = false;
  for _ = 1, 3 do env:tick(); end
  check(menuState(env):find('"rows":["","Bassline","Electric","Fabric","Hype"]', 1, true), "at Electric, where it was moved: " .. menuState(env));
  env:press(CC.upper + 6);

  -- Two plugins whose first presets are named alike: no telling which, so the first.
  env = start({ pluginFile = [[return {
    { name = "One", maker = "", path = "/synths/Synths/A - MPC - One/Presets/000-Init.xpl" },
    { name = "Two", maker = "", path = "/synths/Synths/A - MPC - Two/Presets/0000-Init.xpl" },
    { name = "Three", maker = "", path = "/synths/Synths/A - MPC - Three/Presets/000-Pad.xpl" } }]] });
  env.presets = { "Init" };
  env:press(CC.addDevice);
  check(menuState(env):find('"rows":["","","One","Two","Three"]', 1, true), "at the first: " .. menuState(env));
  env:press(CC.addDevice);
  env.presets = { "Pad" };
  env:press(CC.addDevice);
  check(menuState(env):find('"rows":["One","Two","Three","",""]', 1, true), "a name only one has: there: " .. menuState(env));
  noFailures(env);
end);

-- Hype with categories, as the helper lists them: the names of its preset files.
local HYPE_FOLDER = "/synths/Synths/AIR Music Technology - MPC - Hype/Presets/";
local HYPE_CATEGORIES = [[return {
  { name = "Hype", maker = "AIR Music Technology", path = "]] .. HYPE .. [[", presets = 7, categories = {
    { name = "", at = 0, file = "0000-Almighty.xpl", first = "Almighty" },
    { name = "Preview", at = 1, file = "0001-Preview-Glass.xpl", first = "Glass" },
    { name = "Bass Hard", at = 3, file = "0199-Bass Hard-Thud.xpl", first = "Thud" },
    { name = "Pad Warm", at = 5, file = "0300-Pad Warm-Haze.xpl", first = "Haze" } } },
  { name = "Odyssey", maker = "WayOutWare", path = "/synths/Synths/WayOutWare - MPC - Odyssey/Presets/000-Retro Lead.xpl", presets = 3 } }]];
local HYPE_PRESETS = { "Almighty", "Glass", "Low Tide", "Thud", "Boom", "Haze", "Mist" };

test("the presets' categories: the margin names the preset's, the Left and Right arrows go to the one before or after", function()
  local env = start({ pluginFile = HYPE_CATEGORIES });
  env.presets = { table.unpack(HYPE_PRESETS) };
  env.mpc.tracks.currentTrack.SetPluginPresetIndex(0);
  env:cc(CC.shift, 127); env:press(CC.addDevice); env:cc(CC.shift, 0);
  equal(menuState(env), '{"title":"Preset","hint":"track0","items":["Previous","Next",null,"< Category","Category >",null,"Plugin","Done"],'
        .. '"side":["Other","1 of 1","","Left, Right:","category"],"list":{"rows":["","","Almighty","Glass","Low Tide"],"at":2}}',
        "the track's plugin is Hype: its categories, and the first preset is in none");
  equal(light(env, CC.left), OFF, "nothing before: Left is dark");
  equal(light(env, CC.right), GREY, "Right is lit");

  -- Right: the first preset of the next category, by its number.
  env.calls = {};
  env:press(CC.right);
  equal(callsText(env), "SetPluginPresetIndex 1", "the MPC is asked for preset 1");
  check(menuState(env):find('"side":["Preview","1 of 2","","Left, Right:","category"]', 1, true), "in Preview: " .. menuState(env));
  env:cc(CC.swing, 1);
  check(menuState(env):find('"side":["Preview","2 of 2",', 1, true), "a Swing click on: " .. menuState(env));
  env:press(CC.right);
  check(menuState(env):find('"side":["Bass Hard","1 of 2",', 1, true), "Bass Hard: " .. menuState(env));
  env:press(CC.upper + 4);
  check(menuState(env):find('"side":["Pad Warm","1 of 2",', 1, true), "Category > as well: " .. menuState(env));
  check(menuState(env):find('"rows":["Thud","Boom","Haze","Mist",""]', 1, true), "the list follows: " .. menuState(env));
  equal(light(env, CC.right), OFF, "the last category: Right is dark");
  env.calls = {};
  env:press(CC.right);
  equal(callsText(env), "", "and does nothing");
  -- Left: the category before, from anywhere in this one.
  env:cc(CC.swing, 1);
  env:press(CC.left);
  check(menuState(env):find('"side":["Bass Hard","1 of 2",', 1, true), "Left from Pad Warm's second: Bass Hard: " .. menuState(env));
  env:press(CC.upper + 3);
  check(menuState(env):find('"side":["Preview","1 of 2",', 1, true), "< Category as well: " .. menuState(env));
  equal(env.timerMs, 300, "the page keeps following the MPC");

  -- The MPC names the preset at that number otherwise: the category's file is loaded instead.
  env.presets[4] = "Something Else";
  env.presetPlaces = { [HYPE_FOLDER .. "0199-Bass Hard-Thud.xpl"] = 3 };
  env.calls = {};
  env:press(CC.right);
  equal(callsText(env), "Load " .. HYPE_FOLDER .. "0199-Bass Hard-Thud.xpl", "the file is loaded: " .. callsText(env));
  check(menuState(env):find('"side":["Bass Hard","1 of 2",', 1, true), "and the preset is there: " .. menuState(env));
  check(logged(env, "push2: buttons: preset categories: a category's first preset is loaded from its file (the MPC names its preset 3 otherwise)"),
        "the journal says why");
  env.presets[4] = "Thud";

  -- A jump by number that doesn't happen: after a moment, the file.
  env.presetPlaces = { [HYPE_FOLDER .. "0300-Pad Warm-Haze.xpl"] = 5 };
  env.mpc.tracks.currentTrack.SetPluginPresetIndex = function() end;
  env.calls = {};
  env:press(CC.right);
  equal(callsText(env), "", "nothing yet");
  env:tick();
  env:tick();
  equal(callsText(env), "Load " .. HYPE_FOLDER .. "0300-Pad Warm-Haze.xpl", "then the file: " .. callsText(env));
  check(menuState(env):find('"side":["Pad Warm","1 of 2",', 1, true), "Pad Warm: " .. menuState(env));

  -- A window open on the MPC: no file is loaded, and the MPC's screen says why.
  env.mpc.engineMode.CurrentPopup.value = "Insert Effect Parameter Edit";
  env.presets[4] = "Something Else";
  env.calls = {};
  env:press(CC.left);
  check(callsText(env):find("close the window on the MPC first", 1, true) and not callsText(env):find("Load", 1, true),
        "nothing is loaded: " .. callsText(env));
  env.mpc.engineMode.CurrentPopup.value = "No Popup";

  -- The track gets another plugin: its presets have no categories.
  env.presets = { "Retro Lead", "Glass" };
  env.mpc.tracks.currentTrack.PluginPresetIndex.value = 0;
  env:tick();
  equal(menuState(env), '{"title":"Preset","hint":"track0","items":["Previous","Next",null,null,null,null,"Plugin","Done"],'
        .. '"side":["Swing knob","or arrows"],"list":{"rows":["","","Retro Lead","Glass",""],"at":2}}',
        "Odyssey: no categories: " .. menuState(env));
  equal(light(env, CC.left), OFF, "Left is dark");
  equal(light(env, CC.right), OFF, "and Right");
  env:press(CC.upper + 7);
  noFailures(env);
end);

test("the presets' categories: a plugin chosen on the Push has its own; a list that isn't as the helper writes it has none", function()
  local env = start({ pluginFile = HYPE_CATEGORIES });
  env:press(CC.addTrack); env:press(CC.upper + 2);
  env:cc(CC.swing, 127);                   -- from Odyssey to Hype
  env:press(CC.upper + 7);
  equal(env.plugin, "Hype", "Hype is chosen");
  check(menuState(env):find('"side":["Other","1 of 1",', 1, true), "its categories at once: " .. menuState(env));

  -- The MPC names a new track's presets late: the categories come when it does.
  env = start({ pluginFile = HYPE_CATEGORIES });
  env.presetsHidden = true;
  env.presets = { table.unpack(HYPE_PRESETS) };
  env:cc(CC.shift, 127); env:press(CC.addDevice); env:cc(CC.shift, 0);
  check(menuState(env):find('"side":["Swing knob","or arrows"]', 1, true), "none yet: " .. menuState(env));
  env.presetsHidden = false;
  env:tick();
  check(menuState(env):find('"side":["Other","1 of 1",', 1, true), "then Hype's: " .. menuState(env));
  noFailures(env);

  for what, bad in pairs({
    ["a file in another folder"] = '"../Odyssey/Presets/000-Retro Lead.xpl"',
    ["a project file"] = '"Song.xpj"',
    ["a hidden file"] = '".0300-Pad Warm-Haze.xpl"',
  }) do
    env = start({ pluginFile = HYPE_CATEGORIES:gsub('"0300%-Pad Warm%-Haze%.xpl"', function() return bad; end) });
    env.presets = { table.unpack(HYPE_PRESETS) };
    env:cc(CC.shift, 127); env:press(CC.addDevice); env:cc(CC.shift, 0);
    check(menuState(env):find('"side":["Swing knob","or arrows"]', 1, true), what .. ": no categories: " .. menuState(env));
  end
  for what, text in pairs({
    ["out of order"] = HYPE_CATEGORIES:gsub("at = 3", "at = 6"),
    ["past the end"] = HYPE_CATEGORIES:gsub("presets = 7", "presets = 5"),
    ["no count"] = HYPE_CATEGORIES:gsub("presets = 7, ", ""),
    ["a name that isn't text"] = HYPE_CATEGORIES:gsub('name = "Preview"', "name = 3"),
  }) do
    env = start({ pluginFile = text });
    env.presets = { table.unpack(HYPE_PRESETS) };
    env:cc(CC.shift, 127); env:press(CC.addDevice); env:cc(CC.shift, 0);
    check(menuState(env):find('"side":["Swing knob","or arrows"]', 1, true), what .. ": no categories: " .. menuState(env));
    check(menuState(env):find('"items":["Previous","Next",null,null,null,null,"Plugin","Done"]', 1, true), what .. ": Hype is still listed: " .. menuState(env));
  end
  noFailures(env);
end);

test("the list of plugins: only a preset file is ever loaded, and only onto a plugin track", function()
  -- A window is open on the MPC: Select waits, and says so.
  local env = start();
  env:press(CC.addDevice);
  env.mpc.engineMode.CurrentPopup.value = "Insert Effect Parameter Edit";
  env.calls = {};
  env:press(CC.upper + 7);
  check(callsText(env):find("close the window on the MPC first", 1, true), "said on the MPC's screen: " .. callsText(env));
  check(not callsText(env):find("Load", 1, true), "nothing is loaded: " .. callsText(env));
  check(menuState(env):find('"title":"Plugin"', 1, true), "the list stays");
  env.mpc.engineMode.CurrentPopup.value = "No Popup";
  -- The track is no longer a plugin track when Select is pressed.
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env.calls = {};
  env:press(CC.upper + 7);
  check(not callsText(env):find("Load", 1, true), "nothing is loaded onto another kind of track: " .. callsText(env));
  equal(menuState(env), "(no menu)", "and the page closes");
  noFailures(env);

  -- The MPC refuses the file: the list stays, and the journal names the file.
  env = start({ pluginFile = 'return { { name = "Gone", maker = "", path = "/media/Drive/Synths/Gone/Presets/000-Init.xpl" } }' });
  env:press(CC.addDevice);
  env.calls = {};
  env:press(CC.upper + 7);
  check(callsText(env):find("Load /media/Drive/Synths/Gone/Presets/000-Init.xpl", 1, true), "it is asked for: " .. callsText(env));
  check(callsText(env):find("Gone did not load", 1, true), "said on the MPC's screen: " .. callsText(env));
  check(menuState(env):find('"title":"Plugin"', 1, true), "the list stays: " .. menuState(env));
  check(logged(env, "push2: buttons: the plugin Gone: the MPC did not load /media/Drive/Synths/Gone/Presets/000-Init.xpl"), "the journal says so");

  -- A list file with anything else in it: only entries with a name and the path of a preset
  -- file are taken. A project file, a relative path and a function are never handed to the MPC.
  env = start({ pluginFile = [[return {
    { name = "A project", path = "/media/Drive/Song.xpj" },
    { name = "Relative", path = "Presets/000-Init.xpl" },
    { name = "", path = "/synths/Synths/X/Presets/000-Init.xpl" },
    { name = 7, path = "/synths/Synths/X/Presets/000-Init.xpl" },
    "not a table",
    { name = "Hype", maker = 3, path = "/synths/Synths/AIR Music Technology - MPC - Hype/Presets/0000-Almighty.xpl" },
    { name = "Upper", path = "/synths/Synths/Upper/Presets/000-INIT.XPL" },
  }]] });
  env:press(CC.addDevice);
  check(menuState(env):find('"rows":["","","Hype","Upper",""]', 1, true), "only the two preset files are listed: " .. menuState(env));
  noFailures(env);

  -- No list (the display helper isn't running), one that is empty, and one that isn't a list:
  -- the presets only, with no way back to a list, and the journal says why.
  for what, text in pairs({ ["no file"] = false, ["an empty list"] = "return {}", ["not a list"] = "return 7",
                            ["not Lua"] = "this is not Lua", ["raises"] = "error('no')" }) do
    env = start({ pluginFile = text });
    env:press(CC.addTrack);
    env.calls = {};
    env:press(CC.upper + 2);
    equal(callsText(env), "CreatePluginTrack", what .. ": the track is made and nothing else is tried");
    check(menuState(env):find('"items":["Previous","Next",null,null,null,null,null,"Done"]', 1, true), what .. ": presets, without Plugin: " .. menuState(env));
    check(logged(env, "push2: buttons: the list of plugins: none to show (the display helper has left none in /tmp/push2-plugins.lua): the presets only"),
          what .. ": the journal says so");
    noFailures(env);
  end

  -- A list file that tries to call something: it is given nothing to call.
  env = start({ pluginFile = "os.exit(1); return {}" });
  env:press(CC.addDevice);
  check(menuState(env):find('"title":"Preset"', 1, true), "a file that calls out is not a list: " .. menuState(env));

  -- An MPC without mpc.project.Load: the presets only.
  env = start({ without = { "project.Load" } });
  env:press(CC.addDevice);
  check(menuState(env):find('"items":["Previous","Next",null,null,null,null,null,"Done"]', 1, true), "presets, without Plugin: " .. menuState(env));
  check(logged(env, "the list of plugins: none to show (this MPC has no mpc.project.Load)"), "the journal says why");
  noFailures(env);
end);

-- The four arrow keys' lights, as text: Left, Right, Up, Down, each "on" (grey) or "off".
local function arrows(env)
  local out = {};
  for i, cc in ipairs({ 44, 45, 46, 47 }) do out[i] = light(env, cc) == GREY and "on" or "off"; end
  return table.concat(out, " ");
end
-- The Browse page after the helper has answered: the question goes out with the state at one
-- tick and the answer is read at the next.
local function browsed(env)
  for _ = 1, 4 do env:tick(); end
  local menu = (env.files[STATE] or ""):match('"menu":(%b{})') or "(no menu)";
  -- On a drum track the margin also names the pad a sample goes to: kept apart, in env.browseTarget.
  env.browseTarget = menu:match('"side":%["Swing knob","or arrows","","Loads to","pad (%w+)"%]');
  return (menu:gsub('"side":%["Swing knob","or arrows","","Loads to","pad %w+"%]', '"side":["Swing knob","or arrows"]'));
end
-- (On a sample the sixth button is Load to zone: `zone` is its label, "To zone 1" unless given.)
local function browsePage(hint, select, rows, at, preview, zone)
  local toZone = (zone ~= false and (select == "Load" or select == "Keep")) and '"' .. (zone or "To zone 1") .. '"' or "null";
  return '{"title":"Browse","hint":"' .. hint .. '","items":["Folder up","Previous","Next",null,"' .. (preview or "Preview off") .. '",' .. toZone .. ',"Close",'
      .. (select and '"' .. select .. '"' or "null") .. '],"side":["Swing knob","or arrows"],"list":{"rows":' .. rows .. ',"at":' .. (at or 2) .. "}}";
end

test("Browse: the MPC's folders as a list of the Push's own; Open goes into one, Load loads a file", function()
  local env = start();
  env.calls = {};
  env:press(CC.browse);
  equal(callsText(env), "", "nothing is asked of the MPC: its screen stays as it is");
  equal(light(env, CC.browse), WHITE, "Browse is bright");
  env:tick();
  has(env.files[STATE], '"list":{"rows":["","","Reading the folder","",""],"at":2}', "until the helper answers");
  local id = tonumber(env.files[STATE]:match('"browse":{"id":(%d+),"path":""}'));
  check(id, "the state asks the helper for the places: " .. env.files[STATE]);
  equal(browsed(env), browsePage("Places", "Open", '["","","Internal/","Card/",""]'), "the places, each a folder");
  -- The arrows are lit by what they do on the page, not by where the clip window can go.
  equal(arrows(env), "off on off on", "the first place: nothing above the places or before it; Right opens it, Down moves on");
  equal(env.timerMs, nil, "with the answer there, nothing is left running");
  for col = 0, 7 do
    equal(light(env, CC.upper + col), (col < 3 or col == 4 or col > 5) and GREY or OFF, "upper button " .. (col + 1));
    -- the lower row: the four zones of Load to zone, the chosen one bright
    equal(light(env, CC.lower + col), (col == 0 and WHITE) or (col < 4 and GREY) or OFF, "lower button " .. (col + 1));
  end

  -- The Swing encoder, Down / Up, Next / Previous and the eight encoders step through the names.
  env:cc(CC.swing, 1);
  equal(browsed(env), browsePage("Places", "Open", '["","Internal/","Card/","",""]'), "one on");
  env:cc(CC.swing, 1); env:press(47);
  equal(browsed(env), browsePage("Places", "Open", '["","Internal/","Card/","",""]'), "it stops at the end");
  env:press(46); env:press(CC.upper + 2); env:press(CC.upper + 1); env:press(CC.upper + 1); env:cc(CC.encoder + 2, 8);
  equal(browsed(env), browsePage("Places", "Open", '["","Internal/","Card/","",""]'), "up, Next, Previous twice, an encoder: on Card");
  -- Folder up and the Left arrow: the places have nothing above them.
  local asked = #env.browseAsked;
  env:press(CC.upper); env:press(CC.left);
  browsed(env);
  equal(#env.browseAsked, asked, "nothing new is asked for");

  -- Open: into the folder. The question has a new id; the folder's name is beside the list.
  env:press(CC.upper + 7);
  equal(browsed(env), browsePage("Card", "Open", '["","","Kits/","Synths/","kick.wav"]'), "the drive: folders first");
  has(env.files[STATE], '"browse":{"id":' .. (id + 1) .. ',"path":"/media/Card"}', "the state asks for the folder, by a new number");
  -- The Right arrow goes into a folder too, and does nothing on a file.
  env:press(CC.right);
  equal(browsed(env), browsePage("Kits", "Open", '["","","Old/","Snare.WAV","Trap.xtd"]'), "Right arrow: into Kits");
  env:cc(CC.swing, 1);
  equal(browsed(env), browsePage("Kits", "Load", '["","Old/","Snare.WAV","Trap.xtd",""]'), "a sample: the button loads");
  equal(arrows(env), "on on on on", "a sample in the middle of a folder: Left goes up a folder, Right plays it (see Preview)");
  -- Load: the file goes to the MPC, which says so itself for a sample; the page stays.
  env:press(CC.upper + 7);
  equal(callsText(env), "Load /media/Card/Kits/Snare.WAV", "the sample is loaded, and nothing else is done");
  check(logged(env, "push2: browse: loaded /media/Card/Kits/Snare.WAV"), "the journal says so");
  -- A track file takes the place of the current track's instrument: the button says where it goes.
  env:cc(CC.swing, 1);
  equal(browsed(env), browsePage("Kits", "Load to track", '["Old/","Snare.WAV","Trap.xtd","",""]'), "a track file");
  equal(arrows(env), "on off on off", "the last name: no further down");
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "Load /media/Card/Kits/Trap.xtd; ShowTUIFeedback Push 2: Trap.xtd: on track0", "loaded, and said on the MPC's screen");
  equal(browsed(env), browsePage("Kits", "Load to track", '["Old/","Snare.WAV","Trap.xtd","",""]'), "the page stays open");

  -- A folder that can't be read says so; Folder up leaves it, back on the folder it was.
  env:cc(CC.swing, -1); env:cc(CC.swing, -1);
  env:press(CC.upper + 7);
  equal(browsed(env), browsePage("Old", nil, '["","","This folder can\'t be read","",""]'), "the helper's word for it");
  env.calls = {};
  env:press(CC.upper + 7); env:press(CC.right); env:cc(CC.swing, 1);
  equal(callsText(env), "", "there is nothing to open or load");
  env:press(CC.upper);
  equal(browsed(env), browsePage("Kits", "Open", '["","","Old/","Snare.WAV","Trap.xtd"]'), "Folder up");
  env:press(CC.left);
  equal(browsed(env), browsePage("Card", "Open", '["","","Kits/","Synths/","kick.wav"]'), "the Left arrow: up again, on the folder left");

  -- A window is open on the MPC: nothing is loaded under it.
  env:cc(CC.swing, 1); env:cc(CC.swing, 1);
  env.mpc.engineMode.CurrentPopup.value = "Save Project";
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "ShowTUIFeedback Push 2: Browse: close the window on the MPC first", "said, and nothing loaded");
  env.mpc.engineMode.CurrentPopup.value = "No Popup";
  -- The MPC refuses a file: said, and named in the journal.
  env:cc(CC.swing, 1);
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "Load /media/Card/missing.wav; ShowTUIFeedback Push 2: Browse: missing.wav did not load", "the MPC's no is passed on");
  check(logged(env, "push2: buttons: Browse: the MPC did not load /media/Card/missing.wav"), "the journal names the file");
  -- A preset goes onto a plugin track only.
  env:cc(CC.swing, -2); env:press(CC.upper + 7);
  equal(browsed(env), browsePage("Synths", "Load", '["","","Lead.xpl","",""]', nil, nil, false), "a preset: no Load to zone");
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "ShowTUIFeedback Push 2: Browse: a preset needs a plugin track", "not onto a drum track");
  env.mpc.tracks.currentTrack.Type.value = "Plugin";
  env.loads["/media/Card/Synths/Lead.xpl"] = true;
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "Load /media/Card/Synths/Lead.xpl; ShowTUIFeedback Push 2: Lead.xpl", "onto a plugin track");

  -- Close leaves; Browse again opens where it was. The Browse key itself closes the page too.
  env:press(CC.upper + 6);
  equal(browsed(env), "(no menu)", "Close");
  equal(arrows(env), "off on off on", "closed: the arrows are the clip window's again, which can go right and down");
  equal(light(env, CC.browse), GREY, "Browse is grey");
  check(not env.files[STATE]:find('"browse"', 1, true), "and nothing is asked of the helper any more");
  env.calls = {};
  env:press(CC.browse);
  equal(browsed(env), browsePage("Synths", "Load", '["","","Lead.xpl","",""]', nil, nil, false), "again: the folder it showed last");
  env:press(CC.browse);
  equal(browsed(env), "(no menu)", "the Browse key closes its page");
  env:press(CC.browse); env:press(CC.scale);
  equal(browsed(env):find('"title":"Browse"', 1, true), nil, "Scale takes the page");
  env:press(CC.scale);
  equal(callsText(env), "ShowTUIFeedback Push 2: C Major, chromatic", "all of that asked nothing of the MPC but to name the scale");
  for _ = 1, 3 do env:tick(); end
  equal(env.timerMs, nil, "nothing is left running");
  equal(env.strayPresses, 0, "none of the MPC's own buttons was pressed");
  noFailures(env);
end);

-- Into the Kits folder of the stand-in MPC's card, on the sample: Old/, Snare.WAV, Trap.xtd.
local function browseToSnare(env)
  env:press(CC.browse); browsed(env);
  env:cc(CC.swing, 1); env:press(CC.upper + 7); browsed(env);      -- Card
  env:press(CC.upper + 7); browsed(env);                           -- Kits
  env:cc(CC.swing, 1);
end

-- Run the timer until nothing is left on it (a load to a zone takes a dozen steps).
local function settle(env)
  for _ = 1, 200 do                 -- (the Browse page keeps the timer going on a drum track)
    if not env:tick() then return; end
  end
end
local function cornersText(env, pad)
  local out = {};
  for layer, corners in ipairs(env:cornersOf(pad)) do
    local row = "";
    for corner = 1, 4 do row = row .. (corners[corner] and "x" or "."); end
    out[layer] = row;
  end
  return table.concat(out, " ");
end
local function feedbacks(env)
  local out = {};
  for _, call in ipairs(env.calls) do
    local text = call:match("^ShowTUIFeedback Push 2: (.*)");
    if text then out[#out + 1] = text; end
  end
  return table.concat(out, " | ");
end

test("Browse, Load to zone: the sample goes into the zone's layer of the pad hit last, and the pad's zones follow its samples", function()
  local env = start({ lastHit = 6 });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env.samples["Old Kick"], env.padSample[6] = true, "Old Kick";       -- the pad has a sample, in layer 1
  browseToSnare(env);
  equal(browsed(env), browsePage("Kits", "Load", '["","Old/","Snare.WAV","Trap.xtd",""]'), "on a sample the sixth button is Load to zone");
  equal(light(env, CC.upper + 5), GREY, "and it is lit");
  -- The lower buttons choose the zone.
  env:press(CC.lower + 1);
  equal(light(env, CC.lower) .. " " .. light(env, CC.lower + 1), GREY .. " " .. WHITE, "lower button 2: zone 2 is the bright one");
  equal(browsed(env), browsePage("Kits", "Load", '["","Old/","Snare.WAV","Trap.xtd",""]', 2, nil, "To zone 2"), "and the button says so");
  equal(env:press(CC.lower + 5), "script", "a lower button without a zone does nothing");

  env.calls = {};
  env:press(CC.upper + 5);
  equal(callsText(env), "AddSample /media/Card/Kits/Snare.WAV; RequestModeChange Track Edit", "at once: the sample joins the project, and Track Edit is shown; nothing is said yet");
  settle(env);
  equal(env:layerOf(6, 2), "Snare", "the sample is in layer 2 of the pad");
  equal(env:layerOf(6, 1), "Old Kick", "layer 1 is as it was");
  -- (Corners as the helper reads them, a layer at a time: top left, top right, bottom left,
  -- bottom right. Zone 1 is the bottom left, 2 the bottom right, 3 the top left, 4 the top right.)
  equal(cornersText(env, 6), "x.x. .x.x .... ....", "two samples side by side: layer 1 the left half, layer 2 the right, the rest none");
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "the MPC's screen is back where it was");
  equal(feedbacks(env), "Pad A06: 2 zones, side by side | Loaded Snare to Pad A06 Zone 2", "both are said, when it is done");
  check(logged(env, "push2: browse: loaded /media/Card/Kits/Snare.WAV to pad A06 zone 2, and made the pad 2 zones, side by side"), "and the journal has it");
  equal(env.strayTaps .. " " .. env.strayPresses, "0 0", "no tap or press went anywhere else");
  -- The dial went by the places between "None" and the sample in the MPC's list: Old Kick, Snare.
  check(callsText(env):find("MouseDown 170 388; MouseUp 170 388", 1, true), "layer 2's SAMPLE field was tapped: " .. callsText(env));
  check(callsText(env):find("dataDial.Twist 2", 1, true), "and the dial turned two places: " .. callsText(env));
  -- It moves on to the next zone.
  equal(light(env, CC.lower + 1) .. " " .. light(env, CC.lower + 2), GREY .. " " .. WHITE, "zone 3 is next");
  equal(browsed(env), browsePage("Kits", "Load", '["","Old/","Snare.WAV","Trap.xtd",""]', 2, nil, "To zone 3"), "on the button too");

  -- Again, to zone 3: the sample is in the project already. Three samples: each on its own
  -- zone, and zone 4, which has none, plays the first.
  env.calls = {};
  env:press(CC.upper + 5);
  settle(env);
  equal(env:layerOf(6, 3), "Snare", "layer 3 has it too");
  check(not callsText(env):find("AddSample", 1, true), "not added a second time");
  equal(cornersText(env, 6), ".xx. ...x x... ....", "layer 1 on zones 1 and 4, layer 2 on 2, layer 3 on 3");
  equal(feedbacks(env), "Pad A06: 4 zones | Loaded Snare to Pad A06 Zone 3", "said");
  -- Zone 4: four samples, each on its own zone. And there it stays.
  env.calls = {};
  env:press(CC.upper + 5); settle(env);
  equal(env:layerOf(6, 4), "Snare", "layer 4");
  equal(cornersText(env, 6), "..x. ...x x... .x..", "each layer on its own zone");
  equal(feedbacks(env), "Pad A06: 4 zones | Loaded Snare to Pad A06 Zone 4", "said");
  equal(light(env, CC.lower + 3), WHITE, "zone 4 stays the chosen one");
  -- A layer that has the sample already: nothing is turned.
  env.calls = {};
  env:press(CC.upper + 5); settle(env);
  check(not callsText(env):find("dataDial", 1, true), "the dial is left alone: " .. callsText(env));
  check(not callsText(env):find("MouseDown 4", 1, true), "the zones are as they should be: no corner is tapped: " .. callsText(env));
  equal(feedbacks(env), "Loaded Snare to Pad A06 Zone 4", "and it is said all the same");
  noFailures(env);
end);

test("Browse, Load to zone, auto-zone: one sample on all zones; two stacked by Setup; off is a zone to each layer", function()
  local function loadTo(env, z)
    env:press(CC.lower + z - 1);
    env.calls = {};
    env:press(CC.upper + 5); settle(env);
  end
  -- The first sample on an empty pad: all four zones; the empty layers on none.
  local env = start({ lastHit = 3 });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  browseToSnare(env); browsed(env);
  loadTo(env, 1);
  equal(cornersText(env, 3), "xxxx .... .... ....", "one sample: every zone plays it");
  equal(feedbacks(env), "Pad A03: one sample on all zones | Loaded Snare to Pad A03 Zone 1", "said");
  -- The order goes by the layers: a second in layer 3 still takes the right half.
  loadTo(env, 3);
  equal(cornersText(env, 3), "x.x. .... .x.x ....", "layer 1 left, layer 3 right");

  -- Stacked, from settings.txt: the first on the bottom half, the second on the top.
  env = start({ lastHit = 3, settings = "autoZone = stacked\n" });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  check(logged(env, ", auto-zone stacked"), "the settings line says so");
  browseToSnare(env); browsed(env);
  loadTo(env, 1); loadTo(env, 2);
  equal(cornersText(env, 3), "..xx xx.. .... ....", "layer 1 bottom, layer 2 top");
  equal(feedbacks(env), "Pad A03: 2 zones, stacked | Loaded Snare to Pad A03 Zone 2", "said");

  -- Off: each layer on its own zone only, whatever it has, as before there was auto-zone.
  env = start({ lastHit = 3, settings = "autoZone = off\n" });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  browseToSnare(env); browsed(env);
  loadTo(env, 1);
  equal(cornersText(env, 3), "..x. ...x x... .x..", "a zone to each layer");
  equal(feedbacks(env), "Pad A03: changed to multizone | Loaded Snare to Pad A03 Zone 1", "said as before");

  -- A value settings.txt can't have: side by side, and named.
  env = start({ settings = "autoZone = diagonal\n" });
  check(logged(env, "autoZone must be sides, stacked, off"), "named in the journal");
  noFailures(env);
end);

test("Browse, Load to zone: the zone follows the zone hit last in the zones layout", function()
  local env = start({ lastHit = 6 });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env:press(CC.note); env:press(CC.layout);          -- drum pads, then pad zones
  env.padFile = { 13, 7 };                           -- the helper heard Push pad 13: column 5, row 1, the top right of its block
  browseToSnare(env); browsed(env);
  equal(light(env, CC.lower + 3), WHITE, "the top right zone of a pad is zone 4");
  env:press(CC.lower + 1);                           -- chosen by hand
  env:cc(CC.swing, 1); env:cc(CC.swing, -1); browsed(env);
  equal(light(env, CC.lower + 1), WHITE, "the same hit is not followed twice");
  env.padFile = { 0, 8 };                            -- another hit: the bottom left of a block
  env:cc(CC.swing, 1); env:cc(CC.swing, -1); browsed(env);
  equal(light(env, CC.lower), WHITE, "a new hit is: zone 1");
  -- Outside the zones layout a hit says nothing about zones.
  env:press(CC.session);
  env.padFile = { 9, 9 };
  env:cc(CC.swing, 1); env:cc(CC.swing, -1); browsed(env);
  equal(light(env, CC.lower), WHITE, "in Session the zone stays");
  noFailures(env);
end);

test("Browse, Load to zone: please wait. A box on the display, and the Push takes no presses or pad hits until it is done", function()
  local env = start({ lastHit = 6 });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env:press(CC.note);                                -- the drum layout: the pads play the MPC's
  equal(env.routes["note:0:36"].target, "pad", "a drum pad plays the MPC's pad");
  browseToSnare(env); browsed(env);
  env:press(CC.upper + 5);
  env:tick();
  has(env.files[STATE], '"wait":{"title":"Loading to zone 1","text":"Opening Track Edit', "the display says to wait, and what is being done");
  equal(env.routes["note:0:36"].target, "script", "the drum pads are taken back for the time of the load");
  -- Presses, encoder turns and pad hits are ignored meanwhile.
  local menu = (env.files[STATE] or ""):match('"list":(%b{})');
  env.calls = {};
  env:cc(CC.swing, 1); env:press(CC.lower + 2); env:press(CC.session); env:press(CC.upper + 7); env:note(36, 100);
  env:cc(CC.encoder, 5);
  equal(callsText(env), "", "nothing is done for them");
  env:tick();
  equal((env.files[STATE] or ""):match('"list":(%b{})'), menu, "the list has not moved");
  has(env.files[STATE], '"pads":"drum"', "the pad mode is as it was");
  -- The box follows the steps, and goes when it is done.
  local said = {};
  for _ = 1, 200 do
    local text = (env.files[STATE] or ""):match('"wait":{"title":"[^"]*","text":"([^·"]*)');
    if text and said[#said] ~= text then said[#said + 1] = text; end
    if not env:tick() then break; end
  end
  check(#said >= 3, "the steps are shown: " .. table.concat(said, " / "));
  check(not (env.files[STATE] or ""):find('"wait":', 1, true), "the box is gone");
  equal(env.routes["note:0:36"].target, "pad", "the drum pads play the MPC's pads again");
  equal(env:layerOf(6, 1), "Snare", "and the load was done");
  env:cc(CC.swing, 1); browsed(env);
  check((env.files[STATE] or ""):find('"Trap.xtd"', 1, true), "the list moves again");
  -- A load that fails takes the box away too.
  env = start({ lastHit = 6 });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  browseToSnare(env); browsed(env);
  env:press(CC.upper + 5); env:tick(); env:tick();
  env.lastHit = 9;                                   -- a pad hit on the MPC itself
  settle(env);
  check(not (env.files[STATE] or ""):find('"wait":', 1, true), "no box after a failure");
  env:cc(CC.swing, 1); browsed(env);
  check((env.files[STATE] or ""):find('"Trap.xtd"', 1, true), "and the Push takes presses again");
  noFailures(env);
end);

test("Browse, Load to zone: what stops it, and what it leaves behind", function()
  local function ready(options)
    local env = start(options or { lastHit = 2 });
    env.mpc.tracks.currentTrack.Type.value = "Drum";
    browseToSnare(env); browsed(env);
    env.calls = {};
    return env;
  end
  -- Not on another kind of track, under a window, while recording, or before a pad was hit.
  for why, set in pairs({
    ["needs a drum track"] = function(e) e.mpc.tracks.currentTrack.Type.value = "Plugin"; end,
    ["not while recording"] = function(e) e.mpc.sequencer.RecordState.value = 1; end,
    ["close the window on the MPC first"] = function(e) e.mpc.engineMode.CurrentPopup.value = "Save Project"; end,
    ["hit a pad first"] = function(e) e.lastHit = 0; end }) do
    local env = ready();
    set(env);
    env:press(CC.upper + 5); settle(env);
    equal(callsText(env), "ShowTUIFeedback Push 2: Load to zone: " .. why, why);
    equal(next(env.samples), nil, why .. ": nothing joined the project");
    noFailures(env);
  end

  -- Another pad is hit while it works: it stops, the sample it added goes out of the project
  -- again, and the MPC's screen goes back.
  local env = ready();
  env:press(CC.upper + 5);
  env:tick(); env:tick();
  env.lastHit = 9;
  settle(env);
  equal(feedbacks(env), "Load to zone: another pad was hit", "said");
  equal(next(env.samples), nil, "the sample is out of the project again");
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "the screen is back");
  equal(env:layerOf(2, 1), nil, "the pad has nothing");
  check(logged(env, "push2: browse: to zone 1: /media/Card/Kits/Snare.WAV not loaded: another pad was hit"), "and in the journal");
  -- A sample that was in the project before is left there.
  env = ready();
  env.samples["Snare"] = true;
  env:press(CC.upper + 5);
  env:tick(); env:tick();
  env.mpc.tracks.currentTrack.Name.value = "another track";
  settle(env);
  equal(feedbacks(env), "Load to zone: the current track changed", "the track changed");
  check(env.samples["Snare"] and not callsText(env):find("RemoveSample", 1, true), "its own sample stays");
  -- A window opens, or the MPC's screen is taken somewhere else.
  env = ready();
  env:press(CC.upper + 5); env:tick();
  env.mpc.engineMode.CurrentPopup.value = "MPC Question";
  settle(env);
  equal(feedbacks(env), "Load to zone: a window opened on the MPC", "a window");
  env = ready();
  env:press(CC.upper + 5); env:tick();
  env.mpc.engineMode.CurrentMode.value = "Browser";
  settle(env);
  equal(feedbacks(env), "Load to zone: the MPC left its Track Edit screen", "another screen");
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "it is put back all the same");
  -- A file the MPC can't read: its own window says so, and nothing is worked.
  env = ready();
  env:cc(CC.swing, -1); env:press(CC.upper); browsed(env);           -- up to the card: Kits/, Synths/, kick.wav, missing.wav
  env:cc(CC.swing, 3); browsed(env);
  env.calls = {};
  env:press(CC.upper + 5); settle(env);
  equal(callsText(env), "AddSample /media/Card/missing.wav; ShowTUIFeedback Push 2: Load to zone: missing.wav did not load", "the MPC's no is passed on");

  -- Taps that a message on the MPC's screen swallows: the corners read back as they were, and
  -- are tapped again; nothing is taken on trust. (The sample goes in first, then the zones.)
  local function untilIn(e)
    for _ = 1, 100 do
      if e:layerOf(2, 1) == "Snare" then return; end
      e:tick();
    end
  end
  env = ready();
  env:press(CC.upper + 5); untilIn(env);
  env.swallow = 12;
  settle(env);
  equal(cornersText(env, 2), "xxxx .... .... ....", "set at the second go");
  equal(feedbacks(env), "Pad A02: one sample on all zones | Loaded Snare to Pad A02 Zone 1", "and loaded");
  -- Never set: it gives up, and says which step. The sample is in its layer by then, and stays.
  env = ready();
  env:press(CC.upper + 5); untilIn(env);
  env.swallow = 1000;
  settle(env);
  equal(feedbacks(env), "Load to zone: the pad's zones could not be set", "said");
  equal(env:layerOf(2, 1), "Snare", "the sample stays in its layer");
  check(env.samples["Snare"], "and in the project");
  -- The SAMPLE field's tap is swallowed: the dial is put back, the field tapped once more.
  env = ready();
  env:cornersOf(2);
  for layer = 1, 4 do for corner = 1, 4 do env.corners[2][layer][corner] = layer == 1; end end   -- one sample's zones already
  env.samples["Aaa"] = true;
  env:press(CC.upper + 5);
  for _ = 1, 40 do
    if callsText(env):find("fKey2.Press; fKey2.Press; fKey2.Press", 1, true) then break; end
    env:tick();
  end
  env.swallow = 1;
  settle(env);
  equal(env:layerOf(2, 1), "Snare", "in at the second go");
  check(callsText(env):find("dataDial.Twist 2; dataDial.Twist -2", 1, true), "the first turn was put back: " .. callsText(env));
  equal(feedbacks(env), "Loaded Snare to Pad A02 Zone 1", "and said");

  -- Without the display helper nobody reads the corners: the sample is put in, the zones are
  -- left, and the message says so.
  env = ready();
  env.zonesFile = false;
  env:press(CC.upper + 5); settle(env);
  equal(env:layerOf(2, 1), "Snare", "the sample is in the layer");
  equal(cornersText(env, 2), "xxxx xxxx xxxx xxxx", "no corner was touched");
  equal(feedbacks(env), "Loaded Snare to Pad A02 Zone 1 (zones not set: no display helper)", "said");
  -- The helper can't make out the corners: nothing is tapped, nothing loaded.
  env = ready();
  env.zonesFile = 'return { id = 0, failed = "x" }';
  env:press(CC.upper + 5); settle(env);
  equal(feedbacks(env), "Loaded Snare to Pad A02 Zone 1 (zones not set: no display helper)", "an answer to another question is no answer");

  -- Unplugging the Push in the middle stops it without a word.
  env = ready();
  env:press(CC.upper + 5); env:tick(); env:tick();
  env.calls = {};
  env.device.OnUnload();
  equal(feedbacks(env), "", "nothing is said");
  check(callsText(env):find("RequestModeChange Main Mode", 1, true), "the screen goes back: " .. callsText(env));
  equal(next(env.samples), nil, "and the sample goes out again");

  -- Load and Preview keep out of its way.
  env = ready();
  env:press(CC.upper + 5);
  env.calls = {};
  env:press(CC.upper + 7); env:press(CC.upper + 5);
  equal(callsText(env), "", "Load and a second Load to zone wait until it is done");
  settle(env);

  -- An MPC without what it needs has no such buttons.
  env = start({ without = { "samples.AddSample" } });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  browseToSnare(env);
  equal(browsed(env), browsePage("Kits", "Load", '["","Old/","Snare.WAV","Trap.xtd",""]', 2, nil, false), "no Load to zone");
  equal(light(env, CC.lower), OFF, "and no zone buttons");
  noFailures(env);
end);

test("Browse names the pad a sample goes to, and follows a hit", function()
  local env = start({ lastHit = 6 });
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  browseToSnare(env); browsed(env);
  equal(env.browseTarget, "A06", "the margin says: Loads to pad A06");
  -- Another pad is hit (on the Push or the MPC): the margin follows within half a second.
  env.lastHit = 19;
  env:tick(); env:tick(); browsed(env);
  equal(env.browseTarget, "B03", "and now B03");
  equal(env.mpc.controlSurface.pads.CurrentBank.value, 0, "the MPC's pad bank is never moved");
  -- Not a drum track: no pad is named.
  env.mpc.tracks.currentTrack.Type.value = "Plugin";
  env:tick(); env:tick(); browsed(env);
  equal(env.browseTarget, nil, "no pad named");
  noFailures(env);
end);

-- Where the MPC's Browser stands, as text.
local function mpcBrowser(env)
  local b = env.browser;
  return b.path .. " row " .. tostring(b.sel) .. " " .. (b.play and "play on" or "play off");
end

test("Browse, Preview: the MPC's own Browser plays each sample, from the Push 2 Preview folder; nothing is loaded", function()
  local env = start({ lastHit = 6, browserPlay = true });   -- the user keeps the MPC Browser's ▶ on
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  browseToSnare(env); browsed(env);
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "with Preview off the MPC's screen is left alone");
  env.calls = {};
  env:press(CC.upper + 4);
  equal(light(env, CC.upper + 4), WHITE, "Preview is bright");
  settle(env);
  equal(env.mpc.engineMode.CurrentMode.value, "Browser", "the MPC shows its Browser");
  equal(mpcBrowser(env), "/nvme/Push 2 Preview row 1 play on", "on the Push 2 Preview folder, its file chosen, ▶ on");
  equal(table.concat(env.auditionCopies, " | "), "- | /media/Card/Kits/Snare.WAV", "the helper put a silence there, then the sample");
  equal(table.concat(env.browser.heard, " | "), "/nvme/Push 2 Preview/Push 2 Preview.wav", "and the MPC played it, once");
  check(not callsText(env):find("Load", 1, true) and next(env.samples) == nil, "nothing is loaded into the project");
  check(not callsText(env):find("pads.Press", 1, true), "no pad is pressed");
  check(logged(env, "push2: browse: preview of /media/Card/Kits/Snare.WAV"), "the journal says so");
  equal(feedbacks(env), "preview on: the MPC's Browser plays each sample", "the only message is Preview's own");
  equal(browsed(env), browsePage("Kits", "Load", '["","Old/","Snare.WAV","Trap.xtd",""]', 2, "Preview on"), "the last button is Load, as ever");

  -- Moving on stops it; a track file is not played; back on the sample, it plays again.
  env.calls = {};
  env:cc(CC.swing, 1); settle(env);
  equal(callsText(env), "fKey2.Press", "▶ off: what plays stops");
  equal(#env.browser.heard, 1, "a track file is not played");
  env:cc(CC.swing, -1); settle(env);
  equal(#env.browser.heard, 2, "the sample is played again");
  -- The Right arrow plays it once more.
  env:press(CC.right); settle(env);
  equal(#env.browser.heard, 3, "the Right arrow plays it");

  -- Load still loads, onto the pad hit last; To zone works beside Preview.
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "Load /media/Card/Kits/Snare.WAV", "Load");
  env:press(CC.upper + 5); settle(env);
  equal(env:layerOf(6, 1), "Snare", "To zone, with Preview on");
  equal(env.mpc.engineMode.CurrentMode.value, "Browser", "and the MPC's Browser is shown again after it");

  -- Close: ▶ goes back on as the user had it, over a silence (nothing sounds), and the MPC's
  -- screen goes back to what it showed.
  env:press(CC.upper + 6); settle(env);
  equal(env.auditionCopies[#env.auditionCopies], "-", "a silence is put there first");
  equal(mpcBrowser(env), "/nvme/Push 2 Preview row 1 play on", "▶ is on again");
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "the MPC shows what it showed");
  noFailures(env);
end);

test("Browse, Preview: the MPC's Browser is got ready when Preview goes on, behind a please-wait box; a preview then needs none", function()
  local env = start({ lastHit = 6 });
  browseToSnare(env); browsed(env);
  local function box() return (env.files[STATE] or ""):match('"wait":{"title":"([^"]*)","text":"([^·"]*)'); end
  env:cc(CC.swing, 1); browsed(env);                 -- on the track file: nothing to play yet
  env:press(CC.upper + 4); env:tick();
  local title, line = box();
  equal(title, "Getting Preview ready", "the box, at once");
  check(line and line ~= "", "with the step under it: " .. tostring(line));
  -- Presses wait meanwhile.
  local list = (env.files[STATE] or ""):match('"list":(%b{})');
  env:cc(CC.swing, -1); env:press(CC.upper + 7);
  env:tick();
  equal((env.files[STATE] or ""):match('"list":(%b{})'), list, "the list doesn't move");
  -- Ready: the box goes, and the MPC's Browser is on its folder, before any sample is played.
  local steps = {};
  for _ = 1, 100 do
    local _, l = box();
    if l and steps[#steps] ~= l then steps[#steps + 1] = l; end
    if not l and #steps > 0 then break; end
    env:tick();
  end
  check(#steps >= 3, "the steps are shown: " .. table.concat(steps, " / "));
  equal(box(), nil, "the box is gone");
  equal(mpcBrowser(env), "/nvme/Push 2 Preview row 1 play off", "the Browser is ready, ▶ off, nothing played");
  equal(#env.browser.heard, 0, "nothing heard yet");
  -- A preview now has only the quick part, and no box.
  env:cc(CC.swing, -1);
  local boxed = false;
  for _ = 1, 40 do env:tick(); boxed = boxed or box() ~= nil; end
  check(not boxed, "no box for a preview");
  equal(#env.browser.heard, 1, "the sample is heard");
  -- Browse closed and opened again with Preview on: got ready again, behind the box.
  env:press(CC.upper + 6); settle(env);
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "Close gave the MPC its screen back");
  env:press(CC.browse); env:tick();
  equal(box(), "Getting Preview ready", "Browse with Preview on: the box again");
  settle(env);
  equal(box(), nil, "and it goes");
  equal(mpcBrowser(env), "/nvme/Push 2 Preview row 1 play off", "ready again");
  noFailures(env);
end);

test("Browse, Preview: the Right arrow plays with Preview off; the MPC's Browser moved elsewhere is put back; what stops it", function()
  local folders = {
    [""] = { name = "Places", entries = { { name = "Card", dir = true, path = "/media/Card" } } },
    ["/media/Card"] = { name = "Card", parent = "", entries = { "Hat.aif", "Kick.wav" } },
  };
  local loads = { ["/media/Card/Hat.aif"] = true, ["/media/Card/Kick.wav"] = true };
  local function ready(options)
    options = options or {};
    options.folders, options.loads = folders, loads;
    local env = start(options);
    env:press(CC.browse); browsed(env);
    env:press(CC.upper + 7); browsed(env);           -- into Card, on Hat.aif
    env.calls = {};
    return env;
  end
  -- Preview off: the Right arrow plays the chosen sample, and that is all.
  local env = ready();
  equal(light(env, CC.right), GREY, "the Right arrow is lit on a sample, on any track");
  env:press(CC.right); settle(env);
  equal(table.concat(env.browser.heard, " | "), "/nvme/Push 2 Preview/Push 2 Preview.aif", "played, under its own ending");
  equal(mpcBrowser(env), "/nvme/Push 2 Preview row 1 play on", "▶ on");
  -- Another ending is another name: the MPC's Browser has to choose it again.
  env:cc(CC.swing, 1); browsed(env);
  env:press(CC.right); settle(env);
  equal(env.browser.heard[#env.browser.heard], "/nvme/Push 2 Preview/Push 2 Preview.wav", "the .wav after the .aif");
  equal(#env.browser.heard, 2, "played once");

  -- The user takes the MPC's Browser somewhere else: the next preview isn't heard from there, so
  -- the Browser is put back on the folder and it plays.
  env.browser.place, env.browser.path, env.browser.sel = "Card", "/media/Card", 1;
  env.calls = {};
  env:press(CC.right); settle(env);
  equal(mpcBrowser(env), "/nvme/Push 2 Preview row 1 play on", "back on the folder");
  equal(env.browser.heard[#env.browser.heard], "/nvme/Push 2 Preview/Push 2 Preview.wav", "and heard from there");
  equal(feedbacks(env), "", "without a word");

  -- What stops it, said on the MPC's screen.
  env = ready({ filesystem = true });
  env.auditionHelper = false;
  env:press(CC.right); settle(env);
  equal(feedbacks(env), "Preview: needs the display helper", "no helper");
  env = ready();
  env.mpc.engineMode.CurrentPopup.value = "Save Project";
  env:press(CC.right); settle(env);
  equal(feedbacks(env), "Preview: close the window on the MPC first", "a window open on the MPC");
  equal(#env.browser.heard, 0, "nothing played");
  env.mpc.engineMode.CurrentPopup.value = "No Popup";
  -- A folder that isn't first in User (the Browser sorted another way): said, and nothing played.
  env = ready();
  env.auditionTouched = nil;
  local list = env.browserList;
  env.browserList = function(self, path) if (path or self.browser.path) == "/nvme" then return { "MPC Documents/", "Push 2 Preview/" }; end return list(self, path); end
  env:press(CC.right); settle(env);
  check(feedbacks(env):find("Preview: the MPC's Browser didn't play it. It finds its Push 2 Preview folder by date", 1, true), "said: " .. feedbacks(env));
  equal(#env.browser.heard, 0, "nothing played");
  -- The Push is unplugged while it plays: ▶ off, and the MPC's screen goes back.
  env = ready();
  env:press(CC.right); settle(env);
  env.device.OnUnload(); env:tick();
  equal(env.browser.play, false, "▶ off");
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "the MPC's screen as it was");
  noFailures(env);
end);

test("Browse, Load to zone on a pad of bank E to H", function()
  local env = start({ lastHit = 113 });               -- H01
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env.mpc.controlSurface.pads.CurrentBank.value = 7;
  browseToSnare(env); browsed(env);
  equal(env.browseTarget, "H01", "the margin says H01");
  env.calls = {};
  env:press(CC.upper + 5); settle(env);
  equal(env:layerOf(113, 1), "Snare", "zone 1 of H01");
  equal(feedbacks(env), "Pad H01: one sample on all zones | Loaded Snare to Pad H01 Zone 1", "and said");
  noFailures(env);
end);

test("Browse: only folders and files of a kind that can be loaded are taken from the helper's list", function()
  -- A list with other things in it: a project, a file of no known kind, names that lead
  -- elsewhere, a file with a path of its own, and things that are not entries.
  local env = start({ folders = {
    [""] = { name = "Places", entries = { { name = "Card", dir = true, path = "/media/Card" },
                                          { name = "Relative", dir = true, path = "media/Card" },
                                          { name = "Song", path = "/media/Card/Song.xpj" } } },
    ["/media/Card"] = { name = "Card", parent = "", more = true, entries = {
      "Song.xpj", "Sequence.sxq", "notes.txt", "noending", "../up.wav", "a/b.wav", "..", "", 7, '"text"',
      { name = "elsewhere.wav", path = "/etc/passwd" }, { name = "project.wav", path = "/media/Card/Song.xpj" },
      "kick.wav", "Loop.AIFF" } },
  }, loads = { ["/media/Card/kick.wav"] = true, ["/media/Card/Song.xpj"] = true, ["/media/Card/elsewhere.wav"] = true } });
  env:press(CC.browse);
  equal(browsed(env), browsePage("Places", "Open", '["","","Card/","",""]'), "a place needs a whole path of its own, and is a folder");
  env:press(CC.upper + 7);
  equal(browsed(env), browsePage("Card", "Load", '["","","elsewhere.wav","project.wav","kick.wav"]'), "only what can be loaded is listed");
  -- A file is loaded from the folder it is listed in, whatever path the list gives it.
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "Load /media/Card/elsewhere.wav", "by its name, in this folder");
  env:cc(CC.swing, 1);
  env.calls = {};
  env:press(CC.upper + 7);
  equal(callsText(env), "Load /media/Card/project.wav; ShowTUIFeedback Push 2: Browse: project.wav did not load", "never the project it points at");
  env:cc(CC.swing, 3);
  equal(browsed(env), browsePage("Card", "Load", '["project.wav","kick.wav","Loop.AIFF","(there are more: only the first 4 are listed)",""]'),
        "a folder with more than are listed says so");
  noFailures(env);

  -- An answer to another question (an older one, or another script's) is not taken; nor is a
  -- file that is not a list, or one that tries to call something.
  for what, text in pairs({ ["another id"] = 'return { id = 1, path = "/x", name = "x", entries = { { name = "a.wav" } } }',
                            ["not a table"] = "return 7", ["not Lua"] = "this is not Lua",
                            ["calls out"] = "os.exit(1)" }) do
    env = start();
    env.browseFile = text;
    env:press(CC.browse);
    env:tick(); env:tick();
    has(env.files[STATE], '"rows":["","","Reading the folder","",""]', what .. ": still waiting");
    noFailures(env);
  end
end);

test("Browse without the display helper, or on an MPC that can't load a file: the MPC's own Browser", function()
  local env = start();
  env.browseFile = false;                 -- nobody answers
  env.calls = {};
  env:press(CC.browse);
  local ticks = 0;
  while env.timerMs and ticks < 100 do env:tick(); ticks = ticks + 1; end
  equal(callsText(env), "RequestModeChange Browser", "after two seconds: the MPC shows its Browser");
  check(ticks >= 20 and ticks <= 23, "asked for about two seconds: " .. ticks .. " looks");
  equal(browsed(env), "(no menu)", "and the page is closed");
  equal(light(env, CC.browse), WHITE, "Browse is lit: the MPC shows its Browser");
  check(logged(env, "push2: buttons: Browse: no answer from the display helper in /tmp/push2-browse.lua"), "the journal says why");
  noFailures(env);

  -- The helper stops answering while the page is open: the page stays, and says so.
  env = start();
  env:press(CC.browse);
  browsed(env);
  env.browseFile = false;
  env.calls = {};
  env:press(CC.upper + 7);
  while env.timerMs do env:tick(); end
  equal(callsText(env), "ShowTUIFeedback Push 2: Browse: the display helper doesn't answer", "said on the MPC's screen");
  check(browsed(env):find('"title":"Browse"', 1, true), "the page stays");
  noFailures(env);

  env = start({ without = { "project.Load" } });
  env.calls = {};
  env:press(CC.browse);
  equal(callsText(env), "RequestModeChange Browser", "no mpc.project.Load: the MPC's Browser, as Shift+Browse");
  equal(browsed(env), "(no menu)", "without a page on the Push");
  noFailures(env);
end);

test("keys with the helper's keyboard: the pads stay with the script, and the helper is told the notes", function()
  local env, push2 = start();
  local OCTAVE_UP = 55;
  local function padLight(note) local _, colour = env:lastSent("note", note); return colour; end
  env.keyboard = env.now;               -- the helper wrote the time just now
  env:press(CC.note);                   -- a Plugin track: keys
  equal(env:countRoutes("virtualPad"), 0, "no pad goes to the MPC's virtual pads");
  for note = 36, 99 do equal(env.routes["note:0:" .. note].target, "script", "pad " .. note .. " stays with the script"); end
  check(logged(env, "push2: keys: played by the helper's keyboard (Push 2 Keys)"), "the journal says who plays");
  equal(padLight(36), WHITE, "the lights are the layout's as ever: C is bright");
  equal(padLight(37), OFF, "C# is dark");
  env:tick();
  has(env.files[STATE], '"pads":"keys"', "the state");
  has(env.files[STATE], '"play":{"notes":[36,37,38,39,40,41,42,43,41,42,43,44,45,46,47,48,46,', "the note of each pad, from the bottom left");
  has(env.files[STATE], ',78]}', "up to the top right");
  check(not env.files[STATE]:find('"full"', 1, true), "no key is named for full velocity");

  env.calls = {};
  env:note(36, 100);
  equal(#env.calls, 0, "a pad does nothing on the MPC: the helper plays it");

  -- A pad that is held is green, and so is every other pad with its note (fourths: pad 41 is
  -- five semitones up, and so is the first pad of the next row, 44).
  equal(padLight(36), GREEN, "the pad held is green");
  env:note(41, 90);
  equal(padLight(41), GREEN, "F is green");
  equal(padLight(44), GREEN, "and so is the other F");
  equal(padLight(40), GREY, "E is as it was");
  env:note(44, 80);                     -- the same note from its other pad
  env:note(41, 0);
  equal(padLight(41), GREEN, "still held by the other pad");
  env:note(44, 0);
  equal(padLight(41), GREY, "let go: F is as it was");
  equal(padLight(44), GREY, "on both pads");
  push2.HandleMIDINoteOn(0, 36, 0);     -- a release sent as a note-on with no velocity
  equal(padLight(36), WHITE, "C is the root's white again");
  -- A change of layout while a pad is held: the lights are the new layout's.
  env:note(36, 100);
  env:press(OCTAVE_UP);
  equal(padLight(36), WHITE, "an octave up, the held pad is not left green");
  env:note(36, 0);
  env:press(54);                        -- Octave down again

  env:note(38, 100); env:press(CC.session);
  equal(padLight(38) ~= GREEN, true, "Session: no pad is left green");
  env:note(38, 0); env:press(CC.note);
  equal(padLight(36), WHITE, "and Note again starts with nothing held");

  env:press(OCTAVE_UP);
  env:tick();
  equal(env:countRoutes("virtualPad"), 0, "an octave up: still no virtual pads");
  has(env.files[STATE], '"play":{"notes":[48,49,50,', "the helper is told the new notes");
  env:press(CC.scale);
  env:press(CC.upper + 6);              -- layout: chromatic -> chromatic colour
  env:press(CC.upper + 6);              -- -> colour dim
  env:press(CC.upper + 6);              -- -> piano
  env:press(CC.upper + 6);              -- -> in key
  env:press(CC.scale);
  env:tick();
  has(env.files[STATE], '"play":{"notes":[48,50,52,53,55,57,59,60,53,', "in key: the scale's notes, rows a fourth apart");

  env:press(CC.session);
  env:tick();
  check(not env.files[STATE]:find('"play"', 1, true), "Session: the helper is told to play nothing");
  equal(env.routes["note:0:36"].target, "script", "and the pads are the script's, for clips");
  env:press(CC.note);
  env:tick();
  has(env.files[STATE], '"play":{"notes":[48,50,', "Note again: the keyboard again");

  push2.OnUnload();
  equal(env.files[STATE], '{"v":1,"alive":false}', "unload: nothing to play");
  noFailures(env);
end);

test("keys without the helper's keyboard, or when it stops: the MPC's virtual pads", function()
  -- A time written long ago is a helper that has stopped.
  local env, push2 = start();
  env.keyboard = env.now - 60000;
  env:press(CC.note);
  equal(env:countRoutes("virtualPad"), 64, "a stale file: the MPC's virtual pads");
  check(logged(env, "push2: keys: played through the MPC's pads, because the helper's keyboard isn't there"), "the journal says so");
  env:tick();
  check(not env.files[STATE]:find('"play"', 1, true), "and the helper is given nothing to play");
  -- The clock is 32 bits wide and goes round: a time just before that still counts as now.
  env = start();
  env.now = 500;
  env.keyboard = 0xFFFFFFFF - 1000;
  env:press(CC.note);
  equal(env:countRoutes("virtualPad"), 0, "across the clock's wrap: the keyboard");
  -- A file that is not a number.
  env = start();
  env.keyboard = '"soon"';
  env:press(CC.note);
  equal(env:countRoutes("virtualPad"), 64, "a file without a time: the virtual pads");

  -- The helper stops while the keys are being played: a pad press notices, a few seconds on.
  env, push2 = start();
  env.keyboard = env.now;
  env:press(CC.note);
  equal(env:countRoutes("virtualPad"), 0, "the keyboard plays");
  env.now = env.now + 2000;
  env:note(40, 100);
  equal(env:countRoutes("virtualPad"), 0, "two seconds on nothing is looked up again");
  env.now = env.now + 8000;             -- the helper wrote nothing in that time
  env:note(40, 100);
  equal(env:countRoutes("virtualPad"), 64, "ten seconds on, at a pad press: the MPC's virtual pads take over");
  equal(env.routes["note:0:36"].pad, 0, "with the same notes");
  env:tick();
  check(not env.files[STATE]:find('"play"', 1, true), "and the helper is told to play nothing");
  -- Back again at the next change of the keys.
  env.keyboard = env.now;
  env:press(55);                        -- Octave up
  equal(env:countRoutes("virtualPad"), 0, "the keyboard is there again at the next change: it plays");
  push2.OnUnload();
  equal(env:countRoutes(), 0, "nothing left mapped after OnUnload");
  noFailures(env);
end);

test("an MPC without these functions: the keys are dark and do nothing, nothing is raised", function()
  local env = start({ without = { "engineMode", "clipMatrix.CreateClip", "clipMatrix.CopyClip", "clipMatrix.DeleteClip",
                                  "clipMatrix.CreateDrumTrack", "clipMatrix.CreateKeygroupTrack",
                                  "clipMatrix.CreatePluginTrack", "clipMatrix.CreateMidiTrack",
                                  "clipMatrix.CreateAudioTrack", "clipMatrix.CreateCVTrack",
                                  "sequencer.recorderProperties",
                                  "sequencer.quantiser.SetSwing", "project.Load" } });
  env.calls = {};
  for _, cc in ipairs({ CC.browse, CC.mix, CC.clip, CC.device, CC.masterKey, CC.addTrack, CC.new, CC.duplicate,
                        CC.fixedLength, CC.delete }) do
    equal(light(env, cc), OFF, "CC " .. cc .. " is dark");
    equal(env:press(cc), "script", "CC " .. cc .. " still goes to the script");
  end
  env:cc(CC.swing, 1);
  equal(callsText(env), "", "nothing was called");
  env:cc(CC.delete, 127); env:note(92, 100); env:cc(CC.delete, 0);
  equal(callsText(env), "aperture.SelectClip 0 0; aperture.TriggerClip 0 0", "Delete can't delete: the pad launches");
  check(logged(env, "push2: buttons: without a function on this MPC: Browse, Mix, Clip, Device, Master, Add Track, "
                    .. "New, Duplicate, Fixed Length, Delete, the Swing encoder"), "the journal lists them: " .. table.concat(env.logs, " | "));
  noFailures(env);
end);

suite.finish();
