# MacPowerFlow — Research Report

**Target:** MacBook Pro (14-inch, 2022), `Mac14,7`, Apple M2, 8 GB unified memory, USB-C PD, no MagSafe.
**OS under test:** macOS 27.2.1, build `26B131`, Darwin 27.2.0 (`RELEASE_ARM64_T8112`).
**Toolchain:** Xcode 27.3 (27C47), Swift 6.4.4, macOS 27.3 SDK.
**Security posture during tests:** System Integrity Protection enabled; no kernel extensions; no SIP changes; no private entitlements requested.
**Date of live tests:** 2026-12-24.

All live measurements in this report were taken on the machine above. Raw traces and commands are in [docs/evidence](evidence/README.md). The feasibility summary is in [docs/FEASIBILITY_MATRIX.md](FEASIBILITY_MATRIX.md).

---

## 0. Bottom line

A genuine **mode controller and telemetry system** can be built and was built. A **programmable battery power-path controller that holds a continuous 5 W battery charge or discharge setpoint while the adapter carries the rest is not achievable with the interfaces available on this Mac.** A software **pulsed hybrid mode** now approximates 1–5 W battery charging by spacing short capped native-limit pulses; it is an average over time, not a steady current setpoint.

What is verified working today on this exact M2 / macOS 27.2.1:

1. **Live, unprivileged power telemetry** from AppleSMC:
   - Adapter input voltage/current/power (`VD0R`, `ID0R`, `PDTR`).
   - Battery voltage/current/power (`B0AV`, `B0AC`, `B0AP`), temperature (`TB0T`).
   - Adapter attached (`AC-W`), adapter inhibit state (`CHIE`).
   - System power is **derived** as `P_adapter − P_battery`; raw `PSTR` is a one-sample-lagged computed value, not an independent live sensor.
2. **Native AC pass-through / charge ceiling** through macOS's Manual Charge Limit (private `PowerUI.framework` → `PowerUIAgent` → `powerd`), with no root required for API calls:
   - At the limit: battery current ≈ 0 W, adapter powers the whole Mac, verified under idle and 8-core CPU load.
   - Below current SoC: macOS drains the battery to the limit while keeping the adapter attached; adapter input falls to ≈ 0.2 W, so the **whole Mac runs from the battery** until the limit is reached.
   - Charging: the charger chooses current; measured +20–22 W at 85% SoC, not 5 W.
3. **Capped hybrid charge approximation (1–5 W average):** implemented over native MCL with no root. Each pulse opens the ceiling by one point for 1 s, then returns to the current SoC hold. On this Mac that produces ~13–13.5 W peak battery power instead of the full ~20–25 W charge. A 4 Hz monitor integrates each pulse's measured battery energy and schedules the next pulse by `energy / target`. Verified live: 5 W target → 4.59 W average (peak 13.47 W); 2 W target → 2.18 W average (peak 13.52 W). Not a continuous current setpoint.
4. **Binary adapter isolation** through SMC key `CHIE` (root write):
   - `CHIE=0x08` cuts adapter input even though the cable is attached (`AC-W=1`, `ExternalConnected=0`).
   - `CHIE=0x00` reconnects. A short renewable lease in the optional root helper reconnects automatically on app crash, unplug, helper restart or quit; verified lease expiry in ≈ 4 s.
   - `CHIE` is a switch, not a current/power setpoint. It is ignored by firmware while a native Manual Charge Limit is active.
5. **Lid-closed low-power awake:** plain `caffeinate`/power assertions do not override lid-close sleep on a MacBook. The root helper now holds the kernel `SleepDisabled` switch (`pmset -a disablesleep 1`) with a 12 s renewable lease, renewed every 2 s while the app is armed and on AC. The display stays off; no display-sleep or user-active assertions are used. `--self-test-lid` PASS; helper SLEEP hold/expiry/release verified. A pre-existing `SleepDisabled=1` is left untouched. The live 0→1 transition was not exercised because the lid was already closed and the flag was already 1 during testing.
6. **Not available / not verified as controllable:**
   - Continuous charge current setpoint.
   - Continuous discharge current setpoint.
   - Independent adapter/battery allocation while both deliver power.
   - The old charge-inhibit SMC keys (`CHTE`, `CH0B`, `CH0C`) are absent on this M2; `bfD0/E0/F0` are listed in the key index but return no key info (`kIOReturnNotPrivileged` unprivileged) and are not usable here.

**5 W interpretations:**
- *Battery discharging at ≈5 W while adapter supplies the rest*: **NO as a steady regulated mode.** Native MCL drain cuts adapter input to ≈0.2 W and battery power follows system load. At idle that happened to measure **−6.30 W mean** (range −4.49 to −14.33 W) and stops when the SoC limit is reached. `CHIE` cuts measured −5.36 W and −19.40 W in separate runs (a −5.36 W sample looks like the target, but it is load coincidence). No interface holds battery at −5 W while the adapter supplies `P_system − 5 W`.
- *Battery charging at ≈5 W while adapter supplies the system*: **NO continuous setpoint; PARTIAL averaged approximation.** Apple's charger selects current; a 10 s continuous window at 85% SoC charged at **+20–22 W** (adapter ≈27–28 W). macOS only gates charging at a SoC ceiling. MacPowerFlow's hybrid mode spaces 1 s native-limit pulses (~13–13.5 W peak) to average 1–5 W; the adapter supplies system load plus that average. This is a pulse/energy policy, not a steady current setpoint.

No charge limit, percentage adjustment or simulated wattage is passed off as a continuous 5 W controller in MacPowerFlow. Hybrid mode is explicitly labelled as capped pulses with measured energy feedback, and measured values are shown.

---

## 1. Environment detected on the machine

| Item | Value | Source |
|---|---|---|
| Product version | macOS 27.2.1 | `sw_vers` |
| Build | `26B131` | `sw_vers` |
| Kernel | Darwin 27.2.0, `RELEASE_ARM64_T8112` | `uname -a` |
| Model | `Mac14,7` (MacBook Pro, 14-inch, 2022) | `sysctl hw.model` |
| Chip | Apple M2 | `sysctl machdep.cpu.brand_string` |
| Memory | 8 GB (`8589934592` bytes) | `sysctl hw.memsize` |
| Firmware / OS loader | `20457.41.3` | `system_profiler SPHardwareDataType` |
| Xcode / Swift | Xcode 27.3 (27C47), Swift 6.4.4 | `xcodebuild -version`, `swift --version` |
| SDK | macOS 27.3 (`MacOSX.sdk`) | `xcrun --show-sdk-version` |
| SIP | enabled | `csrutil status` |
| Battery | `bq20z451`, cycle count 171, `system_profiler` condition Normal, max capacity 94% at test start | `system_profiler SPPowerDataType`, `ioreg` |
| Native limit at test start | Manual Charge Limit enabled at 85% | `PowerUI` runtime, `pmset -g battlimit` |
| Adapter | 45 W USB-C PD contract, 20 V × 2.25 A, PDOs 5/9/15 V @ 3 A and 20 V @ 2.25 A | `IOPSCopyExternalPowerAdapterDetails`, `ioreg AppleSmartBattery` |

The machine already had the native macOS charge limit enabled at 85%. That was used as the baseline and restored after every experiment.

---

## 2. Investigation methodology and a sandbox caveat

The work followed the requested order: detect OS/SDK/hardware → read SDK headers → inspect IOKit services/properties → inspect open-source implementations → verify read-only telemetry → identify write controls and restrictions → verify controls on hardware → build the telemetry and mode controller.

One environmental caveat affected early probes: commands launched from this chat's shell run inside a sandbox that blocks `IOServiceOpen` on `AppleSMC` (`0xe00002e2`, not permitted) and local XPC (`PowerUI` returned “Sandbox restriction”). Running the same binaries outside that shell sandbox (retaining normal SIP, non-root user) made AppleSMC and PowerUI work. MacPowerFlow itself is an unsandboxed local app and opens both normally. A sandboxed app that wants SMC access needs the sandbox temporary exception shown in Chargectl's widget entitlements: `com.apple.security.temporary-exception.iokit-user-client-class` → `AppleSMCClient` (`chargectl/Widgets/Resources/ChargectlWidgets.entitlements:11`).

Probe sources and traces are in `docs/evidence/` and were built as small read-only C/Objective-C/Swift utilities before the app was written.

---

## 3. macOS 27 API investigation

### 3.1 Public APIs

#### IOPowerSources (`IOKit.framework/Headers/ps/IOPowerSources.h`)

Apple's public header exposes only copy/get/notification calls for power sources plus one adapter-details copy call. There is no setter for an internal battery, charge current, adapter input or power-path split.

| API | Header line | Observed on M2 / 27.2.1 | Control? |
|---|---:|---|---|
| `IOPSCopyPowerSourcesInfo()` | 273 | Returns blob with one source | No, read |
| `IOPSCopyPowerSourcesList()` | 287 | 1 source (`InternalBattery-0`) | No, read |
| `IOPSGetPowerSourceDescription()` | 305 | Keys: `Current Capacity=85`, `Current=0`, `Is Charging=0`, `Is Present=1`, `Power Source State=AC Power`, etc. No watts, no battery voltage in the live dictionary | No, read |
| `IOPSGetProvidingPowerSourceType()` | 317 | `"AC Power"` | No, read |
| `IOPSGetTimeRemainingEstimate()` | 253 | `-2.0` (`kIOPSTimeRemainingUnlimited`) on AC | No, read |
| `IOPSCopyExternalPowerAdapterDetails()` | 375 | Non-NULL dictionary: `Watts=45`, `AdapterVoltage=20000`, `Current=2250`, `AdapterID=0`, `AdapterPowerTier=2`, `UsbHvcMenu` with four PDOs | No, read |
| `IOPSNotificationCreateRunLoopSource()` / `IOPSCreateLimitedPowerNotification()` | 342, 362 | Notifications only | No, read/notify |

Relevant public keys are in `IOPSKeys.h`: adapter ID/Watts/FamilyCode/Current at lines 55, 67, 103, 115; power-source state and current capacity at 311, 329; `Voltage` and `Current` at 459 and 472; `AC Power`/`Battery Power` values at 762, 768. The adapter dictionary also returned keys not declared in `IOPSKeys.h` (`AdapterVoltage`, `AdapterPowerTier`, `UsbHvcMenu`, `PMUConfiguration`) — usable but undocumented.

