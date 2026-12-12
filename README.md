<p align="center">
  <img src="assets/banner.png" alt="BarSplit — Per-monitor bar layouts for Omarchy" width="100%">
</p>

<p align="center">
  <a href="https://github.com/dbkbali/omarchy-barsplit/actions/workflows/ci.yml"><img src="https://github.com/dbkbali/omarchy-barsplit/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/Omarchy-4.6%2B-7aa2f7" alt="Omarchy 4.6+">
  <img src="https://img.shields.io/badge/kind-bar--widget-bb9af7" alt="kind: bar-widget">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-9ece6a" alt="MIT License"></a>
</p>

**Independent 5-section per-monitor bar layouts — running inside the stock Omarchy bar, with zero broken service widgets.**

Your 27-inch external display and your 14-inch laptop screen do not want the same 25 widgets. Omarchy renders one bar per monitor, all sharing a single `bar.layout`. **BarSplit** lets you tailor `Left`, `Left of Center`, `Center`, `Right of Center`, and `Right` independently for each display from a sleek bar popup — without replacing the Omarchy bar engine.

<p align="center">
  <img src="preview.png" alt="BarSplit dual-monitor bar layout and interactive popup editor" width="100%">
</p>

---

## Why BarSplit?

On **Omarchy 4.6+**, the shell enforces a security boundary for third-party replacement bars (`bar` plugins): replacement bars receive a service-less `PluginShellApi` (`pluginShellForBarEntry`) instead of full `serviceFor()` access. That means any replacement bar (such as `5bars` or `omarchy-monitor-bar`) breaks third-party widgets that talk to their own background service — like Todoist, Advanced Audio Control, Advanced Bluetooth Audio, Messaging, and similar service-backed plugins.

**BarSplit takes a completely different approach.** It runs as a plain `bar-widget` *inside* the trusted stock `omarchy.bar`, driving each customized monitor's five `ModuleList` containers through Omarchy's own `WidgetPool`.

| Feature | **BarSplit** | Replacement bars (`5bars`, etc.) | Drawers (`Pocket`) | Bar hiders (`Bar Screens`) |
| :--- | :---: | :---: | :---: | :---: |
| Runs inside the stock `omarchy.bar` | **Yes** | No (replaces/patches `Bar.qml`) | Yes | Yes |
| Service-backed widgets (`serviceFor()`) work on Omarchy 4.6+ | **Yes** | **Broken** (sandboxed) | Yes | Yes |
| Independent 5-section layouts per monitor | **Yes** | Yes | No (single-section hover drawer) | No (all-or-nothing hide) |
| Move widgets between Left / ◀ Ctr / Center / Ctr ▶ / Right per screen | **Yes** | Yes | No | No |
| Survives DisplayPort connector renumbering (`DP-1` → `DP-2`) | **Yes** | No (connector-keyed) | Yes | Yes |
| Zero upstream `Bar.qml` patch fragility | **Yes** | Patches/forks `Bar.qml` | Yes | Yes |

---

## Key Features

- **5-section independent layouts per monitor** — Put Apple Music right of center on your laptop, keep it on the far right on your 4K display, hide wide tickers/monitors on small screens, and keep your main display 100% full.
- **Interactive popup editor** — Click the compact `󰘮` icon right on the bar to:
  - Switch between connected monitors (`eDP-1`, external displays, etc.)
  - Toggle any monitor between **Mirror main** and **Custom layout** live (no shell restart)
  - Pick any section tab (`Left` | `◀ Ctr` | `Center` | `Ctr ▶` | `Right`)
  - Reorder (`↑` / `↓`), shift across sections (`◀` / `▶`), hide (`×`), or add (`+`) widgets with one click
  - Apply a smart **Compact preset** (auto-built from your installed widgets) or **Copy main**
- **Resilient monitor matching** — Internal laptop panels (`eDP-*`, `LVDS-*`, `DSI-*`) match by connector; external displays match by `model + serialNumber` so replugging a dock or DisplayPort cable never loses your layout.
- **Clean main display** — By default (`showButtonOn: "customized"`), the `󰘮` icon appears only on customized monitors so your primary display stays spotless (with automatic first-run visibility on all screens until you customize your first display, and a 1-click toggle in the popup footer).
- **Lightweight & safe** — Zero background processes, zero network access, zero idle timers, plain-text UI rendering, handles horizontal ↔ vertical bar moves, and cleanly restores your bar if disabled.

