// Run with: TZ=Europe/Copenhagen node --test tests/
// Model.js is a QML JavaScript library; dropping its pragma line makes it
// plain JavaScript that node can evaluate.
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")

const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(/^\.pragma library\s*$/m, "")
const names = [...source.matchAll(/^(?:function|var) ([A-Za-z_]\w*)/gm)].map((m) => m[1])
const M = new Function(source + "\nreturn {" + names.join(",") + "}")()

const CPH = { latitude: 55.6761, longitude: 12.5683, name: "Copenhagen", source: "weather" }
const TROMSO = { latitude: 69.65, longitude: 18.96, name: "Tromsø", source: "weather" }
const SUN = M.normalizeSettings({ day: "white", night: "tokyo-night" })
const at = (s) => new Date(s)
const hm = (d) => d.toTimeString().slice(0, 5)

function input(over) {
  return Object.assign({
    enabled: true, wanted: "white", day: "white", night: "tokyo-night", current: "tokyo-night",
    token: "2026-12-12-day", handled: "2026-12-11-night", gentle: true, busy: "", fullscreen: false,
    idle: false, grace: false, pendingSince: 0, now: 0
  }, over)
}

test("timezone is Copenhagen for these tests", () => {
  assert.equal(new Date("2026-06-21T12:00:00").getTimezoneOffset(), -120)
})

test("settings: defaults, clamping and bad values", () => {
  const s = M.normalizeSettings({ sunriseOffset: 999, sunsetOffset: "abc", schedule: "weird", day: "../etc", dayStart: "25:00", gentle: "yes" })
  assert.equal(s.sunriseOffset, 180)
  assert.equal(s.sunsetOffset, 0)
  assert.equal(s.schedule, "sun")
  assert.equal(s.day, "")
  assert.equal(s.dayStart, "07:00")
  assert.equal(s.gentle, true)
  assert.deepEqual(M.parseSettings("{not json"), M.defaults())
  const same = M.normalizeSettings({ dayStart: "08:00", nightStart: "08:00" })
  assert.equal(same.dayStart, "07:00")
  assert.equal(same.nightStart, "19:00")
})

test("only a complete settings file counts", () => {
  assert.equal(M.isSettingsText('{"day":"white"}'), true)
  assert.equal(M.isSettingsText(""), false)
  assert.equal(M.isSettingsText('{"day":"wh'), false)
  assert.equal(M.isSettingsText("[]"), false)
  assert.equal(M.isSettingsText("null"), false)
})

test("theme slugs refuse paths and shell-shaped names", () => {
  for (const bad of ["..", "a/b", "../x", "Tokyo Night", "-x", "a;rm", "", "x".repeat(65)])
    assert.equal(M.validSlug(bad), false, bad)
  for (const good of ["tokyo-night", "catppuccin-latte", "retro-82", "a.b_c"])
    assert.equal(M.validSlug(good), true, good)
  assert.equal(M.slugOf("Catppuccin Latte"), "catppuccin-latte")
  assert.equal(M.displayName("catppuccin-latte"), "Catppuccin Latte")
})

test("catalog parsing is bounded, deduplicated and validated", () => {
  const themes = M.parseCatalog("white\tlight\ntokyo-night\tdark\nwhite\tlight\n../bad\tdark\nodd\tsepia\n")
  assert.deepEqual(themes.map((t) => t.slug), ["odd", "tokyo-night", "white"])
  assert.equal(themes.find((t) => t.slug === "odd").mode, "")
  const many = Array.from({ length: 900 }, (_, i) => `t${i}\tdark`).join("\n")
  assert.equal(M.parseCatalog(many).length, 500)
})

test("first run seeds the pair from the theme on screen", () => {
  const themes = M.parseCatalog("white\tlight\ncatppuccin-latte\tlight\ntokyo-night\tdark\ntokyo-night-storm\tdark\n")
  assert.deepEqual(M.seedPair(themes, "tokyo-night-storm"), { day: "catppuccin-latte", night: "tokyo-night-storm" })
  assert.deepEqual(M.seedPair(themes, "white"), { day: "white", night: "tokyo-night" })
  const opts = M.themeOptions(themes, "light")
  assert.deepEqual(opts.slice(0, 2).map((o) => o.value), ["catppuccin-latte", "white"])
})

