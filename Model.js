.pragma library

// Everything Twilight decides, as pure functions over plain values, so the
// whole schedule and every switching rule can be tested without a shell.
// Service.qml feeds it facts (the time, the themes, whether a game is
// running) and carries out what it returns.

var MAX_WAIT_MS = 20 * 60 * 1000       // how long a due switch waits for a lull
var GRACE_MS = 3 * 60 * 1000           // after login or resume, switch straight away
var OFFSET_LIMIT = 180                 // minutes either side of sunrise/sunset
var MAX_THEMES = 500
var MAX_NAME = 80
// How often the wallpaper moves on: once per login, or every so many minutes.
var CYCLE_CHOICES = ["login", "30m", "1h", "2h", "4h"]
var CYCLE_MINUTES = { "30m": 30, "1h": 60, "2h": 120, "4h": 240 }
var LOGIN_SETTLE_MS = 15 * 1000         // after the shell starts, let login's theme switch and intro finish
var HISTORY_LIMIT = 8
var SHARING_STALE_MS = 3 * 60 * 60 * 1000 // a missed "stopped sharing" event can't hold forever
var MAX_WALLPAPERS = 300

var FALLBACK_DAY = ["catppuccin-latte", "flexoki-light", "rose-pine", "white", "lupine"]
var FALLBACK_NIGHT = ["tokyo-night", "catppuccin", "gruvbox", "nord", "kanagawa"]

// ---------------------------------------------------------------- settings

function defaults() {
  return {
    enabled: true,
    day: "",
    night: "",
    schedule: "sun",
    sunriseOffset: 0,
    sunsetOffset: 0,
    dayStart: "07:00",
    nightStart: "19:00",
    gentle: true,
    cycle: false,
    cycleEvery: "1h"
  }
}

// A theme slug is a directory name and, through omarchy-theme-set, part of a
// path. Anything else is refused rather than escaped.
function validSlug(value) {
  return typeof value === "string" && /^[a-z0-9][a-z0-9._-]{0,63}$/.test(value)
    && value.indexOf("..") < 0
}

function slugOf(name) {
  return String(name === undefined || name === null ? "" : name)
    .trim().toLowerCase().replace(/\s+/g, "-")
}

// "catppuccin-latte" -> "Catppuccin Latte", the way Omarchy names themes.
function displayName(slug) {
  return String(slug || "").split("-").filter(function (w) { return w.length > 0 })
    .map(function (w) { return w.charAt(0).toUpperCase() + w.slice(1) }).join(" ")
}

function parseTime(value) {
  var m = /^([01]?\d|2[0-3]):([0-5]\d)$/.exec(String(value === undefined || value === null ? "" : value).trim())
  return m ? Number(m[1]) * 60 + Number(m[2]) : -1
}

function formatTime(minutes) {
  var m = ((Math.round(minutes) % 1440) + 1440) % 1440
  var h = Math.floor(m / 60), mm = m % 60
  return (h < 10 ? "0" : "") + h + ":" + (mm < 10 ? "0" : "") + mm
}

function clampOffset(value) {
  var n = Number(value)
  if (!isFinite(n)) return 0
  return Math.max(-OFFSET_LIMIT, Math.min(OFFSET_LIMIT, Math.round(n)))
}

function normalizeSettings(raw) {
  var d = defaults()
  var r = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : {}
  var out = {
    enabled: typeof r.enabled === "boolean" ? r.enabled : d.enabled,
    day: validSlug(r.day) ? r.day : "",
    night: validSlug(r.night) ? r.night : "",
    schedule: r.schedule === "fixed" ? "fixed" : "sun",
    sunriseOffset: clampOffset(r.sunriseOffset),
    sunsetOffset: clampOffset(r.sunsetOffset),
    dayStart: parseTime(r.dayStart) >= 0 ? formatTime(parseTime(r.dayStart)) : d.dayStart,
    nightStart: parseTime(r.nightStart) >= 0 ? formatTime(parseTime(r.nightStart)) : d.nightStart,
    gentle: typeof r.gentle === "boolean" ? r.gentle : d.gentle,
    cycle: typeof r.cycle === "boolean" ? r.cycle : d.cycle,
    cycleEvery: cycleEveryOf(r, d.cycleEvery)
  }
  if (out.dayStart === out.nightStart) {
    out.dayStart = d.dayStart
    out.nightStart = d.nightStart
  }
  return out
}

