-- APC Key 25 mk2: loads the real apcKey25mk2.lua against the stubbed MPC
-- (tests/lib/mpc_stub.lua) and plays the APC's part on its Control port.
-- Run from anywhere: lua tests/apc-key-25-mk2/apcKey25mk2_test.lua   (or tests/run.sh apc-key-25-mk2)
local root = (arg and arg[0] or ""):match("^(.*)/tests/") or ".";
local stub = dofile(root .. "/tests/lib/mpc_stub.lua");
local suite = stub.suite();
local test, check, equal = suite.test, suite.check, suite.equal;

local SCRIPT = root .. "/controllers/apc-key-25-mk2/apcKey25mk2.lua";

-- The APC's numbers (Akai's communication protocol; the pad grid is 8 x 5, note 0 bottom left).
local PAD = { PLAY = 32, REC = 33, SPARE1 = 34, SPARE2 = 35, MENU = 36, MAIN = 37, UNDO = 38, COPY = 39 };
local BUTTON = { UP = 64, DOWN = 65, LEFT = 66, RIGHT = 67, VOLUME = 68, PAN = 69, SEND = 70, DEVICE = 71,
                 STOPALL = 81, CLIPSTOP = 82, SOLO = 83, MUTE = 84, RECARM = 85, SELECT = 86,
                 PLAY = 91, REC = 93, SHIFT = 98 };
local KNOB_CC = { 48, 49, 50, 51, 52, 53, 54, 55 };
local QLINKS = { 12, 8, 4, 0, 13, 9, 5, 1 };

local function start(options)
  local env = stub.new(options);
  local apc = env:load(SCRIPT, "apcKey25mk2");
  apc.OnLoad();
  return env, apc;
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
-- Press and release one of the APC's pads or buttons.
local function tap(env, note)
  local target = env:note(note, 127);
  env:note(note, 0);
  return target;
end

