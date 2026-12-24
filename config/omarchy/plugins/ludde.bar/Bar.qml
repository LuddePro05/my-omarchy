import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQml.Models
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "BarModel.js" as BarModel

Item {
  id: root

  // The omarchy-shell host injects omarchyPath from OMARCHY_PATH.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  // Injected by the host shell so bar slots can resolve enabled widgets.
  property var barWidgetRegistry: fallbackBarWidgetRegistry
  // Read-only registry view for third-party full bars; the built-in bar does
  // not otherwise need it, but declaring it keeps clone construction atomic.
  property var pluginRegistry: null
  // Injected by the host shell every time shell.json is reloaded. Holds the
  // `bar:` subtree: position, background, layout. The host owns file IO;
  // the bar just renders whatever it's handed. The bar font follows the
  // OS-level fontconfig monospace binding — it is not stored in shell.json.
  property var barConfig: ({})
  // Injected by the host shell. Used for shell-wide actions such as opening
  // settings and persisting inline widget state.
  property var shell: null
  // Manifest for the active bar option. Present for custom bars and useful for
  // diagnostics; the built-in bar does not otherwise need it.
  property var manifest: null
  QtObject {
    id: fallbackBarWidgetRegistry
    property var widgets: ({})
    property int revision: 0
    function metadataFor(id) { return null }
  }
  // Mirrors the on-disk `bar-off` flag so the user can hide the bar without
  // killing the entire shell. Hidden panels stay mapped but park off-screen
  // without an exclusion zone; updated by the FileView watcher further down.
  property bool barHidden: false
  readonly property bool sessionLocked: !!(root.shell && root.shell.sessionLocked)
  property bool screensaverActive: false
  property var screensaverWindows: ({})
  property int screensaverWindowCount: 0
  property string home: Quickshell.env("HOME")
  property string stateHome: home + "/.local/state"
  property string omarchyConfigDir: home + "/.config/omarchy"
  property var fallbackBarConfig: ({
    position: "top",
    background: "opaque",
    layout: { left: [], centerBegin: [], center: [], centerEnd: [], right: [] }
  })
  property var layoutConfig: fallbackBarConfig.layout
  property bool requestedTransparent: false
  property bool useTransparentForeground: false
  property bool transparent: false
  // A see-through bar that Hyprland blurs behind (the bar-glassy toggle), so
  // its theme background stays faintly. A transparent bar wins over it.
  property bool glassy: false
  // The look the blur behind the bar was last synced for. A background set by
  // editing shell.json skips the CLI, so the bar syncs Hyprland's blur itself.
  property string glassSyncedLook: ""
  // One bar surface exists per monitor and each reports into this count, so a
  // pointer crossing from one monitor's bar to another's stays counted however
  // the enter and leave interleave. A single shared bool would be left false by
  // whichever event landed last.
  property int barHoverCount: 0
  // True while the pointer is over any bar, widgets included.
  readonly property bool barHovered: barHoverCount > 0
  // The indicator peek, open while the pointer is on any bar. Plugins read it
  // by this name through their bar API.
  property bool centerSectionRevealHeld: false
  property bool centerHoverRevealSuppressed: false
  property int barConfigSerial: 0
  property string position: "top"
  // Resolves through fontconfig at paint time (Style.font.family defaults
  // to "monospace"), so changing the system font (via `omarchy-font-set`)
  // updates the bar without a reload.
  property string fontFamily: Style.font.family
  // Bound to the central Color singleton so the bar tracks shell.toml's
  // [bar] section. Property names kept for the rest of this file's bindings.
  property color themeForeground: "#ffffff"
  property color themeContrastForeground: Commons.Color.background
  property color transparentForeground: "#ffffff"
  property color foreground: themeForeground
  property bool foregroundAnimationEnabled: true

  // --- Adaptive bar background & color ---
  readonly property color wallpaperColor: Qt.color("#181824")
  readonly property color defaultBarColor: Commons.Color.background
  property color detectedAppColor: wallpaperColor
  property real targetBarAlpha: 0.0
  property int currentWorkspaceId: 1
  property string activeWindowClass: ""
  property string activeWindowTitle: ""
  property bool activeWindowFullscreen: false
  property bool activeWindowFloating: false
  property int activeWindowX: 0
  property int activeWindowY: 0
  property int activeWindowW: 0
  property int activeWindowH: 0
  property int activeMonitorX: 0
  property int activeMonitorY: 0
  property int activeMonitorW: 1920
  property int activeMonitorH: 1200
  property bool colorSamplePending: false
  property bool colorSampleIsSettle: false
  property var appColorCache: ({
    "chromium": Commons.Color.background,
    "google-chrome": Commons.Color.background,
    "code": Commons.Color.background,
    "com.microsoft.vscode": Commons.Color.background,
    "alacritty": Commons.Color.background,
    "kitty": Commons.Color.background,
    "org.omarchy.agent": Commons.Color.background,
    "md.obsidian.obsidian": Qt.color("#282828"),
    "obsidian": Qt.color("#282828")
  })

  function isColorLight(c) {
    if (!c) return false
    var lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    return lum > 0.55
  }

  property color barForeground: useTransparentForeground ? transparentForeground : (isColorLight(detectedAppColor) ? Commons.Color.background : themeForeground)
  property color background: Qt.rgba(detectedAppColor.r, detectedAppColor.g, detectedAppColor.b, targetBarAlpha)
  readonly property color glassBackground: Qt.rgba(background.r, background.g, background.b, Math.min(background.a, 0.35))
  readonly property color pillBackground: targetBarAlpha <= 0.001 ? Qt.lighter(wallpaperColor, 1.20) : (isColorLight(background) ? Qt.darker(background, 1.10) : Qt.lighter(background, 1.20))
  property color urgent: Commons.Color.bar.active

  onTargetBarAlphaChanged: {
    useTransparentForeground = (targetBarAlpha < 0.2)
    if (targetBarAlpha < 0.2) scheduleTransparentForegroundRefresh()
  }

  // Fast and smooth 180ms transitions matching Hyprland's fluent_decel workspace curves
  Behavior on barForeground { enabled: root.foregroundAnimationEnabled; ColorAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  Behavior on background { ColorAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  Behavior on urgent { ColorAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  property var tooltipTarget: null
  property var pendingTooltipTarget: null
  property string tooltipText: ""
  property string pendingTooltipText: ""
  property bool tooltipShown: false
  property int tooltipRequest: 0
  property var activePopout: null
  // A widget is being dragged that could go into the tray section, so the
  // tray's drawer opens to show where.
  readonly property bool traySectionDragActive: !!barDragSource && !barDragSource.hostsTraySection
  // An open panel from a widget in the tray section keeps the tray's drawer
  // open, so the panel's widget stays on screen under it.
  readonly property bool traySectionPopoutOpen: {
    var owner = activePopout
    if (!owner) return false
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (slot && slot.activeItem === owner) return slot.region === "tray"
    }
    return false
  }
  property var barDragSource: null
  // Where the dragged widget would land: { slot, after } beside a widget, or
  // { region, after } at an end of a section (see BarModel.centerDropTarget
  // and BarModel.traySectionDropTarget).
  property var barDragTarget: null
  readonly property string barDragRegion: barDragTarget ? (barDragTarget.slot ? barDragTarget.slot.region : barDragTarget.region) : ""
  // Where room is open for the dragged widget (BarModel.dropRoom), and that
  // room's length along the bar.
  property var barDragRoom: null
  property real barDragExtent: 0
  // The room as the dragged widget's ghost draws it: its length along the
  // bar, and across it the widget's own size, as its spacers have.
  readonly property real barDragGhostWidth: vertical ? (barDragSource ? barDragSource.widgetWidth : 0) : barDragExtent
  readonly property real barDragGhostHeight: vertical ? barDragExtent : (barDragSource ? barDragSource.widgetHeight : 0)
  // How much of the room each place holds, keyed "region:index"
  // (BarModel.fadeShares), and so its length there in whole pixels
  // (BarModel.roomLengths). The places holding some of it, as one string,
  // change only as a place opens or closes, so a section's rows aren't worked
  // out again on every frame of a move. The dragged widget's own place is
  // `barDragHome`, where it keeps its room in its slot.
  property var barDragShares: ({})
  readonly property var barDragLengths: BarModel.roomLengths(barDragExtent, barDragShares)
  readonly property string barDragPlaces: Object.keys(barDragShares).filter(function(place) { return barDragShares[place] > 0 }).sort().join(",")
  property string barDragHome: ""
  // The keys each section showed as the drag started (layoutWidgets). They
  // hold while no widget moves about.
  property string barDragKeys: ""
  // The spacers a drag has put in the sections, where a released widget can
  // land (DragSpacer).
  property var dragSpacers: []
  // A released widget's ghost gliding from the pointer to where it lands
  // (settleBarDrag), and how far along it is.
  property var barSettle: null
  property real barSettleProgress: 0
  property var barDragWindow: null
  property var barDragScreen: null
  property url barDragImageUrl: ""
  property real barDragSceneX: 0
  property real barDragSceneY: 0
  property real barDragScreenX: 0
  property real barDragScreenY: 0
  property real barDragOffsetX: 0
  property real barDragOffsetY: 0
  property bool barMoveActive: false
  property string barMoveCandidate: ""
  property var barMoveWindow: null
  property var barMoveScreen: null
  property var clickTargets: []
  // Every widget's place on every bar surface (ModuleSlot), and every widget
  // itself (WidgetHost), which its slot borrows from its surface's pool.
  property var moduleSlots: []
  property var widgetHosts: []
  property var centerBoxes: []
  property var pluginBarApis: ({})
  // target -> { target, pluginId, clickTarget, popout }. Keyed by object so a
  // registration edits one entry in place instead of copying and rescanning an
  // array in QML; Qt's Map still finds a key by a native linear scan.
  readonly property var pluginObjectOwners: new Map()
  property bool pluginBarApiSyncQueued: false

  Component {
    id: pluginBarApiComponent
    PluginBarApi { }
  }

  function publicLayoutConfig() {
    return JSON.parse(JSON.stringify(root.layoutConfig || {}))
  }

  function bindPluginBarApi(api) {
    if (!api) return
    api.foreground = Qt.binding(function() { return root.foreground })
    api.barForeground = Qt.binding(function() { return root.barForeground })
    api.background = Qt.binding(function() { return root.background })
    api.urgent = Qt.binding(function() { return root.urgent })
    api.fontFamily = Qt.binding(function() { return root.fontFamily })
    api.position = Qt.binding(function() { return root.position })
    api.vertical = Qt.binding(function() { return root.vertical })
    api.barHidden = Qt.binding(function() { return root.barHidden })
    api.sessionLocked = Qt.binding(function() { return root.sessionLocked })
    api.barSize = Qt.binding(function() { return root.barSize })
    api.transparent = Qt.binding(function() { return root.transparent })
    api.foregroundAnimationEnabled = Qt.binding(function() { return root.foregroundAnimationEnabled })
    api.traySectionDragActive = Qt.binding(function() { return root.traySectionDragActive })
    api.traySectionPopoutOpen = Qt.binding(function() { return root.traySectionPopoutOpen })
    root.syncPluginBarApiObjects(api)
  }

  // Each api keeps its own detached copy of the layout. A flush serialises
  // the layout once and passes the string in so it is not re-serialised for
  // every plugin.
  function syncPluginBarApiObjects(api, layoutSnapshot) {
    if (!api) return
    api.activePopout = root.pluginOwnsBarObject(api.pluginId, root.activePopout)
      ? root.activePopout : (root.activePopout ? api.foreignPopoutMarker : null)
    api.clickTargets = root.pluginClickTargets(api.pluginId)
    api.layoutConfig = layoutSnapshot !== undefined
      ? JSON.parse(layoutSnapshot) : root.publicLayoutConfig()
  }

  function pluginObjectRecord(target) {
    return target ? (pluginObjectOwners.get(target) || null) : null
  }

  function markPluginObject(pluginId, target, role) {
    var key = String(pluginId || "")
    if (!key || !target) return false
    var record = root.pluginObjectRecord(target)
    if (record && record.pluginId !== key) return false
    if (!record) {
      record = { target: target, pluginId: key, clickTarget: false, popout: false }
      pluginObjectOwners.set(target, record)
    }
    record[role] = true
    return true
  }

  function unmarkPluginObject(pluginId, target, role) {
    var key = String(pluginId || "")
    var record = root.pluginObjectRecord(target)
    if (!record || record.pluginId !== key) return
    record[role] = false
    if (!record.clickTarget && !record.popout) pluginObjectOwners.delete(target)
  }

  function pluginOwnsBarObject(pluginId, target) {
    var record = target ? root.pluginObjectRecord(target) : null
    return !!record && record.pluginId === String(pluginId || "")
  }

  function pluginClickTargets(pluginId) {
    var out = []
    for (var i = 0; i < root.clickTargets.length; i++) {
      var target = root.clickTargets[i]
      if (root.pluginOwnsBarObject(pluginId, target)) out.push(target)
    }
    return out
  }

  // Every click target registration, popout change and layout change used to
  // resync every plugin api synchronously. Startup alone is hundreds of
  // registrations, each walking every api and every target, so coalesce them
  // into one resync per event-loop turn (as onWidgetHostsChanged already does
  // for prunePluginBarApis). bindPluginBarApi still syncs a brand-new api
  // directly so a widget never sees an empty api on its first read.
  function schedulePluginBarApiSync() {
    if (pluginBarApiSyncQueued) return
    pluginBarApiSyncQueued = true
    Qt.callLater(root.syncAllPluginBarApiObjects)
  }

  function syncAllPluginBarApiObjects() {
    pluginBarApiSyncQueued = false
    var layoutSnapshot = JSON.stringify(root.layoutConfig || {})
    for (var id in pluginBarApis) {
      var api = pluginBarApis[id]
      if (api) root.syncPluginBarApiObjects(api, layoutSnapshot)
    }
  }

  function registerPluginClickTarget(pluginId, target) {
    if (!root.markPluginObject(pluginId, target, "clickTarget")) return
    root.registerClickTarget(target)
  }

  function unregisterPluginClickTarget(pluginId, target) {
    if (!root.pluginOwnsBarObject(pluginId, target)) return
    root.unregisterClickTarget(target)
    root.unmarkPluginObject(pluginId, target, "clickTarget")
  }

  // A plugin may read api.activePopout right after asking for its popout, so
  // its own api is brought up to date inline; everyone else waits for the
  // coalesced resync.
  function requestPluginPopout(pluginId, owner) {
    if (!root.markPluginObject(pluginId, owner, "popout")) return
    root.requestPopout(owner)
    root.syncPluginBarApiObjects(pluginBarApis[String(pluginId || "")])
  }

  function releasePluginPopout(pluginId, owner) {
    if (!root.pluginOwnsBarObject(pluginId, owner)) return
    root.releasePopout(owner)
    root.unmarkPluginObject(pluginId, owner, "popout")
    root.syncPluginBarApiObjects(pluginBarApis[String(pluginId || "")])
  }

  function pluginBarApiFor(pluginId, moduleName, registered) {
    var key = String(pluginId || "")
    if (!key) return null

    var pluginShell = null
    if (registered && root.shell && typeof root.shell.pluginShellForId === "function") {
      // Only the trusted built-in bar receives ShellRoot and can request a
      // service-capable facade for the widget it is instantiating.
      pluginShell = root.shell.pluginShellForId(moduleName)
    } else if (root.shell && typeof root.shell.pluginShellForBarEntry === "function") {
      // Replacement bars receive a service-less entry facade. Giving an
      // untrusted bar a generic facade factory would let it retrieve another
      // third-party plugin's live service object.
      pluginShell = root.shell.pluginShellForBarEntry(key, moduleName)
    }

    if (pluginBarApis[key]) {
      pluginBarApis[key].shell = pluginShell
      return pluginBarApis[key]
    }

    var api = pluginBarApiComponent.createObject(null, {
      pluginId: key,
      moduleName: String(moduleName || ""),
      shell: pluginShell,
      _showTooltip: function(target, text) { root.showTooltip(target, text) },
      _hideTooltip: function(target) { root.hideTooltip(target) },
      _registerClickTarget: function(target) { root.registerPluginClickTarget(key, target) },
      _unregisterClickTarget: function(target) { root.unregisterPluginClickTarget(key, target) },
      _requestPopout: function(owner) { root.requestPluginPopout(key, owner) },
      _releasePopout: function(owner) { root.releasePluginPopout(key, owner) },
      _switchPanelFrom: function(owner, direction) { return root.switchPanelFrom(owner, direction) },
      _targetBelongsToWindow: function(target, window) { return root.targetBelongsToWindow(target, window) },
      _moduleWidgets: function(requestedId) {
        return String(requestedId || "") === String(moduleName || "")
          ? root.moduleWidgets(moduleName) : []
      },
      _run: function(command) { root.run(command) }
    })
    if (!api) return null
    root.bindPluginBarApi(api)

    var next = ({})
    for (var id in pluginBarApis) next[id] = pluginBarApis[id]
    next[key] = api
    pluginBarApis = next
    return api
  }

  function pluginBarApiUsed(pluginId) {
    for (var i = 0; i < widgetHosts.length; i++) {
      var host = widgetHosts[i]
      if (host && host.pluginApiId === pluginId) return true
    }
    return false
  }

  function releasePluginObjects(pluginId) {
    var owned = Array.from(pluginObjectOwners.values())
    for (var i = 0; i < owned.length; i++) {
      var record = owned[i]
      if (!record || record.pluginId !== pluginId) continue
      if (record.clickTarget) root.unregisterClickTarget(record.target)
      if (record.popout && root.activePopout === record.target) root.releasePopout(record.target)
      pluginObjectOwners.delete(record.target)
    }
  }

  function prunePluginBarApis() {
    var next = ({})
    for (var id in pluginBarApis) {
      var api = pluginBarApis[id]
      if (root.pluginBarApiUsed(id)) {
        next[id] = api
        continue
      }
      root.releasePluginObjects(id)
      if (api && typeof api.destroy === "function") api.destroy()
    }
    pluginBarApis = next
  }

  onActivePopoutChanged: schedulePluginBarApiSync()
  onClickTargetsChanged: schedulePluginBarApiSync()
  onLayoutConfigChanged: schedulePluginBarApiSync()
  // A layout written from elsewhere that moves widgets about mid-drag leaves
  // the drag's room in the wrong places, so the drag lets go and the layout
  // stands as written. A widget whose settings change keeps its key
  // (BarModel.layoutWidgets), so that alone leaves the drag be. Later, since
  // the change is still reaching the sections' models.
  onLayoutWidgetsChanged: if (barDragSource && JSON.stringify(layoutWidgets.sections) !== barDragKeys) Qt.callLater(clearBarDrag)
  onWidgetHostsChanged: Qt.callLater(prunePluginBarApis)

  Component.onDestruction: {
    for (var id in pluginBarApis) {
      root.releasePluginObjects(id)
      if (pluginBarApis[id] && typeof pluginBarApis[id].destroy === "function")
        pluginBarApis[id].destroy()
    }
    pluginBarApis = ({})
  }

  function registerClickTarget(target) {
    if (!target || clickTargets.indexOf(target) !== -1) return
    var next = clickTargets.slice()
    next.push(target)
    clickTargets = next
  }

  function unregisterClickTarget(target) {
    var next = clickTargets.filter(function(item) { return item !== target })
    clickTargets = next
  }

  function registerModuleSlot(slot) {
    if (!slot || moduleSlots.indexOf(slot) !== -1) return
    var next = moduleSlots.slice()
    next.push(slot)
    moduleSlots = next
  }

  function unregisterModuleSlot(slot) {
    var next = moduleSlots.filter(function(item) { return item !== slot })
    moduleSlots = next
  }

  function registerWidgetHost(host) {
    if (!host || widgetHosts.indexOf(host) !== -1) return
    widgetHosts = widgetHosts.concat([host])
  }

  function unregisterWidgetHost(host) {
    widgetHosts = widgetHosts.filter(function(item) { return item !== host })
  }

  function registerCenterBox(box) {
    if (!box || centerBoxes.indexOf(box) !== -1) return
    centerBoxes = centerBoxes.concat([box])
  }

  function unregisterCenterBox(box) {
    centerBoxes = centerBoxes.filter(function(item) { return item !== box })
  }

  // The center box drawn on a bar surface. Each surface declares one in the
  // middle of the bar and one beside the right section, and draws one of them.
  function centerBoxFor(window) {
    for (var i = 0; i < centerBoxes.length; i++) {
      var box = centerBoxes[i]
      if (box && box.active && root.sameWindow(box.window, window)) return box
    }
    return null
  }

  // Where a drop lands in the box, in scene coordinates. During a drag it
  // takes in any room the box has opened for the dragged widget, so a drop
  // that lands in the box keeps landing there until the pointer leaves that
  // room, and it reaches the bar's thickness at least, so an empty box,
  // which takes no room, can still be hit.
  function centerBoxDropRect(box) {
    if (!box) return null
    try {
      var point = box.mapToItem(null, 0, 0)
      return BarModel.centerDropZone({ x: point.x, y: point.y, width: box.width, height: box.height }, box.crossSize, root.vertical)
    } catch (e) {
      return null
    }
  }

  function debugBarGeometry() {
    var out = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.activeItem) continue
      var point = { x: slot.x, y: slot.y }
      try {
        point = slot.mapToItem(null, 0, 0)
      } catch (e) {
      }
      out.push({
        id: slot.moduleName,
        section: slot.region,
        x: Math.round(point.x),
        y: Math.round(point.y),
        width: Math.round(slot.width),
        height: Math.round(slot.height),
        visible: slot.visible === true && slot.width > 0 && slot.height > 0,
        itemVisible: slot.activeItem.visible === true,
        itemWidth: Math.round(slot.activeItem.implicitWidth || 0),
        itemHeight: Math.round(slot.activeItem.implicitHeight || 0)
      })
    }
    return out
  }

  function targetWindow(target) {
    return target && target.QsWindow ? target.QsWindow.window : null
  }

  function targetBelongsToWindow(target, window) {
    return !!target && !!window && targetWindow(target) === window
  }

  function slotWindow(slot) {
    if (!slot) return null
    return targetWindow(slot.activeItem) || targetWindow(slot)
  }

  function sameWindow(left, right) {
    if (!left || !right) return false
    if (left === right) return true
    return !!left.screen && !!right.screen && !!left.screen.name && !!right.screen.name && left.screen.name === right.screen.name
  }

  function targetTooltipHovered(target) {
    return !!target && target.visible !== false && target.opacity !== 0 && target.tooltipHovered === true
  }

  function clearTooltip() {
    tooltipTimer.stop()
    pendingTooltipTarget = null
    pendingTooltipText = ""
    tooltipTarget = null
    tooltipText = ""
    tooltipShown = false
  }

  function clearBarDrag() {
    barDragSource = null
    barDragWindow = null
    barDragScreen = null
    barDragImageUrl = ""
    barDragTarget = null
    barDragRoom = null
    barDragExtent = 0
    barDragKeys = ""
    barDragRegrab.stop()
    barSettle = null
    barSettleAnimation.stop()
    // The room closes at once: a drop now fills it, and anything else is
    // already back in place.
    barDragShares = {}
    barDragHome = ""
    roomFader.stop()
    barDragSceneX = 0
    barDragSceneY = 0
    barDragScreenX = 0
    barDragScreenY = 0
    barDragOffsetX = 0
    barDragOffsetY = 0
  }

  function windowScreenPoint(scenePoint, window) {
    var x = scenePoint ? scenePoint.x : 0
    var y = scenePoint ? scenePoint.y : 0
    if (!window || !window.screen) return { x: x, y: y }

    if (root.position === "bottom")
      y += Math.max(0, window.screen.height - window.height)
    else if (root.position === "right")
      x += Math.max(0, window.screen.width - window.width)

    return { x: x, y: y }
  }

  function barDragScreenPoint(scenePoint) {
    return windowScreenPoint(scenePoint, barDragWindow)
  }

  // Split the screen along its diagonals (in normalized space, so widescreens
  // don't bias toward left/right): whichever triangle holds the cursor names
  // the candidate edge.
  function nearestScreenEdge(point, screen) {
    var nx = screen.width > 0 ? Util.clamp(point.x / screen.width, 0, 1) : 0.5
    var ny = screen.height > 0 ? Util.clamp(point.y / screen.height, 0, 1) : 0.5

    var edge = "top"
    var best = ny
    if (1 - ny < best) { edge = "bottom"; best = 1 - ny }
    if (nx < best) { edge = "left"; best = nx }
    if (1 - nx < best) { edge = "right"; best = 1 - nx }
    return edge
  }

  function beginBarMove(window) {
    barMoveWindow = window
    barMoveScreen = window ? window.screen : null
    barMoveCandidate = position
    barMoveActive = true
  }

  function updateBarMove(screenPoint) {
    if (!barMoveActive || !barMoveScreen) return
    barMoveCandidate = nearestScreenEdge(screenPoint, barMoveScreen)
  }

  function clearBarMove() {
    barMoveActive = false
    barMoveCandidate = ""
    barMoveWindow = null
    barMoveScreen = null
  }

  function finishBarMove() {
    var edge = barMoveCandidate
    if (!barMoveActive || !edge || edge === position) {
      clearBarMove()
      return
    }

    clearBarMove()
    setBarPosition(edge)
  }

  function setBarPosition(value) {
    var next = normalizePosition(value)
    if (root.shell && typeof root.shell.mutateShellConfig === "function") {
      root.shell.mutateShellConfig(function(config) {
        if (!Util.isPlainObject(config.bar)) config.bar = {}
        config.bar.position = next
      })
    } else {
      root.position = next
    }
  }

  // A copy of the widget for its ghost and its room to show. A widget that
  // changes size mid-drag is copied again, keeping the last copy until then.
  function captureBarDragGhost(slot) {
    var item = slot && slot.activeItem ? slot.activeItem : null
    if (!item || typeof item.grabToImage !== "function") return

    var grabWidth = Math.max(1, Math.ceil(slot.widgetWidth))
    var grabHeight = Math.max(1, Math.ceil(slot.widgetHeight))
    item.grabToImage(function(result) {
      if (root.barDragSource !== slot || !result || !result.url) return
      root.barDragImageUrl = result.url
    }, Qt.size(grabWidth, grabHeight))
  }

  function requestPopout(owner) {
    if (activePopout === owner) return
    if (activePopout) {
      if ("closeForPopoutSwitch" in activePopout) activePopout.closeForPopoutSwitch()
      else if ("close" in activePopout) activePopout.close()
    }
    activePopout = owner
  }

  function releasePopout(owner) {
    if (activePopout === owner) activePopout = null
  }

  readonly property bool vertical: position === "left" || position === "right"
  readonly property int barSize: vertical ? Style.bar.sizeVertical : Style.bar.sizeHorizontal

  // Display cutouts (a camera notch) the platform's own package describes in
  // the fixed platform root, which no environment variable moves. Most machines
  // have none. It is read as the shell starts (blockLoading), so a bar surface
  // knows before it maps whether its screen may have one. See
  // BarModel.parseCutouts.
  // Read synchronously at startup (the FileView blocks loading, so the bar
  // knows before it maps whether its screen may have a cutout), then kept
  // current by its load handlers below. Binding this to the missing flag
  // the handlers write — as it was — loops on every shell start.
  property var displayCutouts: BarModel.parseCutouts(displayCutoutsFile.text())
  FileView {
    id: displayCutoutsFile

    // A file that went away describes nothing, whatever text() still holds.
    property bool missing: false

    path: "/usr/share/omarchy-platform/display-cutouts.json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onLoaded: {
      missing = false
      root.displayCutouts = BarModel.parseCutouts(text())
    }
    onLoadFailed: {
      missing = true
      root.displayCutouts = []
    }
    onFileChanged: reload()
  }

  // The physical mode Hyprland reports for a screen, as hyprctl monitors does.
  // Qt's whole-number devicePixelRatio can't rebuild it at a fractional scale.
  function panelModeFor(screen) {
    var monitor = screen ? Hyprland.monitorFor(screen) : null
    return monitor ? ({
      width: monitor.width,
      height: monitor.height,
      transform: monitor.lastIpcObject ? monitor.lastIpcObject.transform : 0
    }) : null
  }

  // How thick the bar is on a screen. A top bar shorter than a panel's camera
  // cutout leaves a sliver of every window peeking out beside the camera, so
  // the cutout is this panel's minimum sensible top-bar height. An
  // intentionally taller bar still wins.
  function thicknessFor(screen) {
    if (root.vertical || !screen) return root.barSize
    return Math.max(root.barSize + 8, BarModel.notchFloor(root.displayCutouts, root.position, screen.name, screen.width, screen.height, screen.devicePixelRatio, root.panelModeFor(screen), Style.bar.notchHeight))
  }

  // Each screen's bar thickness, by screen name: barSize, or more where a notch
  // floor raises a top bar. Toasts and plugins clear the bar by it; barSize
  // stays the configured size the widgets are drawn at.
  readonly property var screenBarSizes: {
    var sizes = ({})
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) sizes[screens[i].name] = root.thicknessFor(screens[i])
    return sizes
  }

  function barSizeFor(screenName) {
    return BarModel.barSizeFor(root.screenBarSizes, screenName, root.barSize)
  }

  function normalizePosition(value) {
    return BarModel.normalizePosition(value)
  }

  // The shared layout normalization, so the bar host and scriptable config
  // helpers can't drift on entry shape.
  function normalizeLayout(layout) {
    return Util.normalizeLayout(Util.isPlainObject(layout) ? layout : fallbackBarConfig.layout)
  }

  function applyBarConfig() {
    var config = Util.isPlainObject(barConfig) ? barConfig : fallbackBarConfig

    position = normalizePosition(config.position)
    // opaque, glassy or none; a config from before background says
    // transparent instead.
    var look = config.background || (config.transparent === true ? "none" : "opaque")
    setRequestedTransparency(look === "none")
    // A bar going clear waits for its text color before dropping its
    // background, so a glassy one stays glassy until then rather than
    // flashing opaque. Once clear, transparent wins over a stale glassy.
    if (look !== "none") glassy = look === "glassy"
    if (look !== glassSyncedLook) {
      glassSyncedLook = look
      Util.execDetached("omarchy-bar sync-glass")
    }

    // Each widget keeps its key while it stays in the layout, wherever it
    // moves and whatever its settings, so a config write builds just the
    // widgets it adds (layoutWidgets).
    layoutConfig = normalizeLayout(config.layout)
    barConfigSerial++
  }

  // Every widget on the bar, each under a key it keeps wherever it moves
  // (BarModel.layoutWidgets): the keys each section shows, in order, and each
  // key's entry. Every bar surface keeps one widget per key in its pool and
  // hands it to the slot of whichever section shows it (WidgetPool).
  property var widgetMemo: ({})
  readonly property var layoutWidgets: BarModel.layoutWidgets(layoutConfig, widgetMemo)

  onBarConfigChanged: applyBarConfig()

  function layoutEntries(region) {
    var serial = barConfigSerial
    var entries = layoutConfig ? layoutConfig[region] : null
    return Array.isArray(entries) ? entries : []
  }

  // Tab order for the panels in one bar region, with the three center
  // sections taken as one. Scoped to a single bar surface so tabbing walks the
  // bar the open panel belongs to instead of hopping the panel to another
  // monitor's copy of the same widget.
  function panelNavigationSlots(region, window) {
    var regions = BarModel.navigationRegions(region)
    var slots = []
    for (var r = 0; r < regions.length; r++) {
      var entries = layoutEntries(regions[r])
      for (var i = 0; i < entries.length; i++) {
        var id = entryId(entries[i])
        for (var j = 0; j < moduleSlots.length; j++) {
          var slot = moduleSlots[j]
          if (!slot || slot.region !== regions[r] || slot.moduleName !== id) continue
          if (window && !sameWindow(slotWindow(slot), window)) continue
          var item = slot.activeItem
          if (!item || item.visible !== true || slot.visible !== true || slot.width <= 0 || slot.height <= 0) continue
          if (typeof item.open !== "function" || typeof item.close !== "function" || item.opened === undefined) continue
          slots.push(slot)
          break
        }
      }
    }
    return slots
  }

  // The Nth panel in a bar region, counted the way the bar reads: layout order,
  // and only the panels actually on screen. A widget with no panel (the tray)
  // and one that is hiding itself are passed over, so the number lands on the
  // Nth panel icon the user can see rather than the Nth layout entry.
  // One-based, because it exists for hotkeys; anything else lands on no slot.
  //
  // Counting any bar surface is enough: every monitor lays its bar out from the
  // one layout, and summoning the id routes through pickPanelSlot, which opens
  // the focused monitor's copy whichever surface was counted.
  function panelWidgetIdAt(region, index) {
    var slots = panelNavigationSlots(String(region || ""), null)
    var slot = slots[Math.round(Number(index)) - 1]
    return slot ? String(slot.moduleName || "") : ""
  }

  function switchPanelFrom(owner, direction) {
    if (!owner) return false

    var currentSlot = null
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (slot && slot.activeItem === owner) {
        currentSlot = slot
        break
      }
    }
    if (!currentSlot) return false

    var slots = panelNavigationSlots(currentSlot.region, slotWindow(currentSlot))
    if (slots.length < 2) return false

    var currentIndex = -1
    for (var j = 0; j < slots.length; j++) {
      if (slots[j] === currentSlot) {
        currentIndex = j
        break
      }
    }
    if (currentIndex < 0) return false

    var step = direction < 0 ? -1 : 1
    var nextSlot = slots[(currentIndex + step + slots.length) % slots.length]
    if (!nextSlot || !nextSlot.activeItem || nextSlot.activeItem === owner) return false

    nextSlot.activeItem.open()
    return true
  }

  // Every live instance of a widget id. A bar surface is built per monitor, so
  // a widget that appears once in the layout is still live once per screen.
  function moduleWidgets(pluginId) {
    var id = String(pluginId || "")
    var items = []
    if (!id) return items
    for (var i = 0; i < widgetHosts.length; i++) {
      var host = widgetHosts[i]
      if (!host || !host.activeItem || host.moduleName !== id) continue
      items.push(host.activeItem)
    }
    return items
  }

  function slotScreenName(slot) {
    var window = slotWindow(slot)
    return window && window.screen ? String(window.screen.name || "") : ""
  }

  // The output Hyprland has focused, which is where a keyboard-summoned panel
  // belongs. Empty until Hyprland reports one, which leaves panel routing on
  // its per-monitor fallback rather than guessing at an output.
  function focusedScreenName() {
    var monitor = Hyprland.focusedMonitor
    return monitor ? String(monitor.name || "") : ""
  }

  // Resolve the live bar-widget instance for a plugin id (e.g. "omarchy.bluetooth").
  // Only widgets that expose popup open/close methods count; plain indicators
  // (clock, workspaces, tray) return null. Used by shell.summon/toggle so
  // panel hotkeys route through the bar instead of a per-target IPC handler
  // that only reaches whichever per-monitor instance claimed the target.
  function findPanelWidget(pluginId) {
    var id = String(pluginId || "")
    if (!id) return null
    var candidates = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.activeItem) continue
      if (slot.moduleName !== id) continue
      var item = slot.activeItem
      if (typeof item.open !== "function" || typeof item.close !== "function" || item.opened === undefined) continue
      candidates.push({ slot: slot, screenName: slotScreenName(slot), opened: item.opened === true })
    }
    // One copy per monitor, some of which may not be drawn. See
    // BarModel.pickPanelSlot for which one a hotkey acts on.
    var chosen = BarModel.pickPanelSlot(candidates, focusedScreenName())
    return chosen ? chosen.activeItem : null
  }

  function summonBarWidget(pluginId) {
    var item = findPanelWidget(pluginId)
    if (!item || typeof item.open !== "function") return false
    item.open()
    return true
  }

  function hideBarWidget(pluginId) {
    var item = findPanelWidget(pluginId)
    if (!item || typeof item.close !== "function") return false
    item.close()
    return true
  }

  function isBarWidgetOpen(pluginId) {
    var item = findPanelWidget(pluginId)
    return !!item && item.opened === true
  }

  function entrySettings(entry) {
    return BarModel.entrySettings(entry)
  }

  function entryId(entry) {
    return BarModel.entryId(entry)
  }

  function moduleString(entry, key, fallback) {
    return BarModel.moduleString(entry, key, fallback)
  }

  function canonicalWidgetId(name) {
    return Util.canonicalWidgetId(name)
  }

  function expandPath(path) {
    return BarModel.expandPath(path, home)
  }

  function customModuleSafeName(name) {
    return BarModel.customModuleSafeName(name)
  }

  function customModuleType(entry) {
    return BarModel.customModuleType(entry)
  }

  function customModuleSource(entry) {
    var source = BarModel.customModulePath(entry, home, omarchyConfigDir)
    return source ? Util.fileUrl(source) : ""
  }

  Component.onCompleted: {
    applyBarConfig()
    activeWindowQueryProc.running = true
    scheduleTransparentForegroundRefresh()
  }

  // The indicator peek opens as the pointer comes onto the bar and holds until
  // it leaves. Revealing the indicators widens their section, which can slide a
  // widget under a stationary pointer, so nothing narrower than the whole bar
  // can hold it without opening and closing it in a loop.
  function setBarHovered(hovered) {
    barHoverCount = Math.max(0, barHoverCount + (hovered ? 1 : -1))
    if (barHoverCount > 0) {
      centerSectionRevealTimer.stop()
      centerSectionRevealHeld = true
    } else {
      centerSectionRevealTimer.restart()
    }
  }

  function setCenterHoverRevealSuppressed(value) {
    centerHoverRevealSuppressed = !!value
  }

  Timer {
    id: centerSectionRevealTimer
    interval: 120
    // A pointer that dips off the bar and straight back leaves the peek open.
    onTriggered: if (!root.barHovered) root.centerSectionRevealHeld = false
  }

  function run(command) {
    if (!command) return

    Util.execDetached(command)
  }

  // Steps the bar background from clear to glassy to opaque and around. Through
  // omarchy-bar, which keeps Hyprland's blur behind a glassy bar in step.
  function cycleBackground() {
    Util.execDetached("omarchy-bar background cycle")
  }

  function moduleDropAtScene(scenePoint, sourceSlot) {
    var sourceWindow = root.slotWindow(sourceSlot) || root.barDragWindow
    if (sourceWindow && sourceWindow.contentItem) {
      var barPoint = sourceWindow.contentItem.mapFromItem(null, scenePoint.x, scenePoint.y)
      if (barPoint.x < 0 || barPoint.x > sourceWindow.contentItem.width ||
          barPoint.y < 0 || barPoint.y > sourceWindow.contentItem.height)
        return null
    }

    // The tray cannot go into its own drawer.
    var intoTraySection = !sourceSlot || !sourceSlot.hostsTraySection
    var traySlot = null
    // Each widget's own room; spacers are not widgets. The dragged widget
    // counts too: over its own room it would land back there, and folded
    // away, it still answers at the point it left, which the section's layout
    // keeps placing.
    var candidates = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.visible || slot.widgetWidth <= 0 || slot.widgetHeight <= 0) continue
      if (sourceWindow && !root.sameWindow(root.slotWindow(slot), sourceWindow)) continue
      if (slot.region === "tray" && !intoTraySection) continue
      if (intoTraySection && slot.hostsTraySection) traySlot = slot

      var slotPoint = { x: slot.x, y: slot.y }
      try {
        slotPoint = slot.mapToItem(null, 0, 0)
      } catch (e) {
      }

      candidates.push({
        slot: slot,
        region: slot.region,
        x: slotPoint.x,
        y: slotPoint.y,
        width: slot.width,
        height: slot.height
      })
    }

    // The tray's drawer section works as the center box does: over it, a
    // drop lands among the widgets in it, or in it, and off it they are out
    // of reach.
    var drawer = BarModel.traySectionDropTarget(candidates, root.traySectionDropRect(traySlot, sourceWindow), scenePoint, root.vertical, sourceSlot)
    if (drawer) return drawer
    var onBar = candidates.filter(function(row) { return row.region !== "tray" })
    var box = sourceWindow ? root.centerBoxFor(sourceWindow) : null
    return BarModel.centerDropTarget(onBar, root.centerBoxDropRect(box), scenePoint, root.vertical, sourceSlot)
  }

  // Where a drop lands in the tray's drawer section on a bar surface, in
  // scene coordinates: the section, any room a drag has opened there
  // included, reaching past it by half the bar's thickness either way, short
  // of the tray's own ends (BarModel.sectionDropZone).
  function traySectionDropRect(slot, window) {
    var shown = slot ? slot.traySectionNow() : null
    if (!shown || !window || !window.contentItem) return null
    try {
      var area = slot.widgetRoom
      var origin = area.mapToItem(null, shown.x, shown.y)
      var section = { x: origin.x, y: origin.y, width: shown.width, height: shown.height }
      var corner = area.mapToItem(null, 0, 0)
      var tray = { x: corner.x, y: corner.y, width: area.width, height: area.height }
      var reach = vertical ? window.contentItem.width : window.contentItem.height
      return BarModel.sectionDropZone(section, reach, vertical, tray)
    } catch (e) {
      return null
    }
  }

  // Lifts a widget off the bar by the point it was pressed at. Its room is the
  // length the section's layout gives it, which is whole pixels. Its panel
  // closes: placed when it opened, it wouldn't follow the widget anywhere.
  function beginBarDrag(sourceSlot, pressX, pressY) {
    var item = sourceSlot.activeItem
    if (item && item.opened === true && typeof item.close === "function") item.close()
    barDragWindow = targetWindow(sourceSlot.activeItem) || targetWindow(sourceSlot)
    barDragScreen = barDragWindow ? barDragWindow.screen : null
    barDragOffsetX = pressX
    barDragOffsetY = pressY
    captureBarDragGhost(sourceSlot)
    barDragExtent = Math.ceil(vertical ? sourceSlot.widgetHeight : sourceSlot.widgetWidth)
    startDragRoom(sourceSlot)
    barDragSource = sourceSlot
  }

  // A dragged widget that changes size, as a clock ticking over or the
  // indicator peek does, takes its room and its ghost with it. The ghost's
  // copy of it is taken again once the size settles, rather than on every
  // frame of a widget animating its size.
  function resizeBarDrag() {
    var slot = barDragSource
    if (!slot) return
    var extent = Math.ceil(vertical ? slot.widgetHeight : slot.widgetWidth)
    if (extent === barDragExtent) return
    barDragExtent = extent
    barDragRegrab.restart()
  }

  Timer {
    id: barDragRegrab
    interval: 120
    onTriggered: root.captureBarDragGhost(root.barDragSource)
  }

  Connections {
    target: root.barDragSource
    function onWidgetWidthChanged() { root.resizeBarDrag() }
    function onWidgetHeightChanged() { root.resizeBarDrag() }
  }

  // The room opens where the dragged widget is, which keeps all of it until
  // the room moves away.
  function startDragRoom(sourceSlot) {
    barDragKeys = JSON.stringify(layoutWidgets.sections)
    barDragRoom = BarModel.dropRoom(null, { key: sourceSlot.widgetKey, region: sourceSlot.region }, layoutWidgets.sections, drawnKeys(barDragWindow))
    barDragHome = dragShareKey(barDragRoom)
    var shares = {}
    shares[barDragHome] = 1
    barDragShares = shares
  }

  // Moves the room for the dragged widget to where a drop would land. The
  // place it leaves hands its room over to the new one (fadeDragRoom).
  function moveDragRoom(drop) {
    var source = barDragSource
    if (!source) return
    var next = BarModel.dropRoom(drop, { key: source.widgetKey, region: source.region }, layoutWidgets.sections, drawnKeys(barDragWindow))
    var last = barDragRoom
    barDragRoom = next
    // A widget showing itself just before the dragged one moves where home is.
    if (next.home) barDragHome = dragShareKey(next)
    if (!next || (last && dragShareKey(last) === dragShareKey(next))) return
    fadeDragRoom(0)
    roomFader.start()
  }

  // The keys of the widgets a bar surface draws, as they are now.
  function drawnKeys(window) {
    var drawn = {}
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (slot && slot.visible && slot.widgetWidth > 0 && slot.widgetHeight > 0 && sameWindow(slotWindow(slot), window)) drawn[slot.widgetKey] = true
    }
    return drawn
  }

  function dragShareKey(room) {
    return room ? room.region + ":" + room.index : ""
  }

  // A frame of the room moving, at an even pace: a place hands over the
  // whole room in 120ms.
  function fadeDragRoom(seconds) {
    var duration = Style.duration(120)
    var step = duration > 0 ? seconds * 1000 / duration : 1
    var target = dragShareKey(barDragRoom)
    barDragShares = BarModel.fadeShares(barDragShares, target, step)
    if (barDragShares[target] >= 1) roomFader.stop()
  }

  FrameAnimation {
    id: roomFader
    onTriggered: root.fadeDragRoom(frameTime)
  }

  // Where a section's list on a bar surface opens room for the dragged
  // widget, while it is dragged on that surface: each place holding some of
  // the room but the dragged widget's own, which keeps its room in its slot.
  function sectionSpacers(region, window) {
    if (!barDragSource || !barDragPlaces || !window || !sameWindow(barDragWindow, window)) return []
    var places = []
    var held = barDragPlaces.split(",")
    for (var i = 0; i < held.length; i++) {
      var split = held[i].lastIndexOf(":")
      if (held[i] !== barDragHome && held[i].slice(0, split) === region) places.push(Number(held[i].slice(split + 1)))
    }
    return places
  }

  function registerDragSpacer(spacer) {
    dragSpacers = dragSpacers.concat([spacer])
  }

  function unregisterDragSpacer(spacer) {
    dragSpacers = dragSpacers.filter(function(item) { return item !== spacer })
  }

  // Where a released widget lands: the room its drop opened, or its own room
  // when it goes back where it was.
  function dropLandingItem(sourceSlot, room) {
    if (!sourceSlot) return null
    if (!room || room.home) return sourceSlot.widgetRoom
    var sourceWindow = slotWindow(sourceSlot) || barDragWindow
    for (var i = 0; i < dragSpacers.length; i++) {
      var spacer = dragSpacers[i]
      if (spacer && spacer.region === room.region && spacer.place === room.index && sameWindow(spacer.window, sourceWindow)) return spacer
    }
    return null
  }

  // Where letting go of the dragged widget now would move its entry
  // (BarModel.moveEntry): to before the widget the room is before, or the end
  // of the section. Null when it would go back where it was.
  function dragMove() {
    var room = barDragRoom
    var source = barDragSource
    if (!room || room.home || !source) return null
    var sections = layoutWidgets.sections
    var count = (sections[room.region] || []).length
    return {
      key: source.widgetKey,
      from: { region: source.region, index: (sections[source.region] || []).indexOf(source.widgetKey), id: entryId(source.entry) },
      to: { region: room.region, index: room.index < count ? room.index : -1 },
      keys: barDragKeys
    }
  }

  // Lets go of a dragged widget: its ghost glides from the pointer into where
  // it lands, and the move is written once it gets there, so the widget takes
  // its place from where it was let go rather than sliding in from the side.
  function settleBarDrag(sourceSlot) {
    var move = dragMove()
    if (Style.duration(180) === 0) {
      landBarDrag(move)
      return
    }
    barSettle = { source: sourceSlot, move: move, room: move ? barDragRoom : null, fromX: barDragScreenX, fromY: barDragScreenY }
    barSettleProgress = 0
    barSettleAnimation.restart()
  }

  // The ghost follows the landing as it moves, so it arrives where the room
  // ends up even while the room is still moving there. Until the room
  // reaches the landing place, which has no spacer yet, it holds still.
  onBarSettleProgressChanged: {
    var settle = barSettle
    if (!settle) return
    var landing = dropLandingItem(settle.source, settle.room)
    if (!landing) return
    var center = null
    try {
      center = barDragScreenPoint(landing.mapToItem(null, landing.width / 2, landing.height / 2))
    } catch (e) {
      return
    }
    var toX = center.x - barDragGhostWidth / 2 + barDragOffsetX
    var toY = center.y - barDragGhostHeight / 2 + barDragOffsetY
    barDragScreenX = settle.fromX + (toX - settle.fromX) * barSettleProgress
    barDragScreenY = settle.fromY + (toY - settle.fromY) * barSettleProgress
  }

  NumberAnimation {
    id: barSettleAnimation
    target: root
    property: "barSettleProgress"
    from: 0
    to: 1
    duration: Style.duration(180)
    easing.type: Easing.OutCubic
    onFinished: root.finishBarSettle()
  }

  // Lands a settling widget now: when its ghost arrives, or when a new press
  // can't wait for it.
  function finishBarSettle() {
    var settle = barSettle
    if (!settle) return
    barSettle = null
    barSettleAnimation.stop()
    landBarDrag(settle.move)
  }

  // Writes where a dragged widget landed, unless widgets have moved about
  // since the drag started: a write from elsewhere that the drag hasn't let
  // go for yet (onLayoutWidgetsChanged) would put it in the wrong place. Every
  // widget keeps its own instance through the move, the dragged one too,
  // whatever else shares its id (BarModel.layoutWidgets).
  function landBarDrag(move) {
    clearBarDrag()
    if (!move || JSON.stringify(layoutWidgets.sections) !== move.keys) return
    if (!root.shell || typeof root.shell.mutateShellConfig !== "function") return
    var expected = JSON.parse(move.keys)
    var into = expected[move.to.region]
    var before = move.to.index >= 0 ? into[move.to.index] : null
    expected[move.from.region].splice(move.from.index, 1)
    into.splice(before ? into.indexOf(before) : into.length, 0, move.key)
    widgetMemo.expected = expected
    try {
      root.shell.mutateShellConfig(function(config) {
        BarModel.moveEntry(config, move, function(entry) { return Util.normalizeLayoutEntry(entry) })
      })
    } finally {
      widgetMemo.expected = null
    }
  }

  function moduleTargetClickable(target) {
    return target
      && target.visible !== false
      && target.opacity !== 0
      && target.interactive !== false
      && target.pressable !== false
      && target.concealed !== true
      && typeof target.triggerPress === "function"
  }

  function moduleClickTargetAt(slot, localX, localY) {
    for (var i = clickTargets.length - 1; i >= 0; i--) {
      var target = clickTargets[i]
      if (!moduleTargetClickable(target)) continue

      if (Util.itemContainsPoint(target, slot, localX, localY)) {
        return target
      }
    }

    if (moduleTargetClickable(slot.activeItem)) return slot.activeItem
    return null
  }

  function pressModuleClickTarget(slot, button, localX, localY) {
    var target = moduleClickTargetAt(slot, localX, localY)
    if (!target) return false

    target.triggerPress(button)
    return true
  }

  function colorHex(colorValue) {
    var c = colorValue
    if (typeof c === "string") c = Qt.color(c)
    function hexChannel(value) {
      var s = Math.round(Util.clamp(value, 0, 1) * 255).toString(16)
      return s.length < 2 ? "0" + s : s
    }
    return "#" + hexChannel(c.r) + hexChannel(c.g) + hexChannel(c.b)
  }

  function setRequestedTransparency(value) {
    var nextTransparent = value === true
    requestedTransparent = nextTransparent
    if (!nextTransparent) {
      foregroundAnimationEnabled = false
      useTransparentForeground = false
      transparent = false
      transparentForeground = themeForeground
      restoreForegroundAnimation()
      return
    }
    scheduleTransparentForegroundRefresh()
  }

  function restoreForegroundAnimation() {
    Qt.callLater(function() {
      Qt.callLater(function() { root.foregroundAnimationEnabled = true })
    })
  }

  function scheduleTransparentForegroundRefresh() {
    transparentForegroundTimer.restart()
  }

  function refreshTransparentForeground() {
    if (transparentForegroundProc.running) return

    transparentForegroundProc.command = [
      "omarchy-bar-text-color",
      root.position,
      String(root.barSize),
      colorHex(root.themeForeground),
      colorHex(root.themeContrastForeground)
    ]
    transparentForegroundProc.running = true
  }

  onRequestedTransparentChanged: scheduleTransparentForegroundRefresh()
  onPositionChanged: scheduleTransparentForegroundRefresh()
  onThemeForegroundChanged: scheduleTransparentForegroundRefresh()
  onThemeContrastForegroundChanged: scheduleTransparentForegroundRefresh()

  Timer {
    id: transparentForegroundTimer
    interval: 120
    repeat: false
    onTriggered: root.refreshTransparentForeground()
  }

  Process {
    id: transparentForegroundProc
    stdout: SplitParser {
      onRead: function(line) {
        var value = String(line || "").trim()
        if (!/^#[0-9A-Fa-f]{6}$/.test(value)) return

        root.foregroundAnimationEnabled = false
        root.transparentForeground = value
        if (root.targetBarAlpha < 0.2 || root.requestedTransparent) {
          root.useTransparentForeground = true
        }
        root.restoreForegroundAnimation()
      }
    }
  }

  FileView {
    path: root.stateHome + "/omarchy/current"
    watchChanges: true
    printErrors: false
    onFileChanged: root.scheduleTransparentForegroundRefresh()
  }

  // --- Hyprland Adaptive Color & Opacity Controller ---
  function requestColorSample(isSettle) {
    if (root.barHidden || root.screensaverActive || root.sessionLocked) return
    if (!activeWindowClass || activeWindowW <= 0 || activeWindowH <= 0) return
    if (isSettle) colorSampleIsSettle = true
    if (colorSamplerProc.running) {
      colorSamplePending = true
    } else {
      sampleColorTimer.restart()
    }
  }

  function recomputeTargetAlpha(allowSample, isSettle) {
    var shouldSample = (allowSample === undefined) ? true : !!allowSample

    if (activeWindowFullscreen) {
      targetBarAlpha = 1.0
      if (shouldSample) requestColorSample(!!isSettle)
      return
    }

    // A floating window (like omacalc) does not cover the top bar;
    // keep the bar transparent!
    if (activeWindowFloating) {
      targetBarAlpha = 0.0
      detectedAppColor = wallpaperColor
      sampleColorTimer.stop()
      colorSamplePending = false
      return
    }

    var cls = (activeWindowClass || "").toLowerCase()
    if (!cls) {
      targetBarAlpha = 0.0
      detectedAppColor = wallpaperColor
      sampleColorTimer.stop()
      colorSamplePending = false
      return
    }

    // Firefox / Zen (matches looknfeel.lua 0.82 active frosted glass opacity)
    if (cls.indexOf("firefox") !== -1 || cls.indexOf("zen") !== -1 || cls.indexOf("librewolf") !== -1) {
      sampleColorTimer.stop()
      colorSamplePending = false
      detectedAppColor = defaultBarColor
      targetBarAlpha = 0.82
      return
    }

    // Chromium / Chrome / Brave (matches looknfeel.lua 0.88 active frosted glass opacity)
    if (cls.indexOf("chrom") !== -1 || cls.indexOf("brave") !== -1) {
      sampleColorTimer.stop()
      colorSamplePending = false
      detectedAppColor = defaultBarColor
      targetBarAlpha = 0.88
      return
    }

    // VS Code (matches looknfeel.lua 0.88 active frosted glass opacity)
    if (cls.indexOf("code") !== -1 || cls.indexOf("com.microsoft.vscode") !== -1) {
      sampleColorTimer.stop()
      colorSamplePending = false
      detectedAppColor = defaultBarColor
      targetBarAlpha = 0.88
      return
    }

    // Obsidian (matches looknfeel.lua 0.78 active frosted glass opacity)
    if (cls.indexOf("obsidian") !== -1) {
      sampleColorTimer.stop()
      colorSamplePending = false
      detectedAppColor = defaultBarColor
      targetBarAlpha = 0.78
      return
    }

    // Terminals, Herdr, and AI Agents (matches looknfeel.lua 0.84 active frosted glass opacity)
    if (
      cls === "alacritty" ||
      cls === "kitty" ||
      cls === "foot" ||
      cls === "ghostty" ||
      cls === "com.mitchellh.ghostty" ||
      cls === "wezterm" ||
      cls === "org.wezfurlong.wezterm" ||
      cls === "org.omarchy.agent" ||
      cls === "org.omarchy.btop" ||
      cls.indexOf("herdr") !== -1 ||
      cls.indexOf("tui.") === 0
    ) {
      sampleColorTimer.stop()
      colorSamplePending = false
      detectedAppColor = defaultBarColor
      targetBarAlpha = 0.89
      return
    }

    // Default for standard opaque applications: use cached color immediately while
    // skipping redundant mid-animation grim captures when a settled color is already
    // cached (the settle pass still re-samples once animations & fadeDim finish).
    targetBarAlpha = 1.0
    var hasCachedColor = !!appColorCache[cls]
    if (hasCachedColor) {
      detectedAppColor = appColorCache[cls]
    } else {
      detectedAppColor = defaultBarColor
    }
    if (shouldSample && (isSettle || !hasCachedColor || activeWindowFullscreen)) {
      requestColorSample(!!isSettle)
    }
  }

  Timer {
    id: sampleColorTimer
    interval: 45
    repeat: false
    onTriggered: {
      if (!activeWindowClass || activeWindowW <= 0 || activeWindowH <= 0) return
      if (colorSamplerProc.running) {
        colorSamplePending = true
      } else {
        colorSamplerProc.running = true
      }
    }
  }

  // Post-animation settle resync: runs after Hyprland's fadeDim (220ms),
  // windowsMove (220ms), and workspace slidevert (260ms) finish so the bar
  // always captures the un-dimmed, final settled window geometry & header color.
  Timer {
    id: settleResyncTimer
    interval: 320
    repeat: false
    onTriggered: {
      root.colorSampleIsSettle = true
      root.scheduleQueryActiveWindow(false)
    }
  }

  Process {
    id: colorSamplerProc
    command: [
      root.home + "/.config/omarchy/plugins/ludde.bar/sample-window-color",
      String(root.activeWindowX),
      String(root.activeWindowY),
      String(root.activeWindowW),
      String(root.activeWindowH),
      String(root.activeMonitorX),
      String(root.activeMonitorY),
      String(root.activeMonitorW),
      String(root.activeMonitorH)
    ]
    onExited: {
      if (root.colorSamplePending) {
        root.colorSamplePending = false
        if (root.activeWindowClass && root.activeWindowW > 0 && root.activeWindowH > 0) {
          sampleColorTimer.restart()
        }
      }
    }
    stdout: SplitParser {
      onRead: function(line) {
        var colStr = String(line || "").trim()
        if (!colStr || colStr === "SKIP") {
          return
        }
        if (colStr === "TRANSPARENT") {
          root.targetBarAlpha = 0.0
          root.detectedAppColor = root.wallpaperColor
          return
        }
        if (colStr === "DEFAULT") {
          root.detectedAppColor = root.defaultBarColor
          return
        }
        if (/^#[0-9A-Fa-f]{6}$/.test(colStr)) {
          var col = Qt.color(colStr)
          // Only apply and cache sampled colors when the active window is opaque
          if (root.targetBarAlpha >= 0.99) {
            root.detectedAppColor = col
            // Only cache settled (un-dimmed, post-animation) colors so transient
            // dim_inactive/slide frames never poison the per-app color cache.
            if (root.colorSampleIsSettle && root.activeWindowClass && !root.activeWindowFullscreen) {
              root.appColorCache[root.activeWindowClass.toLowerCase()] = col
            }
          }
        }
      }
    }
  }

  property bool activeWindowQueryPending: false

  function scheduleQueryActiveWindow(withSettle) {
    if (withSettle !== false) {
      root.colorSampleIsSettle = false
      settleResyncTimer.restart()
    }
    if (activeWindowQueryProc.running) {
      activeWindowQueryPending = true
    } else {
      queryActiveWindowTimer.restart()
    }
  }

  function scheduleResync() {
    root.scheduleQueryActiveWindow(true)
  }

  function handleHyprlandEvent(line) {
    if (line.indexOf("openwindow>>") === 0) {
      var parts = line.substring(12).split(",")
      // format: address,workspace,class,title
      if (parts.length >= 3 && parts[2] === "org.omarchy.screensaver") {
        root.screensaverWindows[parts[0]] = true
        root.screensaverWindowCount++
        root.screensaverActive = true
      }
      root.scheduleQueryActiveWindow()
    } else if (line.indexOf("closewindow>>") === 0) {
      var closeAddr = line.substring(13).trim()
      if (root.screensaverWindows[closeAddr]) {
        delete root.screensaverWindows[closeAddr]
        root.screensaverWindowCount = Math.max(0, root.screensaverWindowCount - 1)
        if (root.screensaverWindowCount === 0 && root.activeWindowClass !== "org.omarchy.screensaver") {
          root.screensaverActive = false
        }
      }
      root.scheduleQueryActiveWindow()
    } else if (line.indexOf("destroyworkspace>>special:screensaver") === 0 || line.indexOf("destroyworkspacev2>>") === 0) {
      if (line.indexOf("screensaver") !== -1) {
        root.screensaverWindows = ({})
        root.screensaverWindowCount = 0
        root.screensaverActive = false
      }
      root.scheduleQueryActiveWindow()
    } else if (line.indexOf("activewindow>>") === 0) {
      var payload = line.substring(14)
      var commaIdx = payload.indexOf(",")
      var winClass = commaIdx !== -1 ? payload.substring(0, commaIdx).trim() : payload.trim()
      var winTitle = commaIdx !== -1 ? payload.substring(commaIdx + 1).trim() : ""
      root.activeWindowClass = winClass
      root.activeWindowTitle = winTitle
      if (winClass === "org.omarchy.screensaver") {
        root.screensaverActive = true
      } else if (winClass !== "" && root.screensaverWindowCount === 0) {
        root.screensaverActive = false
      }
      if (!winClass) {
        root.activeWindowFullscreen = false
        root.activeWindowFloating = false
      }
      // Apply cached/known alpha immediately, but wait for activeWindowQueryProc
      // to supply fresh window coordinates before invoking grim color sampling.
      root.recomputeTargetAlpha(false, false)
      root.scheduleQueryActiveWindow(true)
    } else if (line.indexOf("activewindowv2>>") === 0) {
      var addr = line.substring(16).trim()
      if (!addr || addr === "0x0") {
        root.activeWindowClass = ""
        root.activeWindowTitle = ""
        root.activeWindowFullscreen = false
        root.activeWindowFloating = false
        root.recomputeTargetAlpha(false, false)
      }
      root.scheduleQueryActiveWindow(true)
    } else if (line.indexOf("fullscreen>>") === 0) {
      var fsVal = line.substring(12).trim()
      root.activeWindowFullscreen = (fsVal === "1" || fsVal === "2")
      root.recomputeTargetAlpha(false, false)
      root.scheduleQueryActiveWindow(true)
    } else if (line.indexOf("workspace>>") === 0) {
      var wsName = line.substring(11).trim()
      var parsedWs = parseInt(wsName)
      if (!isNaN(parsedWs) && parsedWs > 0) {
        root.currentWorkspaceId = parsedWs
      }
      root.scheduleQueryActiveWindow(true)
    } else if (line.indexOf("workspacev2>>") === 0) {
      var wsParts = line.substring(13).split(",")
      var wsId = parseInt(wsParts[0])
      if (!isNaN(wsId) && wsId > 0) {
        root.currentWorkspaceId = wsId
      }
      root.scheduleQueryActiveWindow(true)
    } else if (line.indexOf("focusedmon>>") === 0) {
      var fmParts = line.substring(12).split(",")
      if (fmParts.length >= 2) {
        var fmWsId = parseInt(fmParts[1])
        if (!isNaN(fmWsId) && fmWsId > 0) {
          root.currentWorkspaceId = fmWsId
        }
      }
      root.scheduleQueryActiveWindow(true)
    } else if (
      line.indexOf("changefloatingmode>>") === 0 ||
      line.indexOf("movewindow>>") === 0 ||
      line.indexOf("movewindowv2>>") === 0 ||
      line.indexOf("activespecial>>") === 0 ||
      line.indexOf("activespecialv2>>") === 0 ||
      line.indexOf("moveintogroup>>") === 0 ||
      line.indexOf("moveoutofgroup>>") === 0 ||
      line.indexOf("togglegroup>>") === 0 ||
      line.indexOf("pin>>") === 0
    ) {
      root.scheduleQueryActiveWindow(true)
    }
  }

  Timer {
    id: queryActiveWindowTimer
    interval: 35
    repeat: false
    onTriggered: {
      if (!activeWindowQueryProc.running) activeWindowQueryProc.running = true
    }
  }

  Process {
    id: activeWindowQueryProc
    command: ["hyprctl", "activewindow", "-j"]
    onExited: {
      if (root.activeWindowQueryPending) {
        root.activeWindowQueryPending = false
        queryActiveWindowTimer.restart()
      }
    }
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(data) {
        try {
          var obj = JSON.parse(data)
          var mon = Hyprland.focusedMonitor
          var monWsId = (mon && mon.activeWorkspace) ? mon.activeWorkspace.id : -1
          var targetWsId = monWsId > 0 ? monWsId : root.currentWorkspaceId
          if (monWsId > 0) root.currentWorkspaceId = monWsId

          // Hyprland monitor width/height are in physical pixels; convert to logical
          // coordinates (matching hyprctl activewindow at/size and grim -g).
          var monScale = (mon && mon.scale && mon.scale > 0) ? mon.scale : 1.0
          var rawW = (mon && mon.width) ? mon.width : 1920
          var rawH = (mon && mon.height) ? mon.height : 1200
          if (mon && mon.transform && (mon.transform % 2 === 1)) {
            var tmpDim = rawW; rawW = rawH; rawH = tmpDim
          }
          var monWidth = Math.round(rawW / monScale)
          var monHeight = Math.round(rawH / monScale)
          var monX = (mon && mon.x !== undefined) ? mon.x : 0
          var monY = (mon && mon.y !== undefined) ? mon.y : 0

          root.activeMonitorX = monX
          root.activeMonitorY = monY
          root.activeMonitorW = monWidth
          root.activeMonitorH = monHeight

          var hasValidClass = !!(obj && obj.class && String(obj.class).trim().length > 0 && obj.mapped !== false && obj.hidden !== true)
          var isMatchingWorkspace = hasValidClass && (!obj.workspace || targetWsId < 0 || obj.workspace.id === targetWsId || obj.workspace.id < 0)

          // In scrolling layout, check if window is scrolled off-screen horizontally
          var isHorizontallyOnScreen = true
          if (hasValidClass && obj.at && obj.size && obj.at.length > 0 && obj.size.length > 0) {
            var winX = obj.at[0]
            var winW = obj.size[0]
            if ((winX + winW <= monX + 4) || (winX >= monX + monWidth - 4)) {
              isHorizontallyOnScreen = false
            }
          }

          if (hasValidClass && isMatchingWorkspace && isHorizontallyOnScreen) {
            root.activeWindowClass = String(obj.class || "")
            root.activeWindowTitle = String(obj.title || "")
            root.activeWindowFullscreen = !!(obj.fullscreen && obj.fullscreen > 0)
            root.activeWindowFloating = !!obj.floating
            root.activeWindowX = (obj.at && obj.at[0] !== undefined) ? obj.at[0] : 0
            root.activeWindowY = (obj.at && obj.at[1] !== undefined) ? obj.at[1] : 0
            root.activeWindowW = (obj.size && obj.size[0] !== undefined) ? obj.size[0] : 0
            root.activeWindowH = (obj.size && obj.size[1] !== undefined) ? obj.size[1] : 0
            if (root.activeWindowClass === "org.omarchy.screensaver") {
              root.screensaverActive = true
            } else if (root.screensaverWindowCount === 0 && root.activeWindowClass !== "") {
              root.screensaverActive = false
            }
            root.recomputeTargetAlpha(true, root.colorSampleIsSettle)
            // Known frosted-glass / floating windows that are already fully on-screen
            // do not need a second post-animation hyprctl + grim settle pass.
            if (root.targetBarAlpha < 0.99 && (root.activeWindowFloating || (root.activeWindowX >= monX - 2 && root.activeWindowX + root.activeWindowW <= monX + monWidth + 2))) {
              settleResyncTimer.stop()
            }
          } else {
            root.activeWindowClass = ""
            root.activeWindowTitle = ""
            root.activeWindowFullscreen = false
            root.activeWindowFloating = false
            root.activeWindowX = 0
            root.activeWindowY = 0
            root.activeWindowW = 0
            root.activeWindowH = 0
            if (root.screensaverWindowCount === 0) {
              root.screensaverActive = false
            }
            root.recomputeTargetAlpha(false, false)
            if (!hasValidClass || !isMatchingWorkspace) {
              settleResyncTimer.stop()
            }
          }
        } catch (e) {
          // ignore
        }
      }
    }
  }

  Process {
    id: screensaverInitialProbe
    running: true
    command: ["pgrep", "-f", "org.omarchy.screensaver"]
    stdout: SplitParser {
      onRead: function(line) {
        if (String(line || "").trim() !== "") {
          root.screensaverActive = true
        }
      }
    }
  }

  Timer {
    id: hyprSocketReconnectTimer
    interval: 1000
    repeat: false
    onTriggered: {
      if (!hyprSocketProc.running) hyprSocketProc.running = true
    }
  }

  Process {
    id: hyprSocketProc
    command: [root.home + "/.config/omarchy/plugins/ludde.bar/hypr-events"]
    running: true
    onRunningChanged: {
      if (!running) hyprSocketReconnectTimer.restart()
    }
    stdout: SplitParser {
      onRead: function(line) {
        root.handleHyprlandEvent(String(line || "").trim())
      }
    }
  }

  Connections {
    target: Hyprland
    function onFocusedWorkspaceChanged() {
      if (!hyprSocketProc.running) root.scheduleQueryActiveWindow()
    }
    function onActiveToplevelChanged() {
      if (!hyprSocketProc.running) root.scheduleQueryActiveWindow()
    }
  }


  function runProcess(process) {
    if (!process.running)
      process.running = true
  }

  function showTooltip(target, text) {
    clearTooltip()

    if (!targetTooltipHovered(target) || !text) {
      tooltipRequest += 1
      return
    }

    var request = tooltipRequest + 1
    tooltipRequest = request
    pendingTooltipTarget = target
    pendingTooltipText = text

    Qt.callLater(function() {
      if (request !== tooltipRequest) return
      if (!targetTooltipHovered(pendingTooltipTarget)) {
        clearTooltip()
        return
      }
      tooltipTarget = pendingTooltipTarget
      tooltipText = pendingTooltipText
      pendingTooltipTarget = null
      pendingTooltipText = ""
      tooltipTimer.restart()
    })
  }

  function hideTooltip(target) {
    if (tooltipTarget !== target && pendingTooltipTarget !== target) return

    tooltipRequest += 1
    clearTooltip()
  }

  Timer {
    id: tooltipTimer
    interval: 400
    onTriggered: {
      if (root.targetTooltipHovered(root.tooltipTarget)) root.tooltipShown = true
      else root.clearTooltip()
    }
  }

  Timer {
    interval: 100
    running: root.tooltipShown
    repeat: true
    onTriggered: if (!root.targetTooltipHovered(root.tooltipTarget)) root.hideTooltip(root.tooltipTarget)
  }

  // Presence of the `bar-off` flag = bar hidden. Watching the parent toggles
  // directory because FileView can't observe a file that doesn't exist yet,
  // and the flag is created/removed by `omarchy-toggle-bar`.
  Process {
    id: barHiddenProbe
    running: true
    command: ["test", "-f", root.home + "/.local/state/omarchy/toggles/bar-off"]
    onExited: function(exitCode) { root.barHidden = (exitCode === 0) }
  }
  FileView {
    path: root.home + "/.local/state/omarchy/toggles"
    watchChanges: true
    printErrors: false
    onFileChanged: barHiddenProbe.running = true
  }

  // The directory watch can permanently stop delivering events after flag
  // changes land in quick succession, stranding the bar off screen until the
  // shell restarts. `omarchy-toggle-bar` nudges this after flipping the flag
  // so the probe re-reads it even when the watch has gone quiet.
  ShellIpc {
    target: "omarchy.bar"

    // Start rather than restart: a probe already in flight was launched by the
    // directory watch after the flag flipped, so its answer is current, and
    // killing it here can swallow the result entirely.
    function syncHidden(): void {
      barHiddenProbe.running = true
    }

    function resync(): void {
      root.scheduleResync()
    }

    function debugState(): string {
      var mon = Hyprland.focusedMonitor
      return JSON.stringify({
        cls: root.activeWindowClass,
        title: root.activeWindowTitle,
        alpha: root.targetBarAlpha,
        detected: String(root.detectedAppColor),
        bg: String(root.background),
        pillBg: String(root.pillBackground),
        defaultBar: String(root.defaultBarColor),
        transparent: root.transparent,
        winRect: [root.activeWindowX, root.activeWindowY, root.activeWindowW, root.activeWindowH],
        monRect: [root.activeMonitorX, root.activeMonitorY, root.activeMonitorW, root.activeMonitorH],
        monRaw: mon ? { w: mon.width, h: mon.height, scale: mon.scale, x: mon.x, y: mon.y, ws: mon.activeWorkspace ? mon.activeWorkspace.id : null } : null,
        wsId: root.currentWorkspaceId,
        floating: root.activeWindowFloating,
        fs: root.activeWindowFullscreen,
        barHoverCount: root.barHoverCount,
        centerSectionRevealHeld: root.centerSectionRevealHeld,
        centerHoverRevealSuppressed: root.centerHoverRevealSuppressed,
        indicators: (function() {
          var items = root.moduleWidgets("ludde.indicators")
          return items.map(function(it) {
            return {
              barHoverReveal: it.barHoverReveal,
              revealInactive: it.revealInactiveIndicators,
              iw: it.implicitWidth,
              w: it.width,
              vis: it.visible,
              hasBar: !!it.bar,
              barRevealed: it.bar ? it.bar.centerSectionRevealHeld : null,
              hasShellRoot: !!it.shellRoot,
              activeIds: it.activeIndicatorIds
            }
          })
        })()
      })
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarPanel {
        required property var modelData

        screen: modelData
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      DragGhostPanel {
        required property var modelData

        screen: modelData
        ghostScreen: modelData
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarMoveGhostPanel {
        required property var modelData

        screen: modelData
        ghostScreen: modelData
      }
    }
  }

  component BarPanel: PanelWindow {
    id: barWindow

    // Hiding parks the bar just past its screen edge instead of unmapping it.
    // Unmapping frees the layer surface and the whole scene graph, so every
    // reveal has to rebuild them — new surface, re-shaped glyphs, re-uploaded
    // textures — which measures ~150ms against ~20ms to tear down. Parking
    // keeps the surface alive, so showing is only a margin change.
    //
    // A top bar that can't tell its notch floor yet waits for Hyprland's mode
    // before it maps (see BarModel.cutoutPending), so it maps at its floor
    // instead of growing once the windows are laid out. The wait ends once, for
    // good: when the mode settles it, or after two seconds without one.
    readonly property bool shouldHideBar: root.barHidden || root.screensaverActive

    visible: (cutoutWaitOver || !cutoutPending) && !root.screensaverActive
    exclusionMode: shouldHideBar ? ExclusionMode.Ignore : ExclusionMode.Auto

    // Parked by its full thickness, which a notch floor may make more than
    // barSize, so no strip of it stays on screen.
    margins {
      top: shouldHideBar && root.position === "top" ? -barWindow.thickness : 0
      bottom: shouldHideBar && root.position === "bottom" ? -barWindow.thickness : 0
      left: shouldHideBar && root.position === "left" ? -barWindow.thickness : 0
      right: shouldHideBar && root.position === "right" ? -barWindow.thickness : 0
    }

    anchors {
      top: root.position === "top" || root.vertical
      bottom: root.position === "bottom" || root.vertical
      left: root.position === "left" || !root.vertical
      right: root.position === "right" || !root.vertical
    }

    readonly property var panelMode: root.panelModeFor(screen)

    readonly property bool centerBesideRight: BarModel.centerBesideRight(root.displayCutouts, root.position, screen.name, screen.width, screen.height, screen.devicePixelRatio, panelMode)

    readonly property bool cutoutPending: BarModel.cutoutPending(root.displayCutouts, root.position, screen.name, screen.width, screen.height, screen.devicePixelRatio, panelMode)
    property bool cutoutWaitOver: false
    onCutoutPendingChanged: if (!cutoutPending) cutoutWaitOver = true
    Component.onCompleted: if (!cutoutPending) cutoutWaitOver = true

    Timer {
      interval: 2000
      running: barWindow.cutoutPending && !barWindow.cutoutWaitOver
      onTriggered: barWindow.cutoutWaitOver = true
    }

    // The same thickness the bar publishes for its screen (screenBarSizes).
    readonly property int thickness: root.thicknessFor(screen)

    implicitWidth: root.vertical ? thickness : 0
    implicitHeight: root.vertical ? 0 : thickness
    color: root.background
    surfaceFormat.opaque: false
    WlrLayershell.namespace: "omarchy-bar"
    WlrLayershell.layer: WlrLayer.Top

    Loader {
      anchors.fill: parent
      opacity: root.screensaverActive ? 0.0 : 1.0
      sourceComponent: root.vertical ? verticalBar : horizontalBar

      // A child of the loader, not a sibling of the sections: an ancestor stays
      // hovered while the pointer is over a widget, where a sibling would lose
      // hover to the section the pointer entered.
      HoverHandler {
        onHoveredChanged: root.setBarHovered(hovered)
        // Unplugging a monitor destroys its bar without a leave event, which
        // would strand this surface's tally and hold the peek open for good.
        Component.onDestruction: if (hovered) root.setBarHovered(false)
      }
    }

    PopupWindow {
      id: tooltipWindow

      visible: root.tooltipShown && root.tooltipTarget !== null && root.tooltipText !== "" && root.targetBelongsToWindow(root.tooltipTarget, barWindow)
      color: "transparent"
      implicitWidth: Math.ceil(tooltipBubble.implicitWidth)
      implicitHeight: Math.ceil(tooltipBubble.implicitHeight)

      anchor {
        id: tooltipAnchor
        window: barWindow
        adjustment: PopupAdjustment.Slide
        edges: Edges.Top | Edges.Left
        gravity: Edges.Bottom | Edges.Right
        rect.width: 1
        rect.height: 1

        onAnchoring: {
          var target = root.tooltipTarget
          if (!root.targetBelongsToWindow(target, barWindow)) return

          var popupWidth = tooltipWindow.implicitWidth
          var popupHeight = tooltipWindow.implicitHeight
          var localX = target.width / 2 - popupWidth / 2
          var localY = target.height + 6

          if (root.position === "bottom") {
            localY = -popupHeight - 6
          } else if (root.position === "left") {
            localX = target.width + 6
            localY = target.height / 2 - popupHeight / 2
          } else if (root.position === "right") {
            localX = -popupWidth - 6
            localY = target.height / 2 - popupHeight / 2
          }

          var point = barWindow.contentItem.mapFromItem(target, localX, localY)
          tooltipAnchor.rect.x = Math.round(point.x)
          tooltipAnchor.rect.y = Math.round(point.y)
        }
      }

      BorderSurface {
        id: tooltipBubble
        implicitWidth: tooltipLabel.implicitWidth + 20
        implicitHeight: tooltipLabel.implicitHeight + 14
        color: Commons.Color.tooltip.background
        borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
        radius: Style.cornerRadius

        Text {
          id: tooltipLabel
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: root.tooltipText
          color: Commons.Color.tooltip.text
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter

          layer.enabled: true
          layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0, 0, 0, 0.95)
            shadowBlur: 0.15
            shadowVerticalOffset: 1
            shadowHorizontalOffset: 0
          }
        }
      }
    }

    Component {
      id: horizontalBar

      Item {
        anchors.fill: parent

        WidgetPool { id: horizontalPool }

        CenterModules {
          anchors.fill: parent
          window: barWindow
          pool: horizontalPool
          drawn: !barWindow.centerBesideRight
        }

        LeftModules {
          window: barWindow
          pool: horizontalPool
          anchors.left: parent.left
          anchors.leftMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
        }

        RightModules {
          window: barWindow
          pool: horizontalPool
          id: rightModules
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
        }

        // Where a display notch covers the middle of the bar, the center
        // sections run on just left of the right one. They keep their regions,
        // so settings pushes, drag and drop, and panel routing still address
        // them. The gap lets a drop at the seam land in the section the pointer
        // is nearer to.
        CenterSections {
          window: barWindow
          pool: horizontalPool
          active: barWindow.centerBesideRight
          besideRight: true
          anchors.right: rightModules.left
          anchors.rightMargin: Style.space(4)
          anchors.top: parent.top
          anchors.bottom: parent.bottom
        }
      }
    }

    Component {
      id: verticalBar

      Item {
        anchors.fill: parent

        WidgetPool { id: verticalPool }

        CenterModules {
          anchors.fill: parent
          window: barWindow
          pool: verticalPool
        }

        LeftModules {
          window: barWindow
          pool: verticalPool
          anchors.top: parent.top
          anchors.topMargin: Style.space(8)
          anchors.horizontalCenter: parent.horizontalCenter
        }

        RightModules {
          window: barWindow
          pool: verticalPool
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(8)
          anchors.horizontalCenter: parent.horizontalCenter
        }
      }
    }
  }

  Component { id: emptyModuleComponent; Item { implicitWidth: 0; implicitHeight: 0; visible: false } }

  component DragGhostPanel: PanelWindow {
    id: ghostWindow

    required property var ghostScreen
    readonly property bool screenMatches: root.barDragScreen === ghostScreen ||
      (root.barDragScreen && ghostScreen && root.barDragScreen.name && ghostScreen.name && root.barDragScreen.name === ghostScreen.name)
    readonly property bool active: root.barDragSource && root.barDragScreen && screenMatches
    readonly property var sourceItem: root.barDragSource ? root.barDragSource.activeItem : null

    visible: active && sourceItem !== null
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-bar-drag-ghost"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    // Visual-only drag feedback. Keep the input region empty so the ghost can
    // sit under the cursor without stealing the MouseArea's active pointer grab.
    mask: Region {}

    // The widget at its size in the bar, outlined like the room it leaves
    // and the room it would land in (DragSpacer).
    Item {
      visible: ghostWindow.visible
      x: Math.round(root.barDragScreenX - root.barDragOffsetX)
      y: Math.round(root.barDragScreenY - root.barDragOffsetY)
      width: root.barDragGhostWidth
      height: root.barDragGhostHeight

      RoomOutline { opacity: root.transparent ? 0.45 : 0.94 }

      Image {
        anchors.fill: parent
        source: root.barDragImageUrl
        fillMode: Image.Stretch
        smooth: true
        opacity: 0.84
      }
    }
  }

  component BarMoveGhostPanel: PanelWindow {
    id: moveGhostWindow

    required property var ghostScreen
    readonly property bool screenMatches: root.barMoveScreen === ghostScreen ||
      (root.barMoveScreen && ghostScreen && root.barMoveScreen.name && ghostScreen.name && root.barMoveScreen.name === ghostScreen.name)
    visible: root.barMoveActive && screenMatches
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-bar-move-ghost"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    // Visual-only preview of the candidate edge. Keep the input region empty
    // so the overlay never steals the gesture area's active pointer grab.
    mask: Region {}

    // One fixed-geometry slab per edge, crossfaded on candidate changes.
    // Resizing a single slab between edges repaints mid-transition and
    // flickers; fading between static ones does not.
    Repeater {
      model: ["top", "bottom", "left", "right"]

      BorderSurface {
        id: edgeSlab

        required property string modelData
        readonly property bool edgeVertical: modelData === "left" || modelData === "right"
        readonly property int edgeSize: edgeVertical ? Style.bar.sizeVertical : Style.bar.sizeHorizontal

        x: modelData === "right" ? parent.width - edgeSize : 0
        y: modelData === "bottom" ? parent.height - edgeSize : 0
        width: edgeVertical ? edgeSize : parent.width
        height: edgeVertical ? parent.height : edgeSize
        color: root.transparent ? "transparent" : root.background
        borderSpec: Border.flat(root.barForeground, 1)
        visible: opacity > 0
        opacity: root.barMoveCandidate === modelData ? (root.transparent ? 0.45 : 0.7) : 0

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
        }
      }
    }
  }



  // The gesture area under the whole bar, with the center sections drawn over
  // it in the middle of it.
  component CenterModules: Item {
    id: centerRoot

    property var window: null
    property var pool: null
    // False where a display notch has moved the center sections beside the
    // right one.
    property bool drawn: true

    CenterGestureArea { anchors.fill: parent }

    CenterSections {
      anchors.fill: parent
      window: centerRoot.window
      pool: centerRoot.pool
      active: centerRoot.drawn
    }
  }

  // The center box and the two sections hanging off its edges. In the middle
  // of the bar the box is centered, and centerBegin and centerEnd grow away
  // from it. Beside the right section the three run on as one, growing toward
  // the start of the bar. Placed by hand rather than by a Row or Column, which
  // cannot center one child and hang the others off it.
  component CenterSections: Item {
    id: sections

    property var window: null
    property var pool: null
    // Only one set of center sections per bar surface is active; the other
    // shows nothing.
    property bool active: true
    property bool besideRight: false

    readonly property bool hasContent: sections.active && ((root.vertical ? (beginList.height + centerBox.height + endList.height) : (beginList.width + centerBox.width + endList.width)) > 0)
    readonly property int pillPadding: Style.space(8)
    readonly property real pillHeight: root.barSize

    readonly property real contentX: root.vertical ? Math.round((sections.width - pillHeight) / 2) : (centerBox.x - beginList.width)
    readonly property real contentY: root.vertical ? (centerBox.y - beginList.height) : Math.round((sections.height - pillHeight) / 2)
    readonly property real contentSpan: root.vertical ? (beginList.height + centerBox.height + endList.height) : (beginList.width + centerBox.width + endList.width)

    implicitWidth: root.vertical ? root.barSize : (hasContent ? (contentSpan + pillPadding * 2) : 0)
    implicitHeight: root.vertical ? (hasContent ? (contentSpan + pillPadding * 2) : 0) : root.barSize

    // Pill background surface matching the bar's color (subtly brighter), with analytical shadow
    RectangularShadow {
      anchors.fill: centerPillSurface
      offset.x: 0
      offset.y: 2
      radius: centerPillSurface.radius
      blur: 10
      color: Qt.rgba(0, 0, 0, 0.55)
      z: -2
      visible: centerPillSurface.visible
    }

    Rectangle {
      id: centerPillSurface
      x: root.vertical ? sections.contentX : Math.round(sections.contentX - sections.pillPadding)
      y: root.vertical ? Math.round(sections.contentY - sections.pillPadding) : sections.contentY
      width: root.vertical ? sections.pillHeight : Math.round(sections.contentSpan + sections.pillPadding * 2)
      height: root.vertical ? Math.round(sections.contentSpan + sections.pillPadding * 2) : sections.pillHeight
      radius: root.vertical ? Math.round(width / 2) : Math.round(height / 2)
      color: root.pillBackground
      border.width: 0
      z: -1
      visible: sections.hasContent
    }

    ModuleList {
      id: beginList
      keys: sections.active ? root.layoutWidgets.sections.centerBegin : []
      window: sections.active ? sections.window : null
      pool: sections.pool
      region: "centerBegin"
      fixedEdge: "end"
      x: root.vertical ? Math.round((sections.width - width) / 2) : centerBox.x - width
      y: root.vertical ? centerBox.y - height : Math.round((sections.height - height) / 2)
    }

    ModuleList {
      id: endList
      keys: sections.active ? root.layoutWidgets.sections.centerEnd : []
      window: sections.active ? sections.window : null
      pool: sections.pool
      region: "centerEnd"
      fixedEdge: sections.besideRight ? "end" : "start"
      x: root.vertical ? Math.round((sections.width - width) / 2) : centerBox.x + centerBox.width
      y: root.vertical ? centerBox.y + centerBox.height : Math.round((sections.height - height) / 2)
    }

    CenterBox {
      id: centerBox
      window: sections.window
      pool: sections.pool
      active: sections.active
      fixedEdge: sections.besideRight ? "end" : "center"
      crossSize: root.vertical ? sections.width : sections.height
      x: root.vertical ? 0 : (sections.besideRight ? (beginList.width + sections.pillPadding) : Math.round((sections.width - width) / 2))
      y: root.vertical ? Math.round((sections.height - height) / 2) : 0
    }
  }

  // The middle of the bar: the center section's widgets, centered as one
  // group. Empty, it takes no room and the sections beside it meet in the
  // middle of the bar. During a drag on its bar it is outlined like the
  // widgets, around what it holds, a spacer for the dragged widget included,
  // and empty it shows as a line across the bar. A drop lands in it anywhere
  // within the bar's thickness of its middle (BarModel.centerDropZone).
  component CenterBox: Item {
    id: box

    property var window: null
    property var pool: null
    property bool active: true
    property string fixedEdge: "center"
    // The bar's thickness: the least length along the bar a drop into the
    // box reaches.
    property real crossSize: 0
    readonly property bool dragHere: active && !!root.barDragSource && root.sameWindow(root.barDragWindow, window)
    readonly property bool dropInto: dragHere && root.barDragRegion === "center"
    readonly property real extent: root.vertical ? boxList.height : boxList.width

    width: root.vertical ? crossSize : extent
    height: root.vertical ? extent : crossSize

    Component.onCompleted: root.registerCenterBox(box)
    Component.onDestruction: root.unregisterCenterBox(box)

    ModuleList {
      id: boxList
      keys: box.active ? root.layoutWidgets.sections.center : []
      window: box.active ? box.window : null
      pool: box.pool
      region: "center"
      fixedEdge: box.fixedEdge
      firstEdge: box.fixedEdge === "center" ? "end" : ""
      lastEdge: box.fixedEdge === "center" ? "start" : ""
      x: Math.round((box.width - width) / 2)
      y: Math.round((box.height - height) / 2)
    }

    DropOutline {
      visible: box.dragHere
      length: box.extent
      dropInto: box.dropInto
      x: root.vertical ? Math.round((box.width - across) / 2) : 0
      y: root.vertical ? 0 : Math.round((box.height - across) / 2)
    }
  }

  // The outline of a dragged widget's room, inset from its edges: on the
  // ghost, on the room it leaves, and on the room it would land in.
  component RoomOutline: BorderSurface {
    anchors.fill: parent
    anchors.margins: Style.space(1)
    color: root.transparent ? "transparent" : root.background
    borderSpec: Border.flat(root.barForeground, 1)
    radius: Math.min(Style.cornerRadius, Math.min(width, height) / 2)
    opacity: root.transparent ? 0.22 : 0.32
  }

  // The outline of a section a drop can go into, the center box or the tray
  // section, during a drag: as wide across the bar as the dragged widget's
  // outline, and `length` along it, or a line where that is nothing.
  component DropOutline: BorderSurface {
    property real length: 0
    property bool dropInto: false
    readonly property real across: Math.max(1, (root.vertical ? root.barDragGhostWidth : root.barDragGhostHeight) - Style.space(1) * 2)

    width: root.vertical ? across : Math.max(1, length)
    height: root.vertical ? Math.max(1, length) : across
    color: "transparent"
    borderSpec: Border.flat(dropInto ? Commons.Color.accent : root.barForeground, 1)
    radius: Math.min(Style.cornerRadius, Math.min(width, height) / 2)
    opacity: dropInto ? 1 : 0.5
  }

  // A section's share of the room a drag has opened at one place, with a
  // faint copy of the dragged widget in it. It lives in the section's model
  // only while the room covers its place, and its length follows the room.
  component DragSpacer: Item {
    id: spacer

    required property var modelData
    property string region: ""
    property var window: null
    readonly property int place: modelData.place
    readonly property var dragged: root.barDragSource
    // How much of the room is open here, along the bar.
    readonly property real length: dragged ? (root.barDragLengths[region + ":" + place] || 0) : 0

    clip: true
    implicitWidth: root.vertical ? (dragged ? dragged.widgetWidth : 0) : length
    implicitHeight: root.vertical ? length : (dragged ? dragged.widgetHeight : 0)

    onImplicitWidthChanged: if (parent && typeof parent.relayout === "function") parent.relayout()
    onImplicitHeightChanged: if (parent && typeof parent.relayout === "function") parent.relayout()

    Component.onCompleted: root.registerDragSpacer(spacer)
    Component.onDestruction: root.unregisterDragSpacer(spacer)

    RoomOutline {}

    Image {
      anchors.centerIn: parent
      width: spacer.dragged ? spacer.dragged.widgetWidth : 0
      height: spacer.dragged ? spacer.dragged.widgetHeight : 0
      source: root.barDragImageUrl
      fillMode: Image.Stretch
      smooth: true
      opacity: 0.22
    }
  }

  component CenterGestureArea: MouseArea {
    id: gestureArea

    property bool dragging: false
    property bool suppressClick: false
    property real pressedX: 0
    property real pressedY: 0
    readonly property real dragThreshold: Style.space(4)

    acceptedButtons: Qt.LeftButton
    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
    pressAndHoldInterval: 200

    function startDrag(x, y) {
      if (dragging) return
      dragging = true
      root.beginBarMove(root.targetWindow(gestureArea))
      var scenePoint = gestureArea.mapToItem(null, x, y)
      root.updateBarMove(root.windowScreenPoint(scenePoint, root.barMoveWindow))
    }

    onPressed: function(mouse) {
      dragging = false
      suppressClick = false
      pressedX = mouse.x
      pressedY = mouse.y
    }

    onPressAndHold: function(mouse) {
      // A widget above us propagates its composed press-and-hold down here without
      // ever handing over the grab, so we'd get no release or cancel to end the move.
      if (!gestureArea.pressed) return
      startDrag(mouse.x, mouse.y)
    }

    onPositionChanged: function(mouse) {
      if (!(mouse.buttons & Qt.LeftButton)) return

      if (!dragging) {
        var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
        if (distance < dragThreshold) return
        startDrag(mouse.x, mouse.y)
        return
      }

      var scenePoint = gestureArea.mapToItem(null, mouse.x, mouse.y)
      root.updateBarMove(root.windowScreenPoint(scenePoint, root.barMoveWindow))
    }

    onReleased: function(mouse) {
      if (!dragging) return
      dragging = false
      suppressClick = true
      root.finishBarMove()
      mouse.accepted = true
    }

    onCanceled: {
      dragging = false
      suppressClick = false
      root.clearBarMove()
    }

    onClicked: function(mouse) {
      if (suppressClick) {
        suppressClick = false
        mouse.accepted = true
      }
    }

    onDoubleClicked: function(mouse) {
      if (suppressClick) {
        suppressClick = false
        return
      }
      mouse.accepted = true
    }
  }

  // Positioned synchronously rather than via GridLayout, whose deferred
  // updatePolish() lags one frame behind implicitWidth/anchors.right and
  // visibly shifts sibling icons whenever a tray or drawer animates.
  component ModuleList: Item {
    id: moduleListRoot

    // The widgets the list shows, by their keys (root.layoutWidgets).
    property var keys: []
    property string region: ""
    // The edge of each module that stays put when the module grows: the side
    // this list is anchored by. The centered box grows both ways.
    property string fixedEdge: "center"
    // The edges the first and last of several modules grow from instead, if
    // not the list's own: the centered box's outer modules grow away from the
    // middle of the bar, as centerBegin's and centerEnd's do
    // (BarModel.slotEdge).
    property string firstEdge: ""
    property string lastEdge: ""
    // The bar surface the list is drawn on, where a drag opens room in it.
    // Null for a list that isn't drawn.
    property var window: null
    // The bar surface's widgets, which the list's slots show (WidgetPool).
    property var pool: null
    // Kept between updates, so a row stays the same object for as long as it
    // is shown (BarModel.sectionRows).
    property var rowMemo: ({})
    readonly property var listRows: BarModel.sectionRows(keys, root.sectionSpacers(region, window), rowMemo)
    property bool _layingOut: false

    visible: listRows.length > 0

    function relayout() {
      if (_layingOut) return
      _layingOut = true
      try {
        var n = rowRepeater.count
        var total = 0
        var maxCross = 0
        for (var i = 0; i < n; i++) {
          var child = rowRepeater.itemAt(i)
          if (!child) continue
          var len = root.vertical ? (child.implicitHeight || 0) : (child.implicitWidth || 0)
          var cross = root.vertical ? (child.implicitWidth || 0) : (child.implicitHeight || 0)
          if (root.vertical) {
            child.x = 0
            child.y = total
            child.width = cross
            child.height = len
          } else {
            child.x = total
            child.y = 0
            child.width = len
            child.height = cross
          }
          total += len
          if (cross > maxCross) maxCross = cross
        }
        if (root.vertical) {
          moduleListRoot.implicitWidth = maxCross
          moduleListRoot.implicitHeight = total
        } else {
          moduleListRoot.implicitWidth = total
          moduleListRoot.implicitHeight = maxCross
        }
        moduleListRoot.width = moduleListRoot.implicitWidth
        moduleListRoot.height = moduleListRoot.implicitHeight
      } finally {
        _layingOut = false
      }
    }

    Component.onCompleted: relayout()
    onVisibleChanged: relayout()
    Connections {
      target: root
      function onVerticalChanged() { moduleListRoot.relayout() }
    }

    Repeater {
      id: rowRepeater
      // Keyed rows, so a config change or a drag only adds, moves and removes
      // the slots and spacers that changed. A list makes no slots while it is
      // hidden, where they would hold their widgets out of sight, or before it
      // has the pool its slots take their widgets from, as the tray's drawer
      // section until its slot hands it one.
      model: ScriptModel {
        objectProp: "key"
        values: moduleListRoot.visible && moduleListRoot.pool ? moduleListRoot.listRows : []
      }

      onItemAdded: moduleListRoot.relayout()
      onItemRemoved: moduleListRoot.relayout()
      onCountChanged: moduleListRoot.relayout()

      delegate: DelegateChooser {
        role: "kind"

        DelegateChoice {
          roleValue: "spacer"

          DragSpacer {
            region: moduleListRoot.region
            window: moduleListRoot.window
          }
        }

        DelegateChoice {
          ModuleSlot {
            required property var modelData
            widgetKey: modelData.key
            region: moduleListRoot.region
            fixedEdge: BarModel.slotEdge(moduleListRoot.keys.length, moduleListRoot.keys.indexOf(modelData.key), moduleListRoot.fixedEdge, moduleListRoot.firstEdge, moduleListRoot.lastEdge)
            pool: moduleListRoot.pool
            window: moduleListRoot.window
          }
        }
      }
    }
  }

  // The tray section's list, which the tray's slot draws inside the tray's
  // drawer and hands its bar surface's pool and window.
  Component {
    id: traySectionComponent

    ModuleList {
      keys: root.layoutWidgets.sections.tray
      region: "tray"
    }
  }

  component PillModuleContainer: Item {
    id: pillRoot

    property var window: null
    property var pool: null
    property var keys: []
    property string region: ""
    property string fixedEdge: "start"

    readonly property int pillPad: Style.space(8)
    readonly property bool hasContent: moduleList.listRows.length > 0
    readonly property real listWidth: moduleList.width > 0 ? moduleList.width : moduleList.implicitWidth
    readonly property real listHeight: moduleList.height > 0 ? moduleList.height : moduleList.implicitHeight
    visible: hasContent

    implicitWidth: hasContent ? (root.vertical ? root.barSize : (Math.round(listWidth) + pillPad * 2)) : 0
    implicitHeight: hasContent ? (root.vertical ? (Math.round(listHeight) + pillPad * 2) : root.barSize) : 0

    width: implicitWidth
    height: implicitHeight

    // Pill background surface matching the bar's color (subtly brighter), with analytical shadow
    // (RectangularShadow avoids MultiEffect FBO reallocations and odd/even UV shifts during resize).
    RectangularShadow {
      anchors.fill: pillSurface
      offset.x: 0
      offset.y: 2
      radius: pillSurface.radius
      blur: 10
      color: Qt.rgba(0, 0, 0, 0.55)
      z: -1
    }

    Rectangle {
      id: pillSurface
      anchors.fill: parent
      radius: root.vertical ? Math.round(width / 2) : Math.round(height / 2)
      color: root.pillBackground
      border.width: 0
      z: 0
    }

    // Anchor the layout to its fixedEdge (left for LeftModules, right for RightModules)
    // instead of centerIn: parent. Centering shifts every widget during tray/drawer
    // animations while moduleList.width catches up to implicitWidth, causing the pill
    // and tray hover boundary to vibrate.
    ModuleList {
      id: moduleList
      window: pillRoot.window
      pool: pillRoot.pool
      keys: pillRoot.keys
      region: pillRoot.region
      fixedEdge: pillRoot.fixedEdge
      anchors.left: !root.vertical && pillRoot.fixedEdge !== "end" ? parent.left : undefined
      anchors.leftMargin: !root.vertical && pillRoot.fixedEdge !== "end" ? pillRoot.pillPad : 0
      anchors.right: !root.vertical && pillRoot.fixedEdge === "end" ? parent.right : undefined
      anchors.rightMargin: !root.vertical && pillRoot.fixedEdge === "end" ? pillRoot.pillPad : 0
      anchors.top: root.vertical && pillRoot.fixedEdge !== "end" ? parent.top : undefined
      anchors.topMargin: root.vertical && pillRoot.fixedEdge !== "end" ? pillRoot.pillPad : 0
      anchors.bottom: root.vertical && pillRoot.fixedEdge === "end" ? parent.bottom : undefined
      anchors.bottomMargin: root.vertical && pillRoot.fixedEdge === "end" ? pillRoot.pillPad : 0
      anchors.verticalCenter: !root.vertical ? parent.verticalCenter : undefined
      anchors.horizontalCenter: root.vertical ? parent.horizontalCenter : undefined
      z: 1
    }
  }

  component LeftModules: PillModuleContainer {
    keys: root.layoutWidgets.sections.left
    region: "left"
    fixedEdge: "start"
  }

  component RightModules: PillModuleContainer {
    keys: root.layoutWidgets.sections.right
    region: "right"
    fixedEdge: "end"
  }

  // A bar surface's widgets: one for each entry in the layout, under the key
  // it keeps wherever it moves (root.layoutWidgets), and lent to the slot
  // that shows it in whichever section that is. A widget moved to another
  // section goes from the slot it leaves to the one made for it there,
  // rather than being built again. Between the two, as one section's list
  // lets go of it and the other's takes it up, it waits here, out of sight
  // and out of the pointer's way. It goes when its entry leaves the layout,
  // and with its bar surface.
  component WidgetPool: Item {
    id: widgetPool

    // Key -> its WidgetHost, and the ModuleSlot showing it.
    property var hosts: ({})
    property var slots: ({})

    width: 0
    height: 0
    clip: true

    // A slot for a key takes its widget, from the pool or from the slot that
    // had it, whichever of the two lists changes first.
    function claim(slot) {
      var key = slot.widgetKey
      var last = slots[key]
      if (last && last !== slot) last.host = null
      slots[key] = slot
      var host = hosts[key] || null
      slot.host = host
      if (host) host.owner = slot
    }

    function release(slot) {
      var key = slot.widgetKey
      if (slots[key] !== slot) return
      delete slots[key]
      slot.host = null
      if (hosts[key]) hosts[key].owner = null
    }

    function addHost(host) {
      hosts[host.key] = host
      var slot = slots[host.key] || null
      host.owner = slot
      if (slot) slot.host = host
    }

    function removeHost(host) {
      if (hosts[host.key] !== host) return
      delete hosts[host.key]
      var slot = slots[host.key]
      if (slot) slot.host = null
    }

    // Keys alone, in a fixed order: a widget's row never moves or changes,
    // and is added and removed with its entry.
    Instantiator {
      model: ScriptModel { values: root.layoutWidgets.keys }
      delegate: WidgetHost { pool: widgetPool }
    }
  }

  // One widget on a bar surface, loaded from its entry, and drawn in the slot
  // that holds it (WidgetPool). It hands the widget its settings, the bar,
  // and the edge its slot's section grows from.
  component WidgetHost: Item {
    id: host

    required property string modelData
    property var pool: null
    readonly property string key: modelData
    readonly property var entry: root.layoutWidgets.entries[key] || null
    // The slot showing it, set by the pool; null while it waits there.
    property var owner: null
    // Whether a slot has held it yet. The widget is loaded only then, so it
    // knows the edge its section grows from before it has a bar.
    property bool placed: false
    readonly property bool dragSource: !!owner && owner.dragSource
    // The edge it grows from, as the slot that last held it says.
    property string fixedEdge: "center"
    readonly property string moduleName: root.entryId(entry)
    readonly property var moduleSettings: root.entrySettings(entry)
    readonly property string customType: root.customModuleType(entry)
    readonly property var registryMetadata: root.barWidgetRegistry.metadataFor(root.canonicalWidgetId(moduleName))
    readonly property bool firstParty: registryMetadata && registryMetadata.firstParty === true
    readonly property string pluginApiId: registered ? root.canonicalWidgetId(moduleName) : "bar-entry:" + moduleName
    // Re-evaluate when the registry mutates (Component reference changes,
    // plugin enabled/disabled, etc.). Reading the `widgets` property creates
    // the binding dependency — the wrapped function call alone wouldn't.
    readonly property var registryComponent: {
      var w = root.barWidgetRegistry.widgets
      if (customType) return null
      var registryName = root.canonicalWidgetId(moduleName)
      return w[registryName] ? w[registryName].component : null
    }
    readonly property bool qmlCustom: customType === "qml"
    readonly property bool commandCustom: customType === "command"
    readonly property bool registered: registryComponent !== null
    readonly property var activeItem: {
      if (registered) return registryLoader.item
      if (qmlCustom) return qmlLoader.item
      return componentLoader.item
    }
    readonly property real widgetWidth: activeItem && activeItem.visible ? (root.vertical ? root.barSize : activeItem.implicitWidth) : 0
    readonly property real widgetHeight: activeItem && activeItem.visible ? activeItem.implicitHeight : 0

    parent: owner ? owner.widgetHolder : pool
    width: widgetWidth
    height: widgetHeight

    Component.onCompleted: {
      if (pool) pool.addHost(host)
      root.registerWidgetHost(host)
    }
    Component.onDestruction: {
      if (pool) pool.removeHost(host)
      root.unregisterWidgetHost(host)
    }

    // Waiting in the pool, it keeps the edge it had, so a widget handed from
    // one section to another hears only of the edge it lands with.
    onOwnerChanged: {
      if (!owner) {
        unplaced.restart()
        return
      }
      fixedEdge = owner.fixedEdge
      placed = true
    }
    // One no slot takes up again by the time the update is over, as one in
    // the tray's drawer while the tray is off the bar, is unloaded rather
    // than left running where nothing shows it, and loaded again when a slot
    // holds it.
    Timer {
      id: unplaced
      interval: 0
      onTriggered: if (!host.owner) host.placed = false
    }
    Connections {
      target: host.owner
      function onFixedEdgeChanged() { host.fixedEdge = host.owner.fixedEdge }
    }

    Loader {
      id: componentLoader
      active: host.placed && !host.qmlCustom && !host.registered
      sourceComponent: host.commandCustom ? customCommandModuleComponent : emptyModuleComponent
      width: host.widgetWidth
      height: host.widgetHeight
      opacity: host.dragSource ? 0.22 : 1.0
      onLoaded: {
        host.injectProps()
        Qt.callLater(host.injectProps)
      }
    }

    Loader {
      id: registryLoader
      active: host.placed && host.registered
      sourceComponent: host.registered ? host.registryComponent : null
      width: host.widgetWidth
      height: host.widgetHeight
      opacity: host.dragSource ? 0.22 : 1.0
      onLoaded: {
        host.injectProps()
        Qt.callLater(host.injectProps)
      }
    }

    Loader {
      id: qmlLoader
      active: host.placed && host.qmlCustom
      source: host.qmlCustom ? root.customModuleSource(host.entry) : ""
      width: host.widgetWidth
      height: host.widgetHeight
      opacity: host.dragSource ? 0.22 : 1.0
      onLoaded: {
        host.injectProps()
        Qt.callLater(host.injectProps)
      }
    }

    onActiveItemChanged: Qt.callLater(injectProps)
    onModuleSettingsChanged: injectProps()
    onFixedEdgeChanged: injectProps()

    function injectProps() {
      var target = activeItem
      if (!target) return
      // Ahead of bar: a widget can start laying itself out the moment it has
      // a bar, as the indicators do by reporting which are already active.
      if ("fixedEdge" in target) target.fixedEdge = fixedEdge
      if ("bar" in target) target.bar = firstParty
        ? root : root.pluginBarApiFor(pluginApiId, moduleName, registered)
      if ("moduleName" in target) target.moduleName = moduleName
      if ("settings" in target) target.settings = moduleSettings
      // Opt-in: a widget that declares hostShell gets the bar plugin's own
      // service-capable facade. A plugin-scoped bar facade cannot see the
      // first-party service proxies, so a cloned widget such as the
      // indicators borrows the bar's read-only shell access instead.
      if ("hostShell" in target) target.hostShell = root.shell
    }

    Component {
      id: customCommandModuleComponent
      CustomCommandModule { entry: host.entry }
    }
  }

  function interpolatePillGradient(t) {
    var c1 = Qt.color("#c040ff") // Rich Electric Mauve
    var c2 = Qt.color("#00a8ff") // Rich Electric Sapphire
    var clampedT = Math.max(0.0, Math.min(1.0, t))
    return Qt.rgba(
      c1.r + (c2.r - c1.r) * clampedT,
      c1.g + (c2.g - c1.g) * clampedT,
      c1.b + (c2.b - c1.b) * clampedT,
      1.0
    )
  }

  readonly property var rightPillGradientExcluded: ({
    "omarchy.keyboard-layout": true,
    "omarchy.bluetooth": true,
    "omarchy.network": true,
    "omarchy.audio": true,
    "omarchy.power": true,
    "omarchy.microphone": true
  })

  function rightPillGradientColor(key) {
    var all = root.layoutWidgets && root.layoutWidgets.sections && root.layoutWidgets.sections.right ? root.layoutWidgets.sections.right : []
    var uncolored = []
    for (var i = 0; i < all.length; i++) {
      var k = all[i]
      var ent = root.layoutWidgets.entries ? root.layoutWidgets.entries[k] : null
      var modId = ent ? root.entryId(ent) : ""
      if (!root.rightPillGradientExcluded[modId]) {
        uncolored.push(k)
      }
    }
    var idx = uncolored.indexOf(key)
    if (idx === -1) return root.barForeground
    var total = uncolored.length
    var t = total <= 1 ? 0.0 : (idx / (total - 1))
    return root.interpolatePillGradient(t)
  }

  function centerPillGradientColor(key) {
    var secs = root.layoutWidgets && root.layoutWidgets.sections ? root.layoutWidgets.sections : null
    if (!secs) return root.barForeground
    var beginKeys = secs.centerBegin || []
    var centerKeys = secs.center || []
    var endKeys = secs.centerEnd || []
    var all = [].concat(beginKeys, centerKeys, endKeys)
    var visibleKeys = []
    for (var i = 0; i < all.length; i++) {
      var k = all[i]
      var ent = root.layoutWidgets.entries ? root.layoutWidgets.entries[k] : null
      var modId = ent ? root.entryId(ent) : ""
      if (modId === "omarchy.indicators") continue
      visibleKeys.push(k)
    }
    var idx = visibleKeys.indexOf(key)
    if (idx === -1) return root.barForeground
    var total = visibleKeys.length
    var t = total <= 1 ? 0.0 : (idx / (total - 1))
    return root.interpolatePillGradient(t)
  }

  // A widget's place in its section. It shows the widget its bar surface
  // keeps under its key, lent by the pool (WidgetPool), is sized by it, and
  // takes the pointer: clicks, the open-panel mark, and drags.
  component ModuleSlot: Item {
    id: slot

    property string widgetKey: ""
    property string region: ""
    property string fixedEdge: "center"
    property var pool: null
    // The bar surface its section is drawn on.
    property var window: null
    // The widget, while the slot holds it (WidgetPool.claim).
    property var host: null
    readonly property var entry: host ? host.entry : null
    readonly property string moduleName: host ? host.moduleName : ""
    readonly property var activeItem: host ? host.activeItem : null
    readonly property bool hovered: moduleHover.hovered
    readonly property bool dragSource: root.barDragSource === slot
    readonly property bool panelOpen: root.activePopout === slot.activeItem
    // Modules bigger than the mark they want (a text label in a padded slot,
    // a multi-line stack on a vertical bar) can say how long the open-panel
    // dot should be along the bar, so it tracks what the module paints
    // instead of a fraction of whatever slot it happens to fill.
    readonly property real panelIndicatorExtent: {
      var mark = panelIndicatorItem
      if (mark) return Math.max(Style.space(10), Math.round((root.vertical ? mark.height : mark.width) * 0.55))
      var key = root.vertical ? "openPanelIndicatorHeight" : "openPanelIndicatorWidth"
      var hint = activeItem && key in activeItem ? activeItem[key] : undefined
      if (hint !== undefined && hint !== null && hint > 0) return Math.round(hint)
      return Math.max(Style.space(10), Math.round((root.vertical ? slot.widgetHeight : slot.widgetWidth) * 0.55))
    }
    // A module holding several things a panel can open from (the tray's
    // icons) names the one whose panel is open, and the mark sits under it
    // rather than under the middle of the module.
    readonly property Item panelIndicatorItem: activeItem && "openPanelIndicatorItem" in activeItem ? activeItem.openPanelIndicatorItem : null
    readonly property real panelIndicatorCenter: {
      var mark = panelIndicatorItem
      if (!mark) return (root.vertical ? widgetArea.height : widgetArea.width) / 2
      // A menu opened while the drawer is still sliding open moves with it;
      // mapToItem alone would not re-run as the item moves.
      var reveal = "revealProgress" in activeItem ? activeItem.revealProgress : 0
      var point = mark.mapToItem(widgetArea, mark.width / 2, mark.height / 2)
      return root.vertical ? point.y : point.x
    }
    // The tray, or a clone of it, hosts the tray section in its drawer; one
    // inside the drawer does not, so the section never holds itself.
    readonly property bool hostsTraySection: region !== "tray" && !!activeItem && "sectionHost" in activeItem
    // Its drawer section is outlined while a widget that could go in it is
    // dragged on this bar, as the center box is.
    readonly property bool traySectionShown: hostsTraySection && root.traySectionDragActive && root.sameWindow(root.barDragWindow, window)
    // The part of the section the drawer shows, in the slot's widget area,
    // or null while the drawer hides all of it (the tray's sectionShown).
    readonly property var traySectionGeometry: {
      var shown = hostsTraySection ? activeItem.sectionShown : null
      if (!shown) return null
      return { x: holder.x + shown.x, y: holder.y + shown.y, width: shown.width, height: shown.height }
    }
    // Where the section is now, for a drop: as traySectionGeometry, or for a
    // tray cloned before trays said how much of it shows, the whole section.
    function traySectionNow() {
      if (!hostsTraySection) return null
      if ("sectionShown" in activeItem) return traySectionGeometry
      var area = activeItem.sectionHost
      if (!area) return null
      var point = area.mapToItem(widgetArea, 0, 0)
      return { x: point.x, y: point.y, width: area.width, height: area.height }
    }

    function traySectionContains(x, y) {
      var area = hostsTraySection ? activeItem.sectionHost : null
      if (!area || !area.visible || area.width <= 0 || area.height <= 0) return false
      var point = slot.mapToItem(area, x, y)
      return point.x >= 0 && point.y >= 0 && point.x <= area.width && point.y <= area.height
    }
    readonly property color semanticColor: {
      if (!activeItem) return root.barForeground

      // Bluetooth: Blue when connected, muted dim when disabled
      if (moduleName === "omarchy.bluetooth") {
        if ("adapter" in activeItem && activeItem.adapter && !activeItem.adapter.enabled) {
          return Qt.color("#585b70")
        }
        if ("connectedDevices" in activeItem && activeItem.connectedDevices && activeItem.connectedDevices.length > 0) {
          return Qt.color("#0088ff")
        }
        return Qt.color("#2979ff")
      }

      // Power / Battery: Green when full/high, teal charging, yellow medium, peach/red low
      if (moduleName === "omarchy.power") {
        if ("batteryPresent" in activeItem && !activeItem.batteryPresent) {
          return root.barForeground
        }
        var charging = ("charging" in activeItem) && activeItem.charging
        var frac = ("batteryFraction" in activeItem) ? activeItem.batteryFraction : 1.0
        if (charging) return Qt.color("#00e5ff")
        if (frac >= 0.70) return Qt.color("#00e676")
        if (frac >= 0.35) return Qt.color("#00b0ff")
        if (frac >= 0.20) return Qt.color("#ffab00")
        return Qt.color("#ff1744")
      }

      // Network: Aqua/Teal when connected, yellow when portal/limited, muted when none
      if (moduleName === "omarchy.network") {
        var conn = ("connectivity" in activeItem) ? String(activeItem.connectivity) : "full"
        if (conn === "full") return Qt.color("#00e5ff")
        if (conn === "limited" || conn === "portal") return Qt.color("#ffab00")
        if (conn === "none" || ("networkEnabled" in activeItem && !activeItem.networkEnabled)) return Qt.color("#585b70")
        return Qt.color("#00e5ff")
      }

      // Audio: Red when muted; dynamic volume gradient from Sapphire -> Lavender -> Mauve when active
      if (moduleName === "omarchy.audio") {
        var muted = ("outputMuted" in activeItem && activeItem.outputMuted) ||
                    ("allMuted" in activeItem && activeItem.allMuted) ||
                    ("sink" in activeItem && activeItem.sink && activeItem.sink.audio && activeItem.sink.audio.muted)
        if (muted) return Qt.color("#ff1744")

        var vol = ("outputVolume" in activeItem) ? Number(activeItem.outputVolume) : 0.5
        if (vol <= 0.01) return Qt.color("#585b70")
        if (vol <= 0.35) {
          // Sapphire (#00a8ff) to Sky (#00d2ff)
          var t1 = vol / 0.35
          return Qt.rgba(0.0, 0.66 + (0.82 - 0.66) * t1, 1.0, 1.0)
        }
        if (vol <= 0.70) {
          // Sky to Periwinkle/Lavender
          var t2 = (vol - 0.35) / 0.35
          return Qt.rgba(0.0 + 0.5 * t2, 0.82 - 0.3 * t2, 1.0, 1.0)
        }
        if (vol <= 1.0) {
          // Lavender to Electric Mauve (#c040ff)
          var t3 = (vol - 0.70) / 0.30
          return Qt.rgba(0.5 + 0.25 * t3, 0.52 - 0.27 * t3, 1.0, 1.0)
        }
        return Qt.color("#ff007f")
      }

      // Microphone: Amber/Peach when in use / active, dim muted gray when muted, ready green when unmuted
      if (moduleName === "omarchy.microphone") {
        var micMuted = ("muted" in activeItem && activeItem.muted)
        if (micMuted) return Qt.color("#585b70")
        var micInUse = ("inUse" in activeItem && activeItem.inUse)
        if (micInUse) return Qt.color("#ff9100")
        return Qt.color("#00e676")
      }

      // Middle pill items (centerBegin, center, centerEnd):
      if (region === "centerBegin" || region === "center" || region === "centerEnd") {
        return root.centerPillGradientColor(slot.widgetKey)
      }

      // Right pill uncolored items:
      if (region === "right") {
        return root.rightPillGradientColor(slot.widgetKey)
      }

      return root.barForeground
    }

    readonly property bool hasSemanticTint: {
      if (!activeItem) return false
      // The cloned indicators widget carries its own per-icon gradient aura.
      // A slot-level tint as well would wash the glyphs in one hue and stack
      // a second set of passes over them.
      if (moduleName === "ludde.indicators") return false
      if (moduleName === "omarchy.bluetooth" ||
          moduleName === "omarchy.power" ||
          moduleName === "omarchy.network" ||
          moduleName === "omarchy.audio" ||
          moduleName === "omarchy.microphone") {
        return true
      }
      if (region === "centerBegin" || region === "center" || region === "centerEnd") {
        return true
      }
      if (region === "right") {
        return true
      }
      return false
    }

    readonly property bool shouldBreathe: {
      if (!activeItem) return false
      if (moduleName === "omarchy.system-update") {
        return ("updateAvailable" in activeItem) && !!activeItem.updateAvailable
      }
      if (moduleName === "omarchy.power") {
        var charging = ("charging" in activeItem) && activeItem.charging
        var frac = ("batteryFraction" in activeItem) ? activeItem.batteryFraction : 1.0
        return !charging && frac < 0.20
      }
      return false
    }

    readonly property real widgetWidth: host ? host.widgetWidth : 0
    readonly property real widgetHeight: host ? host.widgetHeight : 0
    // Its length along the bar. The dragged widget keeps its place's share
    // of the room: all of it until the room moves away. Round to whole pixels
    // so fractional tray/drawer animations never introduce sub-pixel GridLayout
    // jitter across sibling icons or the pill edge.
    readonly property real alongLength: dragSource
      ? (root.barDragLengths[root.barDragHome] || 0)
      : Math.round(root.vertical ? widgetHeight : widgetWidth)

    // Perceptual luminance compensation so high-luminance hues (cyan, green,
    // yellow) glow at the same visual intensity as deeper hues (purple, blue).
    readonly property real glowLuminance: 0.2126 * semanticColor.r + 0.7152 * semanticColor.g + 0.0722 * semanticColor.b
    readonly property real glowIntensity: Math.max(0.76, Math.min(1.0, 0.58 / Math.max(0.35, glowLuminance)))

    // Where the dragged widget lands when it goes back where it was.
    readonly property Item widgetRoom: widgetArea
    // Where the pool puts the widget.
    readonly property Item widgetHolder: holder
    implicitWidth: root.vertical ? widgetWidth : alongLength
    implicitHeight: root.vertical ? alongLength : widgetHeight
    z: modulePointer.dragging ? 100 : 0

    onImplicitWidthChanged: if (parent && typeof parent.relayout === "function") parent.relayout()
    onImplicitHeightChanged: if (parent && typeof parent.relayout === "function") parent.relayout()

    Component.onCompleted: {
      if (pool) pool.claim(slot)
      root.registerModuleSlot(slot)
    }
    Component.onDestruction: {
      // Later, since a slot goes while its section's model is being changed,
      // which the drag's room feeds.
      if (root.barDragSource === slot) Qt.callLater(root.clearBarDrag)
      if (pool) pool.release(slot)
      root.unregisterModuleSlot(slot)
    }

    // A widget that paints its own aura can take the same gradient colour this
    // slot would have tinted it with. Herdr does this for its server glyph;
    // its count badge is outside the effect.
    Binding {
      target: slot.activeItem
      property: "slotGlowColor"
      value: slot.semanticColor
      when: slot.activeItem && "slotGlowColor" in slot.activeItem
    }

    Binding {
      target: slot.activeItem
      property: "slotHovered"
      value: slot.hovered
      when: slot.activeItem && "slotHovered" in slot.activeItem
    }

    Binding {
      target: slot.activeItem
      property: "slotDragging"
      value: !!root.barDragSource
      when: slot.activeItem && "slotDragging" in slot.activeItem
    }

    // Opt-in bar-hover indicator peek for cloned indicator widgets (Omarchy 4.6
    // dropped centerSectionRevealHeld from PluginBarApi).
    Binding {
      target: slot.activeItem
      property: "barHoverReveal"
      value: root.centerSectionRevealHeld && !root.centerHoverRevealSuppressed
      when: slot.activeItem && "barHoverReveal" in slot.activeItem
    }

    HoverHandler { id: moduleHover }

    // The widget at its own size. Lifted out by a drag, it folds away with
    // its room.
    Item {
      id: widgetArea

      width: root.vertical ? slot.widgetWidth : slot.alongLength
      height: root.vertical ? slot.alongLength : slot.widgetHeight
      clip: slot.dragSource

      RoomOutline { visible: slot.dragSource }

      property real breathingOpacity: 1.0

      // Continuous infinite 60fps opacity loops on MultiEffect-layered bar
      // icons keep QSGRenderThread and Hyprland's 4K bar blur pegged at idle,
      // saturating the iGPU before popups even open.
      SequentialAnimation on breathingOpacity {
        running: false
        loops: Animation.Infinite
        NumberAnimation { to: 0.65; duration: 1250; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1.0; duration: 1250; easing.type: Easing.InOutSine }
      }

      // Folding away under a drag, the slot keeps the widget centred, like
      // the copy in the room it opens (DragSpacer). Otherwise pin to fixedEdge
      // so rounding alongLength never pulls a tray drawer's fixed hover edge.
      Item {
        id: holder
        x: slot.dragSource
          ? (widgetArea.width - width) / 2
          : (root.vertical
            ? Math.round((widgetArea.width - width) / 2)
            : (slot.fixedEdge === "end" ? (widgetArea.width - width) : (slot.fixedEdge === "start" ? 0 : Math.round((widgetArea.width - width) / 2))))
        y: slot.dragSource
          ? (widgetArea.height - height) / 2
          : (!root.vertical
            ? Math.round((widgetArea.height - height) / 2)
            : (slot.fixedEdge === "end" ? (widgetArea.height - height) : (slot.fixedEdge === "start" ? 0 : Math.round((widgetArea.height - height) / 2))))
        width: slot.widgetWidth
        height: slot.widgetHeight
        opacity: slot.shouldBreathe ? widgetArea.breathingOpacity : 1.0

        // Self-glowing widgets (menu, workspaces, indicators) and nested tray
        // widgets (already covered by omarchy.tray's aura) skip the slot layer
        // so nothing gets double-layered or shadowed with black.
        layer.enabled: width > 0 && height > 0
          && slot.region !== "tray"
          && slot.moduleName !== "omarchy.menu"
          && slot.moduleName !== "ludde.menu"
          && slot.moduleName !== "ludde.workspaces"
          && slot.moduleName !== "omarchy.workspaces"
          && slot.moduleName !== "ludde.indicators"
        layer.effect: Component {
          Item {
            id: effectRoot
            property var source

            // Pass 1: Outer electric glow aura (tight spread, richer color)
            MultiEffect {
              anchors.fill: parent
              source: effectRoot.source
              autoPaddingEnabled: false
              shadowEnabled: true
              shadowColor: slot.hasSemanticTint
                ? Qt.rgba(slot.semanticColor.r, slot.semanticColor.g, slot.semanticColor.b, 1.0)
                : Qt.rgba(0, 0, 0, 0.70)
              shadowBlur: slot.hasSemanticTint ? 0.38 : 0.15
              shadowScale: 1.0
              shadowVerticalOffset: slot.hasSemanticTint ? 0 : 1
              shadowHorizontalOffset: 0
              shadowOpacity: slot.hasSemanticTint ? 0.95 * slot.glowIntensity : 1.0

              Behavior on shadowColor {
                ColorAnimation { duration: 150 }
              }
            }

            // Pass 2: Mid vibrant neon aura
            MultiEffect {
              anchors.fill: parent
              source: effectRoot.source
              autoPaddingEnabled: false
              shadowEnabled: slot.hasSemanticTint
              shadowColor: slot.hasSemanticTint
                ? Qt.rgba(slot.semanticColor.r, slot.semanticColor.g, slot.semanticColor.b, 1.0)
                : "transparent"
              shadowBlur: 0.22
              shadowScale: 1.0
              shadowVerticalOffset: 0
              shadowHorizontalOffset: 0
              shadowOpacity: 1.0 * slot.glowIntensity
              visible: slot.hasSemanticTint

              Behavior on shadowColor {
                ColorAnimation { duration: 150 }
              }
            }

            // Pass 3: Tight inner halo
            MultiEffect {
              anchors.fill: parent
              source: effectRoot.source
              autoPaddingEnabled: false
              shadowEnabled: slot.hasSemanticTint
              shadowColor: slot.hasSemanticTint
                ? Qt.rgba(slot.semanticColor.r, slot.semanticColor.g, slot.semanticColor.b, 1.0)
                : "transparent"
              shadowBlur: 0.12
              shadowScale: 1.0
              shadowVerticalOffset: 0
              shadowHorizontalOffset: 0
              shadowOpacity: 1.0 * slot.glowIntensity
              visible: slot.hasSemanticTint

              Behavior on shadowColor {
                ColorAnimation { duration: 150 }
              }
            }

            // Pass 4: Dense core hug + subtle neon tint on the glyph stroke
            MultiEffect {
              anchors.fill: parent
              source: effectRoot.source
              autoPaddingEnabled: false
              shadowEnabled: slot.hasSemanticTint
              shadowColor: slot.hasSemanticTint
                ? Qt.rgba(slot.semanticColor.r, slot.semanticColor.g, slot.semanticColor.b, 1.0)
                : "transparent"
              shadowBlur: 0.06
              shadowScale: 1.0
              shadowVerticalOffset: 0
              shadowHorizontalOffset: 0
              shadowOpacity: 0.90 * slot.glowIntensity
              colorization: slot.hasSemanticTint ? 0.18 : 0.0
              colorizationColor: Qt.rgba(slot.semanticColor.r, slot.semanticColor.g, slot.semanticColor.b, 1.0)
              visible: slot.hasSemanticTint

              Behavior on shadowColor {
                ColorAnimation { duration: 150 }
              }
              Behavior on colorizationColor {
                ColorAnimation { duration: 150 }
              }
            }
          }
        }
      }

      // The tray section's outline, as the center box's: around what it
      // holds, the room for the dragged widget included, or a line where it
      // holds nothing. Drawn over the tray rather than in its drawer, whose
      // clip would hide an empty section's line.
      DropOutline {
        readonly property var section: slot.traySectionGeometry || { x: 0, y: 0, width: 0, height: 0 }

        visible: slot.traySectionShown && !!slot.traySectionGeometry
        length: root.vertical ? section.height : section.width
        dropInto: root.barDragRegion === "tray"
        x: root.vertical ? Math.round((parent.width - across) / 2) : section.x
        y: root.vertical ? section.y : Math.round((parent.height - across) / 2)
        z: 40
      }

      Rectangle {
        id: openPanelIndicator

        readonly property int inset: Style.space(2)

        visible: opacity > 0
        opacity: slot.panelOpen && !slot.dragSource ? 0.9 : 0
        color: Commons.Color.accent
        radius: Math.min(width, height) / 2
        width: root.vertical ? Style.space(2) : slot.panelIndicatorExtent
        height: root.vertical ? slot.panelIndicatorExtent : Style.space(2)

        layer.enabled: visible
        layer.effect: MultiEffect {
          shadowEnabled: true
          shadowColor: Qt.rgba(0, 0, 0, 0.9)
          shadowBlur: 0.15
          shadowVerticalOffset: 1
          shadowHorizontalOffset: 0
        }
        // The mark sits on the module's inner edge — the one facing the
        // desktop — so it underlines a top bar, overlines a bottom one, and
        // points inward from a left or right one. It reads as pointing at the
        // panel that opens on that side.
        // Snap toward the start of the slot, matching native glyph rendering.
        x: root.vertical
          ? (root.position === "left" ? parent.width - width - inset : inset)
          : Math.floor(slot.panelIndicatorCenter - width / 2)
        y: root.vertical
          ? Math.floor(slot.panelIndicatorCenter - height / 2)
          : (root.position === "top" ? parent.height - height - inset : inset)
        z: 50

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
        }
      }
    }

    // The tray section's widgets, drawn inside the tray's drawer. They are
    // ordinary module slots of their own region, so they open panels, drag
    // and keep settings the way widgets on the bar do.
    // Built through a Component outside ModuleSlot: a module list holds
    // module slots, so one declared in here would make the types a cycle.
    Loader {
      id: traySectionLoader
      readonly property Item host: slot.hostsTraySection ? slot.activeItem.sectionHost : null
      parent: host || slot
      active: !!host
      sourceComponent: traySectionComponent
    }
    Binding { target: traySectionLoader.item; property: "window"; value: slot.window }
    Binding { target: traySectionLoader.item; property: "pool"; value: slot.pool }
    // Its widgets grow from the edge the tray anchors the section by.
    Binding { target: traySectionLoader.item; property: "fixedEdge"; value: slot.hostsTraySection && slot.activeItem.sectionEdge || "center" }

    MouseArea {
      id: modulePointer

      property bool dragging: false
      property bool suppressClick: false
      property real pressedX: 0
      property real pressedY: 0
      readonly property bool canReorder: root.shell && typeof root.shell.mutateShellConfig === "function"
      readonly property real dragThreshold: Style.space(4)

      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      // Sized by the widget, not the slot, which a drag can shrink to nothing
      // under the pointer that holds it.
      enabled: slot.visible && slot.widgetWidth > 0 && slot.widgetHeight > 0
      propagateComposedEvents: true
      // Only the hovered slot needs the hit test; without the guard every
      // slot on every monitor re-ran it on each click target change.
      cursorShape: moduleHover.hovered && root.moduleClickTargetAt(slot, mouseX, mouseY) ? Qt.PointingHandCursor : Qt.ArrowCursor
      // Do not assign drag.target here: the section's layout places
      // ModuleSlot, and moving slot.x/slot.y by hand fights it. The ghost
      // follows the pointer instead.

      onPressed: function(mouse) {
        // A press on a widget in the tray's drawer belongs to that widget's
        // own slot, underneath this one, so it drags that widget, not the tray.
        if (slot.traySectionContains(mouse.x, mouse.y)) {
          mouse.accepted = false
          return
        }
        dragging = false
        suppressClick = false
        pressedX = mouse.x
        pressedY = mouse.y
        root.finishBarSettle()
        root.clearBarDrag()
      }

      onPositionChanged: function(mouse) {
        if (!canReorder || !(mouse.buttons & Qt.LeftButton)) return

        var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
        if (distance >= dragThreshold) {
          if (!dragging) root.beginBarDrag(slot, pressedX, pressedY)
          dragging = true
          root.hideTooltip(slot.activeItem)
        }

        // A drag let go of from elsewhere (onLayoutWidgetsChanged) stays let
        // go of until the button comes up.
        if (dragging && root.barDragSource === slot) {
          var scenePoint = slot.mapToItem(null, mouse.x, mouse.y)
          var screenPoint = root.barDragScreenPoint(scenePoint)
          root.barDragSceneX = scenePoint.x
          root.barDragSceneY = scenePoint.y
          root.barDragScreenX = screenPoint.x
          root.barDragScreenY = screenPoint.y

          var drop = root.moduleDropAtScene(scenePoint, slot)
          root.barDragTarget = drop
          root.moveDragRoom(drop)
        }
      }

      onReleased: function(mouse) {
        var wasDragging = dragging

        dragging = false

        if (wasDragging) {
          suppressClick = true
          if (root.barDragSource === slot) root.settleBarDrag(slot)
          mouse.accepted = true
        } else {
          root.clearBarDrag()
          mouse.accepted = false
        }
      }

      onCanceled: {
        dragging = false
        suppressClick = false
        root.clearBarDrag()
      }

      onClicked: function(mouse) {
        if (suppressClick) {
          suppressClick = false
          mouse.accepted = true
          return
        }

        if (!root.pressModuleClickTarget(slot, mouse.button, mouse.x, mouse.y)) mouse.accepted = false
      }
    }
  }

  component CustomCommandModule: WidgetButton {
    id: customRoot

    required property var entry
    // Writable, as on any widget: its host hands it the same values.
    property string moduleName: root.entryId(entry)
    property var settings: root.entrySettings(entry)
    property string outputText: ""
    property string outputTooltip: ""
    property bool outputActive: false

    function setting(name, fallback) {
      var value = settings ? settings[name] : undefined
      return value === undefined || value === null ? fallback : value
    }

    function update(raw) {
      var data = Util.parseModuleJson(raw)
      var klass = data.class || data.alt || ""

      outputText = data.text || String(raw || "").trim()
      outputTooltip = data.tooltip || String(setting("tooltip", ""))
      outputActive = klass === "active" || (Array.isArray(klass) && klass.indexOf("active") !== -1)
    }

    bar: root
    text: outputText || String(setting("text", ""))
    tooltipText: outputTooltip || String(setting("tooltip", ""))
    active: outputActive
    keepSpace: setting("keepSpace", false) === true
    horizontalMargin: Number(setting("horizontalMargin", 7.5))
    verticalPadding: Number(setting("verticalPadding", 6))
    fontSize: Number(setting("fontSize", 12))

    onPressed: function(button) {
      var command = ""
      if (button === Qt.RightButton)
        command = String(setting("onRightClick", ""))
      else if (button === Qt.MiddleButton)
        command = String(setting("onMiddleClick", ""))
      else
        command = String(setting("onClick", ""))

      if (command) root.run(command)
    }

    Process {
      id: customProc
      command: ["bash", "-lc", String(customRoot.setting("exec", ""))]
      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: customRoot.update(text)
      }
    }

    Timer {
      interval: Math.max(1, Number(customRoot.setting("interval", 5))) * 1000
      running: String(customRoot.setting("exec", "")) !== ""
      repeat: true
      triggeredOnStart: true
      onTriggered: root.runProcess(customProc)
    }
  }
}