test("weather location: valid, invalid, oversized name", () => {
  assert.equal(M.parseWeatherLocation('{"name":"Copenhagen","latitude":55.6761,"longitude":12.5683}').name, "Copenhagen")
  assert.equal(M.parseWeatherLocation('{"latitude":"55","longitude":12}'), null)
  assert.equal(M.parseWeatherLocation('{"latitude":95,"longitude":12}'), null)
  assert.equal(M.parseWeatherLocation("nope"), null)
  assert.equal(M.parseWeatherLocation(`{"name":"${"x".repeat(500)}","latitude":1,"longitude":2}`).name.length, 80)
})

test("timezone location from ISO 6709", () => {
  const cph = M.parseZoneLocation("Europe/Copenhagen\t+5540+01235\n")
  assert.equal(cph.name, "Copenhagen")
  assert.ok(Math.abs(cph.latitude - 55.6667) < 0.001 && Math.abs(cph.longitude - 12.5833) < 0.001)
  const ny = M.parseZoneLocation("America/New_York\t+404251-0740023")
  assert.equal(ny.name, "New York")
  assert.ok(Math.abs(ny.latitude - 40.714) < 0.001 && Math.abs(ny.longitude + 74.0064) < 0.001)
  assert.equal(M.parseZoneLocation("UTC"), null)
  assert.equal(M.parseZoneLocation(""), null)
})

// Expected times match timeanddate.com for Copenhagen to the minute (its
// 2026-12-12 sunset reads 15:36; the 30 seconds between are rounding).
test("sun: Copenhagen midsummer and midwinter", () => {
  const summer = M.sunTimes(at("2026-06-21T12:00:00"), CPH.latitude, CPH.longitude)
  assert.equal(hm(summer.sunrise), "04:25")
  assert.equal(hm(summer.sunset), "21:57")
  const winter = M.sunTimes(at("2026-12-12T12:00:00"), CPH.latitude, CPH.longitude)
  assert.equal(hm(winter.sunrise), "08:29")
  assert.equal(hm(winter.sunset), "15:37")
})

test("sun: polar night and midnight sun fall back to fixed times", () => {
  assert.equal(M.sunTimes(at("2026-12-21T12:00:00"), TROMSO.latitude, TROMSO.longitude), null)
  const b = M.boundaries(at("2026-12-21T12:00:00"), SUN, TROMSO)
  assert.equal(b.source, "fallback")
  assert.equal(b.reason, "polar")
  assert.equal(hm(b.day), "07:00")
  assert.equal(M.boundaries(at("2026-06-21T12:00:00"), SUN, TROMSO).reason, "polar")
})

test("no location falls back to fixed times", () => {
  const b = M.boundaries(at("2026-12-12T12:00:00"), SUN, null)
  assert.equal(b.source, "fallback")
  assert.equal(b.reason, "location")
})

test("offsets move the boundaries", () => {
  const s = M.normalizeSettings({ day: "white", night: "tokyo-night", sunriseOffset: -30, sunsetOffset: 45 })
  const b = M.boundaries(at("2026-12-12T12:00:00"), s, CPH)
  assert.equal(hm(b.day), "07:59")
  assert.equal(hm(b.night), "16:22")
})

test("periods: before sunrise is last night, tokens are stable", () => {
  const early = M.periodAt(at("2026-12-12T03:00:00"), SUN, CPH)
  assert.equal(early.slot, "night")
  assert.equal(early.token, "2026-12-11-night")
  assert.equal(hm(early.next), "08:29")
  const noon = M.periodAt(at("2026-12-12T12:00:00"), SUN, CPH)
  assert.equal(noon.slot, "day")
  assert.equal(noon.token, "2026-12-12-day")
  assert.equal(noon.nextSlot, "night")
  const late = M.periodAt(at("2026-12-12T23:30:00"), SUN, CPH)
  assert.equal(late.token, "2026-12-12-night")
  assert.equal(late.next.getDate(), 13)
  // Changing an offset inside a period keeps its token, so it is not redone.
  const shifted = M.normalizeSettings(Object.assign({}, SUN, { sunsetOffset: 30 }))
  assert.equal(M.periodAt(at("2026-12-12T23:30:00"), shifted, CPH).token, late.token)
})

