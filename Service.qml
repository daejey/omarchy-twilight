import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import "Model.js" as Model

// Owns the schedule and every theme change Twilight makes. One per shell (a
// bar widget exists per monitor; the schedule must not). The rules themselves
// live in Model.js; this file gathers the facts they need and acts on them.
//
// Twilight acts on transitions only. A theme picked by hand stays until the
// next sunrise or sunset, and a theme outside the day/night pair is left alone
// entirely. When a switch falls due it does not yank the desktop out from
// under you: it holds while an app keeps the screen awake (a game, a video)
// or a window is fullscreen, and otherwise waits for a lull, at most 20 minutes.
Item {
  id: root

  property var shell: null
  property var manifest: null

  // ---------------------------------------------------------------- paths

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || home + "/.config"
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || home + "/.local/state"
  readonly property string configPath: configHome + "/omarchy/twilight.json"
  readonly property string stateDir: stateHome + "/twilight"
  readonly property string statePath: stateDir + "/state.json"
  readonly property string themeNamePath: stateHome + "/omarchy/current/theme.name"
  readonly property string weatherPath: stateHome + "/omarchy/settings/weather.json"

  function script(name) {
    return decodeURIComponent(String(Qt.resolvedUrl("bin/" + name)).replace(/^file:\/\//, ""))
  }

  // ---------------------------------------------------------------- facts

  property var config: Model.normalizeSettings(null)
  property var saved: Model.parseState("")
  property var themes: []
  property string currentTheme: ""
  property var weatherLocation: null
  property var zoneLocation: null
  readonly property var location: Model.pickLocation(weatherLocation, zoneLocation)

  property bool settingsLoaded: false
  property bool stateLoaded: false
  property bool themesLoaded: false
  property bool currentLoaded: false
  readonly property bool ready: settingsLoaded && stateLoaded && themesLoaded && currentLoaded

  property date now: new Date()
  readonly property var period: Model.periodAt(now, config, location)
  readonly property string wantedTheme: period.slot === "day" ? config.day : config.night
  readonly property string scheduleSource: period.today ? period.today.source : "fixed"
  readonly property string fallbackReason: period.today ? period.today.reason : ""
  readonly property bool inPair: currentTheme !== "" && (currentTheme === config.day || currentTheme === config.night)
  // What is on screen, as the half of the day it belongs to.
  readonly property string showing: currentTheme === config.night && currentTheme !== config.day ? "night"
    : currentTheme === config.day && currentTheme !== config.night ? "day"
    : inPair ? period.slot : ""

  // What gentle mode looks at.
  property string busyApp: ""
  property double busyCheckedAt: 0
  readonly property bool fullscreen: !!ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.fullscreen === true
  // Screen sharing and recording, as Hyprland announces it. A capture that
  // started before the shell did is missed; one whose end was missed stops
  // counting after a few hours.
  property var captureState: ({ captures: {}, v2: false })
  property double captureSince: 0
  readonly property bool capturing: Object.keys(captureState.captures).length > 0
  // A screen recording, which Omarchy's recorder makes without telling
  // Hyprland. Asked alongside the idle status, only when something is due.
  property bool recording: false
  readonly property bool sharing: capturing || recording
  readonly property bool idle: idleMonitor.isIdle === true
  // Right after login, a resume from suspend, or a change made by hand, a due
  // switch happens at once: the screen just came back, or you asked for it.
  property double graceUntil: Date.now() + Model.GRACE_MS
  // Why the grace is on: "login" (login or resume) or "change" (you changed a setting).
  property string graceKind: "login"
  property double lastTick: Date.now()

  // off | unset | steady | override | aside | waiting | holding | applying
  property string phase: "starting"
  property string holdReason: ""
  // For the log: the wait last logged, and what a due switch last held for.
  property string waitLine: ""
  property string heldFor: ""
  property string cycleHoldLine: ""
  readonly property bool pending: phase === "waiting" || phase === "holding"
  property bool applying: false
  property string applyingSlot: ""
  property string lastError: ""
  property string _written: ""

  // Wallpapers. A theme change (by Twilight or anyone) restarts the cycle count,
  // so a theme's remembered wallpaper stays up for a full interval.
  property double switchedAt: 0
  // New with each login, the same across shell restarts.
  readonly property string session: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""
  readonly property double startedAt: Date.now()
  property bool cycleHolding: false
  property var wallpapers: ({ day: Model.parseWallpapers(""), night: Model.parseWallpapers("") })
  readonly property bool wallpaperBusy: wallpaperAction.running || applying
  readonly property var lastSwitch: saved.history.length > 0 ? saved.history[0] : null

  // ---------------------------------------------------------------- the loop

  function evaluate() {
    if (!ready || applying) return
    now = new Date()
    if (capturing && Date.now() - captureSince > Model.SHARING_STALE_MS) {
      console.warn("twilight: no end of screen sharing heard for hours, no longer waiting for it")
      captureState = { captures: {}, v2: captureState.v2 }
    }
    var p = period
    var due = config.enabled && wantedTheme !== "" && saved.handled !== p.token
      && currentTheme !== wantedTheme && inPair && config.gentle
    // An app holding the screen awake is only worth asking about when a
    // switch is actually due, and the answer is kept for a few seconds.
    if (due && Date.now() - busyCheckedAt > 20000) {
      root.probe()
      return
    }

    var d = Model.decide({
      enabled: config.enabled, wanted: wantedTheme, day: config.day, night: config.night,
      current: currentTheme, token: p.token, handled: saved.handled, gentle: config.gentle,
      busy: busyApp, sharing: sharing, fullscreen: fullscreen, idle: idle, grace: Date.now() < graceUntil,
      pendingSince: saved.pendingSince, now: Date.now()
    })

    if (d.action === "record") saveState(p.token, 0)
    else if (d.action === "switch") apply(wantedTheme, p.token, d.reason === "grace" && graceKind === "change" ? "changed" : d.reason)
    else if ((d.action === "hold" || d.action === "wait") && !saved.pendingSince) saveState(saved.handled, Date.now())
    // A wait that ended without a switch (the period changed back, or auto
    // switch was turned off) must not count against the next one.
    else if (d.action !== "hold" && d.action !== "wait" && saved.pendingSince) saveState(saved.handled, 0)

    holdReason = d.action === "hold" ? d.reason : ""
    phase = applying ? "applying"
      : d.action === "off" ? "off"
      : d.action === "unset" ? "unset"
      : d.action === "hold" ? "holding"
      : d.action === "wait" ? "waiting"
      : !inPair ? "aside"
      : currentTheme === wantedTheme ? "steady"
      : "override"
    logWait()
    armTimer()
    evaluateCycle()
  }

  function evaluateCycle() {
    if (!ready) return
    var t = Date.now()
    var c = Model.decideCycle({
      cycle: config.cycle, applying: applying || wallpaperAction.running, every: config.cycleEvery,
      session: session, cycledSession: saved.cycledSession, uptime: t - startedAt,
      cycledAt: saved.cycledAt, switchedAt: switchedAt, busy: busyApp, sharing: sharing, fullscreen: fullscreen, now: t
    })
    if (c.reason === "start") { saveFields({ cycledAt: t }); return }
    // Due: ask whether an app holds the screen awake before changing anything.
    if ((c.action === "cycle" || c.action === "hold") && t - busyCheckedAt > 20000) {
      root.probe()
      return
    }
    cycleHolding = c.action === "hold"
    var cycleLine = cycleHolding ? Model.describeWait("holding", c.reason, busyApp) : ""
    if (cycleLine !== cycleHoldLine) {
      if (cycleLine) console.info("twilight: wallpaper change due, " + cycleLine)
      else if (cycleHoldLine) console.info("twilight: wallpaper change no longer held")
      cycleHoldLine = cycleLine
    }
    if (c.action === "cycle") runWallpaper(["next"], "cycle")
  }

  // One line when a due switch starts waiting, and one each time what it
  // waits for changes; the switch itself is logged when it happens.
  function logWait() {
    var line = Model.describeWait(phase, holdReason, busyApp)
    if (phase === "holding") {
      var subject = Model.holdSubjectFor(holdReason, busyApp)
      if (subject) heldFor = subject
    }
    if (line === waitLine) return
    if (line) console.info("twilight: " + (wantedTheme === config.night ? "night" : "day") + " due, " + line)
    else if (waitLine && phase !== "applying") console.info("twilight: no longer due (" + phase + ")")
    if (!line && phase !== "applying") heldFor = ""
    waitLine = line
  }

  // Wake for whichever comes first: the next sunrise or sunset, or the next
  // timed wallpaper change; at least once an hour either way.
  function armTimer() {
    transitionTimer.stop()
    var t = Date.now()
    var delay = period.next ? period.next.getTime() - t + 1000 : 3600000
    var cycleAt = Model.nextCycleAt({ cycle: config.cycle, every: config.cycleEvery,
      cycledAt: saved.cycledAt, switchedAt: switchedAt, startedAt: startedAt })
    if (cycleAt > 0) delay = Math.min(delay, cycleAt - t + 1000)
    transitionTimer.interval = Math.max(1000, Math.min(delay, 3600000))
    transitionTimer.start()
  }

  function apply(slug, token, reason) {
    // One change at a time: a wallpaper change finishing first is retried on the next evaluate.
    if (!Model.validSlug(slug) || applying || wallpaperAction.running) return false
    applying = true
    applyProcess.reason = reason || "manual"
    applyProcess.from = currentTheme
    applyProcess.held = saved.pendingSince ? Date.now() - saved.pendingSince : 0
    applyProcess.heldFor = applyProcess.held > 0 ? heldFor : ""
    heldFor = ""
    waitLine = ""
    applyingSlot = slug === config.night && slug !== config.day ? "night"
      : slug === config.day && slug !== config.night ? "day" : period.slot
    phase = "applying"
    applyProcess.token = token
    applyProcess.slug = slug
    applyProcess.command = ["omarchy-theme-set", slug]
    applyProcess.running = true
    return true
  }

  function saveState(handled, pendingSince) {
    saveFields({ handled: handled || "", pendingSince: pendingSince || 0 })
  }

  function saveFields(patch) {
    var next = {}
    for (let key in saved) next[key] = saved[key]
    for (let k in patch) next[k] = patch[k]
    saved = Model.parseState(Model.serializeState(next))
    stateFile.setText(Model.serializeState(saved))
  }

  // ---------------------------------------------------------------- actions

  function setEnabled(value) {
    if (!ready) return false
    var on = value === true
    // Turning it on catches up on anything missed while it was off, at once,
    // but keeps a theme you picked by hand this period: that pick lasts until
    // the next sunrise or sunset whether auto switch was off in between or not.
    if (on && !config.enabled) { graceUntil = Date.now() + 15000; graceKind = "change" }
    return updateSettings({ enabled: on })
  }

  // Show one half of the day now, until the next sunrise or sunset.
  function switchTo(slot) {
    if (!ready || (slot !== "day" && slot !== "night")) return false
    var slug = config[slot]
    if (!slug) return false
    var ok = true
    if (slug === currentTheme) saveState(period.token, 0)
    else ok = apply(slug, period.token, "manual")
    evaluate()
    return ok
  }

  function flip() {
    return switchTo(showing === "night" ? "day" : "night")
  }

  function setTheme(slot, name) {
    if (!ready || (slot !== "day" && slot !== "night")) return false
    var slug = Model.slugOf(name)
    if (!Model.findTheme(themes, slug)) {
      lastError = "No theme named " + Model.plainText(name)
      return false
    }
    var previous = config[slot]
    var patch = {}
    patch[slot] = slug
    updateSettings(patch)
    // Repainting the half of the day you are looking at shows it straight away.
    if (previous === currentTheme && previous !== slug) apply(slug, saved.handled, "picked")
    return true
  }

  function setSchedule(kind) { return userChange({ schedule: kind === "fixed" ? "fixed" : "sun" }) }
  function setOffsets(sunrise, sunset) { return userChange({ sunriseOffset: sunrise, sunsetOffset: sunset }) }
  function setGentle(value) { return updateSettings({ gentle: value === true }) }

  // Turning cycling on, or picking how often, starts counting now: nothing
  // changes on the spot, and "each login" begins with the next one.
  function setCycle(value) {
    if (!ready) return false
    var on = value === true
    if (on && !config.cycle) saveFields({ cycledAt: Date.now(), cycledSession: session })
    return updateSettings({ cycle: on })
  }
  function setCycleEvery(value) {
    if (!ready || Model.CYCLE_CHOICES.indexOf(value) < 0) return false
    if (value !== config.cycleEvery) saveFields({ cycledAt: Date.now(), cycledSession: session })
    return updateSettings({ cycleEvery: value })
  }

  // ---------------------------------------------------------------- wallpapers

  function refreshWallpapers() {
    if (!ready) return
    if (Model.validSlug(config.day) && !wallDayProcess.running) {
      wallDayProcess.command = ["bash", script("twilight-wallpapers"), "list", config.day]
      wallDayProcess.running = true
    }
    if (Model.validSlug(config.night) && !wallNightProcess.running) {
      wallNightProcess.command = ["bash", script("twilight-wallpapers"), "list", config.night]
      wallNightProcess.running = true
    }
  }

  function slotTheme(slot) { return slot === "day" || slot === "night" ? config[slot] : "" }

  // One wallpaper action at a time; each is a command array, never a shell string.
  function runWallpaper(args, kind) {
    if (wallpaperAction.running || applying) return false
    wallpaperAction.kind = kind
    wallpaperAction.slug = args.length > 1 ? args[1] : currentTheme
    wallpaperAction.command = args[0] === "next" ? ["omarchy-theme-bg-next"]
      : ["bash", script("twilight-wallpapers")].concat(args)
    wallpaperAction.running = true
    return true
  }

  function selectWallpaper(slot, path) {
    var slug = slotTheme(slot)
    if (!Model.validSlug(slug) || typeof path !== "string" || path.charAt(0) !== "/") return false
    return runWallpaper(["select", slug, path], "select")
  }

  // Opens the file chooser; what you pick is copied in and shown for that theme.
  function addWallpapers(slot) {
    var slug = slotTheme(slot)
    if (!Model.validSlug(slug)) return false
    return runWallpaper(["add", slug], "add")
  }

  function removeWallpaper(slot, path) {
    var slug = slotTheme(slot)
    if (!Model.validSlug(slug) || typeof path !== "string" || path.charAt(0) !== "/") return false
    return runWallpaper(["remove", slug, path], "remove")
  }

  function setTimes(dayStart, nightStart) {
    var a = Model.parseTime(dayStart), b = Model.parseTime(nightStart)
    if (a < 0 || b < 0 || a === b) return false
    return userChange({ schedule: "fixed", dayStart: Model.formatTime(a), nightStart: Model.formatTime(b) })
  }

  // A schedule edited by hand can move you into the other half of the day;
  // that switch should happen now, not after a 20 minute wait.
  function userChange(patch) {
    graceUntil = Date.now() + 15000
    graceKind = "change"
    return updateSettings(patch)
  }

  function updateSettings(patch) {
    if (!settingsLoaded) return false
    var next = {}
    for (let key in config) next[key] = config[key]
    for (let k in patch) next[k] = patch[k]
    config = Model.normalizeSettings(next)
    var text = Model.serializeSettings(config)
    if (text !== _written) {
      _written = text
      settingsFile.setText(text)
    }
    evaluate()
    return true
  }

  function refreshThemes() { if (!catalogProcess.running) catalogProcess.running = true }

  function statusObject() {
    return {
      enabled: config.enabled,
      phase: phase,
      holdReason: holdReason,
      busyApp: busyApp,
      sharing: sharing,
      idle: idle,
      waitingSince: saved.pendingSince,
      period: period.slot,
      showing: showing,
      current: currentTheme,
      day: config.day,
      night: config.night,
      schedule: config.schedule,
      source: scheduleSource,
      fallbackReason: fallbackReason,
      location: location ? { name: location.name, source: location.source } : null,
      dayStarts: period.today ? Model.formatTime(period.today.day.getHours() * 60 + period.today.day.getMinutes()) : "",
      nightStarts: period.today ? Model.formatTime(period.today.night.getHours() * 60 + period.today.night.getMinutes()) : "",
      next: period.next ? period.next.toISOString() : "",
      nextSlot: period.nextSlot,
      gentle: config.gentle,
      cycle: config.cycle,
      cycleEvery: config.cycleEvery,
      cycleHolding: cycleHolding,
      lastSwitch: lastSwitch,
      error: lastError
    }
  }

  // ---------------------------------------------------------------- loading

  // An editor or a shell redirect empties the file before writing it, and the
  // watcher can fire in between. Once settings are loaded, only a complete
  // file replaces them; an empty or half-written one is ignored.
  function loadSettings(text) {
    var complete = Model.isSettingsText(text)
    if (settingsLoaded && !complete) return
    if (!settingsLoaded) firstRun = !complete
    var loaded = Model.parseSettings(text)
    config = loaded
    _written = Model.serializeSettings(loaded)
    settingsLoaded = true
    seedIfNeeded()
    evaluate()
  }

  property bool firstRun: false

  // A first run takes the theme on screen as one half of the pair.
  function seedIfNeeded() {
    if (!firstRun || !settingsLoaded || !themesLoaded || !currentLoaded) return
    firstRun = false
    if (config.day && config.night) return
    var seed = Model.seedPair(themes, currentTheme)
    // Nobody picked this pair yet, so don't switch to it straight away: the
    // half of the day under way counts as handled, and the first switch comes
    // at the next sunrise or sunset, after there's been a chance to look.
    saveState(period.token, 0)
    updateSettings({ day: config.day || seed.day, night: config.night || seed.night })
  }

  FileView {
    id: settingsFile
    path: root.configPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: if (text() !== root._written || !root.settingsLoaded) root.loadSettings(text())
    onLoadFailed: if (!root.settingsLoaded) root.loadSettings("")
    onSaveFailed: root.lastError = "Could not save " + root.configPath
  }

  FileView {
    id: stateFile
    path: root.statePath
    atomicWrites: true
    printErrors: false
    onLoaded: { root.saved = Model.parseState(text()); root.stateLoaded = true; root.evaluate() }
    onLoadFailed: { root.stateLoaded = true; root.evaluate() }
  }

  // Twilight is not the only thing that changes the theme.
  FileView {
    id: themeNameFile
    path: root.themeNamePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var slug = Model.slugOf(text())
      var changed = slug !== root.currentTheme
      if (changed && root.currentLoaded) root.switchedAt = Date.now()
      root.currentTheme = Model.validSlug(slug) ? slug : ""
      root.currentLoaded = true
      root.seedIfNeeded()
      if (changed) { catalogDebounce.restart(); wallpaperSettle.restart() }
      root.evaluate()
    }
    onLoadFailed: { root.currentLoaded = true; root.seedIfNeeded(); root.evaluate() }
  }

  // Omarchy's pinned weather location: the most precise place Twilight can know.
  FileView {
    path: root.weatherPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { root.weatherLocation = Model.parseWeatherLocation(text()); root.evaluate() }
    onLoadFailed: { root.weatherLocation = null; root.evaluate() }
  }

  Process {
    id: ensureDir
    command: ["mkdir", "-p", root.stateDir]
    onExited: {
      stateFile.reload()
      catalogProcess.running = true
      zoneProcess.running = true
    }
  }

  Process {
    id: catalogProcess
    command: ["bash", root.script("twilight-themes")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.themes = Model.parseCatalog(text)
        root.themesLoaded = true
        root.seedIfNeeded()
        root.evaluate()
      }
    }
    onExited: function (exitCode) { if (exitCode !== 0) root.themesLoaded = true }
  }

  Process {
    id: zoneProcess
    command: ["bash", root.script("twilight-zone")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { root.zoneLocation = Model.parseZoneLocation(text); root.evaluate() }
    }
  }

  // Your own scripts, after each switch Twilight makes: Omarchy's hook runner
  // with ~/.config/omarchy/hooks/twilight and twilight.d/*, given day or night,
  // the theme and why it switched. Limited to 30 seconds in all.
  function runHooks(slug, reason) {
    if (hookProcess.running) { console.warn("twilight: hooks from the last switch still running, skipped"); return }
    var slot = slug === config.night && slug !== config.day ? "night" : slug === config.day ? "day" : period.slot
    hookProcess.command = ["timeout", "30", "omarchy-hook", "twilight", slot, slug, reason || "manual"]
    hookProcess.running = true
  }

  Process {
    id: hookProcess
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var out = String(text || "").trim()
        if (out !== "") console.info("twilight: hooks: " + out.split("\n").slice(0, 5).join(" | "))
      }
    }
    onExited: function (exitCode) { if (exitCode === 124) console.warn("twilight: hooks stopped after 30 seconds") }
  }

  // Hyprland's screencast events: "screencast" (state,kind) since long ago,
  // "screencastv2" (state,kind,name) on newer versions, sent side by side.
  // Prefer v2 once seen, so two captures of the same kind are told apart.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event) return
      var name = String(event.name)
      if (name !== "screencast" && name !== "screencastv2") return
      var was = root.sharing
      var had = root.capturing
      root.captureState = Model.screencastEvent(root.captureState, name, String(event.data))
      if (root.capturing && !had) root.captureSince = Date.now()
      if (root.sharing !== was) Qt.callLater(root.evaluate)
    }
  }

  function probe() {
    if (!idleProbe.running) idleProbe.running = true
    if (!recordProbe.running) recordProbe.running = true
  }
  // Decide only once both answers are in: deciding on the first one alone
  // switched during a recording whose check was still running.
  function probeDone() {
    if (idleProbe.running || recordProbe.running) return
    busyCheckedAt = Date.now()
    Qt.callLater(evaluate)
  }

  Process {
    id: recordProbe
    command: ["omarchy-capture-screenrecording", "--status"]
    onExited: function (exitCode) {
      root.recording = exitCode === 0
      root.probeDone()
    }
  }

  Process {
    id: idleProbe
    command: ["omarchy-shell", "idle", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.busyApp = Model.parseIdleStatus(text)
    }
    onExited: root.probeDone()
  }

  Process {
    id: applyProcess
    property string slug: ""
    property string token: ""
    property string reason: ""
    property string from: ""
    property double held: 0
    property string heldFor: ""
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var message = String(text || "").trim()
        if (message !== "") console.warn("twilight: " + message)
        applyProcess.errorText = message.split("\n")[0]
      }
    }
    property string errorText: ""
    onExited: function (exitCode) {
      root.applying = false
      if (exitCode === 0) {
        root.currentTheme = applyProcess.slug
        root.switchedAt = Date.now()
        root.lastError = ""
        let entry = { at: Date.now(), from: applyProcess.from, to: applyProcess.slug,
          reason: applyProcess.reason, held: applyProcess.held, heldFor: applyProcess.heldFor }
        console.info("twilight: " + Model.describeSwitch(entry))
        root.saveFields({ history: Model.recordSwitch(root.saved.history, entry) })
        root.runHooks(applyProcess.slug, applyProcess.reason)
      } else {
        root.lastError = applyProcess.errorText || ("Could not switch to " + applyProcess.slug)
      }
      // Recorded either way: a theme that fails to apply is not retried every minute.
      root.saveState(applyProcess.token, 0)
      wallpaperSettle.restart()
      root.evaluate()
    }
  }

  Process {
    id: wallDayProcess
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.wallpapers = { day: Model.parseWallpapers(text), night: root.wallpapers.night }
    }
  }

  Process {
    id: wallNightProcess
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.wallpapers = { day: root.wallpapers.day, night: Model.parseWallpapers(text) }
    }
  }

  Process {
    id: wallpaperAction
    property string kind: ""
    property string slug: ""
    property string firstAdded: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var first = String(text || "").split("\n")[0]
        wallpaperAction.firstAdded = first.charAt(0) === "/" ? first : ""
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: wallpaperAction.errorText = String(text || "").trim().split("\n")[0]
    }
    property string errorText: ""
    onExited: function (exitCode) {
      var kind = wallpaperAction.kind
      if (kind === "cycle") {
        // Counted even when it failed, so a broken command isn't retried every minute.
        root.saveFields({ cycledAt: Date.now(), cycledSession: root.session })
        if (exitCode === 0) console.info("twilight: next wallpaper for " + root.currentTheme)
      } else if (exitCode !== 0) {
        root.lastError = wallpaperAction.errorText || "Wallpaper change failed"
      } else {
        root.lastError = ""
        // A wallpaper picked by hand stays up for a full interval.
        if (kind === "select" && wallpaperAction.slug === root.currentTheme) root.saveFields({ cycledAt: Date.now() })
      }
      // Pictures added by hand are what you want to see: show the first one.
      var added = kind === "add" && exitCode === 0 ? wallpaperAction.firstAdded : ""
      wallpaperAction.firstAdded = ""
      if (added !== "") {
        let slot = wallpaperAction.slug === root.config.day ? "day" : "night"
        Qt.callLater(function () { root.selectWallpaper(slot, added) })
      }
      root.refreshWallpapers()
      wallpaperSettle.restart()
    }
  }

  // Omarchy moves the wallpaper link a moment after its command returns (the
  // shell sequences the fade), so look again once it has.
  Timer {
    id: wallpaperSettle
    interval: 1500
    onTriggered: root.refreshWallpapers()
  }

  IdleMonitor {
    id: idleMonitor
    enabled: root.pending && root.config.gentle
    timeout: 60
    respectInhibitors: true
    onIsIdleChanged: root.evaluate()
  }

  onFullscreenChanged: if (pending || cycleHolding) evaluate()

  // Lands a second after the next sunrise or sunset.
  Timer {
    id: transitionTimer
    repeat: false
    onTriggered: root.evaluate()
  }

  // The safety net: catches a clock change, and a resume from suspend, which
  // gets the same grace as a login.
  Timer {
    interval: 60000
    running: true
    repeat: true
    onTriggered: {
      var t = Date.now()
      if (t - root.lastTick > 180000) { root.graceUntil = t + Model.GRACE_MS; root.graceKind = "login" }
      root.lastTick = t
      root.evaluate()
    }
  }

  // A wallpaper change due at start waits for the desktop to settle, then goes.
  Timer {
    interval: Model.LOGIN_SETTLE_MS + 1000
    running: root.ready && root.config.cycle
    onTriggered: root.evaluate()
  }

  // While a switch or a wallpaper change waits, look again every half minute.
  Timer {
    interval: 30000
    running: root.pending || root.cycleHolding
    repeat: true
    onTriggered: root.evaluate()
  }

  Timer {
    id: catalogDebounce
    interval: 1500
    onTriggered: root.refreshThemes()
  }

  Component.onCompleted: ensureDir.running = true
  onReadyChanged: if (ready) refreshWallpapers()
  readonly property string pairKey: config.day + "|" + config.night
  onPairKeyChanged: Qt.callLater(refreshWallpapers)

  IpcHandler {
    target: "daejey.twilight"

    function status(): string { return JSON.stringify(root.statusObject()) }
    function isEnabled(): string { return root.config.enabled ? "true" : "false" }
    function toggle(): string { root.setEnabled(!root.config.enabled); return root.config.enabled ? "on" : "off" }
    function enable(): string { root.setEnabled(true); return "on" }
    function disable(): string { root.setEnabled(false); return "off" }
    function day(): string { return root.switchTo("day") ? "day" : "not ready" }
    function night(): string { return root.switchTo("night") ? "night" : "not ready" }
    function flip(): string { return root.flip() ? "ok" : "not ready" }
    function setDay(name: string): string { return root.setTheme("day", name) ? root.config.day : root.lastError }
    function setNight(name: string): string { return root.setTheme("night", name) ? root.config.night : root.lastError }
    function cycle(): string { root.setCycle(!root.config.cycle); return root.config.cycle ? "on" : "off" }
    function nextWallpaper(): string { return root.runWallpaper(["next"], "cycle") ? "ok" : "busy" }
  }
}
