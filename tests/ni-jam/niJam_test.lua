-- Maschine JAM: loads the real niJam.lua against the stubbed MPC (tests/lib/mpc_stub.lua) and
-- plays the helper's part: notes and CCs in on the Control port, sysex frames out on Lights.
-- Run from anywhere: lua tests/ni-jam/niJam_test.lua   (or tests/run.sh ni-jam)
local root = (arg and arg[0] or ""):match("^(.*)/tests/") or ".";
local stub = dofile(root .. "/tests/lib/mpc_stub.lua");
local suite = stub.suite();
local test, check, equal = suite.test, suite.check, suite.equal;

local SCRIPT = root .. "/controllers/ni-jam/niJam.lua";

-- What the helper sends (controllers/ni-jam/helper/midimap.go).
local PAD, SCENE, GROUP = 22, 0, 8          -- pads ch 0; scenes and groups ch 1
local ENCODER, STRIP, TOUCH, TOUCH2 = 86, 8, 50, 70;
local CC = { SONG = 30, STEP = 31, PADMODE = 32, NOTEREPEAT = 33, UP = 40, DOWN = 41, LEFT = 42, RIGHT = 43,
             BROWSE = 44, PERFORM = 45, NOTES = 46, LOCK = 47, TUNE = 48, SWING = 49, MST = 60, GRP = 61,
             SELECT = 80, SHIFT = 81, ENCPUSH = 87, MACRO = 90, LEVEL = 91, AUX = 92, CLEAR = 95,
             DUPLICATE = 96, CONTROL = 97, AUTO = 98, PAGERIGHT = 104, PAGELEFT = 107, PLAY = 108, REC = 109,
             TEMPO = 110, SOLO = 111, MUTE = 112, GRID = 113 };
-- What it takes back: 7D 4A 4D <command> <data>.
local CMD = { RGB = 1, STRIP = 2, MONO = 3, ANIM = 4, TEMPO = 6, VELOCITY = 0x10, KEYS = 0x11, STRUM = 0x12,
              FOLLOW = 0x13, SAVE = 0x20, FORGET = 0x21, HELLO = 0x30, METER = 0x31 };
local RED, GREEN, CYAN, WHITE = 1, 7, 9, 17;
local function colour(hue, level) return hue * 4 + level; end
local PULSE, BLINK = 1, 2;
local READY, PLAYING = 2, 4;
local MONO_PLAY = 28;

local function start(options)
  local env = stub.new(options);
  local jam = env:load(SCRIPT, "niJam");
  jam.OnLoad();
  env:tick();
  return env, jam;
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