test("fixed times, including an inverted schedule", () => {
  const fixed = M.normalizeSettings({ schedule: "fixed", dayStart: "06:30", nightStart: "21:00" })
  assert.equal(M.periodAt(at("2026-12-12T06:29:00"), fixed, CPH).slot, "night")
  assert.equal(M.periodAt(at("2026-12-12T06:30:00"), fixed, CPH).slot, "day")
  const shift = M.normalizeSettings({ schedule: "fixed", dayStart: "22:00", nightStart: "10:00" })
  const p = M.periodAt(at("2026-12-12T03:00:00"), shift, CPH)
  assert.equal(p.slot, "day")
  assert.equal(p.token, "2026-12-11-day")
  assert.equal(M.periodAt(at("2026-12-12T12:00:00"), shift, CPH).slot, "night")
})

test("decide: off, unset, done", () => {
  assert.equal(M.decide(input({ enabled: false })).action, "off")
  assert.equal(M.decide(input({ wanted: "" })).action, "unset")
  assert.equal(M.decide(input({ handled: "2026-12-12-day" })).action, "done")
})

test("decide: already right is recorded", () => {
  assert.deepEqual(M.decide(input({ current: "white" })), { action: "record", reason: "already" })
})

test("decide: a theme outside the pair is left alone", () => {
  assert.deepEqual(M.decide(input({ current: "gruvbox" })), { action: "record", reason: "aside" })
})

test("decide: gentle off switches on time", () => {
  assert.equal(M.decide(input({ gentle: false, busy: "steam" })).action, "switch")
})

test("decide: an app holding the screen awake holds, even when idle or long overdue", () => {
  const r = M.decide(input({ busy: "steam", idle: true, grace: true, pendingSince: 1, now: 1e9 }))
  assert.deepEqual(r, { action: "hold", reason: "app" })
})

test("decide: fullscreen holds while you are active, not once you step away", () => {
  assert.deepEqual(M.decide(input({ fullscreen: true, pendingSince: 1, now: 1e9 })), { action: "hold", reason: "fullscreen" })
  assert.deepEqual(M.decide(input({ fullscreen: true, idle: true })), { action: "switch", reason: "idle" })
})

test("decide: login or resume grace switches straight away", () => {
  assert.deepEqual(M.decide(input({ grace: true })), { action: "switch", reason: "grace" })
})

test("decide: active user waits, then switches after the limit", () => {
  assert.equal(M.decide(input({ pendingSince: 1000, now: 1000 + M.MAX_WAIT_MS - 1 })).action, "wait")
  assert.deepEqual(M.decide(input({ pendingSince: 1000, now: 1000 + M.MAX_WAIT_MS })), { action: "switch", reason: "waited" })
  assert.equal(M.decide(input({ pendingSince: 0, now: 1e12 })).action, "wait")
})

test("idle status parsing", () => {
  assert.equal(M.parseIdleStatus('{"appInhibitors":[{"app":"steam","reason":"Playing a game"}],"idle":false}'), "steam")
  assert.equal(M.parseIdleStatus('{"appInhibitors":[]}'), "")
  assert.equal(M.parseIdleStatus('{"appInhibitors":[{"app":"  "}]}'), "")
  assert.equal(M.parseIdleStatus("garbage"), "")
})

test("state parsing rejects junk", () => {
  assert.deepEqual(M.parseState('{"handled":"2026-12-12-day","pendingSince":5}'), { handled: "2026-12-12-day", pendingSince: 5, cycledAt: 0, cycledSession: "", history: [] })
  assert.deepEqual(M.parseState('{"handled":42,"pendingSince":-1,"cycledAt":"x","history":{}}'), { handled: "", pendingSince: 0, cycledAt: 0, cycledSession: "", history: [] })
  assert.deepEqual(M.parseState(""), { handled: "", pendingSince: 0, cycledAt: 0, cycledSession: "", history: [] })
})

