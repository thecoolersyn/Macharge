# MacPowerFlow (Macharge)

Native macOS SwiftUI power-path telemetry and verified power-mode controller for Apple Silicon MacBooks. Built and tested on a MacBook Pro `Mac14,7` (Apple M2, 8 GB) running macOS 27.2.1 (build `26B131`).

**Read this first:** MacPowerFlow does **not** claim to hold a continuous regulated 5 W battery charge or discharge. On this Mac and OS, that current setpoint is not exposed. The app shows measured power and controls the hardware-backed modes that are actually available. A **Hybrid charge mode** approximates 1–5 W to the battery by spacing short, capped native-limit pulses (~13 W peak instead of Apple's ~20–25 W charge) using measured battery energy; it is an average, not a steady current setpoint. Full reasoning: [docs/RESEARCH_REPORT.md](docs/RESEARCH_REPORT.md) · [docs/FEASIBILITY_MATRIX.md](docs/FEASIBILITY_MATRIX.md) · [docs/evidence/](docs/evidence/README.md).

## What it does

- **Live power flow (unprivileged):** adapter input W/V/A, derived system power, signed battery power, SoC, temperature, charging state, adapter contract and PDOs, 90-second history chart. Power comes from live AppleSMC keys (`PDTR`, `VD0R`, `ID0R`, `B0AV`, `B0AC`, `B0AP`, `TB0T`, `AC-W`, `CHIE`); `systemPower = max(0, adapter − battery)`.
- **Native Charge Limit (80/85/90/95 or off):** uses macOS's own Manual Charge Limit through `PowerUI.framework` → `PowerUIAgent` → `powerd`. At the limit the battery rests (~0 W) and the adapter powers the Mac. Setting a limit below current SoC makes macOS drain the battery to it while the adapter stays attached (adapter input falls to ≈0.2 W).
- **Hybrid charge mode (1–5 W average to battery):** uses PowerUI only (no root). Each pulse opens the native limit by 1 point for 1 s, then returns to the current SoC as a hold ceiling. On this Mac that is ~13 W peak instead of the full ~20–25 W charge. A 4 Hz battery-power monitor measures each pulse's energy and spaces pulses by `energy / target` so the delivered average tracks 1–5 W; the adapter supplies system load plus that average. It needs SoC 80–98%, stops at 99%, and stopping leaves a native hold. This is an averaged pulse mode, not a continuous current setpoint.
- **Battery isolation (run on adapter):** holds the native Manual Charge Limit at the current SoC so battery current sits near ≈0 W and the Mac runs from the adapter, preventing apps from discharging the battery. Uses PowerUI only (no root), needs SoC 80–100%, and is mutually exclusive with hybrid and adapter isolation. Stops on unplug, SoC below 80%, or external limit change and restores the previous limit. If total system load exceeds the adapter's capability, firmware can still supplement from the battery; the battery readout shows any negative current. `self_test_battery_isolation.txt`.
- **Tabs & navigation:** left sidebar with Lucide icons for **Battery**, **Thermal**, **Diagnostics**, and a gear **Settings** entry at the bottom.
- **Thermal:** detects the Mac's fans through SMC `FNum`/`F0Ac`/`F0Tg`/`F0Mn`/`F0Mx`/`F0Md` (shows "No fans detected" when `FNum` is 0). Presets **Auto / Silent / Balanced / Full** plus a custom RPM slider; the maximum RPM is read from the SMC bounds automatically. Fan writes go through the root helper under a 12 s renewable lease and return to automatic on quit, lease expiry or helper shutdown; warns if Macs Fan Control is running and may override SMC keys. The logic-board view is **universal across MacBook families with fans**: it selects a layout from the detected model identifier, CPU brand string and live fan count, with family templates based on public iFixit teardowns (13-inch single-fan Pro, 13-inch four-port dual-fan Pro, 15-inch dual-fan Pro, 14-inch and 16-inch dual-fan Pro, 13-inch Intel Air, plus a passive fallback for fanless models). Layouts are selected from a model catalog sourced from Apple Support, EveryMac and the Stats project; unknown or future models fall back by detected fan count. Live temperatures are discovered generically from the SMC key table (Intel `TC*`/`TG*`/`TH*` and Apple Silicon `Tp*`/`Tg*` families) plus Apple HID temperature sensors — CPU/GPU in the SoC block, SSD/NAND, battery, Wi-Fi and PMU — with a °C/°F toggle. No sensor list is tied to the test M2. The fan rotates proportionally to live RPM and stays still at 0 RPM.
- **Diagnostics:** macOS version/build/kernel, model/chip, CPU topology, memory, display size/resolution/refresh rate, SSD model/manufacturer/serial/firmware/capacity with an on-demand 64 MB uncached speed test, battery cycles/health, and power-adapter contract plus manufacturer/serial when exposed by the adapter. Serial numbers display masked and reveal on hover.
- **Settings:** run at login (`SMAppService`), minimize to menu bar/tray (menu bar icon with Show/Hide/Quit; closing the window keeps the app running), and theme choice between **Frosted Glass** and native **Liquid Glass** (`glassEffect` on macOS 26+).
- **Lid-closed awake (low power):** plain `caffeinate` assertions do not override lid-close sleep on a MacBook. With the root helper installed, MacPowerFlow holds the kernel `SleepDisabled` switch (`pmset -a disablesleep 1`) while armed and on AC, with a 12 s renewable lease renewed every 2 s. The display stays off and no display-sleep or user-active assertions are created. A pre-existing `SleepDisabled=1` is left untouched on release.
- **Optional Adapter Isolation (`CHIE`):** the small root helper switches SMC `CHIE=0x08/0x00` under a 12 s renewable lease. It disables the native limit first (firmware ignores `CHIE` while a native limit is active), and restores the prior limit on release. Lease expiry, unplug, helper restart and normal quit reconnect the adapter automatically.
- **Safety:** readback verification for every write, failed-cut detection after 6 s, `Restore Apple Automatic` and `Emergency Reset`, and return to Apple automatic on quit if the app changed charge management. The helper writes only `CHIE` to SMC; other privileged actions are `SleepDisabled` via `pmset` and fan target/mode keys, each held with a renewable lease and readback.
- **Diagnostics:** live presence check for `CHIE`, `CHTE`, `CH0B`, `CH0C`, `bfD0/E0/F0`, `PDTR`, `PSTR`; notes explain why `PSTR` and registry `PowerTelemetryData` are not used for derived system power.

## What it deliberately does not do

- No continuous charge/discharge current setpoint. Hybrid mode is an energy-averaged pulse controller over the native SoC ceiling, not a steady 5 W current. `CHIM`/`CHBI`/undocumented `CH*` keys are read-only in this app; their semantics and safe ranges are unverified.
- No kernel extension, DriverKit extension, SIP change, or private entitlement. Core telemetry and native-limit control run as the logged-in user; the optional root helper is only needed for `CHIE`, lid-closed `SleepDisabled` and manual fan control.
- No simulated wattage or fake battery percentage control.

## Build and run

Requirements: Xcode 27 / Swift 6 (built with Xcode 27.3, Swift 6.4.4, macOS 27.3 SDK). No third-party dependencies.

```bash
swift test
./Scripts/build_app.sh
open build/MacPowerFlow.app

# Optional release disk image (build/MacPowerFlow-<version>.dmg + .sha256)
./Scripts/build_dmg.sh
```

The build script places the app at `build/MacPowerFlow.app` (ad-hoc signed) and bundles the helper binary and `Scripts/helper.sh`. `build_dmg.sh` packages that app with an Applications symlink and a short install note into a compressed DMG. The ad-hoc signature is not Developer ID notarized, so a downloaded copy may need right-click → Open on first launch.

Headless verification:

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

If building from this chat's confined shell, run `swift build` / `swift test` from Terminal instead: SwiftPM itself invokes `sandbox-exec`, which the shell's sandbox blocks.

### Optional root helper

Click **Install Helper…** in the Adapter Isolation panel. macOS asks for an administrator password once. The script installs:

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

The helper is optional. Without it, telemetry and the native charge limit still work; Adapter Isolation, lid-closed awake and manual fan control need the helper. The helper is currently installed on the test Mac (updated version with SleepDisabled and fan support); the bundled helper contains the latest fan readback refinements, so use **Update Helper…** after rebuilding if the installed copy is older.

## Project layout

```text
Sources/
  CSMC/                 AppleSMC user-client C shim (80-byte parameter block, read/write)
  CPowerUI/             PowerUISmartChargeClient Objective-C runtime bridge (80–100% limit, readback)
  MachargeCore/         Models + PowerMath, TelemetryReader, ChargeLimitController, HelperClient, PowerController
  Macharge/             SwiftUI app: dashboard, power-flow canvas, chart, control panels, self-tests
  macharge-helper/      Root daemon: CHIE and fan keys on SMC; SleepDisabled via pmset under lease
Tests/MachargeCoreTests/ Power-model unit tests
Scripts/                build_app.sh, helper.sh
docs/                   RESEARCH_REPORT.md, FEASIBILITY_MATRIX.md, evidence/
```

## Verified on this machine

- `Mac14,7`, Apple M2, macOS 27.2.1 (`26B131`), SIP enabled, no kexts.
- SMC key index: 1,758 keys. `CHIE` present (`hex_`, 1 byte); `CHTE/CH0B/CH0C/CH0I/CH0J` absent; `bfD0/E0/F0` listed but hollow/no key info (`kIOReturnNotPrivileged` unprivileged).
- Native hold at 85%: battery 0 W, adapter powers system (5.29 W idle, 15.88 W mean under 8-core load).
- Native drain (85→80): adapter 0.19 W, battery −6.30 W mean (range −4.49…−14.33 W), derived system 6.49 W; restored to 85% afterwards.
- Native charge (85→90): battery +20.41 W mean (max +22.34 W), adapter 27.22 W steady, system 6.81 W.
- `CHIE=0x08` via root helper: adapter 0.24 W, battery −19.40 W mean; `RELEASE` reconnects; 4 s lease expiry auto-reconnected; controller `--self-test-isolation`: hold PASS, release/restore PASS.
- Capped hybrid mode: 5 W target measured 4.59 W average (35 s, independent 10 Hz SMC meter) with 13.47 W peak battery power; 2 W target measured 2.18 W average with 13.52 W peak. Previously Apple's full charge pulses were ~20–25 W. `self_test_hybrid_5w.txt`, `self_test_hybrid_2w.txt`.
- Lid-closed awake: helper `SLEEP` lease verified (`sleepCapable=true`, `SleepDisabled=1`, hold/renew/expiry/release); `--self-test-lid`: PASS. `self_test_lid_awake.txt`. A live owned transition was also observed and tested while the lid was open: the helper set `SleepDisabled=1` itself when another tool released it, and an explicit `SLEEP 0` cleared it to 0 and the running app re-armed it within 2 s (owned=true). `helper_log_lid_awake.txt`.
- Battery isolation: `--self-test-battery-isolation` PASS at SoC 95%: active hold at 95%, battery +0.00 W, adapter 5.46 W; restored prior 80% limit afterwards. `self_test_battery_isolation.txt`.
- UI: frosted native window (`NSVisualEffectView`) with translucent cards; removed gradient/glow effects and continuous 8 fps Canvas redraw. Flow dots are display-linked (~30 Hz) and only run while power is actively flowing. Tabs and Settings rebuilt with Lucide icon templates; Liquid Glass uses native `glassEffect` when available.
- Thermal/modules: SMC `FNum=1`, `F0Mn=1199`, `F0Mx=7199`; helper `FANHOLD` wrote target/mode with readback and `FANAUTO` returned auto (verified via helper log and SMC reads). A separate Macs Fan Control install was running on the test Mac and can override the same keys; the Thermal tab warns about it. Temperature sensors are discovered by enumerating the SMC key table and classifying by sensor family plus HID sensor names; verified live CPU (`Tp*`), GPU (`Tg*`), SSD (`NAND CH0 temp`), battery (`gas battery`/`TB0T`), Wi-Fi (`TW0P`) and PMU (`PMU tdie`) readings on the test M2, with family templates and fallbacks covering other fan-equipped MacBook models. Unit tests cover model/family resolution incl. unknown-model fallback by fan count.
- Diagnostics: verified system/display/storage/adapter fields; serial numbers masked with hover tooltip.
- Unit tests: 9/9 pass; release bundle signed.

The 85% Manual Charge Limit used for the research experiments was restored after those experiments. Later UI/battery-isolation testing ended at the user's last setting (80% limit at SoC 95%). See [docs/evidence/README.md](docs/evidence/README.md) for raw traces and caveats.

## Research verdict in one paragraph

A programmable **mode** controller is achievable and implemented: live telemetry, native SoC-ceiling hold/drain through Apple's own power management, root `CHIE` adapter isolation with safe lease restore, and a pulsed hybrid approximation of 1–5 W battery charge using 1 s native-limit steps with measured-energy spacing (verified 4.59 W average at 5 W target and 2.18 W at 2 W target; peak ~13.5 W, not 20–25 W). A continuous **wattage** controller that holds +5 W charge or −5 W discharge while the adapter carries the rest is **not** achievable through macOS 27's public or verified private interfaces on this M2. Native drain and `CHIE` cut run the entire Mac from the battery with adapter input near 0.2 W; discharge power follows system load and varies (observed −6.3 W mean in native drain, and −5.4 W and −19.4 W in separate CHIE cuts) and native drain stops at the SoC limit. Charging is firmware-selected current (+20–22 W observed) gated only by a SoC ceiling; the hybrid mode only reduces the delivered average by spacing short capped pulses. Lid-closed low-power awake uses the kernel `SleepDisabled` switch (plain `caffeinate` assertions do not override lid-close sleep) held through the root helper with a lease. Details and citations: [docs/RESEARCH_REPORT.md](docs/RESEARCH_REPORT.md).