// Hyprland's screencast events ("1,monitor,DP-1" / "0,window,…") into the set
// of captures running now. Returns the new set; unknown text changes nothing.
function applyScreencast(active, data) {
  var parts = String(data || "").split(",")
  var key = parts.slice(1).join(",") || "?"
  var next = {}
  for (var k in active) next[k] = active[k]
  if (parts[0] === "1") next[key] = true
  else if (parts[0] === "0") delete next[key]
  return next
}

// When the next timed wallpaper change falls due, as a time in ms, or 0 when
// none is timed (cycling off, "At login", or no start yet). Never before the
// desktop has settled after a start, so the timer can wake for it.
function nextCycleAt(i) {
  if (!i.cycle || i.every === "login") return 0
  var last = Math.max(i.cycledAt || 0, i.switchedAt || 0)
  if (!last) return 0
  var minutes = CYCLE_MINUTES[i.every] || 60
  return Math.max(last + minutes * 60000, (i.startedAt || 0) + LOGIN_SETTLE_MS)
}

// One Hyprland event into the capture state { captures, v2 }. Hyprland sends
// every capture twice: "screencast" (state,kind) and, on newer versions,
// "screencastv2" (state,kind,name), the old one first. v2 tells two captures of
// one kind apart, so once it is seen, only v2 counts; whatever the old events
// recorded before that is dropped, since v2 re-reports it. Without the drop,
// the first capture after a restart, started in v1, is never stopped.
function screencastEvent(state, name, data) {
  var s = state || { captures: {}, v2: false }
  if (name === "screencastv2") {
    var base = s.v2 ? s.captures : {}
    return { captures: applyScreencast(base, data), v2: true }
  }
  if (name === "screencast" && !s.v2) return { captures: applyScreencast(s.captures, data), v2: false }
  return s
}

// 1.1.0 development builds stored minutes as `cycleMinutes`; read that too.
function cycleEveryOf(r, fallback) {
  if (CYCLE_CHOICES.indexOf(r.cycleEvery) >= 0) return r.cycleEvery
  var old = { 30: "30m", 60: "1h", 120: "2h", 240: "4h" }[Number(r.cycleMinutes)]
  return old || fallback
}

// Whether `text` is a whole settings file rather than an empty or partial one.
function isSettingsText(text) {
  try {
    var r = JSON.parse(String(text || ""))
    return !!r && typeof r === "object" && !Array.isArray(r)
  } catch (e) { return false }
}

function parseSettings(text) {
  try { return normalizeSettings(JSON.parse(String(text || ""))) }
  catch (e) { return normalizeSettings(null) }
}

function serializeSettings(settings) {
  return JSON.stringify(normalizeSettings(settings), null, 2) + "\n"
}

// What the service remembers between runs: which period it has dealt with,
// since when a due switch has been waiting, when the wallpaper last cycled,
// and the last few switches with why they happened.
var REASONS = ["grace", "changed", "idle", "waited", "scheduled", "manual", "picked"]

// Hyprland's instance signature: new with every login, kept across shell restarts.
function validSession(value) {
  return typeof value === "string" && /^[A-Za-z0-9_.-]{1,128}$/.test(value)
}

function positive(value) {
  return typeof value === "number" && isFinite(value) && value > 0 ? value : 0
}

function cleanHistory(list) {
  var out = []
  if (!Array.isArray(list)) return out
  for (var i = 0; i < list.length && out.length < HISTORY_LIMIT; i++) {
    var e = list[i]
    if (!e || typeof e !== "object") continue
    if (!positive(e.at) || !validSlug(e.to) || REASONS.indexOf(e.reason) < 0) continue
    out.push({
      at: e.at,
      from: validSlug(e.from) ? e.from : "",
      to: e.to,
      reason: e.reason,
      held: positive(e.held),
      heldFor: holdSubject(e.heldFor)
    })
  }
  return out
}

function parseState(text) {
  var r = {}
  try { r = JSON.parse(String(text || "")) || {} } catch (e) { r = {} }
  return {
    handled: typeof r.handled === "string" && r.handled.length <= 32 ? r.handled : "",
    pendingSince: positive(r.pendingSince),
    cycledAt: positive(r.cycledAt),
    cycledSession: validSession(r.cycledSession) ? r.cycledSession : "",
    history: cleanHistory(r.history)
  }
}

function serializeState(state) {
  return JSON.stringify({
    handled: state.handled || "",
    pendingSince: state.pendingSince || 0,
    cycledAt: state.cycledAt || 0,
    cycledSession: validSession(state.cycledSession) ? state.cycledSession : "",
    history: cleanHistory(state.history)
  }) + "\n"
}

