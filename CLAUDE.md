# taoswitcher (Omarchy plugin `praxis-dev.taoswitcher`)

Fixes words typed in the wrong keyboard layout, like Punto Switcher. Keep
personal details out of code, tests and commits.

- `engine.lua`: the deciding part, free of Hyprland: takes key events, keeps
  the word being typed, judges it, asks for a fix through `act`. Tested with
  plain `lua` (`tests/engine.lua`)
- `taoswitcher.lua`: runs inside Hyprland, loaded with `hyprctl eval` by
  `bin/taoswitcher-load`. Listens to `input.keyboard.key`, feeds the engine,
  starts `bin/taoswitcher-fix` for a fix. Gone on the next config reload
- `bin/taoswitcher-load`: reads the layouts, builds the key table
  (`bin/taoswitcher-keymap`, cached in `~/.cache/taoswitcher`), loads the Lua
- `bin/taoswitcher-fix`: switches the layout, erases and types with `wtype`,
  then calls `taoswitcher.done(serial)`
- `TaoIcon.qml`: the icon, a taijitu of straight lines (a hexagon, the halves
  divided along two half-size hexagons), drawn as a shape (no font glyph)
- `Widget.qml`: the bar icon and panel; runs the loader at start, on a
  settings change and on `configreloaded`
- `models/<language>.lua`: built by `tools/build-models`; never edited by hand
- `tools/evaluate`: hit and mistake rates on word lists; run it before and
  after any change to the judging in `engine.lua`

## Facts found the hard way

- `input.keyboard.key` gives `(xkb keycode, 0, state)`. With fcitx5 holding
  the keyboard every key arrives twice (the key, then fcitx passing it on),
  and a held key repeats as release and press pairs. The engine drops a press
  of a key that is already down.
- `hl.dsp.send_key_state` types in layout 0 whatever layout is on, and after
  `wtype` ran it types by `wtype`'s keymap. It cannot retype a word; `wtype`
  does that. It is also no way to simulate typing in a test.
- `wtype`'s own keys come through the listener with small keycodes (9, 10,
  ...) that mean Escape, 1, 2 on a real keyboard. The engine is deaf
  (`busy`) from `act` until `done`.
- A fix takes about 80 ms and the typist does not wait: a key was pressed
  during about half of the fixes. Each such key puts one character somewhere
  among the fix's own, so afterwards the text ends in the fix's length plus
  one per key. The engine keeps those keys (codes from 24 up, `during`) and
  types the fix again with them at its end (`done`), up to three times.
- Hyprland's Lua has no layout-change and no mouse event. The layout is read
  from `hl.get_devices()` on each key; a pointer that moved since the last key
  stands for a click.
- `hyprctl --batch` does not take `--` in `switchxkblayout`.
- `hyprctl eval` returns only "ok" or an error; `hyprctl repl "return ..."`
  returns a value.
- To test against the live session, feed `taoswitcher.engine:key(code, state)`
  by `hyprctl eval` and type the same characters with `wtype`, with
  `taoswitcher.key` replaced by an empty function meanwhile.

## Rules

- Never fix while the session is locked or an input layer is open.
- Typed text is never written or logged, except a word in the exceptions
  file, and the monitoring record when the `monitor` setting is on (off by
  default; `tools/report` reads it).
- A change to `Widget.qml` reaches the running bar only with
  `omarchy-restart-shell`.
- No bind and no edit in `~/.config/hypr`.
- Every `Text` sets `textFormat: Text.PlainText`.
- Never edit `/usr/share/omarchy`.

## Checks

```bash
tests/run.sh
tools/evaluate us,ru 2 1 && tools/evaluate us,ru 1 1
omarchy-shell praxis-dev.taoswitcher state
hyprctl repl "return taoswitcher.status()"
```

`omarchy plugin validate` rejects the symlink in `~/.config/omarchy/plugins`;
run it on this folder.
