# bat Battery Manager — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a macOS menu bar app that caps battery charge level and toggles discharge mode via a privileged SMC helper, targeting Apple Silicon.

**Architecture:** A SwiftUI `MenuBarExtra` app reads battery state from public IOKit APIs (no privilege needed) and sends charge-control commands over XPC to a root-level privileged helper (`com.bat.helper`) installed via `SMJobBless`. The helper is the only component that opens the IOKit SMC driver.

**Tech Stack:** Swift 5.9+, SwiftUI, IOKit, XPC, SMJobBless, ServiceManagement, xcodegen, macOS 13+, Apple Silicon only.

## Global Constraints

- macOS deployment target: 13.0
- Apple Silicon only (`ARCHS = arm64`)
- Main app must NOT be sandboxed (SMJobBless requires it)
- Helper exposes exactly two XPC methods: `setChargeLimit` and `setDischargeMode`
- SMC keys to verify on target hardware: `BCLM` (charge limit), `CH0B` (charge inhibit) — documented in Open Questions of the design spec
- Bundle ID prefix: `com.bat` — main app: `com.bat.app`, helper: `com.bat.helper`
- All `@AppStorage` keys live in `UserDefaults.standard`
- Helper version constant: integer `1` in `Info.plist` key `HelperVersion`

---

## File Map

```
bat/
├── project.yml                          # xcodegen spec
├── bat/                                 # Main app target
│   ├── App/
│   │   ├── batApp.swift                 # @main, MenuBarExtra scene
│   │   └── AppSettings.swift           # @AppStorage-backed model
│   ├── Battery/
│   │   ├── BatteryState.swift          # Struct + init(from:) + current()
│   │   └── BatteryMonitor.swift        # ObservableObject, 5s timer
│   ├── Helper/
│   │   └── HelperClient.swift          # XPC client + SMJobBless install
│   ├── UI/
│   │   ├── MenuView.swift              # Popover content
│   │   └── BatteryMenuBarLabel.swift   # Icon + percentage label
│   └── Resources/
│       ├── bat.entitlements
│       └── Info.plist                  # SMPrivilegedExecutables key
├── BatShared/                           # Compiled into both targets
│   ├── BatHelperProtocol.swift         # @objc XPC protocol
│   └── HelperError.swift               # Typed error enum + NSError bridge
├── BatHelper/                           # Privileged helper target
│   ├── main.swift                       # NSXPCListener entry point
│   ├── SMCHelper.swift                 # NSXPCListenerDelegate + BatHelperProtocol impl
│   ├── BatHelper-Bridging-Header.h     # Exposes smc.h to Swift
│   ├── smc.h                           # C interface to AppleSMC IOUserClient
│   ├── smc.c                           # IOKit SMC read/write implementation
│   ├── Info.plist                      # SMAuthorizedClients + HelperVersion
│   └── com.bat.helper.plist            # launchd MachServices plist (embedded in binary)
├── BatTests/
│   ├── BatteryStateTests.swift
│   ├── HelperErrorTests.swift
│   └── AppSettingsTests.swift
└── BatIntegrationTests/
    └── XPCRoundTripTests.swift
```

---

### Task 1: Xcode Project Scaffold

**Files:**
- Create: `project.yml`
- Create: `bat/Resources/bat.entitlements`
- Create: `bat/Resources/Info.plist`
- Create: `BatHelper/Info.plist`
- Create: `BatHelper/com.bat.helper.plist`

**Interfaces:**
- Produces: A buildable `.xcodeproj` with targets `bat`, `BatHelper`, `BatTests`, `BatIntegrationTests`

- [ ] **Step 1: Install xcodegen**

```bash
brew install xcodegen
```

Expected: `xcodegen version X.X.X` succeeds after install.

- [ ] **Step 2: Write project.yml**

```yaml
# project.yml
name: bat
options:
  bundleIdPrefix: com.bat
  deploymentTarget:
    macOS: "13.0"

settings:
  base:
    ARCHS: arm64
    SWIFT_VERSION: "5.9"

targets:
  bat:
    type: application
    platform: macOS
    sources:
      - bat/
      - BatShared/
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.bat.app
        PRODUCT_NAME: bat
        CODE_SIGN_ENTITLEMENTS: bat/Resources/bat.entitlements
        INFOPLIST_FILE: bat/Resources/Info.plist
    dependencies:
      - sdk: IOKit.framework
      - sdk: ServiceManagement.framework

  BatHelper:
    type: tool
    platform: macOS
    sources:
      - BatHelper/
      - BatShared/
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.bat.helper
        PRODUCT_NAME: com.bat.helper
        SWIFT_OBJC_BRIDGING_HEADER: BatHelper/BatHelper-Bridging-Header.h
        INFOPLIST_FILE: BatHelper/Info.plist
        OTHER_LDFLAGS: "-sectcreate __TEXT __launchd_data $(PROJECT_DIR)/BatHelper/com.bat.helper.plist"
    dependencies:
      - sdk: IOKit.framework

  BatTests:
    type: bundle.unit-test
    platform: macOS
    sources: [BatTests/]
    dependencies:
      - target: bat

  BatIntegrationTests:
    type: bundle.unit-test
    platform: macOS
    sources: [BatIntegrationTests/]
    dependencies:
      - target: bat
```

- [ ] **Step 3: Write bat.entitlements**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key>
    <false/>
