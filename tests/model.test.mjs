import test from "node:test"
import assert from "node:assert/strict"
import { createRequire } from "node:module"

const require = createRequire(import.meta.url)
const Model = require("../Model.js")

const SELF = "dbk.barsplit"

test("screenKey uses connector for internal displays and model+serial for external displays", () => {
  assert.equal(Model.screenKey({ name: "eDP-1", model: "0x07C6", serialNumber: "" }), "eDP-1")
  assert.equal(Model.screenKey({ name: "LVDS-1", model: "Panel" }), "LVDS-1")
  assert.equal(
    Model.screenKey({ name: "DP-1", model: "DELL P2721Q", serialNumber: "121YD73" }),
    "DELL P2721Q 121YD73"
  )
  // Connector renumbering (DP-1 -> DP-2) produces the exact same key.
  assert.equal(
    Model.screenKey({ name: "DP-2", model: "DELL P2721Q", serialNumber: "121YD73" }),
    "DELL P2721Q 121YD73"
  )
  // Fallback when serial/model are absent.
  assert.equal(Model.screenKey({ name: "HDMI-A-1", model: "ASUS VG289", serialNumber: "" }), "ASUS VG289")
  assert.equal(Model.screenKey({ name: "HDMI-A-1", model: "", serialNumber: "" }), "HDMI-A-1")
  assert.equal(Model.screenKey(null), "")
})

test("sanitizeText strips control characters and caps length", () => {
  assert.equal(Model.sanitizeText("  Hello\n\tWorld\x07  ", 64), "Hello World")
  const longText = "a".repeat(80)
  assert.equal(Model.sanitizeText(longText, 20).length, 20)
  assert.ok(Model.sanitizeText(longText, 20).endsWith("…"))
})

test("findScreenProfile matches stable key, then connector name, then model", () => {
  const dell = { name: "DP-2", model: "DELL P2721Q", serialNumber: "121YD73" }
  const customA = { mode: "custom", layout: Model.emptyLayout() }
  const customB = { mode: "custom", layout: { left: ["omarchy.menu"] } }

  // Exact model+serial match wins over connector.
  const hit1 = Model.findScreenProfile({ "DELL P2721Q 121YD73": customA, "DP-2": customB }, dell)
  assert.equal(hit1.key, "DELL P2721Q 121YD73")
  assert.equal(hit1.profile, customA)

  // Hand-edited connector fallback works when stable key is absent.
  const hit2 = Model.findScreenProfile({ "DP-2": customB }, dell)
  assert.equal(hit2.key, "DP-2")
  assert.equal(hit2.profile, customB)

  // Model-only fallback works too.
  const hit3 = Model.findScreenProfile({ "DELL P2721Q": customA }, dell)
  assert.equal(hit3.key, "DELL P2721Q")
  assert.equal(hit3.profile, customA)

  // Unconfigured monitor returns its stable key with null profile.
  const miss = Model.findScreenProfile({}, dell)
  assert.equal(miss.key, "DELL P2721Q 121YD73")
  assert.equal(miss.profile, null)
})

test("shouldShowButton handles bootstrap, customized-only, all, and offscreen preview", () => {
  // Offscreen preview (empty screenName) always shows button.
  assert.equal(Model.shouldShowButton("customized", false, true, ""), true)
  // First-run bootstrap: no custom screens yet -> show everywhere so user can configure.
  assert.equal(Model.shouldShowButton("customized", false, false, "DP-1"), true)
  // Customized-only once at least one screen is customized.
  assert.equal(Model.shouldShowButton("customized", true, true, "eDP-1"), true)
  assert.equal(Model.shouldShowButton("customized", false, true, "DP-1"), false)
  // All screens mode.
  assert.equal(Model.shouldShowButton("all", false, true, "DP-1"), true)
})

test("normalizeLayout strips selfId, deduplicates across sections, and tolerates malformed input", () => {
  const norm = Model.normalizeLayout(
    {
      left: ["omarchy.menu", "omarchy.menu", SELF, ""],
      centerBegin: ["omarchy.menu", "dbk.omtime"],
      center: ["tmn73.calendar"],
      centerEnd: ["diegohades.apple-music", "dbk.omtime"],
      right: [null, 42, "omarchy.power"]
    },
    SELF
  )
  assert.deepEqual(norm, {
    left: ["omarchy.menu"],
    centerBegin: ["dbk.omtime"],
    center: ["tmn73.calendar"],
    centerEnd: ["diegohades.apple-music"],
    right: ["42", "omarchy.power"]
  })
  assert.deepEqual(Model.normalizeLayout(null, SELF), Model.emptyLayout())
})

