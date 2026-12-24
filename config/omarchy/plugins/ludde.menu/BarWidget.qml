import QtQuick
import QtQuick.Effects
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.menu"

  property bool overviewOpen: false
  property bool slotHovered: false
  property bool slotDragging: false
  property double lastToggleMs: 0
  readonly property bool isHovered: slotHovered || hoverHandler.hovered || button.tooltipHovered
  readonly property bool boostedGlow: overviewOpen || isHovered
  readonly property color glowColor: Qt.color("#c040ff")

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function runOverview(action) {
    if (!root.bar) return
    root.bar.run("hyprctl dispatch " + Util.shellQuote("hl.plugin.scrolloverview.overview(\"" + action + "\")"))
  }

  function toggleOverviewFromHover() {
    if (!root.bar) return
    if (root.slotDragging || root.bar.sessionLocked) return
    var now = Date.now()
    if (now - root.lastToggleMs < 450) return
    root.lastToggleMs = now
    root.runOverview("toggle all")
  }

  onIsHoveredChanged: {
    if (isHovered) {
      if (root.slotDragging || (root.bar && root.bar.sessionLocked)) return
      hoverTriggerTimer.restart()
    } else {
      hoverTriggerTimer.stop()
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event || String(event.name) !== "submap") return
      root.overviewOpen = String(event.data || "").trim() === "scrolloverview"
    }
  }

  Timer {
    id: hoverTriggerTimer
    interval: 60
    repeat: false
    onTriggered: {
      if (root.isHovered) root.toggleOverviewFromHover()
    }
  }

  HoverHandler {
    id: hoverHandler
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\ue900"
    fontFamily: "omarchy"
    active: root.boostedGlow
    activeColor: "#ffffff"
    foreground: "#ffffff"

    // Persistent electric mauve glow matching the left edge of the workspace gradient;
    // intensifies when hovered or while the overview is open.
    layer.enabled: true
    layer.effect: Component {
      Item {
        id: omarchyGlowRoot
        property var source

        MultiEffect {
          anchors.fill: parent
          source: omarchyGlowRoot.source
          autoPaddingEnabled: false
          shadowEnabled: true
          shadowColor: root.glowColor
          shadowBlur: root.boostedGlow ? 0.50 : 0.38
          shadowScale: root.boostedGlow ? 1.06 : 1.0
          shadowVerticalOffset: 0
          shadowHorizontalOffset: 0
          shadowOpacity: root.boostedGlow ? 1.0 : 0.95

          Behavior on shadowOpacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
          Behavior on shadowBlur { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        }

        MultiEffect {
          anchors.fill: parent
          source: omarchyGlowRoot.source
          autoPaddingEnabled: false
          shadowEnabled: true
          shadowColor: root.glowColor
          shadowBlur: root.boostedGlow ? 0.28 : 0.22
          shadowScale: 1.0
          shadowVerticalOffset: 0
          shadowHorizontalOffset: 0
          shadowOpacity: 1.0

          Behavior on shadowBlur { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        }

        MultiEffect {
          anchors.fill: parent
          source: omarchyGlowRoot.source
          autoPaddingEnabled: false
          shadowEnabled: true
          shadowColor: root.glowColor
          shadowBlur: 0.12
          shadowScale: 1.0
          shadowVerticalOffset: 0
          shadowHorizontalOffset: 0
          shadowOpacity: 1.0
        }

        MultiEffect {
          anchors.fill: parent
          source: omarchyGlowRoot.source
          autoPaddingEnabled: false
          shadowEnabled: true
          shadowColor: root.glowColor
          shadowBlur: 0.06
          shadowScale: 1.0
          shadowVerticalOffset: 0
          shadowHorizontalOffset: 0
          shadowOpacity: root.boostedGlow ? 1.0 : 0.90
          colorization: root.boostedGlow ? 0.24 : 0.18
          colorizationColor: root.glowColor

          Behavior on shadowOpacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
          Behavior on colorization { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        }
      }
    }

    onPressed: function(mouseButton) {
      if (!root.bar) return
      hoverTriggerTimer.stop()
      root.lastToggleMs = Date.now()
      if (mouseButton === Qt.RightButton) {
        if (root.overviewOpen) root.runOverview("off")
        if (!root.bar.shell || typeof root.bar.shell.toggle !== "function" || !root.bar.shell.toggle("omarchy.menu", JSON.stringify({ menu: "root" })))
          root.bar.run("omarchy-shell shell toggle omarchy.menu '{\"menu\":\"root\"}'")
        return
      }
      // Left-click (and middle-click) toggles the zoomed-out overview.
      root.runOverview("toggle all")
    }
  }
}