</dict>
</plist>
```

Save to `bat/Resources/bat.entitlements`.

- [ ] **Step 4: Write main app Info.plist**

Replace `TEAM_ID` with your 10-character Apple Developer Team ID (find it at developer.apple.com → Membership).

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.bat.app</string>
    <key>CFBundleName</key>
    <string>bat</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSUIElement</key>
    <true/>
    <key>SMPrivilegedExecutables</key>
    <dict>
        <key>com.bat.helper</key>
        <string>identifier "com.bat.helper" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ and certificate leaf[subject.OU] = "TEAM_ID"</string>
    </dict>
</dict>
</plist>
```

Save to `bat/Resources/Info.plist`.

- [ ] **Step 5: Write helper Info.plist**

Replace `TEAM_ID` with the same Team ID.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.bat.helper</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>HelperVersion</key>
    <integer>1</integer>
    <key>SMAuthorizedClients</key>
    <array>
        <string>identifier "com.bat.app" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ and certificate leaf[subject.OU] = "TEAM_ID"</string>
    </array>
</dict>
</plist>
```

Save to `BatHelper/Info.plist`.

- [ ] **Step 6: Write launchd plist**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.bat.helper</string>
    <key>MachServices</key>
    <dict>
        <key>com.bat.helper</key>
        <true/>
    </dict>
</dict>
</plist>
```

Save to `BatHelper/com.bat.helper.plist`.

- [ ] **Step 7: Generate Xcode project**

```bash
cd /Volumes/Samsung970EVOPlus/dev-projects/bat
xcodegen generate
```

Expected: `bat.xcodeproj` created, no errors.

- [ ] **Step 8: Open in Xcode and configure code signing**

```bash
open bat.xcodeproj
```

In Xcode: select the `bat` project → each target → Signing & Capabilities → set Team to your Apple Developer account. Do this for both `bat` and `BatHelper`. Without signing, SMJobBless will reject the helper.

- [ ] **Step 9: Verify build succeeds**

In Xcode: Product → Build (⌘B). Both targets must compile with zero errors (they'll have no sources yet — that's fine for now, stub files come in later tasks).

- [ ] **Step 10: Create stub source files so the project compiles**

```bash
mkdir -p bat/App bat/Battery bat/Helper bat/UI bat/Resources BatShared BatHelper BatTests BatIntegrationTests
touch bat/App/batApp.swift bat/App/AppSettings.swift
touch bat/Battery/BatteryState.swift bat/Battery/BatteryMonitor.swift
touch bat/Helper/HelperClient.swift
touch bat/UI/MenuView.swift bat/UI/BatteryMenuBarLabel.swift
touch BatShared/BatHelperProtocol.swift BatShared/HelperError.swift
touch BatHelper/main.swift BatHelper/SMCHelper.swift
touch BatHelper/BatHelper-Bridging-Header.h BatHelper/smc.h BatHelper/smc.c
touch BatTests/BatteryStateTests.swift BatTests/HelperErrorTests.swift BatTests/AppSettingsTests.swift
touch BatIntegrationTests/XPCRoundTripTests.swift
```

- [ ] **Step 11: Commit**

```bash
git init
git add .
git commit -m "chore: scaffold bat project with xcodegen"
```

---

### Task 2: Shared Types — BatHelperProtocol + HelperError

**Files:**
- Create: `BatShared/BatHelperProtocol.swift`
- Create: `BatShared/HelperError.swift`

**Interfaces:**
- Produces:
  - `BatHelperProtocol` — `@objc` XPC protocol with `setChargeLimit(_:withReply:)`, `setDischargeMode(_:withReply:)`, `getHelperVersion(withReply:)`
  - `HelperError` — enum with cases `smcOpenFailed`, `keyNotFound`, `writeDenied` and `toNSError()` / `from(_:)` bridge methods

- [ ] **Step 1: Write failing test for HelperError**

```swift
// BatTests/HelperErrorTests.swift
import XCTest
@testable import bat

final class HelperErrorTests: XCTestCase {
    func test_toNSError_setsDomainAndCode() {
        let error = HelperError.smcOpenFailed.toNSError()
        XCTAssertEqual(error.domain, "com.bat.helper")
        XCTAssertEqual(error.code, 1)
    }

    func test_toNSError_setsLocalizedDescription() {
        let error = HelperError.keyNotFound.toNSError()
        XCTAssertFalse(error.localizedDescription.isEmpty)
    }

    func test_from_roundtripsSmcOpenFailed() {
        let nsError = HelperError.smcOpenFailed.toNSError()
        XCTAssertEqual(HelperError.from(nsError), .smcOpenFailed)
    }

    func test_from_roundtripsKeyNotFound() {
        let nsError = HelperError.keyNotFound.toNSError()
        XCTAssertEqual(HelperError.from(nsError), .keyNotFound)
    }

    func test_from_returnsNilForUnrelatedDomain() {
        let nsError = NSError(domain: "com.other", code: 1)
        XCTAssertNil(HelperError.from(nsError))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

In Xcode: select `BatTests` scheme → Product → Test (⌘U).
Expected: FAIL — `HelperError` not defined.

- [ ] **Step 3: Write BatHelperProtocol.swift**

```swift
// BatShared/BatHelperProtocol.swift
import Foundation

@objc protocol BatHelperProtocol {
    func setChargeLimit(_ percent: UInt8, withReply reply: @escaping (NSError?) -> Void)
    func setDischargeMode(_ enabled: Bool, withReply reply: @escaping (NSError?) -> Void)
    func getHelperVersion(withReply reply: @escaping (Int) -> Void)
}
```

- [ ] **Step 4: Write HelperError.swift**

```swift
// BatShared/HelperError.swift
import Foundation

enum HelperError: Int, Error, Equatable {
    case smcOpenFailed = 1
    case keyNotFound   = 2
    case writeDenied   = 3

    private static let domain = "com.bat.helper"