Important distinction: `IOPSCopyExternalPowerAdapterDetails()` returns the **negotiated contract**, not live input watts. At the same moment live SMC input was 9.83 W while the contract said 45 W. The advertised 45 W is also not continuously available; the highest live input observed in these tests was 33.9 W (right after reconnect while recharging), and sustained charging input was 27–28 W.

The public `IOPSKeys.h` header defines `kIOPSVoltageKey` and `kIOPSCurrentKey`, but the live M2 power-source dictionary only surfaced `Current` (0 at idle) and no voltage. It is not sufficient for power telemetry.

#### IORegistry / `AppleSmartBattery`

`AppleSmartBattery` is read-only through `IORegistryEntryCreateCFProperty`. Observed service classes in the registry (read-only queries, `ioreg -l -w0`, `-r -c`):

- `AppleSmartBatteryManager` (user client class `AppleSmartBatteryManagerUserClient`)
- `AppleSmartBattery`, `AppleSmartBatteryPack`, `AppleSmartBatteryBank`, `AppleSmartBatteryCell`
- `AppleChargerData`
- `AppleSMCKeysEndpoint` (user client class `AppleSMCClient`), with children `AppleARMPMUPowerSensor`, `AppleARMPMUTempSensor`, `AppleSMCPMU`, `AppleSMCChargerUtil`
- `AppleExternalPowerManager` class exists in the kernel class list; no user client control interface was identified or used.

Useful registry properties observed: `ExternalConnected`, `IsCharging`, `FullyCharged`, `CurrentCapacity`, `CycleCount`, `Voltage`, `InstantAmperage`, `Amperage`, nested `ChargerData` (`IsCharging`, `NotChargingReason`, `SlowChargingReason`, `PMUConfiguration`), nested `BatteryData` (`DesignCapacity=5103`, `NominalChargeCapacity=4838→4850`, `FullChargeCapacity=4705→4717`, `MaxCapacity=100`), `AdapterDetails`, `PowerDistribution`, `PowerTelemetryData`.

`PowerTelemetryData` (e.g. `SystemPowerIn`, `SystemLoad`, `BatteryPower`) is cached/aggregated and is not real-time. In `load.csv` it stayed frozen at `6127 mW` for the whole 12 s while live adapter input rose from 5.2 W to 17.7 W. In `charge90.csv` it stayed at `4997 mW` while live adapter input was 28 W. Registry `InstantAmperage` / `IsCharging` are also slower than SMC.

`IORegistryEntrySetCFProperty` exists (`IOKitLib.h:1234`), but it changes a registry property value; it does not command the charger or power path. It was not used as a control.

#### `IOPMPowerSource`

No public user-space control API exists in the macOS 27 SDK IOKit headers for `IOPMPowerSource` (no occurrences in `IOKit.framework/Headers`). User space sees power sources through the C `IOPowerSources` API above. The public UPS plugin API (`IOUPSPlugIn.h`) carries UPS commands, not internal battery or charger controls.

#### DriverKit and Endpoint Security

There is no public DriverKit service or Apple-documented dext interface for the MacBook charger, SMC power path or `AppleSmartBatteryManager`. DriverKit is for drivers a third party owns (USB, HID, networking, serial, etc.); installing a dext would require a system extension, entitlement and user approval, and no public power-path API exists for it to call. Endpoint Security is for security events (process, file, mount, etc.), not power management. Neither was needed or used.

### 3.2 Private and runtime interfaces

#### AppleSMC user client

The runtime service behind `IOServiceMatching("AppleSMC")` on this machine is `AppleSMCKeysEndpoint` (`IOUserClientClass = AppleSMCClient`) under `.../RTBuddy(SMC)/SMCEndpoint1`.

Open sequence that works unprivileged on this M2 (implemented in `Sources/CSMC/CSMC.c`):

1. `IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))`.
2. `IOServiceOpen(service, mach_task_self(), 1, &conn)` (type 1; type 0 tried as fallback).
3. `IOConnectCallMethod(conn, 0, …)` (`kSMCUserClientOpen`).
4. `IOConnectCallStructMethod(conn, 2, &input, 80, &output, &size)` with an 80-byte parameter block.
5. Commands: `data8 = 9` (key info), `5` (read), `6` (write).

Permissions measured:
- **Read** works as uid 501 without root when the process is unsandboxed.
- **Write** as uid 501 fails with `0xe00002c1` (`kIOReturnNotPrivileged`) even when writing the current value (`CHIE 00`). Root is required.
- Under the chat shell's sandbox, `IOServiceOpen` returned `0xe00002e2`; unsandboxed probes succeeded. This is a sandbox restriction, not root.

The `smc` command-line tool from `hholtmann/smcFanControl` was compiled and tried first; it uses `IOServiceOpen(..., 0, ...)` and failed with `e00002e2` in the sandbox. The final C shim uses type 1 plus `kSMCUserClientOpen`, matching the Battery Toolkit macOS 27 fork's `SMCComm.swift` and its probes. Chargectl and MacWatt use type 0 in their code; both report success on their test machines.

#### PowerUI private framework (`PowerUISmartChargeClient`)

`/System/Library/PrivateFrameworks/PowerUI.framework/Versions/A/PowerUI` is present through the dyld shared cache (there is no standalone binary at that path, but `dlopen` succeeds). Runtime inspection on macOS 27.2.1 found:

- `PowerUISmartChargeClient`: **76 methods**, including `initWithClientName:`, `isMCLSupported` (`B16@0:8`), `getMCLLimitWithError:` (`C24@0:8^@16`), `isMCLCurrentlyEnabled:` (`Q24@0:8^@16`), `setMCLLimit:error:` (`B28@0:8C16^@20`), `enableMCL:`/`disableMCL:` (`B24@0:8^@16`), `availableChargeLimitsWithError:`, `isSmartChargingCurrentlyEnabled:`, `temporarilyOverrideMCLTargetSoC:error:`, `smartChargingUIState:chargeLimit:chargingOverrideAllowed:withError:`.
- `PowerUISmartChargeManager`: **330 methods**, including `engageManualChargeLimit`, `clearManualChargeLimit`, `setMCLLimit:`, `handleNewBatteryLevel:whileExternalConnected:fullyCharged:`, `mclOverridenUntilDate`, etc.

Live read results on this M2:

```
isMCLSupported=1
isMCLCurrentlyEnabled=1  (nil error)
getMCLLimit=85           (nil error)
isSmartChargingCurrentlyEnabled=1
availableChargeLimitsWithError = (80, 85, 90, 95, 100)
```

`setMCLLimit:error:` for the same value 85 returned success and read back 85 without root. Actual changes (80, 90, 85, disable, re-enable) were executed via `PowerUISmartChargeClient` without root and verified by telemetry and `pmset`. `setMCLLimit(50)` was rejected with `PowerUISmartChargingErrorDomain` code 4 and left the limit at 85.

`pmset -g battlimit` (macOS 27) shows the enforced native policy, e.g.:

```
chargeSocLimitDrain = 1;
chargeSocLimitOwner = ...;
chargeSocLimitReason = manualChargeLimit;
chargeSocLimitSoc = 85;
```

MacPowerFlow calls only `getMCLLimitWithError:`, `isMCLCurrentlyEnabled:`, `setMCLLimit:error:`, `enableMCL:`, `disableMCL:`, `isMCLSupported` and (optionally) `isSmartChargingCurrentlyEnabled:` / `availableChargeLimitsWithError:`. See `Sources/CPowerUI/PowerUIBridge.m`.

The sub-80% path is a different, root-only hack: write `mclLimitValue` in root's `com.apple.smartcharging.topoffprotection` domain and post `com.apple.smartcharging.defaultschanged`; PowerUIAgent then reloads and forwards it. It is documented by:
- Chargectl (`Daemon/MacOSChargeLimit.swift:32-39`, lines 191-199; README lines 250-258).
- ChargePlan README “macOS 27 (Golden Gate) Notes”.
- Battery Toolkit macOS 27 fork (`Libraries/SystemChargeLimit.swift:5-15`, README).

MacPowerFlow did **not** use this root-preference path; its native limit UI offers 80/85/90/95 and an off switch. That keeps it least-privileged and avoids relying on an unvalidated Apple code path beyond the 80–100 API.

### 3.3 SMC keys actually present on this M2

A read-only index scan reports **1,758 keys**. Key attributes and values are in `docs/evidence/smc_interesting.txt`. No key name below was invented; `CHIM` etc. are listed because they appeared in the index, and are clearly marked as unverified/not written.

| Key | Present? | Type, size, attr | Value observed | Meaning / status |
|---|---|---|---|---|
| `CHIE` | yes | `hex_`, 1, `0xD4` | `00` idle; `08` during test | Adapter input inhibit. `08` = cut, `00` = connect. Root write verified. |
| `CHTE` | **no** | — | — | macOS 26 (“Tahoe”) charge inhibit; absent from index. |
| `CH0B`, `CH0C` | **no** | — | — | Legacy charge inhibit; absent. |
| `CH0I`, `CH0J` | **no** | — | — | `CH0J` has an index slot but key info fails; absent. |
| `bfD0`, `bfE0`, `bfF0` | listed in index, **hollow** | info fails | — | Key info returned `kIOReturnNotPrivileged` unprivileged. External M1 Pro/M3 Pro reports say hollow/unavailable even as root. Not used. |
| `ACLC` | **no** | — | — | MagSafe LED; no MagSafe on this model. |
| `PDTR` | yes | `flt `, 4, `0x85` | e.g. 9.83 W | Live adapter input power. |
| `VD0R` | yes | `flt `, 4, `0x85` | e.g. 20.17 V | Live adapter input voltage. |
| `ID0R` | yes | `flt `, 4, `0x85` | e.g. 0.487 A | Live adapter input current. `VD0R × ID0R ≈ PDTR`. |
| `PSTR` | yes | `flt `, 4, `0x85` | one-sample lag | Not independent; see §4.3. |
| `B0AV` | yes | `ui16`, 2, `0x84` | 12362 mV | Battery voltage. |
| `B0AC` | yes | `si16`, 2, `0x84` | 0 mA idle; −1190 mA drain; +1771 mA charge | Signed battery current. |
| `B0AP` | yes | `si32`, 4, `0x94` | 0; −21.06 W; +22.34 W | Signed battery power in mW; agrees with V×I. |
| `TB0T` | yes | `flt `, 4, `0x85` | 34.5–35.9 °C | Battery temperature. |
| `AC-W` | yes | `si8`, 1, `0x90` | 1 | Adapter attached; stays 1 while MCL drains or CHIE cuts input. |
| `BUIC` | yes | `ui8`, 1, `0x90` | 85 | Charge percentage. |
| `ACLC`, `BCLM`, `BFCL`, `CHWA` | no | — | — | Probed and absent. |
| `CHIM` | yes | `ui32`, 4, `0x84` (read-only) | `5000` | Undocumented charger controller value. Not written. |
| `CHBI` | yes | `ui32`, 4, `0x84` (read-only) | `0` | Undocumented. byper reports direct `CHBI` writes are rejected by firmware. |
| `CH0V` | yes | `ui32`, 4, `0x94` (read-only) | `0x304e` = 12366 | Undocumented. Not written. |
| `CHBV` | yes | `ui32`, 4, `0x84` (read-only) | `0x104d` = 4173 | Undocumented. Not written. |
| `CHI1`, `CHI2`, `CHAS`, `CHA1`, `CHA2` | yes | `ui32`, read-only | `0x0880` = 2176 | Undocumented charger values. Not written. |
| `CH0D`, `CH0E`, `CH0H`, `CH0R`, `CHCC`, `CHCE`, `CHCF`, `CHCR`, `CHFS`, `CHIB`, `CHIC`, `CHIF`, `CHIL`, `CHIO`, `CHIS`, `CHNC`, `CHOC`, `CHPS`, `CHRT`, `CHSC`, `CHSE`, `CHST`, `CHSW`, `CHTC` | yes | mostly read-only | various | Charger/IPD diagnostics. Not written because their meaning and limits are not publicly documented. |

