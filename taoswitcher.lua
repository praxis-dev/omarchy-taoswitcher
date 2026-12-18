-- The half of taoswitcher that lives inside Hyprland. Hyprland is the one
-- place that sees every key in every app, so bin/taoswitcher-load loads this
-- file into Hyprland's Lua (hyprctl eval) when the plugin starts and after
-- every config reload. Nothing in ~/.config is edited, and a reload removes it.
--
-- It hands each key to engine.lua, which decides. For a fix it starts
-- bin/taoswitcher-fix, which switches the layout and types the word again.
-- Typed text is kept in memory for the word being typed and no longer; the
-- one thing written to disk is a word whose fix the user took back, unless
-- the monitoring is on.

local T = taoswitcher or {}
taoswitcher = T

local function quote(text)
  return "'" .. tostring(text):gsub("'", "'\\''") .. "'"
end

-- The keyboards that share the layout list taoswitcher was loaded for.
local function keyboards()
  local found = {}
  for _, device in ipairs(hl.get_devices()) do
    if device.type == "keyboard" and device.layout == T.layouts then
      found[#found + 1] = device
    end
  end
  return found
end

-- The layout that is on, counted from 1.
function T.layout()
  local index = 0
  for _, device in ipairs(keyboards()) do
    index = math.max(index, device.active_layout_index or 0)
  end
  return index + 1
end

-- Where the pointer is, for the engine to see that it moved. A pointer that
-- drifts a little under a palm has not moved: the answer changes only once
-- it is some way from where it was last told.
function T.pointer()
  local at = hl.get_cursor_pos()
  if not at then
    return ""
  end
  local spot = T.spot
  if not spot or math.abs(at.x - spot.x) > 40 or math.abs(at.y - spot.y) > 40 then
    spot = { x = math.floor(at.x), y = math.floor(at.y) }
    T.spot = spot
  end
  return spot.x .. "," .. spot.y
end

-- Carry out a fix the engine asked for.
function T.act(action)
  T.serial = (T.serial or 0) + 1
  T.fixes = (T.fixes or 0) + (action.undo and 0 or 1)
  local serial = T.serial
  local parts = { quote(T.dir .. "/bin/taoswitcher-fix"), serial, action.layout - 1, action.backspaces, quote(action.text) }
  -- The keyboard that is typed on goes last (see bin/taoswitcher-fix): the
  -- buttons and the input method's own keyboard first.
  local first, last = {}, {}
  for _, device in ipairs(keyboards()) do
    local name = device.name
    local typed_on = name:find("keyboard", 1, true) and not name:find("virtual", 1, true)
    -- Already on the layout (a fix typed again): the switch would change
    -- nothing and tell nobody, so the helper is asked to step off and back.
    local there = typed_on and (device.active_layout_index or 0) == action.layout - 1
    table.insert(typed_on and last or first, quote((there and "!" or "") .. name))
  end
  table.move(first, 1, #first, #parts + 1, parts)
  table.move(last, 1, #last, #parts + 1, parts)
  hl.exec_cmd(table.concat(parts, " "))
  -- Should the fix never report back, do not stay deaf.
  hl.timer(function()
    if taoswitcher.serial == serial and taoswitcher.engine and taoswitcher.engine.busy then
      taoswitcher.engine:done()
      taoswitcher.engine:reset()
    end
  end, { timeout = 2000, type = "oneshot" })
end

-- Called by bin/taoswitcher-fix when it has finished.
function T.done(serial, ms)
  if serial == T.serial and T.engine then
    -- The input method passes the fix's keys on with real key codes, some of
    -- them after the fix has ended: a Backspace seen now is not the typist's.
    local engine = T.engine
    engine.settling = serial
    hl.timer(function()
      if engine.settling == serial then
        engine.settling = nil
      end
    end, { timeout = 250, type = "oneshot" })
    engine:done(ms)
  end
end

-- The monitoring, when it is on: one JSON line per event in T.monitor, with
-- the time, the key clock in milliseconds ("at", to put events in order
-- within a second) and the app. Fixes, misses and what was typed in place of
-- a fix are written with their text and the window's title. Words are only
-- counted: the counts are kept here and written as one line per run of words
-- in one app, so an ordinary word costs no write.
local function json(value)
  if type(value) == "string" then
    return '"' .. value:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
  end
  return tostring(value)
end

local function write(parts)
  local file = T.monitor and io.open(T.monitor, "a")
  if file then
    file:write("{", table.concat(parts, ","), "}\n")
    file:close()
  end
end

-- Write the words counted so far. Also called by tools/report.
function T.flush()
  local words = T.words
  T.words = nil
  if words and words.count > 0 then
    write({ '"time":' .. os.time(), '"event":"words"', '"app":' .. json(words.app),
      '"count":' .. words.count, '"fixed":' .. words.fixed, '"letters":' .. words.letters })
  end
end

local noted = { "from", "to", "old", "new", "how", "erased", "typed", "meant", "word", "letters", "fixed", "count",
  "after_fix", "ms", "keys", "round", "gap", "fix", "version", "instant" }

function T.note(event, data)
  if not T.monitor then
    return
  end
  local window = hl.get_active_window()
  local app = window and tostring(window.class or "") or ""
  if event == "word" then
    local words = T.words
    if not words or words.app ~= app or words.count >= 200 then
      T.flush()
      words = { app = app, count = 0, fixed = 0, letters = 0 }
      T.words = words
    end
    words.count = words.count + 1
    words.fixed = words.fixed + (data.fixed and 1 or 0)
    words.letters = words.letters + (data.letters or 0)
    return
  end
  T.flush()
  local parts = { '"time":' .. os.time(), '"at":' .. (T.clock or 0), '"event":' .. json(event), '"app":' .. json(app) }
  if event ~= "done" and event ~= "start" then
    -- Which page of a browser, which chat: cut short, and cut on a whole character.
    local title = window and tostring(window.title or "") or ""
    local cut = utf8.offset(title, 61)
    if cut then
      title = title:sub(1, cut - 1)
    end
    parts[#parts + 1] = '"title":' .. json(title)
  end
  for _, name in ipairs(noted) do
    if data[name] ~= nil then
      local value = data[name]
      if (name == "from" or name == "to") and T.engine then
        value = T.engine.km.layouts[value] or value
      end
      parts[#parts + 1] = json(name) .. ":" .. json(value)
    end
  end
  write(parts)
end

-- A word whose fix was taken back with Backspace is never fixed again.
function T.learn(word)
  local file = T.exceptions and io.open(T.exceptions, "a")
  if file then
    file:write(word, "\n")
    file:close()
  end
end

-- A menu, a prompt or a panel that takes the keyboard is open. Password
-- prompts are among them, so nothing typed into one is touched.
local function input_layer_open()
  for _, layer in ipairs(hl.get_layers()) do
    local takes_keys = layer.keyboard_interactivity or layer.interactivity or 0
    if layer.mapped and takes_keys ~= 0 then
      return true
    end
  end
  return false
end

local function excluded()
  local window = hl.get_active_window()
  local class = window and tostring(window.class or ""):lower() or ""
  for _, name in ipairs(T.exclude or {}) do
    if class:find(name, 1, true) then
      return true
    end
  end
  return false
end

-- Works out whether taoswitcher should be listening right now. moved: the
-- keyboard went to another window, so what was typed is out of reach.
function T.refresh(moved)
  if not T.engine then
    return
  end
  local on = T.on and not excluded() and not input_layer_open()
  -- A panel that closes hands the keyboard back to the window that had it,
  -- and that is told as a window becoming active too: only another window
  -- puts what was typed out of reach.
  local window = hl.get_active_window()
  local address = window and tostring(window.address) or ""
  local other = moved and address ~= T.window
  T.window = address
  if other then
    T.flush()
  end
  if on ~= T.engine.enabled then
    T.engine:set_enabled(on)
  elseif other then
    T.engine:reset()
  end
end

-- A session that loaded an older taoswitcher.lua still has its listener,
-- which calls T.key without the time: that one is left with nothing to do.
function T.key() end

function T.press(code, time, state)
  local engine = T.engine
  if not engine then
    return
  end
  if time ~= 0 then
    T.clock = time
  end
  if engine:key(code, state, time) then
    -- A key held until it repeats types letters no event tells about.
    local presses = engine.presses
    hl.timer(function()
      local now = taoswitcher.engine
      if now == engine and now.down[code] and now.presses == presses then
        now:spoil()
      end
    end, { timeout = T.repeat_ms, type = "oneshot" })
  end
end

-- options: dir, keymap (file), layouts ("us,ru"), exceptions (file),
-- enabled, instant, exclude (list of window class fragments), monitor (file),
-- version (told to the monitoring, to tell the records of two versions apart)
function T.start(options)
  local Engine = dofile(options.dir .. "/engine.lua")
  local keymap = dofile(options.keymap)
  T.dir, T.layouts, T.exceptions = options.dir, options.layouts, options.exceptions
  T.on = options.enabled ~= false
  -- Words counted by the taoswitcher that was loaded before go to its file.
  if T.flush then
    T.flush()
  end
  T.monitor = options.monitor
  T.exclude = {}
  for _, name in ipairs(options.exclude or {}) do
    T.exclude[#T.exclude + 1] = tostring(name):lower()
  end
  T.repeat_ms = math.max(60, (tonumber(hl.get_config("input.repeat_delay")) or 600) - 40)

  local words = {}
  local file = io.open(T.exceptions or "", "r")
  if file then
    for line in file:lines() do
      words[#words + 1] = line
    end
    file:close()
  end

  T.models = Engine.pick_models(keymap, options.dir .. "/models")
  T.engine = Engine.new({
    keymap = keymap, models = T.models, exceptions = words,
    layout = T.layout, pointer = T.pointer, act = T.act, learn = T.learn, note = T.monitor and T.note or nil,
    config = { instant = options.instant ~= false },
  })
  T.engine.enabled = false
  T.refresh()
  T.note("start", { version = options.version or "", instant = options.instant ~= false })

  -- The functions are looked up on each event, so loading this file again
  -- replaces them without adding a second listener.
  if not T.hears then
    T.hears = true
    hl.on("input.keyboard.key", function(code, time, state) taoswitcher.press(code, time, state) end)
  end
  if not T.listening then
    T.listening = true
    hl.on("window.active", function() taoswitcher.refresh(true) end)
    for _, event in ipairs({ "layer.opened", "layer.closed" }) do
      hl.on(event, function() taoswitcher.refresh(false) end)
    end
  end
  return T.status()
end

function T.stop()
  T.on = false
  T.refresh()
end

-- One line for the plugin: "on|off", the number of fixes made, and for each
-- layout its language, or "-" where taoswitcher knows none.
function T.status()
  local parts = { T.on and "on" or "off", T.fixes or 0 }
  for g, model in ipairs(T.models or {}) do
    parts[#parts + 1] = (T.engine.km.layouts[g] or "?") .. "=" .. (model and model.language or "-")
  end
  return table.concat(parts, " ")
end

return T