test("markup-shaped names are neutralized for tooltips and notifications", () => {
  const out = M.plainText('<img src="https://example.invalid/t">&amp;')
  assert.ok(!/[<>&]/.test(out))
  assert.equal(M.plainText("x".repeat(500)).length, 200)
})

test("until and timeline", () => {
  assert.deepEqual(M.until(at("2026-12-12T12:00:00"), at("2026-12-12T15:37:30")), { hours: 3, minutes: 38 })
  const p = M.periodAt(at("2026-12-12T12:00:00"), SUN, CPH)
  const t = M.timeline(at("2026-12-12T12:00:00"), p.today)
  assert.ok(t.day > 0.35 && t.day < 0.36 && t.now === 0.5 && t.night > 0.65 && t.night < 0.66)
})

test("settings: cycling defaults off at an hour, and only offered choices pass", () => {
  assert.equal(M.defaults().cycle, false)
  assert.equal(M.normalizeSettings({}).cycleEvery, "1h")
  assert.equal(M.normalizeSettings({ cycleEvery: "login" }).cycleEvery, "login")
  assert.equal(M.normalizeSettings({ cycleEvery: "5m" }).cycleEvery, "1h")
  assert.equal(M.normalizeSettings({ cycleMinutes: 120 }).cycleEvery, "2h")   // older key
  assert.equal(M.normalizeSettings({ cycleEvery: "4h", cycleMinutes: 30 }).cycleEvery, "4h")
  assert.ok(!("cycleMinutes" in M.normalizeSettings({ cycleMinutes: 30 })))
  assert.equal(M.normalizeSettings({ cycle: "yes" }).cycle, false)
})

test("state: old files load, history is bounded and cleaned", () => {
  const old = M.parseState('{"handled":"2026-12-13-day","pendingSince":0}')
  assert.deepEqual(old, { handled: "2026-12-13-day", pendingSince: 0, cycledAt: 0, cycledSession: "", history: [] })
  let h = []
  for (let i = 1; i <= 12; i++) h = M.recordSwitch(h, { at: i, from: "a", to: "b", reason: "idle", held: 0 })
  assert.equal(h.length, M.HISTORY_LIMIT)
  assert.equal(h[0].at, 12)
  const dirty = M.parseState(JSON.stringify({ history: [
    { at: 5, to: "../etc", reason: "idle" },
    { at: 6, to: "white", reason: "<b>" },
    { at: 7, from: "<x>", to: "white", reason: "manual", held: -3 }
  ] }))
  assert.deepEqual(dirty.history, [{ at: 7, from: "", to: "white", reason: "manual", held: 0, heldFor: "" }])
  const round = M.parseState(M.serializeState({ handled: "x", cycledAt: 9, history: h }))
  assert.equal(round.cycledAt, 9)
  assert.equal(round.history.length, M.HISTORY_LIMIT)
})

test("describeSwitch: a readable log line", () => {
  assert.equal(M.describeSwitch({ from: "tokyo-night-storm", to: "catppuccin-latte", reason: "grace", held: 0 }),
    "tokyo-night-storm -> catppuccin-latte (grace)")
  assert.equal(M.describeSwitch({ from: "", to: "white", reason: "idle", held: 14 * 60000 }), "? -> white (idle, held 14 min)")
})

