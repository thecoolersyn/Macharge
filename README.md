<p align="center">
  <img src=".freemilk/icon.png" width="128" alt="MacPowerFlow icon">
</p>

<h1 align="center">MacPowerFlow</h1>

<p align="center">
  <strong>Native macOS power-path telemetry, verified battery controls and universal thermal diagnostics for Apple Silicon MacBooks.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-0A84FF" alt="Apple Silicon">
  <a href="https://github.com/thecoolersyn/Macharge/releases/latest"><img src="https://img.shields.io/github/v/release/thecoolersyn/Macharge?label=release&color=2ea44f" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/tests-9%2F9%20passing-2ea44f" alt="Tests">
</p>

<p align="center">
  <a href="https://github.com/thecoolersyn/Macharge/releases/latest"><strong>Download latest DMG</strong></a>
  &nbsp;·&nbsp;
  <a href="docs/RESEARCH_REPORT.md">Research report</a>
  &nbsp;·&nbsp;
  <a href="docs/FEASIBILITY_MATRIX.md">Feasibility matrix</a>
  &nbsp;·&nbsp;
  <a href="docs/evidence/README.md">Raw evidence</a>
</p>

<p align="center">
  <img src="docs/assets/demo.gif" width="820" alt="MacPowerFlow live demo: Battery power flow, universal Thermal board and Diagnostics">
</p>

MacPowerFlow is a small, native SwiftUI utility for Apple Silicon MacBooks. It reads real AppleSMC/IOKit telemetry, exposes only hardware-backed controls that were verified on the test machine, and never invents wattage or fake battery behavior.

