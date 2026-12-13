pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// A sun or a moon for what is on screen; a sunrise or sunset while a switch
// is waiting for you. Dimmed while auto switch is off or standing aside.
// Left click opens the panel, middle click flips day and night until the
// next change, right click turns auto switch on or off.
BarWidget {
  id: root
  moduleName: "daejey.twilight"

  readonly property var service: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor("daejey.twilight") : null
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  readonly property string glyph: {
    if (!service || !service.ready) return "\u{F050E}"
    if (service.pending || service.phase === "applying")
      return status.slot === "night" ? "\u{F059A}" : "\u{F059C}"
    return status.slot === "night" ? "\u{F0594}" : "\u{F0599}"
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: tr; directory: Qt.resolvedUrl("i18n") }

  StatusText { id: status; service: root.service; strings: tr }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    target.hostWidget = root
    target.anchorItem = button
    target.bar = root.bar
    target.service = root.service
  }

  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }
  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function closeForPopoutSwitch() {
    if (panelLoader.item && panelLoader.item.closeForPopoutSwitch) panelLoader.item.closeForPopoutSwitch()
  }

  onBarChanged: injectPanel()
  onServiceChanged: injectPanel()

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyph
    dimmed: !root.service || !root.service.ready || !root.service.config.enabled || root.service.phase === "aside"
    tooltipText: Model.plainText(tr.t("tooltip").arg(status.text))
    onPressed: function (mouseButton) {
      if (mouseButton === Qt.MiddleButton) {
        if (root.service) root.service.flip()
      } else if (mouseButton === Qt.RightButton) {
        if (root.service) root.service.setEnabled(!root.service.config.enabled)
      } else {
        root.toggle()
      }
    }
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }
}