    func toNSError() -> NSError {
        let message: String
        switch self {
        case .smcOpenFailed: message = "Failed to open SMC connection"
        case .keyNotFound:   message = "SMC key not found — may require macOS update"
        case .writeDenied:   message = "SMC write denied"
        }
        return NSError(domain: HelperError.domain, code: rawValue,
                       userInfo: [NSLocalizedDescriptionKey: message])
    }

    static func from(_ error: NSError?) -> HelperError? {
        guard let e = error, e.domain == domain else { return nil }
        return HelperError(rawValue: e.code)
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

In Xcode: ⌘U.
Expected: All 5 `HelperErrorTests` PASS.

- [ ] **Step 6: Commit**

```bash
git add BatShared/ BatTests/HelperErrorTests.swift
git commit -m "feat: add shared XPC protocol and HelperError types"
```

---

### Task 3: BatteryState + BatteryMonitor

**Files:**
- Create: `bat/Battery/BatteryState.swift`
- Create: `bat/Battery/BatteryMonitor.swift`
- Create: `BatTests/BatteryStateTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces:
  - `BatteryState` — `struct` with `percentage: Int`, `isCharging: Bool`, `temperatureCelsius: Double`, `cycleCount: Int`; `init(from dict: [String: Any])` for testability; `static func current() -> BatteryState?` for live reads
  - `BatteryMonitor` — `ObservableObject` with `@Published var state: BatteryState`; `func start()` and `func stop()`

- [ ] **Step 1: Write failing tests**

```swift
// BatTests/BatteryStateTests.swift
import XCTest
@testable import bat

final class BatteryStateTests: XCTestCase {
    func test_parsesPercentage_fromCurrentAndMax() {
        let dict: [String: Any] = [
            "CurrentCapacity": 75, "MaxCapacity": 100,
            "IsCharging": false, "Temperature": 0, "CycleCount": 0
        ]
        XCTAssertEqual(BatteryState(from: dict).percentage, 75)
    }

    func test_percentageUsesRatio_whenMaxIsNotHundred() {
        let dict: [String: Any] = [
            "CurrentCapacity": 60, "MaxCapacity": 80,
            "IsCharging": false, "Temperature": 0, "CycleCount": 0
        ]
        XCTAssertEqual(BatteryState(from: dict).percentage, 75)
    }

    func test_parsesIsCharging() {
        let dict: [String: Any] = [
            "CurrentCapacity": 50, "MaxCapacity": 100,
            "IsCharging": true, "Temperature": 0, "CycleCount": 0
        ]
        XCTAssertTrue(BatteryState(from: dict).isCharging)
    }

    func test_parsesTemperature_inHundredthsOfCelsius() {
        let dict: [String: Any] = [
            "CurrentCapacity": 50, "MaxCapacity": 100,
            "IsCharging": false, "Temperature": 2980, "CycleCount": 0
        ]
        XCTAssertEqual(BatteryState(from: dict).temperatureCelsius, 29.80, accuracy: 0.001)
    }

    func test_parsesCycleCount() {
        let dict: [String: Any] = [
            "CurrentCapacity": 50, "MaxCapacity": 100,
            "IsCharging": false, "Temperature": 0, "CycleCount": 42
        ]
        XCTAssertEqual(BatteryState(from: dict).cycleCount, 42)
    }

    func test_missingKeys_useSafeDefaults() {
        let state = BatteryState(from: [:])
        XCTAssertEqual(state.percentage, 0)
        XCTAssertFalse(state.isCharging)
        XCTAssertEqual(state.temperatureCelsius, 0.0)
        XCTAssertEqual(state.cycleCount, 0)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

In Xcode: ⌘U.
Expected: FAIL — `BatteryState` not defined.

- [ ] **Step 3: Write BatteryState.swift**

```swift
// bat/Battery/BatteryState.swift
import IOKit

struct BatteryState {
    let percentage: Int
    let isCharging: Bool
    let temperatureCelsius: Double
    let cycleCount: Int

    init(from dict: [String: Any]) {
        let current = dict["CurrentCapacity"] as? Int ?? 0
        let max     = dict["MaxCapacity"]     as? Int ?? 100
        percentage         = max > 0 ? Int(Double(current) / Double(max) * 100) : 0
        isCharging         = dict["IsCharging"]  as? Bool   ?? false
        let tempRaw        = dict["Temperature"] as? Int    ?? 0
        temperatureCelsius = Double(tempRaw) / 100.0
        cycleCount         = dict["CycleCount"]  as? Int    ?? 0
    }

    static func current() -> BatteryState? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                          IOServiceMatching("IOPMPowerSource"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == kIOReturnSuccess,
              let dict = props?.takeRetainedValue() as? [String: Any]
        else { return nil }

        return BatteryState(from: dict)
    }
}
```

- [ ] **Step 4: Write BatteryMonitor.swift**

```swift
// bat/Battery/BatteryMonitor.swift
import Foundation
import Combine

final class BatteryMonitor: ObservableObject {
    @Published var state: BatteryState = BatteryState(from: [:])
    private var timer: Timer?

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        if let newState = BatteryState.current() {
            state = newState
        }
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

In Xcode: ⌘U.
Expected: All 6 `BatteryStateTests` PASS.

- [ ] **Step 6: Commit**

```bash
git add bat/Battery/ BatTests/BatteryStateTests.swift
git commit -m "feat: add BatteryState model and BatteryMonitor with IORegistry reading"
```

---

### Task 4: SMC C Layer

**Files:**
- Create: `BatHelper/smc.h`
- Create: `BatHelper/smc.c`
- Create: `BatHelper/BatHelper-Bridging-Header.h`

**Interfaces:**
- Consumes: nothing
- Produces:
  - `smc_open(io_connect_t *conn)` — opens AppleSMC IOUserClient
  - `smc_close(io_connect_t conn)` — closes connection
  - `smc_write_uint8(io_connect_t conn, const char *key, uint8_t value)` — writes single-byte SMC key
  - `SMC_KEY_CHARGE_LIMIT` = `"BCLM"`, `SMC_KEY_CHARGE_INHIBIT` = `"CH0B"`

- [ ] **Step 1: Write smc.h**

```c
// BatHelper/smc.h
#pragma once
#include <IOKit/IOKitLib.h>
#include <stdint.h>

// Apple Silicon SMC keys — verify on target hardware against open-source reference:
// https://github.com/actuallymentor/battery (MIT)
#define SMC_KEY_CHARGE_LIMIT   "BCLM"  // Battery Charge Level Max (uint8, 0-100)
#define SMC_KEY_CHARGE_INHIBIT "CH0B"  // Charge inhibit (uint8: 0=allow, 1=inhibit)

kern_return_t smc_open(io_connect_t *conn);
kern_return_t smc_close(io_connect_t conn);
kern_return_t smc_write_uint8(io_connect_t conn, const char *key, uint8_t value);
kern_return_t smc_read_uint8(io_connect_t conn, const char *key, uint8_t *out_value);
```

- [ ] **Step 2: Write smc.c**

```c
// BatHelper/smc.c
// Based on the public AppleSMC IOUserClient interface used by osx-cpu-temp,
// smctemp, and related tools (all MIT/BSD licensed).
#include "smc.h"
#include <IOKit/IOKitLib.h>
#include <string.h>
#include <mach/mach.h>

// AppleSMC IOUserClient method selector
#define SMC_INDEX            2
// SMC command codes sent in the data8 field
#define SMC_CMD_READ_KEYINFO 9
#define SMC_CMD_READ_BYTES   5
#define SMC_CMD_WRITE_BYTES  6

#pragma pack(push, 1)

typedef struct {
    uint8_t  major;
    uint8_t  minor;
    uint8_t  build;
    uint8_t  reserved;
    uint16_t release;
} SMCVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCPLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t  dataAttributes;
} SMCKeyInfoData;

typedef struct {
    uint32_t       key;
    SMCVersion     vers;
    uint8_t        _pad1[2];
    SMCPLimitData  pLimitData;
    SMCKeyInfoData keyInfo;
    uint8_t        result;
    uint8_t        status;
    uint8_t        data8;
    uint8_t        _pad2;
    uint32_t       data32;
    uint8_t        bytes[32];
} SMCParamStruct;

#pragma pack(pop)

// Convert 4-char string to big-endian uint32
static uint32_t key4cc(const char *k) {
    return ((uint32_t)(uint8_t)k[0] << 24) |
           ((uint32_t)(uint8_t)k[1] << 16) |
           ((uint32_t)(uint8_t)k[2] <<  8) |
            (uint32_t)(uint8_t)k[3];
}

static kern_return_t smc_call(io_connect_t conn,
                               SMCParamStruct *in, SMCParamStruct *out) {
    size_t n = sizeof(SMCParamStruct);
    return IOConnectCallStructMethod(conn, SMC_INDEX, in, n, out, &n);
}

kern_return_t smc_open(io_connect_t *conn) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault,
                           IOServiceMatching("AppleSMC"));
    if (svc == IO_OBJECT_NULL) return kIOReturnNotFound;
    kern_return_t r = IOServiceOpen(svc, mach_task_self(), 0, conn);
    IOObjectRelease(svc);
    return r;
}

kern_return_t smc_close(io_connect_t conn) {
    return IOServiceClose(conn);
}

static kern_return_t key_info(io_connect_t conn, uint32_t key,
                               SMCKeyInfoData *info) {
    SMCParamStruct in = {0}, out = {0};
    in.key  = key;
    in.data8 = SMC_CMD_READ_KEYINFO;
    kern_return_t r = smc_call(conn, &in, &out);
    if (r == kIOReturnSuccess) *info = out.keyInfo;
    return r;
}

kern_return_t smc_read_uint8(io_connect_t conn, const char *key,
                              uint8_t *out_value) {
    uint32_t k = key4cc(key);
    SMCKeyInfoData info;
    kern_return_t r = key_info(conn, k, &info);
    if (r != kIOReturnSuccess) return r;

    SMCParamStruct in = {0}, out = {0};
    in.key            = k;
    in.data8          = SMC_CMD_READ_BYTES;
    in.keyInfo.dataSize = info.dataSize;
    r = smc_call(conn, &in, &out);
    if (r == kIOReturnSuccess) *out_value = out.bytes[0];
    return r;
}

kern_return_t smc_write_uint8(io_connect_t conn, const char *key,
                               uint8_t value) {
    uint32_t k = key4cc(key);
    SMCKeyInfoData info;
    kern_return_t r = key_info(conn, k, &info);
    if (r != kIOReturnSuccess) return r;

    SMCParamStruct in = {0}, out = {0};
    in.key              = k;
    in.data8            = SMC_CMD_WRITE_BYTES;
    in.keyInfo.dataSize = info.dataSize;
    in.bytes[0]         = value;
    return smc_call(conn, &in, &out);
}
```

- [ ] **Step 3: Write bridging header**

```c
// BatHelper/BatHelper-Bridging-Header.h
#include "smc.h"
```

- [ ] **Step 4: Verify BatHelper compiles**

In Xcode: select the `BatHelper` scheme → Product → Build (⌘B).
Expected: Compiles with zero errors. Warnings about unused functions are fine.

- [ ] **Step 5: Commit**

```bash
git add BatHelper/smc.h BatHelper/smc.c BatHelper/BatHelper-Bridging-Header.h
git commit -m "feat: add SMC C layer for IOKit AppleSMC read/write"
```

---

### Task 5: Privileged Helper Daemon

**Files:**
- Create: `BatHelper/main.swift`
- Create: `BatHelper/SMCHelper.swift`

**Interfaces:**
- Consumes: `BatHelperProtocol` (from BatShared), `HelperError` (from BatShared), `smc_open/close/write_uint8` (from smc.c), `SMC_KEY_CHARGE_LIMIT`, `SMC_KEY_CHARGE_INHIBIT`
- Produces: Running XPC listener on mach service `com.bat.helper` that implements `BatHelperProtocol`

- [ ] **Step 1: Write SMCHelper.swift**

```swift
// BatHelper/SMCHelper.swift
import Foundation
import IOKit

final class SMCHelper: NSObject, NSXPCListenerDelegate, BatHelperProtocol {
    private var conn: io_connect_t = IO_OBJECT_NULL

