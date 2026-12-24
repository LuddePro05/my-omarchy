import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.workspaces"

  property bool slotHovered: false
  property bool slotDragging: false
  property bool overviewOpen: false
  property bool popupOpen: false
  property var clientsData: []
  property var extraShiftMap: ({})
  property string focusedWindowAddress: ""
  property int focusedWsId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
  property var matrixRows: [
    { wsId: 1, focused: true, extraShift: "none", windows: [], cells: [{ isEmptySlot: true, isFocused: true, address: "", appName: "", title: "" }] },
    { wsId: 2, focused: false, extraShift: "none", windows: [], cells: [{ isEmptySlot: true, isFocused: false, address: "", appName: "", title: "" }] }
  ]
  property int maxCols: 1

  readonly property string home: Quickshell.env("HOME")
  readonly property string extraShiftPath: home + "/.local/state/omarchy/ws-extra-shift.json"
  readonly property bool barTriggerHovered: slotHovered || matrixHover.hovered
  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(2)

  function close() {
    popupOpen = false
  }

  function rowGlowColor(rowIndex, totalRows, colIndex, totalCols) {
    var c1 = Qt.color("#c040ff") // Electric Mauve
    var c2 = Qt.color("#00a8ff") // Electric Sapphire
    var tRow = totalRows <= 1 ? 0.0 : Math.max(0.0, Math.min(1.0, rowIndex / (totalRows - 1)))
    var tCol = totalCols <= 1 ? 0.0 : Math.max(0.0, Math.min(1.0, colIndex / (totalCols - 1)))
    var t = Math.max(0.0, Math.min(1.0, tRow * 0.65 + tCol * 0.35))
    return Qt.rgba(
      c1.r + (c2.r - c1.r) * t,
      c1.g + (c2.g - c1.g) * t,
      c1.b + (c2.b - c1.b) * t,
      1.0
    )
  }

  function formatAppName(rawClass, rawTitle) {
    var cls = String(rawClass || "").trim()
    if (!cls) return String(rawTitle || "App").trim()
    var lower = cls.toLowerCase()
    if (lower.indexOf("firefox") !== -1) return "Firefox"
    if (lower.indexOf("chrome") !== -1 || lower.indexOf("chromium") !== -1) return "Chrome"
    if (lower.indexOf("code") !== -1) return "VS Code"
    if (lower.indexOf("obsidian") !== -1) return "Obsidian"
    if (lower === "foot") return "Foot"
    if (lower === "kitty") return "Kitty"
    if (lower === "alacritty") return "Alacritty"
    if (lower.indexOf("ghostty") !== -1) return "Ghostty"
    if (lower.indexOf("folio") !== -1) return "Folio"
    if (lower.indexOf("plain") !== -1) return "Plain"
    var dot = cls.lastIndexOf(".")
    var name = dot !== -1 ? cls.slice(dot + 1) : cls
    return name.length > 0 ? name.charAt(0).toUpperCase() + name.slice(1) : "App"
  }

  function rebuildMatrix() {
    var focusedId = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : root.focusedWsId
    if (focusedId > 0 && focusedId <= 10) root.focusedWsId = focusedId

    var activeWin = Hyprland.activeToplevel
    var focusedAddr = ""
    if (activeWin && activeWin.address !== undefined) {
      focusedAddr = String(activeWin.address)
      if (focusedAddr.indexOf("0x") !== 0 && focusedAddr.length > 0) focusedAddr = "0x" + focusedAddr
    }
    if (focusedAddr) root.focusedWindowAddress = focusedAddr

    var clients = Array.isArray(root.clientsData) ? root.clientsData : []
    var windowsByWs = ({})
    var maxActive = 1

    for (var i = 0; i < clients.length; i++) {
      var c = clients[i]
      if (!c || !c.workspace || c.floating || c.pinned) continue
      var wid = Number(c.workspace.id)
      if (!(wid >= 1 && wid <= 10)) continue
      if (wid > maxActive) maxActive = wid
      if (!windowsByWs[wid]) windowsByWs[wid] = []
      var atX = (c.at && c.at.length >= 1) ? Number(c.at[0]) : 0
      var atY = (c.at && c.at.length >= 2) ? Number(c.at[1]) : 0
      var sizeX = (c.size && c.size.length >= 1) ? Number(c.size[0]) : 960
      var addr = String(c.address || "")
      windowsByWs[wid].push({
        address: addr,
        appClass: String(c["class"] || ""),
        appName: root.formatAppName(c["class"], c.title),
        title: String(c.title || ""),
        atX: atX,
        atY: atY,
        sizeX: sizeX,
        focusHistoryID: c.focusHistoryID !== undefined ? Number(c.focusHistoryID) : 999
      })
    }

    // Fallback: also consider Hyprland.toplevels in case clientsProc hasn't returned yet
    var toplevels = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var j = 0; j < toplevels.length; j++) {
      var t = toplevels[j]
      if (t && t.workspace && t.workspace.id >= 1 && t.workspace.id <= 10) {
        if (t.workspace.id > maxActive) maxActive = t.workspace.id
      }
    }

    var endWs = Math.min(10, maxActive + 1)
    if (root.focusedWsId >= 1 && root.focusedWsId <= 10 && root.focusedWsId > endWs) {
      endWs = root.focusedWsId
    }

    var rows = []
    var colsMax = 1
    var shifts = root.extraShiftMap || ({})

    for (var id = 1; id <= endWs; id++) {
      var wsWins = windowsByWs[id] ? windowsByWs[id].slice() : []
      wsWins.sort(function(a, b) {
        if (a.atX !== b.atX) return a.atX - b.atX
        return a.atY - b.atY
      })

      var isWsFocused = (id === root.focusedWsId)
      var shiftState = shifts[String(id)] ? String(shifts[String(id)]) : "none"
      var hasFocusedWin = false

      var cells = []
      for (var w = 0; w < wsWins.length; w++) {
        var win = wsWins[w]
        var winFocused = false
        if (isWsFocused && shiftState === "none") {
          if (root.focusedWindowAddress && win.address === root.focusedWindowAddress) {
            winFocused = true
            hasFocusedWin = true
          } else if (!root.focusedWindowAddress && win.focusHistoryID === 0) {
            winFocused = true
            hasFocusedWin = true
          }
        }
        cells.push({
          isEmptySlot: false,
          isFocused: winFocused,
          address: win.address,
          appName: win.appName,
          title: win.title
        })
      }

      if (isWsFocused && shiftState === "none" && wsWins.length > 0 && !hasFocusedWin) {
        // Highlight the most recently focused window on this workspace if address didn't match
        var bestIdx = 0
        var bestHist = wsWins[0].focusHistoryID
        for (var b = 1; b < wsWins.length; b++) {
          if (wsWins[b].focusHistoryID < bestHist) {
            bestHist = wsWins[b].focusHistoryID
            bestIdx = b
          }
        }
        cells[bestIdx].isFocused = true
      }

      // Always append one available blank slot to the right of occupied rows
      // (and as the single slot for the empty bottom workspace row).
      var blankFocused = isWsFocused && (wsWins.length === 0 || shiftState !== "none")
      cells.push({
        isEmptySlot: true,
        isFocused: blankFocused,
        address: "",
        appName: wsWins.length === 0 ? "Empty" : "+ Blank",
        title: wsWins.length === 0 ? "Switch to workspace " + id : "Open blank space on right"
      })

      if (cells.length > colsMax) colsMax = cells.length

      rows.push({
        wsId: id,
        focused: isWsFocused,
        extraShift: shiftState,
        windows: wsWins,
        cells: cells
      })
    }

    root.maxCols = colsMax
    root.matrixRows = rows
  }

  function scheduleClientsRefresh() {
    clientsDebounce.restart()
  }

  function fetchClients() {
    if (clientsProc.running) {
      clientsDirty = true
      return
    }
    clientsDirty = false
    clientsProc.running = true
  }

  property bool clientsDirty: false

  function focusWorkspace(id) {
    if (!root.bar) return
    root.bar.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + id + "\" })"))
  }

  function focusWindowOnWorkspace(wsId, address) {
    if (!root.bar) return
    var cmd = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + wsId + "\" })")
    if (address) {
      cmd += " && hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ window = \"address:" + address + "\" })")
    }
    root.bar.run(cmd)
  }

  function focusBlankRightSlot(wsId, hasWindows) {
    if (!root.bar) return
    if (!hasWindows) {
      root.focusWorkspace(wsId)
      return
    }
    root.bar.run("hyprctl dispatch " + Util.shellQuote("if _G.focus_workspace_right_blank then _G.focus_workspace_right_blank(" + wsId + ") else hl.dsp.focus({ workspace = \"" + wsId + "\" }) end"))
  }

  property real wheelAccumulator: 0

  function scrollWorkspaces(delta) {
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return

    var rows = root.matrixRows || []
    if (rows.length === 0) return
    var index = -1
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].wsId === root.focusedWsId) {
        index = i
        break
      }
    }
    if (index === -1) return
    var targetIdx = Util.clamp(index - wheel.steps, 0, rows.length - 1)
    if (targetIdx !== index) root.focusWorkspace(rows[targetIdx].wsId)
  }

  function refresh() {
    root.scheduleClientsRefresh()
  }

  onOverviewOpenChanged: {
    if (overviewOpen) {
      hoverOpenTimer.stop()
      root.popupOpen = false
    }
  }

  onBarTriggerHoveredChanged: {
    if (barTriggerHovered) {
      hoverCloseTimer.stop()
      if (!root.overviewOpen && !root.slotDragging && !(root.bar && root.bar.sessionLocked)) {
        hoverOpenTimer.restart()
      }
    } else {
      hoverOpenTimer.stop()
      if (root.popupOpen) hoverCloseTimer.restart()
    }
  }

  Component.onCompleted: {
    root.rebuildMatrix()
    root.fetchClients()
  }

  Timer {
    id: clientsDebounce
    interval: 45
    repeat: false
    onTriggered: root.fetchClients()
  }

  Timer {
    id: hoverOpenTimer
    interval: 120
    repeat: false
    onTriggered: {
      if (root.barTriggerHovered && !root.overviewOpen && !root.slotDragging) {
        root.fetchClients()
        root.popupOpen = true
      }
    }
  }

  Timer {
    id: hoverCloseTimer
    interval: 220
    repeat: false
    onTriggered: {
      if (!root.barTriggerHovered && !popup.containsMouse) {
        root.popupOpen = false
      }
    }
  }

  Process {
    id: clientsProc
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var parsed = JSON.parse(text || "[]")
          if (Array.isArray(parsed)) {
            root.clientsData = parsed
            root.rebuildMatrix()
          }
        } catch (e) {
          // ignore transient JSON parse error
        }
      }
    }
    onExited: {
      if (root.clientsDirty) {
        root.clientsDirty = false
        Qt.callLater(root.fetchClients)
      }
    }
  }

  FileView {
    id: extraShiftFile
    path: root.extraShiftPath
    watchChanges: true
    printErrors: false
    onLoaded: parseExtraShift(text())
    onFileChanged: reload()

    function parseExtraShift(raw) {
      try {
        var obj = JSON.parse(String(raw || "{}"))
        if (obj && typeof obj === "object") {
          root.extraShiftMap = obj
          root.rebuildMatrix()
        }
      } catch (e) {
        root.extraShiftMap = ({})
        root.rebuildMatrix()
      }
    }
  }

  Connections {
    target: Hyprland
    function onFocusedWorkspaceChanged() {
      root.rebuildMatrix()
      root.scheduleClientsRefresh()
    }
    function onActiveToplevelChanged() {
      root.rebuildMatrix()
      root.scheduleClientsRefresh()
    }
    function onRawEvent(event) {
      if (!event) return
      var name = String(event.name || "")
      if (name === "submap") {
        root.overviewOpen = String(event.data || "").trim() === "scrolloverview"
        return
      }
      if (name === "configreloaded" || name === "createworkspace" || name === "destroyworkspace" ||
          name === "openwindow" || name === "closewindow" || name === "movewindow" ||
          name === "movewindowv2" || name === "workspace" || name === "workspacev2" ||
          name === "activewindow" || name === "activewindowv2" || name === "focusedmon" ||
          name === "windowtitle" || name === "windowtitlev2" || name === "fullscreen") {
        root.scheduleClientsRefresh()
      }
    }
  }

  ShellIpc {
    target: "omarchy.workspaces"
    function refresh(): void { root.broadcast("refresh") }
  }

  HoverHandler {
    id: matrixHover
  }

  readonly property int rowCount: Math.max(1, root.matrixRows.length)
  readonly property real dotHeight: rowCount <= 3 ? 4 : (rowCount === 4 ? 3 : 2.5)
  readonly property real rowGap: rowCount <= 4 ? 2 : 1.5
  readonly property real colGap: 3

  implicitWidth: Math.max(Style.space(26), matrixContainer.implicitWidth + Style.space(10)) + trailingGap
  implicitHeight: root.barSize

  Item {
    id: matrixTrigger
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        hoverOpenTimer.stop()
        hoverCloseTimer.stop()
        root.fetchClients()
        root.popupOpen = !root.popupOpen
      }
      onWheel: function(wheel) {
        root.scrollWorkspaces(wheel.angleDelta.y)
      }
    }

    Column {
      id: matrixContainer
      anchors.centerIn: parent
      spacing: root.rowGap

      Repeater {
        model: root.matrixRows

        Row {
          id: rowItem
          required property var modelData
          required property int index

          spacing: root.colGap

          Repeater {
            model: rowItem.modelData.cells

            Item {
              id: cellItem
              required property var modelData
              required property int index

              readonly property bool isFocused: !!modelData.isFocused
              readonly property bool isEmptySlot: !!modelData.isEmptySlot
              readonly property color glowColor: root.rowGlowColor(
                rowItem.index,
                root.rowCount,
                cellItem.index,
                rowItem.modelData.cells.length
              )

              width: isFocused ? 8 : (isEmptySlot ? 4 : 5)
              height: root.dotHeight

              Behavior on width {
                NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
              }

              Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: cellItem.isFocused
                  ? "#ffffff"
                  : (cellItem.isEmptySlot
                    ? Qt.rgba(1, 1, 1, rowItem.modelData.focused ? 0.20 : 0.10)
                    : Qt.rgba(1, 1, 1, rowItem.modelData.focused ? 0.68 : 0.42))
                border.width: cellItem.isEmptySlot && !cellItem.isFocused ? 1 : 0
                border.color: Qt.rgba(1, 1, 1, rowItem.modelData.focused ? 0.40 : 0.24)

                layer.enabled: cellItem.isFocused
                layer.effect: Component {
                  Item {
                    id: dotGlowRoot
                    property var source

                    MultiEffect {
                      anchors.fill: parent
                      source: dotGlowRoot.source
                      autoPaddingEnabled: true
                      shadowEnabled: true
                      shadowColor: cellItem.glowColor
                      shadowBlur: 0.38
                      shadowScale: 1.0
                      shadowVerticalOffset: 0
                      shadowHorizontalOffset: 0
                      shadowOpacity: 0.95
                    }

                    MultiEffect {
                      anchors.fill: parent
                      source: dotGlowRoot.source
                      autoPaddingEnabled: true
                      shadowEnabled: true
                      shadowColor: cellItem.glowColor
                      shadowBlur: 0.22
                      shadowScale: 1.0
                      shadowVerticalOffset: 0
                      shadowHorizontalOffset: 0
                      shadowOpacity: 1.0
                    }

                    MultiEffect {
                      anchors.fill: parent
                      source: dotGlowRoot.source
                      autoPaddingEnabled: true
                      shadowEnabled: true
                      shadowColor: cellItem.glowColor
                      shadowBlur: 0.12
                      shadowScale: 1.0
                      shadowVerticalOffset: 0
                      shadowHorizontalOffset: 0
                      shadowOpacity: 1.0
                    }

                    MultiEffect {
                      anchors.fill: parent
                      source: dotGlowRoot.source
                      autoPaddingEnabled: true
                      shadowEnabled: true
                      shadowColor: cellItem.glowColor
                      shadowBlur: 0.06
                      shadowScale: 1.0
                      shadowVerticalOffset: 0
                      shadowHorizontalOffset: 0
                      shadowOpacity: 0.90
                      colorization: 0.18
                      colorizationColor: cellItem.glowColor
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    triggerMode: "hover"
    contentWidth: popup.fittedContentWidth(Math.max(Style.space(260), popupColumn.implicitWidth + popup.padding * 2 + 8), Style.space(620))
    contentHeight: popup.fittedContentHeight(popupColumn.implicitHeight)

    onContainsMouseChanged: {
      if (containsMouse) {
        hoverCloseTimer.stop()
      } else if (!root.barTriggerHovered && root.popupOpen) {
        hoverCloseTimer.restart()
      }
    }

    Column {
      id: popupColumn
      spacing: Style.space(8)

      RowLayout {
        width: Math.max(popupRowsCol.implicitWidth, Style.space(220))
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: "Workspace Matrix"
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Item { Layout.fillWidth: true }

        Text {
          textFormat: Text.PlainText
          text: "\u2191\u2193 ws  \u2022  \u2190\u2192 win"
          color: Commons.Color.popups.text
          opacity: 0.55
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      Column {
        id: popupRowsCol
        spacing: Style.space(6)

        Repeater {
          model: root.matrixRows

          Row {
            id: popupRow
            required property var modelData
            required property int index

            readonly property color rowAccent: root.rowGlowColor(popupRow.index, root.rowCount, 0, 1)
            spacing: Style.space(6)

            // Workspace number badge (left column)
            Rectangle {
              id: wsBadge
              width: Style.space(26)
              height: Style.space(38)
              radius: Style.space(8)
              color: popupRow.modelData.focused
                ? Qt.rgba(popupRow.rowAccent.r, popupRow.rowAccent.g, popupRow.rowAccent.b, 0.24)
                : (wsBadgeArea.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05))
              border.width: 1
              border.color: popupRow.modelData.focused
                ? Qt.rgba(popupRow.rowAccent.r, popupRow.rowAccent.g, popupRow.rowAccent.b, 0.75)
                : Qt.rgba(1, 1, 1, 0.10)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: popupRow.modelData.wsId === 10 ? "0" : String(popupRow.modelData.wsId)
                color: popupRow.modelData.focused ? "#ffffff" : Commons.Color.popups.text
                opacity: popupRow.modelData.focused || popupRow.modelData.windows.length > 0 ? 1.0 : 0.45
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: popupRow.modelData.focused
              }

              MouseArea {
                id: wsBadgeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.popupOpen = false
                  root.focusWorkspace(popupRow.modelData.wsId)
                }
              }
            }

            // Window & blank slot cards along the scrolling row
            Repeater {
              model: popupRow.modelData.cells

              Rectangle {
                id: cellCard
                required property var modelData
                required property int index

                readonly property bool isFocused: !!modelData.isFocused
                readonly property bool isEmptySlot: !!modelData.isEmptySlot
                readonly property color cellAccent: root.rowGlowColor(
                  popupRow.index,
                  root.rowCount,
                  cellCard.index,
                  popupRow.modelData.cells.length
                )

                width: isEmptySlot ? Style.space(76) : Style.space(118)
                height: Style.space(38)
                radius: Style.space(8)
                color: isFocused
                  ? Qt.rgba(cellAccent.r, cellAccent.g, cellAccent.b, 0.22)
                  : (cardArea.containsMouse
                    ? Qt.rgba(1, 1, 1, 0.13)
                    : (isEmptySlot ? Qt.rgba(1, 1, 1, 0.03) : Qt.rgba(1, 1, 1, 0.07)))
                border.width: 1
                border.color: isFocused
                  ? Qt.rgba(cellAccent.r, cellAccent.g, cellAccent.b, 0.85)
                  : (cardArea.containsMouse
                    ? Qt.rgba(1, 1, 1, 0.28)
                    : (isEmptySlot ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.10)))

                Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

                Column {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  anchors.topMargin: Style.space(5)
                  anchors.bottomMargin: Style.space(5)
                  spacing: Style.space(1)

                  Row {
                    width: parent.width
                    spacing: Style.space(5)

                    Rectangle {
                      visible: !cellCard.isEmptySlot || cellCard.isFocused
                      width: Style.space(5)
                      height: Style.space(5)
                      radius: width / 2
                      anchors.verticalCenter: parent.verticalCenter
                      color: cellCard.isFocused ? cellCard.cellAccent : Qt.rgba(1, 1, 1, 0.45)
                    }

                    Text {
                      width: parent.width - (cellCard.isEmptySlot && !cellCard.isFocused ? 0 : Style.space(10))
                      textFormat: Text.PlainText
                      text: cellCard.modelData.appName
                      elide: Text.ElideRight
                      color: cellCard.isFocused ? "#ffffff" : Commons.Color.popups.text
                      opacity: cellCard.isEmptySlot && !cellCard.isFocused ? 0.55 : 0.95
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.bold: cellCard.isFocused || !cellCard.isEmptySlot
                    }
                  }

                  Text {
                    visible: !cellCard.isEmptySlot
                    width: parent.width
                    textFormat: Text.PlainText
                    text: cellCard.modelData.title || cellCard.modelData.appName
                    elide: Text.ElideRight
                    color: Commons.Color.popups.text
                    opacity: 0.58
                    font.family: Style.font.family
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                  }
                }

                MouseArea {
                  id: cardArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.popupOpen = false
                    if (cellCard.isEmptySlot) {
                      root.focusBlankRightSlot(popupRow.modelData.wsId, popupRow.modelData.windows.length > 0)
                    } else {
                      root.focusWindowOnWorkspace(popupRow.modelData.wsId, cellCard.modelData.address)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
