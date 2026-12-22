-- mpc_stub.lua: a stand-in for the MPC's device-script environment, so a controller script can
-- be loaded and exercised on a computer.
--
--   local stub = dofile(root .. "/tests/lib/mpc_stub.lua");
--   local env = stub.new();                       -- a fresh fake MPC
--   local device = env:load(path, "push2");       -- runs the script; returns its device table
--   device.OnLoad(); env:tick();                  -- plug in; let the script's timer fire
--   env:cc(85, 127);                              -- the device sends CC 85 value 127
--   env.sent                                      -- every MIDI message the script sent
--
-- It models what the scripts rely on: MIDI out, input routing (one target per note or CC), the
-- property objects (listen / stopListening / .value), the clip-matrix aperture, tracks, the
-- sequencer, the timer. Anything a script asks for that the stub doesn't have raises an error
-- naming it, so a typo or an untested API call fails the test instead of passing silently.
-- The names and shapes follow what MPC OS 3.10.1.12 exposes (docs/mpc-controller-scripts.md).
local M = {};

-- A table that raises on a missing member instead of returning nil.
local function strict(name, t)
  return setmetatable(t, { __index = function(_, k)
    error(name .. "." .. tostring(k) .. " does not exist in the stub", 2);
  end });
end

-- An MPC property: p.value reads, p.value = x writes and tells the listeners,
-- p:listen(fn, key), p:stopListening(key). env.listenerCount counts live listeners.
local function newProperty(env, name, initial)
  local value, listeners = initial, {};
  local p = {};
  local methods = {
    listen = function(self, fn, key)
      assert(self == p, name .. ":listen called with '.' instead of ':'");
      assert(type(fn) == "function" and key ~= nil, name .. ":listen needs a function and a key");
      if not listeners[key] then env.listenerCount = env.listenerCount + 1; end
      listeners[key] = fn;
    end,
    stopListening = function(self, key)
      assert(self == p, name .. ":stopListening called with '.' instead of ':'");
      if listeners[key] then env.listenerCount = env.listenerCount - 1; end
      listeners[key] = nil;
    end,
  };
  return setmetatable(p, {
    __index = function(_, k)
      if k == "value" then return value; end
      if methods[k] then return methods[k]; end
      error(name .. "." .. tostring(k) .. " does not exist in the stub", 2);
    end,
    __newindex = function(_, k, v)
      if k ~= "value" then error(name .. "." .. tostring(k) .. " can't be set", 2); end
      local changed = value ~= v;
      value = v;
      if changed then
        local snapshot = {};
        for _, fn in pairs(listeners) do snapshot[#snapshot + 1] = fn; end
        for _, fn in ipairs(snapshot) do fn(v); end
      end
    end,
  });
end

local function newTrack(env, name, colour, kind)
  local t = {};
  local function prop(key, initial) t[key] = newProperty(env, name .. "." .. key, initial); end
  prop("Volume", 0.5); prop("Pan", 0.5);
  prop("Send1", 0); prop("Send2", 0); prop("Send3", 0); prop("Send4", 0);
  prop("Mute", false); prop("Solo", false); prop("RecArm", false);
  prop("Colour", colour or 0xFFFF0000); prop("Name", name); prop("Type", kind or "Plugin");
  t.SetMute = function(on) t.Mute.value = on; end
  t.SetSolo = function(on) t.Solo.value = on; end
  t.SetRecArm = function(on) t.RecArm.value = on; end
  return strict(name, t);
end

-- stub.new{ tracks = 8, clipWorkflow = true, matrixColumns = 16, matrixRows = 16 }
-- Also: modes = { "Main Mode", ... } are the screen names engineMode.RequestModeChange takes;
-- controls = { "Tap Tempo", ... } are the control names the MPC knows (IsControlMapped is true
-- for one of them once a CC is mapped to it); without = { "engineMode", "clipMatrix.CreateClip" }
-- leaves those members of `mpc` out, as an MPC OS that doesn't offer them would.
function M.new(options)
  options = options or {};
  local env = {
    sent = {},            -- { kind = "note"|"noteoff"|"cc"|"sysex", channel, number, value, port, bytes }
    calls = {},           -- names (with arguments) of the MPC functions the script called
    routes = {},          -- "note:<ch>:<n>" / "cc:<ch>:<n>" -> { target = "script"|"pad"|"qlink"|"control", ... }
    routeErrors = {},     -- double mappings and removals of mappings that weren't there
    logs = {},            -- what the script printed
    globals = {},         -- globals the script created (there should be none)
    listenerCount = 0,
    timerMs = nil,        -- the running timer's interval, or nil
    now = 1000,
    handleSysex = false,
  };
  local function called(name, ...)
    local parts = { name };
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))); end
    env.calls[#env.calls + 1] = table.concat(parts, " ");
  end
  local function prop(name, initial) return newProperty(env, name, initial); end

  ---------------------------------------------------------------- routing
  local function addRoute(kind, target, extra)
    return function(channel, number, ...)
      local key = kind .. ":" .. channel .. ":" .. number;
      if env.routes[key] then
        env.routeErrors[#env.routeErrors + 1] = key .. " mapped to " .. target .. " while on " .. env.routes[key].target;
      end
      local route = { target = target };
      if extra then route[extra] = (...); end
      if target == "padZone" then route.zone = select(2, ...); end
      env.routes[key] = route;
    end
  end
  local function removeRoute(kind, target)
    return function(channel, number)
      local key = kind .. ":" .. channel .. ":" .. number;
      if env.routes[key] and env.routes[key].target == target then env.routes[key] = nil; end
      -- Removing a mapping that isn't there is harmless on the MPC, and scripts rely on it.
    end
  end

  ---------------------------------------------------------------- the device table
  local originX, originY = 0, 0;
  local matrixColumns, matrixRows = options.matrixColumns or 16, options.matrixRows or 16;
  local aperture = { OriginX = prop("OriginX", 0), OriginY = prop("OriginY", 0),
                     CanMoveLeft = prop("CanMoveLeft", false), CanMoveRight = prop("CanMoveRight", false),
                     CanMoveUp = prop("CanMoveUp", false), CanMoveDown = prop("CanMoveDown", false),
                     ActiveMatrix = prop("ActiveMatrix", "Normal"),
                     clipProperties = {}, sceneProperties = {}, trackProperties = {} };
  for col = 0, 15 do
    aperture.clipProperties[col] = {};
    for row = 0, 15 do
      local name = "clip[" .. col .. "][" .. row .. "]";
      aperture.clipProperties[col][row] = strict(name, {
        State = prop(name .. ".State", 1), Colour = prop(name .. ".Colour", 0),
        Selected = prop(name .. ".Selected", false), Name = prop(name .. ".Name", "") });
    end
    aperture.trackProperties[col] = strict("trackProperties[" .. col .. "]", {
      Colour = prop("trackProperties.Colour", 0), Name = prop("trackProperties.Name", ""),
      Type = prop("trackProperties.Type", "Plugin"), Selected = prop("trackProperties.Selected", false),
      State = prop("trackProperties.State", 0) });
    aperture.sceneProperties[col] = strict("sceneProperties[" .. col .. "]", {
      State = prop("scene.State", 1), Colour = prop("scene.Colour", 0), Name = prop("scene.Name", "") });
  end
  local width, height = 8, 8;
  local function moveTo(x, y)
    originX = math.max(0, math.min(matrixColumns - width, x));
    originY = math.max(0, math.min(matrixRows - height, y));
    aperture.OriginX.value = originX;
    aperture.OriginY.value = originY;
    aperture.CanMoveLeft.value = originX > 0;
    aperture.CanMoveRight.value = originX + width < matrixColumns;
    aperture.CanMoveUp.value = originY > 0;
    aperture.CanMoveDown.value = originY + height < matrixRows;
  end
  for _, name in ipairs({ "SetFollowsTUI", "SetFollowsTUIActiveMatrix", "SetLabel", "Show", "Hide",
                          "TriggerClip", "SelectClip", "TriggerRow", "StopClipsOnTrack", "SelectTrack" }) do
    aperture[name] = function(...) called("aperture." .. name, ...); end
  end
  aperture.SetColumns = function(n) width = n; moveTo(originX, originY); end
  aperture.SetRows = function(n) height = n; moveTo(originX, originY); end
  aperture.MoveToColumn = function(x) moveTo(x, originY); end
  aperture.MoveToRow = function(y) moveTo(originX, y); end
  aperture.MoveLeft = function(n) moveTo(originX - n, originY); end
  aperture.MoveRight = function(n) moveTo(originX + n, originY); end
  aperture.MoveUp = function(n) moveTo(originX, originY - n); end
  aperture.MoveDown = function(n) moveTo(originX, originY + n); end
  -- On the MPC XL (2026-12-09) these were reported to do nothing, with no error; the same here,
  -- so a script that relies on them fails its tests.
  for _, name in ipairs({ "BankLeft", "BankRight", "BankUp", "BankDown" }) do
    aperture[name] = function() called("aperture." .. name); end
  end
  aperture.ToGlobalColumn = function(col) return col + originX; end
  aperture.ToGlobalRow = function(row) return row + originY; end
  aperture.GetGlobalRows = function() return matrixRows; end
  aperture.ToLocalColumn = function(global)
    local col = global - originX;
    if col < 0 or col >= width then return -1; end
    return col;
  end
  strict("clipMatrixAperture", aperture);

  local function send(kind)
    return function(channel, number, value, port)
      for _, v in ipairs({ channel, number, value, port }) do
        assert(math.type(v) == "integer", "midiOut." .. kind .. ": every argument must be an integer");
      end
      assert(number >= 0 and number <= 127 and value >= 0 and value <= 127 and channel >= 0 and channel <= 15,
             "midiOut." .. kind .. ": out of MIDI range");
      env.sent[#env.sent + 1] = { kind = kind, channel = channel, number = number, value = value, port = port };
    end
  end
  local device = strict("device", {
    clipMatrixAperture = aperture,
    midiOut = strict("midiOut", {
      SendMIDINoteOn = send("note"), SendMIDINoteOff = send("noteoff"), SendMIDICC = send("cc"),
      SendMIDISysex = function(bytes, port)
        assert(type(bytes) == "string" and math.type(port) == "integer", "midiOut.SendMIDISysex(bytes, port)");
        for i = 1, #bytes do assert(bytes:byte(i) < 0x80, "sysex data byte over 7F"); end
        env.sent[#env.sent + 1] = { kind = "sysex", bytes = bytes, port = port };
      end }),
    mappings = strict("mappings", {
      script = strict("mappings.script", {
        AddNoteToScript = addRoute("note", "script"), RemoveNoteToScript = removeRoute("note", "script"),
        AddCCToScript = addRoute("cc", "script"), RemoveCCToScript = removeRoute("cc", "script"),
        SetHandleSysex = function(on) env.handleSysex = on; end }),
      pads = strict("mappings.pads", {
        AddNoteToMpcPad = addRoute("note", "pad", "pad"), RemoveNoteToMpcPad = removeRoute("note", "pad"),
        AddNoteToVirtualPad = addRoute("note", "virtualPad", "pad"),
        RemoveNoteToVirtualPad = removeRoute("note", "virtualPad"),
        -- One zone of a pad: (channel, note, pad 0-15, zone 0-3).
        AddNoteToMpcPadQuadrant = addRoute("note", "padZone", "pad"),
        RemoveNoteToMpcPadQuadrant = removeRoute("note", "padZone") }),
      controlSurface = strict("mappings.controlSurface", {
        AddCCToControl = addRoute("cc", "control", "control"), RemoveCCToControl = removeRoute("cc", "control"),
        -- True for a control name the MPC knows that has a CC mapped to it; false for a name it
        -- doesn't know, mapped or not (MPC XL, 2026-12-10: "Note Repeat" and "Full Level" are
        -- not names it knows).
        IsControlMapped = function(name)
          local known = false;
          for _, control in ipairs(options.controls or { "Tap Tempo", "Sixteen Level", "Erase", "Sounds", "Browser",
                                                         "Track Mixer", "Pad Mixer", "Matrix", "Track Edit" }) do
            if control == name then known = true; end
          end
          if not known then return false; end
          for _, route in pairs(env.routes) do if route.control == name then return true; end end
          return false;
        end,
        qlinks = strict("mappings.controlSurface.qlinks", {
          AddAbsoluteCCToQLink = addRoute("cc", "qlink", "qlink"), RemoveAbsoluteCCToQLink = removeRoute("cc", "qlink"),
          AddInfiniteCCToQLink = addRoute("cc", "qlink", "qlink"), RemoveInfiniteCCToQLink = removeRoute("cc", "qlink"),
          SetQLinkFineAdjust = function(on) env.qlinkFine = on; end }) }) }),
    timer = strict("timer", {
      Start = function(ms) env.timerMs = ms; end,
      Stop = function() env.timerMs = nil; end,
      Now = function() return env.now; end }),
  });
  env.device = device;

  ---------------------------------------------------------------- the mpc table
  local tracks = { Count = prop("normalTracks.Count", options.tracks or 8) };
  for i = 0, (options.tracks or 8) - 1 do tracks[i] = newTrack(env, "track" .. i); end
  local sequencer = {
    Playing = prop("Playing", false), RecordState = prop("RecordState", 0), OverdubState = prop("OverdubState", 0),
    Loop = prop("Loop", true), MetronomeEnabled = prop("MetronomeEnabled", false),
    -- env.swing is the swing (the MPC shows 50 to 75 %); options.fixedLength = true adds a
    -- FixedLengthRecording property, which MPC OS 3.10.1 doesn't give a script.
    quantiser = strict("quantiser", { Enabled = prop("quantiser.Enabled", false),
                                      GetSwing = function() return env.swing; end,
                                      SetSwing = function(v) called("SetSwing", v); env.swing = v; end }),
    recorderProperties = strict("recorderProperties", {
      FixedLengthRecording = options.fixedLength and prop("FixedLengthRecording", false) or nil }),
  };
  env.swing = 50;
  sequencer.TogglePlay = function() called("TogglePlay"); sequencer.Playing.value = not sequencer.Playing.value; end
  sequencer.TogglePlayStart = function() called("TogglePlayStart"); sequencer.Playing.value = not sequencer.Playing.value; end
  sequencer.Stop = function() called("Stop"); sequencer.Playing.value = false; end
  sequencer.Record = function() called("Record"); sequencer.RecordState.value = 1; end
  sequencer.Overdub = function() called("Overdub"); sequencer.OverdubState.value = 1; end
  -- Where the sequencer is, in pulses (960 a beat): env.playhead. It's the sequence's position,
  -- looping from env.loopStart to env.loopEnd (GetLoopStart / GetEndOrLoop: 4 bars, as on an
  -- MPC Live III with a new project), not a clip's.
  env.playhead, env.loopStart, env.loopEnd = 0, 0, 15360;
  sequencer.PlayheadPosition = function() return env.playhead; end
  sequencer.GetLoopStart = function() return env.loopStart; end
  sequencer.GetEndOrLoop = function() return env.loopEnd; end
  -- env.countIn is the count-in before a recording (on, as an MPC has it at first). There is no
  -- property for it, as on MPC OS 3.10.1.
  env.countIn = true;
  sequencer.GetCountInEnable = function() return env.countIn; end
  sequencer.SetCountInEnable = function(on)
    assert(type(on) == "boolean", "SetCountInEnable(boolean)");
    called("SetCountInEnable", on); env.countIn = on;
  end
  local project = { BPM = prop("BPM", 120), GlobalAutomationFilterType = prop("GlobalAutomationFilterType", "Off") };
  project.AdvanceGlobalAutomationFilterType = function()
    local nextType = { Off = "Read", Read = "Write", Write = "Off" };
    project.GlobalAutomationFilterType.value = nextType[project.GlobalAutomationFilterType.value];
  end
  local pads = {};
  for i = 0, 15 do pads[i] = strict("pads[" .. i .. "]", { Colour = prop("pad.Colour", 0) }); end
  pads.CurrentBank = prop("CurrentBank", 0);
  -- The virtual pads: the pads of banks A to H counted straight through (0-127), each with its
  -- colour (docs/mpc-controller-scripts.md).
  pads.virtual = {};
  for i = 0, 127 do pads.virtual[i] = strict("pads.virtual[" .. i .. "]", { Colour = prop("virtual.Colour", 0) }); end
  -- How brightly the MPC lights a pad (1-64): env.padLight[pad], or 0.5 (a pad with a sound, at
  -- rest). env.lightAsked lists the pads a script asked about.
  env.padLight, env.lightAsked = {}, {};
  pads.LightBrightness = function(pad)
    assert(math.type(pad) == "integer" and pad >= 1 and pad <= 64, "LightBrightness(pad 1-64)");
    env.lightAsked[#env.lightAsked + 1] = pad;
    return env.padLight[pad] or 0.5;
  end
  -- The pad that was hit last (1-64, env.lastHit, from options.lastHit), and the pads a script
  -- holds down (env.padsHeld, by their number in the bank).
  env.lastHit, env.padsHeld = options.lastHit or 1, {};
  pads.LastHitPad = function() return env.lastHit; end
  pads.Press = function(pad, velocity)
    assert(math.type(pad) == "integer" and pad >= 1 and pad <= 16, "Press(pad 1-16, velocity)");
    assert(type(velocity) == "number" and velocity > 0 and velocity <= 1, "Press(pad, velocity 0-1)");
    called("pads.Press", pad, velocity);
    env.padsHeld[pad] = true;
    env.lastHit = pads.CurrentBank.value * 16 + pad;
  end
  pads.Release = function(pad)
    assert(math.type(pad) == "integer" and pad >= 1 and pad <= 16, "Release(pad 1-16)");
    called("pads.Release", pad);
    env.padsHeld[pad] = nil;
  end
  -- env.qlinkValues[i] is what qlinks[i].GetValue() answers (0..1, 0 by default).
  local qlinksMade = {};
  env.qlinkValues = {};
  for i = 0, 15 do
    qlinksMade[i] = strict("qlinks[" .. i .. "]", { TargetName = prop("qlink.TargetName", "Q" .. (i + 1)),
                                                     ValueString = prop("qlink.ValueString", "0%"),
                                                     GetValue = function() return env.qlinkValues[i] or 0; end });
  end
  -- mpc.filesystem: options.filesystem = false leaves it out; "relative" refuses absolute paths
  -- (returns false, as a failed write does).
  env.files, env.fileWrites = {}, 0;
  local filesystem = strict("mpc.filesystem", {
    Write = function(path, data, mode)
      assert(type(path) == "string" and type(data) == "string" and type(mode) == "string", "filesystem.Write(path, data, mode)");
      if options.filesystem == "relative" and path:sub(1, 1) == "/" then return false; end
      env.files[path] = data;
      env.fileWrites = env.fileWrites + 1;
      return true;
    end });
  -- The MPC's own buttons, as a script can press them: env.heldButtons[id] is true while held.
  env.heldButtons = {};
  local surface = { pads = pads, qlinks = qlinksMade };
  for _, id in ipairs({ "noteRepeat", "fullLevel", "sixteenLevel", "sounds", "erase", "main", "menu", "browser",
                        "trackMixer", "padMixer", "matrix", "grid", "programEdit", "stop", "tapTempo", "tune", "enter",
                        "stepSeqPrev",
                        "stepSeqNext" }) do
    surface[id] = strict("controlSurface." .. id, {
      Hold = function() called(id .. ".Hold"); env.heldButtons[id] = true; end,
      Release = function() called(id .. ".Release"); env.heldButtons[id] = nil; end,
      Press = function() called(id .. ".Press"); end,
      DoublePress = function() called(id .. ".DoublePress"); end });
  end
  -- The MPC's touch strip: env.touchStrip is nil while nothing holds it, else the place the
  -- script moved it to (0..1; false before the first Move).
  surface.touchStrip = strict("controlSurface.touchStrip", {
    Hold = function() called("touchStrip.Hold"); env.touchStrip = false; end,
    Move = function(x)
      assert(type(x) == "number" and x >= 0 and x <= 1, "touchStrip.Move(0..1)");
      called("touchStrip.Move", x);
      env.touchStrip = x;
    end,
    Release = function() called("touchStrip.Release"); env.touchStrip = nil; end });
  -- The MPC's 16 step buttons (MPC Live III, 2026-12-18/20): they show one bar of the selected
  -- clip, env.stepPage (0 = bar 1) of env.stepBars; stepSeqPrev / stepSeqNext turn the page and
  -- stop at the ends. Tap(i) puts a note on step i of that bar, or takes it away;
  -- LightRGBColour(i) is "{ffffff}" for an empty step and "{ff0000}" for one with a note; while
  -- the MPC plays, the step under the selected clip's playhead is "{00ff00}", note or not:
  -- env.clipAt is how far (in pulses) the clip has played since it started, or nil (MPC Live III,
  -- 2026-12-21). env.stepBarNotes[bar][i] is true where there is a note (env.stepNotes is bar
  -- 1's); env.stepReads counts the light reads.
  env.stepNotes, env.stepReads, env.stepMode = {}, 0, "Drum Seq";
  env.stepBarNotes, env.stepPage, env.stepBars = { [0] = env.stepNotes }, 0, 2;
  local function barNotes()
    local notes = env.stepBarNotes[env.stepPage];
    if not notes then notes = {}; env.stepBarNotes[env.stepPage] = notes; end
    return notes;
  end
  surface.stepSeqPrev.Press = function() called("stepSeqPrev.Press"); env.stepPage = math.max(0, env.stepPage - 1); end;
  surface.stepSeqNext.Press = function() called("stepSeqNext.Press"); env.stepPage = math.min(env.stepBars - 1, env.stepPage + 1); end;
  surface.stepSequencer = strict("controlSurface.stepSequencer", {
    GetCurrentMode = function() return env.stepMode; end,
    Tap = function(i)
      assert(math.type(i) == "integer" and i >= 1 and i <= 16, "stepSequencer.Tap(step 1-16)");
      called("stepSequencer.Tap", i);
      local notes = barNotes();
      notes[i] = not notes[i] or nil;
    end,
    LightRGBColour = function(i)
      assert(math.type(i) == "integer" and i >= 1 and i <= 16, "stepSequencer.LightRGBColour(step 1-16)");
      env.stepReads = env.stepReads + 1;
      if sequencer.Playing.value and env.clipAt then
        local p = (env.clipAt // 240) % (env.stepBars * 16);
        if p // 16 == env.stepPage and p % 16 + 1 == i then return "{00ff00}"; end
      end
      return barNotes()[i] and "{ff0000}" or "{ffffff}";
    end });
  -- The screens. RequestModeChange to a name that isn't in the list changes nothing.
  -- (The MPC gives a script no list of the names. The MPC XL took "Main Mode", "Browser",
  -- "Track Mixer" and "Track Edit" on 2026-12-10; the others are a guess from the program's text.)
  local modes = options.modes or { "Main Mode", "Grid View", "Track Mixer", "Pad Mixer", "Browser", "Clip Matrix",
                                   "Track Edit", "Sample Edit", "Step Sequencer" };
  local engineMode = { CurrentMode = prop("CurrentMode", modes[1]), CurrentPopup = prop("CurrentPopup", "No Popup") };
  engineMode.RequestModeChange = function(name)
    called("RequestModeChange", name);
    for _, mode in ipairs(modes) do
      if mode == name then engineMode.CurrentMode.value = name; end
    end
  end
  -- The Track Edit screen for a drum pad, as "Load to zone" works it (MPC Live III,
  -- 2026-12-13). It shows the pad hit last. env.edit is where it is: tab "global" or
  -- "samples", and the samples tab's page (1 the waveform, 2 Tune/Mix, 3 Velocity, 4 Random);
  -- F2 shows the samples tab, then its next page. The Q-Links are named for the page.
  --   env.padSample[pad] is the pad's layer 1 and env.layers[pad][2..4] its other layers.
  --   env.corners[pad][layer][corner] is whether a zone plays a layer (all do at first).
  --   A tap on a layer's SAMPLE field (pages 2 and 3) puts the data dial on that layer
  --   (env.focusLayer); a tap on a corner of a layer's icon (page 2) switches it.
  --   env.swallow counts taps that do nothing, as under a message on the MPC's screen.
  -- What a press, a tap or the dial changes shows a moment later: at the next env:tick().
  env.edit, env.layers, env.corners, env.swallow, env.strayTaps = { tab = "global", page = 1 }, {}, {}, 0, 0;
  env.queue = {};
  local function later(f) env.queue[#env.queue + 1] = f; end
  local function layerSample(pad, layer)
    if layer == 1 then return env.padSample[pad]; end
    return env.layers[pad] and env.layers[pad][layer] or nil;
  end
  local function setLayerSample(pad, layer, name)
    if layer == 1 then env.padSample[pad] = name; return; end
    env.layers[pad] = env.layers[pad] or {};
    env.layers[pad][layer] = name;
  end
  function env:layerOf(pad, layer) return layerSample(pad, layer); end
  function env:cornersOf(pad)
    if not self.corners[pad] then
      self.corners[pad] = {};
      for layer = 1, 4 do self.corners[pad][layer] = { true, true, true, true }; end
    end
    return self.corners[pad];
  end
  local function onTrackEdit() return engineMode.CurrentMode.value == "Track Edit" and engineMode.CurrentPopup.value == "No Popup"; end
  -- The MPC's own Browser, as Preview works it (MPC Live III, 2026-12-13). env.browser: the place
  -- it shows (place), the folder (path), the row chosen (sel: from 1, nil for none) and its ▶
  -- switch (play: while it is on, the chosen file is played each time the choice changes, and
  -- when it goes on). env.browser.heard lists every file it played, by path. What a tap, the dial
  -- or a button does shows a moment later: at the next env:tick().
  --   User place: /nvme, listed by date, newest first: "Push 2 Preview" first once the display
  --   helper has written in it (env.auditionTouched).
  env.browser = { place = "Card", path = "/media/Card/Kits", sel = nil, play = options.browserPlay or false, heard = {} };
  env.auditionFiles, env.auditionCopies, env.auditionRead = {}, {}, false;
  local function onBrowser() return engineMode.CurrentMode.value == "Browser" and engineMode.CurrentPopup.value == "No Popup"; end
  local PREVIEW_DIR = "/nvme/Push 2 Preview";
  function env:browserList(path)
    path = path or self.browser.path;
    if path == "/nvme" then
      return self.auditionTouched and { "Push 2 Preview/", "MPC Documents/" } or { "MPC Documents/", "Push 2 Preview/" };
    elseif path == PREVIEW_DIR then return self.auditionFiles;
    elseif path == "/nvme/MPC Documents" then return { "Tracks/" };
    elseif path == "/media/Card" then return { "Kits/", "Synths/", "kick.wav" };
    end
    return { "Song.wav", "Other.wav" };
  end
  local PLACE_ROOT = { User = "/nvme", Card = "/media/Card" };
  local function hear()
    local b = env.browser;
    local name = b.sel and env:browserList()[b.sel];
    if not name or name:sub(-1) == "/" then return; end
    b.heard[#b.heard + 1] = b.path .. "/" .. name;
    if b.path == PREVIEW_DIR then env.auditionRead = true; end
  end
  local function browserTap(x, y)
    if not onBrowser() then return false; end
    if x == 130 and y == 224 then                       -- the place User, in the Places tab
      later(function()
        if env.browser.place ~= "User" then env.browser.place, env.browser.path, env.browser.sel = "User", "/nvme", nil; end
      end);
    end
    return x == 89 and y == 147 or x == 130 and y == 224;
  end
  local function browserTwist(steps)
    if not onBrowser() then return false; end
    later(function()
      local b, list = env.browser, env:browserList();
      if #list == 0 then return; end
      local was = b.sel;
      b.sel = math.max(1, math.min(#list, (b.sel or 0) + steps));
      if b.play and b.sel ~= was then hear(); end
    end);
    return true;
  end
  local function browserKey(id)
    if not onBrowser() then return false; end
    later(function()
      local b = env.browser;
      if id == "cursorLeft" then
        if b.path ~= PLACE_ROOT[b.place] then b.path, b.sel = b.path:match("^(.*)/[^/]*$"), nil; end
      elseif id == "cursorRight" then
        local name = b.sel and env:browserList()[b.sel];
        if name and name:sub(-1) == "/" then b.path, b.sel = b.path .. "/" .. name:sub(1, -2), nil; end
      elseif id == "fKey2" then
        b.play = not b.play;
        if b.play then hear(); end
      end
    end);
    return true;
  end

  local QLINK_NAMES = { [2] = { "Semi Tune", "Fine Tune", "Level", "Sample Pan" }, [3] = { "Sample", "Offset", "Vel Start", "Vel End" },
                        [4] = { "Pitch Random", "Level Random", "Pan Random", "Offset Random" } };
  local qlinks = qlinksMade;
  function env:showQLinks()
    -- Outside Track Edit the Q-Links are whatever a test has made them.
    local editing = engineMode.CurrentMode.value == "Track Edit";
    if not editing and not self.qlinksEditing then return; end
    self.qlinksEditing = editing;
    for i = 0, 15 do
      local name, value = "Q" .. (i + 1), "0%";
      if editing then
        name, value = "", "";
        local layer, column = 4 - i // 4, i % 4 + 1;
        local names = self.edit.tab == "samples" and QLINK_NAMES[self.edit.page];
        if names then
          name, value = "Layer " .. layer .. " " .. names[column], "0";
          if names[column] == "Sample" then value = layerSample(self.lastHit, layer) or "None"; end
        elseif self.edit.tab == "global" and i == 12 then
          name = "Global Semi Tune";
        end
      end
      qlinks[i].TargetName.value, qlinks[i].ValueString.value = name, value;
    end
  end
  -- The current track and its plugin's presets (env.presets: the names; the MPC numbers them
  -- from 0 and, asked for a number it doesn't have, answers for the nearest it has).
  env.presets = options.presets or { "Awakening", "Melancholy Octaves", "Glass", "Low Tide", "Brass" };
  local currentTrack = { Index = prop("currentTrack.Index", 0), Name = prop("currentTrack.Name", "track0"),
                         Type = prop("currentTrack.Type", "Plugin"), Colour = prop("currentTrack.Colour", 0),
                         PluginPresetIndex = prop("currentTrack.PluginPresetIndex", 0),
                         PluginPresetName = prop("currentTrack.PluginPresetName", env.presets[1] or "") };
  local function presetAt(i) return math.max(0, math.min(#env.presets - 1, i)); end
  local function setPreset(i)
    currentTrack.PluginPresetIndex.value = presetAt(i);
    currentTrack.PluginPresetName.value = env.presets[presetAt(i) + 1] or "";
  end
  -- env.presetsLate: the MPC has no names yet for a plugin track just made (empty), until a
  -- test sets env.presetsHidden back to false.
  currentTrack.GetPluginPresetNamePreview = function(i)
    if env.presetsHidden then return ""; end
    return env.presets[presetAt(i) + 1] or "";
  end
  currentTrack.NextPluginPreset = function() called("NextPluginPreset"); setPreset(currentTrack.PluginPresetIndex.value + 1); end
  currentTrack.PrevPluginPreset = function() called("PrevPluginPreset"); setPreset(currentTrack.PluginPresetIndex.value - 1); end
  currentTrack.SetPluginPresetIndex = function(i) called("SetPluginPresetIndex", i); setPreset(i); end

  -- mpc.project.Load: a preset file puts its plugin on the current track, if that is a plugin
  -- track (env.plugin is then the plugin, and its presets start again). env.presetFiles says
  -- which plugin each preset file on this MPC is for; any other path is refused (false), except
  -- those in env.loads.
  env.presetFiles = options.presetFiles or {
    ["/usr/share/Akai/Content/Synths/AIR Music Technology - MPC - Bassline/Presets/000-Fat Sine.xpl"] = "Bassline",
    ["/usr/share/Akai/Content/Synths/AIR Music Technology - MPC - Electric/Presets/000-Ballad EP.xpl"] = "Electric",
    ["/synths/Synths/AIR Music Technology - MPC - Fabric/Presets/0000-Awakening.xpl"] = "Fabric",
    ["/synths/Synths/AIR Music Technology - MPC - Hype/Presets/0000-Almighty.xpl"] = "Hype",
    ["/synths/Synths/WayOutWare - MPC - Odyssey/Presets/000-Retro Lead.xpl"] = "Odyssey",
  };
  -- A sample, or a track or program file, is loaded if env.loads names its path (from
  -- options.loads; by default the ones in env.folders below).
  env.loads = options.loads or { ["/media/Card/kick.wav"] = true, ["/media/Card/Kits/Trap.xtd"] = true,
                                 ["/media/Card/Kits/Snare.WAV"] = true };
  -- The project's samples (env.samples: name -> true), the drum pads they are on (env.padSample:
  -- pad 1-64 -> name) and the history of commands, as an MPC Live III had them on 2026-12-12.
  -- Loading a sample adds it to the project; on a drum track it also goes onto the pad hit last,
  -- and what was on that pad leaves the project unless another pad plays it. Each load is a
  -- command. Undoing it takes the sample out of the project again, also when the project had
  -- it before the load, and puts back what was on the pad. env:did() is anything else done on
  -- the MPC that can be undone.
  env.samples, env.padSample = {}, {};
  env.commands, env.commandsDone, env.undoes = options.commands or 3, options.commands or 3, {};
  local function did(undo)
    env.commandsDone = env.commandsDone + 1;
    env.commands = env.commandsDone;
    env.undoes[env.commandsDone] = undo;
  end
  function env:did() did(nil); end
  local function loadSample(name)
    local pad = currentTrack.Type.value == "Drum" and env.lastHit or nil;
    local was = pad and env.padSample[pad];
    env.samples[name] = true;
    if pad then
      env.padSample[pad] = name;
      local used = false;
      for _, other in pairs(env.padSample) do used = used or other == was; end
      if was and not used then env.samples[was] = nil; end
    end
    did(function()
      env.samples[name] = nil;
      if pad then env.padSample[pad] = was; end
      if was then env.samples[was] = true; end
    end);
  end
  local SAMPLE_ENDINGS = { wav = true, aif = true, aiff = true, mp3 = true, flac = true, ogg = true };
  project.Load = function(path)
    called("Load", path);
    if env.loads[path] then
      local file = path:match("([^/]+)$") or path;
      local ending = file:match("%.(%w+)$");
      if ending and SAMPLE_ENDINGS[ending:lower()] then loadSample((file:gsub("%.%w+$", ""))); end
      return true;
    end
    -- env.presetPlaces: other preset files of the current plugin, each at its place in the
    -- list of presets (from 0): loading one goes there.
    local place = env.presetPlaces and env.presetPlaces[path];
    if place then
      if currentTrack.Type.value ~= "Plugin" then return false; end
      setPreset(place);
      return true;
    end
    local name = env.presetFiles[path];
    if not name or currentTrack.Type.value ~= "Plugin" then return false; end
    env.plugin = name;
    -- Its presets, named after its preset files: the first is the file's name. (The rest are
    -- the default list's, so the tests can step through them alike.)
    local first = path:match("([^/]+)%.xpl$"):gsub("^%d+%-", "");
    env.presets = { first, table.unpack(env.presets, 2) };
    setPreset(0);
    return true;
  end

  -- The MPC's list of plugins (its "New Plugin" window), as a script can work it. A touch on
  -- the PLUGIN field of the Main screen and a press of the data dial open it; turning the dial
  -- moves through env.plugins (env.pluginRow); F5 selects that one (env.plugin; its presets
  -- start again) and F4 closes. The MPC opens and closes it a moment later: here, at the next
  -- env:tick(). options.pluginList = false: it never opens. A dial or an F key used while the
  -- list is not open would do something else on the MPC: those are counted in env.strayPresses.
  env.plugins = options.plugins or { "Cloud Supply", "Duets", "Electric", "Fabric", "Feel It" };
  env.plugin, env.pluginRow, env.strayPresses = "Fabric", 4, 0;
  local function listOpen() return engineMode.CurrentPopup.value == "New Plugin"; end
  local function stray() env.strayPresses = env.strayPresses + 1; end
  local tui = strict("mpc.tui", {
    MouseDown = function(x, y) called("MouseDown", x, y); end,
    MouseUp = function(x, y)
      called("MouseUp", x, y);
      if browserTap(x, y) then return; end
      env.focus = (x == 340 and y == 484 and engineMode.CurrentMode.value == "Main Mode"
                   and engineMode.CurrentPopup.value == "No Popup" and currentTrack.Type.value == "Plugin") and "plugin" or nil;
      if not onTrackEdit() then return; end
      if env.swallow > 0 then env.swallow = env.swallow - 1; return; end
      local page, pad = env.edit.tab == "samples" and env.edit.page or 0, env.lastHit;
      for layer = 1, 4 do
        local row = 145 * (layer - 1);
        if (page == 2 or page == 3) and math.abs(x - 170) <= 110 and math.abs(y - (243 + row)) <= 30 then
          later(function() env.focusLayer = layer; end);
          return;
        end
        for corner = 1, 4 do
          local cx = 416 + (corner % 2 == 1 and -26 or 26);
          local cy = 228 + row + (corner <= 2 and -24 or 24);
          if page == 2 and math.abs(x - cx) <= 18 and math.abs(y - cy) <= 18 then
            later(function()
              local corners = env:cornersOf(pad);
              corners[layer][corner] = not corners[layer][corner];
            end);
            return;
          end
        end
      end
      env.strayTaps = env.strayTaps + 1;
    end });
  surface.dataDial = strict("controlSurface.dataDial", {
    Press = function()
      called("dataDial.Press");
      if listOpen() or env.focus ~= "plugin" then stray(); return; end
      if options.pluginList == false then return; end
      env.pending = function()
        for row, name in ipairs(env.plugins) do if name == env.plugin then env.pluginRow = row; end end
        engineMode.CurrentPopup.value = "New Plugin";
      end;
    end,
    Twist = function(steps)
      called("dataDial.Twist", steps);
      assert(math.type(steps) == "integer", "dataDial.Twist(whole steps)");
      if browserTwist(steps) then return; end
      if onTrackEdit() and env.edit.tab == "samples" and (env.edit.page == 2 or env.edit.page == 3) and env.focusLayer then
        -- The focused layer's sample, through None and the project's samples in their order.
        local pad, layer = env.lastHit, env.focusLayer;
        later(function()
          local names, at = env.mpc.samples.GetSampleNames(), 0;
          for i, name in ipairs(names) do if name == layerSample(pad, layer) then at = i; end end
          at = math.max(0, math.min(#names, at + steps));
          setLayerSample(pad, layer, names[at]);
        end);
        return;
      end
      if not listOpen() then stray(); return; end
      env.pluginRow = math.max(1, math.min(#env.plugins, env.pluginRow + steps));
    end });
  for i = 1, 6 do
    surface["fKey" .. i] = strict("controlSurface.fKey" .. i, { Press = function()
      called("fKey" .. i .. ".Press");
      if i == 2 and browserKey("fKey2") then return; end
      if onTrackEdit() and (i == 1 or i == 2) then
        later(function()
          env.focusLayer = nil;
          if i == 1 then env.edit.tab = "global";
          elseif env.edit.tab ~= "samples" then env.edit.tab, env.edit.page = "samples", 1;
          else env.edit.page = env.edit.page % 4 + 1; end
        end);
        return;
      end
      if not listOpen() then stray(); return; end
      if i == 4 or i == 5 then
        local row = env.pluginRow;
        env.pending = function()
          if i == 5 then env.plugin = env.plugins[row]; setPreset(0); end
          env.focus = nil;
          engineMode.CurrentPopup.value = "No Popup";
        end;
      end
    end });
  end

  for _, id in ipairs({ "cursorLeft", "cursorRight", "cursorUp", "cursorDown" }) do
    surface[id] = strict("controlSurface." .. id, { Press = function()
      called(id .. ".Press");
      if browserKey(id) then return; end
      stray();
    end });
  end

  -- The whole clip matrix (not the window): env.clips["col:row"] is true where there is a clip,
  -- env.selectedSlot = { col, row } is the slot selected on the MPC, env.playingClips["col:row"]
  -- is true where a clip plays (ClipIsPlaying: the MPC says so only once it's started).
  env.clips, env.selectedSlot, env.playingClips = {}, { 0, 0 }, {};
  local clipMatrix = { StopAllClips = function() called("StopAllClips"); end,
                       SelectRow = function(row) called("SelectRow", row); end };
  clipMatrix.HasClip = function(col, row) return env.clips[col .. ":" .. row] == true; end
  clipMatrix.CreateClip = function(col, row) called("CreateClip", col, row); env.clips[col .. ":" .. row] = true; end
  clipMatrix.DeleteClip = function(col, row) called("DeleteClip", col, row); env.clips[col .. ":" .. row] = nil; end
  clipMatrix.CopyClip = function(fromCol, fromRow, toCol, toRow)
    called("CopyClip", fromCol, fromRow, toCol, toRow);
    env.clips[toCol .. ":" .. toRow] = env.clips[fromCol .. ":" .. fromRow];
  end
  clipMatrix.ClipIsPlaying = function(col, row) return env.playingClips[col .. ":" .. row] == true; end
  clipMatrix.GetSelectedClipColumn = function() return env.selectedSlot[1]; end
  clipMatrix.GetSelectedClipRow = function() return env.selectedSlot[2]; end
  for _, name in ipairs({ "CreateDrumTrack", "CreateKeygroupTrack", "CreatePluginTrack", "CreateMidiTrack",
                          "CreateAudioTrack", "CreateCVTrack", "InsertRowAndCapture" }) do
    clipMatrix[name] = function(...)
      called(name, ...);
      if name == "CreatePluginTrack" then                -- the new track is the current one, with
        currentTrack.Type.value = "Plugin";              -- the MPC's default plugin (env.presets
        env.presetsHidden = env.presetsLate == true;     -- are its presets)
      end
    end
  end
  local mpc = strict("mpc", {
    features = strict("mpc.features", { UseClipWorkflow = prop("UseClipWorkflow", options.clipWorkflow ~= false) }),
    tracks = strict("mpc.tracks", {
      normalTracks = tracks,
      masterTracks = { [0] = newTrack(env, "master") },
      currentTrack = strict("currentTrack", currentTrack) }),
    sequencer = strict("mpc.sequencer", sequencer),
    project = strict("mpc.project", project),
    commandManager = strict("mpc.commandManager", {
      Undo = function()
        called("Undo");
        if env.commandsDone < 1 then return; end
        local undo = env.undoes[env.commandsDone];
        env.commandsDone = env.commandsDone - 1;
        if undo then undo(); end
      end,
      Redo = function() called("Redo"); end,
      NumCommands = function() return env.commands; end,
      CanUndo = function() return env.commandsDone > 0; end,
      CanRedo = function() return env.commandsDone < env.commands; end }),
    samples = strict("mpc.samples", {
      GetSampleNames = function()
        local names = {};
        for name in pairs(env.samples) do names[#names + 1] = name; end
        table.sort(names);
        return names;
      end,
      -- Into the project, onto no pad. A file the MPC can't load: nothing, and a window.
      AddSample = function(path)
        called("AddSample", path);
        local file = tostring(path):match("([^/]+)$") or tostring(path);
        local ending = file:match("%.(%w+)$");
        if not (env.loads[path] and ending and SAMPLE_ENDINGS[ending:lower()]) then
          engineMode.CurrentPopup.value = "MPC Question";
          return;
        end
        local name = file:gsub("%.%w+$", "");
        env.samples[name] = true;
        did(function() env.samples[name] = nil; end);
      end,
      RemoveSample = function(name)
        called("RemoveSample", name);
        env.samples[name] = nil;
        for pad, sample in pairs(env.padSample) do if sample == name then env.padSample[pad] = nil; end end
        for _, layers in pairs(env.layers) do
          for layer = 2, 4 do if layers[layer] == name then layers[layer] = nil; end end
        end
        return true;
      end }),
    clipMatrix = strict("mpc.clipMatrix", clipMatrix),
    engineMode = strict("mpc.engineMode", engineMode),
    controlSurface = strict("mpc.controlSurface", surface),
    tui = tui,
    filesystem = options.filesystem ~= false and filesystem or nil,
    ui = strict("mpc.ui", { ShowTUIFeedback = function(...) called("ShowTUIFeedback", ...); end }),
  });
  for _, path in ipairs(options.without or {}) do
    local t, last = mpc, nil;
    for name in path:gmatch("[^.]+") do
      if last then t = rawget(t, last); end
      last = name;
    end
    rawset(t, last, nil);
  end
  env.mpc = mpc;
  env.aperture = aperture;
  env.tracks = tracks;

  -- loadfile, the one way a script can read a file: scripts read a settings.txt from their own
  -- folder with it. env.settings (from options.settings; a test may change it) is that file's
  -- text, nil for no file. env.loadfilePaths lists what was asked for.
  env.settings, env.loadfilePaths, env.snapshots = options.settings, {}, options.snapshots;
  -- env.keyboard is the time the display helper's keyboard last wrote into /tmp/push2-keys.lua,
  -- on env.now's clock (nil: no such file; from options.keyboard). Asking for it isn't listed.
  env.keyboard = options.keyboard;
  -- env.pluginFile is the text of /tmp/push2-plugins.lua, the list of the MPC's instruments
  -- that the display helper leaves for the script (nil: no such file; options.pluginFile, or
  -- false there for none). By default it lists env.presetFiles, by name, as the helper would.
  if options.pluginFile == nil then
    local paths = {};
    for path in pairs(env.presetFiles) do paths[#paths + 1] = path; end
    table.sort(paths, function(a, b) return env.presetFiles[a]:lower() < env.presetFiles[b]:lower(); end);
    local lines = { "return {" };
    for _, path in ipairs(paths) do
      lines[#lines + 1] = string.format("  { name = %q, maker = %q, path = %q },", env.presetFiles[path],
                                        path:match("/([^/]-) %- MPC %- ") or "", path);
    end
    lines[#lines + 1] = "}";
    env.pluginFile = table.concat(lines, "\n");
  elseif options.pluginFile ~= false then
    env.pluginFile = options.pluginFile;
  end
  -- /tmp/push2-browse.lua, where the display helper answers the Browse page's questions. The
  -- helper is played here: asked through the display state ("browse": an id and a path), it
  -- answers at once from env.folders (from options.folders): path -> { name =, parent =,
  -- failed =, more =, entries = { "a folder/", "a file", { name =, dir =, path = } } }. A path
  -- that isn't there is answered with the places, env.folders[""], as the helper does.
  -- env.browseAsked lists the paths asked for. env.browseFile, if a test sets it, is the file's
  -- text whatever was asked (false: no file, as without a helper).
  env.folders = options.folders or {
    [""] = { name = "Places", entries = { { name = "Internal", dir = true, path = "/nvme" },
                                          { name = "Card", dir = true, path = "/media/Card" } } },
    ["/nvme"] = { name = "Internal", parent = "", entries = {} },
    ["/media/Card"] = { name = "Card", parent = "", entries = { "Kits/", "Synths/", "kick.wav", "missing.wav" } },
    ["/media/Card/Kits"] = { name = "Kits", parent = "/media/Card", entries = { "Old/", "Snare.WAV", "Trap.xtd" } },
    ["/media/Card/Synths"] = { name = "Synths", parent = "/media/Card", entries = { "Lead.xpl" } },
    ["/media/Card/Kits/Old"] = { name = "Old", parent = "/media/Card/Kits", failed = "This folder can't be read", entries = {} },
  };
  env.browseAsked = {};
  local function browseAnswer()
    if env.browseFile ~= nil then return env.browseFile or nil; end
    local id, path = (env.files["/tmp/push2-display.json"] or ""):match('"browse":{"id":(%d+),"path":"(.-)"}');
    if not id then return nil; end
    if env.browseAsked[#env.browseAsked] ~= id .. " " .. path then env.browseAsked[#env.browseAsked + 1] = id .. " " .. path; end
    if not env.folders[path] then path = ""; end
    local folder = env.folders[path];
    local lines = { string.format("return { id = %s, path = %q, name = %q,", id, path, folder.name) };
    if folder.parent then lines[#lines + 1] = string.format("parent = %q,", folder.parent); end
    if folder.failed then lines[#lines + 1] = string.format("failed = %q,", folder.failed); end
    if folder.more then lines[#lines + 1] = "more = true,"; end
    lines[#lines + 1] = "entries = {";
    for _, e in ipairs(folder.entries) do
      if type(e) == "string" then
        local dir = e:sub(-1) == "/";
        lines[#lines + 1] = string.format("{ name = %q%s },", dir and e:sub(1, -2) or e, dir and ", dir = true" or "");
      elseif type(e) == "table" then
        lines[#lines + 1] = string.format("{ name = %q%s%s },", e.name, e.dir and ", dir = true" or "",
                                          e.path and string.format(", path = %q", e.path) or "");
      else
        lines[#lines + 1] = tostring(e) .. ",";
      end
    end
    lines[#lines + 1] = "} }";
    return table.concat(lines, "\n");
  end
  local function fakeLoadfile(path, mode, chunkEnv)
    if tostring(path) == "/tmp/push2-browse.lua" then
      local text = browseAnswer();
      if text == nil then return nil, "cannot open " .. tostring(path); end
      return load(text, "@" .. tostring(path), mode, chunkEnv);
    end
    -- The display helper's reading of the layers' zones off the MPC's screen: there when the
    -- state asks ("zones": an id) and the MPC shows the Tune/Mix page. env.zonesFile = false: no
    -- helper; a text: that answer.
    if tostring(path) == "/tmp/push2-zones.lua" then
      local id = (env.files["/tmp/push2-display.json"] or ""):match('"zones":{"id":(%d+)}');
      if env.zonesFile == false or not id then return nil, "cannot open " .. tostring(path); end
      local text = env.zonesFile;
      if not text then
        if onTrackEdit() and env.edit.tab == "samples" and env.edit.page == 2 then
          local rows = {};
          for layer, corners in ipairs(env:cornersOf(env.lastHit)) do
            rows[layer] = string.format("{ %s, %s, %s, %s }", tostring(corners[1]), tostring(corners[2]), tostring(corners[3]), tostring(corners[4]));
          end
          text = "return { id = " .. id .. ", layers = { " .. table.concat(rows, ", ") .. " } }";
        else
          text = "return { id = " .. id .. ', failed = "the MPC\'s screen doesn\'t show the layers\' zones (layer 1)" }';
        end
      end
      return load(text, "@" .. tostring(path), mode, chunkEnv);
    end
    -- The display helper's part of Preview (helper/audition.go): it puts what the state asks for
    -- ("audition": an id and a path) in the Push 2 Preview folder, once for each id, and answers
    -- with what the MPC's screen shows. env.auditionHelper = false: no helper.
    if tostring(path) == "/tmp/push2-audition.lua" then
      local id, asked = (env.files["/tmp/push2-display.json"] or ""):match('"audition":{"id":(%d+),"path":"(.-)"}');
      if env.auditionHelper == false or not id then return nil, "cannot open " .. tostring(path); end
      local failed;
      if id ~= env.auditionDone then
        env.auditionDone = id;
        if asked ~= "" then
          local name;
          if asked == "-" then name = "Push 2 Preview.wav";
          elseif env.loads[asked] and asked:lower():match("%.(%w+)$") then name = "Push 2 Preview." .. asked:lower():match("%.(%w+)$");
          else failed = "open " .. asked .. ": no such file or directory"; end
          if name then
            if env.auditionFiles[1] ~= name and env.browser.path == PREVIEW_DIR then env.browser.sel = nil; end
            env.auditionFiles, env.auditionTouched, env.auditionRead = { name }, true, false;
            env.auditionCopies[#env.auditionCopies + 1] = asked;
          end
        end
        env.auditionFailed = failed;
      end
      failed = env.auditionFailed;
      local shown = engineMode.CurrentMode.value == "Browser";
      local text = string.format("return { id = %s, ok = %s, failed = %s, play = %s, row = %s, read = %s }", id,
        tostring(failed == nil), failed and string.format("%q", failed) or "nil",
        shown and tostring(env.browser.play) or "nil", shown and tostring(env.browser.sel == 1) or "nil", tostring(env.auditionRead));
      return load(text, "@" .. tostring(path), mode, chunkEnv);
    end
    -- The Push's pad that was hit last, as the display helper leaves it: env.padFile = { pad
    -- (0-63), how many hits it has heard }, nil for no file.
    if tostring(path) == "/tmp/push2-pad.lua" then
      if not env.padFile then return nil, "cannot open " .. tostring(path); end
      return load("return " .. env.padFile[1] .. ", " .. env.padFile[2], "@" .. tostring(path), mode, chunkEnv);
    end
    if tostring(path) == "/tmp/push2-plugins.lua" then
      if env.pluginFile == nil then return nil, "cannot open " .. tostring(path); end
      return load(env.pluginFile, "@" .. tostring(path), mode, chunkEnv);
    end
    if tostring(path) == "/tmp/push2-keys.lua" then
      if env.keyboard == nil then return nil, "cannot open " .. tostring(path); end
      return load("return " .. tostring(env.keyboard), "@" .. tostring(path), mode, chunkEnv);
    end
    env.loadfilePaths[#env.loadfilePaths + 1] = tostring(path);
    -- A snapshots.txt beside the script (the Maschine JAM's helper writes one): env.snapshots.
    if tostring(path):find("/snapshots%.txt$") then
      if env.snapshots == nil then return nil, "cannot open " .. tostring(path); end
      return load(env.snapshots, "@" .. tostring(path), mode, chunkEnv);
    end
    if env.settings == nil or not tostring(path):find("/settings%.txt$") then
      return nil, "cannot open " .. tostring(path);
    end
    return load(env.settings, "@" .. tostring(path), mode, chunkEnv);
  end

  ---------------------------------------------------------------- driving it
  -- The libraries the MPC software has loaded, as a script finds them in package.loaded. A
  -- script is given no io and no os, but on the MPC XL package.loaded holds them all the same.
  -- options.libraries is that table (default: empty, so that a script under test can never run
  -- a program on this computer); env.commands lists what was run through a stand-in made with
  -- stub.execute or stub.popen.
  env.commands = {};
  env.package = { loaded = options.libraries or {}, loadlib = options.loadlib };

  -- Run a controller script the way the MPC does: no io, os, coroutine or utf8; print goes to
  -- env.logs; the device table is a global named after the script. Returns the device table.
  function env:load(path, name)
    local f = assert(io.open(path, "r"));
    local source = f:read("a");
    f:close();
    local hidden = { io = true, os = true, coroutine = true, utf8 = true };
    local sandbox = setmetatable({}, {
      __index = function(_, k)
        if k == "mpc" then return mpc; end
        if k == name then return device; end
        if k == "print" then return function(...) env.logs[#env.logs + 1] = table.concat({ ... }, "\t"); end end
        if hidden[k] then return nil; end
        if k == "loadfile" then return fakeLoadfile; end
        if k == "package" then return env.package; end
        if k == "require" then return function(name) error("module '" .. tostring(name) .. "' not found", 2); end end
        return _G[k];
      end,
      __newindex = function(t, k, v) env.globals[#env.globals + 1] = tostring(k); rawset(t, k, v); end,
    });
    assert(load(source, "@" .. path, "t", sandbox))();
    return device;
  end

  -- Messages from the device. They go where the routing sends them; the return value is the
  -- target ("script", "pad", "qlink", "control") or "through" for an unmapped message, which
  -- on the MPC carries on to the current track.
  local function incoming(kind, handler)
    return function(self, number, value, channel)
      channel = channel or 0;
      local route = env.routes[kind .. ":" .. channel .. ":" .. number];
      if not route then return "through"; end
      if route.target == "script" then rawget(device, handler(value))(channel, number, value); end
      return route.target, route;
    end
  end
  env.note = incoming("note", function(velocity) return velocity > 0 and "HandleMIDINoteOn" or "HandleMIDINoteOff"; end);
  env.cc = incoming("cc", function() return "HandleMIDICC"; end);
  -- A button: press and release.
  function env:press(cc) local target = self:cc(cc, 127); self:cc(cc, 0); return target; end
  -- A sysex from the device (the bytes between F0 and F7). It reaches the script only once the
  -- script has asked for sysex (SetHandleSysex(true)), as on the MPC.
  function env:sysex(bytes)
    if not self.handleSysex then return "through"; end
    rawget(device, "HandleMIDISysex")(bytes);
    return "script";
  end

  -- Let the running timer fire once (the script may stop or restart it in HandleTimer).
  function env:tick()
    local pending = self.pending;        -- what the MPC does "a moment later"
    self.pending = nil;
    if pending then pending(); end
    local queue = self.queue;
    self.queue = {};
    for _, f in ipairs(queue) do f(); end
    self:showQLinks();
    if self.timerMs then self.now = self.now + self.timerMs; rawget(device, "HandleTimer")(); return true; end
    return false;
  end

  function env:clearSent() self.sent = {}; end
  function env:countRoutes(target)
    local n = 0;
    for _, route in pairs(self.routes) do if not target or route.target == target then n = n + 1; end end
    return n;
  end
  -- The last LED message sent for a pad note or a button CC: channel, value (nil if none).
  function env:lastSent(kind, number)
    for i = #self.sent, 1, -1 do
      local m = self.sent[i];
      if m.kind == kind and m.number == number then return m.channel, m.value; end
    end
  end
  -- Did the script log a failed API call?
  function env:failures()
    local out = {};
    for _, line in ipairs(self.logs) do if line:find("failed", 1, true) then out[#out + 1] = line; end end
    return out;
  end

  return env;
end

-- A tiny test runner: stub.suite() -> test(name, fn), check(condition, message), equal(got, want,
-- message), finish(). A test that raises counts as failed.
function M.suite()
  local failures, current, count = 0, nil, 0;
  local s = {};
  function s.check(condition, message)
    if not condition then error(message or "check failed", 2); end
  end
  function s.equal(got, want, message)
    if got ~= want then
      error((message or "value") .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2);
    end
  end
  function s.test(name, fn)
    count = count + 1;
    local ok, err = xpcall(fn, function(e) return debug.traceback(tostring(e), 2); end);
    if ok then print("  ok   " .. name);
    else failures = failures + 1; print("  FAIL " .. name .. "\n       " .. tostring(err):gsub("\n", "\n       ")); end
  end
  function s.finish()
    print(string.format("  %d test(s), %d failed", count, failures));
    os.exit(failures == 0 and 0 or 1);
  end
  return s;
end

return M;
