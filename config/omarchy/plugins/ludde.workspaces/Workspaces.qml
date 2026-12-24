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
    { wsId: 1, focused: true, focusedCol: 0, extraShift: "none", windows: [], cells: [{ isEmptySlot: true, isFocused: true, address: "", appName: "", title: "" }] },
    { wsId: 2, focused: false, focusedCol: 0, extraShift: "none", windows: [], cells: [{ isEmptySlot: true, isFocused: false, address: "", appName: "", title: "" }] }
  ]
  // Precomputed 3x3 sliding viewport rows for the compact bar icon
  property var visibleBarRows: []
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

  // Compute a sliding 3-item full-size window centered on activeIdx,
  // returning start/end indices plus whether smaller darker overflow dots exist.
  function computeSlidingWindow(total, activeIdx) {
    if (total <= 3) {
      return { start: 0, end: total - 1, hasPrev: false, hasNext: false }
    }
    var clampedActive = Math.max(0, Math.min(total - 1, activeIdx))
    var start = Math.max(0, Math.min(total - 3, clampedActive - 1))
    var end = start + 2
    return {
      start: start,
      end: end,
      hasPrev: start > 0,
      hasNext: end < total - 1
    }
  }

  function buildBarDotsForRow(row, rowIdx, totalRows, forceOverflowRow) {
    var cells = row.cells || []
    var totalCols = cells.length
    var activeCol = row.focused ? row.focusedCol : 0
    var colWin = computeSlidingWindow(totalCols, activeCol)
    var dots = []

    if (colWin.hasPrev) {
      dots.push({
        isOverflow: true,
        isFocused: false,
        isEmptySlot: false,
        rowIdx: rowIdx,
        colIdx: 0,
        totalCols: totalCols
      })
    }

    for (var c = colWin.start; c <= colWin.end; c++) {
      var cell = cells[c]
      dots.push({
        isOverflow: forceOverflowRow,
        isFocused: !forceOverflowRow && !!cell.isFocused,
        isEmptySlot: !!cell.isEmptySlot,
        rowIdx: rowIdx,
        colIdx: c,
        totalCols: totalCols
      })
    }

    if (colWin.hasNext) {
      dots.push({
        isOverflow: true,
        isFocused: false,
        isEmptySlot: true,
        rowIdx: rowIdx,
        colIdx: totalCols - 1,
        totalCols: totalCols
      })
    }

    return dots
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
    var focusedRowIndex = 0

    for (var id = 1; id <= endWs; id++) {
      var wsWins = windowsByWs[id] ? windowsByWs[id].slice() : []
      wsWins.sort(function(a, b) {
        if (a.atX !== b.atX) return a.atX - b.atX
        return a.atY - b.atY
      })

      var isWsFocused = (id === root.focusedWsId)
      if (isWsFocused) focusedRowIndex = rows.length

      var shiftState = shifts[String(id)] ? String(shifts[String(id)]) : "none"
      var hasFocusedWin = false
      var focusedColIdx = 0

      var cells = []
      for (var w = 0; w < wsWins.length; w++) {
        var win = wsWins[w]
        var winFocused = false
        if (isWsFocused && shiftState === "none") {
          if (root.focusedWindowAddress && win.address === root.focusedWindowAddress) {
            winFocused = true
            hasFocusedWin = true
            focusedColIdx = w
          } else if (!root.focusedWindowAddress && win.focusHistoryID === 0) {
            winFocused = true
            hasFocusedWin = true
            focusedColIdx = w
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
        var bestIdx = 0
        var bestHist = wsWins[0].focusHistoryID
        for (var b = 1; b < wsWins.length; b++) {
          if (wsWins[b].focusHistoryID < bestHist) {
            bestHist = wsWins[b].focusHistoryID
            bestIdx = b
          }
        }
        cells[bestIdx].isFocused = true
        focusedColIdx = bestIdx
      }

      // Always include one available blank slot to the right of occupied rows
      // (and as the single slot for the empty bottom workspace row).
      var blankFocused = isWsFocused && (wsWins.length === 0 || shiftState !== "none")
      if (blankFocused) focusedColIdx = cells.length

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
        focusedCol: focusedColIdx,
        extraShift: shiftState,
        windows: wsWins,
        cells: cells
      })
    }

    // Build sliding 3x3 bar rows with smaller darker overflow dots up/down/left/right
    var rowWin = computeSlidingWindow(rows.length, focusedRowIndex)
    var barRows = []
    if (rowWin.hasPrev) {
      var prevRowIdx = rowWin.start - 1
      barRows.push({
        isOverflowRow: true,
        focused: false,
        dots: buildBarDotsForRow(rows[prevRowIdx], prevRowIdx, rows.length, true)
      })
    }
    for (var r = rowWin.start; r <= rowWin.end; r++) {
      barRows.push({
        isOverflowRow: false,
        focused: rows[r].focused,
        dots: buildBarDotsForRow(rows[r], r, rows.length, false)
      })
    }
    if (rowWin.hasNext) {
      var nextRowIdx = rowWin.end + 1
      barRows.push({
        isOverflowRow: true,
        focused: false,
        dots: buildBarDotsForRow(rows[nextRowIdx], nextRowIdx, rows.length, true)
      })
    }

    root.maxCols = colsMax

    // Skip reassigning Repeater models when structure is unchanged so QML
    // does not destroy and recreate dot items and their MultiEffect layers.
    var nextBarSig = String(rows.length) + "|"
    for (var br = 0; br < barRows.length; br++) {
      var brow = barRows[br]
      nextBarSig += (brow.isOverflowRow ? "O" : "N") + (brow.focused ? "F" : "n") + ":"
      var bdots = brow.dots
      for (var bd = 0; bd < bdots.length; bd++) {
        var d = bdots[bd]
        nextBarSig += (d.isOverflow ? "o" : "n") + (d.isFocused ? "f" : "u") + (d.isEmptySlot ? "e" : "w") + "," + d.rowIdx + "," + d.colIdx + "," + d.totalCols + ";"
      }
      nextBarSig += "|"
    }
    if (nextBarSig !== root._lastVisibleBarSig) {
      root._lastVisibleBarSig = nextBarSig
      root.visibleBarRows = barRows
    }

    var nextMatrixSig = (root.popupOpen ? "P|" : "C|")
    for (var mr = 0; mr < rows.length; mr++) {
      var mrow = rows[mr]
      nextMatrixSig += mrow.wsId + ":" + (mrow.focused ? "1" : "0") + ":" + mrow.extraShift + ":"
      for (var mc = 0; mc < mrow.cells.length; mc++) {
        var cell = mrow.cells[mc]
        nextMatrixSig += (cell.isEmptySlot ? "E" : "W") + (cell.isFocused ? "F" : "n") + ":" + cell.address
        if (root.popupOpen) nextMatrixSig += ":" + cell.appName + ":" + cell.title
        nextMatrixSig += ";"
      }
      nextMatrixSig += "|"
    }
    if (nextMatrixSig !== root._lastMatrixSig) {
      root._lastMatrixSig = nextMatrixSig
      root.matrixRows = rows
    }
  }

  property string _lastVisibleBarSig: ""
  property string _lastMatrixSig: ""

  onPopupOpenChanged: {
    if (popupOpen) root.rebuildMatrix()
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
    root.bar.run("hyprctl dispatch " + Util.shellQuote("function() if _G.focus_workspace_right_blank then _G.focus_workspace_right_blank(" + wsId + ") else hl.dispatch(hl.dsp.focus({ workspace = \"" + wsId + "\" })) end end"))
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
      if (name === "windowtitle" || name === "windowtitlev2") {
        // The compact 3x3 bar dot matrix never shows window titles; only
        // refresh on title changes while the detailed popup card is open.
        if (root.popupOpen) root.scheduleClientsRefresh()
        return
      }
      if (name === "configreloaded" || name === "createworkspace" || name === "destroyworkspace" ||
          name === "openwindow" || name === "closewindow" || name === "movewindow" ||
          name === "movewindowv2" || name === "workspace" || name === "workspacev2" ||
          name === "activewindow" || name === "activewindowv2" || name === "focusedmon" ||
          name === "fullscreen") {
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
  readonly property int visRowCount: Math.max(1, root.visibleBarRows.length)
  readonly property real fullDotSize: visRowCount <= 2 ? 4.5 : (visRowCount === 3 ? 4.0 : (visRowCount === 4 ? 3.5 : 3.0))
  readonly property real smallDotSize: Math.max(1.8, fullDotSize * 0.56)
  readonly property real dotGap: visRowCount <= 2 ? 2.5 : (visRowCount === 3 ? 2.0 : 1.5)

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
      spacing: root.dotGap

      Repeater {
        model: root.visibleBarRows

        Row {
          id: barRow
          required property var modelData
          required property int index

          spacing: root.dotGap
          height: barRow.modelData.isOverflowRow ? root.smallDotSize : root.fullDotSize

          Repeater {
            model: barRow.modelData.dots

            Item {
              id: cellSlot
              required property var modelData
              required property int index

              readonly property bool isOverflow: !!modelData.isOverflow
              readonly property bool isFocused: !!modelData.isFocused
              readonly property bool isEmptySlot: !!modelData.isEmptySlot
              readonly property real diameter: isOverflow ? root.smallDotSize : root.fullDotSize
              readonly property color glowColor: root.rowGlowColor(
                modelData.rowIdx,
                root.rowCount,
                modelData.colIdx,
                modelData.totalCols
              )

              width: isOverflow && !barRow.modelData.isOverflowRow ? root.smallDotSize : root.fullDotSize
              height: barRow.height

              Rectangle {
                anchors.centerIn: parent
                width: cellSlot.diameter
                height: cellSlot.diameter
                radius: width / 2

                Behavior on width { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

                // All dots are equal circular dots; active dot is colored in & glowing;
                // overflow dots (beyond 3x3) are smaller and darker.
                color: cellSlot.isFocused
                  ? Qt.lighter(cellSlot.glowColor, 1.32)
                  : (cellSlot.isOverflow
                    ? Qt.rgba(1, 1, 1, cellSlot.isEmptySlot ? 0.16 : 0.24)
                    : (cellSlot.isEmptySlot
                      ? Qt.rgba(1, 1, 1, barRow.modelData.focused ? 0.14 : 0.08)
                      : Qt.rgba(1, 1, 1, barRow.modelData.focused ? 0.68 : 0.44)))
                border.width: (!cellSlot.isFocused && !cellSlot.isOverflow && cellSlot.isEmptySlot) ? 1 : 0
                border.color: Qt.rgba(1, 1, 1, barRow.modelData.focused ? 0.42 : 0.26)

                layer.enabled: cellSlot.isFocused
                layer.effect: Component {
                  Item {
                    id: dotGlowRoot
                    property var source

                    MultiEffect {
                      anchors.fill: parent
                      source: dotGlowRoot.source
                      autoPaddingEnabled: true
                      shadowEnabled: true
                      shadowColor: cellSlot.glowColor
                      shadowBlur: 0.40
                      shadowScale: 1.0
                      shadowVerticalOffset: 0
                      shadowHorizontalOffset: 0
                      shadowOpacity: 0.85
                    }

                    MultiEffect {
                      anchors.fill: parent
                      source: dotGlowRoot.source
                      autoPaddingEnabled: true
                      shadowEnabled: true
                      shadowColor: cellSlot.glowColor
                      shadowBlur: 0.22
                      shadowScale: 1.0
                      shadowVerticalOffset: 0
                      shadowHorizontalOffset: 0
                      shadowOpacity: 0.90
                    }

                    MultiEffect {
                      anchors.fill: parent
                      source: dotGlowRoot.source
                      autoPaddingEnabled: true
                      shadowEnabled: true
                      shadowColor: cellSlot.glowColor
                      shadowBlur: 0.10
                      shadowScale: 1.0
                      shadowVerticalOffset: 0
                      shadowHorizontalOffset: 0
                      shadowOpacity: 0.95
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
    contentWidth: popup.fittedContentWidth(Math.max(Style.space(275), popupColumn.implicitWidth + popup.padding * 2 + 8), Style.space(620))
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
        width: Math.max(popupRowsCol.implicitWidth, Style.space(255))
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

            spacing: Style.space(6)

            // Window & blank slot cards along the scrolling row (no workspace numbers)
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
