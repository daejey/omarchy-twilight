# Changelog

## 1.2.2 — 2026-12-13

From the marketplace review:

- If `~/.config/omarchy/backgrounds/<theme>` was a link to another folder, its
  pictures were offered for removal, and × deleted the file in that folder.
  Pictures in a linked folder still show, but only a real folder under
  `~/.config/omarchy/backgrounds/` has removable additions, and the helper
  checks this again before deleting anything.

## 1.2.1 — 2026-12-13

Found in a live test session, each one fixed and re-run live:

- The first screen capture after a shell restart (a screenshot will do) was
  remembered as still running, so every later switch waited for "screen
  sharing" that wasn't there. Hyprland reports each capture in an old and a new
  format, and the old format's "stopped" was being ignored.
- A switch could go ahead during a screen recording: the check for apps keeping
  the screen awake came back first, and the switch was decided before the
  recording check had answered. It now waits for both.
- Timed wallpaper cycling could run up to an hour late, because nothing woke
  Twilight for it between sunrise and sunset; it now changes on time (due
  14:38:26, changed 14:38:27). It also re-checks every half minute while a
  change is held, and waits for the desktop to settle after a start in every
  mode, not only "At login".
- The keyboard cursor on a wallpaper is now a clear ring (thicker on the one in
  use); before, the picture hid it.
- A first run no longer switches straight to the pair it picked (a stock theme
  you never chose, if you installed it on a dark theme in daylight): the first
  switch waits for the next sunrise or sunset.
- The header's countdown rounds to whole hours beyond two hours ("in 16 hours"),
  so it fits at night.

## 1.2.0 — 2026-12-13

- Waits while you share or record your screen, as it does for games and
  fullscreen: a theme flip in the middle of a call or a recording looks like a
  glitch to everyone watching. Portal screen sharing (browsers, call apps, OBS)
  is announced by Hyprland; Omarchy's own recorder is asked directly when a
  switch is due. Wallpaper cycling waits too. The switch is now *Wait for
  games, fullscreen and sharing*.
- The log says what a due switch waits for and when that changes
  (`twilight: night due, holding for steam`), and a switch that waited names
  it (`catppuccin-latte -> tokyo-night (idle, held 34 min for steam)`); held
  wallpaper changes too. Status adds `idle` and `waitingSince`.
- While auto switch is off, the schedule and *Wait for games, fullscreen and
  sharing* are dimmed and skipped by the keyboard, as Omarchy's Bluetooth panel
  does with its devices while the adapter is off; they stay in place so the
  panel doesn't move. The wallpaper interval dims the same way while cycling
  is off, instead of disappearing, and busy tiles use the same 50%. While auto
  switch is off the hint reads "Your pick stays until you choose again". The
  + tile says *Add wallpapers*; a switch after picking a theme reads "after you
  picked a new theme", like the other reasons. Wallpaper tiles have rounded pictures inset a little
  further, and the expanded grid fills the full width.