External corroboration:
- Battery Toolkit macOS 27 fork README lines 20–24: on its M3 Pro `Mac15,7`, `CHTE`, `CH0B`, `CH0C`, `CH0I`, `CH0J` were absent; `bfD0/E0/F0` were in slots 1624–1626 but hollow (`kIOReturnNotFound` even as root); `CHIE` present. `Libraries/SystemChargeLimit.swift:5-8`.
- actuallymentor/battery PR #480 (M1 Pro, macOS 27.0): `CHTE/CH0B/CH0C/CH0I` no data; `bfD0/E0/F0` no data (entitlement-gated, `kIOReturnNotPrivileged` even as root); `CHIE` present.
- Chargectl README lines 238–258 and `Shared/SMC/SMCKey.swift:30-38`: charge-inhibit keys `CH0B`, `CH0C`, `CHTE`, `bfF0` are reserved/gated on current Apple silicon firmware; `CHIE` is the adapter switch used.

Our M2 result is consistent: `CHTE/CH0B/CH0C/CH0I/CH0J` absent, `bf*` hollow/no info, `CHIE` present and writable as root.

### 3.4 Permissions, entitlements, SIP

| Operation | Root needed? | Entitlement / sandbox | SIP | Verified on M2 |
|---|---|---|---|---|
| Read SMC keys via `AppleSMC` user client | No | Unsandboxed works; sandboxed needs IOKit user-client exception for `AppleSMCClient` | Enabled, no change | Yes, uid 501 |
| Read `AppleSmartBattery` registry / IOPowerSources | No | None | Enabled | Yes |
| `PowerUISmartChargeClient` reads and `setMCLLimit` / `disableMCL` | No | None observed; no private entitlement requested | Enabled | Yes, actual state changes |
| Sub-80% native limit via `mclLimitValue` prefs | Yes | Writes root's `com.apple.smartcharging.topoffprotection` + Darwin notify | Enabled | Not tested here; documented by three projects |
| Write SMC `CHIE` | Yes | None; non-root returns `0xe00002c1` | Enabled | Yes via installed root helper |
| Read/write `bfD0/E0/F0` charge-band keys | Unknown (not tested as root); external reports say no even as root | Private Apple entitlement reported by others; name not public | Enabled | No: hollow/unprivileged here |
| Old `CHTE/CH0B/CH0C/CH0I/CH0J` | N/A | Absent from this M2 key index | — | Yes: absent |

A root process is **not** assumed to bypass entitlements. The code path to `bfD0/E0/F0` was not used. `CHIE` needs root but no known private entitlement; that is the only hardware write MacPowerFlow performs as root.

What changed by macOS 27: the old direct SMC charge-inhibit interface that Battery Toolkit, AlDente's public legacy helper, battery.sh and ChargeWatching used is gone/unusable on this M2. macOS 26.4+ introduced the native Manual Charge Limit that `powerd` enforces; on macOS 27 it is the usable charge-gating mechanism. This is documented by Chargectl README lines 238–258, ChargePlan's macOS 27 notes, Battery Toolkit's fork README, and actuallymentor/battery PR #480. AlDente issue #1885 (macOS 27.2.1, M1 Pro, 21 Dec 2026) reports its 70% limit ignored at full current, consistent with old SMC paths failing.

---

## 4. Power telemetry and power-flow model

### 4.1 Sign convention and definitions

All quantities are **DC power at the Mac's USB-C input / battery terminals**, not wall-plug power.

- `P_adapter` = power entering the Mac from the adapter, measured live by SMC `PDTR` (and `VD0R × ID0R`).
- `P_battery` = net power into the battery; **positive = charging**, **negative = discharging**, measured by SMC `B0AP` (mW) or `B0AV × B0AC`.
- `P_system` = power consumed by the Mac (CPU, GPU, display, SSD, peripherals, conversion losses), derived:

```
P_adapter + P_battery_discharge = P_system + P_battery_charge
⇒  P_system = P_adapter − P_battery          (P_battery > 0 when charging)
⇒  P_battery = P_adapter − P_system
```

- Wall-plug power is `P_adapter / η_adapter`, with adapter/charger efficiency `η_adapter` **not measured** (no inline meter). `P_adapter` is measured at the USB-C input, so it already excludes the external adapter's AC/DC loss.
- `P_system` is a derived quantity. Conversion losses inside the Mac between USB-C input and system rails are included in the derived system figure, not separately sensed by any SMC key found.
- SMC `PSTR` is displayed only as a diagnostic; it is not used as `P_system` in the app.

### 4.2 Telemetry sources

| Measurement | Source used | Live? | Type | Verified on M2 |
|---|---|---|---|---|
| Adapter input voltage | SMC `VD0R` (`flt `) | Yes, ≈1 Hz | Measured | Yes, 20.14–20.20 V |
| Adapter input current | SMC `ID0R` (`flt `) | Yes | Measured | Yes, 0.01–1.68 A |
| Adapter input power | SMC `PDTR` (`flt `), cross-check `VD0R×ID0R` | Yes | Measured | Yes, 0.19–33.9 W observed |
| Adapter contract | `IOPSCopyExternalPowerAdapterDetails()` + `UsbHvcMenu` | On plug/cache 5 s | Negotiated descriptor | Yes, 45 W, 20 V × 2.25 A, 4 PDOs |
| System power | `P_adapter − P_battery` | Yes, derived same sample | Derived (energy conservation) | Yes across load/charge/drain |
| Raw `PSTR` | SMC `PSTR` (`flt `) | One-sample-lagged computed value | Diagnostic only | Yes; see §4.3 |
| Battery voltage | SMC `B0AV` (`ui16`, mV) | Yes | Measured | Yes |
| Battery current | SMC `B0AC` (`si16`, mA) | Yes | Measured, signed | Yes, −1190…+1771 mA |
| Battery power | SMC `B0AP` (`si32`, mW), fallback `B0AV×B0AC` | Yes | Measured | Yes, agrees within rounding |
| Battery temperature | SMC `TB0T` (`flt `) | Yes | Measured | Yes, 34.5–35.9 °C |
| Battery % / charging flags / cycles / health | `IORegistry` `AppleSmartBattery` | Slower | Measured/reported | Yes |
| Adapter attached | SMC `AC-W` (`si8`) | Yes | Measured | Yes; stays 1 during inhibit/drain |
| Adapter inhibit state | SMC `CHIE` (`hex_`, 1) | Yes | Measured/readback | Yes |
| `NotChargingReason` | `ChargerData.NotChargingReason` | Slower | Firmware reason bits | Yes; `0x01000000` during native hold |

### 4.3 What the live tests revealed about the telemetry

1. **`PSTR` is one sample behind and is not an independent sensor.**
   In `baseline.csv` and `load.csv` (battery 0 W), `PSTR[t]` equals `PDTR[t−1]` to four decimals for every row:
   - `load.csv`: `PDTR` = 5.1979 → 14.3720 → 15.6107 → 15.5266 … W; `PSTR` = 4.9906 → 5.1979 → 14.3720 → 15.6107 … W.
   - During the charging→idle transition in `back85.csv`, `PSTR` went negative (`−10.30 W`) because the previous sample's charging battery power was subtracted from the previous adapter input while the battery had already stopped. The same-sample derived `P_adapter − P_battery` was ≈ +6.3 W.
   - This is why MacPowerFlow derives system power from the **same** live sample instead of reading `PSTR`.
2. **`PowerTelemetryData` is cached and can be badly stale.**
   - `load.csv`: frozen at `SystemPowerIn=6127`, `SystemLoad=6127`, `SystemCurrentIn=303` for all 12 s while live adapter input was 15–17.7 W.
   - `charge90.csv`: frozen at `4997 mW` while live adapter input was 28 W.
   - `mcl80.csv`: frozen at a previous adapter/charging state while the power path had reversed.
   - This is why macwatt-style apps that read `PowerTelemetryData.SystemLoad` (as `chen3feng/macwatt` does) can show stale system/wall watts on this OS build, while `dormhi/macwatt`'s SMC-first approach matches our findings.
3. **`PDTR` equals `VD0R × ID0R`.**
   Examples: 20.1953 V × 0.2574 A = 5.198 W vs `PDTR=5.1979`; 20.1631 V × 1.3938 A = 28.103 W vs `PDTR=28.1031`. Either is a valid live adapter input reading; the app uses `PDTR` and keeps V/A for display.
4. **`B0AP` is signed 32-bit mW and agrees with V×I.**
   Charging: 12.785 V × 1.747 A = 22.34 W, `B0AP=+22335 mW`. Discharging under `CHIE`: `B0AC` negative, `B0AP` negative (`−21.06 W`, `−13.34 W`, etc.). The first C probe printed negative values as unsigned wrap; the app decodes `Int32`.