// A switch, newest first. `held` is how long it waited, in ms, when it did.
function recordSwitch(history, entry) {
  return cleanHistory([entry].concat(Array.isArray(history) ? history : []))
}

// One log line, in English like all diagnostics: "night -> day (idle, held 14 min)".
function describeSwitch(e) {
  var line = (e.from || "?") + " -> " + e.to + " (" + e.reason
  if (e.held >= 60000) line += ", held " + Math.round(e.held / 60000) + " min"
  if (e.held >= 60000 && e.heldFor) line += " for " + e.heldFor
  return line + ")"
}

// What a wait is for, safe to log and store: an app name, "fullscreen" or
// "sharing", else "".
function holdSubject(value) {
  var s = String(value === undefined || value === null ? "" : value).trim()
  return /^[A-Za-z0-9][A-Za-z0-9 ._-]{0,39}$/.test(s) ? s : ""
}

// The log phrase for where a due switch stands, "" when nothing is due.
// Logged when it changes, so a day's log tells what Twilight waited for.
function describeWait(phase, holdReason, busyApp) {
  if (phase === "holding") {
    if (holdReason === "app") return "holding for " + (holdSubject(busyApp) || "an app")
    if (holdReason === "sharing") return "holding for screen sharing"
    if (holdReason === "fullscreen") return "holding for fullscreen"
    return "holding"
  }
  if (phase === "waiting") return "waiting for a pause (at most 20 min)"
  return ""
}

function holdSubjectFor(holdReason, busyApp) {
  return holdReason === "app" ? holdSubject(busyApp) : holdReason === "sharing" ? "sharing" : holdReason === "fullscreen" ? "fullscreen" : ""
}

// ---------------------------------------------------------------- themes

// The catalog script prints "slug<TAB>mode" per installed theme.
function parseCatalog(text) {
  var seen = {}, out = []
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length && out.length < MAX_THEMES; i++) {
    var parts = lines[i].split("\t")
    var slug = parts[0]
    if (!validSlug(slug) || seen[slug]) continue
    seen[slug] = true
    var mode = parts[1] === "light" || parts[1] === "dark" ? parts[1] : ""
    out.push({ slug: slug, name: displayName(slug), mode: mode })
  }
  out.sort(function (a, b) { return a.name.localeCompare(b.name) })
  return out
}

function findTheme(themes, slug) {
  for (var i = 0; i < themes.length; i++) if (themes[i].slug === slug) return themes[i]
  return null
}

// A first run starts from the theme on screen: it fills the half of the day
// that matches its mode, and a stock theme fills the other.
function seedPair(themes, current) {
  var cur = findTheme(themes, current)
  function first(list, mode) {
    for (var i = 0; i < list.length; i++) if (findTheme(themes, list[i])) return list[i]
    for (var j = 0; j < themes.length; j++) if (themes[j].mode === mode) return themes[j].slug
    return ""
  }
  return {
    day: cur && cur.mode === "light" ? cur.slug : first(FALLBACK_DAY, "light"),
    night: cur && cur.mode !== "light" ? cur.slug : first(FALLBACK_NIGHT, "dark")
  }
}

// Theme picker rows: the themes made for this half of the day first.
function themeOptions(themes, mode) {
  var match = [], rest = []
  for (var i = 0; i < themes.length; i++) {
    var t = themes[i]
    var row = { value: t.slug, label: t.name, mode: t.mode }
    if (t.mode === mode) match.push(row); else rest.push(row)
  }
  return match.concat(rest)
}

// ---------------------------------------------------------------- location

function validCoords(lat, lon) {
  return typeof lat === "number" && typeof lon === "number" && isFinite(lat) && isFinite(lon)
    && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180
}

// Omarchy's pinned weather location (~/.local/state/omarchy/settings/weather.json).
function parseWeatherLocation(text) {
  var r
  try { r = JSON.parse(String(text || "")) } catch (e) { return null }
  if (!r || !validCoords(r.latitude, r.longitude)) return null
  var name = typeof r.name === "string" ? r.name.slice(0, MAX_NAME) : ""
  return { latitude: r.latitude, longitude: r.longitude, name: name, source: "weather" }
}