test("decideCycle: interval, holds, and a quiet spell after a theme switch", () => {
  const H = 3600000
  const base = { cycle: true, applying: false, every: "1h", cycledAt: 1000, switchedAt: 0, busy: "", fullscreen: false, uptime: H }
  assert.equal(M.decideCycle(Object.assign({}, base, { cycle: false, now: 10 * H })).action, "off")
  assert.equal(M.decideCycle(Object.assign({}, base, { applying: true, now: 10 * H })).action, "off")
  assert.deepEqual(M.decideCycle(Object.assign({}, base, { cycledAt: 0, now: 10 * H })), { action: "wait", reason: "start" })
  assert.equal(M.decideCycle(Object.assign({}, base, { now: 1000 + H - 1 })).action, "wait")
  assert.equal(M.decideCycle(Object.assign({}, base, { now: 1000 + H })).action, "cycle")
  assert.deepEqual(M.decideCycle(Object.assign({}, base, { busy: "steam", now: 2 * H })), { action: "hold", reason: "app" })
  assert.deepEqual(M.decideCycle(Object.assign({}, base, { fullscreen: true, now: 2 * H })), { action: "hold", reason: "fullscreen" })
  // A theme switch restarts the count: its remembered wallpaper stays up for a full interval.
  assert.equal(M.decideCycle(Object.assign({}, base, { switchedAt: 2 * H, now: 3 * H - 1 })).action, "wait")
  assert.equal(M.decideCycle(Object.assign({}, base, { switchedAt: 2 * H, now: 3 * H })).action, "cycle")
  // Only a switch on record (first cycle after enabling was never saved) still counts.
  assert.equal(M.decideCycle(Object.assign({}, base, { cycledAt: 0, switchedAt: 5, now: 5 + H })).action, "cycle")
  // Overdue from before a reboot: still waits for the desktop to settle first.
  assert.equal(M.decideCycle(Object.assign({}, base, { now: 10 * H, uptime: 2000 })).action, "wait")
})

test("decideCycle: once per login, after the desktop settles", () => {
  const base = { cycle: true, applying: false, every: "login", session: "abc_123", cycledSession: "", uptime: 60000,
    cycledAt: 0, switchedAt: 0, busy: "", fullscreen: false, now: 0 }
  assert.equal(M.decideCycle(base).action, "cycle")
  // The same login (a shell restart) doesn't cycle again.
  assert.equal(M.decideCycle(Object.assign({}, base, { cycledSession: "abc_123" })).action, "wait")
  assert.equal(M.decideCycle(Object.assign({}, base, { uptime: 3000 })).action, "wait")
  // A theme switch at login doesn't delay it, and the interval doesn't apply.
  assert.equal(M.decideCycle(Object.assign({}, base, { switchedAt: 1, now: 2 })).action, "cycle")
  assert.equal(M.decideCycle(Object.assign({}, base, { busy: "steam" })).action, "hold")
  assert.equal(M.decideCycle(Object.assign({}, base, { session: "" })).action, "off")
  assert.equal(M.decideCycle(Object.assign({}, base, { session: "../x y" })).action, "off")
  assert.equal(M.parseState('{"cycledSession":"<b>"}').cycledSession, "")
})

test("parseWallpapers: keeps absolute media paths, drops junk", () => {
  const w = M.parseWallpapers([
    "selected\t/t/backgrounds/2-b.jpg",
    "/t/backgrounds/1-a.jpg\town",
    "/t/backgrounds/2-b.jpg\town",
    "/u/loop.MP4\tadded",
    "/u/loop.MP4\tadded",
    "relative.jpg\town",
    "/x.jpg\tweird",
    "/x\ty\tz",
    ""
  ].join("\n"))
  assert.equal(w.selected, "/t/backgrounds/2-b.jpg")
  assert.deepEqual(w.items.map((i) => [i.name, i.added, i.video]), [["1-a.jpg", false, false], ["2-b.jpg", false, false], ["loop.MP4", true, true]])
  assert.deepEqual(M.parseWallpapers(""), { selected: "", items: [] })
})

test("fileUrl: file names can't become a query or fragment", () => {
  assert.equal(M.fileUrl("/home/a b/#1?.jpg"), "file:///home/a%20b/%231%3F.jpg")
})