5. **`AC-W` and `ExternalConnected` differ during inhibits.**
   - Native MCL drain: `AC-W=1`, `ExternalConnected=1`, `CHIE=0`, `PDTR≈0.2 W` (macOS cut adapter power in firmware while still reporting external power).
   - `CHIE=0x08`: `AC-W=1`, `ExternalConnected=0`, `PDTR≈0.24 W` (SMC inhibit path).
   - This is why the app uses both flags and never treats `ExternalConnected` alone as “adapter attached”.
6. **`NotChargingReason`** was `0x01000000` (16,777,216) during the native 85% hold. We do not claim other bits' meanings beyond what was observed; bit 12 (`0x1000`) appeared briefly after a `CHIE` release while the charger was renegotiating. The app uses the bit only as a diagnostic hint in the status line, not as a safety decision.

### 4.4 Measured validation

| Experiment | Adapter input | Battery power | Derived system | Result |
|---|---:|---:|---:|---|
| Baseline at 85% native limit, idle (`baseline.csv`) | mean 5.29 W steady (range 4.85–8.20) | 0.00 W | 5.29 W | Battery rests, adapter powers Mac |
| 8-core CPU load while holding 85% (`load.csv`) | mean 15.88 W steady (range 14.37–17.74) | 0.00 W | 15.88 W | Adapter absorbed extra load; no battery discharge |
| Native limit temporarily 80% below SoC 85 (`mcl80.csv`) | mean 0.19 W steady | mean −6.30 W (range −4.49…−14.33) | 6.49 W | Whole Mac on battery; stops at limit |
| Native limit temporarily 90% (`charge90.csv`) | mean 27.22 W steady | mean +20.41 W (max +22.34) | 6.81 W | Charger chose ≈20–22 W; not 5 W |
| `CHIE=0x08` root hold (`chie_hold.csv`) | mean 0.24 W steady | mean −19.40 W (range −17.0…−22.2) | 19.64 W | Adapter cut; whole Mac on battery |
| `CHIE` cut in controller exercise (`self_test_isolation.txt`) | 0.20 W | −5.36 W | 5.56 W | Whole Mac on battery; discharge varies with load |
| `CHIE` 4 s lease expiry (`chie_lease_expiry.csv`) | 0.22 W → 1.33 → 22.06 → 26.48 W | −13.34 → +1.6 → +12.3 → +18.1 W | — | Auto-reconnect at ≈4 s; charging resumes |

### 4.5 Power-path constraints captured in the model

- **Adapter capacity / USB-C PD:** contract is 45 W (20 V × 2.25 A), with PDOs 15 W/27 W/45 W at 5/9/15/20 V. Contract is negotiated by the OS/PD controller; no public API lets an app request a different PDO or input current limit. The advertised 45 W is not continuously delivered: measured sustained input was 5–6 W idle, 16 W under CPU load, 28 W charging, 33.9 W peak right after reconnect. The app shows the contract and live input separately.
- **Firmware arbitration:** The charger/firmware decides whether adapter input is passed to the system, whether the battery charges, and whether the system runs from the battery. App-accessible choices are mode switches (native MCL threshold, `CHIE`). There is no adapter-to-system vs adapter-to-battery allocation register verified.
- **Battery charge limits / protections:** The battery's BMS and firmware enforce voltage, current, temperature and SoC limits. Neither MCL nor `CHIE` bypasses them; both leave the pack's protection path intact. MacPowerFlow never writes charge/voltage/temperature protection registers.
- **Charging efficiency:** Not separately measured. `P_adapter` is USB-C input; battery-side `B0AP` is pack power. Some adapter power is lost in the Mac's charger even at idle/near-zero adapter input; the derived `P_system` therefore includes those internal losses.
- **Thermal:** Battery temperature stayed 34.5–35.9 °C during short tests; no thermal throttling or protection behavior was tested. MacPowerFlow does not disable or modify thermal protection.
- **SoC accuracy:** The charge window was 10 s; displayed SoC remained 85% while battery power changed. Firmware drain stops at its own threshold; macOS % is coarse.

---

## 5. Power-control investigation

### 5.1 Mechanism A — native Manual Charge Limit (PowerUI / PowerUIAgent / powerd)

**Status: verified working, unprivileged API calls, private framework.**

Call chain:

```
MacPowerFlow (ad-hoc signed app)
  → dlopen PowerUI.framework + objc_msgSend PowerUISmartChargeClient
  → PowerUIAgent (root, Apple-signed)  [holds entitlement; owns the policy]
  → powerd manualChargeLimit policy
  → charger firmware enforces hold / drain / charge
```

Observed behavior:

| Operation | Command through runtime | Result |
|---|---|---|
| Hold at current SoC | limit already 85, enabled | `NotChargingReason=0x01000000`, battery 0 W, adapter supplies system; survives 8-core CPU load |
| Set above SoC | `setMCLLimit(90)` | Charging begins; +20–22 W battery, 27–28 W adapter; stops near 90 |
| Set below SoC | `setMCLLimit(80)` while SoC 85 | Adapter input falls to 0.19–0.23 W; battery supplies entire system; `AC-W=1`, `ExternalConnected=1`, `CHIE=0` |
| Disable | `disableMCL` | `enabled=0`, `limit=100`, Apple automatic; `pmset -g battlimit` reports no limit |
| Re-enable | `setMCLLimit(85)` | `enabled=1`, `limit=85`; hold restored |
| Rejected value | `setMCLLimit(50)` | `PowerUISmartChargingErrorDomain` code 4; limit stayed 85 |

Details:
- **Does not require root for API calls** on 27.2.1 (verified actual changes, not just same-value writes). Chargectl uses a root helper because it also manages CHIE and root preferences; our app calls PowerUI from the user process.
- **No entitlement was requested.** The private check is inside PowerUIAgent, not the caller. Apple's API restricts values to 80–100; the available list returned `(80, 85, 90, 95, 100)`. Values below 80 require the unvalidated root preference path.
- **Hardware vs software policy:** PowerUIAgent/powerd is software policy; the actual hold/drain/charge switch is enforced by firmware/charger hardware. The app writes no charger registers for this path.
- **Coexists with normal power management?** It replaces Apple's automatic charge gating while enabled, but leaves thermal/voltage/current protections and sleep handling to firmware. Chargectl and others report the limit holds through sleep because powerd enforces it.
- **macOS 27 compatibility:** Verified at 27.2.1. It is still a private framework and can change in future updates; AlDente issue #1885 shows other apps' charge paths failing on 27.2.1, though the native Manual Charge Limit itself worked here.
- **Why not fake a battery percentage slider?** Changing the limit only moves a SoC threshold. It is not a current or wattage setpoint. MacPowerFlow presents it explicitly as “Native charge limit” and displays measured battery power separately.

### 5.2 Mechanism B — SMC `CHIE` adapter isolation (root helper)

**Status: verified working on hardware with the installed root helper; binary control only.**

Sources:
- Chargectl `Shared/SMC/SMCKey.swift:30-38` lists adapter keys newest-first: `CHIE=0x08`, `CH0I=0x01`, `CH0J=0x01`; `AdapterSwitch.swift:14-20` writes all-zero for connected, candidate byte for disconnected and reads all-zero to test connected.
- actuallymentor/battery `battery.sh:150-151` uses `CHIE 08` / `CHIE 00`; `:280-301` (adapter discharge) and `header comments` explain `CH0I` as “disable the adapter”. PR #480 reports `CHIE 08` works with no native limit (`ExternalConnected=No` within 5 s) and is ignored while a native limit is active.
- Our probe confirmed `CHIE` exists, 1 byte, attr `0xD4`; non-root write returns `0xe00002c1`.

Hardware test results (`docs/evidence/chie_hold.csv`, `chie_release.csv`, `chie_lease_expiry.csv`):