- README: a Limits section (the wallpaper file Omarchy keeps per theme, themes
  sharing a stock theme's name, sharing that began before the shell).
- Hooks: after each switch it makes, Twilight runs `omarchy-hook twilight` with
  `day`/`night`, the theme and the reason, limited to 30 seconds; their output
  goes to the shell log.

## 1.1.0 — 2026-12-13

- Wallpapers for both themes in the panel, as thumbnails: click one to use it
  for that theme (straight away if it's on screen, otherwise the next time it
  comes up). **+** adds pictures from anywhere through the file chooser; they
  are copied into `~/.config/omarchy/backgrounds/<theme>/`, so Omarchy's own
  background switcher and `omarchy theme bg next` see them too. **×** removes
  one you added. The thumbnails fill the panel's width in one row that always
  includes the wallpaper in use; *Show all* opens the full grid.
- Cycle wallpapers at login, or every 30 min, 1 h, 2 h or 4 h, through the
  theme on screen. "At login" follows Hyprland's instance signature, so a shell
  restart doesn't count. Holds while an app keeps the screen awake or a window
  is fullscreen, and a fresh theme keeps its wallpaper for a full interval.
- Each switch is logged (`twilight: night -> day (idle, held 14 min)`) and the
  last eight are kept in the state file; the panel shows the last one and why.
- More compact panel: Auto switch is a labelled switch in the header, as in
  Omarchy's own panels; Cycle wallpapers and Don't interrupt are one-line
  rows, and Don't interrupt moved under Schedule. Wallpaper rows hold four
  pictures and a narrow + tile. The
  sunrise/sunset offset fields fill their column.
- Clearer wording, following common switch-label guidance (say what *on*
  does, in positive words; explain only when the label isn't enough): *Don't
  interrupt* is now *Wait for games and fullscreen*, without a note. While auto
  switch is off, the header says when the sun next turns instead of repeating
  "off" beside the switch, so it keeps its shape.
- Keyboard: arrows move one highlight through every control (the first
  press shows it), Return/Space use it, Delete removes a picture you added;
  hovering moves the same highlight, as in Omarchy's panels. Return or Escape
  in a number or time field goes back to the highlight. Cursor moves are pure
  functions in Model.js with tests.
- Wallpaper tiles use Omarchy's CursorSurface, with an accent ring on the one
  in use; + and × have tooltips; Show all is a button and a keyboard stop.
- Wording after a UI review: Day/Night buttons show which is on screen;
  "Your pick lasts until…"; "Auto switch"; "Sunrise and sunset"; "Sunrise
  offset (min)"; Danish corrections; no strings glued together in code.
- Fixes from a correctness review: a wallpaper remembered for the theme not
  on screen is stored in Omarchy's own (staged) form, so Omarchy's "next"
  continues from it instead of restarting; the wallpaper list refreshes once
  Omarchy has moved its link; a theme switch and a wallpaper change never run
  at once; remove only touches pictures directly in your folder; linked
  pictures can be picked; names with a tab or newline no longer break the
  list; a failing file chooser is reported; timed cycling also waits for the
  desktop to settle after login; a switch after a settings change is no
  longer logged as "after login".
- Fixed: turning auto switch back on discarded a theme picked by hand that
  period and switched straight back. A pick now lasts until the next boundary
  either way.
- New commands: `cycle`, `nextWallpaper`; `status` includes `cycle`,
  `cycleEvery`, `cycleHolding` and `lastSwitch`.

Verified: 35 model tests pass; `omarchy plugin validate` passes; qmllint
clean apart from the shell's import noise (it caught a property named `data`
that would have shadowed Item.data). `bin/twilight-wallpapers list` resolves
the staged current theme back to its own folder and refuses bad theme names
and removals outside your additions. The rebuilt shell loads it (status:
steady, no error). Observed in the journal: the 1.0.0 login switch at
2026-12-13 12:51:01.

Seen live (screenshots, light theme): the whole panel, wallpaper rows with the
chosen picture outlined, full-width offset fields, header switch.

Not yet seen live: Show all expanded, the dark theme, selecting and adding a
wallpaper, a cycle, a hold during a game, and the new log line.

## 1.0.0 — 2026-12-12

First release. Replaces a Python + systemd switcher (`theme-daynight`) with a
shell plugin. The design combines the best of the existing marketplace switchers
(mehiel.darky, acrogenesis.theme-scheduler, codefriendly.nightman) and adds
behavior none of them has.

- Day and night themes switched at sunrise/sunset (with ±180 min offsets) or at
  fixed times. Polar day/night and an unknown location fall back to fixed times.
- Doesn't interrupt: a due switch holds while an app keeps the screen awake or a
  window is fullscreen. Otherwise it switches once you've been idle for 60 s,
  within 3 min of login or resume, or after 20 min at most.
- A manual pick lasts until the next boundary. A theme outside the pair makes
  Twilight stand aside.
- Location from the Omarchy Weather pin, else the time zone's tzdata
  coordinates. No network access.
- Bar widget and panel (24-hour line, theme pickers, switch now, schedule,
  Don't interrupt), plus shell commands and an optional Omarchy menu snippet.
- English and Danish.

Verified: `omarchy plugin validate` passes. 26 model tests pass. Tested live in
the running shell: the panel renders; a fake ScreenSaver inhibitor held a due
switch with the theme unchanged; atomic and truncating config writes are both
picked up. Fixed during testing: a truncated config read could reset settings,
and a leftover wait timestamp would have made the next switch skip waiting.

Not yet observed live: an actual theme change by the scheduler, the idle-path
switch, and the fullscreen hold.