test("moveCursor: rows, grids, hidden rows and edges", () => {
  const rows = [
    { id: "auto", count: 1 },
    { id: "themes", count: 2 },
    { id: "hidden", count: 0 },
    { id: "tiles", count: 7, columns: 3 },
    { id: "every", count: 5 }
  ]
  const at = (row, index) => ({ row, index })
  assert.deepEqual(M.moveCursor(rows, at("auto", 0), 0, 1), at("themes", 0))
  assert.deepEqual(M.moveCursor(rows, at("themes", 1), 0, 1), at("tiles", 1))      // skips the hidden row, keeps the column
  assert.deepEqual(M.moveCursor(rows, at("tiles", 1), 0, 1), at("tiles", 4))       // next grid line
  assert.deepEqual(M.moveCursor(rows, at("tiles", 5), 0, 1), at("every", 2))       // last line -> next row, same column
  assert.deepEqual(M.moveCursor(rows, at("every", 4), 0, -1), at("tiles", 6))      // up lands on the grid's last line
  assert.deepEqual(M.moveCursor(rows, at("tiles", 4), 0, -1), at("tiles", 1))
  assert.deepEqual(M.moveCursor(rows, at("tiles", 1), 0, -1), at("themes", 1))
  assert.deepEqual(M.moveCursor(rows, at("themes", 1), 1, 0), at("themes", 1))     // right edge stays
  assert.deepEqual(M.moveCursor(rows, at("themes", 0), -1, 0), at("themes", 0))
  assert.deepEqual(M.moveCursor(rows, at("auto", 0), 0, -1), at("auto", 0))        // top edge stays
  assert.deepEqual(M.moveCursor(rows, at("every", 0), 0, 1), at("every", 0))       // bottom edge stays
  assert.deepEqual(M.moveCursor(rows, at("gone", 3), 0, 1), at("auto", 0))         // unknown row -> start
  assert.deepEqual(M.clampCursor(rows, at("tiles", 9)), at("tiles", 6))            // shrunk list
  assert.deepEqual(M.moveCursor([], at("auto", 0), 0, 1), at("", 0))
})

test("parseWallpapers and helpers: limits and odd names", () => {
  assert.equal(M.parseWallpapers("selected\trelative.jpg").selected, "")
  assert.equal(M.parseWallpapers("/" + "a".repeat(5000) + ".jpg\town").items.length, 0)
  const many = Array.from({ length: M.MAX_WALLPAPERS + 20 }, (_, i) => "/p/" + i + ".jpg\town").join("\n")
  assert.equal(M.parseWallpapers(many).items.length, M.MAX_WALLPAPERS)
  assert.equal(M.fileUrl("/p/100%/æøå.jpg"), "file:///p/100%25/%C3%A6%C3%B8%C3%A5.jpg")
  assert.equal(M.validSession("a".repeat(129)), false)
  assert.equal(M.describeSwitch({ from: "a", to: "b", reason: "manual", held: 59000 }), "a -> b (manual)")
})

test("screencast events: a set of running captures, as Hyprland reports them", () => {
  let a = {}
  a = M.applyScreencast(a, "1,monitor,DP-1")
  a = M.applyScreencast(a, "1,window,firefox")
  assert.equal(Object.keys(a).length, 2)
  a = M.applyScreencast(a, "0,monitor,DP-1")
  assert.deepEqual(Object.keys(a), ["window,firefox"])
  a = M.applyScreencast(a, "garbage")
  assert.deepEqual(Object.keys(a), ["window,firefox"])
  a = M.applyScreencast(a, "0,window,firefox")
  assert.deepEqual(a, {})
  // The original event has no name; start and stop still pair up.
  assert.deepEqual(M.applyScreencast(M.applyScreencast({}, "1,monitor"), "0,monitor"), {})
})

test("decide and decideCycle: screen sharing holds, after apps, before fullscreen", () => {
  assert.deepEqual(M.decide(input({ sharing: true, now: 1 })), { action: "hold", reason: "sharing" })
  assert.deepEqual(M.decide(input({ sharing: true, busy: "steam" })), { action: "hold", reason: "app" })
  assert.deepEqual(M.decide(input({ sharing: true, grace: true })), { action: "hold", reason: "sharing" })
  assert.deepEqual(M.decide(input({ sharing: false, grace: true })), { action: "switch", reason: "grace" })
  const c = { cycle: true, applying: false, every: "1h", cycledAt: 1, switchedAt: 0, busy: "", fullscreen: false, uptime: 3600000, now: 3600001 }
  assert.deepEqual(M.decideCycle(Object.assign({}, c, { sharing: true })), { action: "hold", reason: "sharing" })
})