test("extractGlobalLayout handles both string and object layout entries", () => {
  const extracted = Model.extractGlobalLayout(
    {
      left: ["omarchy.menu", { id: "omarchy.workspaces" }],
      center: [{ id: "omarchy.clock", format: "HH:mm" }],
      right: [{ id: "omarchy.power" }, { id: SELF }]
    },
    SELF
  )
  assert.deepEqual(extracted, {
    left: ["omarchy.menu", "omarchy.workspaces"],
    centerBegin: [],
    center: ["omarchy.clock"],
    centerEnd: [],
    right: ["omarchy.power"]
  })
})

test("buildCompactPreset selects essential stock and common replacement widgets", () => {
  const global = {
    left: ["omarchy.menu", "ben.omagic", "tornikegomareli.spaces"],
    centerBegin: ["davedes.omcontrol", "omarchy.indicators"],
    center: ["tmn73.calendar"],
    centerEnd: ["omarchy.elsewhen", "omarchy.weather", "mn.markets"],
    right: [
      "crmne.todoist",
      "omarchy.network",
      "ssupt.audio-control",
      "diegohades.apple-music",
      "omarchy.power",
      "superwhisper.pods",
      "ssupt.bluetooth-audio"
    ]
  }
  const available = [
    ...global.left,
    ...global.centerBegin,
    ...global.center,
    ...global.centerEnd,
    ...global.right
  ]
  const compact = Model.buildCompactPreset(global, available, SELF)
  assert.deepEqual(compact.left, ["omarchy.menu", "tornikegomareli.spaces"])
  assert.deepEqual(compact.centerBegin, ["omarchy.indicators"])
  assert.deepEqual(compact.center, ["tmn73.calendar"])
  assert.deepEqual(compact.centerEnd, [])
  assert.ok(compact.right.includes("omarchy.network"))
  assert.ok(compact.right.includes("ssupt.audio-control"))
  assert.ok(compact.right.includes("omarchy.power"))
  assert.ok(compact.right.includes("superwhisper.pods"))
  assert.ok(compact.right.includes("ssupt.bluetooth-audio"))
  assert.ok(!compact.right.includes("crmne.todoist"))
  assert.ok(!compact.centerEnd.includes("mn.markets"))
})

test("buildCompactPreset falls back gracefully for unknown custom widget IDs", () => {
  const global = {
    left: ["custom.a", "custom.b", "custom.c"],
    centerBegin: [],
    center: ["custom.mid", "custom.mid2"],
    centerEnd: [],
    right: ["custom.r1", "custom.r2", "custom.r3", "custom.r4"]
  }
  const available = ["custom.a", "custom.b", "custom.c", "custom.mid", "custom.mid2", "custom.r1", "custom.r2", "custom.r3", "custom.r4"]
  const compact = Model.buildCompactPreset(global, available, SELF)
  assert.deepEqual(compact.left, ["custom.a", "custom.b"])
  assert.deepEqual(compact.center, ["custom.mid"])
  assert.deepEqual(compact.right, ["custom.r2", "custom.r3", "custom.r4"])
})

test("layout mutations add, remove, reorder, and shift sections cleanly", () => {
  let layout = {
    left: ["a", "b"],
    centerBegin: [],
    center: ["c"],
    centerEnd: [],
    right: ["d", "e"]
  }

  // Reorder within section
  layout = Model.moveWidgetWithinSection(layout, "b", "left", -1, SELF)
  assert.deepEqual(layout.left, ["b", "a"])
  // Clamp at boundary
  layout = Model.moveWidgetWithinSection(layout, "b", "left", -1, SELF)
  assert.deepEqual(layout.left, ["b", "a"])

  // Shift across sections rightwards -> unshifts into next section
  layout = Model.shiftWidgetSection(layout, "a", "left", 1, SELF)
  assert.deepEqual(layout.left, ["b"])
  assert.deepEqual(layout.centerBegin, ["a"])

  // Shift across sections leftwards -> pushes into previous section
  layout = Model.shiftWidgetSection(layout, "d", "right", -1, SELF)
  assert.deepEqual(layout.centerEnd, ["d"])
  assert.deepEqual(layout.right, ["e"])

  // Adding a widget already in another section moves it without duplicating
  layout = Model.addWidgetToSection(layout, "d", "left", SELF)
  assert.deepEqual(layout.centerEnd, [])
  assert.deepEqual(layout.left, ["b", "d"])

  // Cannot add selfId
  layout = Model.addWidgetToSection(layout, SELF, "left", SELF)
  assert.ok(!layout.left.includes(SELF))

  // Remove widget
  layout = Model.removeWidget(layout, "d", SELF)
  assert.deepEqual(layout.left, ["b"])
})

