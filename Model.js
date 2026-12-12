// Pure layout and screen-profile model for BarSplit (dbk.barsplit).
// Shared between BarWidget.qml (QML JS) and tests/model.test.mjs (Node.js).

var SECTIONS = ["left", "centerBegin", "center", "centerEnd", "right"]
var INTERNAL_OUTPUT = /^(eDP|LVDS|DSI)(-[0-9]+)?$/i

function isPlainObject(value) {
  return !!value && typeof value === "object" && !Array.isArray(value)
}

function sanitizeText(value, maxLen) {
  var limit = maxLen > 0 ? maxLen : 64
  var clean = String(value === undefined || value === null ? "" : value)
    .replace(/[\u0000-\u001F\u007F]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
  if (clean.length > limit) clean = clean.slice(0, limit - 1).trim() + "…"
  return clean
}

// Stable per-monitor identifier:
// - Internal laptop panels use their connector name (e.g. "eDP-1").
// - External monitors use "Model Serial" (falling back to Model, then connector)
//   so DisplayPort/HDMI replugs that renumber DP-1 -> DP-2 keep their profile.
function screenKey(screen) {
  if (!screen) return ""
  var name = sanitizeText(screen.name, 48)
  if (name === "") return ""
  if (INTERNAL_OUTPUT.test(name)) return name
  var model = sanitizeText(screen.model, 48).replace(/,/g, " ")
  var serial = sanitizeText(screen.serialNumber, 48).replace(/,/g, " ")
  var combined = (model + " " + serial).replace(/\s+/g, " ").trim()
  return combined !== "" ? combined : name
}

function screenLabel(screen) {
  if (!screen) return ""
  var name = sanitizeText(screen.name, 32)
  if (INTERNAL_OUTPUT.test(name)) return name
  var model = sanitizeText(screen.model, 28)
  return model !== "" ? model : name
}

function findScreenProfile(screensMap, screen) {
  var key = screenKey(screen)
  if (!isPlainObject(screensMap) || !screen) return { key: key, profile: null }
  if (key && isPlainObject(screensMap[key])) return { key: key, profile: screensMap[key] }
  var name = sanitizeText(screen.name, 48)
  if (name && isPlainObject(screensMap[name])) return { key: name, profile: screensMap[name] }
  var model = sanitizeText(screen.model, 48)
  if (model && isPlainObject(screensMap[model])) return { key: model, profile: screensMap[model] }
  return { key: key, profile: null }
}

function isCustomProfile(profile) {
  return isPlainObject(profile) && String(profile.mode || "") === "custom"
}

function hasAnyCustomScreen(screensMap) {
  if (!isPlainObject(screensMap)) return false
  var keys = Object.keys(screensMap)
  for (var i = 0; i < keys.length; i++) {
    if (isCustomProfile(screensMap[keys[i]])) return true
  }
  return false
}

function normalizeButtonMode(value) {
  return String(value || "").trim().toLowerCase() === "all" ? "all" : "customized"
}

function shouldShowButton(showButtonOn, isCustomizedScreen, anyCustomScreen, screenName) {
  // Offscreen preview / unknown screen always renders the button so previews work.
  if (!screenName) return true
  if (normalizeButtonMode(showButtonOn) === "all") return true
  // First-run bootstrap: show everywhere until at least one screen is customized.
  if (!anyCustomScreen) return true
  return !!isCustomizedScreen
}

function emptyLayout() {
  return { left: [], centerBegin: [], center: [], centerEnd: [], right: [] }
}

function normalizeLayout(raw, selfId) {
  var self = String(selfId || "")
  var src = isPlainObject(raw) ? raw : {}
  var seen = Object.create(null)
  var out = emptyLayout()
  for (var s = 0; s < SECTIONS.length; s++) {
    var sec = SECTIONS[s]
    var list = Array.isArray(src[sec]) ? src[sec] : []
    var clean = []
    for (var i = 0; i < list.length; i++) {
      var id = sanitizeText(list[i], 128)
      if (!id || id === self || seen[id]) continue
      seen[id] = true
      clean.push(id)
    }
    out[sec] = clean
  }
  return out
}

function cloneLayout(layout) {
  var out = emptyLayout()
  if (!isPlainObject(layout)) return out
  for (var s = 0; s < SECTIONS.length; s++) {
    var sec = SECTIONS[s]
    out[sec] = Array.isArray(layout[sec]) ? layout[sec].slice() : []
  }
  return out
}

function entryId(entry) {
  if (typeof entry === "string") return sanitizeText(entry, 128)
  if (isPlainObject(entry) && entry.id !== undefined && entry.id !== null)
    return sanitizeText(entry.id, 128)
  return ""
}

function extractGlobalLayout(barLayoutConfig, selfId) {
  var raw = emptyLayout()
  if (!isPlainObject(barLayoutConfig)) return raw
  for (var s = 0; s < SECTIONS.length; s++) {
    var sec = SECTIONS[s]
    var entries = Array.isArray(barLayoutConfig[sec]) ? barLayoutConfig[sec] : []
    var ids = []
    for (var i = 0; i < entries.length; i++) {
      var id = entryId(entries[i])
      if (id) ids.push(id)
    }
    raw[sec] = ids
  }
  return normalizeLayout(raw, selfId)
}

// Build a sensible compact preset for any Omarchy user using only widgets
// actually present in their bar.layout.
function buildCompactPreset(globalLayout, availableIds, selfId) {
  var avail = Object.create(null)
  var list = Array.isArray(availableIds) ? availableIds : []
  for (var i = 0; i < list.length; i++) {
    var aid = sanitizeText(list[i], 128)
    if (aid && aid !== selfId) avail[aid] = true
  }

  var patterns = {
    left: [
      /^omarchy\.menu$/,
      /\.menu$/,
      /^omarchy\.workspaces$/,
      /\.workspaces$/,
      /\.spaces$/
    ],
    centerBegin: [
      /^omarchy\.indicators$/
    ],
    center: [
      /^omarchy\.clock$/,
      /\.clock$/,
      /\.calendar$/
    ],
    centerEnd: [],
    right: [
      /^omarchy\.system-update$/,
      /^omarchy\.network$/,
      /\.network$/,
      /^omarchy\.audio$/,
      /\.audio-control$/,
      /^omarchy\.bluetooth$/,
      /\.bluetooth-audio$/,
      /^superwhisper\.pods$/,
      /^omarchy\.power$/,
      /^omarchy\.battery$/,
      /^omarchy\.tray$/
    ]
  }

  var out = emptyLayout()
  var used = Object.create(null)

  // First pass: preserve original section ordering for matched essential widgets
  // when they already sit in their preferred section, or place by preset section.
  var allInOrder = []
  var normGlobal = normalizeLayout(globalLayout, selfId)
  for (var s = 0; s < SECTIONS.length; s++) {
    var secList = normGlobal[SECTIONS[s]]
    for (var j = 0; j < secList.length; j++) {
      if (avail[secList[j]]) allInOrder.push(secList[j])
    }
  }
  for (var k = 0; k < list.length; k++) {
    var lid = sanitizeText(list[k], 128)
    if (avail[lid] && allInOrder.indexOf(lid) === -1) allInOrder.push(lid)
  }

  for (var s2 = 0; s2 < SECTIONS.length; s2++) {
    var sec = SECTIONS[s2]
    var pats = patterns[sec]
    for (var p = 0; p < pats.length; p++) {
      var rx = pats[p]
      for (var w = 0; w < allInOrder.length; w++) {
        var wid = allInOrder[w]
        if (used[wid] || !rx.test(wid)) continue
        used[wid] = true
        out[sec].push(wid)
      }
    }
  }

  // Fallback if the user has completely custom widget IDs and nothing matched:
  // keep the first 2 left, 1 center, and last 3 right from globalLayout.
  var total = 0
  for (var c = 0; c < SECTIONS.length; c++) total += out[SECTIONS[c]].length
  if (total === 0) {
    out.left = normGlobal.left.filter(function(id) { return !!avail[id] }).slice(0, 2)
    out.center = normGlobal.center.filter(function(id) { return !!avail[id] }).slice(0, 1)
    var rAvail = normGlobal.right.filter(function(id) { return !!avail[id] })
    out.right = rAvail.slice(Math.max(0, rAvail.length - 3))
  }

  return normalizeLayout(out, selfId)
}

function friendlyName(id) {
  var raw = sanitizeText(id, 128)
  if (!raw) return ""
  var shortName = raw.indexOf(".") !== -1 ? raw.slice(raw.lastIndexOf(".") + 1) : raw
  var parts = shortName.replace(/[_-]+/g, " ").trim().split(/\s+/)
  var special = {
    cve: "CVE",
    ai: "AI",
    vpn: "VPN",
    cpu: "CPU",
    gpu: "GPU",
    usb: "USB",
    mv7plus: "MV7+",
    blueferry: "BlueFerry",
    omtime: "Omtime",
    omamail: "Omamail",
    omaplug: "Omaplug",
    omcontrol: "OmaControl",
    omadoctor: "OmaDoctor",
    omagic: "Omagic",
    barsplit: "BarSplit"
  }
  var titled = []
  for (var i = 0; i < parts.length; i++) {
    var word = parts[i]
    if (!word) continue
    var lower = word.toLowerCase()
    if (special[lower]) titled.push(special[lower])
    else titled.push(word.charAt(0).toUpperCase() + word.slice(1))
  }
  return titled.join(" ") || raw
}

function addWidgetToSection(layout, id, section, selfId) {
  var cleanId = sanitizeText(id, 128)
  if (!cleanId || cleanId === selfId || SECTIONS.indexOf(section) === -1)
    return normalizeLayout(layout, selfId)
  var next = normalizeLayout(layout, selfId)
  for (var s = 0; s < SECTIONS.length; s++) {
    var list = next[SECTIONS[s]]
    var idx = list.indexOf(cleanId)
    if (idx !== -1) list.splice(idx, 1)
  }
  next[section].push(cleanId)
  return next
}

function removeWidget(layout, id, selfId) {
  var cleanId = sanitizeText(id, 128)
  var next = normalizeLayout(layout, selfId)
  for (var s = 0; s < SECTIONS.length; s++) {
    var list = next[SECTIONS[s]]
    var idx = list.indexOf(cleanId)
    if (idx !== -1) list.splice(idx, 1)
  }
  return next
}

function moveWidgetWithinSection(layout, id, section, delta, selfId) {
  var cleanId = sanitizeText(id, 128)
  if (SECTIONS.indexOf(section) === -1) return normalizeLayout(layout, selfId)
  var next = normalizeLayout(layout, selfId)
  var list = next[section]
  var idx = list.indexOf(cleanId)
  if (idx === -1) return next
  var target = idx + Number(delta)
  if (target < 0 || target >= list.length) return next
  list.splice(idx, 1)
  list.splice(target, 0, cleanId)
  return next
}

function shiftWidgetSection(layout, id, section, delta, selfId) {
  var cleanId = sanitizeText(id, 128)
  var secIdx = SECTIONS.indexOf(section)
  if (secIdx === -1) return normalizeLayout(layout, selfId)
  var nextSecIdx = secIdx + Number(delta)
  if (nextSecIdx < 0 || nextSecIdx >= SECTIONS.length) return normalizeLayout(layout, selfId)
  var nextSec = SECTIONS[nextSecIdx]
  var next = normalizeLayout(layout, selfId)
  var fromList = next[section]
  var idx = fromList.indexOf(cleanId)
  if (idx === -1) return next
  fromList.splice(idx, 1)
  if (delta > 0) next[nextSec].unshift(cleanId)
  else next[nextSec].push(cleanId)
  return next
}

function arraysEqual(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false
  for (var i = 0; i < a.length; i++) if (a[i] !== b[i]) return false
  return true
}

function buildTwoPhase(currentKeysBySection, targetBySection) {
  var phase1 = emptyLayout()
  var phase2 = emptyLayout()
  for (var s = 0; s < SECTIONS.length; s++) {
    var sec = SECTIONS[s]
    var cur = Array.isArray(currentKeysBySection && currentKeysBySection[sec])
      ? currentKeysBySection[sec] : []
    var dst = Array.isArray(targetBySection && targetBySection[sec])
      ? targetBySection[sec] : []
    phase1[sec] = cur.filter(function(k) { return dst.indexOf(k) !== -1 })
    phase2[sec] = dst.slice()
  }
  return { phase1: phase1, phase2: phase2 }
}

// Resolve a 5-section widget-ID layout against poolById ({ widgetId: [key, ...] })
// into a glitch-free two-phase key assignment for a monitor's 5 ModuleLists.
function planSectionKeys(currentKeysBySection, targetLayout, poolById, selfId, includeSelf) {
  var norm = normalizeLayout(targetLayout, selfId)
  var byId = isPlainObject(poolById) ? poolById : {}
  var used = Object.create(null)
  var target = emptyLayout()

  for (var s = 0; s < SECTIONS.length; s++) {
    var sec = SECTIONS[s]
    var wanted = norm[sec]
    var keys = []
    for (var i = 0; i < wanted.length; i++) {
      var poolKeys = byId[wanted[i]]
      if (!Array.isArray(poolKeys)) continue
      for (var p = 0; p < poolKeys.length; p++) {
        var k = poolKeys[p]
        if (!used[k]) {
          used[k] = true
          keys.push(k)
          break
        }
      }
    }
    target[sec] = keys
  }

  // Always keep our own widget mounted on right so the instance stays alive.
  if (includeSelf && selfId && Array.isArray(byId[selfId])) {
    var selfKeys = byId[selfId]
    for (var sk = 0; sk < selfKeys.length; sk++) {
      if (!used[selfKeys[sk]]) {
        used[selfKeys[sk]] = true
        target.right.push(selfKeys[sk])
      }
    }
  }

  return buildTwoPhase(currentKeysBySection, target)
}

// Plan a clean restore of all 5 ModuleLists back to the global bar.layoutConfig.
function planRestoreKeys(currentKeysBySection, barLayoutConfig, poolById, selfId) {
  var byId = isPlainObject(poolById) ? poolById : {}
  var used = Object.create(null)
  var target = emptyLayout()

  for (var s = 0; s < SECTIONS.length; s++) {
    var sec = SECTIONS[s]
    var entries = isPlainObject(barLayoutConfig) && Array.isArray(barLayoutConfig[sec])
      ? barLayoutConfig[sec] : []
    var keys = []
    for (var i = 0; i < entries.length; i++) {
      var id = entryId(entries[i])
      var poolKeys = id ? byId[id] : null
      if (!Array.isArray(poolKeys)) continue
      for (var p = 0; p < poolKeys.length; p++) {
        var k = poolKeys[p]
        if (!used[k]) {
          used[k] = true
          keys.push(k)
          break
        }
      }
    }
    target[sec] = keys
  }

  // Ensure self key stays placed even if barLayoutConfig lagged.
  if (selfId && Array.isArray(byId[selfId])) {
    for (var sk = 0; sk < byId[selfId].length; sk++) {
      var selfKey = byId[selfId][sk]
      if (!used[selfKey]) {
        used[selfKey] = true
        target.right.push(selfKey)
      }
    }
  }

  return buildTwoPhase(currentKeysBySection, target)
}

if (typeof module !== "undefined") {
  module.exports = {
    SECTIONS: SECTIONS,
    INTERNAL_OUTPUT: INTERNAL_OUTPUT,
    isPlainObject: isPlainObject,
    sanitizeText: sanitizeText,
    screenKey: screenKey,
    screenLabel: screenLabel,
    findScreenProfile: findScreenProfile,
    isCustomProfile: isCustomProfile,
    hasAnyCustomScreen: hasAnyCustomScreen,
    normalizeButtonMode: normalizeButtonMode,
    shouldShowButton: shouldShowButton,
    emptyLayout: emptyLayout,
    normalizeLayout: normalizeLayout,
    cloneLayout: cloneLayout,
    entryId: entryId,
    extractGlobalLayout: extractGlobalLayout,
    buildCompactPreset: buildCompactPreset,
    friendlyName: friendlyName,
    addWidgetToSection: addWidgetToSection,
    removeWidget: removeWidget,
    moveWidgetWithinSection: moveWidgetWithinSection,
    shiftWidgetSection: shiftWidgetSection,
    arraysEqual: arraysEqual,
    planSectionKeys: planSectionKeys,
    planRestoreKeys: planRestoreKeys
  }
}