---

## Install

```bash
omarchy plugin add https://github.com/dbkbali/omarchy-barsplit.git --enable
```

Click the **`󰘮`** icon on your bar to customize any connected monitor. Changes apply immediately and are persisted in `~/.config/omarchy/shell.json`.

> **Tip:** On first install (before any monitor is customized), `󰘮` appears on all monitors so you can open it from anywhere. Once you enable **Custom layout** on a monitor (such as your laptop's `eDP-1`), the icon stays only on customized monitors by default — switch **Icon: custom screens / all screens** in the popup footer anytime.

### Hotkey

BarSplit implements Omarchy's panel toggle contract (`open`/`close`/`opened`), so you can bind a Hyprland shortcut in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + B", "BarSplit", { panel = "dbk.barsplit" })
```

Or toggle it from the CLI (or Omaplug's shortcut picker):

```bash
omarchy-shell shell toggle dbk.barsplit
```

### Requirements & Dependencies

- **Omarchy 4.6+** with the built-in Quickshell bar (`omarchy.bar`).
- **No external runtime dependencies** — pure QML and JavaScript running inside Omarchy's shell (no background daemons, no subprocesses, no network access).
- Node.js is only needed if you run the optional unit test suite (`./tests/run.sh`).

## Remove

```bash
omarchy plugin remove dbk.barsplit
```

Removing or disabling BarSplit cleanly restores all monitors to your standard `bar.layout`.

---

## Configuration

BarSplit stores its per-monitor layouts inline on its own entry in `~/.config/omarchy/shell.json` (so it survives reboots and Omarchy updates):

```json
{
  "id": "dbk.barsplit",
  "showButtonOn": "customized",
  "screens": {
    "eDP-1": {
      "mode": "custom",
      "layout": {
        "left": ["omarchy.menu", "omarchy.workspaces"],
        "centerBegin": ["omarchy.indicators"],
        "center": ["omarchy.clock"],
        "centerEnd": [],
        "right": [
          "omarchy.network",
          "omarchy.audio",
          "omarchy.bluetooth",
          "omarchy.power"
        ]
      }
    }
  }
}
```

| Key | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `showButtonOn` | `"customized"` \| `"all"` | `"customized"` | Whether to show the `󰘮` button only on monitors with a custom layout, or on every connected monitor. |
| `screens` | object | `{}` | Map of screen key (`eDP-1` for internal panels, `"Model Serial"` for external displays) to `{ mode: "custom", layout: { left, centerBegin, center, centerEnd, right } }`. |

Widgets inside the built-in `tray` drawer (`omarchy.tray`) are left untouched.

---

## How It Works

Each monitor surface in Omarchy's stock `Bar.qml` owns a `WidgetPool` (containing one `WidgetHost` per configured bar widget) and five `ModuleList` containers (`left`, `centerBegin`, `center`, `centerEnd`, `right`).

On any screen with `mode: "custom"`, BarSplit runs a glitch-free two-phase update on that monitor's `ModuleList.keys` arrays:
1. **Phase 1** drops keys leaving a section so no widget is ever claimed by two sections at once.
2. **Phase 2** assigns each section's exact ordered keys — Omarchy's `WidgetPool.claim()` hands existing widget instances straight into their new slots without rebuilding them, and unplaced widgets cleanly deactivate on that monitor while remaining active on your main display.

Because every widget stays inside the stock `omarchy.bar`, all hotkeys, IPC handlers, inline settings, and `shell.serviceFor()` lookups continue working normally.

---

## Testing

```bash
./tests/run.sh
```

Runs:
1. **Unit tests** (`node --test tests/model.test.mjs`) — screen key stability, fallback matching, button visibility bootstrap, layout normalization/deduplication, compact preset generation, section shifts, and two-phase `WidgetPool` key planning/restore.
2. **Manifest validation** (`omarchy plugin validate`) — verifies Omarchy schema v1 compliance.
3. **Offscreen QML check** (`omarchy agent look plugin`) — renders the widget against the active Omarchy theme and asserts zero QML warnings or errors.

---

## License

[MIT](LICENSE) © 2026 David Krett