test("planSectionKeys executes glitch-free two-phase moves without double-claiming keys", () => {
  const current = {
    left: ["omarchy.menu#1"],
    centerBegin: [],
    center: ["tmn73.calendar#1"],
    centerEnd: [],
    right: ["diegohades.apple-music#1", "omarchy.power#1", `${SELF}#1`]
  }
  const target = {
    left: ["omarchy.menu"],
    centerBegin: [],
    center: ["tmn73.calendar"],
    centerEnd: ["diegohades.apple-music"],
    right: ["omarchy.power", "nonexistent.widget"]
  }
  const poolById = {
    "omarchy.menu": ["omarchy.menu#1"],
    "tmn73.calendar": ["tmn73.calendar#1"],
    "diegohades.apple-music": ["diegohades.apple-music#1"],
    "omarchy.power": ["omarchy.power#1"],
    [SELF]: [`${SELF}#1`]
  }

  const { phase1, phase2 } = Model.planSectionKeys(current, target, poolById, SELF, true)

  // Phase 1 removes apple-music from right before phase 2 adds it to centerEnd.
  assert.deepEqual(phase1.right, ["omarchy.power#1", `${SELF}#1`])
  assert.deepEqual(phase1.centerEnd, [])

  // Phase 2 places apple-music in centerEnd, skips nonexistent.widget, keeps self at end of right.
  assert.deepEqual(phase2.centerEnd, ["diegohades.apple-music#1"])
  assert.deepEqual(phase2.right, ["omarchy.power#1", `${SELF}#1`])

  // Verify no key ever appears in more than one section in either phase.
  for (const phase of [phase1, phase2]) {
    const all = Model.SECTIONS.flatMap((s) => phase[s])
    assert.equal(new Set(all).size, all.length)
  }
})

test("planRestoreKeys restores all widgets back to global bar.layout", () => {
  const current = {
    left: ["omarchy.menu#1"],
    centerBegin: [],
    center: ["tmn73.calendar#1"],
    centerEnd: ["diegohades.apple-music#1"],
    right: ["omarchy.power#1", `${SELF}#1`]
  }
  const globalCfg = {
    left: [{ id: "omarchy.menu" }, { id: "ben.omagic" }],
    centerBegin: [],
    center: [{ id: "tmn73.calendar" }],
    centerEnd: [],
    right: [{ id: "omarchy.power" }, { id: "diegohades.apple-music" }, { id: SELF }]
  }
  const poolById = {
    "omarchy.menu": ["omarchy.menu#1"],
    "ben.omagic": ["ben.omagic#1"],
    "tmn73.calendar": ["tmn73.calendar#1"],
    "diegohades.apple-music": ["diegohades.apple-music#1"],
    "omarchy.power": ["omarchy.power#1"],
    [SELF]: [`${SELF}#1`]
  }

  const { phase1, phase2 } = Model.planRestoreKeys(current, globalCfg, poolById, SELF)
  assert.deepEqual(phase1.centerEnd, [])
  assert.deepEqual(phase2.left, ["omarchy.menu#1", "ben.omagic#1"])
  assert.deepEqual(phase2.centerEnd, [])
  assert.deepEqual(phase2.right, ["omarchy.power#1", "diegohades.apple-music#1", `${SELF}#1`])
})

test("friendlyName formats IDs and special acronyms cleanly", () => {
  assert.equal(Model.friendlyName("diegohades.apple-music"), "Apple Music")
  assert.equal(Model.friendlyName("losokos.cve-ai-defense"), "CVE AI Defense")
  assert.equal(Model.friendlyName("io.weirdware.blueferry"), "BlueFerry")
  assert.equal(Model.friendlyName("dbk.barsplit"), "BarSplit")
  assert.equal(Model.friendlyName("omarchy.mv7plus"), "MV7+")
})
