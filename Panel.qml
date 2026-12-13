pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Everything Twilight does, on one card: what is on screen and until when,
// today's day and night on a 24 hour line, the theme for each half of the
// day, and when the switch happens.
Panel {
  id: root
  moduleName: "daejey.twilight"
  ipcTarget: "daejey.twilight.panel"

  property var hostWidget: null
  property Item anchorItem: null
  property var service: null

  readonly property var barIdentity: hostWidget || root
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.6)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property bool ready: !!service && service.ready === true
  readonly property var config: ready ? service.config : Model.defaults()
  readonly property bool fixed: config.schedule === "fixed"
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)
  property date now: new Date()
  property string timeError: ""

  // The keyboard cursor, Omarchy's way: nothing is highlighted until a key or
  // the mouse arrives, then exactly one control is. Hovering moves the same
  // cursor, so keyboard and mouse never show two highlights.
  property bool cursorActive: false
  property string cursorRow: "auto"
  property int cursorIndex: 0

  function at(row, index) { return cursorActive && cursorRow === row && cursorIndex === (index || 0) }
  function hoverAt(row, index) { cursorActive = true; cursorRow = row; cursorIndex = index || 0 }

  // Every stop, in screen order. Hidden sections have no stops.
  readonly property var cursorRows: [
    { id: "auto", count: 1 },
    { id: "themes", count: 2 },
    { id: "actions", count: 2 },
    { id: "schedule", count: config.enabled ? 2 : 0 },
    { id: "offsets", count: config.enabled && !fixed ? 2 : 0 },
    { id: "times", count: config.enabled && fixed ? 2 : 0 },
    { id: "gentle", count: config.enabled ? 1 : 0 },
    { id: "dayMore", count: dayStrip.visible && !dayStrip.fits ? 1 : 0 },
    { id: "dayTiles", count: dayStrip.visible ? dayStrip.shown.length + 1 : 0, columns: dayStrip.lineCount },
    { id: "nightMore", count: nightStrip.visible && !nightStrip.fits ? 1 : 0 },
    { id: "nightTiles", count: nightStrip.visible ? nightStrip.shown.length + 1 : 0, columns: nightStrip.lineCount },
    { id: "cycle", count: 1 },
    { id: "cycleEvery", count: config.cycle ? cycleChoices.length : 0 }
  ]
  onCursorRowsChanged: {
    var c = Model.clampCursor(cursorRows, { row: cursorRow, index: cursorIndex })
    cursorRow = c.row; cursorIndex = c.index
  }

  readonly property var cycleChoices: Model.CYCLE_CHOICES

  function moveCursor(dx, dy) {
    var c = Model.moveCursor(cursorRows, { row: cursorRow, index: cursorIndex }, dx, dy)
    cursorRow = c.row; cursorIndex = c.index
  }

  function stripFor(row) { return row.indexOf("day") === 0 ? dayStrip : nightStrip }

  function activateCursor() {
    if (!service) return
    var i = cursorIndex
    switch (cursorRow) {
    case "auto": service.setEnabled(!config.enabled); break
    case "themes": (i === 0 ? dayDrop : nightDrop).toggle(); break
    case "actions": service.switchTo(i === 0 ? "day" : "night"); break
    case "schedule": service.setSchedule(i === 0 ? "sun" : "fixed"); break
    case "offsets": (i === 0 ? sunriseNum : sunsetNum).field.forceActiveFocus(); break
    case "times": (i === 0 ? dayField : nightField).forceActiveFocus(); break
    case "gentle": service.setGentle(!config.gentle); break
    case "dayMore": case "nightMore": stripFor(cursorRow).expanded = !stripFor(cursorRow).expanded; break
    case "dayTiles": case "nightTiles": stripFor(cursorRow).activate(i); break
    case "cycle": service.setCycle(!config.cycle); break
    case "cycleEvery": service.setCycleEvery(cycleChoices[i]); break
    }
  }

  // Delete on a picture you added removes it.
  function deleteAtCursor() {
    if (cursorRow === "dayTiles" || cursorRow === "nightTiles") stripFor(cursorRow).remove(cursorIndex)
  }

  // Keep the cursor in view when the panel is taller than the screen allows.
  function reveal(item) {
    if (!item || !flick) return
    Qt.callLater(function () {
      var margin = Style.spacing.md
      var top = item.mapToItem(flick.contentItem, 0, 0).y
      var bottom = top + item.height
      var maxY = Math.max(0, flick.contentHeight - flick.height)
      if (top < flick.contentY + margin) flick.contentY = Math.max(0, top - margin)
      else if (bottom > flick.contentY + flick.height - margin) flick.contentY = Math.min(maxY, bottom + margin - flick.height)
    })
  }

  // Leave a field with Return or Escape and the cursor carries on from it.
  function backToCursor() { keyCatcher.forceActiveFocus() }

  function switchPanel(direction) {
    if (bar && typeof bar.switchPanelFrom === "function") return bar.switchPanelFrom(barIdentity, direction)
    return false
  }

  function clock(date) { return date ? date.toLocaleTimeString(locale, Locale.ShortFormat) : "" }

  function themeOptions(mode) {
    if (!ready) return []
    return Model.themeOptions(service.themes, mode).map(function (row) {
      return {
        value: row.value,
        label: row.label,
        description: row.mode === "light" ? tr.t("theme.light") : row.mode === "dark" ? tr.t("theme.dark") : ""
      }
    })
  }

  function saveTimes() {
    if (!ready) return
    if (service.setTimes(dayField.text, nightField.text)) timeError = ""
    else timeError = tr.t("schedule.badTime")
  }

  // The status line under the title. The switch beside it already shows
  // whether auto switch is on, so while it's off this says when the sun next
  // turns instead of repeating "off", and the line keeps its shape.
  readonly property string heroMeta: {
    if (ready && service.phase === "off") {
      let at = status.nextAt
      if (!at) return ""
      return tr.t((service.period.nextSlot === "day" ? "meta.next.day" : "meta.next.night") + (fixed ? "Fixed" : "")).arg(at)
    }
    var line = status.text
    // The countdown only while following the schedule; "by choice" needs the room.
    if (ready && service.phase === "steady") {
      let rel = status.relative(now)
      if (rel) line = tr.t("meta.withCountdown").arg(line).arg(rel)
    }
    return line
  }

  readonly property string lastSwitchText: {
    var e = ready ? service.lastSwitch : null
    if (!e) return ""
    var when = new Date(e.at)
    var sameDay = when.toDateString() === now.toDateString()
    var at = sameDay ? clock(when) : tr.t("last.dayAt").arg(when.toLocaleString(locale, "ddd")).arg(clock(when))
    var why = tr.t("last." + e.reason)
    var mins = Math.round(e.held / 60000)
    return mins >= 1 ? tr.t("last.lineHeld").arg(at).arg(why).arg(Commons.I18n.formatNumber(mins))
      : tr.t("last.line").arg(at).arg(why)
  }

  readonly property string scheduleNote: {
    if (!ready || fixed) return ""
    var loc = service.location
    return service.fallbackReason === "polar" ? tr.t("location.polar")
      : !loc ? tr.t("location.none")
      : loc.source === "weather" ? tr.t("location.weather").arg(loc.name)
      : tr.t("location.timezone").arg(loc.name)
  }

  onOpenedChanged: {
    if (!opened) return
    now = new Date()
    timeError = ""
    dayField.text = config.dayStart
    nightField.text = config.nightStart
    if (service) { service.refreshThemes(); service.refreshWallpapers() }
    cursorActive = false
    cursorRow = "auto"
    cursorIndex = 0
    Qt.callLater(function () { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  Commons.Translations { id: tr; directory: Qt.resolvedUrl("i18n") }

  StatusText { id: status; service: root.service; strings: tr }

  Timer {
    interval: 20000
    running: root.opened
    repeat: true
    onTriggered: root.now = new Date()
  }

  component Caption: Text {
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }

  // A setting as its name, with an optional note under it, and a switch at
  // the end centred against both, the way Omarchy's Toggle lays them out but
  // without the box. Clicking the text flips it too.
  component SwitchRow: Item {
    id: row
    property string label: ""
    property string note: ""
    property bool checked: false
    property string cursorId: ""
    signal toggled()
    implicitHeight: Math.max(words.implicitHeight, knob.implicitHeight)

    Column {
      id: words
      anchors.left: parent.left
      anchors.right: knob.left
      anchors.rightMargin: Style.spacing.controlGap
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xxs

      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: row.label
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
      Caption {
        width: parent.width
        visible: row.note !== ""
        text: row.note
      }
    }
    MouseArea {
      anchors.fill: words
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse) root.hoverAt(row.cursorId)
      onClicked: row.toggled()
    }
    ToggleSwitch {
      id: knob
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: row.checked
      hasCursor: root.at(row.cursorId)
      foreground: root.foreground
      accent: root.accent
      onHovered: function (on) { if (on) root.hoverAt(row.cursorId) }
      onHasCursorChanged: if (hasCursor) root.reveal(row)
      onToggled: row.toggled()
    }
  }

  // One theme's wallpapers as a grid of thumbnails that fills the panel's
  // width: one row until you ask for all of them, always including the one in
  // use. Click one to use it for that theme (now, if it's on screen), + adds
  // pictures from anywhere, × removes one you added.
  component WallpaperStrip: Column {
    id: strip
    // How far a picture sits inside its frame, and its matching corners.
    readonly property int inset: Math.round((Style.spacing.xs + Style.spacing.md) / 2)
    readonly property real innerRadius: Math.max(Style.cornerRadius - inset, Style.spacing.sm)
    property string slot: "day"
    property bool expanded: false
    readonly property var walls: root.ready ? root.service.wallpapers[slot] : null
    readonly property var items: walls ? walls.items : []
    readonly property string theme: root.config[slot] || ""
    readonly property bool busy: root.ready && root.service.wallpaperBusy
    readonly property real gap: Style.spacing.md
    readonly property string tilesRow: slot + "Tiles"
    readonly property string moreRow: slot + "More"
    // A row is `columns` pictures and a narrow + at the end, filling the width.
    readonly property real addWidth: Style.space(36)
    readonly property int columns: Math.max(2, Math.floor((width - addWidth) / (Style.space(64) + gap)))
    readonly property bool fits: items.length <= columns
    // Opened up, the + moves after the last picture, so each line of pictures
    // takes the whole width.
    readonly property bool grid: expanded && !fits
    readonly property real tileWidth: grid
      ? Math.floor((width - (columns - 1) * gap) / columns)
      : Math.floor((width - addWidth - columns * gap) / columns)
    readonly property real tileHeight: Math.round(tileWidth * 9 / 16)
    // Stops per screen line for the keyboard: one row of pictures and the +,
    // or, opened up, lines of pictures with the + after the last one.
    readonly property int lineCount: grid ? columns : columns + 1
    readonly property var shown: {
      if (expanded || fits) return items
      var row = items.slice(0, columns)
      var chosen = -1
      for (let i = 0; i < items.length; i++) if (items[i].path === walls.selected) chosen = i
      if (chosen >= columns) row[row.length - 1] = items[chosen]
      return row
    }
    spacing: Style.spacing.labelGap
    visible: theme !== ""

    function activate(i) {
      if (!root.service || busy) return
      if (i >= shown.length) root.service.addWallpapers(slot)
      else if (shown[i].path !== (walls ? walls.selected : "")) root.service.selectWallpaper(slot, shown[i].path)
    }
    function remove(i) {
      if (!root.service || busy || i >= shown.length) return
      var item = shown[i]
      if (item.added && item.path !== (walls ? walls.selected : "")) root.service.removeWallpaper(slot, item.path)
    }

    Item {
      width: parent.width
      height: Math.max(heading.implicitHeight, more.implicitHeight)

      Caption {
        id: heading
        anchors.left: parent.left
        anchors.right: more.visible ? more.left : parent.right
        anchors.rightMargin: more.visible ? Style.spacing.controlGap : 0
        anchors.verticalCenter: parent.verticalCenter
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        text: tr.t(strip.slot === "day" ? "title.day" : "title.night")
      }
      // Show all / Show less: a quiet button, and a cursor stop of its own.
      Button {
        id: more
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: !strip.fits
        text: strip.expanded ? tr.t("wall.less") : tr.t("wall.all").arg(Commons.I18n.formatNumber(strip.items.length))
        fontSize: Style.font.caption
        verticalPadding: Style.spacing.xxs
        horizontalPadding: Style.spacing.md
        hasCursor: root.at(strip.moreRow)
        foreground: root.foreground
        fontFamily: root.fontFamily
        onHovered: function (on) { if (on) root.hoverAt(strip.moreRow) }
        onClicked: strip.expanded = !strip.expanded
      }
    }

    Flow {
      width: parent.width
      spacing: strip.gap
      // Dimmed while a change is under way; tiles ignore clicks until it's done.
      opacity: strip.busy ? 0.5 : 1

      Repeater {
        model: strip.shown.concat([{ add: true }])

        delegate: Item {
          id: tile
          required property var modelData
          required property int index
          readonly property bool isAdd: modelData.add === true
          readonly property bool chosen: !isAdd && !!strip.walls && modelData.path === strip.walls.selected
          readonly property bool cursor: root.at(strip.tilesRow, index)
          width: tile.isAdd ? strip.addWidth : strip.tileWidth
          height: strip.tileHeight
          onCursorChanged: if (cursor) root.reveal(tile)

          // The frame: Omarchy's cursor and selection chrome, the picture inset.
          CursorSurface {
            anchors.fill: parent
            hasCursor: tile.cursor
            current: tile.chosen
            bordered: true
            foreground: root.foreground
            accent: root.accent
          }
          // A picture covers the surface's fill, where the cursor and the
          // selection would show, so both get a ring over it in the theme's
          // corner shape: accent for the one in use, the text colour for the
          // cursor, and a thicker accent ring when the cursor is on the one in use.
          Rectangle {
            anchors.fill: parent
            visible: (tile.chosen || tile.cursor) && !tile.isAdd
            color: "transparent"
            radius: Style.cornerRadius
            border.width: Math.max(2, Style.spacing.xxs) * (tile.chosen && tile.cursor ? 2 : 1)
            border.color: tile.chosen ? root.accent : root.foreground
            z: 1
          }
          // The picture, inset far enough that the cursor and selection ring
          // read around it, with corners that follow the frame's.
          Item {
            id: picture
            anchors.fill: parent
            anchors.margins: strip.inset
            visible: !tile.isAdd && !tile.modelData.video
            layer.enabled: visible
            layer.smooth: true
            layer.effect: MultiEffect {
              maskEnabled: true
              maskSource: pictureMask
              maskThresholdMin: 0.5
              maskSpreadAtMin: 1.0
            }
            SizedImage {
              anchors.fill: parent
              url: picture.visible ? Model.fileUrl(tile.modelData.path) : ""
              crop: true
              asynchronous: true
            }
          }
          Rectangle {
            id: pictureMask
            anchors.fill: picture
            visible: false
            layer.enabled: picture.visible
            radius: strip.innerRadius
            color: "white"
          }
          Text {
            anchors.centerIn: parent
            visible: tile.isAdd || tile.modelData.video
            textFormat: Text.PlainText
            text: tile.isAdd ? "\u{F0415}" : "\u{F0567}"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.icon
          }
          PanelToolTip {
            visible: tile.cursor && !(removeButton.visible && removeButton.hasCursor)
            text: tile.isAdd ? tr.t("wall.add") : Model.plainText(tile.modelData.name)
          }
          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            enabled: !strip.busy
            onContainsMouseChanged: if (containsMouse) root.hoverAt(strip.tilesRow, tile.index)
            onClicked: strip.activate(tile.index)
          }
          // Remove: only pictures you added, and not the one in use. Delete does it too.
          Rectangle {
            visible: !tile.isAdd && tile.modelData.added && !tile.chosen && tile.cursor
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Style.spacing.sm
            width: removeButton.size
            height: removeButton.size
            radius: Style.cornerRadius
            color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.85)
            PanelActionButton {
              id: removeButton
              anchors.centerIn: parent
              iconText: "\u{F0156}"
              tooltipText: tr.t("wall.remove")
              fontSize: Style.font.caption
              foreground: root.foreground
              enabled: !strip.busy
              onClicked: strip.remove(tile.index)
            }
          }
        }
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(content.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: dayField.activeFocus || nightField.activeFocus || dayDrop.popupOpen || nightDrop.popupOpen
        || sunriseNum.field.activeFocus || sunsetNum.field.activeFocus
      onMoveRequested: function (dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        root.moveCursor(dx, dy)
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onDeleteRequested: if (root.cursorActive) root.deleteAtCursor()
      onCloseRequested: root.close()
      onTabRequested: function (direction) { root.switchPanel(direction) }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: content
          width: parent.width
          spacing: Style.spacing.panelGap

          PanelHero {
            width: parent.width
            title: tr.t(status.slot === "night" ? "title.night" : "title.day")
            meta: root.heroMeta
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.ready && root.config.enabled ? 1 : 0.5
            // Auto switch: Twilight's own on/off, where Omarchy's panels keep theirs.
            trailingControl: Component {
              // The name sits above the switch so the status line keeps its width.
              Column {
                spacing: Style.spacing.xxs
                Caption {
                  anchors.horizontalCenter: parent.horizontalCenter
                  wrapMode: Text.NoWrap
                  text: tr.t("auto.short")
                  MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: if (containsMouse) root.hoverAt("auto")
                    onClicked: if (root.service) root.service.setEnabled(!root.config.enabled)
                  }
                }
                ToggleSwitch {
                  anchors.horizontalCenter: parent.horizontalCenter
                  hasCursor: root.at("auto")
                  onHovered: function (on) { if (on) root.hoverAt("auto") }
                  checked: root.config.enabled
                  foreground: root.foreground
                  accent: root.accent
                  onToggled: if (root.service) root.service.setEnabled(!root.config.enabled)
                }
              }
            }
            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: status.slot === "night" ? "\u{F0594}" : "\u{F0599}"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
          }

          // Today as a 24 hour line: the lit stretch is day, the tick is now.
          Item {
            id: line
            width: parent.width
            height: Style.space(30)
            visible: root.ready && !!root.service.period.today
            readonly property var frac: root.ready ? Model.timeline(root.now, root.service.period.today) : null
            readonly property bool mirrored: LayoutMirroring.enabled
            function xAt(f) { return (mirrored ? 1 - f : f) * width }

            Rectangle {
              id: track
              y: Style.space(6)
              width: parent.width
              height: Style.space(6)
              radius: height / 2
              color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
            }
            Repeater {
              // Day as one stretch, or two when the fixed times put night in the middle.
              model: !line.frac ? [] : line.frac.day <= line.frac.night
                ? [[line.frac.day, line.frac.night]]
                : [[0, line.frac.night], [line.frac.day, 1]]
              Rectangle {
                required property var modelData
                y: track.y
                height: track.height
                radius: track.radius
                x: Math.min(line.xAt(modelData[0]), line.xAt(modelData[1]))
                width: Math.abs(line.xAt(modelData[1]) - line.xAt(modelData[0]))
                color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.7)
              }
            }
            Rectangle {
              visible: !!line.frac
              width: Math.max(2, Style.space(2))
              height: Style.space(14)
              y: track.y + track.height / 2 - height / 2
              x: line.frac ? line.xAt(line.frac.now) - width / 2 : 0
              radius: width / 2
              color: root.foreground
            }
            Caption {
              y: Style.space(16)
              text: root.ready && root.service.period.today ? root.clock(root.service.period.today.day) : ""
              x: line.frac ? Math.max(0, Math.min(line.width - width, line.xAt(line.frac.day) - width / 2)) : 0
            }
            Caption {
              y: Style.space(16)
              text: root.ready && root.service.period.today ? root.clock(root.service.period.today.night) : ""
              x: line.frac ? Math.max(0, Math.min(line.width - width, line.xAt(line.frac.night) - width / 2)) : 0
            }
          }

          Row {
            id: themes
            width: parent.width
            spacing: Style.spacing.controlGap
            readonly property real cell: (width - spacing) / 2

            SearchableDropdown {
              id: dayDrop
              width: themes.cell
              hasCursor: root.at("themes", 0)
              onHovered: function (on) { if (on) root.hoverAt("themes", 0) }
              onHasCursorChanged: if (hasCursor) root.reveal(themes)
              label: tr.t("theme.day")
              placeholderText: tr.t("theme.search")
              fontFamily: root.fontFamily
              options: root.opened ? root.themeOptions("light") : []
              value: root.config.day
              onChanged: function (v) { if (root.service) root.service.setTheme("day", v) }
            }
            SearchableDropdown {
              id: nightDrop
              width: themes.cell
              hasCursor: root.at("themes", 1)
              onHovered: function (on) { if (on) root.hoverAt("themes", 1) }
              label: tr.t("theme.night")
              placeholderText: tr.t("theme.search")
              fontFamily: root.fontFamily
              options: root.opened ? root.themeOptions("dark") : []
              value: root.config.night
              onChanged: function (v) { if (root.service) root.service.setTheme("night", v) }
            }
          }

          Column {
            width: parent.width
            spacing: Style.spacing.labelGap

            Row {
              id: actions
              width: parent.width
              spacing: Style.spacing.controlGap
              readonly property real cell: (width - spacing) / 2

              // Day and Night as a pair: the lit one is on screen, the other switches.
              Button {
                width: actions.cell
                hasCursor: root.at("actions", 0)
                onHovered: function (on) { if (on) root.hoverAt("actions", 0) }
                onHasCursorChanged: if (hasCursor) root.reveal(actions)
                text: tr.t("action.day")
                iconText: "\u{F0599}"
                bordered: true
                selected: root.ready && root.service.showing === "day"
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: if (root.service) root.service.switchTo("day")
              }
              Button {
                width: actions.cell
                hasCursor: root.at("actions", 1)
                onHovered: function (on) { if (on) root.hoverAt("actions", 1) }
                text: tr.t("action.night")
                iconText: "\u{F0594}"
                bordered: true
                selected: root.ready && root.service.showing === "night"
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: if (root.service) root.service.switchTo("night")
              }
            }
            // Once something has switched, what happened last says more than the hint.
            Caption {
              width: parent.width
              text: root.lastSwitchText !== "" ? root.lastSwitchText
                : tr.t(!root.config.enabled ? "action.hintOff" : root.fixed ? "action.hintFixed" : "action.hint")
            }
          }

          // Only auto switch reads the schedule and the wait, so while it's off
          // they are dimmed and out of reach, as Omarchy's Bluetooth panel does
          // with its devices while the adapter is off. Kept in place, so turning
          // auto switch on doesn't move the panel.
          Column {
            width: parent.width
            spacing: Style.spacing.rowGap
            enabled: root.config.enabled
            opacity: enabled ? 1 : 0.5

            PanelSectionHeader {
              text: tr.t("schedule.header")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            ButtonGroup {
              id: scheduleGroup
              cursorIndex: root.cursorActive && root.cursorRow === "schedule" ? root.cursorIndex : -1
              onHovered: function (index, on) { if (on) root.hoverAt("schedule", index) }
              onCursorIndexChanged: if (cursorIndex >= 0) root.reveal(scheduleGroup)
              options: [
                { value: "sun", label: tr.t("schedule.sun") },
                { value: "fixed", label: tr.t("schedule.fixed") }
              ]
              value: root.config.schedule
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onChanged: function (v) { if (root.service) root.service.setSchedule(v) }
            }

            Row {
              id: offsets
              width: parent.width
              spacing: Style.spacing.controlGap
              visible: !root.fixed
              readonly property real cell: (width - spacing) / 2

              Column {
                width: offsets.cell
                spacing: Style.spacing.labelGap
                Keys.onReturnPressed: root.backToCursor()
                Keys.onEnterPressed: root.backToCursor()
                Keys.onEscapePressed: root.backToCursor()
                Caption { width: parent.width; text: tr.t("schedule.sunriseOffset") }
                NumberField {
                  id: sunriseNum
                  hasCursor: root.at("offsets", 0)
                  onHovered: function (on) { if (on) root.hoverAt("offsets", 0) }
                  onHasCursorChanged: if (hasCursor) root.reveal(offsets)
                  width: parent.width
                  fieldWidth: parent.width
                  from: -180
                  to: 180
                  stepSize: 5
                  value: root.config.sunriseOffset
                  foreground: root.foreground
                  accent: root.accent
                  fontFamily: root.fontFamily
                  onModified: function (v) { if (root.service) root.service.setOffsets(v, root.config.sunsetOffset) }
                }
              }
              Column {
                width: offsets.cell
                spacing: Style.spacing.labelGap
                Keys.onReturnPressed: root.backToCursor()
                Keys.onEnterPressed: root.backToCursor()
                Keys.onEscapePressed: root.backToCursor()
                Caption { width: parent.width; text: tr.t("schedule.sunsetOffset") }
                NumberField {
                  id: sunsetNum
                  hasCursor: root.at("offsets", 1)
                  onHovered: function (on) { if (on) root.hoverAt("offsets", 1) }
                  width: parent.width
                  fieldWidth: parent.width
                  from: -180
                  to: 180
                  stepSize: 5
                  value: root.config.sunsetOffset
                  foreground: root.foreground
                  accent: root.accent
                  fontFamily: root.fontFamily
                  onModified: function (v) { if (root.service) root.service.setOffsets(root.config.sunriseOffset, v) }
                }
              }
            }

            Row {
              id: times
              width: parent.width
              spacing: Style.spacing.controlGap
              visible: root.fixed
              readonly property real cell: (width - spacing) / 2

              Column {
                width: times.cell
                spacing: Style.spacing.labelGap
                Caption { text: tr.t("schedule.dayStarts") }
                TextField {
                  id: dayField
                  width: parent.width
                  hasCursor: root.at("times", 0)
                  Keys.onEscapePressed: root.backToCursor()
                  placeholderText: "07:00"
                  inputMethodHints: Qt.ImhDigitsOnly
                  maximumLength: 5
                  foreground: root.foreground
                  accent: root.accent
                  onEditingFinished: { root.saveTimes(); root.backToCursor() }
                }
              }
              Column {
                width: times.cell
                spacing: Style.spacing.labelGap
                Caption { text: tr.t("schedule.nightStarts") }
                TextField {
                  id: nightField
                  width: parent.width
                  hasCursor: root.at("times", 1)
                  Keys.onEscapePressed: root.backToCursor()
                  placeholderText: "19:00"
                  inputMethodHints: Qt.ImhDigitsOnly
                  maximumLength: 5
                  foreground: root.foreground
                  accent: root.accent
                  onEditingFinished: { root.saveTimes(); root.backToCursor() }
                }
              }
            }

            Caption {
              width: parent.width
              visible: root.timeError !== ""
              text: root.timeError
              color: Commons.Color.urgent
            }

            Caption {
              width: parent.width
              visible: text !== ""
              text: root.scheduleNote
            }

            SwitchRow {
              width: parent.width
              label: tr.t("gentle.label")
              cursorId: "gentle"
              checked: root.config.gentle
              onToggled: if (root.service) root.service.setGentle(!root.config.gentle)
            }
          }

          Column {
            width: parent.width
            spacing: Style.spacing.rowGap

            PanelSectionHeader {
              text: tr.t("wall.header")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            WallpaperStrip { id: dayStrip; width: parent.width; slot: "day" }
            WallpaperStrip { id: nightStrip; width: parent.width; slot: "night" }

            SwitchRow {
              width: parent.width
              label: tr.t("wall.cycle")
              cursorId: "cycle"
              checked: root.config.cycle
              onToggled: if (root.service) root.service.setCycle(!root.config.cycle)
            }

            ButtonGroup {
              id: cycleGroup
              // Dimmed rather than hidden while cycling is off, like the schedule.
              enabled: root.config.cycle
              opacity: enabled ? 1 : 0.5
              cursorIndex: root.cursorActive && root.cursorRow === "cycleEvery" ? root.cursorIndex : -1
              onHovered: function (index, on) { if (on) root.hoverAt("cycleEvery", index) }
              onCursorIndexChanged: if (cursorIndex >= 0) root.reveal(cycleGroup)
              options: [
                { value: "login", label: tr.t("wall.everyLogin") },
                { value: "30m", label: tr.t("wall.every30") },
                { value: "1h", label: tr.t("wall.every60") },
                { value: "2h", label: tr.t("wall.every120") },
                { value: "4h", label: tr.t("wall.every240") }
              ]
              value: root.config.cycleEvery
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onChanged: function (v) { if (root.service) root.service.setCycleEvery(v) }
            }
          }


          Caption {
            width: parent.width
            visible: root.ready && root.service.lastError !== ""
            text: root.ready ? root.service.lastError : ""
            color: Commons.Color.urgent
          }
        }
      }
    }
  }
}