test("loads like the MPC loads it: no io, no os, no globals", function()
  local env = stub.new();
  local apc = env:load(SCRIPT, "apcKey25mk2");
  equal(#env.globals, 0, "globals the script made: " .. table.concat(env.globals, ", "));
  check(logged(env, "script file loaded"), "it says it was loaded");
  check(type(apc.OnLoad) == "function", "OnLoad");
  check(type(apc.HandleTimer) == "function", "HandleTimer");
  apc.OnLoad();
  noFailures(env);
end);

test("the pads play the MPC's pad banks A and B", function()
  local env = start();
  -- Row 0 is the bottom row on both, and the MPC's virtual pad 0 is A01.
  for row = 0, 3 do
    for col = 0, 3 do
      local left, right = row * 8 + col, row * 8 + col + 4;
      local target, route = env:note(left, 100);
      equal(target, "virtualPad", "left pad " .. left .. " plays a pad");
      equal(route.pad, row * 4 + col, "left pad " .. left .. " is bank A");
      local target2, route2 = env:note(right, 100);
      equal(target2, "virtualPad", "right pad " .. right .. " plays a pad");
      equal(route2.pad, 16 + row * 4 + col, "right pad " .. right .. " is bank B");
    end
  end
  equal(env:countRoutes("virtualPad"), 32, "32 pads mapped");
  noFailures(env);
end);

test("the pads light in the MPC pad's colour, and follow it", function()
  local env = start();
  local virtual = env.mpc.controlSurface.pads.virtual;
  -- The MPC gives a colour as 0xAARRGGBB. Pad A01 red, A02 green, A03 blue, A04 black.
  local colours = { [0] = 0xFFFF0000, [1] = 0xFF00FF00, [2] = 0xFF0000FF, [3] = 0xFF000000 };
  for pad, value in pairs(colours) do virtual[pad].Colour.value = value; end
  local function lit(note) local channel, value = env:lastSent("note", note); return channel, value; end
  local ch, v = lit(0); equal(ch, 6, "A01 bright"); equal(v, 5, "A01 red");
  ch, v = lit(1); equal(v, 21, "A02 green");
  ch, v = lit(2); equal(v, 45, "A03 blue");
  ch, v = lit(3); equal(ch, 0, "A04 dim"); equal(v, 3, "A04 white: no colour");
  -- A change on the MPC reaches the APC without waiting for the timer.
  env:clearSent();
  virtual[0].Colour.value = 0xFF00FF00;
  ch, v = lit(0); equal(v, 21, "A01 turned green on the MPC");
  noFailures(env);
end);

test("the top row holds the MPC's own buttons", function()
  local env = start();
  for note, id in pairs({ [PAD.MENU] = "menu", [PAD.MAIN] = "main", [PAD.UNDO] = "undo", [PAD.COPY] = "copy" }) do
    equal(env:note(note, 127), "script", id .. " pad reaches the script");
    equal(env.heldButtons[id], true, id .. " is held while the pad is");
    env:note(note, 0);
    equal(env.heldButtons[id], nil, id .. " is let go");
  end
  noFailures(env);
end);

test("transport: play, play from the start, record, overdub and stop", function()
  local env, apc = start();
  equal(tap(env, BUTTON.PLAY), "script", "Play reaches the script");
  check(called(env, "TogglePlay"), "Play plays");
  equal(env.mpc.sequencer.Playing.value, true, "the MPC is playing");
  -- Shift + Play starts from the top.
  env:note(BUTTON.SHIFT, 127);
  equal(env.heldButtons.shift, true, "Shift holds the MPC's Shift");
  tap(env, BUTTON.PLAY);
  check(called(env, "TogglePlayStart"), "Shift + Play plays from the start");
  env:note(BUTTON.SHIFT, 0);
  equal(env.heldButtons.shift, nil, "Shift is let go");
  tap(env, BUTTON.REC);
  check(called(env, "Record"), "Rec records");
  tap(env, BUTTON.RECARM);
  check(called(env, "Overdub"), "Rec Arm overdubs");
  tap(env, BUTTON.STOPALL);
  check(called(env, "Stop"), "Stop All Clips stops");
  -- The two indicator pads do the same as the keys beside them.
  env.mpc.sequencer.Playing.value = false;
  tap(env, PAD.PLAY);
  equal(env.mpc.sequencer.Playing.value, true, "the Play pad plays too");
  apc.OnUnload();
  noFailures(env);
end);

test("the Play and Rec pads light with the MPC", function()
  local env, apc = start();
  env.mpc.sequencer.Playing.value = true;
  local ch, v = env:lastSent("note", PAD.PLAY);
  equal(ch, 6, "Play bright while playing"); equal(v, 21, "Play green");
  env.mpc.sequencer.Playing.value = false;
  ch = env:lastSent("note", PAD.PLAY);
  equal(ch, 0, "Play dim while stopped");
  env.mpc.sequencer.OverdubState.value = 1;
  ch, v = env:lastSent("note", PAD.REC);
  equal(ch, 6, "Rec bright while overdubbing"); equal(v, 5, "Rec red");
  apc.OnUnload();
  noFailures(env);
end);

test("undo, redo, tap tempo and the metronome", function()
  local env = start();
  tap(env, BUTTON.UP);
  check(called(env, "Undo"), "Up undoes");
  tap(env, BUTTON.DOWN);
  check(called(env, "Redo"), "Down redoes");
  tap(env, BUTTON.LEFT);
  check(called(env, "tapTempo.Press"), "Left taps the tempo");
  equal(env.mpc.sequencer.MetronomeEnabled.value, false, "the metronome starts off");
  tap(env, BUTTON.RIGHT);
  equal(env.mpc.sequencer.MetronomeEnabled.value, true, "Right turns the metronome on");
  tap(env, BUTTON.RIGHT);
  equal(env.mpc.sequencer.MetronomeEnabled.value, false, "and off again");
  noFailures(env);
end);

test("the screen buttons ask for the MPC's screens, and blink while they show", function()
  local env, apc = start();
  local screens = { [BUTTON.VOLUME] = "Track Mixer", [BUTTON.PAN] = "Pad Mixer",
                    [BUTTON.SEND] = "Track View", [BUTTON.DEVICE] = "Track Edit",
                    [BUTTON.CLIPSTOP] = "Next Sequence", [BUTTON.SOLO] = "Pad Mute",
                    [BUTTON.MUTE] = "Track Mute", [BUTTON.SELECT] = "Main Mode" };
  for note, screen in pairs(screens) do
    tap(env, note);
    equal(env.mpc.engineMode.CurrentMode.value, screen, "button " .. note .. " opens " .. screen);
    apc.HandleTimer();
    local _, value = env:lastSent("note", note);
    -- Select is the way back to Main Mode, and is not marked as a screen of its own.
    equal(value, note == BUTTON.SELECT and 1 or 2, "button " .. note .. " shows whether it is current");
  end
  apc.OnUnload();
  noFailures(env);
end);

test("the knobs are the Q-Links, as absolute pots", function()
  local env = start();
  for i, cc in ipairs(KNOB_CC) do
    local route = env.routes["cc:0:" .. cc];
    check(route ~= nil, "knob " .. i .. " (CC " .. cc .. ") is mapped");
    equal(route.target, "qlink", "knob " .. i .. " drives a Q-Link");
    equal(route.qlink, QLINKS[i], "knob " .. i .. " drives Q-Link index " .. QLINKS[i]);
  end
  check(logged(env, "(absolute)"), "it says the knobs are absolute");
  noFailures(env);
end);

test("settings.txt: other CCs, other Q-Links, a relative knob and a refresh rate", function()
  local env, apc = start({ settings = [[
    channel = 2
    knobs = { 20, 21 }
    qlinks = { 3, 7 }
    knobMode = relative
    refreshMs = 250
  ]] });
  equal(env.timerMs, 250, "the lights refresh every 250 ms");
  equal(env.routes["cc:1:20"].qlink, 3, "knob 1 on channel 2 drives Q-Link 3");
  equal(env.routes["cc:1:21"].qlink, 7, "knob 2 drives Q-Link 7");
  equal(env.routes["cc:0:48"], nil, "the default CCs are not mapped");
  equal(env:note(0, 100, 1), "virtualPad", "the pads moved to channel 2 as well");
  check(logged(env, "(relative)"), "it says the knobs are relative");
  apc.OnUnload();
  equal(env:countRoutes(), 0, "a relative knob is unmapped again");
  noFailures(env);
end);

test("settings.txt: nonsense is ignored and said out loud", function()
  local env = start({ settings = [[
    channel = 99
    qlinks = { 1, 99 }
    knobMode = sideways
    refreshMs = 10
  ]] });
  equal(env.routes["cc:0:48"].qlink, 12, "a bad channel and bad Q-Links leave the defaults");
  equal(env.timerMs, 500, "a bad refresh rate leaves the default");
  for _, name in ipairs({ "channel", "qlinks", "knobMode", "refreshMs" }) do
    check(logged(env, "ignored " .. name), "it says it ignored " .. name);
  end
  noFailures(env);
end);

test("unplugged: nothing stays mapped, lit or held", function()
  local env, apc = start();
  env:note(PAD.MENU, 127);
  env:note(BUTTON.SHIFT, 127);
  equal(env.heldButtons.menu, true, "the Menu pad is held");
  env:clearSent();
  apc.OnUnload();
  equal(env:countRoutes(), 0, "nothing left routed");
  equal(next(env.heldButtons), nil, "no MPC button left held");
  equal(env.timerMs, nil, "the timer is stopped");
  local _, value = env:lastSent("note", 0);
  equal(value, 0, "the pads are dark");
  _, value = env:lastSent("note", BUTTON.VOLUME);
  equal(value, 0, "the round buttons are dark");
  -- Plugged in again, it comes back.
  apc.OnLoad();
  equal(env:note(0, 100), "virtualPad", "the pads play again");
  equal(env.timerMs, 500, "the timer runs again");
  noFailures(env);
end);

test("an MPC without the calls it wants: it says so and carries on", function()
  local env = stub.new({ without = { "commandManager", "engineMode.RequestModeChange" } });
  local apc = env:load(SCRIPT, "apcKey25mk2");
  apc.OnLoad();
  tap(env, BUTTON.UP);
  tap(env, BUTTON.VOLUME);
  apc.HandleTimer();
  check(#env:failures() > 0, "it logged what is missing");
  check(logged(env, "commandManager.Undo failed"), "Undo is named");
  -- The pads and the transport still work.
  equal(env:note(0, 100), "virtualPad", "the pads still play");
  tap(env, BUTTON.PLAY);
  equal(env.mpc.sequencer.Playing.value, true, "it still plays");
end);

suite.finish();
