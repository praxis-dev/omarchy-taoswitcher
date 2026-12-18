-- The part of taoswitcher that decides. It is told every key that goes down
-- and up, keeps the keys of the word being typed, and judges whether that
-- word makes sense in the keyboard layout that is on or in another one. When
-- another one wins it asks, through `act`, for the word to be erased and
-- typed again in that layout.
--
-- Nothing here touches Hyprland, so it runs under plain `lua` for the tests.
-- taoswitcher.lua is the part that lives inside Hyprland and feeds it.

local Engine = {}
Engine.__index = Engine

-- One character of UTF-8 text.
local CHAR = "[%z\1-\127\194-\253][\128-\191]*"

Engine.defaults = {
  -- Fix a word while it is being typed. Off: only when it is finished.
  instant = true,
  -- The fewest letters a word needs before it is fixed while being typed.
  instant_letters = 3,
  -- A known word of the layout that is on gives way to a word of another
  -- layout only when that one is this many times more common.
  ratio = 30,
  -- Words of two or three letters are fixed only into a word this common.
  short_rank = 5000,
  -- One- and two-letter words before a fixed word follow it into the other
  -- layout when they are this common there ("z" before a Russian word: "я").
  carry_rank = 500,
  carry_words = 3,
  -- For the monitoring only: erasing that starts within this many
  -- milliseconds of a fix is recorded as a repair of that fix.
  repair_ms = 15000,
  -- How common every three-letter sequence of the word must be in the other
  -- layout's language (1 rare .. 9 very common), and how rare the rarest one
  -- must be in the language of the layout that is on (0 is never seen).
  -- For a finished word:
  alt_worst = 2,
  cur_worst = 0,
  margin = 2.5,
  -- For a word still being typed, where a wrong guess is more annoying:
  instant_alt_worst = 4,
  instant_cur_worst = 0,
  instant_margin = 2,
}

-- Which language is typed with which XKB layout. Where a layout serves
-- several languages or scripts, the one whose letters the layout really has
-- is taken (see pick_models).
Engine.languages = {
  us = { "en" }, gb = { "en" }, au = { "en" }, ie = { "en" }, nz = { "en" }, za = { "en" },
  ru = { "ru" }, ua = { "uk" }, bg = { "bg" }, mk = { "mk" }, rs = { "sr-cyrl", "sr" }, me = { "sr", "sr-cyrl" },
  kz = { "kk" }, de = { "de" }, at = { "de" }, ch = { "de", "fr" }, fr = { "fr" }, be = { "fr", "nl" },
  ca = { "fr", "en" }, es = { "es", "ca" }, latam = { "es" }, pt = { "pt" }, br = { "pt" }, it = { "it" },
  nl = { "nl" }, pl = { "pl" }, cz = { "cs" }, sk = { "sk" }, hu = { "hu" }, ro = { "ro" }, md = { "ro" },
  hr = { "hr" }, si = { "sl" }, ba = { "bs" }, al = { "sq" }, se = { "sv" }, no = { "no" }, dk = { "da" },
  fi = { "fi" }, is = { "is" }, ee = { "et" }, lv = { "lv" }, lt = { "lt" }, tr = { "tr" }, gr = { "el" },
  il = { "he" }, ara = { "ar" }, eg = { "ar" }, sa = { "ar" }, iq = { "ar" }, sy = { "ar" }, ma = { "ar", "fr" },
  dz = { "ar", "fr" }, ir = { "fa" }, af = { "fa" }, pk = { "ur" }, am = { "hy" }, ge = { "ka" },
  ["in"] = { "hi", "bn", "ta", "te", "ur", "en" }, bd = { "bn" }, th = { "th" }, vn = { "vi" },
}

local loaded = {}

-- A word of up to five letters is fixed while being typed only when one of
-- this many most common words of the other language begins with it.
Engine.start_words = 10000

