import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// BarSplit (dbk.barsplit) — Independent 5-section per-monitor bar layouts
// running inside the stock omarchy.bar.
//
// Because it runs as a standard bar widget rather than replacing the bar
// engine, every third-party service-backed widget keeps full shell.serviceFor()
// access on Omarchy 4.6+.
BarWidget {
  id: root
  moduleName: "dbk.barsplit"

  readonly property var ownWindow: root.QsWindow ? root.QsWindow.window : null
  readonly property var surfaceRoot: root.QsWindow ? root.QsWindow.contentItem : null
  readonly property var ownScreen: ownWindow ? ownWindow.screen : null
  readonly property string ownScreenName: ownScreen ? Model.sanitizeText(ownScreen.name, 48) : ""
  readonly property string ownScreenKey: Model.screenKey(ownScreen)

  readonly property var screensMap: {
    var raw = setting("screens", null)
    return Model.isPlainObject(raw) ? raw : ({})
  }
  readonly property string showButtonOn: Model.normalizeButtonMode(setting("showButtonOn", "customized"))
  readonly property var ownProfileMatch: Model.findScreenProfile(screensMap, ownScreen)
  readonly property bool isOwnCustom: Model.isCustomProfile(ownProfileMatch.profile)
  readonly property bool anyCustomScreen: Model.hasAnyCustomScreen(screensMap)
  readonly property bool showButton: Model.shouldShowButton(showButtonOn, isOwnCustom, anyCustomScreen, ownScreenName)

  implicitWidth: showButton ? button.implicitWidth : 0
  implicitHeight: showButton ? button.implicitHeight : 0

  property bool popupOpen: false
  // Which screen is currently being edited in the popup (defaults to ownScreenKey).
  property string editingScreenKey: ""
  property string activeSection: "right"
  // Whether this surface has ever had its ModuleList.keys overridden by BarSplit.
  property bool surfaceOverridden: false
  // Discovered bar widgets available in this monitor's WidgetPool: [{ id, label }]
  property var availableWidgets: []
  property var sectionLists: ({})
  property var widgetPool: null
  property var ownSlotRef: null
  property int settleRemaining: 0

  // Connected monitors list for the popup's monitor tabs.
  readonly property var connectedScreens: {
    var list = Quickshell.screens || []
    var out = []
    var seen = ({})
    for (var i = 0; i < list.length; i++) {
      var s = list[i]
      if (!s) continue
      var key = Model.screenKey(s)
      if (!key || seen[key]) continue
      seen[key] = true
      out.push({
        screen: s,
        key: key,
        name: Model.sanitizeText(s.name, 32),
        label: Model.screenLabel(s),
        isCurrent: key === root.ownScreenKey
      })
    }
    return out
  }

  readonly property string resolvedEditingKey: {
    if (editingScreenKey !== "") return editingScreenKey
    if (ownScreenKey !== "") return ownScreenKey
    return connectedScreens.length > 0 ? connectedScreens[0].key : ""
  }

  readonly property var editingScreenObj: {
    for (var i = 0; i < connectedScreens.length; i++) {
      if (connectedScreens[i].key === resolvedEditingKey) return connectedScreens[i].screen
    }
    return ownScreen
  }

  readonly property var editingProfileMatch: {
    if (editingScreenObj) return Model.findScreenProfile(screensMap, editingScreenObj)
    var p = screensMap && Model.isPlainObject(screensMap[resolvedEditingKey]) ? screensMap[resolvedEditingKey] : null
    return { key: resolvedEditingKey, profile: p }
  }

  readonly property bool editingIsCustom: Model.isCustomProfile(editingProfileMatch.profile)
  readonly property var editingLayout: editingIsCustom
    ? Model.normalizeLayout(editingProfileMatch.profile.layout, root.moduleName)
    : Model.extractGlobalLayout(root.bar ? root.bar.layoutConfig : null, root.moduleName)

  readonly property bool opened: popupOpen

  function open() {
    editingScreenKey = ownScreenKey
    applyNow()
    popupOpen = true
  }

  function close() {
    popupOpen = false
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function isActiveModuleList(item) {
    if (!item) return false
    if (item.keys === undefined || item.region === undefined || item.pool === undefined || item.window === undefined)
      return false
    var region = String(item.region || "")
    if (Model.SECTIONS.indexOf(region) === -1) return false
    return item.window !== null && item.pool !== null
  }

  function isOwnSlot(item) {
    return !!item
      && item.moduleName !== undefined
      && item.region !== undefined
      && item.activeItem !== undefined
      && (item.activeItem === root || String(item.moduleName || "") === root.moduleName)
  }

  function discoverSurface() {
    if (!surfaceRoot) return false
    var lists = ({})
    var foundPool = null
    var foundOwnSlot = null

    function walk(node) {
      if (!node) return
      if (!foundOwnSlot && isOwnSlot(node)) foundOwnSlot = node
      if (isActiveModuleList(node)) {
        var r = String(node.region)
        lists[r] = node
        if (!foundPool && node.pool) foundPool = node.pool
      }
      var kids = node.children
      if (!kids) return
      for (var i = 0; i < kids.length; i++) walk(kids[i])
    }

    walk(surfaceRoot)
    sectionLists = lists
    widgetPool = foundPool
    ownSlotRef = foundOwnSlot
    return foundPool !== null
  }

  function buildKeyMap(pool) {
    var byId = ({})
    var catalog = []
    var seen = ({})
    if (!pool || !pool.hosts) return byId

    var layoutCfg = root.bar && root.bar.layoutConfig ? root.bar.layoutConfig : null
    var orderIds = []
    if (layoutCfg) {
      for (var s = 0; s < Model.SECTIONS.length; s++) {
        var entries = layoutCfg[Model.SECTIONS[s]]
        if (!Array.isArray(entries)) continue
        for (var e = 0; e < entries.length; e++) {
          var eid = Model.entryId(entries[e])
          if (eid && orderIds.indexOf(eid) === -1) orderIds.push(eid)
        }
      }
    }

    var hosts = pool.hosts
    var hostKeys = Object.keys(hosts)
    for (var i = 0; i < hostKeys.length; i++) {
      var key = hostKeys[i]
      var host = hosts[key]
      if (!host) continue
      var id = Model.sanitizeText(host.moduleName, 128)
      if (!id) continue
      var usable = host.registered === true || host.qmlCustom === true || host.commandCustom === true
      if (!usable && id !== root.moduleName) continue
      if (!byId[id]) byId[id] = []
      byId[id].push(key)
    }

    for (var j = 0; j < orderIds.length; j++) {
      var oid = orderIds[j]
      if (oid === root.moduleName || !byId[oid] || seen[oid]) continue
      seen[oid] = true
      catalog.push({ id: oid, label: Model.friendlyName(oid) })
    }
    var remaining = Object.keys(byId)
    for (var k = 0; k < remaining.length; k++) {
      var rid = remaining[k]
      if (rid === root.moduleName || seen[rid]) continue
      var h = hosts[byId[rid][0]]
      if (h && h.inTraySection) continue
      seen[rid] = true
      catalog.push({ id: rid, label: Model.friendlyName(rid) })
    }

    var changed = catalog.length !== availableWidgets.length
    if (!changed) {
      for (var c = 0; c < catalog.length; c++) {
        if (catalog[c].id !== availableWidgets[c].id) { changed = true; break }
      }
    }
    if (changed) availableWidgets = catalog

    return byId
  }

  function currentKeysSnapshot() {
    var cur = ({})
    for (var s = 0; s < Model.SECTIONS.length; s++) {
      var sec = Model.SECTIONS[s]
      var ml = sectionLists[sec]
      cur[sec] = ml && Array.isArray(ml.keys) ? ml.keys.slice() : []
    }
    return cur
  }

  function applyPlan(plan) {
    for (var s1 = 0; s1 < Model.SECTIONS.length; s1++) {
      var r1 = Model.SECTIONS[s1]
      var ml1 = sectionLists[r1]
      if (!ml1) continue
      var cur1 = Array.isArray(ml1.keys) ? ml1.keys : []
      if (!Model.arraysEqual(cur1, plan.phase1[r1])) ml1.keys = plan.phase1[r1]
    }
    for (var s2 = 0; s2 < Model.SECTIONS.length; s2++) {
      var r2 = Model.SECTIONS[s2]
      var ml2 = sectionLists[r2]
      if (!ml2) continue
      var cur2 = Array.isArray(ml2.keys) ? ml2.keys : []
      if (!Model.arraysEqual(cur2, plan.phase2[r2])) ml2.keys = plan.phase2[r2]
    }
  }

  function applyNow() {
    if (!surfaceRoot) return
    var found = discoverSurface()

    if (ownSlotRef) {
      var wantVisible = root.showButton
      if (ownSlotRef.visible !== wantVisible) ownSlotRef.visible = wantVisible
    }

    if (!found || !widgetPool) return
    var byId = buildKeyMap(widgetPool)

    if (root.isOwnCustom) {
      var targetLayout = Model.normalizeLayout(root.ownProfileMatch.profile.layout, root.moduleName)
      var plan = Model.planSectionKeys(currentKeysSnapshot(), targetLayout, byId, root.moduleName, true)
      applyPlan(plan)
      surfaceOverridden = true
    } else if (surfaceOverridden) {
      // Monitor was switched back from Custom -> Mirror main: restore global layout cleanly.
      var restore = Model.planRestoreKeys(
        currentKeysSnapshot(),
        root.bar ? root.bar.layoutConfig : null,
        byId,
        root.moduleName
      )
      applyPlan(restore)
      surfaceOverridden = false
    }
  }

  function restoreOnTeardown() {
    if (!surfaceOverridden || !widgetPool) return
    var byId = buildKeyMap(widgetPool)
    var restore = Model.planRestoreKeys(
      currentKeysSnapshot(),
      root.bar ? root.bar.layoutConfig : null,
      byId,
      root.moduleName
    )
    applyPlan(restore)
    surfaceOverridden = false
  }

  function persistSettings(nextScreens, nextButtonMode) {
    var next = ({})
    if (root.settings) {
      for (var k in root.settings) next[k] = root.settings[k]
    }
    next.showButtonOn = Model.normalizeButtonMode(nextButtonMode !== undefined ? nextButtonMode : root.showButtonOn)
    next.screens = nextScreens
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, next)
    }
  }

  function cloneScreens() {
    return JSON.parse(JSON.stringify(root.screensMap || {}))
  }

  function setScreenMode(screenKeyStr, mode) {
    var key = String(screenKeyStr || "").trim()
    if (!key) return
    var nextScreens = cloneScreens()
    if (mode === "custom") {
      var existing = Model.isPlainObject(nextScreens[key]) ? nextScreens[key] : null
      var initialLayout = existing && Model.isPlainObject(existing.layout)
        ? Model.normalizeLayout(existing.layout, root.moduleName)
        : Model.buildCompactPreset(
            Model.extractGlobalLayout(root.bar ? root.bar.layoutConfig : null, root.moduleName),
            availableWidgets.map(function(w) { return w.id }),
            root.moduleName
          )
      nextScreens[key] = { mode: "custom", layout: initialLayout }
    } else {
      delete nextScreens[key]
    }
    persistSettings(nextScreens)
  }

  function saveEditingLayout(layoutObj) {
    var key = root.editingProfileMatch.key || root.resolvedEditingKey
    if (!key) return
    var nextScreens = cloneScreens()
    nextScreens[key] = {
      mode: "custom",
      layout: Model.normalizeLayout(layoutObj, root.moduleName)
    }
    persistSettings(nextScreens)
  }

  function toggleButtonMode() {
    var nextMode = root.showButtonOn === "all" ? "customized" : "all"
    persistSettings(cloneScreens(), nextMode)
  }

  function widgetsInSection(sec) {
    var ids = editingLayout[sec] || []
    var availMap = ({})
    for (var i = 0; i < availableWidgets.length; i++) availMap[availableWidgets[i].id] = availableWidgets[i].label
    var out = []
    for (var j = 0; j < ids.length; j++) {
      var id = ids[j]
      if (!availMap[id]) continue
      out.push({ id: id, label: availMap[id] })
    }
    return out
  }

  function hiddenWidgets() {
    var shown = ({})
    for (var s = 0; s < Model.SECTIONS.length; s++) {
      var ids = editingLayout[Model.SECTIONS[s]] || []
      for (var i = 0; i < ids.length; i++) shown[ids[i]] = true
    }
    var out = []
    for (var j = 0; j < availableWidgets.length; j++) {
      if (!shown[availableWidgets[j].id]) out.push(availableWidgets[j])
    }
    return out
  }

  function totalShownCount() {
    var count = 0
    for (var s = 0; s < Model.SECTIONS.length; s++) count += widgetsInSection(Model.SECTIONS[s]).length
    return count
  }

  function applyCompactPreset() {
    var compact = Model.buildCompactPreset(
      Model.extractGlobalLayout(root.bar ? root.bar.layoutConfig : null, root.moduleName),
      availableWidgets.map(function(w) { return w.id }),
      root.moduleName
    )
    saveEditingLayout(compact)
  }

  function copyFromMainBar() {
    var main = Model.extractGlobalLayout(root.bar ? root.bar.layoutConfig : null, root.moduleName)
    saveEditingLayout(main)
  }

  function triggerSettle() {
    settleRemaining = 8
    applyNow()
    settleTimer.restart()
  }

  Timer {
    id: settleTimer
    interval: 250
    repeat: true
    running: false
    onTriggered: {
      root.applyNow()
      root.settleRemaining = Math.max(0, root.settleRemaining - 1)
      if (root.settleRemaining === 0) stop()
    }
  }

  Connections {
    target: root.bar
    ignoreUnknownSignals: true
    function onLayoutConfigChanged() { root.triggerSettle() }
    function onPositionChanged() { root.triggerSettle() }
    function onVerticalChanged() { root.triggerSettle() }
  }

  onSurfaceRootChanged: triggerSettle()
  onOwnScreenKeyChanged: triggerSettle()
  onScreensMapChanged: triggerSettle()
  onShowButtonOnChanged: triggerSettle()

  Component.onCompleted: triggerSettle()
  Component.onDestruction: {
    settleTimer.stop()
    restoreOnTeardown()
  }

  WidgetButton {
    id: button
    visible: root.showButton
    anchors.fill: parent
    bar: root.bar
    text: "󰘮"
    active: root.popupOpen
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        if (!root.popupOpen) {
          root.editingScreenKey = root.ownScreenKey
          root.applyNow()
        }
        root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(350))
    contentHeight: popup.fittedContentHeight(contentColumn.implicitHeight)

    Column {
      id: contentColumn
      width: parent.width
      spacing: Style.space(8)

      // Header
      RowLayout {
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: strings.t("title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
          Layout.fillWidth: true
          elide: Text.ElideRight
        }

        Text {
          textFormat: Text.PlainText
          text: strings.t("count").arg(Commons.I18n.formatNumber(root.totalShownCount()))
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }

      // Connected monitor switcher (shown when 1+ screens exist)
      RowLayout {
        width: parent.width
        spacing: Style.space(4)
        visible: root.connectedScreens.length > 0

        Repeater {
          model: root.connectedScreens

          delegate: Rectangle {
            id: screenTab
            required property var modelData
            readonly property bool selected: root.resolvedEditingKey === modelData.key
            readonly property bool customized: Model.isCustomProfile(Model.findScreenProfile(root.screensMap, modelData.screen).profile)

            Layout.fillWidth: true
            height: Style.space(26)
            radius: Style.spacing.labelGap
            color: selected ? Style.selectedAccentFill : (screenHover.hovered ? Style.hoverFill : Style.normalFill)

            HoverHandler { id: screenHover }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.editingScreenKey = screenTab.modelData.key
            }

            RowLayout {
              anchors.centerIn: parent
              spacing: Style.space(4)

              Text {
                textFormat: Text.PlainText
                text: Model.INTERNAL_OUTPUT.test(screenTab.modelData.name) ? "󰌢" : "󰍹"
                color: screenTab.selected ? Commons.Color.accent : Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                textFormat: Text.PlainText
                text: screenTab.modelData.label + (screenTab.customized ? " •" : "")
                color: screenTab.selected ? Commons.Color.accent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: screenTab.selected
                elide: Text.ElideRight
              }
            }
          }
        }
      }

      // Mode toggle for selected monitor: Mirror main vs Custom layout
      RowLayout {
        width: parent.width
        spacing: Style.space(4)

        Rectangle {
          Layout.fillWidth: true
          height: Style.space(26)
          radius: Style.spacing.labelGap
          color: !root.editingIsCustom ? Style.selectedAccentFill : (mirrorModeHover.hovered ? Style.hoverFill : Style.normalFill)

          HoverHandler { id: mirrorModeHover }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.setScreenMode(root.editingProfileMatch.key || root.resolvedEditingKey, "mirror")
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: strings.t("mode.mirror")
            color: !root.editingIsCustom ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: !root.editingIsCustom
          }
        }

        Rectangle {
          Layout.fillWidth: true
          height: Style.space(26)
          radius: Style.spacing.labelGap
          color: root.editingIsCustom ? Style.selectedAccentFill : (customModeHover.hovered ? Style.hoverFill : Style.normalFill)

          HoverHandler { id: customModeHover }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.setScreenMode(root.editingProfileMatch.key || root.resolvedEditingKey, "custom")
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: strings.t("mode.custom")
            color: root.editingIsCustom ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: root.editingIsCustom
          }
        }
      }

      // Mirror mode explanation
      Text {
        textFormat: Text.PlainText
        visible: !root.editingIsCustom
        width: parent.width
        wrapMode: Text.Wrap
        text: strings.t("mirror.hint")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        topPadding: Style.space(4)
        bottomPadding: Style.space(4)
      }

      // 5 section tabs (shown only in Custom layout mode)
      RowLayout {
        visible: root.editingIsCustom
        width: parent.width
        spacing: Style.space(4)

        Repeater {
          model: Model.SECTIONS

          delegate: Rectangle {
            id: tabBtn
            required property string modelData
            readonly property bool selected: root.activeSection === modelData
            readonly property int tabCount: root.widgetsInSection(modelData).length

            Layout.fillWidth: true
            height: Style.space(26)
            radius: Style.spacing.labelGap
            color: selected ? Style.selectedAccentFill : (tabHover.hovered ? Style.hoverFill : Style.normalFill)

            HoverHandler { id: tabHover }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.activeSection = tabBtn.modelData
            }

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: strings.t("tab." + tabBtn.modelData) + (tabBtn.tabCount > 0 ? " " + Commons.I18n.formatNumber(tabBtn.tabCount) : "")
              color: tabBtn.selected ? Commons.Color.accent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: tabBtn.selected
            }
          }
        }
      }

      // Scrollable section editor (shown only in Custom layout mode)
      Flickable {
        id: listFlick
        visible: root.editingIsCustom
        width: parent.width
        height: root.editingIsCustom ? Math.min(listColumn.implicitHeight, Style.space(340)) : 0
        contentWidth: width
        contentHeight: listColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        Column {
          id: listColumn
          width: listFlick.width
          spacing: Style.space(4)

          readonly property var activeRows: root.widgetsInSection(root.activeSection)
          readonly property var hiddenRows: root.hiddenWidgets()
          readonly property int activeSecIndex: Model.SECTIONS.indexOf(root.activeSection)

          Text {
            textFormat: Text.PlainText
            visible: listColumn.activeRows.length === 0
            width: listColumn.width
            text: strings.t("heading.emptySection")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            topPadding: Style.space(4)
            bottomPadding: Style.space(4)
          }

          Repeater {
            model: listColumn.activeRows

            delegate: Rectangle {
              id: activeRow
              required property var modelData
              required property int index

              width: listColumn.width
              height: Style.space(28)
              radius: Style.spacing.labelGap
              color: activeRowHover.hovered ? Style.hoverFill : Style.normalFill

              HoverHandler { id: activeRowHover }

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(4)
                spacing: Style.space(3)

                Text {
                  textFormat: Text.PlainText
                  text: activeRow.modelData.label
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  Layout.fillWidth: true
                  elide: Text.ElideRight
                }

                // Reorder earlier
                Rectangle {
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: Style.spacing.labelGap
                  color: upHover.hovered && activeRow.index > 0 ? Style.hoverFill : "transparent"
                  opacity: activeRow.index > 0 ? 1.0 : 0.28
                  HoverHandler { id: upHover }
                  MouseArea {
                    anchors.fill: parent
                    enabled: activeRow.index > 0
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.saveEditingLayout(Model.moveWidgetWithinSection(root.editingLayout, activeRow.modelData.id, root.activeSection, -1, root.moduleName))
                  }
                  Text {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: "↑"
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                // Reorder later
                Rectangle {
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: Style.spacing.labelGap
                  color: downHover.hovered && activeRow.index < listColumn.activeRows.length - 1 ? Style.hoverFill : "transparent"
                  opacity: activeRow.index < listColumn.activeRows.length - 1 ? 1.0 : 0.28
                  HoverHandler { id: downHover }
                  MouseArea {
                    anchors.fill: parent
                    enabled: activeRow.index < listColumn.activeRows.length - 1
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.saveEditingLayout(Model.moveWidgetWithinSection(root.editingLayout, activeRow.modelData.id, root.activeSection, 1, root.moduleName))
                  }
                  Text {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: "↓"
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                // Shift to previous section
                Rectangle {
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: Style.spacing.labelGap
                  color: prevSecHover.hovered && listColumn.activeSecIndex > 0 ? Style.hoverFill : "transparent"
                  opacity: listColumn.activeSecIndex > 0 ? 1.0 : 0.28
                  HoverHandler { id: prevSecHover }
                  MouseArea {
                    anchors.fill: parent
                    enabled: listColumn.activeSecIndex > 0
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.saveEditingLayout(Model.shiftWidgetSection(root.editingLayout, activeRow.modelData.id, root.activeSection, -1, root.moduleName))
                  }
                  Text {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: "◀"
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }

                // Shift to next section
                Rectangle {
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: Style.spacing.labelGap
                  color: nextSecHover.hovered && listColumn.activeSecIndex < Model.SECTIONS.length - 1 ? Style.hoverFill : "transparent"
                  opacity: listColumn.activeSecIndex < Model.SECTIONS.length - 1 ? 1.0 : 0.28
                  HoverHandler { id: nextSecHover }
                  MouseArea {
                    anchors.fill: parent
                    enabled: listColumn.activeSecIndex < Model.SECTIONS.length - 1
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.saveEditingLayout(Model.shiftWidgetSection(root.editingLayout, activeRow.modelData.id, root.activeSection, 1, root.moduleName))
                  }
                  Text {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: "▶"
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }

                // Hide on this monitor
                Rectangle {
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: Style.spacing.labelGap
                  color: hideHover.hovered ? Style.hoverFill : "transparent"
                  HoverHandler { id: hideHover }
                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.saveEditingLayout(Model.removeWidget(root.editingLayout, activeRow.modelData.id, root.moduleName))
                  }
                  Text {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: "×"
                    color: Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                  }
                }
              }
            }
          }

          Rectangle {
            width: listColumn.width
            height: 1
            color: Style.normalBorderColor
            opacity: 0.5
          }

          Text {
            textFormat: Text.PlainText
            width: listColumn.width
            text: listColumn.hiddenRows.length > 0 ? strings.t("heading.hidden") : strings.t("heading.allShown")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            topPadding: Style.space(2)
            bottomPadding: Style.space(2)
          }

          Repeater {
            model: listColumn.hiddenRows

            delegate: Rectangle {
              id: hiddenRow
              required property var modelData

              width: listColumn.width
              height: Style.space(26)
              radius: Style.spacing.labelGap
              color: hiddenHover.hovered ? Style.hoverFill : "transparent"

              HoverHandler { id: hiddenHover }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.saveEditingLayout(Model.addWidgetToSection(root.editingLayout, hiddenRow.modelData.id, root.activeSection, root.moduleName))
              }

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(8)

                Text {
                  textFormat: Text.PlainText
                  text: "+"
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  font.bold: true
                }

                Text {
                  textFormat: Text.PlainText
                  text: hiddenRow.modelData.label
                  color: Commons.Color.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  Layout.fillWidth: true
                  elide: Text.ElideRight
                }
              }
            }
          }
        }
      }

      // Footer actions
      RowLayout {
        width: parent.width
        spacing: Style.space(4)

        Rectangle {
          visible: root.editingIsCustom
          Layout.fillWidth: true
          height: Style.space(26)
          radius: Style.spacing.labelGap
          color: compactHover.hovered ? Style.hoverFill : Style.normalFill

          HoverHandler { id: compactHover }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.applyCompactPreset()
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: strings.t("action.compact")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        Rectangle {
          visible: root.editingIsCustom
          Layout.fillWidth: true
          height: Style.space(26)
          radius: Style.spacing.labelGap
          color: copyHover.hovered ? Style.hoverFill : Style.normalFill

          HoverHandler { id: copyHover }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.copyFromMainBar()
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: strings.t("action.copyMain")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        Rectangle {
          Layout.fillWidth: true
          height: Style.space(26)
          radius: Style.spacing.labelGap
          color: btnModeHover.hovered ? Style.hoverFill : Style.normalFill

          HoverHandler { id: btnModeHover }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleButtonMode()
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: root.showButtonOn === "all" ? strings.t("action.buttonMode.all") : strings.t("action.buttonMode.customized")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