// "Europe/Copenhagen<TAB>+5540+01235": a zone and its ISO 6709 coordinates
// from tzdata's zone1970.tab. Needs no network and is right from first boot.
function parseZoneLocation(text) {
  var line = String(text || "").split("\n")[0]
  var parts = line.split("\t")
  if (parts.length < 2) return null
  var m = /^([+-])(\d{2})(\d{2})(\d{2})?([+-])(\d{3})(\d{2})(\d{2})?$/.exec(parts[1].trim())
  if (!m) return null
  var lat = (Number(m[2]) + Number(m[3]) / 60 + Number(m[4] || 0) / 3600) * (m[1] === "-" ? -1 : 1)
  var lon = (Number(m[6]) + Number(m[7]) / 60 + Number(m[8] || 0) / 3600) * (m[5] === "-" ? -1 : 1)
  if (!validCoords(lat, lon)) return null
  var zone = parts[0].trim().slice(0, MAX_NAME)
  var city = zone.split("/").pop().replace(/_/g, " ")
  return { latitude: lat, longitude: lon, name: city, zone: zone, source: "timezone" }
}

function pickLocation(weather, zone) {
  return weather || zone || null
}

// ---------------------------------------------------------------- the sun

function rad(d) { return d * Math.PI / 180 }
function deg(r) { return r * 180 / Math.PI }

// Sunrise and sunset for the local calendar day of `date` (NOAA's almanac
// algorithm, zenith 90.833°), or null when the sun does not both rise and set.
function sunTimes(date, lat, lon) {
  var start = new Date(date.getFullYear(), 0, 1, 12)
  var noon = new Date(date.getFullYear(), date.getMonth(), date.getDate(), 12)
  var n = Math.round((noon - start) / 86400000) + 1
  var result = []
  for (var k = 0; k < 2; k++) {
    var rising = k === 0
    var approx = n + ((rising ? 6 : 18) - lon / 15) / 24
    var meanAnom = 0.9856 * approx - 3.289
    var trueLong = meanAnom + 1.916 * Math.sin(rad(meanAnom)) + 0.020 * Math.sin(rad(2 * meanAnom)) + 282.634
    trueLong = ((trueLong % 360) + 360) % 360
    var ra = ((deg(Math.atan(0.91764 * Math.tan(rad(trueLong)))) % 360) + 360) % 360
    ra = (ra + Math.floor(trueLong / 90) * 90 - Math.floor(ra / 90) * 90) / 15
    var sinDec = 0.39782 * Math.sin(rad(trueLong))
    var cosDec = Math.cos(Math.asin(sinDec))
    var cosH = (Math.cos(rad(90.833)) - sinDec * Math.sin(rad(lat))) / (cosDec * Math.cos(rad(lat)))
    if (!(cosH >= -1 && cosH <= 1)) return null
    var h = (rising ? 360 - deg(Math.acos(cosH)) : deg(Math.acos(cosH))) / 15
    var ut = ((h + ra - 0.06571 * approx - 6.622 - lon / 15) % 24 + 24) % 24
    var t = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) + ut * 3600000)
    // UT can land on the neighbouring local day far from Greenwich.
    while (dayKey(t) > dayKey(noon)) t = new Date(t.getTime() - 86400000)
    while (dayKey(t) < dayKey(noon)) t = new Date(t.getTime() + 86400000)
    result.push(t)
  }
  return { sunrise: result[0], sunset: result[1] }
}

// ---------------------------------------------------------------- schedule

function dayKey(date) {
  var m = date.getMonth() + 1, d = date.getDate()
  return date.getFullYear() + "-" + (m < 10 ? "0" : "") + m + "-" + (d < 10 ? "0" : "") + d
}

function atMinutes(date, minutes) {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate(), 0, minutes)
}

// When day and night start on the calendar day of `date`. `source` says what
// they came from: "sun", "fixed", or "fallback" with a `reason` ("location"
// when nothing says where you are, "polar" when the sun neither rises nor sets).
function boundaries(date, settings, location) {
  var s = normalizeSettings(settings)
  var fixed = {
    day: atMinutes(date, parseTime(s.dayStart)),
    night: atMinutes(date, parseTime(s.nightStart))
  }
  if (s.schedule === "fixed") return { day: fixed.day, night: fixed.night, source: "fixed", reason: "" }
  if (!location) return { day: fixed.day, night: fixed.night, source: "fallback", reason: "location" }
  var sun = sunTimes(date, location.latitude, location.longitude)
  if (sun) {
    var day = new Date(sun.sunrise.getTime() + s.sunriseOffset * 60000)
    var night = new Date(sun.sunset.getTime() + s.sunsetOffset * 60000)
    if (day < night) {
      return { day: day, night: night, source: "sun", reason: "", sunrise: sun.sunrise, sunset: sun.sunset }
    }
  }
  return { day: fixed.day, night: fixed.night, source: "fallback", reason: "polar" }
}