-- Reads models/<language>.lua into the tables the judging uses.
function Engine.load_model(directory, language)
  local path = directory .. "/" .. language .. ".lua"
  if loaded[path] ~= nil then
    return loaded[path]
  end
  local chunk = loadfile(path)
  if not chunk then
    loaded[path] = false
    return false
  end
  local raw = chunk()
  local model = { language = raw.language, rank = {}, tri = {}, letters = {}, starts = {} }
  local place = 0
  for word in raw.words:gmatch("%S+") do
    place = place + 1
    model.rank[word] = model.rank[word] or place
    -- How the common words begin, by their first three to five letters.
    if place <= Engine.start_words then
      for length = 3, 5 do
        local stop = utf8.offset(word, length + 1)
        if not stop then
          break
        end
        model.starts[word:sub(1, stop - 1)] = true
      end
    end
  end
  for trigram, level in raw.trigrams:gmatch("(" .. CHAR:rep(3) .. ")(%d)") do
    model.tri[trigram] = level + 0
  end
  for letter in raw.letters:gmatch(CHAR) do
    model.letters[#model.letters + 1] = letter
  end
  loaded[path] = model
  return model
end

-- The model of each layout of the keymap, or false where no language fits:
-- the candidate whose most common letters the layout can type.
function Engine.pick_models(keymap, directory)
  local models = {}
  for g, layout in ipairs(keymap.layouts) do
    local typed = {}
    for _, levels in pairs(keymap.groups[g] or {}) do
      for _, cell in pairs(levels) do
        if cell then
          typed[cell[2]] = true
        end
      end
    end
    local best, best_cover = false, 0.7
    for _, language in ipairs(Engine.languages[layout] or {}) do
      local model = Engine.load_model(directory, language)
      if model then
        local seen, hit = 0, 0
        for i = 1, math.min(20, #model.letters) do
          seen = seen + 1
          if typed[model.letters[i]] then
            hit = hit + 1
          end
        end
        if seen > 0 and hit / seen > best_cover then
          best, best_cover = model, hit / seen
        end
      end
    end
    models[g] = best
  end
  return models
end

-- How well a run of letters fits a language: the level of its rarest
-- three-letter sequence (0 when one was never seen) and the mean level.
local function score(model, letters, closed)
  local tri = model.tri
  local a, b = "^", letters[1]
  local worst, sum, count = 9, 0, 0
  for i = 2, #letters + (closed and 1 or 0) do
    local c = letters[i] or "$"
    local level = tri[a .. b .. c] or 0
    if level < worst then
      worst = level
    end
    sum, count = sum + level, count + 1
    a, b = b, c
  end
  if count == 0 then
    return 0, 0
  end
  return worst, sum / count
end
Engine.score = score

-- options:
--   keymap      table printed by bin/taoswitcher-keymap
--   models      per layout, from pick_models
--   layout()    the layout that is on, counted from 1
--   pointer()   anything that changes when the mouse pointer moves
--   act(a)      carry out a fix: a.backspaces, a.text, a.layout (from 1)
--   learn(w)    called with a word the user took a fix back for
--   exceptions  words never to fix, as a list
--   config      overrides of Engine.defaults
function Engine.new(options)
  local self = setmetatable({}, Engine)
  self.km = options.keymap
  self.models = options.models
  self.layout = options.layout
  self.pointer = options.pointer or function() return "" end
  self.act = options.act
  self.learn = options.learn or function() end
  -- note(event, data): told what happens, for the monitoring. Off: nothing.
  self.note = options.note
  -- What Backspace is erasing, kept across resets: a word erased and typed
  -- again after a switch by hand is a word taoswitcher missed.
  self.erasing = { run = 0 }
  self.cfg = setmetatable(options.config or {}, { __index = Engine.defaults })
  self.exceptions, self.exception_prefix = {}, {}
  for _, word in ipairs(options.exceptions or {}) do
    self:except(word, true)
  end

  -- Keys that are a letter in at least one layout make up words. A key that
  -- is a sign in every layout ends a word.
  self.letter_key, self.convert_key = {}, {}
  for _, group in ipairs(self.km.groups) do
    for code, levels in pairs(group) do
      for level = 1, 2 do
        if levels[level] and levels[level][3] then
          self.letter_key[code] = true
        end
      end
    end
  end

  self.down, self.held = {}, {}
  self.presses = 0
  self.seen = {}
  self.strikes = {}
  self.enabled = true
  self.busy = false
  self.group = nil
  self.where = self.pointer()
  self:reset()
  return self
end

-- Forget what was typed: the text cursor may be anywhere now.
function Engine:reset()
  self.tok = {}        -- keys of the word being typed, each { code, level }
  self.carry = {}      -- the short words just before it, each a list of keys
  self.locked = false  -- this word is left alone
  self.fixed = nil     -- the fix just made, which Backspace takes back
  self.last = nil      -- the word just finished, for the convert key
  self.undone = false  -- a fix of this word was taken back
  self.watch = nil     -- the next word is typed in place of text erased after a fix
  self.shifts = 0
end

-- Leave the word being typed alone, e.g. after a key was held to repeat.
function Engine:spoil()
  self.locked = true
  self.carry = {}
  self.fixed = nil
end

function Engine:except(word, quiet)
  if word == "" or self.exceptions[word] then
    return
  end
  self.exceptions[word] = true
  local prefix, count = "", 0
  for char in word:gmatch(CHAR) do
    prefix, count = prefix .. char, count + 1
    if count >= 2 then
      self.exception_prefix[prefix] = true
    end
  end
  if not quiet then
    self.learn(word)
  end
end

-- What the keys give in layout g: the text, and its word (the letters from
-- the first to the last one, in lower case) when nothing but letters is in
-- between. Nil when a key gives nothing in that layout. An accent key (a
-- dead key) and the letter after it count as the one letter they make.
function Engine:view(keys, g)
  local group = self.km.groups[g]
  local compose = self.km.compose and self.km.compose[g] or {}
  local chars, lower, letter = {}, {}, {}
  local count, accent = 0, nil
  for _, key in ipairs(keys) do
    local cell = group[key[1]]
    cell = cell and cell[key[2]]
    if not cell or (accent and cell[4]) then
      return nil
    end
    if cell[4] then
      accent = cell[1]
    else
      local char, low = cell[1], cell[2]
      if accent then
        local made = compose[accent .. char]
        if not made then
          return nil
        end
        char, low, accent = made[1], made[2], nil
      end
      count = count + 1
      chars[count], lower[count], letter[count] = char, low, cell[3]
    end
  end
  if accent then
    return nil
  end
  local view = { text = table.concat(chars), lower = table.concat(lower), n = 0, upper = 0, count = count }
  local first, last
  for i = 1, count do
    if letter[i] then
      first, last = first or i, i
    end
  end
  if not first then
    return view
  end
  local clean = true
  for i = first, last do
    if not letter[i] then
      clean = false
    elseif chars[i] ~= lower[i] then
      view.upper = view.upper + 1
    end
  end
  view.n = last - first + 1
  view.open = last == count
  -- Prose has no sign glued to the front of a word that could be a letter
  -- in another layout, and only these behind it.
  view.proper = first == 1 and table.concat(chars, "", last + 1):match("^[,.;:'\"%]}>!?]*$") ~= nil
  if clean then
    view.letters = table.move(lower, first, last, 1, {})
    view.word = table.concat(view.letters)
  end
  return view
end

-- The layout the keys should have been typed in, or nil to leave them.
-- final: the word is finished; otherwise it is still being typed.
function Engine:judge(keys, g, final)
  local cfg, models = self.cfg, self.models
  local model = models[g]
  local cur = self:view(keys, g)
  if not model or not cur then
    return nil
  end
  if self.exceptions[cur.lower] or (not final and self.exception_prefix[cur.lower]) then
    return nil
  end
  local proper = cur.word and cur.proper
  local rank = proper and model.rank[cur.word]
  local cur_worst, cur_mean = 0, 0
  if proper then
    cur_worst, cur_mean = score(model, cur.letters, final or not cur.open)
  end

  local best, best_strength
  for h = 1, #self.km.groups do
    local other = h ~= g and models[h]
    local alt = other and self:view(keys, h)
    if alt and alt.word and alt.text ~= cur.text then
      local strength
      local alt_rank = other.rank[alt.word]
      if final then
        -- Short words in capitals are abbreviations.
        local abbreviation = alt.n <= 3 and alt.upper == alt.n
        if alt.n >= 2 and not abbreviation then
          if alt_rank then
            -- A known word gives way only to a word that needs no signs
            -- cut off its ends ("берут" is also ",then").
            local whole = alt.n == alt.count
            if (not rank or (whole and rank > alt_rank * cfg.ratio)) and (alt.n > 3 or alt_rank <= cfg.short_rank) then
              strength = 100 - alt_rank / 1e6
            end
          elseif not rank and alt.n >= 4 then
            local worst, mean = score(other, alt.letters, true)
            if worst >= cfg.alt_worst and cur_worst <= cfg.cur_worst and mean - cur_mean >= cfg.margin then
              strength = mean
            end
          end
        end
      elseif not rank and alt.open and alt.n >= cfg.instant_letters and (alt.n > 5 or other.starts[alt.word]) then
        local worst, mean = score(other, alt.letters, false)
        if worst >= cfg.instant_alt_worst and cur_worst <= cfg.instant_cur_worst
          and mean - cur_mean >= cfg.instant_margin then
          strength = mean
        end
      end
      if strength and (not best_strength or strength > best_strength) then
        best, best_strength = h, strength
      end
    end
  end
  return best
end

-- A short word before the fixed one goes along when it is a common word in
-- the target layout and not one in the layout it was typed in.
function Engine:follows(keys, g, target)
  local cur, alt = self:view(keys, g), self:view(keys, target)
  if not cur or not alt or not alt.word or alt.text == cur.text then
    return false
  end
  local alt_rank = self.models[target].rank[alt.word]
  local rank = cur.word and self.models[g] and self.models[g].rank[cur.word]
  return alt_rank ~= nil and alt_rank <= self.cfg.carry_rank and (not rank or rank > alt_rank * 10)
end

-- For the monitoring: what the keys read as in layout g.
function Engine:text(keys, g)
  local view = keys and self.km.groups[g] and self:view(keys, g)
  return view and view.text or ""
end

function Engine:tell(event, data)
  if self.note then
    self.note(event, data)
  end
end

-- Ask for a fix and stay deaf to its keys until done(). The typist's own
-- keys in that time are kept in `extra`: they land somewhere inside the fix.
function Engine:send(action, repair)
  self.busy = true
  self.sent = action
  self.rounds = repair and (self.rounds or 0) + 1 or 0
  -- The fix's own keys are counted from 9; a long text reaches the letters.
  self.extra = { off = (utf8.len(action.text) or #action.text) >= 14 }
  self.bdown, self.bshift = {}, self.held.shift or 0
  for code in pairs(self.down) do
    self.bdown[code] = true
  end
  self.act(action)
end

-- A key of the typist while a fix is being typed.
function Engine:during(code, state, modifier)
  local extra = self.extra
  if not extra or (not self.timed and (code < 24 or extra.off)) then
    return
  end
  if state == 0 then
    if self.bdown[code] and modifier == "shift" then
      self.bshift = math.max(0, self.bshift - 1)
    end
    self.bdown[code] = nil
    return
  end
  if self.bdown[code] then
    return
  end
  self.bdown[code] = true
  if modifier == "shift" then
    self.bshift = self.bshift + 1
  elseif modifier then
    if modifier ~= "ignore" then
      extra.bad = true
    end
  elseif self.km.special[code] and self.km.special[code] ~= "space" then
    extra.bad = true
  else
    extra[#extra + 1] = { code, self.bshift > 0 and 2 or 1 }
  end
end

-- Erase the word and type it again in layout `target`. term is the key that
-- ended the word, { code, level, kind }, or nil while it is being typed.
function Engine:fix(target, term, keys, with_carry)
  local g = self.group
  keys = keys or self.tok
  local old, new = {}, {}
  local function put(run, keep)
    local was, now = self:view(run, g), self:view(run, target)
    if not was or not (now or keep) then
      return false
    end
    old[#old + 1], new[#new + 1] = was.text, (now or was).text
    return true
  end

  if with_carry then
    local first = #self.carry + 1
    for i = #self.carry, 1, -1 do
      if not self:follows(self.carry[i], g, target) then
        break
      end
      first = i
    end
    for i = first, #self.carry do
      put(self.carry[i])
      old[#old + 1], new[#new + 1] = " ", " "
    end
  end
  if not put(keys) then
    return false
  end
  if term then
    if term.kind == "space" then
      old[#old + 1], new[#new + 1] = " ", " "
    else
      -- A sign the target layout does not have stays as it was typed.
      put({ term }, true)
    end
  end

  local old_text, new_text = table.concat(old), table.concat(new)
  local count = utf8.len(old_text) or #old
  local view = self:view(keys, g)
  self.fixed = { from = g, to = target, count = count, old = old_text, new = new_text,
    mid = term == nil, word = view and view.lower or "" }
  self.group = target
  self.carry = {}
  self.locked = true
  self:tell("fix", { from = g, to = target, old = old_text, new = new_text,
    how = self.manual and "by hand" or (term and "at the end" or "while typing") })
  -- For the monitoring: what is erased soon after is read against this fix.
  self.recent = { text = new_text, at = self.now }
  self:send({ layout = target, backspaces = count, text = new_text })
  return true
end

-- Backspace right after a fix: put back what was typed, and remember the word.
function Engine:undo(fixed)
  self.group = fixed.from
  self.locked = true
  self.carry = {}
  if fixed.mid then
    self.undone = true
    -- The Backspace also took the last key of the word.
    table.remove(self.tok)
  else
    self:except(fixed.word)
  end
  -- The Backspace has already erased one character, of the fixed text; the
  -- rest of that text goes and the original comes back without its last one.
  local keep = fixed.old:sub(1, (utf8.offset(fixed.old, -1) or 1) - 1)
  self:tell("undo", { from = fixed.from, to = fixed.to, old = fixed.old, new = fixed.new })
  self:send({ layout = fixed.from, backspaces = fixed.count - 1, text = keep, undo = true })
end

-- The convert key: the word being typed, or the one just finished, goes to
-- the next layout whatever the dictionaries say.
function Engine:convert()
  if self.busy or not self.enabled then
    return false
  end
  local g = self.layout()
  self.group = g
  local keys, term = self.tok, nil
  if #keys == 0 and self.last then
    keys, term = self.last.keys, self.last.term
  end
  if #keys == 0 then
    return false
  end
  local cur = self:view(keys, g)
  if not cur then
    return false
  end
  for step = 1, #self.km.groups - 1 do
    local target = (g - 1 + step) % #self.km.groups + 1
    local alt = self:view(keys, target)
    if alt and alt.text ~= cur.text then
      local last = self.last
      self.manual = true
      local done = self:fix(target, term, keys, false)
      self.manual = false
      if not done then
        return false
      end
      self.fixed = nil
      self.last = last
      return true
    end
  end
  return false
end

-- A word ended, by Space, Enter, Tab or a sign.
function Engine:finish(term)
  local keys, g = self.tok, self.group
  local target
  if #keys > 0 and not self.locked then
    target = self:judge(keys, g, true)
  end
  if self.undone and #keys > 0 then
    -- A Backspace right after a fix made while typing may be a slip of the
    -- finger put right: the word is learned the second time it happens.
    local view = self:view(keys, g)
    if view then
      self.strikes[view.lower] = (self.strikes[view.lower] or 0) + 1
      if self.strikes[view.lower] >= 2 then
        self:except(view.lower)
      end
    end
  end

  local short = #keys > 0 and #keys <= 2 and not self.locked
  if #keys > 0 then
    self:tell("word", { letters = #keys, fixed = (target or self.locked) and true or false })
    if self.watch then
      -- What the typist put in place of the text erased after a fix.
      self.watch = nil
      self:tell("after", { word = self:text(keys, g), to = g })
    end
    self.erasing.last = not target and not self.locked and { keys = keys, group = g } or nil
  end
  if target and term.kind == "enter" then
    -- The line is sent; what is left to do is the layout for the next one.
    self:tell("fix", { from = g, to = target, old = self:text(keys, g), new = self:text(keys, target), how = "after Enter" })
    self.group = target
    self:send({ layout = target, backspaces = 0, text = "" })
    self.carry = {}
  elseif target then
    self:fix(target, term, keys, true)
  elseif short and term.kind == "space" then
    self.carry[#self.carry + 1] = keys
    if #self.carry > self.cfg.carry_words then
      table.remove(self.carry, 1)
    end
  else
    self.carry = {}
  end

  self.last = #keys > 0 and { keys = keys, term = term } or nil
  self.tok = {}
  self.locked = false
  self.undone = false
end

-- Signs that glue words into names, paths and addresses: what follows one
-- is not a word of prose and is left alone.
local glue = {}
for sign in ("_@/\\=#$%&*+<>~^|:-"):gmatch(".") do
  glue[sign] = true
end

-- Every key event: code as XKB counts keys, state 0 for a key going up.
-- time is the event's own clock in milliseconds, when the caller has one: a
-- key typed by a program carries 0, and an input method passes each key on
-- as a second event with the same time, so with it the typist's keys are
-- told apart exactly. Returns true when a key press was taken as typing.
function Engine:key(code, state, time)
  if time then
    self.timed = true
    if time == 0 then
      return false
    end
    local id = time * 2048 + code * 2 + state
    local seen = self.seen
    for i = 1, #seen do
      if seen[i] == id then
        table.remove(seen, i)
        return false
      end
    end
    seen[#seen + 1] = id
    if #seen > 24 then
      table.remove(seen, 1)
    end
    self.now = time
  end
  local modifier = self.km.modifiers[code]
  if state == 0 then
    if self.busy then
      self:during(code, state, modifier)
    elseif self.down[code] then
      self.down[code] = nil
      if modifier then
        self.held[modifier] = math.max(0, (self.held[modifier] or 1) - 1)
      end
    end
    return false
  end
  -- While a fix is typed the keys seen are its own. A key that is already
  -- down is the input method passing that key on.
  if self.busy or self.down[code] or not self.enabled then
    if self.busy and self.enabled then
      self:during(code, state, modifier)
    end
    return false
  end
  if self.settling and not time and self.km.special[code] == "backspace" then
    -- Just after a fix: its own erasing, passed on late by the input method,
    -- and not the typist taking the fix back.
    return false
  end
  self.down[code] = true
  self.presses = self.presses + 1
  local held = self.held

  if modifier then
    if modifier ~= "ignore" then
      held[modifier] = (held[modifier] or 0) + 1
    end
    if modifier == "compose" or modifier == "caps" then
      self:spoil()
    elseif modifier == "shift" and held.shift == 2 and self.shifts == 1 then
      -- Both Shift keys together: the convert key of keyboards without Pause.
      self.shifts = 0
      self:convert()
    elseif modifier == "shift" then
      self.shifts = 1
    end
    return false
  end
  self.shifts = 0

  local special = self.km.special[code]
  local chord = (held.ctrl or 0) + (held.alt or 0) + (held.super or 0) > 0
  if special == "convert" then
    if not chord then
      self:convert()
    end
    return false
  end

  local where = self.pointer()
  if where ~= self.where then
    -- The pointer moved since the last key: a click may have put the text
    -- cursor somewhere else.
    self.where = where
    if #self.tok > 0 then
      -- In the middle of a word: more likely a brushed touchpad than a
      -- click. Either way the rest of this word is not a word of its own.
      self:spoil()
    else
      self:reset()
    end
  end
  if chord then
    self:reset()
    return false
  end

  local fixed, last = self.fixed, self.last
  self.fixed, self.last = nil, nil
  local erasing = self.erasing
  if special == "backspace" then
    if erasing.run == 0 then
      erasing.subject = #self.tok > 0 and { keys = table.move(self.tok, 1, #self.tok, 1, {}), group = self.group }
        or erasing.last
      erasing.after_fix = fixed and true or self.locked
      -- Erasing that starts soon after a fix most likely repairs what the
      -- fix left on the screen: the monitoring is told how soon, and which.
      local recent = self.recent
      local gap = recent and recent.at and self.now and self.now - recent.at
      erasing.gap = gap and gap >= 0 and gap <= self.cfg.repair_ms and gap or nil
      erasing.fix = erasing.gap and recent.text or nil
    end
    erasing.run = erasing.run + 1
    if fixed then
      self:undo(fixed)
    elseif #self.tok > 0 then
      table.remove(self.tok)
    else
      self:reset()
    end
    return true
  end

  local g = self.layout()
  if g ~= self.group and self.group then
    local subject = erasing.run > 0 and erasing.subject or nil
    self:tell("switch", { from = self.group, to = g, erased = erasing.run,
      typed = subject and self:text(subject.keys, subject.group) or "",
      meant = subject and self:text(subject.keys, g) or "",
      word = self:text(self.tok, self.group), gap = erasing.gap, fix = erasing.fix })
  elseif erasing.run >= 3 or (erasing.run > 0 and erasing.gap) then
    self:tell("erased", { count = erasing.run, after_fix = erasing.after_fix and true or false,
      gap = erasing.gap, fix = erasing.fix })
  end
  if erasing.run > 0 and erasing.gap then
    self.watch = true
  end
  erasing.run = 0
  if g ~= self.group then
    -- The layout was changed by hand, perhaps in the middle of the word.
    if #self.tok > 0 then
      self.locked = true
    end
    self.carry = {}
    self.group = g
  end
  if not self.km.groups[g] then
    self:reset()
    return false
  end

  if special == "space" then
    self:finish({ code, 1, kind = "space" })
    return true
  elseif special == "enter" or special == "tab" then
    self:finish({ code, 1, kind = "enter" })
    local was = self.last
    self:reset()
    self.last = was
    return true
  end

  local level = 1 + ((held.shift or 0) > 0 and 1 or 0) + ((held.level3 or 0) > 0 and 2 or 0)
  local cell = self.km.groups[g][code]
  cell = cell and cell[level]

  if self.letter_key[code] then
    if not cell then
      -- A dead key, or nothing on this level: the text is not ours to count.
      self:spoil()
      return true
    end
    self.tok[#self.tok + 1] = { code, level }
    if self.cfg.instant and not self.locked and #self.tok >= self.cfg.instant_letters then
      local target = self:judge(self.tok, g, false)
      if target then
        self:fix(target, nil, self.tok, true)
      end
    end
    return true
  end

  if cell then
    if cell[1]:match("^%d$") then
      -- A digit: this is a code, a size, a version, not a word.
      self:reset()
      self.locked = true
    else
      self:finish({ code, level, kind = "sign" })
      self.carry = {}
      self.locked = glue[cell[1]] or false
    end
    return true
  end

  self:reset()
  return false
end

-- Turned on or off. What was typed while it was off is not known.
function Engine:set_enabled(on)
  self.enabled = on
  self.down, self.held = {}, {}
  self:reset()
end

-- The fix asked for with act() has been typed.
function Engine:done(ms)
  local extra, sent = self.extra or {}, self.sent
  self.extra, self.sent = nil, nil
  self:tell("done", { ms = ms, keys = #extra + (extra.bad and 1 or 0), round = self.rounds })
  self.busy = false
  self.down, self.held = {}, {}
  self.where = self.pointer()
  if not sent or (#extra == 0 and not extra.bad) then
    return
  end
  -- Keys were pressed while the fix was typed. Each put one character in
  -- among the fix's own, so the text now ends in as many characters as the
  -- fix typed plus one for each key, in an order nobody knows: erase that
  -- many and type the fix and those keys again.
  local letters, more = true, {}
  for _, key in ipairs(extra) do
    local one = self.km.special[key[1]] == "space" and { text = " ", count = 1 } or self:view({ key }, sent.layout)
    if extra.bad or self.rounds >= 6 or not one or one.count ~= 1 then
      -- Given up: what is on the screen is not what was typed.
      self:tell("lost", { keys = #extra, count = self.rounds })
      self:reset()
      return
    end
    more[#more + 1] = one.text
    letters = letters and self.letter_key[key[1]] or false
  end
  local view = { text = table.concat(more) }
  local fixed = self.fixed
  if letters then
    for _, key in ipairs(extra) do
      self.tok[#self.tok + 1] = key
    end
    local was = fixed and fixed.mid and self:view(extra, fixed.from)
    if was then
      fixed.count, fixed.old, fixed.new = fixed.count + #extra, fixed.old .. was.text, fixed.new .. view.text
    else
      self.fixed = nil
    end
  else
    local group = self.group
    self:reset()
    self.group = group
  end
  self:send({ layout = sent.layout, backspaces = (utf8.len(sent.text) or #sent.text) + #extra,
    text = sent.text .. view.text, undo = true }, true)
end

return Engine
