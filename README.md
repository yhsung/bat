# bat

A macOS menu bar app for managing battery charge limits and discharge mode on Apple Silicon Macs.

Set a maximum charge level (e.g. 80%) to reduce battery wear, or enable discharge mode to run on battery while plugged in.

## Features

- **Charge limit** — cap maximum charge to 20–100% (default 80%)
- **Discharge mode** — run on battery power while plugged in
- **Live status** — battery percentage, temperature, and cycle count in the menu bar
- **Launch at login** — starts automatically on boot
- **Persistent settings** — charge limit and discharge mode survive reboots

## Requirements

- macOS 13.0 (Ventura) or later
- Apple Silicon (M1/M2/M3/M4)
- Apple ID (free Personal Team is sufficient for personal use)
- [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Building

**1. Fill in your Team ID**

Replace `TEAM_ID` in both plist files with your 10-character team identifier. To find it: open Xcode → Settings → Accounts → select your Apple ID → your Personal Team row shows it, or run:

```bash
security find-identity -v -p codesigning | grep "Apple Development"
# Output: "Apple Development: Your Name (XXXXXXXXXX)" — the X's are your Team ID
```

Then edit:
```
bat/Resources/Info.plist
BatHelper/Info.plist
```

**2. Generate the Xcode project**

```bash
xcodegen generate
```

**3. Open in Xcode and configure signing**

```bash
open bat.xcodeproj
```

Select the `bat` project → each target → Signing & Capabilities → set your Team.

**4. Build and run**

Select the `bat` scheme → Product → Run (⌘R).

On first launch bat will prompt for your administrator password to install the privileged helper (`com.bat.helper`). This is a one-time step.

## Architecture

```
bat.app (SwiftUI, unprivileged)
  └─ XPC ──► com.bat.helper (root daemon, SMJobBless)
                └─ IOKit AppleSMC driver
```

Battery state (percentage, temperature, cycle count) is read from the public `IOPMPowerSource` IOKit registry — no privilege needed. Charge control (SMC writes) is isolated to the root helper, which exposes exactly two methods over XPC: `setChargeLimit` and `setDischargeMode`.

**SMC keys (Apple Silicon):**
- `BCLM` — Battery Charge Level Max (charge limit, uint8 0–100)
- `CH0B` — Charge inhibit (discharge mode, uint8 0/1)

These keys are undocumented by Apple. If a macOS update changes them, bat will surface a "battery control unavailable" error and log details to Console.app (subsystem `com.bat.helper`).

## Project structure

```
bat/                        # Main app (SwiftUI)
│   App/                    # batApp.swift, AppSettings.swift
│   Battery/                # BatteryState.swift, BatteryMonitor.swift
│   Helper/                 # HelperClient.swift (XPC client + SMJobBless)
│   UI/                     # MenuView.swift, BatteryMenuBarLabel.swift
│   Resources/              # bat.entitlements, Info.plist
BatHelper/                  # Privileged daemon
│   SMCHelper.swift         # XPC listener + BatHelperProtocol impl
│   smc.c / smc.h           # IOKit AppleSMC C interface
│   main.swift
BatShared/                  # Compiled into both targets
│   BatHelperProtocol.swift # @objc XPC protocol
│   HelperError.swift       # Typed error enum with NSError bridge
BatTests/                   # Unit tests (14 tests, no hardware needed)
BatIntegrationTests/        # XPC round-trip tests (require helper installed)
```

## Running tests

```bash
# Unit tests (no helper required)
xcodebuild test -project bat.xcodeproj -scheme BatTests -destination 'platform=macOS'

# Integration tests (helper must be installed first)
TEST_RUNNER_SKIP_INTEGRATION=1 xcodebuild test -project bat.xcodeproj -scheme BatIntegrationTests -destination 'platform=macOS'
```

## License

Apache 2.0 — see [LICENSE](LICENSE).