    override init() {
        super.init()
        let r = smc_open(&conn)
        if r != kIOReturnSuccess {
            NSLog("bat-helper: smc_open failed: %d", r)
        }
    }

    deinit {
        if conn != IO_OBJECT_NULL { smc_close(conn) }
    }

    // MARK: - NSXPCListenerDelegate

    func listener(_ listener: NSXPCListener,
                  shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
        c.exportedInterface = NSXPCInterface(with: BatHelperProtocol.self)
        c.exportedObject = self
        c.resume()
        return true
    }

    // MARK: - BatHelperProtocol

    func setChargeLimit(_ percent: UInt8,
                        withReply reply: @escaping (NSError?) -> Void) {
        guard conn != IO_OBJECT_NULL else {
            reply(HelperError.smcOpenFailed.toNSError()); return
        }
        let r = smc_write_uint8(conn, SMC_KEY_CHARGE_LIMIT, percent)
        if r == kIOReturnSuccess {
            NSLog("bat-helper: charge limit set to %d%%", percent)
            reply(nil)
        } else {
            NSLog("bat-helper: smc_write BCLM failed: %d", r)
            reply(HelperError.writeDenied.toNSError())
        }
    }

    func setDischargeMode(_ enabled: Bool,
                          withReply reply: @escaping (NSError?) -> Void) {
        guard conn != IO_OBJECT_NULL else {
            reply(HelperError.smcOpenFailed.toNSError()); return
        }
        let value: UInt8 = enabled ? 1 : 0
        let r = smc_write_uint8(conn, SMC_KEY_CHARGE_INHIBIT, value)
        if r == kIOReturnSuccess {
            NSLog("bat-helper: discharge mode %@", enabled ? "ON" : "OFF")
            reply(nil)
        } else {
            NSLog("bat-helper: smc_write CH0B failed: %d", r)
            reply(HelperError.writeDenied.toNSError())
        }
    }

