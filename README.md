# Twilight

Your Omarchy theme follows the sun: a day theme from sunrise, a night theme from
sunset. Twilight never yanks the desktop out from under you. When a switch falls
due during a game, a video, anything fullscreen or while you share your
screen, it waits, and otherwise it switches the moment you pause.

## What it does

- **Switches at sunrise and sunset**, or at fixed times you set, with an offset
  of up to three hours either side of the sun.
- **Doesn't interrupt.** A switch that falls due waits while an app keeps the
  screen awake (Steam during a game, a video player), a window is fullscreen,
  or you're sharing or recording your screen, and then happens as soon as you
  step away for a minute. If you're just working, it waits at most 20
  minutes. Right after login or waking from sleep it switches at once, since
  the screen just came back. Turn off *Wait for games, fullscreen and sharing*
  to switch on the minute.
- **Respects your choices.** Switch to day or night by hand and it stays until
  the next sunrise or sunset. Pick a theme that isn't one of your pair and
  Twilight stands aside until you pick one of them again.
- **Knows where you are without asking the internet.** It uses the location
  pinned in Omarchy Weather, or else your time zone's reference city from the
  system's tzdata, which is close enough for sunrise. Polar day and night fall
  back to the fixed times.
- **Wallpapers for both themes.** The panel shows each theme's wallpapers;
  click one to use it, even for the theme that isn't on screen yet. Add
  pictures from anywhere with **+**: they're copied into
  `~/.config/omarchy/backgrounds/<theme>/`, so Omarchy's own background
  switcher sees them too.
- **Cycles wallpapers** if you like, at each login or every 30 minutes to 4
  hours, and like a theme switch it never changes one during a game or
  fullscreen.
