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
  property double lastHoverToggleMs: 0
  readonly property color glowColor: Qt.color("#c040ff")

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function runOverview(action) {
    if (!root.bar) return
    root.bar.run("hyprctl dispatch " + Util.shellQuote("hl.plugin.scrolloverview.overview(\"" + action + "\")"))
  }

  function triggerHoverOverview() {
    if (!root.bar) return
    if (root.bar.barDragSource || root.bar.sessionLocked) return
    var now = Date.now()
    if (now - root.lastHoverToggleMs < 400) return
    root.lastHoverToggleMs = now
    root.runOverview("toggle all")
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
    interval: 90
    repeat: false
    onTriggered: {
      if (hoverHandler.hovered) root.triggerHoverOverview()
    }
  }

  HoverHandler {
    id: hoverHandler
    onHoveredChanged: {
      if (hovered) {
        if (root.bar && (root.bar.barDragSource || root.bar.sessionLocked)) return
        hoverTriggerTimer.restart()
      } else {
        hoverTriggerTimer.stop()
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\ue900"
    fontFamily: "omarchy"
    active: root.overviewOpen || hoverHandler.hovered
    activeColor: "#ffffff"
    foreground: Commons.Color.foreground

    layer.enabled: root.overviewOpen || hoverHandler.hovered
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
          shadowBlur: 0.95
          shadowScale: 1.12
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
          shadowBlur: 0.50
          shadowScale: 1.06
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
          shadowBlur: 0.20
          shadowScale: 1.0
          shadowVerticalOffset: 0
          shadowHorizontalOffset: 0
          shadowOpacity: 1.0
        }
      }
    }

    onPressed: function(mouseButton) {
      if (!root.bar) return
      hoverTriggerTimer.stop()
      root.lastHoverToggleMs = Date.now()
      if (mouseButton === Qt.MiddleButton) {
        root.runOverview("toggle all")
        return
      }
      if (root.overviewOpen) {
        root.runOverview("off")
      }
      if (mouseButton === Qt.RightButton) {
        root.bar.run("xdg-terminal-exec")
      } else if (!root.bar.shell || typeof root.bar.shell.toggle !== "function" || !root.bar.shell.toggle("omarchy.menu", JSON.stringify({ menu: "root" }))) {
        root.bar.run("omarchy-shell shell toggle omarchy.menu '{\"menu\":\"root\"}'")
      }
    }
  }
}