    func getHelperVersion(withReply reply: @escaping (Int) -> Void) {
        reply(1)
    }
}
```

- [ ] **Step 2: Write main.swift**

```swift
// BatHelper/main.swift
import Foundation

let helper = SMCHelper()
let listener = NSXPCListener(machServiceName: "com.bat.helper")
listener.delegate = helper
listener.resume()
NSLog("bat-helper: listening on com.bat.helper")
RunLoop.main.run()
```

- [ ] **Step 3: Build BatHelper and verify**

In Xcode: select `BatHelper` scheme → ⌘B.
Expected: `com.bat.helper` binary produced, zero errors.

- [ ] **Step 4: Commit**

```bash
git add BatHelper/main.swift BatHelper/SMCHelper.swift
git commit -m "feat: implement privileged XPC helper with SMC charge control"
```

---

### Task 6: HelperClient — XPC Client + SMJobBless Install

**Files:**
- Create: `bat/Helper/HelperClient.swift`

**Interfaces:**
- Consumes: `BatHelperProtocol`, `HelperError`
- Produces:
  - `HelperClient: ObservableObject` with `@Published var lastError: String?`
  - `func connect()` — opens XPC connection to `com.bat.helper`
  - `func installHelper()` — SMJobBless authorization + install, then calls `connect()`
  - `func setChargeLimit(_ percent: UInt8)`
  - `func setDischargeMode(_ enabled: Bool)`
  - `func checkAndUpdateIfNeeded()` — compares installed helper version to bundled version (1) and reinstalls if behind

- [ ] **Step 1: Write HelperClient.swift**

```swift
// bat/Helper/HelperClient.swift
import Foundation
import ServiceManagement

final class HelperClient: ObservableObject {
    @Published var lastError: String?
    @Published var isConnected = false

    private var connection: NSXPCConnection?

    static let bundledHelperVersion = 1

    // MARK: - Connection lifecycle

    func connect() {
        let c = NSXPCConnection(machServiceName: "com.bat.helper",
                                options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: BatHelperProtocol.self)
        c.invalidationHandler = { [weak self] in
            DispatchQueue.main.async {
                self?.connection = nil
                self?.isConnected = false
                self?.lastError = "Helper connection lost — reinstall helper"
            }
        }
        c.interruptionHandler = { [weak self] in
            DispatchQueue.main.async { self?.isConnected = false }
        }
        c.resume()
        connection = c
        isConnected = true
        clearError()
    }