- **Runs your scripts** after each switch, for apps Omarchy doesn't theme (see
  [Hooks](#hooks)).
- **Catches up** after sleep, a clock change or a shell restart.
- Lives entirely in the Omarchy shell: no systemd units, no scripts in your
  session, no timers when nothing is due.

## Install

```bash
omarchy plugin add https://github.com/daejey/omarchy-twilight --enable
omarchy bar put daejey.twilight --section right
```

On first run Twilight takes the theme on screen as one half of the pair (a dark
theme becomes the night theme) and picks a stock theme for the other. It
doesn't switch to that pair until the next sunrise or sunset, so there's time to
click the icon in the bar and change either.

If you used darkman or another day/night switcher, turn it off first: two
schedulers changing one theme will fight.

## Use

The bar shows a sun or a moon for what's on screen, and a sunrise or sunset
while a switch is waiting for you. It is dimmed while auto switch is off.

- **Left click** opens the panel: today's day on a 24-hour line, auto switch,
  the theme for each half of the day, switch now, the schedule, *Wait for
  games, fullscreen and sharing*, and the wallpapers.
- **Middle click** flips between day and night until the next change.
- **Right click** turns auto switch on or off.

From a terminal or a keybinding:

```bash
omarchy-shell daejey.twilight status          # JSON: what it's doing and why
omarchy-shell daejey.twilight toggle          # auto switch on/off (also: enable, disable)
omarchy-shell daejey.twilight day             # day until the next change (also: night, flip)
omarchy-shell daejey.twilight setDay "White"  # choose a theme (also: setNight)
omarchy-shell daejey.twilight cycle           # wallpaper cycling on/off
omarchy-shell daejey.twilight nextWallpaper   # next wallpaper now
omarchy-shell daejey.twilight.panel toggle    # open or close the panel
```

### Omarchy menu (optional)

Plugins can't add rows to the Omarchy menu themselves. To get a *Day/Night
Theme* submenu, add these to `~/.config/omarchy/extensions/omarchy-menu.jsonc`
and run `omarchy menu refresh`:

```jsonc
"trigger.toggle.twilight": {"icon":"󰖨","label":"Day/Night Theme","description":"Switch between a day and a night theme at sunrise and sunset"},
"trigger.toggle.twilight.on": {"icon":"󰔡","label":"Auto Switch On","when":"[[ $(omarchy-shell daejey.twilight isEnabled) != true ]]","action":"omarchy-shell daejey.twilight enable"},
"trigger.toggle.twilight.off": {"icon":"󰨙","label":"Auto Switch Off","when":"[[ $(omarchy-shell daejey.twilight isEnabled) == true ]]","action":"omarchy-shell daejey.twilight disable"},
"trigger.toggle.twilight.to-day": {"icon":"󰖙","label":"Switch to Day","when":"[[ $(omarchy-shell daejey.twilight status | jq -r .showing) != day ]]","action":"omarchy-shell daejey.twilight day"},
"trigger.toggle.twilight.to-night": {"icon":"󰖔","label":"Switch to Night","when":"[[ $(omarchy-shell daejey.twilight status | jq -r .showing) != night ]]","action":"omarchy-shell daejey.twilight night"},
"trigger.toggle.twilight.set-day": {"icon":"󰸌","label":"Set Day Theme","action":"$HOME/.config/omarchy/plugins/daejey.twilight/bin/twilight-pick day"},
"trigger.toggle.twilight.set-night": {"icon":"󰸌","label":"Set Night Theme","action":"$HOME/.config/omarchy/plugins/daejey.twilight/bin/twilight-pick night"}
```

### Hooks

After each switch it makes, Twilight runs Omarchy's hook runner for the name
`twilight`: `~/.config/omarchy/hooks/twilight` and every file in
`~/.config/omarchy/hooks/twilight.d/`, with three arguments: `day` or `night`,
the theme, and why it switched (`scheduled`, `idle`, `waited`, `grace`,
`changed`, `manual`). All hooks together get 30 seconds. For example,
`~/.config/omarchy/hooks/twilight.d/10-kitty`:

```bash
#!/bin/bash
# Match a program Omarchy doesn't theme to the half of the day.
[[ $1 == night ]] && mode=dark || mode=light
some-app --set-mode "$mode"
```

Omarchy's own `theme-set` hook still runs for every theme change, by Twilight
or anyone else; `twilight` runs only for Twilight's switches and knows day from
night.

### How it knows you're sharing

Screen sharing from a browser or a call app, and recorders like OBS, go
through the desktop portal, which Hyprland announces as it starts and stops.
Omarchy's own screen recorder doesn't, so when a switch is due Twilight also
asks `omarchy-capture-screenrecording --status`. A screenshot counts for the
moment it takes. Sharing that started before the shell did is missed until it
stops and starts again.

## Limits

- **Choosing a wallpaper for the theme that isn't on screen** writes the file
  Omarchy keeps for each theme's last wallpaper,
  `~/.local/state/omarchy/theme-backgrounds/<theme>`. Omarchy treats that file
  as its own, not as a public interface, so a future Omarchy version could
  change it; the wallpaper would then fall back to the theme's first one.
  Everything else uses Omarchy's commands (`omarchy-theme-bg-set`,
  `omarchy-theme-bg-next`).
- **A theme of your own with the same name as a stock theme**: Omarchy merges
  the two folders; the panel shows the wallpapers of yours.
- **Screen sharing that started before the shell did** isn't seen until it
  stops and starts again.

## Dependencies

Omarchy 4.6 or later with shell plugin support. It uses `omarchy-theme-set`,
`omarchy-shell`, `omarchy-theme-bg-set`, `omarchy-theme-bg-next`,
`omarchy-file-select`, `omarchy-hook`, `omarchy-capture-screenrecording`, `timeout`, `bash`, `awk`, `sed` and `timedatectl`, all part of a stock
Omarchy install. The optional menu rows also use `jq`.

## Privacy

Twilight makes no network requests. Sunrise and sunset are computed locally.

## Files

- `~/.config/omarchy/twilight.json`: your settings (safe to edit; changes apply live)
- `~/.local/state/twilight/state.json`: which sunrise or sunset it last
  handled, when the wallpaper last cycled, and the last eight switches
- `~/.config/omarchy/backgrounds/<theme>/`: pictures you added (Omarchy's
  folder; removing Twilight leaves them)

## Remove

```bash
omarchy plugin remove daejey.twilight
rm -rf ~/.config/omarchy/twilight.json ~/.local/state/twilight   # optional: forget settings
```

Then delete the menu rows if you added them.

## Develop

```bash
TZ=Europe/Copenhagen node --test tests/
tests/lint.sh                 # Qt 6 qmllint with Omarchy's settings
omarchy plugin validate .
```

All schedule and switching rules live in `Model.js` as pure functions, so the
tests cover them without a running shell.

## License

MIT