// Which half of the day `now` falls in. Built from every boundary of
// yesterday, today and tomorrow, so nights that cross midnight and fixed
// times in either order all fall out of the same rule. `token` names the
// period ("2026-12-12-night"), which is what makes a manual choice last until
// the next boundary rather than being reverted.
function periodAt(now, settings, location) {
  var events = []
  var today = null
  for (var k = -1; k <= 1; k++) {
    var date = new Date(now.getFullYear(), now.getMonth(), now.getDate() + k, 12)
    var b = boundaries(date, settings, location)
    if (k === 0) today = b
    events.push({ at: b.day, slot: "day", key: dayKey(date) })
    events.push({ at: b.night, slot: "night", key: dayKey(date) })
  }
  events.sort(function (a, b) { return a.at - b.at })
  var last = null, next = null
  for (var i = 0; i < events.length; i++) {
    if (events[i].at <= now) last = events[i]
    else if (!next) next = events[i]
  }
  if (!last) last = { at: events[0].at, slot: events[0].slot === "day" ? "night" : "day", key: "early" }
  return {
    slot: last.slot,
    token: last.key + "-" + last.slot,
    since: last.at,
    next: next ? next.at : null,
    nextSlot: next ? next.slot : "",
    today: today
  }
}

// ---------------------------------------------------------------- deciding

// One step of the scheduler. Returns { action, reason }:
//   off      auto switch is off
//   unset    no theme chosen for this half of the day
//   done     this period was already dealt with (or overridden by hand)
//   record   nothing to do this period: already right, or a theme outside the
//            pair is on screen and Twilight steps aside
//   switch   apply the theme now
//   hold     due, but an app is holding the screen awake or something is fullscreen
//   wait     due, waiting for a lull (idle) or MAX_WAIT_MS
function decide(i) {
  if (!i.enabled) return { action: "off", reason: "" }
  if (!i.wanted) return { action: "unset", reason: "" }
  if (i.handled === i.token) return { action: "done", reason: "" }
  if (i.current === i.wanted) return { action: "record", reason: "already" }
  if (i.current !== i.day && i.current !== i.night) return { action: "record", reason: "aside" }
  if (!i.gentle) return { action: "switch", reason: "scheduled" }
  if (i.busy) return { action: "hold", reason: "app" }
  if (i.sharing) return { action: "hold", reason: "sharing" }
  if (i.fullscreen && !i.idle) return { action: "hold", reason: "fullscreen" }
  if (i.grace) return { action: "switch", reason: "grace" }
  if (i.idle) return { action: "switch", reason: "idle" }
  if (i.pendingSince > 0 && i.now - i.pendingSince >= MAX_WAIT_MS) return { action: "switch", reason: "waited" }
  return { action: "wait", reason: "" }
}

// Whether to move to the theme's next wallpaper. Returns { action, reason }:
//   off     cycling is off, or a theme switch is under way
//   wait    not due yet
//   hold    due, but an app is holding the screen awake or a window is fullscreen
//   cycle   show the next wallpaper now
// "login" moves on once per login (session: Hyprland's instance signature),
// so a shell restart doesn't count. The timed choices count from the last
// cycle or theme switch, so a theme's remembered wallpaper gets a full
// interval; a fresh start (no cycledAt) counts from now. Nothing cycles in the
// first seconds after the shell starts, while login's own switch and intro run.
function decideCycle(i) {
  if (!i.cycle || i.applying) return { action: "off", reason: "" }
  if (i.every === "login") {
    if (!validSession(i.session)) return { action: "off", reason: "" }
    if (i.cycledSession === i.session) return { action: "wait", reason: "" }
  } else {
    var minutes = CYCLE_MINUTES[i.every] || 60
    var last = Math.max(i.cycledAt || 0, i.switchedAt || 0)
    if (!last) return { action: "wait", reason: "start" }
    if (i.now - last < minutes * 60000) return { action: "wait", reason: "" }
  }
  if (i.uptime < LOGIN_SETTLE_MS) return { action: "wait", reason: "" }
  if (i.busy) return { action: "hold", reason: "app" }
  if (i.sharing) return { action: "hold", reason: "sharing" }
  if (i.fullscreen) return { action: "hold", reason: "fullscreen" }
  return { action: "cycle", reason: "" }
}