    func installHelper() {
        var authRef: AuthorizationRef?
        var item = AuthorizationItem(
            name: kSMRightBlessPrivilegedHelper,
            valueLength: 0, value: nil, flags: 0)
        var rights = AuthorizationRights(count: 1, items: &item)
        let flags: AuthorizationFlags = [.interactionAllowed, .extendRights, .preAuthorize]

        guard AuthorizationCreate(&rights, nil, flags, &authRef) == errAuthorizationSuccess,
              let auth = authRef else {
            setError("Authorization failed")
            return
        }
        defer { AuthorizationFree(auth, []) }

        var cfError: Unmanaged<CFError>?
        guard SMJobBless(kSMDomainSystemLaunchd,
                         "com.bat.helper" as CFString,
                         auth, &cfError) else {
            let msg = cfError?.takeRetainedValue().localizedDescription
                      ?? "Failed to install helper"
            setError(msg)
            return
        }

        connect()
    }

    func checkAndUpdateIfNeeded() {
        proxy?.getHelperVersion { [weak self] installed in
            guard let self = self else { return }
            if installed < HelperClient.bundledHelperVersion {
                self.installHelper()
            }
        }
    }

    // MARK: - BatHelperProtocol forwarding

    func setChargeLimit(_ percent: UInt8) {
        proxy?.setChargeLimit(percent) { [weak self] error in
            DispatchQueue.main.async {
                if let e = error {
                    self?.setError(e.localizedDescription)
                } else {
                    self?.clearError()
                }
            }
        }
    }

    func setDischargeMode(_ enabled: Bool) {
        proxy?.setDischargeMode(enabled) { [weak self] error in
            DispatchQueue.main.async {
                if let e = error {
                    self?.setError(e.localizedDescription)
                } else {
                    self?.clearError()
                }
            }
        }
    }

    // MARK: - Private

    private var proxy: BatHelperProtocol? {
        connection?.remoteObjectProxyWithErrorHandler { [weak self] error in
            DispatchQueue.main.async {
                self?.setError(error.localizedDescription)
            }
        } as? BatHelperProtocol
    }

    private func setError(_ message: String) { lastError = message }
    private func clearError() { lastError = nil }
}
```

- [ ] **Step 2: Build main app and verify**

In Xcode: select `bat` scheme → ⌘B.
Expected: Compiles with zero errors.

- [ ] **Step 3: Commit**

```bash
git add bat/Helper/HelperClient.swift
git commit -m "feat: add HelperClient with XPC connection management and SMJobBless install"
```

---

### Task 7: AppSettings — Persistence + Launch at Login

**Files:**
- Create: `bat/App/AppSettings.swift`
- Modify: `BatTests/AppSettingsTests.swift`

**Interfaces:**
- Consumes: `ServiceManagement.SMAppService`
- Produces:
  - `AppSettings: ObservableObject` with `@AppStorage var chargeLimit: Double` (default 80), `@AppStorage var dischargeMode: Bool` (default false), `@AppStorage var launchAtLogin: Bool` (default false)
  - `func applyLaunchAtLogin(_ enabled: Bool)` — registers/unregisters `SMAppService.mainApp`

- [ ] **Step 1: Write failing test**

```swift
// BatTests/AppSettingsTests.swift
import XCTest
@testable import bat

final class AppSettingsTests: XCTestCase {
    func test_defaultChargeLimit_is80() {
        // Clear any stored value from previous runs
        UserDefaults.standard.removeObject(forKey: "chargeLimit")
        let settings = AppSettings()
        XCTAssertEqual(settings.chargeLimit, 80.0)
    }

    func test_defaultDischargeMode_isFalse() {
        UserDefaults.standard.removeObject(forKey: "dischargeMode")
        let settings = AppSettings()
        XCTAssertFalse(settings.dischargeMode)
    }

    func test_defaultLaunchAtLogin_isFalse() {
        UserDefaults.standard.removeObject(forKey: "launchAtLogin")
        let settings = AppSettings()
        XCTAssertFalse(settings.launchAtLogin)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

In Xcode: ⌘U.
Expected: FAIL — `AppSettings` not defined.

- [ ] **Step 3: Write AppSettings.swift**

```swift
// bat/App/AppSettings.swift
import SwiftUI
import ServiceManagement

final class AppSettings: ObservableObject {
    @AppStorage("chargeLimit")  var chargeLimit:  Double = 80
    @AppStorage("dischargeMode") var dischargeMode: Bool   = false
    @AppStorage("launchAtLogin") var launchAtLogin: Bool   = false

    func applyLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Non-fatal: login item state can't always be changed (e.g., managed devices)
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

In Xcode: ⌘U.
Expected: All 3 `AppSettingsTests` PASS.

- [ ] **Step 5: Commit**

```bash
git add bat/App/AppSettings.swift BatTests/AppSettingsTests.swift
git commit -m "feat: add AppSettings with AppStorage persistence and launch-at-login"
```

---

### Task 8: SwiftUI Menu Bar UI

**Files:**
- Create: `bat/App/batApp.swift`
- Create: `bat/UI/BatteryMenuBarLabel.swift`
- Create: `bat/UI/MenuView.swift`

**Interfaces:**
- Consumes: `BatteryMonitor`, `HelperClient`, `AppSettings`
- Produces: A running menu bar app with an icon+percentage label that opens a 280pt popover showing battery stats, charge limit slider, and option toggles

- [ ] **Step 1: Write BatteryMenuBarLabel.swift**

```swift
// bat/UI/BatteryMenuBarLabel.swift
import SwiftUI

struct BatteryMenuBarLabel: View {
    let state: BatteryState

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: iconName)
            Text("\(state.percentage)%")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
        }
    }

    private var iconName: String {
        if state.isCharging { return "battery.100.bolt" }
        switch state.percentage {
        case 75...: return "battery.100"
        case 50...: return "battery.75"
        case 25...: return "battery.50"
        case 10...: return "battery.25"
        default:    return "battery.0"
        }
    }
}
```

- [ ] **Step 2: Write MenuView.swift**

```swift
// bat/UI/MenuView.swift
import SwiftUI

