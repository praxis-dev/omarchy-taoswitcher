# taoswitcher for Omarchy

You look up from the keyboard and the line reads `ghbdtn` where you meant
`привет`. taoswitcher notices the word is in the wrong keyboard layout, erases
it, types it again in the right one and switches the layout, the way Punto
Switcher does on Windows. It works in every app, for every layout pair set up
in Hyprland, and knows 46 languages.

- A word is fixed while you type it, usually at the third or fourth letter,
  or at its end when it is short or needs the whole word to be sure.
- One- and two-letter words just before it follow: `z levf.` becomes
  `я думаю`.
- **Backspace right after a fix takes it back**, and that word is never fixed
  again (the list is `~/.config/taoswitcher/exceptions`, one word per line).
- **Both Shift keys together, or Pause**, turn the word being typed, or the one
  just finished, into the next layout by hand.
- A bar icon, the yin and yang mark drawn as a hexagon, turns it on and off. It is dim while off.

## Install

```bash
omarchy plugin add https://github.com/praxis-dev/taomarchy-taoswitcher --enable
```

Needs Omarchy 4 with its shell on Hyprland 0.57 or later, two or more layouts
in `kb_layout`, and `wtype`, `jq`, `python3` and `libxkbcommon`, which Omarchy
ships. Nothing in `~/.config/hypr` is edited and nothing runs as root.

## Use

- Click the icon: a panel with the switch and the layouts with the language
  each is read as. Enter flips the switch.
- Right-click the icon: on or off at once.

```bash
omarchy-shell praxis-dev.taoswitcher flip    # on or off, for a keybinding
omarchy-shell praxis-dev.taoswitcher state   # as JSON
omarchy-shell praxis-dev.taoswitcher reload  # after editing the exceptions
```

## Settings

In the bar's widget settings, or with `omarchy bar set praxis-dev.taoswitcher <key> <value> --json`:

| Key | Default | Meaning |
|-----|---------|---------|
| `enabled` | `true` | The switch |
| `instant` | `true` | Fix a word while it is typed; `false`: only when it is finished |
| `exclude` | `"keepassxc"` | Apps left alone: parts of window classes, comma separated |
| `monitor` | `false` | Keep a record of fixes and misses, with their text, for `tools/report`, see below |

### Monitoring

With `monitor` on, taoswitcher keeps a record of what it does in
`~/.local/state/taoswitcher/monitor.jsonl` (readable by you alone):

- words, as counts per app and nothing else;
- each fix and each fix taken back, with the text;
- each fix typed again because a key was pressed while it was typed, and how
  long the fix took;
- each fix repaired by hand: text erased within 15 seconds of a fix, with the
  fix and the word typed in its place;
- each miss, a word you erased and typed again after switching the layout by
  hand, with what was typed;
- with all of these except the counts, the window's class and the first 60
  characters of its title, to tell one web page or chat from another;
- at each start, the version of taoswitcher, so the record of one version can
  be compared with the next.

It is made to stay on: an ordinary word costs no write to the disk, the
record starts again by itself with the bar, and once it has grown past 1 MB
it is packed away next to itself as `monitor-<date>.jsonl.gz`, of which the
newest 24 are kept. `tools/report [hours] [app]` sums it all up per app and
per version. The files are yours to delete.

## What it leaves alone

- Anything typed while the session is locked, or into a menu, prompt or panel
  of the shell (password prompts are among them).
- A word next to a digit or glued to `_ @ / \ = - :` and the like: codes,
  paths, addresses.
- A word typed after the mouse moved, after a shortcut, an arrow key or a key
  held to repeat: the text cursor may be anywhere then.
- A line already sent with Enter: only the layout is switched, for the next one.
- Two- and three-letter words in capitals.
- A layout with no dictionary (the panel says which).

It cannot tell a password field inside an app from any other field. A password
that reads as nonsense in the layout that is on and as the start of a word in
the other one would be "fixed"; list such apps in `exclude`.

## Languages

Arabic, Armenian, Bengali, Bosnian, Bulgarian, Catalan, Croatian, Czech,
Danish, Dutch, English, Estonian, Finnish, French, Georgian, German, Greek,
Hebrew, Hindi, Hungarian, Icelandic, Italian, Kazakh, Latvian, Lithuanian,
Macedonian, Norwegian, Persian, Polish, Portuguese, Romanian, Russian, Serbian
(Cyrillic and Latin), Slovak, Slovenian, Spanish, Swedish, Albanian, Tamil,
Telugu, Thai, Turkish, Ukrainian, Urdu, Vietnamese. Accents typed with a dead
key (Greek, French, Spanish) are understood.

Two layouts of different scripts are told apart almost always. Two Latin
layouts (US and German, say) differ in a few keys, so only words that use
those keys can be fixed. Armenian and Kazakh have small dictionaries. Chinese,
Japanese and Korean are typed through an input method and are not covered;
Belarusian has no dictionary yet.

Measured on the 30,000 most common words of each language, Russian typed with
the US layout on: 98% of words fixed, 92% of them while typing, at letter 3.5
on average; words in the right layout "fixed" by mistake: 0.01%.
`tools/evaluate` repeats the measurement for any pair.

## How it works

Hyprland is the one place that sees every key. The plugin loads
`taoswitcher.lua` into Hyprland's own Lua, where it listens to key events and
hands them to `engine.lua`. The engine keeps the keys of the word being typed
and reads them in each layout: is it a known word, does one of the common
words start like this, has this sequence of three letters ever been seen in
the language. When another layout wins, `bin/taoswitcher-fix` switches the
layout and types the word again with `wtype`.

Typed text stays in memory for the word being typed and goes nowhere. No
network, no log; the only thing written is a word whose fix you took back,
unless you turn monitoring on.

## Tests

```bash
tests/run.sh
tools/evaluate us,ru 2 1     # Russian words typed with the US layout on
```

## License

Code: MIT, see `LICENSE`. The language data in `models/` is derived from
[FrequencyWords](https://github.com/hermitdave/FrequencyWords) by Hermit Dave
(word counts from OpenSubtitles 2018) and is under CC BY-SA 4.0;
`tools/build-models` rebuilds it.