-- Every sysex for a command sent since the last clearSent, as strings of data bytes.
local function sysexes(env, cmd)
  local out = {};
  for _, m in ipairs(env.sent) do
    if m.kind == "sysex" then
      equal(m.bytes:sub(1, 3), "\x7D\x4A\x4D", "sysex header");
      equal(m.port, 0, "sysex port (Lights)");
      if m.bytes:byte(4) == cmd then out[#out + 1] = m.bytes:sub(5); end
    end
  end
  return out;
end
local function last(env, cmd)
  local all = sysexes(env, cmd);
  return all[#all];
end
-- The lights as the helper has them: the last frame of each kind sent since the start.
local function lights(env)
  local frames = {};
  for _, cmd in ipairs({ CMD.RGB, CMD.STRIP, CMD.MONO, CMD.ANIM }) do frames[cmd] = last(env, cmd); end
  return {
    rgb = function(i) return frames[CMD.RGB]:byte(i + 1); end,
    anim = function(i) return frames[CMD.ANIM]:byte(i + 1); end,
    strip = function(s, k) return frames[CMD.STRIP]:byte(s * 11 + k + 1); end,
    mono = function(i) return frames[CMD.MONO]:byte(i + 1); end,
  };
end
local function pad(col, row) return PAD + row * 8 + col; end
local function hit(env, note) env:note(note, 127, 0); env:note(note, 0, 0); end
local function hold(env, cc) env:cc(cc, 127); end
local function let(env, cc) env:cc(cc, 0); end
local function near(got, want, what) check(math.abs(got - want) < 1e-6, (what or "value") .. ": got " .. got .. ", want " .. want); end

---------------------------------------------------------------------------------------------------

test("loads without io/os, creates no globals, starts nothing, reports itself", function()
  local env = stub.new();
  env:load(SCRIPT, "niJam");
  equal(#env.globals, 0, "globals created (" .. table.concat(env.globals, ",") .. ")");
  equal(env.logs[1], "niJam: script file loaded (1.0)", "first log line");
  equal(env.logs[2], "niJam: settings: strips jump, buttons 12/127", "second log line");
  check(logged(env, "helper: not started from here"), "no loadlib here: says so");
  equal(env:countRoutes(), 0, "routes before a JAM is attached");
end);

test("the helper is started through jam-helper.so at load", function()
  local asked;
  local env = stub.new({ loadlib = function(path, name)
    asked = path .. " " .. name;
    return function() end;
  end });
  env:load(SCRIPT, "niJam");
  check(asked and asked:find("/controllers/ni%-jam/jam%-helper%.so jam_start$"), "loadlib asked for: " .. tostring(asked));
  check(logged(env, "helper: asked for, through jam-helper.so"), "logged the start");
end);

test("OnLoad greets the helper and routes the surface; OnUnload leaves nothing behind", function()
  local env, jam = start();
  noFailures(env);
  equal(env.sent[1].bytes, "\x7D\x4A\x4D\x30" .. "1.0", "the first thing sent is hello");
  equal(env.routes["note:0:" .. PAD].target, "script", "pad 1");
  equal(env.routes["note:0:" .. (PAD + 63)].target, "script", "pad 64");
  equal(env.routes["note:1:" .. SCENE].target, "script", "scene 1");
  equal(env.routes["note:1:" .. (GROUP + 7)].target, "script", "group H");
  equal(env.routes["cc:0:" .. CC.SHIFT].target, "script", "SHIFT");
  equal(env.routes["cc:0:" .. ENCODER].target, "script", "encoder");
  equal(env.timerMs, 20, "timer");
  local routes, listeners = env:countRoutes(), env.listenerCount;
  check(listeners > 128, "clip listeners registered");
  check(called(env, "aperture.SetLabel Maschine JAM"), "the window is labelled");

  jam.OnLoad(); env:tick();
  equal(env:countRoutes(), routes, "routes after a second OnLoad");
  equal(env.listenerCount, listeners, "listeners after a second OnLoad");

  jam.OnUnload();
  equal(env:countRoutes(), 0, "routes after OnUnload");
  equal(env.listenerCount, 0, "listeners after OnUnload");
  equal(env.timerMs, nil, "timer after OnUnload");
  noFailures(env);
end);

test("plugging in again starts on clips and volume, whatever mode the JAM was left in", function()
  local env, jam = start();
  env:press(CC.PADMODE);                                   -- drums
  env:press(CC.CONTROL);                                   -- Q-Links
  env:press(CC.NOTES);
  env:press(CC.LOCK);
  env:note(SCENE + 1, 127, 1);                             -- a morph time: not a mode, so it stays
  local routesInModes = env:countRoutes();

  jam.OnUnload();
  jam.OnLoad(); env:tick();
  equal(env.routes["note:0:" .. pad(0, 7)].target, "script", "bottom-left pad launches clips");
  equal(env:countRoutes(), select(2, pcall(function() local e = start(); return e:countRoutes(); end)),
        "the same routes as a fresh start (in modes: " .. routesInModes .. ")");
  local l = lights(env);
  equal(l.mono(24), 12, "LOCK dim");
  equal(l.mono(23), 12, "NOTES dim");
  equal(l.mono(20), 12, "CONTROL dim");
  equal(l.mono(18), 127, "LEVEL lit");
  equal(last(env, CMD.STRUM), "\0", "no strum strips");
  env:press(CC.LOCK); env:tick();
  equal(lights(env).mono(24), 127, "LOCK still works");
  equal(lights(env).rgb(1), colour(5, 3), "and the morph time chosen before is kept");
  env:press(CC.LOCK);
  equal(env.routes["note:0:" .. pad(0, 7)].target, "script", "LOCK goes back to clips, not drums");
  noFailures(env);
end);

test("no clip workflow: red pads, nothing routed, input ignored", function()
  local env, jam = start({ clipWorkflow = false });
  equal(env:countRoutes(), 0, "routes");
  equal(lights(env).rgb(8), colour(RED, 2), "pad 1");
  jam.HandleMIDINoteOn(0, PAD, 127);
  equal(#env.calls, 0, "calls");
end);

test("clips light in their colour; playing pulses; every kind of frame is one sysex a tick", function()
  local env = start();
  local clip = env.aperture.clipProperties[0][0];
  clip.Colour.value = 0xFF00FF00;
  clip.State.value = READY;
  env:clearSent(); env:tick();
  equal(#sysexes(env, CMD.RGB), 1, "one colour frame");
  equal(#last(env, CMD.RGB), 80, "colour frame size");
  equal(lights(env).rgb(8), colour(GREEN, 1), "ready: the clip's colour, dimmer");
  clip.State.value = PLAYING;
  env:tick();
  equal(lights(env).rgb(8), colour(GREEN, 2), "playing: full");
  equal(lights(env).anim(8), PULSE, "playing: pulses");
  env:clearSent(); env:tick();
  equal(#env.sent, 0, "nothing changed: nothing sent");
end);

test("MPC colours map to the nearest JAM hue", function()
  local env = start();
  local cases = { { 0xFFFF0000, RED }, { 0xFF00FF00, GREEN }, { 0xFF0000FF, 11 }, { 0xFF808080, WHITE },
                  { 0xFF00FFE0, CYAN }, { 0xFFFF8000, 3 } };
  for i, case in ipairs(cases) do
    local clip = env.aperture.clipProperties[i - 1][0];
    clip.Colour.value = case[1];
    clip.State.value = READY;
  end
  env:tick();
  for i, case in ipairs(cases) do
    equal(lights(env).rgb(8 + i - 1), colour(case[2], 1), string.format("%08X", case[1]));
  end
end);

test("pads launch clips; SELECT selects only; DUPLICATE copies pad to pad; CLEAR deletes", function()
  local env = start();
  hit(env, pad(2, 1));
  check(called(env, "aperture.SelectClip 2 1") and called(env, "aperture.TriggerClip 2 1"), "launch: " .. table.concat(env.calls, "; "));
  env.calls = {};
  hold(env, CC.SELECT); hit(env, pad(3, 1)); let(env, CC.SELECT);
  check(called(env, "aperture.SelectClip 3 1") and not called(env, "aperture.TriggerClip 3 1"), "SELECT");
  env:press(CC.RIGHT);                                   -- the window moves: global coordinates
  hold(env, CC.DUPLICATE); hit(env, pad(0, 0)); hit(env, pad(1, 1)); let(env, CC.DUPLICATE);
  check(called(env, "CopyClip 1 0 2 1"), "DUPLICATE: " .. table.concat(env.calls, "; "));
  hold(env, CC.CLEAR); hit(env, pad(4, 2)); let(env, CC.CLEAR);
  check(called(env, "DeleteClip 5 2"), "CLEAR");
  noFailures(env);
end);

test("scene buttons launch rows; Shift + scene 8 stops everything", function()
  local env = start();
  env:note(SCENE + 2, 127, 1);
  check(called(env, "aperture.TriggerRow 2"), "row 3");
  hold(env, CC.SHIFT); env:note(SCENE + 7, 127, 1); let(env, CC.SHIFT);
  check(called(env, "StopAllClips"), "stop all");
  hold(env, CC.SHIFT); env:press(CC.DOWN); env:note(SCENE + 1, 127, 1); let(env, CC.SHIFT);
  check(called(env, "SelectRow 9"), "Shift + scene: select the row (global)");
  noFailures(env);
end);

test("group buttons select tracks, and mute or solo them with MUTE / SOLO held", function()
  local env = start();
  env:note(GROUP + 3, 127, 1);
  check(called(env, "aperture.SelectTrack 3"), "select");
  hold(env, CC.MUTE); env:note(GROUP + 1, 127, 1); let(env, CC.MUTE);
  equal(env.tracks[1].Mute.value, true, "muted");
  hold(env, CC.SOLO); env:note(GROUP + 2, 127, 1); let(env, CC.SOLO);
  equal(env.tracks[2].Solo.value, true, "soloed");
  env:tick();
  equal(lights(env).rgb(72), colour(RED, 3), "current track: brightest");
  equal(lights(env).rgb(73), colour(RED, 0), "muted track: dim");
  equal(lights(env).rgb(74), colour(RED, 2), "others: their colour");
end);

test("LEVEL strips set volume (squared), the bar follows, a second finger is fine", function()
  local env = start();
  local t = env.tracks[0];
  env:tick();
  equal(lights(env).strip(0, 7), colour(RED, 2), "0.5 volume: 8 of 11 lit");
  equal(lights(env).strip(0, 8), colour(RED, 0), "... the rest dim");
  env:cc(TOUCH, 127); env:cc(STRIP, 127);
  near(t.Volume.value, 1, "top");
  env:cc(STRIP, 64);
  near(t.Volume.value, (64 / 127) ^ 2, "jumps to the finger");
  env:cc(TOUCH2, 127);
  env:cc(STRIP, 64); env:cc(STRIP, 127);
  near(t.Volume.value, (64 / 127 + 63 / 127 / 8) ^ 2, "fine: an eighth as far");
  env:cc(TOUCH2, 0); env:cc(TOUCH, 0);
  env:tick();
  equal(lights(env).strip(0, 10), colour(RED, 0), "the bar follows");
  noFailures(env);
end);

test("stripTakeover = relative: the value moves as far as the finger does", function()
  local env = start({ settings = "stripTakeover = relative" });
  check(logged(env, "settings: strips relative"), "reported");
  local t = env.tracks[1];
  t.Volume.value = 0.25;                                  -- position 0.5
  env:cc(TOUCH + 1, 127); env:cc(STRIP + 1, 10); env:cc(STRIP + 1, 30);
  near(t.Volume.value, (0.5 + 20 / 127) ^ 2, "relative");
end);

test("Shift + LEVEL pans; AUX steps through the sends", function()
  local env = start();
  hold(env, CC.SHIFT); env:press(CC.LEVEL); let(env, CC.SHIFT);
  env:cc(TOUCH, 127); env:cc(STRIP, 0); env:cc(TOUCH, 0);
  near(env.tracks[0].Pan.value, 0, "pan");
  env:press(CC.AUX);
  env:cc(STRIP + 1, 127);
  near(env.tracks[1].Send1.value, 1, "send 1");
  env:press(CC.AUX);
  env:cc(STRIP + 2, 127);
  near(env.tracks[2].Send2.value, 1, "send 2");
  check(logged(env, "strips: send 2"), "logged");
end);

test("CONTROL gives the strips to the Q-Links, which the helper's bars follow", function()
  local env = start();
  env.qlinkValues[0] = 0.5;
  env:clearSent();
  env:press(CC.CONTROL);
  equal(env.routes["cc:0:" .. STRIP].target, "qlink", "strip 1");
  equal(env.routes["cc:0:" .. STRIP].qlink, 0, "Q-Link 1");
  local follow = last(env, CMD.FOLLOW);
  equal(#follow, 32, "follow: 4 bytes a strip");
  equal(follow:byte(1), 1, "a bar");
  equal(follow:byte(2), colour(CYAN, 2), "cyan");
  equal(follow:byte(3), 1, "level known");
  equal(follow:byte(4), 64, "level");
  env:press(CC.PAGERIGHT);
  equal(env.routes["cc:0:" .. (STRIP + 7)].qlink, 15, "Q-Links 9-16");
  env:press(CC.LEVEL);
  equal(env.routes["cc:0:" .. STRIP].target, "script", "back to the script");
  equal(last(env, CMD.FOLLOW):byte(1), 0, "no bars");
  noFailures(env);
end);

test("PERFORM: strip 1 is the MPC's touch strip", function()
  local env = start();
  env:press(CC.PERFORM);
  env:cc(TOUCH, 127);
  equal(env.touchStrip, false, "held");
  env:cc(STRIP, 127);
  near(env.touchStrip, 1, "moved");
  env:cc(STRIP, 0);
  near(env.touchStrip, 0, "moved");
  env:cc(TOUCH, 0);
  equal(env.touchStrip, nil, "released");
  noFailures(env);
end);

test("NOTES: each strip strums the chord of a scale degree; scene buttons change the scale", function()
  local env = start();
  env:press(CC.NOTES);
  local strum = last(env, CMD.STRUM);
  equal(#strum, 4 + 48, "strum: on, channel, velocity, colour, 8 x 6 notes");
  equal(strum:byte(1), 1, "on");
  equal(strum:byte(3), 100, "velocity");
  local function chord(data, s) return { data:byte(5 + s * 6, 10 + s * 6) }; end
  equal(table.concat(chord(strum, 0), " "), "36 40 43 48 52 55", "I");
  equal(table.concat(chord(strum, 1), " "), "38 41 45 50 53 57", "ii");
  env:note(SCENE + 1, 127, 1);                             -- minor
  equal(table.concat(chord(last(env, CMD.STRUM), 0), " "), "36 39 43 48 51 55", "i (minor)");
  env:press(CC.UP);
  equal(chord(last(env, CMD.STRUM), 0)[1], 48, "an octave up");
  env:press(CC.NOTES);
  equal(last(env, CMD.STRUM), "\0", "off");
end);

test("PAD MODE: the MPC's pads bottom left, velocity top right, banks top left", function()
  local env = start();
  env:press(CC.PADMODE);
  equal(env.routes["note:0:" .. pad(0, 7)].target, "pad", "bottom left");
  equal(env.routes["note:0:" .. pad(0, 7)].pad, 0, "is pad 1");
  equal(env.routes["note:0:" .. pad(3, 4)].pad, 15, "pad 16");
  hit(env, pad(7, 0));
  equal(last(env, CMD.VELOCITY), "\127", "the loudest");
  hit(env, pad(4, 3));
  equal(last(env, CMD.VELOCITY), "\8", "the softest");
  hit(env, pad(1, 2));
  equal(env.mpc.controlSurface.pads.CurrentBank.value, 5, "bank F");
  env:press(CC.PADMODE);
  equal(env.routes["note:0:" .. pad(0, 7)].target, "script", "clips again");
  noFailures(env);
end);

test("Shift + PAD MODE: keys in a scale, played by the helper", function()
  local env = start();
  hold(env, CC.SHIFT); env:press(CC.PADMODE); let(env, CC.SHIFT);
  local keys = last(env, CMD.KEYS);
  equal(#keys, 66, "keys: on, channel, 64 notes");
  equal(keys:byte(1), 1, "on");
  local function note(col, row) return keys:byte(3 + row * 8 + col); end
  equal(note(0, 7), 36, "bottom left: C");
  equal(note(1, 7), 38, "then D");
  equal(note(0, 6), 41, "a row up: a fourth");
  env:press(CC.UP);
  keys = last(env, CMD.KEYS);
  equal(note(0, 7), 48, "an octave up");
  env:press(CC.RIGHT);
  keys = last(env, CMD.KEYS);
  equal(note(0, 7), 49, "root C#");
  env:tick();
  equal(lights(env).rgb(8 + 56), colour(WHITE, 2), "the root lit");
  hold(env, CC.SHIFT); env:press(CC.PADMODE); let(env, CC.SHIFT);
  equal(last(env, CMD.KEYS), "\0", "off");
end);

test("LOCK: Shift + pad keeps the mix; a tap brings it back, at once or over the time chosen", function()
  local env = start();
  local t = env.tracks[0];
  t.Volume.value = 0.25;
  env:press(CC.LOCK);
  hold(env, CC.SHIFT); hit(env, pad(0, 0)); let(env, CC.SHIFT);
  local save = last(env, CMD.SAVE);
  equal(#save, 1 + 8 * 15, "a slot and eight tracks");
  equal(save:byte(1), 0, "slot");
  equal(save:byte(4) * 128 + save:byte(5), 8192, "track 1 volume (position 0.5, 14 bits)");
  t.Volume.value = 1;
  hit(env, pad(0, 0));
  near(t.Volume.value, 0.25, "at once");

  t.Volume.value = 1;
  env:note(SCENE + 2, 127, 1);                             -- 4 beats: 2 s at 120 BPM
  hit(env, pad(0, 0));
  for _ = 1, 50 do env:tick(); end
  near(t.Volume.value, 0.75 ^ 2, "half way");
  for _ = 1, 50 do env:tick(); end
  near(t.Volume.value, 0.25, "there");
  noFailures(env);
end);

test("LOCK: the scene buttons choose the morph time even with the strips in NOTES", function()
  local env = start();
  local t = env.tracks[0];
  t.Volume.value = 0.25;
  env:press(CC.NOTES);
  env:press(CC.LOCK);
  hold(env, CC.SHIFT); hit(env, pad(0, 0)); let(env, CC.SHIFT);
  t.Volume.value = 1;
  env:note(SCENE + 2, 127, 1);                             -- 4 beats, not the Phrygian scale
  env:tick();
  equal(lights(env).rgb(2), colour(5, 3), "scene 3 lit yellow: the morph time chosen");
  hit(env, pad(0, 0));
  env:tick();
  check(t.Volume.value > 0.5, "a morph, not at once");
  for _ = 1, 100 do env:tick(); end
  near(t.Volume.value, 0.25, "there");
  noFailures(env);
end);

test("LOCK: hold a pad and slide strip 1 to morph by hand", function()
  local env = start();
  local t = env.tracks[0];
  t.Volume.value = 0;
  env:press(CC.LOCK);
  hold(env, CC.SHIFT); hit(env, pad(1, 0)); let(env, CC.SHIFT);
  t.Volume.value = 1;
  env:note(pad(1, 0), 127, 0);
  env:cc(TOUCH, 127); env:cc(STRIP, 127); env:cc(STRIP, 0);
  near(t.Volume.value, 1, "at the bottom: the mix as it was");
  near(env.tracks[1].Volume.value, 0.5, "other tracks the same both ways");
  env:cc(STRIP, 127);
  near(t.Volume.value, 0, "at the top: the snapshot");
  env:cc(TOUCH, 0);
  env:note(pad(1, 0), 0, 0);
  near(t.Volume.value, 0, "letting go doesn't recall it again");
  noFailures(env);
end);

test("LOCK: snapshots.txt is read at OnLoad; CLEAR + pad forgets one", function()
  local env = start({ snapshots = "return { [5] = { { track = 0, volume = 0.25, pan = 0.5, sends = { 0, 0, 0, 0 }, mute = false, solo = true } } }" });
  check(logged(env, "LOCK: 1 snapshot(s)"), "loaded");
  env:press(CC.LOCK);
  env:tick();
  equal(lights(env).rgb(8 + 5), colour(WHITE, 1), "pad 6 has one");
  equal(lights(env).rgb(8 + 4), 0, "pad 5 has none");
  hit(env, pad(5, 0));
  near(env.tracks[0].Volume.value, 0.0625, "volume");
  equal(env.tracks[0].Solo.value, true, "solo");
  hold(env, CC.CLEAR); hit(env, pad(5, 0)); let(env, CC.CLEAR);
  equal(last(env, CMD.FORGET), "\5", "forgotten");
end);

test("encoder: the data dial; TEMPO + encoder sets the tempo, TEMPO alone taps it", function()
  local env = start();
  env:cc(ENCODER, 1);
  env:cc(ENCODER, 127);
  check(called(env, "dataDial.Twist 1") and called(env, "dataDial.Twist -1"), "the dial");
  hold(env, CC.TEMPO); env:cc(ENCODER, 2); let(env, CC.TEMPO);
  equal(env.mpc.project.BPM.value, 122, "tempo");
  check(not called(env, "tapTempo.Press"), "no tap after a turn");
  equal(last(env, CMD.TEMPO), "\0\95\40", "the helper hears the tempo (12200)");
  env:press(CC.TEMPO);
  check(called(env, "tapTempo.Press"), "tap");
  hold(env, CC.SWING); env:cc(ENCODER, 5); let(env, CC.SWING);
  equal(env.swing, 55, "swing");
  env:press(CC.ENCPUSH);
  check(called(env, "dataDial.Press"), "push");
end);

test("transport, and the meters show the beat while playing", function()
  local env = start();
  env:press(CC.PLAY);
  check(called(env, "TogglePlay"), "play");
  env:tick();
  equal(lights(env).mono(MONO_PLAY), 127, "PLAY lit");
  equal(last(env, CMD.METER), "\2\1", "beat 1, bar 1");
  for _ = 1, 25 do env:tick(); end                          -- 0.5 s: beat 2
  equal(last(env, CMD.METER), "\4\1", "beat 2");
  env:press(CC.PLAY);
  hold(env, CC.SHIFT); env:press(CC.PLAY); env:press(CC.REC); let(env, CC.SHIFT);
  check(called(env, "TogglePlayStart") and called(env, "Overdub"), "Shift + PLAY / REC");
  env:press(CC.REC);
  check(called(env, "Record"), "REC");
end);

test("arrows move the window, Shift by 8; on the Browser they are its cursor", function()
  local env = start();
  env:press(CC.RIGHT);
  equal(env.aperture.OriginX.value, 1, "right");
  hold(env, CC.SHIFT); env:press(CC.DOWN); let(env, CC.SHIFT);
  equal(env.aperture.OriginY.value, 8, "down 8");
  env:press(CC.BROWSE);
  equal(env.mpc.engineMode.CurrentMode.value, "Browser", "Browser");
  env:press(CC.UP);
  check(called(env, "cursorUp.Press"), "cursor");
  equal(env.aperture.OriginY.value, 8, "the window stays");
  env:press(CC.BROWSE);
  equal(env.mpc.engineMode.CurrentMode.value, "Main Mode", "back");
  env:press(CC.SONG);
  equal(env.mpc.engineMode.CurrentMode.value, "Clip Matrix", "SONG");
  noFailures(env);
end);

test("NOTE REPEAT holds the MPC's, AUTO steps the automation, GRID quantises", function()
  local env = start();
  hold(env, CC.NOTEREPEAT);
  equal(env.heldButtons.noteRepeat, true, "held");
  let(env, CC.NOTEREPEAT);
  equal(env.heldButtons.noteRepeat, nil, "released");
  env:press(CC.AUTO);
  equal(env.mpc.project.GlobalAutomationFilterType.value, "Read", "automation");
  env:press(CC.GRID);
  equal(env.mpc.sequencer.quantiser.Enabled.value, true, "quantise");
  noFailures(env);
end);

test("MACRO: the current track's mix, the master and the swing", function()
  local env = start();
  env.mpc.tracks.currentTrack.Index.value = 2;
  env:press(CC.MACRO);
  env:cc(STRIP, 127);
  near(env.tracks[2].Volume.value, 1, "current track volume");
  env:cc(STRIP + 6, 0);
  near(env.mpc.tracks.masterTracks[0].Volume.value, 0, "master");
  env:cc(STRIP + 7, 127);
  equal(env.swing, 75, "swing");
  noFailures(env);
end);

suite.finish();