> **Honest 5 W note:** MacPowerFlow does **not** claim to hold a continuous regulated 5 W battery charge or discharge — that setpoint is not exposed on this Mac/OS. Its **Hybrid charge mode** averages 1–5 W into the battery by spacing short, capped native-limit pulses (~13 W peak instead of Apple's ~20–25 W), measured by battery energy. It is an average, not a steady current setpoint. Full reasoning: [RESEARCH_REPORT.md](docs/RESEARCH_REPORT.md) · [FEASIBILITY_MATRIX.md](docs/FEASIBILITY_MATRIX.md).

## Highlights

| | |
|---|---|
| **Live power flow** | Adapter input W/V/A, derived system power, signed battery power, SoC, temperatures, charging state, USB-C PD contract/PDOs and a live power history chart. `systemPower = max(0, adapter − battery)`. |
| **Native charge limit** | Uses macOS's own Manual Charge Limit through `PowerUI.framework` → `PowerUIAgent` → `powerd` (80/85/90/95% or off). At the limit the battery rests and the adapter powers the Mac. |
| **Hybrid charge mode** | Averages 1–5 W into the battery using 1 s capped native-limit pulses spaced by measured pulse energy; stops at 99% SoC and leaves a native hold. |
| **Battery isolation** | Holds the native limit at the current SoC so apps run from the adapter instead of draining the battery. Unplugging pauses the hold and restores the previous limit, but while armed it keeps watching for the adapter and resumes isolation automatically at ≥80% SoC when reconnected. macOS 27's periodic battery calibration can temporarily override every manual limit; the app detects this (CALIBRATION OVERRIDE) and a brief unplug/reconnect clears it, after which isolation resumes automatically. |
| **Adapter isolation** | Optional root-helper `CHIE` cut under a renewable lease for running on battery with adapter input near zero. Lease expiry, unplug and quit reconnect the adapter automatically. |
| **Lid-closed awake** | Holds the kernel `SleepDisabled` switch (`pmset -a disablesleep`) through the root helper under a renewable lease. Plain `caffeinate` assertions do not override lid-close sleep. |
| **Universal Thermal tab** | Detects fans via SMC `FNum`/`F0*`, with Auto / Silent / Balanced / Full (max RPM) presets and a custom RPM slider. Fan blades spin proportionally to live RPM and stop at 0 RPM. While manual speed is active, the helper reasserts `F0Md`/`F0Tg` if another utility (such as Macs Fan Control) rewrites them, so max speed actually sticks. |
| **Universal logic-board view** | Selects layout templates for MacBook families with fans (13-inch single/dual-fan Pro, 14/15/16-inch dual-fan Pro, Intel Air, plus a fanless fallback) from the detected model identifier, chip and live fan count. |
| **Generic temperature discovery** | Enumerates the SMC key table and classifies Intel/Apple Silicon temperature families (`TC*`/`TG*`/`TH*`, `Tp*`/`Tg*`) plus Apple HID sensors, then shows CPU/GPU, SSD/NAND, battery, Wi-Fi and PMU temperatures with a °C/°F toggle. |
| **Diagnostics** | macOS version/build/kernel, model/chip, CPU topology, memory, display size/resolution/refresh, SSD model/manufacturer/serial/firmware/capacity with a 64 MB uncached speed test, battery cycles/health, and adapter contract/manufacturer/serial when exposed. Serial numbers are masked with hover reveal. |
| **Auto-save** | Selected tab (defaults to **Battery**), charge limit and on/off state, hybrid target, battery/adapter isolation, fan preset and custom RPM, theme, °C/°F unit, lid-awake and tray behavior are saved automatically and restored on launch. |
| **Themes & chrome** | Frosted Glass window (`NSVisualEffectView`) and Liquid Glass (`glassEffect` on macOS 26+), Lucide SVG icons, menu-bar tray mode with Show/Hide/Quit, and Run at login via `SMAppService`. |

<p align="center">
  <img src="docs/assets/thermal-board.png" width="820" alt="Universal Thermal tab showing the logic-board layout and live component temperatures">
</p>

## How the power modes actually work

**Live telemetry (unprivileged)** — Power comes from live AppleSMC keys (`PDTR`, `VD0R`, `ID0R`, `B0AV`, `B0AC`, `B0AP`, `TB0T`, `AC-W`, `CHIE`). Battery state, adapter contract and power source come from IORegistry/IOPowerSources.

**Native Charge Limit** — Uses `PowerUISmartChargeClient` via `PowerUI.framework` → `PowerUIAgent` → `powerd`. Setting a limit below the current SoC makes macOS drain the battery to it while the adapter stays attached (adapter input falls to ≈0.2 W). At the limit the battery rests (~0 W) and the adapter powers the Mac.

**Hybrid charge mode (1–5 W average)** — Uses PowerUI only (no root). Each pulse opens the native limit by 1 point for 1 s, then returns to the current SoC as a hold ceiling (~13 W peak on this Mac). A 4 Hz battery-power monitor measures each pulse's energy and spaces pulses by `energy / target` so the delivered average tracks 1–5 W; the adapter supplies system load plus that average. Needs SoC 80–98%, stops at 99%, and stopping leaves a native hold.

**Battery isolation** — Holds the native Manual Charge Limit at the current SoC so battery current sits near ≈0 W and the Mac runs from the adapter. Needs SoC 80–100%, no root, and is exclusive with hybrid and adapter isolation: turning one on switches the other off automatically (radio-style toggles). If total system load exceeds the adapter's capability, firmware can still supplement from the battery; the battery readout shows any negative current. Unplugging ends the active hold and restores the previous limit, but leaves isolation **armed**: it keeps watching, shows "WAITING FOR ADAPTER", and resumes automatically once the adapter is reconnected at ≥80% SoC. If macOS 27 starts its periodic battery calibration (`ChargingUpForGauging` / "Battery mitigations are in place, MCL will be ignored"), all native limits are temporarily ignored; the app shows **CALIBRATION OVERRIDE** and battery power shows the charging. A brief unplug/reconnect clears the override, and the armed isolation resumes automatically. See [`self_test_battery_isolation.txt`](docs/evidence/self_test_battery_isolation.txt).

**Adapter isolation (`CHIE`)** — The small root helper switches SMC `CHIE=0x08/0x00` under a 12 s renewable lease. It disables the native limit first (firmware ignores `CHIE` while a native limit is active) and restores the prior limit on release. Lease expiry, unplug, helper restart and normal quit reconnect the adapter automatically.

**Lid-closed awake** — With the root helper installed, MacPowerFlow holds `SleepDisabled=1` while armed and on AC, with a 12 s lease renewed every 2 s. The display stays off and no display-sleep or user-active assertions are created. A pre-existing `SleepDisabled=1` is left untouched on release.

**Fan control** — Reads `FNum`/`F0Ac`/`F0Tg`/`F0Mn`/`F0Mx`/`F0Md`; writes target/mode through the root helper with readback under a 12 s renewable lease. While manual speed is active, the helper checks the SMC fan keys every 200 ms and reasserts the target if another fan utility rewrites them; the Thermal tab also offers to quit Macs Fan Control and take over. It returns to automatic on quit, lease expiry or helper shutdown.

**Auto-save** — Preferences are persisted to `UserDefaults` as you change them and re-applied after the first telemetry sync on launch. The controller still validates conditions (adapter attached, SoC range, helper availability) and reports any error in the normal banner.

## What it deliberately does not do

- No continuous charge/discharge current setpoint. Hybrid mode is an energy-averaged pulse controller over the native SoC ceiling, not a steady 5 W current. `CHIM`/`CHBI`/undocumented `CH*` keys are read-only; their semantics and safe ranges are unverified.
- No kernel extension, DriverKit extension, SIP change or private entitlement. Core telemetry and native-limit control run as the logged-in user; the optional root helper is only needed for `CHIE`, lid-closed `SleepDisabled` and manual fan control.
- No simulated wattage or fake battery percentage control.

## Build & run

Requirements: Xcode 27 / Swift 6 (built with Xcode 27.3, Swift 6.4.4, macOS 27.3 SDK). No third-party dependencies.

```bash
swift test
./Scripts/build_app.sh
open build/MacPowerFlow.app

# Optional release disk image (build/MacPowerFlow-<version>.dmg + .sha256)
./Scripts/build_dmg.sh
```

`build_app.sh` builds a self-contained, ad-hoc signed `build/MacPowerFlow.app`, bundles the helper binary and `Scripts/helper.sh`, and uses `.freemilk/icon.png` for the app bundle icon. `build_dmg.sh` packages the app with an Applications symlink and a short install note into a compressed DMG. The ad-hoc signature is not Developer ID notarized, so a downloaded copy may need right-click → Open on first launch.

If building from a sandboxed shell, run `swift build` / `swift test` from Terminal: SwiftPM invokes `sandbox-exec`, which a confined shell can block.

### Headless verification

```bash
# Live telemetry + PowerUI + helper status; no window.
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test 1

# Full controller exercise (requires installed helper and an enabled native limit).
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test-isolation

# Capped hybrid charge exercise: target W (1–5), duration seconds.
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test-hybrid 5 45

# Lid-awake helper lease exercise (requires installed helper).
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test-lid

# Battery isolation exercise (run on adapter, hold at current SoC, restore prior limit).
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test-battery-isolation
```

### Optional root helper

Click **Install Helper…** in the app (Thermal tab or Battery → Adapter Isolation). macOS asks for an administrator password once. The script installs:

- `/Library/PrivilegedHelperTools/com.macharge.helper`
- `/Library/LaunchDaemons/com.macharge.helper.plist`
- socket `/var/run/macharge-helper.sock` (`root:admin`, `0660`)
- log `/Library/Logs/Macharge/helper.log`

Manual equivalent (as root):

```bash
./Scripts/helper.sh install /path/to/MacPowerFlow.app/Contents/Resources/macharge-helper
./Scripts/helper.sh status
./Scripts/helper.sh uninstall
```

The helper is optional. Without it, telemetry and the native charge limit still work; Adapter Isolation, lid-closed awake and manual fan control need the helper.

## Project layout

```text
Sources/
  CSMC/                 AppleSMC user-client C shim (80-byte parameter block, read/write, key enumeration)
  CPowerUI/             PowerUISmartChargeClient Objective-C runtime bridge (80–100% limit, readback)
  MachargeCore/         Models + PowerMath, TelemetryReader, MacModelCatalog, ChargeLimitController, HelperClient, PowerController
  Macharge/             SwiftUI app: dashboard, universal thermal board, power-flow view, panels, diagnostics, self-tests
  macharge-helper/      Root daemon: CHIE and fan keys on SMC; SleepDisabled via pmset under lease
Tests/MachargeCoreTests/ Power-model and Mac model-catalog unit tests
Scripts/                build_app.sh, build_dmg.sh, helper.sh
docs/                   RESEARCH_REPORT.md, FEASIBILITY_MATRIX.md, evidence/, assets/
.freemilk/icon.png      Project/app icon used by build_app.sh and the README
```

## Verified on this machine

<details>
<summary><strong>Mac14,7 · Apple M2 · macOS 27.2.1 (26B131) · SIP enabled · no kexts</strong></summary>

- SMC key index: 1,758 keys. `CHIE` present (`hex_`, 1 byte); `CHTE/CH0B/CH0C/CH0I/CH0J` absent; `bfD0/E0/F0` listed but hollow/no key info (`kIOReturnNotPrivileged` unprivileged).
- Native hold at 85%: battery 0 W, adapter powers system (5.29 W idle, 15.88 W mean under 8-core load).
- Native drain (85→80): adapter 0.19 W, battery −6.30 W mean (range −4.49…−14.33 W), derived system 6.49 W; restored to 85% afterwards.
- Native charge (85→90): battery +20.41 W mean (max +22.34 W), adapter 27.22 W steady, system 6.81 W.
- `CHIE=0x08` via root helper: adapter 0.24 W, battery −19.40 W mean; `RELEASE` reconnects; 4 s lease expiry auto-reconnected; controller `--self-test-isolation`: hold PASS, release/restore PASS.
- Capped hybrid mode: 5 W target measured 4.59 W average (35 s, independent 10 Hz SMC meter) with 13.47 W peak battery power; 2 W target measured 2.18 W average with 13.52 W peak. `self_test_hybrid_5w.txt`, `self_test_hybrid_2w.txt`.
- Lid-closed awake: helper `SLEEP` lease verified (`sleepCapable=true`, `SleepDisabled=1`, hold/renew/expiry/release); `--self-test-lid`: PASS. `self_test_lid_awake.txt`, `helper_log_lid_awake.txt`.
- Battery isolation: `--self-test-battery-isolation` PASS at SoC 95%: active hold at 95%, battery +0.00 W, adapter 5.46 W; restored prior 80% limit afterwards. `self_test_battery_isolation.txt`.
- Thermal/modules: SMC `FNum=1`, `F0Mn=1199`, `F0Mx=7199`; helper `FANHOLD` wrote target/mode with readback and `FANAUTO` returned auto. The helper now reasserts `F0Md=1` / `F0Tg=7199` when another utility changes them; verified held target with live fan >7100 RPM. Battery isolation stays armed across unplug and auto-resumes on adapter reconnect. Generic key-table/HID temperature discovery verified live CPU, GPU, SSD/NAND, battery, Wi-Fi and PMU readings. Model/family resolution and unknown-model fallback are covered by unit tests.
- Diagnostics: verified system/display/storage/adapter fields; serial numbers masked with hover tooltip.
- Unit tests: 9/9 pass; release bundle signed and DMG checksum verified.

The 85% Manual Charge Limit used for the research experiments was restored after those experiments. Later UI/battery-isolation testing ended at 80% limit. See [`docs/evidence/README.md`](docs/evidence/README.md) for raw traces and caveats.

</details>

## Research verdict in one paragraph

A programmable **mode** controller is achievable and implemented: live telemetry, native SoC-ceiling hold/drain through Apple's own power management, root `CHIE` adapter isolation with safe lease restore, and a pulsed hybrid approximation of 1–5 W battery charge using 1 s native-limit steps with measured-energy spacing (verified 4.59 W average at 5 W target and 2.18 W at 2 W target; peak ~13.5 W, not 20–25 W). A continuous **wattage** controller that holds +5 W charge or −5 W discharge while the adapter carries the rest is **not** achievable through macOS 27's public or verified private interfaces on this M2. Native drain and `CHIE` cut run the entire Mac from the battery with adapter input near 0.2 W; discharge power follows system load and varies (observed −6.3 W mean in native drain, and −5.4 W and −19.4 W in separate CHIE cuts) and native drain stops at the SoC limit. Charging is firmware-selected current (+20–22 W observed) gated only by a SoC ceiling; hybrid mode only reduces the delivered average by spacing short capped pulses. Lid-closed low-power awake uses the kernel `SleepDisabled` switch held through the root helper with a lease. Details and citations: [docs/RESEARCH_REPORT.md](docs/RESEARCH_REPORT.md).
