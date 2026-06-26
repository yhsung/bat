# bat — macOS Battery Manager Design Spec

**Date:** 2026-06-27  
**Stack:** Swift + SwiftUI, Apple Silicon only  
**Scope:** Core + basics (charge cap, discharge mode, temperature display, launch at login)

---

## Overview

`bat` is a macOS menu bar app that lets users cap their battery charge level and toggle discharge mode to extend battery longevity. It targets Apple Silicon Macs and uses a privileged helper tool (SMJobBless) for SMC access, keeping the main app unprivileged.

---

## Architecture

Three layers with strict boundaries:

```
┌─────────────────────────────────────┐
│         bat.app (SwiftUI)           │
│  Menu bar UI · Preferences · State  │
│  Reads battery via public IOKit API │
└────────────────┬────────────────────┘
                 │ XPC (named pipe)
┌────────────────▼────────────────────┐
│     com.bat.helper (root daemon)    │
│  SMC open/read/write only           │
│  No UI, no network, minimal surface │
└────────────────┬────────────────────┘
                 │ IOKit SMC driver
┌────────────────▼────────────────────┐
│         Apple Silicon SMC           │
│  Charge limit key · Inhibit key     │
└─────────────────────────────────────┘
```

The main app is **not sandboxed** (sandboxing prevents SMJobBless helper installation). The helper exposes exactly two XPC calls: `setChargeLimit(percent:)` and `setDischargeMode(enabled:)`. Nothing else runs as root.

---

## Components

### `BatteryMonitor`
Reads battery state using the public `IOPSCopyPowerSourcesInfo()` API. Publishes a `BatteryState` struct (percentage, isCharging, temperature, cycleCount) on a 5-second timer. No privileges required — runs entirely in the main app.

### `SMCHelper` (privileged daemon)
Opens the IOKit SMC driver on launch. Contains a thin C layer (`smc.c`) for raw SMC key read/write and a Swift wrapper that maps to the correct Apple Silicon SMC keys. Exposes exactly two XPC methods. Exits cleanly if the XPC connection drops.

### `HelperClient`
XPC client in the main app. Manages connection lifecycle, reconnects on failure, and serializes calls to the helper. The rest of the app calls `HelperClient.shared.setChargeLimit(80)` — no XPC details leak upward.

### `MenuBarController`
Owns the `NSStatusItem`. Builds the SwiftUI menu, updates the battery glyph icon + percentage label when `BatteryMonitor` publishes new state. Handles the discharge mode toggle and charge limit slider.

### `AppSettings`
`@AppStorage`-backed model for persisting: charge limit value (default 80%), discharge mode on/off, launch-at-login preference. Backed by `UserDefaults`.

---

## Data Flow

```
App launch
  │
  ├─ SMJobBless installs helper (first run only, prompts for password)
  ├─ HelperClient connects to helper via XPC
  ├─ BatteryMonitor starts 5s polling loop
  └─ MenuBarController subscribes to BatteryMonitor

Every 5 seconds:
  BatteryMonitor → IOPSCopyPowerSourcesInfo() → publishes BatteryState
  MenuBarController receives state → updates icon + percentage label

User sets charge limit (e.g., drag slider to 80%):
  MenuBarController → HelperClient.setChargeLimit(80)
  HelperClient → XPC call → SMCHelper
  SMCHelper → smc_write(Apple Silicon charge limit key, 80)
  SMCHelper → returns success/error → HelperClient → UI feedback

User toggles discharge mode:
  MenuBarController → HelperClient.setDischargeMode(true)
  SMCHelper → writes charge-inhibit SMC key
  BatteryMonitor picks up isCharging=false on next poll → icon updates

Launch at login:
  AppSettings stores preference → registers/removes SMAppService.mainApp
  (ServiceManagement framework, no helper needed)
```

On reboot the macOS SMC resets, so the app re-applies the stored charge limit and discharge mode settings via XPC calls during startup.

---

## Error Handling

**Helper not installed / connection lost**  
`HelperClient` detects XPC invalidation and shows a non-intrusive banner in the menu: "Battery control unavailable — click to reinstall helper." Re-triggering SMJobBless requires another password prompt; the app guides the user. Battery monitoring continues unaffected since it bypasses the helper.

**SMC write failure**  
The helper returns a typed `HelperError` enum over XPC (`smcOpenFailed`, `keyNotFound`, `writeDenied`). `HelperClient` surfaces a brief error message in the menu. SMC errors are never silently swallowed.

**macOS update breaks SMC keys**  
Apple Silicon SMC key names are undocumented and may change. The helper logs `keyNotFound` to `OSLog` (subsystem `com.bat.helper`) and the app shows "battery control unavailable" rather than crashing. This makes post-update debugging straightforward.

**Stale helper binary**  
On app update, the app compares the installed helper version against the bundled one (integer in the helper's `Info.plist`) and re-runs SMJobBless if they differ.

---

## Testing

### Unit tests (`BatTests`)
- `BatteryState` parsing from raw `IOPSCopyPowerSourcesInfo` dictionary
- `AppSettings` read/write
- `HelperError` enum mapping

### Integration tests (`BatIntegrationTests`)
Run only on real hardware (skipped in CI via `#if targetEnvironment`). Tests the full XPC round-trip: install helper → call `setChargeLimit(80)` → verify helper responds without error.

### Manual test checklist (run before each release)
- [ ] Charge limit applied survives sleep/wake
- [ ] Discharge mode stops charging within ~10 seconds
- [ ] Launch at login works after reboot
- [ ] Helper reinstall flow works when version bumps
- [ ] Temperature reads correctly against system `About This Mac` value

---

## Project Structure

```
bat/
├── bat/                        # Main app target
│   ├── App/
│   │   ├── batApp.swift
│   │   └── AppSettings.swift
│   ├── Battery/
│   │   ├── BatteryMonitor.swift
│   │   └── BatteryState.swift
│   ├── Helper/
│   │   └── HelperClient.swift
│   ├── UI/
│   │   └── MenuBarController.swift
│   └── Resources/
│       └── bat.entitlements
├── BatHelper/                  # Privileged helper target
│   ├── main.swift
│   ├── SMCHelper.swift
│   ├── smc.c
│   ├── smc.h
│   └── com.bat.helper.plist   # launchd plist
├── BatTests/                   # Unit tests
├── BatIntegrationTests/        # Integration tests
└── docs/
    └── superpowers/specs/
        └── 2026-06-27-battery-tool-design.md
```

---

## Open Questions / Future Work

- Exact Apple Silicon SMC key names for charge limit and charge inhibit need verification against `actuallymentor/battery` source and community documentation (these are undocumented by Apple).
- Temperature display unit preference (°C vs °F) can be added to `AppSettings` in a later pass.
- Scheduled charging windows (e.g., charge to 100% only before travel) deferred to post-MVP.
