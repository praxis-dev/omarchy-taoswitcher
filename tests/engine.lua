#!/usr/bin/lua
-- Tests of engine.lua: keys go in, the fixes it asks for come out.
--   lua tests/engine.lua
local here = arg[0]:match("^(.*)/tests/[^/]*$") or "."
local Engine = dofile(here .. "/engine.lua")
local CHAR = "[%z\1-\127\194-\253][\128-\191]*"

local keymaps = {}
local function keymap(layouts)
  if not keymaps[layouts] then
    local pipe = io.popen(here .. "/bin/taoswitcher-keymap '" .. layouts .. "' '" .. layouts:gsub("[^,]", "") .. "'")
    keymaps[layouts] = load(pipe:read("a"))()
    pipe:close()
  end
  return keymaps[layouts]
end

-- A keyboard with the engine behind it. type("text", g) presses the keys
-- that give the text in layout g; names in <> are keys: <bs> <enter> <pause>
-- <ctrl+a> <shifts> <move> (the mouse) <hold> (a key held to repeat).
local function bench(layouts, on, options)
  local km = keymap(layouts)
  local b = { on = on, acts = {}, learned = {}, notes = {}, pointer = 0, auto = true }
  options = options or {}
  b.engine = Engine.new({
    keymap = km, models = Engine.pick_models(km, here .. "/models"),
    layout = function() return b.on end,
    pointer = function() return b.pointer end,
    act = function(action)
      b.acts[#b.acts + 1] = action.layout .. ":" .. action.backspaces .. ":" .. action.text
      b.on = action.layout
      if b.auto then b.engine:done() end
    end,
    learn = function(word) b.learned[#b.learned + 1] = word end,
    note = function(event, data)
      b.notes[#b.notes + 1] = event .. (data.typed and (":" .. data.typed .. ">" .. data.meant) or "")
    end,
    exceptions = options.exceptions, config = options.config,
  })
  local code_of = {}
  for code, kind in pairs(km.special) do code_of[kind] = code_of[kind] or code end
  for code, kind in pairs(km.modifiers) do code_of[kind] = code_of[kind] or code end
  local shifts = {}
  for code, kind in pairs(km.modifiers) do if kind == "shift" then shifts[#shifts + 1] = code end end
  local function tap(code) b.engine:key(code, 1) b.engine:key(code, 0) end
  local function find(char, g)
    for code, levels in pairs(km.groups[g]) do
      for level, cell in pairs(levels) do
        if cell and cell[1] == char and level <= 2 then return code, level end
      end
    end
    for pair, made in pairs(km.compose[g] or {}) do
      if made[1] == char then
        local accent, letter = pair:match("^(" .. CHAR .. ")(.+)$")
        local c1, l1 = find(accent, g)
        local c2, l2 = find(letter, g)
        return c1, l1, c2, l2
      end
    end
    error("no key for " .. char .. " in layout " .. g)
  end
  local function press(code, level)
    if level == 2 then b.engine:key(shifts[1], 1) end
    tap(code)
    if level == 2 then b.engine:key(shifts[1], 0) end
  end
  function b.type(text, g)
    g = g or b.on
    local i = 1
    while i <= #text do
      local name = text:match("^<([^>]+)>", i)
      if name then
        i = i + #name + 2
        if name == "bs" then tap(code_of.backspace)
        elseif name == "enter" then tap(code_of.enter)
        elseif name == "pause" then tap(code_of.convert)
        elseif name == "ctrl+a" then b.engine:key(code_of.ctrl, 1) tap(38) b.engine:key(code_of.ctrl, 0)
        elseif name == "shifts" then
          b.engine:key(shifts[1], 1) b.engine:key(shifts[2], 1) b.engine:key(shifts[2], 0) b.engine:key(shifts[1], 0)
        elseif name == "move" then b.pointer = b.pointer + 1
        elseif name == "hold" then b.engine:spoil()
        else error("unknown key " .. name) end
      else
        local char = text:match("^" .. CHAR, i)
        i = i + #char
        if char == " " then
          tap(code_of.space)
        else
          local c1, l1, c2, l2 = find(char, g)
          press(c1, l1)
          if c2 then press(c2, l2) end
        end
      end
    end
    return b
  end
  return b
end

local failed, count = 0, 0
local function check(name, b, want, learned)
  count = count + 1
  local got = table.concat(b.acts, " | ")
  local ok = got == want and (learned == nil or table.concat(b.learned, ",") == learned)
  if not ok then
    failed = failed + 1
    print("FAIL " .. name .. "\n  want: " .. want .. (learned and ("  learned: " .. learned) or "")
      .. "\n  got:  " .. got .. "  learned: " .. table.concat(b.learned, ","))
  end
end
-- One fix, made while the word was typed: at its third letter or later and
-- before its end, into layout g, giving the start of the word.
local function check_instant(name, b, g, word)
  count = count + 1
  local layout, erased, text = (b.acts[1] or ""):match("^(%d+):(%d+):(.*)$")
  local ok = #b.acts == 1 and tonumber(layout) == g and tonumber(erased) >= 3
    and #text < #word and word:sub(1, #text) == text
  if not ok then
    failed = failed + 1
    print("FAIL " .. name .. "\n  want: the start of " .. word .. " in layout " .. g
      .. "\n  got:  " .. table.concat(b.acts, " | "))
  end
end
local slow = { config = { instant = false } }

-- Russian typed with the US layout on (layout 1 is us, 2 is ru).
check_instant("fixed while typing", bench("us,ru", 1).type("привет ", 2), 2, "привет")
check("fixed at the third letter", bench("us,ru", 1).type("тест ", 2), "2:3:тес")
check("fixed at the end of the word", bench("us,ru", 1, slow).type("привет ", 2), "2:7:привет ")
check("a short word waits for its end", bench("us,ru", 1).type("да ", 2), "2:3:да ")
check_instant("capitals stay capitals", bench("us,ru", 1).type("Привет ", 2), 2, "Привет")
check("a letter that is a sign in English", bench("us,ru", 1).type("хорошо ", 2), "2:3:хор")
check("жду is ;le", bench("us,ru", 1).type("жду ", 2), "2:3:жду")
check("the sign that ends the word is typed again too", bench("us,ru", 1, slow).type("привет, ", 2), "2:7:привет,")
check("Enter: only the layout, the line is gone", bench("us,ru", 1, slow).type("привет<enter>", 2), "2:0:")
check("short words before it follow", bench("us,ru", 1, slow).type("я думаю ", 2), "2:8:я думаю ")
check("while typing too", bench("us,ru", 1).type("я тест ", 2), "2:5:я тес")
check("but not English ones", bench("us,ru", 1, slow).type("a ", 1).type("думаю ", 2), "2:6:думаю ")

-- English typed with the Russian layout on.
check("the other way round", bench("us,ru", 2, slow).type("hello ", 1), "1:6:hello ")
check_instant("and while typing", bench("us,ru", 2).type("should ", 1), 1, "should")
check("with a comma glued on", bench("us,ru", 2, slow).type("hello, ", 1), "1:7:hello, ")
check("a shell command", bench("us,ru", 2).type("sudo ", 1), "1:3:sud")

-- Right layout: hands off.
check("English in English", bench("us,ru", 1).type("hello, world. it's a nice day, isn't it? ls -la ~/src ", 1), "")
check("Russian in Russian", bench("us,ru", 2).type("привет, мир. это хороший день, не так ли? её ёж ", 2), "")
check("an address", bench("us,ru", 1).type("github.com/user/repo user@example.com ", 1), "")
check("names nobody knows", bench("us,ru", 1).type("zxcvb qwrtp wqxzv ", 1), "")
check("an abbreviation in capitals", bench("us,ru", 1, slow).type("LF ", 1), "")

-- Things that end the knowledge of where the text cursor is.
check("after a digit it is a code", bench("us,ru", 1).type("2ghbdtn ", 1), "")
check("a shortcut in the middle", bench("us,ru", 1).type("gh<ctrl+a>b ", 1), "")
check("the mouse moved", bench("us,ru", 1).type("gh<move>b ", 1), "")
check("a key held to repeat", bench("us,ru", 1).type("gh<hold>bdtn ", 1), "")
check("Backspace erases a key", bench("us,ru", 1, slow).type("ghbdtx<bs>n ", 1), "2:7:привет ")
check("a path", bench("us,ru", 1).type("/ghbdtn ", 1), "")

-- Taking a fix back.
check("Backspace after a fix while typing", bench("us,ru", 1).type("ntc<bs>", 1).type("cn nt", 1), "2:3:тес | 1:2:nt", "")
check("the same a second time: learned", bench("us,ru", 1).type("ntc<bs>", 1).type("cn ntc<bs>", 1).type("cn ", 1),
  "2:3:тес | 1:2:nt | 2:3:тес | 1:2:nt", "ntcn")
check("the mouse moved in a word: the rest is no word", bench("us,ru", 1).type("ghb<move>dtn ", 1), "")
check("Backspace after a fix at the end", bench("us,ru", 1).type("lf <bs>", 1), "2:3:да  | 1:2:lf", "lf")
check("a learned word is left alone", bench("us,ru", 1, { exceptions = { "ghbdtn" } }).type("ghbdtn ", 1), "")
check("another key first, and Backspace is just Backspace", bench("us,ru", 1).type("ntc", 1).type("т<bs>", 2), "2:3:тес")

-- The convert key.
check("Pause turns the word being typed", bench("us,ru", 1).type("hello<pause>", 1), "2:5:руддщ")
check("both Shifts do the same", bench("us,ru", 1).type("hello<shifts>", 1), "2:5:руддщ")
check("or the word just finished", bench("us,ru", 1).type("hello <pause>", 1), "2:6:руддщ ")
check("twice is back", bench("us,ru", 1).type("hello<pause><pause>", 1), "2:5:руддщ | 1:5:hello")

-- Keys pressed while a fix is being typed land inside it: the fix is typed
-- again with them at its end.
do
  local b = bench("us,ru", 1)
  b.auto = false
  b.type("ntcn ", 1)
  check("a fix is open", b, "2:3:тес")
  b.engine:done()
  check("typed again with the keys pressed meanwhile", b, "2:3:тес | 2:5:тест ")
  b.engine:done()
  check("and listening again after", b.type("ырщгдв ", 2), "2:3:тес | 2:5:тест  | 1:3:sho")
end
do
  local b = bench("us,ru", 1)
  b.auto = false
  b.type("ntcn", 1)
  b.engine:done()
  check("letters join the word", b, "2:3:тес | 2:4:тест")
  b.engine:done()
  b.auto = true
  check("which goes on unfixed", b.type("jdsq ", 1), "2:3:тес | 2:4:тест")
  check("and nothing more to do", b.type("vbh ", 1), "2:3:тес | 2:4:тест")
end
do
  local b = bench("us,ru", 1)
  b.auto = false
  b.type("ntcn", 1)
  b.engine:done()
  b.engine:done()
  b.auto = true
  check("Backspace takes the whole of it back", b.type("<bs>", 1), "2:3:тес | 2:4:тест | 1:3:ntc")
end
do
  local b = bench("us,ru", 1)
  b.auto = false
  b.type("ntc<bs>", 1)
  b.engine:done()
  check("an erasing key meanwhile: hands off", b, "2:3:тес")
end
do
  local b = bench("us,ru", 1)
  b.auto = false
  for _, code in ipairs({ 57, 28 }) do b.engine:key(code, 1) b.engine:key(code, 0) end
  b.engine:key(54, 1)
  b.engine:key(54, 1)  -- the input method passing on the key that set the fix off
  for _, code in ipairs({ 10, 11, 9, 9 }) do b.engine:key(code, 1) b.engine:key(code, 0) end
  b.engine:key(54, 0) b.engine:key(54, 0)
  b.engine:done()
  check("the fix's own keys are not the typist's", b, "2:3:тес")
end

-- The input method passes the fix's own Backspace on late, after the fix.
do
  local b = bench("us,ru", 1)
  b.type("ntc", 1)
  b.engine.settling = 1
  b.type("<bs>", 1)
  check("a Backspace just after a fix is the fix's own", b, "2:3:тес")
  b.engine.settling = nil
  check("a later one takes it back", b.type("<bs>", 1), "2:3:тес | 1:2:nt")
end

-- With the events' own clock: a key typed by a program (time 0) is nobody's,
-- and the input method's second copy of a key, same time, is dropped even
-- when it comes after the key went up or after the fix ended.
do
  local b = bench("us,ru", 1)
  b.auto = false
  local e, clock = b.engine, 1000
  local function real(code, late)
    clock = clock + 10
    e:key(code, 1, clock) e:key(code, 1, clock)
    e:key(code, 0, clock + 5)
    if not late then e:key(code, 0, clock + 5) end
    return clock + 5
  end
  real(57) real(28) real(54)          -- ntc, in layout 1
  check("timed: a fix is asked for", b, "2:3:тес")
  e:key(9, 1, 0) e:key(9, 0, 0) e:key(22, 1, 0) e:key(22, 0, 0)   -- the fix's own keys
  local late = real(57, true)         -- n, pressed while the fix is typed
  e:done(80)
  e:key(57, 0, late)                  -- its second copy, after the fix ended
  check("timed: the key is typed again once", b, "2:3:тес | 2:4:тест")
  e:key(22, 1, 0) e:key(22, 0, 0)     -- the repair's Backspace, passed on late
  e:done(80)
  check("timed: a program's Backspace takes nothing back", b, "2:3:тес | 2:4:тест")
end

-- The input method passes every key on, so each arrives twice.
do
  local b = bench("us,ru", 1)
  for _, code in ipairs({ 57, 28, 54 }) do
    b.engine:key(code, 1) b.engine:key(code, 1) b.engine:key(code, 0) b.engine:key(code, 0)
  end
  check("echoed keys count once", b, "2:3:тес")
end

-- Other languages and scripts.
check("Greek with an accent key", bench("us,gr", 1, slow).type("καλημέρα ", 2), "2:10:καλημέρα ")
check_instant("Greek while typing", bench("us,gr", 1).type("καλημέρα ", 2), 2, "καλημέρα")
check("Hebrew", bench("us,il", 1, slow).type("שלום ", 2), "2:5:שלום ")
check_instant("Arabic", bench("us,ara", 1).type("مرحبا ", 2), 2, "مرحبا")
check_instant("Ukrainian", bench("us,ua", 1).type("привіт ", 2), 2, "привіт")
check_instant("German from US: only where the keys differ", bench("us,de", 1).type("zwischen ", 2), 2, "zwischen")
check("German in German", bench("us,de", 2).type("zwischen zwei jahren ", 2), "")
check("three layouts", bench("us,ru,de", 1, slow).type("привет ", 2).type("yes ", 1), "2:7:привет  | 1:4:yes ")
check("Russian and Ukrainian share most keys", bench("ru,ua", 1).type("привіт ", 2), "2:7:привіт ")

-- The monitoring is told of a miss: a word erased, the layout switched by
-- hand, and typed again.
do
  local b = bench("us,ru", 1).type("fps <bs><bs><bs><bs>", 1)
  b.on = 2
  b.type("азы ", 2)
  count = count + 1
  local got = table.concat(b.notes, " ")
  if got ~= "word switch:fps>азы word" then
    failed = failed + 1
    print("FAIL a miss is noted\n  got:  " .. got)
  end
end

-- The monitoring is told of a fix repaired by hand: text erased soon after
-- the fix, with the fix and what was typed in its place.
do
  local b = bench("us,ru", 1)
  local told = {}
  b.engine.note = function(event, data)
    if event == "erased" or event == "after" then
      told[#told + 1] = event .. ":" .. tostring(data.fix or data.word) .. ":" .. tostring(data.gap or "")
    end
  end
  local clock = 1000
  local key = b.engine.key
  b.engine.key = function(self, code, state)
    clock = clock + 10
    return key(self, code, state, clock)
  end
  b.type("ghbdtn ", 1)
  b.type("<bs><bs>ты ", 2)
  count = count + 1
  local got = table.concat(told, " ")
  if not got:match("^erased:прив:%d+ after:ты:$") then
    failed = failed + 1
    print("FAIL a repair is noted\n  got:  " .. got)
  end
end

-- A layout with no language model is never switched to or from.
check("no model, no fix", bench("us,by", 2).type("hello ", 1), "")

print(string.format("%d checks, %d failed", count, failed))
os.exit(failed == 0 and 0 or 1)