// twilight-wallpapers list: "selected<TAB>path", then "path<TAB>own|added".
function parseWallpapers(text) {
  var out = { selected: "", items: [] }
  var seen = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length && out.items.length < MAX_WALLPAPERS; i++) {
    var parts = lines[i].split("\t")
    if (parts.length !== 2 || parts[0].length > 4096) continue
    if (parts[0] === "selected") { if (parts[1].charAt(0) === "/") out.selected = parts[1]; continue }
    if (parts[0].charAt(0) !== "/" || seen[parts[0]]) continue
    if (parts[1] !== "own" && parts[1] !== "added") continue
    seen[parts[0]] = true
    var name = parts[0].slice(parts[0].lastIndexOf("/") + 1)
    out.items.push({
      path: parts[0],
      name: name,
      added: parts[1] === "added",
      video: /\.(mp4|m4v|mov|webm|mkv|avi)$/i.test(name)
    })
  }
  return out
}

// A local path as a file:// URL; every segment encoded, so '#' or '?' in a
// file name can't turn into a fragment or a query.
function fileUrl(path) {
  return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
}

// `omarchy-shell idle status` JSON -> the first app holding the screen awake,
// as "app: reason", or "" when none is.
function parseIdleStatus(text) {
  var r
  try { r = JSON.parse(String(text || "")) } catch (e) { return "" }
  var list = r && Array.isArray(r.appInhibitors) ? r.appInhibitors : []
  for (var i = 0; i < list.length; i++) {
    var app = list[i] && typeof list[i].app === "string" ? list[i].app.trim() : ""
    if (app) return app.slice(0, 40)
  }
  return ""
}

// ---------------------------------------------------------------- keyboard

// The panel's keyboard cursor, as pure moves over rows of stops. `rows` is
// [{ id, count, columns }] in screen order; a row with `columns` wraps like a
// grid. Rows with no stops (hidden) are skipped. Left/Right move along a row,
// Up/Down move a grid line or to the row above or below, keeping the column.
function moveCursor(rows, cur, dx, dy) {
  var live = []
  for (var k = 0; k < (rows || []).length; k++) if (rows[k] && rows[k].count > 0) live.push(rows[k])
  if (!live.length) return { row: "", index: 0 }
  var r = -1
  for (var j = 0; j < live.length; j++) if (cur && live[j].id === cur.row) r = j
  if (r < 0) return { row: live[0].id, index: 0 }
  var row = live[r]
  var cols = row.columns > 0 ? row.columns : row.count
  var i = Math.max(0, Math.min(row.count - 1, cur.index | 0))
  if (dx) return { row: row.id, index: Math.max(0, Math.min(row.count - 1, i + (dx > 0 ? 1 : -1))) }
  if (!dy) return { row: row.id, index: i }
  if (dy > 0 && i + cols < row.count) return { row: row.id, index: i + cols }
  if (dy < 0 && i - cols >= 0) return { row: row.id, index: i - cols }
  var n = r + (dy > 0 ? 1 : -1)
  if (n < 0 || n >= live.length) return { row: row.id, index: i }
  var next = live[n]
  var ncols = next.columns > 0 ? next.columns : next.count
  var col = i % cols
  var start = dy > 0 ? 0 : Math.floor((next.count - 1) / ncols) * ncols
  return { row: next.id, index: Math.min(next.count - 1, start + Math.min(col, ncols - 1)) }
}

// A cursor kept on a row that has since lost stops (a list shrank, a section hid).
function clampCursor(rows, cur) {
  return moveCursor(rows, cur, 0, 0)
}

// ---------------------------------------------------------------- display

// For text handed to sinks Twilight cannot set to PlainText (the bar tooltip,
// notifications): markup-shaped input loses its brackets.
function plainText(value) {
  return String(value === undefined || value === null ? "" : value)
    .replace(/</g, "‹").replace(/>/g, "›").replace(/&/g, "＆").slice(0, 200)
}

// Hours and minutes until `target`, rounded up to the minute.
function until(now, target) {
  if (!target) return null
  var mins = Math.max(0, Math.ceil((target - now) / 60000))
  return { hours: Math.floor(mins / 60), minutes: mins % 60 }
}

// Fractions of the 24 hours of `now`'s day for the timeline.
function timeline(now, today) {
  if (!today) return null
  var start = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
  function frac(t) { return Math.max(0, Math.min(1, (t - start) / 86400000)) }
  return { day: frac(today.day.getTime()), night: frac(today.night.getTime()), now: frac(now.getTime()) }
}