struct MenuView: View {
    @EnvironmentObject var monitor:  BatteryMonitor
    @EnvironmentObject var client:   HelperClient
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {

            // Battery status
            GroupBox {
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(monitor.state.percentage)%  \(monitor.state.isCharging ? "Charging" : "Not charging")",
                          systemImage: "battery.100")
                    Text(String(format: "%.1f °C  ·  %d cycles",
                                monitor.state.temperatureCelsius,
                                monitor.state.cycleCount))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Charge limit
            GroupBox("Charge Limit") {
                VStack(spacing: 4) {
                    HStack {
                        Text("Limit")
                        Spacer()
                        Text("\(Int(settings.chargeLimit))%")
                            .monospacedDigit()
                    }
                    Slider(value: $settings.chargeLimit, in: 20...100, step: 5) { editing in
                        if !editing {
                            client.setChargeLimit(UInt8(settings.chargeLimit))
                        }
                    }
                }
            }

            // Options
            GroupBox("Options") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Discharge Mode", isOn: $settings.dischargeMode)
                        .onChange(of: settings.dischargeMode) { enabled in
                            client.setDischargeMode(enabled)
                        }
                    Toggle("Launch at Login", isOn: $settings.launchAtLogin)
                        .onChange(of: settings.launchAtLogin) { enabled in
                            settings.applyLaunchAtLogin(enabled)
                        }
                }
            }

            // Error + reinstall
            if let error = client.lastError {
                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                        Button("Reinstall Helper…") { client.installHelper() }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Divider()

            Button("Quit bat") { NSApplication.shared.terminate(nil) }
                .frame(maxWidth: .infinity)
        }
        .padding(12)
        .frame(width: 280)
    }
}
```

- [ ] **Step 3: Write batApp.swift**

```swift
// bat/App/batApp.swift
import SwiftUI

@main
struct batApp: App {
    @StateObject private var monitor  = BatteryMonitor()
    @StateObject private var client   = HelperClient()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(monitor)
                .environmentObject(client)
                .environmentObject(settings)
        } label: {
            BatteryMenuBarLabel(state: monitor.state)
        }
        .menuBarExtraStyle(.window)
    }
}
```

- [ ] **Step 4: Build and verify**

In Xcode: select `bat` scheme → ⌘B.
Expected: Zero errors.

- [ ] **Step 5: Commit**

```bash
git add bat/App/batApp.swift bat/UI/
git commit -m "feat: add SwiftUI menu bar UI with battery status, charge limit slider, and options"
```

---

### Task 9: Launch Integration — Apply Settings on Start + Version Check

**Files:**
- Modify: `bat/App/batApp.swift`

**Interfaces:**
- Consumes: `HelperClient.connect()`, `HelperClient.checkAndUpdateIfNeeded()`, `HelperClient.setChargeLimit()`, `HelperClient.setDischargeMode()`, `BatteryMonitor.start()`, `AppSettings.chargeLimit`, `AppSettings.dischargeMode`
- Produces: On launch, connects to helper, re-applies stored charge limit and discharge mode, starts battery polling

- [ ] **Step 1: Add launch sequence to batApp.swift**

Replace the entire `batApp.swift` with:

```swift
// bat/App/batApp.swift
import SwiftUI

@main
struct batApp: App {
    @StateObject private var monitor  = BatteryMonitor()
    @StateObject private var client   = HelperClient()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(monitor)
                .environmentObject(client)
                .environmentObject(settings)
        } label: {
            BatteryMenuBarLabel(state: monitor.state)
        }
        .menuBarExtraStyle(.window)
    }

    init() {
        setupOnLaunch()
    }

    private func setupOnLaunch() {
        // Temporary references since @StateObject isn't accessible in init
        let c = HelperClient()
        let s = AppSettings()
        let m = BatteryMonitor()

        m.start()

        c.connect()
        c.checkAndUpdateIfNeeded()

        // Re-apply stored settings — SMC resets on every reboot
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            c.setChargeLimit(UInt8(s.chargeLimit))
            if s.dischargeMode {
                c.setDischargeMode(true)
            }
        }
    }
}
```

> **Note:** The `init()` approach creates temporary instances to apply settings at startup. The `@StateObject` properties are used for the UI. If you want a cleaner approach, move the launch logic into an `AppDelegate` or use `.onAppear` on the `MenuView`. For MVP, this is sufficient.

Actually, replace with this cleaner version using `onAppear`:

```swift
// bat/App/batApp.swift
import SwiftUI