test("hold log: what a wait is for, safe to log and store", () => {
  assert.equal(M.describeWait("holding", "app", "steam"), "holding for steam")
  assert.equal(M.describeWait("holding", "app", "<img src=x>"), "holding for an app")
  assert.equal(M.describeWait("holding", "sharing", ""), "holding for screen sharing")
  assert.equal(M.describeWait("holding", "fullscreen", ""), "holding for fullscreen")
  assert.equal(M.describeWait("waiting", "", ""), "waiting for a pause (at most 20 min)")
  assert.equal(M.describeWait("steady", "", ""), "")
  assert.equal(M.holdSubjectFor("app", "steam"), "steam")
  assert.equal(M.holdSubjectFor("sharing", "steam"), "sharing")
  assert.equal(M.holdSubject("a\nb"), "")
  assert.equal(M.describeSwitch({ from: "a", to: "b", reason: "idle", held: 34 * 60000, heldFor: "steam" }),
    "a -> b (idle, held 34 min for steam)")
  assert.equal(M.describeSwitch({ from: "a", to: "b", reason: "idle", held: 30000, heldFor: "steam" }), "a -> b (idle)")
  const h = M.recordSwitch([], { at: 5, from: "a", to: "b", reason: "idle", held: 60000, heldFor: "bad\tname" })
  assert.equal(h[0].heldFor, "")
  assert.equal(M.recordSwitch([], { at: 5, from: "a", to: "b", reason: "idle", held: 60000, heldFor: "fullscreen" })[0].heldFor, "fullscreen")
})

test("screencast events: v1 then v2 pairs, as Hyprland sends a screenshot", () => {
  // Shell just started: the first capture's v1 start comes before any v2.
  let s = { captures: {}, v2: false }
  for (const [n, d] of [["screencast", "1,monitor"], ["screencastv2", "1,monitor,DP-1"],
                        ["screencast", "0,monitor"], ["screencastv2", "0,monitor,DP-1"]]) s = M.screencastEvent(s, n, d)
  assert.deepEqual(s, { captures: {}, v2: true })
  // A share running while a screenshot comes and goes stays counted.
  s = M.screencastEvent(s, "screencastv2", "1,window,firefox")
  s = M.screencastEvent(s, "screencast", "1,monitor")
  s = M.screencastEvent(s, "screencastv2", "1,monitor,DP-1")
  s = M.screencastEvent(s, "screencastv2", "0,monitor,DP-1")
  assert.deepEqual(Object.keys(s.captures), ["window,firefox"])
  // Older Hyprland, v1 only, still pairs up.
  let old = M.screencastEvent(undefined, "screencast", "1,monitor")
  old = M.screencastEvent(old, "screencast", "0,monitor")
  assert.deepEqual(old, { captures: {}, v2: false })
  assert.equal(M.screencastEvent(old, "workspace", "2"), old)
})

test("nextCycleAt: when the timer should wake for a timed wallpaper change", () => {
  const H = 3600000, base = { cycle: true, every: "1h", cycledAt: 10 * H, switchedAt: 0, startedAt: 0 }
  assert.equal(M.nextCycleAt(base), 11 * H)
  assert.equal(M.nextCycleAt({ ...base, switchedAt: 10.5 * H }), 11.5 * H)   // a theme change restarts the count
  assert.equal(M.nextCycleAt({ ...base, every: "30m" }), 10.5 * H)
  assert.equal(M.nextCycleAt({ ...base, startedAt: 12 * H }), 12 * H + M.LOGIN_SETTLE_MS) // overdue at start: after settling
  assert.equal(M.nextCycleAt({ ...base, every: "login" }), 0)
  assert.equal(M.nextCycleAt({ ...base, cycle: false }), 0)
  assert.equal(M.nextCycleAt({ ...base, cycledAt: 0 }), 0)
})