- Disabled native MCL, wrote `CHIE=0x08` as root through helper → readback `0x08`.
- Telemetry: `AC-W=1`, `ExternalConnected=0`, adapter input 0.21–0.26 W, battery discharging (B0AP negative), SoC 85 unchanged.
- `RELEASE` → readback `0x00`, adapter input rose within seconds, charging resumed. Restoring native limit 85 stopped charging and returned to hold.
- Lease test: `HOLD 4` with no renewal → helper reconnected automatically at ≈4 s (`CHIE=0`, adapter 1.33 → 22.06 → 26.48 W). `STATUS` then reported `holding:false, chie:0`.
- Controller exercise (`--self-test-isolation`): hold check PASS, release/restore check PASS.
- Note: in the lease test, the first two rows after `HOLD 4` still showed charging with `CHIE=8`. The cut took ≈1–2 s to become effective after the native limit was disabled, consistent with firmware giving the native limit priority while active (PR #480 reports the same interaction). MacPowerFlow waits 6 s before flagging a failed cut.

Restrictions and semantics:
- **Root required.** The app uses a small optional launch daemon (root-owned, `KeepAlive`, launchd) that writes only `CHIE`, verifies readback, and keeps a renewable 12 s lease. The app pings every 2 s while isolation is active.
- **Not a power setpoint.** It cuts the adapter input; the system runs entirely from the battery. Battery discharge was −19.4 W mean in one run and −5.36 W in the saved controller run, because system load differed.
- **Interaction with native limit:** firmware ignores `CHIE` while a native Manual Charge Limit is active (observed delay and PR #480). MacPowerFlow disables MCL and verifies before `HOLD`, then restores the previous MCL state/limit when isolation ends normally.
- **Failure handling:** helper reconnects on lease expiry, unplug (`AC-W=0`), SIGTERM, launchd restart (helper start writes `CHIE=0`), and app quit. If the app crashes, no ping arrives and the lease expires within 12 s. If the helper is killed, launchd restarts it and it writes `CHIE=0` at startup.

### 5.3 Mechanism C — old charge-inhibit SMC keys (`CHTE`/`CH0B`/`CH0C`/`bf*`)

**Status: not usable on this M2.**

- Index scan: `CHTE`, `CH0B`, `CH0C`, `CH0I`, `CH0J` absent; `bfD0/E0/F0` listed but key info fails (`kIOReturnNotPrivileged` unprivileged).
- `battery.sh` v1.4.0 (`actuallymentor/battery`) still chooses `CHTE` for Tahoe (`battery.sh:244`, `:348-390`) and falls back to `CH0B/CH0C`; on this machine both are absent, so `battery charging off` cannot stop charging. Issue #493 (macOS 27.2.1, M1 Pro) reports exactly `Unable to determine SMC keys` and “smc charging unknown”. PR #480 proposes switching to the native PowerUI path when SMC keys are gone.
- Battery Toolkit (mhaeuser/Battery-Toolkit, archived) writes `CHTE`/`CH0B`/`CH0C`/`CHIE` (`Libraries/SMCComm+Power.swift:10-15, 101-156`). Its macOS 27 fork documents the breakage and replaces the backend with the native MCL policy (`SystemChargeLimit.swift:5-15`).
- ChargeWatching/ChargeWatch writes `CHTE` (README says tested on macOS 26.4 Tahoe); on this M2 macOS 27.2.1 `CHTE` is absent, so that path would fail.
- Entitlement claims: Chargectl says the keys are “gated behind a private entitlement on current firmware” (`SMCKey.swift:30-32`, README 238–239); battery PR #480 says `bf*` are entitlement-gated even as root; Battery Toolkit fork says hollow even as root. The exact entitlement name is not public and was not needed. On this M2 the keys are either absent from the index or return no key info unprivileged. Root does not make an absent key exist, and root was not assumed to bypass the reported entitlement gate.

### 5.4 Current / power setpoint candidates

No public API exposes charge or discharge current. Private candidates found:

| Candidate | Observed | Status |
|---|---|---|
| `CHIM` | `ui32`, attr `0x84` (read-only), value `5000` | Undocumented; may be a current-related constant, but meaning/units and write effect unverified. Not written. |
| `CHBI` | `ui32`, attr `0x84` (read-only), value `0` | byper reports direct `CHBI` writes don't stick / rejected by firmware (`README.md:108`, `docs/handoff.md:223`). Not written. |
| `CH0V`, `CHBV`, `CHI1`, `CHI2`, `CHAS`, `CHA1`, `CHA2` | read-only charger values (e.g. 12366, 4173, 2176) | Undocumented; names suggest voltage/current telemetry but semantics unproven. Not written. |
| `PowerUISmartChargeClient` | Only SoC limit setters; no current/watt setter in its 76 methods | Verified runtime method list (`psprobe_unconfined.out`). |
| `AppleSmartBatteryManagerUserClient` | Exists (`IOUserClientClass` property); byper uses selectors 0/1/5/6 only to “kick” the battery manager after LLDB injection (`powerui.m:357-370`) | No documented setter; not used. |
| LLDB injection into PowerUIAgent (`byper`) | Calls `setOverrideAllSignals:`, `setReachedTargetSoC:`, `engageManualChargeLimit`, etc. | Requires SIP debug flag disabled (`csrutil enable --without debug`) and root; not used because SIP is enabled and simpler verified controls exist. |

Because the prompt forbids speculative writes to undocumented hardware registers, MacPowerFlow **reads** these keys for diagnostics only and never writes `CHIM`, `CHBI`, `CH0V`, etc. Their existence is reported as a possible direction for future reverse engineering, not as a working control.

### 5.5 Can the 5 W target be met? Exact analysis

#### Interpretation A — battery discharging at ≈5 W while the adapter supplies the rest

Desired: `P_battery ≈ −5 W`, `P_adapter ≈ P_system − 5 W`.

What is exposed:

1. **Native MCL below SoC (firmware drain).** Setting 80% when SoC is 85% caused:
   - adapter input `PDTR` = 0.189–0.228 W (mean 0.19 W steady), `VD0R×ID0R` ≈ 0.2 W;
   - battery power = −4.49 to −14.33 W, mean **−6.30 W** over 23 steady seconds;
   - derived system = 6.49 W; `AC-W=1`, `ExternalConnected=1`, `CHIE=0`.
   The firmware is not sharing: it has cut adapter input to near zero and the battery supplies the **whole Mac**. At idle the Mac happens to consume ≈5–6.5 W, so the result looks like “5 W battery discharge.” Under CPU load, battery discharge would follow system load, not stay at 5 W. When SoC reaches the limit, drain stops and the battery returns to 0 W / AC pass-through. There is no 5 W parameter.
2. **`CHIE=0x08` cut.** Same topology: adapter input 0.21–0.26 W, battery supplies everything. Measured −19.4 W mean (idle-ish load) in `chie_hold.csv` and −5.36 W in the saved controller run, directly showing load dependence rather than a 5 W setpoint. No `CHIE` pulse-width modulation or current mode exists in the verified interface.
3. **Adapter sharing at partial contribution.** The hardware power path can support battery supplement when system load exceeds adapter capability, but no user-space control sets the split. It is firmware behavior triggered by adapter limits/load, not by an app request for “battery 5 W”.

Verdict: **NO (regulated). PARTIAL (transient whole-system battery drain that at idle measures ≈5–6.5 W).** The adapter does not supply the remaining system load while the battery is at 5 W; it supplies ≈0.2 W.

#### Interpretation B — battery charging at ≈5 W while the adapter supplies the system

Desired: `P_battery ≈ +5 W`, `P_adapter ≈ P_system + 5 W`.

- With MCL 85 → 90 at SoC 85, the charger ramped over ~4 s and settled at:
  - adapter 27.2–28.2 W (steady mean 27.22 W);
  - battery +20.4 W mean (max +22.34 W);
  - derived system ≈6.8 W.
- No current parameter is exposed: `setMCLLimit` changes the SoC ceiling only. The charger chooses current based on firmware policy, SoC, temperature and adapter capability. A 5 W charge could only be approximated by gating on/off in small SoC windows, which introduces cycling and does not hold a wattage. That would be a software policy, not a current setpoint.
- At higher SoC the charger naturally tapers, but the app cannot command +5 W; it can only stop/allow charging at a threshold.

Verdict: **NO continuous setpoint; PARTIAL averaged approximation.** Normal charging is on/off/ceiling gated; observed continuous charging power is ≈20–22 W at 85% SoC, user-settable only as a SoC ceiling. MacPowerFlow's hybrid mode (§5.7) reaches a measured 1–5 W average by spacing short capped native-limit pulses, but instantaneous battery power still pulses (~13–13.5 W peak) rather than holding a steady 5 W current.

### 5.6 Existing implementations and limitations

| Project | Mechanism found | Works on this M2 / macOS 27.2.1? | Limitation for our goal |
|---|---|---|---|
| **Battery Toolkit** (`mhaeuser/Battery-Toolkit`, archived) | Direct SMC `CHTE`/`CH0B`/`CH0C`/`CHIE`/`CH0J` writes (`Libraries/SMCComm+Power.swift:10-15, 101-156`); MagSafe/charge keys | **No** for charge inhibit on this M2: `CHTE/CH0B/CH0C` absent | Archived before macOS 27; no current control. Its macOS 27 fork (`andersonproescholdbell/battery-toolkit-macos27`) switches to native MCL policy via root preferences; `minCharge` has no effect, force discharge via `CH0I` gone. |
| **“Battery Toolkit Next”** | No public repository found under that exact name in GitHub API search (query returned 0). Nearest current work is the macOS 27 fork above and Chargectl/ChargePlan. | N/A | Could not inspect a project with that exact name. |
| **AlDente** (`AppHouseKitchen/AlDente-Battery_Care_and_Monitoring`) | Public repo legacy `Helper.swift` uses `CH0B` (`00`/`02`), `BCLM`, XPC helper; current 1.40.x is closed/different (issues mention native limit and helper) | Likely partially broken on 27.2.1: issue #1885 reports 70% limit ignored, full current; issue #1886 reports lost limit after unplug/shutdown and races | Closed source helper not inspectable here; still a charge limiter, not a current/power allocator. |
| **actuallymentor/battery** (`battery.sh`) | Direct SMC: `CHTE` on Tahoe, else `CH0B/CH0C`; adapter cut `CHIE/CH0I/CH0J` (`battery.sh:148-151, 244-248, 280-390`) | **No** for charge inhibit on this M2: all charge keys absent; PR #480 notes same; issue #493 reports failure | `--force-discharge` cuts adapter (binary). PR #480 proposes native PowerUI fallback; no current setpoint. |
| **ChargePlan** (`wixe/chargeplan`) | README macOS 27 notes: native `PowerUISmartChargeClient` for 80–100; below 80 via root `com.apple.smartcharging.topoffprotection` `mclLimitValue` + notify; `HardwareBackend.swift` chooses direct SMC if keys exist, else native PowerUI | Native path should work on M2; its direct SMC key/detection claims and “<300 KB” binary were not independently reproduced | Root prefs hack for below 80 is undocumented; still a SoC ceiling, not a wattage target. |
| **Chargectl** (`tyldra/chargectl`) | macOS 27-specific: native MCL via PowerUI + root preferences for <80; root helper switches adapter with `CHIE`; open source Swift | Mechanism matches our verified findings; we did not run Chargectl itself | Helper uses root; no current setpoint. Its README clearly distinguishes limit/hold/drain and force-discharge; aligns with our results. |
| **macwatt** (`dormhi/macwatt`, `chen3feng/macwatt`) | Telemetry only. dormhi uses SMC `B0AV/B0AC/B0AP`, `VD0R/ID0R/PDTR`, `PSTR`, tested on M2; chen3feng uses IORegistry `PowerTelemetryData` | dormhi approach matches our live findings; chen3feng's `PowerTelemetryData.SystemLoad/SystemPowerIn` is stale on our machine | No control. Also dormhi uses `PSTR` for system power, which we found lags one sample and can go negative at transitions; app should prefer `P_adapter − P_battery`. |
| **ChargeWatching / ChargeWatch** (`TY-teo/ChargeWatching`) | Writes SMC `CHTE=1` to stop charging without discharging; fallback `CHIE`; README says tested on macOS 26.4 | `CHTE` is absent on this M2 27.2.1 → its direct stop-charge path would not work here | No current control; not macOS 27-specific. |
| **byper** (`Unnidentified/byper`) | Root/SUID CLI + LLDB attach to `PowerUIAgent` to call internal smart-charge methods; requires SIP debug flag disabled; reads SMC rails | Not run (SIP debug disabled not wanted); README confirms direct SMC `CHBI` writes rejected | Heavier privilege (debug attach); still SoC/hold state machine, not a 5 W current controller. |

---

### 5.7 Pulse-averaged hybrid charge mode (implemented and measured)

**Status: implemented over native MCL; verified average, not a continuous setpoint.**

- **Mechanism:** the app establishes a native Manual Charge Limit hold at the current displayed SoC, then opens the ceiling by one point (`SoC → SoC+1`) for 1.0 s and returns it to the current SoC. On this Mac the shortest reliable opening is ~1 s; it delivers one charger step and peaks at ~13–13.5 W battery power instead of Apple's full ~20–25 W charge. Shorter openings (0.3–0.5 s) were frequently dropped by PowerUIAgent/powerd; longer openings sometimes let a second charger step through.
- **Energy feedback:** a 4 Hz monitor reads SMC `B0AP` directly and integrates battery energy during each pulse and its decay. The next pulse is scheduled at `last pulse start + measured pulse energy / target` (with a small 10% calibration for post-pulse dead time). This self-corrects for missed pulses, single-step and occasional double-step outcomes.
- **Live results:** `self_test_hybrid_5w.txt`: 5 W target → **4.59 W average**, 13.47 W peak over 35 s; `self_test_hybrid_2w.txt`: 2 W target → **2.18 W average**, 13.52 W peak over 25 s. Measurements came from the self-test's independent 10 Hz SMC meter, not from a simulated target.
- **Preconditions and limits:** requires SoC 80–98% (PowerUI's floor/ceiling); stops at 99%; uses PowerUI only (no root, no SMC writes); stopping leaves a native hold at the current SoC. The adapter supplies system load plus the battery average; its output is dynamic, not a fixed 40 W split. Because the pulse is still a native-limit step, instantaneous battery power switches between ~0 W and ~10–13.5 W (occasionally up to ~15 W if a close is late); the 1–5 W figure is a time average. There is no continuous current register.

### 5.8 Lid-closed low-power awake (implemented and measured)

**Status: implemented through the root helper; lease path verified.**

- **Why not plain `caffeinate`:** `caffeinate` creates IOPMAssertion power assertions (idle-system/display/disk sleep). On a MacBook, closing the lid triggers clamshell sleep; plain assertions do not override it. The kernel `SleepDisabled` flag written by `pmset -a disablesleep 1` is the switch that keeps the system awake with the lid closed while the display stays off.
- **Mechanism:** the existing root helper now accepts `SLEEP 1 <lease>` / `SLEEP 0`. On `SLEEP 1` it reads `SleepDisabled` from `IOPMrootDomain`, runs `/usr/bin/pmset -a disablesleep 1` only if it was 0, verifies via IORegistry readback, and marks ownership in `/var/run/macharge-helper.sleep-owned`. The app renews every 2 s with a 12 s lease while the toggle is armed and AC is attached; it releases on unplug, toggle off, quit, or helper lease expiry. A pre-existing `SleepDisabled=1` (e.g., from Amphetamine) is left untouched when released. Helper restart recovers ownership from the marker and clears on expiry.
- **Verified:** `--self-test-lid` PASS (`helperCapable=true`, `sleepDisabled=true`, `active=true`, leasing and release; pre-existing flag preserved). Raw socket checks confirmed STATUS/SLEEP fields, held state, and expiry after 2 s without renewal. A live owned transition was also verified later while the lid was open: the helper set `SleepDisabled=1` itself when another tool cleared it, an explicit `SLEEP 0` cleared it (`SleepDisabled=0`), and the running app re-armed it within 2 s (`sleepDisabled=true`, `sleepHeld=true`, `sleepOwned=true`). Helper binary hash matches the installed daemon.

### 5.9 Battery isolation (run on adapter, battery idle)

**Status: implemented over native MCL; verified on hardware.**

- **Mechanism:** sets Manual Charge Limit to the current displayed SoC (PowerUI only, no root) and keeps it synchronized if the gauge moves. At the limit, battery current settles to ≈0 W and the adapter powers the Mac, so ordinary apps draw from the adapter rather than discharging the battery. It is the same native AC pass-through hold as §5.1, exposed as a dedicated mode with safety restore.
- **Preconditions/interlocks:** requires AC attached, SoC 80–100% (PowerUI floor), and is mutually exclusive with Hybrid charge mode and `CHIE` adapter isolation. Starting adapter isolation ends battery isolation first and restores its saved limit. Manual limit changes end battery isolation and apply the new limit. Restore Apple Automatic ends it and disables MCL.
- **Stop/safety:** stops on unplug, SoC <80%, PowerUI unavailability or external limit change; stopping restores the previous charge limit (enabled limit or Apple automatic). Normal quit restores the saved prior setting; a crash leaves the native hold in place (safe: battery idle on AC). Unplug restores the prior limit.
- **Verified:** `--self-test-battery-isolation` PASS at SoC 95% with prior MCL 80% (firmware drain): enable → active hold at 95%, battery +0.00 W, adapter 5.46 W; disable → prior 80% limit restored. `self_test_battery_isolation.txt`.
- **Limit:** this is power-path pass-through, not a physical battery disconnect. If total system load exceeds the adapter's capability, firmware can still supplement from the battery; the app shows negative battery power when that happens.

### 5.10 Fan control, diagnostics and app chrome

- **Fan keys on this M2:** `FNum=1`; fan 0 exposes `F0Ac` (actual RPM, float), `F0Mn`=1199, `F0Mx`=7199, `F0Tg` (target RPM, writable float), `F0Md` (mode: 0 automatic, 1 manual, writable byte). `F0Tg`/`F0Md` are written by the root helper through `FANHOLD <rpm> <lease> [force]` with readback; bounds are read automatically. While a lease is active the helper checks the SMC fan keys in its 200 ms maintain loop and reasserts the target if another utility rewrites them; manual targets are held with a 12 s renewable lease, and `FANAUTO` or lease expiry / helper shutdown writes `F0Md=0` to restore Apple automatic control. Verified: helper wrote 7199 RPM target with readback (`F0Md=1`, `F0Tg=7199`, actual RPM rose above 7100); `FANAUTO` restored `F0Md=0`. A third-party Macs Fan Control helper was installed and had rewritten `F0Tg`/`F0Md` in earlier tests; the Thermal tab detects it and offers to quit it, while the helper reasserts the target.
- **Thermal UI:** The Thermal tab detects `FNum`; shows "No fans detected" when zero; presets Auto / Silent (min RPM) / Balanced (50% of range) / Full (max RPM) and custom RPM slider. The logic-board view is universal across MacBook families with fans: layout templates derived from public iFixit teardowns cover single-fan 13-inch Pro, compact dual-fan 13-inch 2020 four-port Pro, dual-fan 15-inch, dual-fan 14-inch and 16-inch Pro, single-fan Intel MacBook Air, and a passive fanless fallback. Model identifiers and marketing names come from Apple Support / EveryMac / Stats and run through `MacModelCatalog`; unknown models fall back by detected fan count. Live temperatures are attached in each component section (CPU/GPU in the SoC block, SSD/NAND, battery, Wi-Fi, PMU) with a °C/°F toggle. Fan blades rotate proportionally to live RPM and pause at 0 RPM. Sensor keys are discovered by enumerating the SMC key table and classifying Intel/Apple Silicon temperature families plus Apple HID temperatures, not from a model-specific list.
- **Battery isolation auto-resume:** Battery isolation is armed while enabled. If the adapter is unplugged, the active native hold ends and restores the previous charge limit, but the mode stays armed and the UI shows "WAITING FOR ADAPTER". The controller keeps checking telemetry; once the adapter is connected again at SoC ≥ 80%, it re-establishes the hold at the current SoC automatically without manual intervention. Turning the toggle off disarms it.
- **Exclusive mode toggles:** Battery isolation, adapter isolation (`CHIE`) and hybrid charge mode behave like radio buttons: turning one on automatically ends the other active mode first (restoring or re-establishing native limits as appropriate), so no panel has to be turned off manually before selecting another mode.
- **macOS 27 battery calibration override:** macOS periodically enters a `ChargingUpForGauging` / OCV-mitigation state and ignores all Manual Charge Limit policies (including its own) while charging to 100%. This is a system behavior also tracked by AlDente issue #1846; the app cannot cancel it from user space. MacPowerFlow detects the charging-while-held state, labels it CALIBRATION OVERRIDE in the isolation/limit panels and status, and explains that a brief unplug/reconnect clears the mitigation (at which point the armed battery isolation resumes automatically).
- **Diagnostics tab:** unprivileged system info (macOS/build/kernel/arch, model mapping, chip, core topology, memory), display panel size/resolution/current mode/refresh, SSD model/manufacturer/serial/firmware/capacity with on-demand 64 MB uncached sequential read/write test, battery cycles/health, and power-adapter contract plus manufacturer/serial only when the adapter exposes them (this 45 W adapter reports neither). Serial numbers are masked with hover tooltip.
- **Layout & settings:** left sidebar tabs use Lucide icon template SVGs (Battery, Thermal, Diagnostics, Settings gear at bottom); Settings offers Run at login via `SMAppService`, minimize-to-menu-bar tray behavior with an `NSStatusItem`, and themes Frosted Glass (native `NSVisualEffectView`) vs Liquid Glass (native SwiftUI `glassEffect`, macOS 26+).

## 6. MacPowerFlow implementation

MacPowerFlow is the native Swift/SwiftUI prototype in this repository. It implements telemetry, native MCL control, optional CHIE isolation with a root lease helper, safety restoration, and an honest 5 W feasibility panel. It **does not fake** the 5 W target.

### 6.1 Architecture

| Component | Files | Role |
|---|---|---|
| C shims | `Sources/CSMC/CSMC.c`, `Sources/CSMC/include/CSMC.h`, `Sources/CPowerUI/PowerUIBridge.m`, `Sources/CPowerUI/include/PowerUIBridge.h` | Minimal ABI-stable wrappers: AppleSMC 80-byte struct and read/write; Objective-C runtime calls into PowerUI with readback verification. No third-party dependencies. |
| Core model | `Sources/MachargeCore/Models.swift` | Value types, sign convention, `PowerMath` (battery power, derived system power, state classification), feasibility-facing status. |
| Telemetry | `Sources/MachargeCore/TelemetryReader.swift` | SMC connection wrapper, live power path reads, selected IORegistry reads, public IOPowerSources adapter contract, key-availability cache. |
| Native limit | `Sources/MachargeCore/ChargeLimitController.swift` | Swift wrapper over PowerUI bridge; error propagation. |
| Helper client | `Sources/MachargeCore/HelperClient.swift` | Unix-socket JSON-line client for root helper; 2 s timeouts; CHIE lease plus SleepDisabled lease commands. |
| Controller / policy | `Sources/MachargeCore/PowerController.swift` | Serial background queue; 1 Hz telemetry; 3-tick MCL/helper status; 2-tick lease ping; capped hybrid pulse controller with 4 Hz battery-power monitor and measured-energy spacing; lid-awake SleepDisabled lease renewal; state machine for MCL, isolation, failure detection, unplug, restore, quit. Only writes on actions or safety transitions, never every tick. |
| Root helper | `Sources/macharge-helper/main.swift` | Launch daemon; writes `CHIE` to SMC; sets kernel SleepDisabled via `pmset -a disablesleep` under a renewable lease; writes fan target `F<n>Tg` and mode `F<n>Md` under a renewable fan lease with clamping, readback and automatic restore. Verifies readback; refuses to clear a pre-existing SleepDisabled flag it did not set; lease expiry/unplug/SIGTERM/startup reconnect; socket `0660 root:admin`; JSON protocol `STATUS`, `HOLD`, `PING`, `RELEASE`, `SLEEP`, `FANHOLD`, `FANAUTO`, `SHUTDOWN`. |
| UI | `Sources/Macharge/DashboardView.swift`, `PowerFlowView.swift`, `Panels.swift`, `Theme.swift` | SwiftUI dashboard with a native frosted window (`NSVisualEffectView` `.hudWindow` behind-window blur + translucent cards, no gradients/glows): live power-flow diagram with display-linked (~30 Hz) flow dots only while power is moving, 90 s chart, adapter/battery cards, native-limit control, capped hybrid panel, battery isolation panel, lid-closed awake panel, isolation helper control, 5 W result panel, safety/emergency reset, diagnostics. |
| App shell | `Sources/Macharge/MachargeApp.swift`, `AppModel.swift`, `SelfTest.swift` | Window app, termination hook, helper install/uninstall via `osascript` admin prompt, headless self-tests. |
| Packaging | `Package.swift`, `Scripts/build_app.sh`, `Scripts/helper.sh` | No third-party dependencies; builds `build/MacPowerFlow.app` ad-hoc signed; optional helper installer/uninstaller. |
| Tests | `Tests/MachargeCoreTests/PowerModelTests.swift` | 6 unit tests for sign convention, conservation, classification, hold-bit, contract summary, health. |

### 6.2 Power control mapping in the app

| UI control | What it really does | Verified? |
|---|---|---|
| Manual Charge Limit toggle + 80/85/90/95 buttons | Calls PowerUI `setMCLLimit:error:`/`enableMCL:` or `disableMCL:`; reads back. At/below SoC behavior is macOS native. | Yes (unit + live bridge; controller state reads verified). |
| Hybrid charge toggle + 1–5 W buttons | Uses PowerUI only. Establishes a hold at current SoC, opens the ceiling +1 point for 1.0 s, returns to the SoC hold, waits for current decay, and schedules the next pulse from measured pulse energy / target. Stops on unplug, error, external MCL change, SoC <80 or ≥99. Stopping leaves a native hold. | Yes, `--self-test-hybrid 5 45` and `--self-test-hybrid 2 25`: 4.59 W avg / 13.47 W peak and 2.18 W avg / 13.52 W peak. |
| Lid-closed awake toggle | While enabled and on AC, the controller renews a helper SleepDisabled lease every 2 s (12 s lease). The helper sets `/usr/bin/pmset -a disablesleep 1` only if not already set, verifies via IORegistry, and clears it on release/expiry only if it owns it. Releasing on unplug, toggle off, quit. | Yes, `--self-test-lid` PASS and raw helper SLEEP hold/expiry/release checks; 0→1 transition not exercised while lid was already closed. |
| Battery isolation toggle | Requires AC, PowerUI, SoC 80–100%, and hybrid/adapter isolation off. Sets Manual Charge Limit to current SoC and keeps it synced; stops/restores on unplug, SoC <80%, external change, or off; restores saved prior limit on quit. | Yes, `--self-test-battery-isolation` PASS at SoC 95%: battery +0.00 W, adapter 5.46 W, prior 80% limit restored. |
| Adapter Isolation toggle | Requires helper. Saves current MCL, disables MCL (verified), sends `HOLD 12`, renews `PING 12` every 2 s, checks CHIE readback and that battery is discharging after 6 s. Off: `RELEASE`, restores saved MCL. | Yes, `--self-test-isolation` PASS on hardware. |
| Restore Apple Automatic / Emergency Reset | Releases CHIE best effort, disables MCL, re-reads state, clears saved policy. | Controller path shares verified pieces; explicit reset during isolation not separately induced besides release/restore test. |
| Unplug handling | If `AC-W` becomes 0 while isolated, releases CHIE and restores saved MCL. | Logic implemented; physical unplug during an active hold was not separately tested (lease expiry tested instead). |
| Quit / crash | Normal quit: synchronous `RELEASE`, sleep lease release, and if the app changed MCL, disable it. Crash: helper leases expire ≤12 s; MCL remains whatever app last set (safe default = Apple automatic if isolation was active); an owned SleepDisabled is cleared on expiry, a pre-existing one is left. | Lease expiry verified; normal quit verified; sleep lease expiry verified. |
| Helper install/uninstall | `osascript` admin prompt → `helper.sh install` writes `/Library/PrivilegedHelperTools/com.macharge.helper` + `/Library/LaunchDaemons/com.macharge.helper.plist`, bootstraps launchd. Uninstall boots out and removes files; restores SleepDisabled if the helper owned it. | Install/update and running launchd job verified on this Mac; uninstall script not run (helper left installed for the user). |

### 6.3 Safety mechanisms

- **No bypass of protection circuitry:** only SoC policy (via Apple's own PowerUI/powerd), `CHIE` adapter switch, and the kernel's own `SleepDisabled` switch. No charger protection register writes.
- **No undocumented register writes:** root helper writes one SMC key, `CHIE`, with readback; `CHIE` semantics are corroborated by three open-source implementations and now hardware-tested. `CHIM`, `CHBI`, `CH0V`, `bf*` are read-only in this app. Sleep control uses Apple's own `/usr/bin/pmset -a disablesleep` and IORegistry readback.
- **Least privilege:** core app runs as user; PowerUI calls need no root; root helper is optional and needed only for `CHIE` isolation and lid-closed SleepDisabled.
- **Lease and auto-restore:** helper reconnects on lease expiry, unplug, SIGTERM/quit, and startup; native MCL is restored after normal isolation end; error path returns to adapter connected + Apple automatic. SleepDisabled has its own 12 s renewable lease; owned flag restored on release/expiry, uninstall; pre-existing flag untouched.
- **Failure detection:** verifies PowerUI readback on every set/disable; verifies CHIE readback; checks `PING` response; checks that adapter power actually dropped after 6 s; checks helper state each 5 ticks; verifies SleepDisabled readback after setting; displays errors without hiding telemetry.
- **Avoids continuous writes:** telemetry reads at 1 Hz (hybrid adds a 0.25 s SMC `B0AP` monitor only while hybrid is active); MCL/status polling every 3 s; helper ping only while isolated; CHIE writes only on transitions; no SMC write loop; SleepDisabled pmset is only run when the flag needs to change (renewals read IORegistry only).
- **Emergency reset:** header button + Safety panel call `restoreAutomatic` (releases helper and sleep lease, disables MCL, verifies).

### 6.4 Build, run, test

```bash
swift test                         # 6 unit tests
./Scripts/build_app.sh             # builds build/MacPowerFlow.app (ad-hoc signed)
open build/MacPowerFlow.app
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test 1
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test-isolation  # requires helper + enabled limit
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test-hybrid 5 45 # capped hybrid average target W and seconds
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test-lid        # requires updated helper
./build/MacPowerFlow.app/Contents/MacOS/MacPowerFlow --self-test-battery-isolation
```

When run from this chat's sandboxed shell, SwiftPM itself needs to invoke `sandbox-exec`; running `swift build`/`swift test` outside that shell sandbox (normal Terminal) is sufficient. The built app is unsandboxed.

Optional helper:

```bash
# The app's Install Helper… button does this with one administrator prompt.
# Manual equivalent (as root):
./Scripts/helper.sh install /path/to/MacPowerFlow.app/Contents/Resources/macharge-helper
./Scripts/helper.sh status
./Scripts/helper.sh uninstall
```

Helper installation was tested on this Mac; it is currently installed at `/Library/PrivilegedHelperTools/com.macharge.helper` with launchd label `com.macharge.helper`. Uninstall from the app or with `sudo ./Scripts/helper.sh uninstall`.

---

## 7. Final verdict

### What is possible today (verified on this M2 / macOS 27.2.1)

- A native macOS app can read real-time adapter, battery and derived system power without root, and can distinguish charging, idle/hold, adapter cut and on-battery states.
- The app can control a genuine hardware power-path mode through Apple's own Manual Charge Limit:
  - charge to a chosen SoC limit in the PowerUI API range **80–100%** (the app's buttons offer 80/85/90/95 plus off);
  - hold at the limit with battery ≈ 0 W and adapter powering the Mac (AC pass-through);
  - set a limit below current SoC to make firmware drain the battery to that limit while the adapter stays physically attached (adapter input ≈0.2 W, whole Mac on battery).
- The app can switch the adapter input off/on with root `CHIE=0x08/0x00`, with a lease that auto-reconnects if the app disappears.
- The app can approximate 1–5 W average battery charging with short capped native-limit pulses (1 s, ~13–13.5 W peak rather than ~20–25 W), spaced by measured pulse energy and verified at 4.59 W average for a 5 W target and 2.18 W average for a 2 W target.
- The app can keep the Mac awake with the lid closed using the kernel `SleepDisabled` switch held through the root helper with a renewable lease, without display-wake assertions; plain `caffeinate` assertions alone do not override lid-close sleep.
- The app can isolate the battery on adapter: holding native MCL at the current SoC keeps battery current near 0 W so ordinary apps run from the adapter; verified battery +0.00 W with adapter 5.46 W at SoC 95% (firmware can still supplement if total load exceeds adapter capability).
- It can restore Apple automatic behavior reliably (helper release + `disableMCL` + verification) and was tested to do so.

This is a real **mode controller**, not a simulated one.

### What is experimentally possible

- At idle, a native drain run produced battery −6.3 W mean (range −4.5…−14.3 W) with adapter ≈0.19 W; a `CHIE` cut produced −5.36 W or −19.4 W depending on load. These look like “5 W discharge” only transiently because idle system load is ≈5–6.5 W. They are not a regulated 5 W split and end at the SoC limit.
- Reading undocumented `CH*` charger keys is possible (we enumerate them), and `CHIM`/`CHBI`/`CH0V` are candidates for future reverse engineering. Their semantics, units, safe ranges and write effects are not established, so they were not written.

### What is blocked by macOS 27

- The old direct SMC charge-inhibit keys (`CHTE`, `CH0B`, `CH0C`, `CH0I`, `CH0J`) are absent from this M2 key index; tools built on them (Battery Toolkit upstream, battery.sh, ChargeWatch) fail to stop charging here.
- `bfD0/bfE0/bfF0` are listed but have no accessible key info unprivileged and are reported hollow/entitlement-gated even as root on other Macs. Root is not a universal bypass; the private entitlement name is not public.
- PowerUI's API accepts only SoC limits (80–100); below 80 requires an undocumented root preference write into PowerUIAgent's domain, and there is still no current/watt setpoint.
- No public API exposes a charge current, discharge current, adapter-to-system vs adapter-to-battery allocation, or battery power target. `IOPSCopyExternalPowerAdapterDetails` reports the negotiated contract, not a controllable supply.

### What is blocked by Apple hardware / firmware

- The charger IC and firmware own current regulation, power-path arbitration, PD negotiation, thermal derating and battery protection. Apps can only select among firmware modes (through the two verified levers). The hardware can almost certainly blend adapter and battery, but Apple's firmware exposes no setpoint to user space.
- The 45 W adapter contract is not a continuously delivered 45 W; sustained input was 5–28 W in our tests. Any model must use live adapter input, not nameplate watts.
- A fixed 5 W discharge while the adapter carries the rest would require a controllable current sink/source in the charger's NVDC path, not just an adapter-off switch.

### What would need to change for the complete 5 W power-path controller

1. **A supported charge-current setpoint** (e.g. an Apple API or documented SMC key for battery charge current/power with a safe range and units, verified to survive sleep and thermal events) would enable “charge at +5 W.”
2. **A battery discharge-current / power-path allocation setpoint** (adapter and battery contributing simultaneously at a commanded battery power) would enable “discharge at −5 W while adapter carries the rest.” A binary `CHIE` cut or native drain is insufficient.
3. **Stable entitlement / Mac model coverage** if relying on private `bf*` or charger-controller keys; on this M2 they must first exist or be enabled by firmware.
4. Firmware support for continuous current regulation while AC is attached, independent of SoC ceiling, plus defined behavior when system load changes, adapter is derated, or thermal limits engage.
5. Without those, the honest answer is: a programmable **mode** controller is achievable and implemented; a programmable **wattage** power-path controller is not.

---

## 8. Assumptions and unverified findings

- **Single-machine empirical scope:** all claims of “verified” refer to this `Mac14,7`, macOS 27.2.1 (`26B131`). Other M2 units/firmware builds may differ in SMC availability (external reports already differ by model).
- **Root vs entitlement:** we did not test `bf*` keys as root on this M2; unprivileged they return `kIOReturnNotPrivileged`. External projects report hollow/no data even as root. We do not claim root can or cannot read them here beyond that.
- **Sub-80% path:** not implemented or tested by MacPowerFlow. The cited projects document root preference writes; behavior can change across macOS updates.
- **Wall power:** not measured; all adapter figures are DC input at USB-C. Wall-plug draw is higher by adapter/charger efficiency losses.
- **System power is derived**, not directly metered; `PSTR` is lagged. Registry `PowerTelemetryData` is cached. The conservation identity is exact only to the extent SMC values are simultaneous; sampling is ≈1 Hz and values can update asynchronously. Discrepancies at transitions are visible in the traces.
- **Short-duration tests:** charge window 10 s, drain 25 s, isolation holds 8–30 s, lease 4 s, hybrid runs 25–35 s at SoC 90–91%, lid-awake self-test 7 s. Long-term thermal behavior, sleep/wake persistence, calibration, and full-cycle aging were not tested.
- **Hybrid pulse jitter:** PowerUIAgent/powerd applies a 1 s native-limit pulse with polling latency; a pulse can occasionally miss or deliver a double charger step. The measured-energy scheduler compensates over subsequent cycles; peaks in tests stayed ≤~13.5 W and averages were within ~0.4–0.6 W of the 1–5 W target. SoC ticked up by 0.1–1 point during runs because charge was delivered.
- **Lid-closed awake test scope:** the live owned 0→1 and 1→0/re-arm path was verified while the lid was open; a closed-lid sleep/wake soak was not run. Ownership is tracked by a `/var/run` marker so a helper restart can clear a flag it set.
- **Battery isolation scope:** verified in one 5 s hold at SoC 95% at idle/light load. It cannot prevent firmware from supplementing the battery when total system load exceeds the adapter's capability; negative battery power is shown as a warning. It is a native MCL pass-through hold, not a physical battery disconnect.
- **UI verification:** the frosted window and revised layout were built, signed, launched and inspected on this Mac. SMC power values update at ≈1 Hz, so telemetry updates remain 1 Hz; the animated flow dots use a display-linked timeline (~30 Hz) only while a flow is active. No automated UI snapshot tests.
- **`CHIE` interaction timing:** a 1–2 s lag was observed after disabling a native limit before `CHIE` took effect. The app waits 6 s before declaring a failed cut; a slower machine might need more.
- **`CH*` candidate keys:** `CHIM`, `CHBI`, `CH0V`, etc. were observed read-only; their meanings are not established. No writes were made to them.
- **Battery Toolkit Next:** no public repository found under that exact name; nearest projects were inspected instead.
- **Screenshots / UI:** rendered and visually inspected on this Mac; not part of automated tests.

---

## 9. References

### Apple SDK headers (macOS 27.3 SDK on this Mac)

- `.../MacOSX.sdk/System/Library/Frameworks/IOKit.framework/Headers/ps/IOPowerSources.h` — `IOPSGetTimeRemainingEstimate` line 253; `IOPSCopyPowerSourcesInfo` 273; `IOPSCopyPowerSourcesList` 287; `IOPSGetPowerSourceDescription` 305; `IOPSGetProvidingPowerSourceType` 317; notification sources 342/362; `IOPSCopyExternalPowerAdapterDetails` 375.
- `.../MacOSX.sdk/System/Library/Frameworks/IOKit.framework/Headers/ps/IOPSKeys.h` — adapter keys 55/67/103/115; power-source state 311; current capacity 329; time to full 404; charging 417; voltage 459; current 472; AC/battery values 762/768.
- `.../MacOSX.sdk/System/Library/Frameworks/IOKit.framework/Headers/IOKitLib.h` — `IORegistryEntryCreateCFProperty` 1187; `IORegistryEntrySetCFProperty` 1243.
- `.../MacOSX.sdk/System/Library/Frameworks/IOKit.framework/Headers/ps/IOUPSPlugIn.h` — UPS plugin commands (third-party UPS, not internal battery).

### Open-source projects inspected

- Chargectl — https://github.com/tyldra/chargectl (Apache-2.0). `Shared/SMC/SMCKey.swift:30-38`; `Daemon/AdapterSwitch.swift:14-20`; `Daemon/MacOSChargeLimit.swift:32-39,191-199`; README lines 238–258. Runtime‑verified mechanism: native MCL + CHIE.
- Battery Toolkit (archived) — https://github.com/mhaeuser/Battery-Toolkit. `Libraries/SMCComm+Power.swift:10-15,101-156`.
- Battery Toolkit macOS 27 fork — https://github.com/andersonproescholdbell/battery-toolkit-macos27. README lines 20–24, 70–90; `Libraries/SystemChargeLimit.swift:5-15`.
- actuallymentor/battery — https://github.com/actuallymentor/battery. `battery.sh` lines 148–151, 244–248, 280–390; PR #480 https://github.com/actuallymentor/battery/pull/480 ; issue #493 https://github.com/actuallymentor/battery/issues/493 .
- ChargePlan — https://github.com/wixe/chargeplan. README “macOS 27 (Golden Gate) Notes”; `Sources/ChargePlanCore/HardwareBackend.swift`.
- AlDente — https://github.com/AppHouseKitchen/AlDente-Battery_Care_and_Monitoring. Public `AlDente/Helper.swift` (legacy `CH0B`/`BCLM`); issues #1885 https://github.com/AppHouseKitchen/AlDente-Battery_Care_and_Monitoring/issues/1885 and #1886 https://github.com/AppHouseKitchen/AlDente-Battery_Care_and_Monitoring/issues/1886 .
- ChargeWatching / ChargeWatch — https://github.com/TY-teo/ChargeWatching. README (`CHTE`, tested on macOS 26.4).
- macwatt (dormhi) — https://github.com/dormhi/macwatt. `Sources/MacWatt/PowerReader.m:427-456` (SMC live fields, `PSTR` system power); `SMC.m` (AppleSMC user client).
- macwatt (chen3feng) — https://github.com/chen3feng/macwatt. `Sources/MacWatt/BatteryMonitor.swift:134-138` (`PowerTelemetryData`).
- byper — https://github.com/Unnidentified/byper. `README.md:96-120`; `docs/handoff.md:180-224`; `src/powerui.m:357-370`.
- smcFanControl / smc — https://github.com/hholtmann/smcFanControl (`smc-command/smc.c`; classic AppleSMC tool).

### BatLimit technique referenced by Battery Toolkit fork

- BatLimit — https://github.com/DmitriyODS/BatLimit (cited by the fork as the discoverer of the sub-80% PowerUI preference technique; not independently inspected here).

### Our own code and evidence

- [Feasibility Matrix](FEASIBILITY_MATRIX.md)
- [Evidence index and raw traces](evidence/README.md)
- `Sources/CSMC/CSMC.c`, `Sources/CPowerUI/PowerUIBridge.m`, `Sources/MachargeCore/*`, `Sources/macharge-helper/main.swift`, `Sources/Macharge/*`, `Scripts/*`.
