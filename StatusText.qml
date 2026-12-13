import QtQuick
import qs.Commons as Commons
import "Model.js" as Model

// One line saying what Twilight is doing, shared by the bar tooltip and the
// panel so the two never disagree.
QtObject {
  id: root

  property var service: null
  property var strings: null

  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)
  readonly property string nextAt: service && service.period && service.period.next
    ? service.period.next.toLocaleTimeString(locale, Locale.ShortFormat) : ""
  // The half of the day being shown, or the one a pending switch is for.
  readonly property string slot: {
    if (!service) return "day"
    if (service.phase === "applying") return service.applyingSlot || service.period.slot
    if (service.phase === "override" || service.phase === "steady") return service.showing || service.period.slot
    return service.period.slot
  }

  readonly property string text: {
    if (!service || !strings) return ""
    var t = strings
    switch (service.phase) {
    case "off": return t.t("phase.off")
    case "unset": return t.t("phase.unset")
    case "steady": return t.t("phase.steady." + slot).arg(nextAt)
    case "override": return t.t("phase.override." + slot).arg(nextAt)
    case "aside": return t.t("phase.aside").arg(Model.displayName(service.currentTheme))
    case "applying": return t.t("phase.applying." + slot)
    case "waiting": return t.t("phase.waiting." + slot)
    case "holding":
      return service.holdReason === "app"
        ? t.t("phase.holding.app." + slot).arg(service.busyApp)
        : service.holdReason === "sharing" ? t.t("phase.holding.sharing." + slot)
        : t.t("phase.holding.fullscreen." + slot)
    default: return t.t("phase.starting")
    }
  }

  function relative(now) {
    if (!service || !strings || !service.period || !service.period.next) return ""
    var u = Model.until(now, service.period.next)
    // Minutes only matter when it's close; further off, whole hours read
    // faster and fit the header at night ("in 16 hours", not "in 15 h 36 min").
    if (u.hours >= 2) {
      let h = u.hours + (u.minutes >= 30 ? 1 : 0)
      return strings.tn("time.hours", h).arg(Commons.I18n.formatNumber(h))
    }
    if (u.hours === 0) return strings.tn("time.minutes", u.minutes).arg(Commons.I18n.formatNumber(u.minutes))
    if (u.minutes === 0) return strings.tn("time.hours", u.hours).arg(Commons.I18n.formatNumber(u.hours))
    return strings.t("time.hoursMinutes").arg(Commons.I18n.formatNumber(u.hours)).arg(Commons.I18n.formatNumber(u.minutes))
  }
}