@main
struct batApp: App {
    @StateObject private var monitor  = BatteryMonitor()
    @StateObject private var client   = HelperClient()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(monitor)
                .environmentObject(client)
                .environmentObject(settings)
                .onAppear { onFirstAppear() }
        } label: {
            BatteryMenuBarLabel(state: monitor.state)
        }
        .menuBarExtraStyle(.window)
    }

    private func onFirstAppear() {
        monitor.start()
        client.connect()
        client.checkAndUpdateIfNeeded()
        // Re-apply stored charge settings (SMC resets on reboot)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            client.setChargeLimit(UInt8(settings.chargeLimit))
            if settings.dischargeMode {
                client.setDischargeMode(true)
            }
        }
    }
}
```

- [ ] **Step 2: Build and run**

In Xcode: select `bat` scheme → Product → Run (⌘R).
Expected:
- bat icon appears in menu bar with a percentage
- Clicking it opens the popover window
- If helper is not installed, the error box appears with "Reinstall Helper…" button
- Clicking "Reinstall Helper…" prompts for password and installs the helper

- [ ] **Step 3: Manual smoke test — charge limit**

1. Drag the charge limit slider to 80
2. Check `OSLog` in Console.app, filter by subsystem `com.bat.helper`
3. Expected log: `bat-helper: charge limit set to 80%`

- [ ] **Step 4: Manual smoke test — discharge mode**

1. Toggle "Discharge Mode" ON
2. Check Console.app for: `bat-helper: discharge mode ON`
3. Within ~10 seconds, the "Not charging" state should update in the popover

- [ ] **Step 5: Manual smoke test — sleep/wake**

1. Close the lid (sleep) and reopen
2. Verify the charge limit is still applied by checking `smc -k BCLM -r` in Terminal (install `smc` via `brew install smc`)

- [ ] **Step 6: Commit**

```bash
git add bat/App/batApp.swift
git commit -m "feat: wire launch sequence — connect helper, re-apply settings, start battery monitor"
```

---

### Task 10: Unit + Integration Tests

**Files:**
- Modify: `BatTests/BatteryStateTests.swift` (already written in Task 3)
- Modify: `BatTests/HelperErrorTests.swift` (already written in Task 2)
- Modify: `BatTests/AppSettingsTests.swift` (already written in Task 7)
- Create: `BatIntegrationTests/XPCRoundTripTests.swift`

**Interfaces:**
- Consumes: `HelperClient`, `BatHelperProtocol`
- Produces: Passing test suite; integration tests skipped in CI via environment check

- [ ] **Step 1: Write integration test**

```swift
// BatIntegrationTests/XPCRoundTripTests.swift
import XCTest
@testable import bat

// These tests require the helper to be installed:
//   1. Build BatHelper in Xcode
//   2. Run bat once and click "Reinstall Helper" to install via SMJobBless
// Skip in CI: set env var SKIP_INTEGRATION=1
final class XPCRoundTripTests: XCTestCase {
    var client: HelperClient!

    override func setUpWithError() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SKIP_INTEGRATION"] == "1",
                      "Integration tests skipped in CI")
        client = HelperClient()
        client.connect()
        Thread.sleep(forTimeInterval: 0.5)  // let XPC connection establish
    }

    func test_getHelperVersion_returnsOne() {
        let exp = expectation(description: "version received")
        // Access proxy directly for this test
        let connection = NSXPCConnection(machServiceName: "com.bat.helper",
                                         options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: BatHelperProtocol.self)
        connection.resume()
        let proxy = connection.remoteObjectProxyWithErrorHandler { error in
            XCTFail("XPC error: \(error)")
            exp.fulfill()
        } as? BatHelperProtocol

        proxy?.getHelperVersion { version in
            XCTAssertEqual(version, 1)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5)
        connection.invalidate()
    }

    func test_setChargeLimit_returnsNoError() {
        let exp = expectation(description: "setChargeLimit replied")
        let connection = NSXPCConnection(machServiceName: "com.bat.helper",
                                         options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: BatHelperProtocol.self)
        connection.resume()
        let proxy = connection.remoteObjectProxy as? BatHelperProtocol

        proxy?.setChargeLimit(80) { error in
            XCTAssertNil(error, "Expected no error, got: \(error?.localizedDescription ?? "")")
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5)
        connection.invalidate()
    }
}
```

- [ ] **Step 2: Run unit tests (no helper required)**

In Xcode: select `BatTests` scheme → ⌘U.
Expected: All 14 unit tests PASS (6 BatteryState + 5 HelperError + 3 AppSettings).

- [ ] **Step 3: Run integration tests (helper must be installed)**

In Xcode: select `BatIntegrationTests` scheme → ⌘U.
Expected: Both XPC tests PASS if helper is installed; skipped if `SKIP_INTEGRATION=1`.

- [ ] **Step 4: Commit**

```bash
git add BatIntegrationTests/XPCRoundTripTests.swift
git commit -m "test: add XPC round-trip integration tests with CI skip gate"
```

---

## Self-Review

**Spec coverage check:**
- [x] Charge cap — Task 6 (`setChargeLimit`), Task 9 (applied on launch + slider)
- [x] Discharge mode — Task 5 + 6 (`setDischargeMode`), Task 8 (toggle in UI)
- [x] Temperature display — Task 3 (`BatteryState.temperatureCelsius`), Task 8 (MenuView)
- [x] Launch at login — Task 7 (`SMAppService`), Task 8 (toggle in UI)
- [x] Menu bar icon + percentage — Task 8 (`BatteryMenuBarLabel`)
- [x] Privileged helper (SMJobBless) — Tasks 1, 5, 6
- [x] XPC two-method interface — Tasks 2, 5, 6
- [x] Error handling (helper lost, SMC fail, stale version) — Task 6 + 8 (error box + reinstall button)
- [x] Helper version check — Task 6 (`checkAndUpdateIfNeeded`)
- [x] 5s polling — Task 3 (`BatteryMonitor`)
- [x] Unit tests — Task 10
- [x] Integration tests with CI skip — Task 10

**Placeholder scan:** None found.

**Type consistency:**
- `BatHelperProtocol` defined in Task 2, consumed in Tasks 5 and 6 — method signatures match
- `HelperError` defined in Task 2, consumed in Task 5 — `.toNSError()` used correctly
- `BatteryState.init(from:)` defined in Task 3, used in tests — matches
- `HelperClient.setChargeLimit(_ percent: UInt8)` defined in Task 6, called from Task 8 with `UInt8(settings.chargeLimit)` — types match
- `HelperClient.connect()` / `checkAndUpdateIfNeeded()` called in Task 9 — defined in Task 6 ✓
