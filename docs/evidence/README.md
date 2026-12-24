# Evidence index

This folder contains raw output captured on the target MacBook Pro `Mac14,7` (Apple M2, 8 GB) running macOS 27.2.1 (build `26B131`). Nothing here is simulated. Temporary changes made for the experiments (native charge limit 85 → 80/90 → 85, native limit disabled, adapter cut through `CHIE`) were restored afterwards; the final state is shown in `final_state.csv` and `self_test.txt`. The later hybrid tests ran at SoC 90–91% and measured 4.59 W average at a 5 W target and 2.18 W average at a 2 W target (peaks ~13.5 W). Battery-isolation testing ran at SoC 95% and measured battery +0.00 W / adapter 5.46 W while holding 95%, restoring the prior 80% limit. The updated root helper (SleepDisabled lease support) is installed and its binary hash matches the bundled helper. The UI was rebuilt with a native frosted window theme and display-tick flow animation.

## Files

| File | What it is |
|---|---|
| `baseline.csv` | 12 s of `telprobe` at 1 Hz, AC attached, native Manual Charge Limit enabled at 85%, battery idle. Shows live SMC power and the one-sample lag of `PSTR`. |
| `load.csv` | Same, during an 8-core `yes` CPU load. Adapter input rises to 14–18 W while battery stays at 0 W and SoC 85%. |
| `mcl80.csv` | Native limit temporarily set to 80% while SoC was 85%. Adapter input collapses to ~0.2 W and the battery supplies the whole Mac (mean −6.30 W after the first two transition samples). |
| `charge90.csv` | Native limit temporarily raised to 90%. Battery charges at ~20–22 W; adapter input ~27–28 W; derived system ~6–7 W. |
| `back85.csv` | Limit restored to 85% after the charge window. Charging stops; row 3 shows raw `PSTR = −10.30 W` at the transition because it is one sample stale. |
| `restore85.csv` | Second drain/restore test (limit 80 → 85) showing adapter return and battery resting. |
| `chie_hold.csv` | Root helper wrote `CHIE=0x08` after disabling the native limit. `AC-W=1`, `CHIE=8`, `ExternalConnected=0`, adapter ~0.2 W, battery discharging. |
| `chie_release.csv` | Immediately after `RELEASE` (`CHIE=0x00`): adapter ramps from 0.21 W to 17.8 W and charging resumes. |
| `chie_restored.csv` | Native limit 85% restored after the CHIE test, returning to AC hold. |
| `chie_lease_expiry.csv` | `HOLD 4` without renewal: `CHIE=8` while on battery, then `CHIE=0` and adapter input returns after the 4 s lease. The first two rows still show charging with `CHIE=8`; the cut took ≈1–2 s to become effective after the native limit was disabled (consistent with firmware giving the native limit priority while it is active). |
| `final_state.csv` | Final telemetry snapshot after restoring the 85% native limit. |
| `smc_interesting.txt` | Raw read-only dump of battery/charger-related SMC keys (size, type, attributes, bytes) from the 1,758-key index. |
| `smcdump.c` | Source of the read-only SMC key dumper used for `smc_interesting.txt`. |
| `psprobe_unconfined.out` | Runtime probe of `IOPowerSources` and the private `PowerUI` classes, including the 76-method client list and the 330-method manager list. Live result lines are at the end (`isMCLSupported=1`, `getMCLLimit=85`, `available=(80,85,90,95,100)`). |
| `helper_log.txt` | Root helper log at `/Library/Logs/Macharge/helper.log`: start, CHIE inhibit, explicit reconnect, 4 s lease expiry reconnect, controller exercise. |
| `self_test.txt` | Headless output of the final `MacPowerFlow.app` core (`--self-test`). |
| `self_test_isolation.txt` | Headless output of the real `PowerController` isolation exercise (`--self-test-isolation`): hold check PASS, release/restore check PASS. |
| `self_test_hybrid_5w.txt` | Capped hybrid exercise at a 5 W average target (35 s measured): 4.59 W average, 13.47 W peak battery power, 13 pulses. Independent 10 Hz SMC meter in the self-test; the SoC ticked from 90% to 91% during the run, so the pre-run limit restored at exit was 90%. Published pulses are short (~1 s native-limit openings spaced by measured energy), not Apple's full ~20–25 W charge. |
| `self_test_hybrid_2w.txt` | Capped hybrid exercise at a 2 W average target (25 s measured): 2.18 W average, 13.52 W peak battery power, 6 pulses. |
| `self_test_lid_awake.txt` | Lid-closed awake exercise (`--self-test-lid`): helper capable, lid closed, SleepDisabled already 1 (pre-existing, owned=false), lease held, then released leaving the pre-existing flag untouched. PASS. |
| `helper_log_lid_awake.txt` | Helper log excerpt of the live owned SleepDisabled path: helper set `SleepDisabled=1` itself when another tool cleared it, an explicit `SLEEP 0` cleared it while the lid was open (`SleepDisabled=0`), and the running app re-armed it within 2 s (`sleepDisabled=true`, `sleepHeld=true`, `sleepOwned=true`). |
| `fans_probe.txt` | Read-only SMC fan probe (`FNum=1`, `F0Ac`, `F0Mn=1199`, `F0Mx=7199`, `F0Tg`, `F0Md`) plus helper fan command log excerpts showing target write/readback and auto restore, and the Macs Fan Control override conflict observed on this test Mac. |
| `self_test_battery_isolation.txt` | Battery isolation exercise (`--self-test-battery-isolation`): at SoC 95% with prior MCL on/80 (firmware drain), enabling battery isolation set the native hold to 95%; battery settled to +0.00 W with adapter 5.46 W; disabling restored the prior 80% limit. PASS. This is native MCL AC pass-through, not a physical battery disconnect; if system load exceeds the adapter, firmware can still supplement from the battery. |

## Notes on the raw CSVs

`telprobe` is the read-only C probe kept in the scratchpad during the investigation. Columns:

`ts, pstr, pdtr, vd0r, id0r, b0ac, b0av, [b0ap], tb0t, acw, chie, isys_in, sys_load, batt_pwr, sys_v_in, sys_i_in, eff_loss, volt, inst_amp, is_chg, ext_conn, soc, ncr`

- `pdtr`, `pstr` are watts; `vd0r` volts; `id0r` amps; `b0ac` mA (signed); `b0av` mV; `b0ap` mW (signed 32-bit); `tb0t` °C.
- The first tests were captured before the `b0ap` column was added, so `mcl80.csv`, `charge90.csv`, `back85.csv`, `restore85.csv`, `load.csv` and `baseline.csv` have no `b0ap` column; battery power there is `b0av × b0ac / 1e6`.
- In `chie_hold.csv`, `chie_release.csv`, `chie_lease_expiry.csv` and `final_state.csv`, the C probe printed negative `b0ap` values as unsigned 32-bit (e.g. `4294946232` = −21064 mW = −21.06 W). The Swift app decodes `B0AP` with `Int32` and shows signed watts correctly.
- `isys_in`, `sys_load`, `batt_pwr`, etc. are the cached `AppleSmartBattery.PowerTelemetryData` fields. They are included specifically to show how stale they can be; e.g. in `load.csv` they remain frozen at `6127` mW while live adapter input is 15–17.7 W, and in `charge90.csv` they stay at `4997` mW while live adapter input is 28 W.
- `sys_load` is therefore not used by MacPowerFlow. `systemPower` is derived as `max(0, adapterPower − batteryPower)` from same-sample live SMC values.

## Summary statistics from the raw runs

| Run | Rows | Adapter input (W) | Battery power (W, + charge / − discharge) | Derived system (W) | Notes |
|---|---:|---:|---:|---:|---|
| `baseline.csv` | 12 | mean 5.29 (steady) | 0.00 | 5.29 | 85% native hold, SoC 85%, `NCR=0x01000000` |
| `load.csv` | 12 | mean 15.88 (steady) | 0.00 | 15.88 | 8-core `yes`; battery holds at 0 W |
| `mcl80.csv` | 25 | mean 0.19 (steady) | mean −6.30 (range −4.49…−14.33) | 6.49 | native drain; adapter 0.19–0.23 W; `AC-W=1`, `ExternalConnected=1`, `CHIE=0` |
| `charge90.csv` | 10 | mean 27.22 (steady) | mean +20.41 (max +22.34) | 6.81 | 85% SoC charge window |
| `chie_hold.csv` | 8 | mean 0.24 (steady) | mean −19.40 (range −17.0…−22.2) | 19.64 | root `CHIE=0x08`; `AC-W=1`, `ExternalConnected=0` |
| `chie_lease_expiry.csv` | 9 | — | after expiry: +1.6…+22.7 | — | `CHIE` returned to 0 at ~4 s; adapter returned |

The `self_test_isolation.txt` controller run separately measured, while holding `CHIE=0x08`: adapter `0.20 W`, battery `−5.36 W`, state `adapterIsolated`; after release: `CHIE=0x00`, adapter `11.27 W`, native limit `on/85`, state `acIdle`. This spread (native drain −6.3 W mean; CHIE cuts −5.4 W and −19.4 W) is the direct evidence that battery discharge power is load-driven, not a regulated 5 W. A single −5.36 W sample looks like the target, but it is coincidence, not regulation.

## Hardware/OS snapshot

```
$ sw_vers
ProductName:    macOS
ProductVersion: 27.2.1
BuildVersion:   26B131

$ uname -a
Darwin ... 27.2.0 Darwin Kernel Version 27.2.0: ... RELEASE_ARM64_T8112 arm64

$ sysctl -n hw.model; sysctl -n machdep.cpu.brand_string; sysctl -n hw.memsize
Mac14,7
Apple M2
8589934592

$ xcodebuild -version; swift --version; xcrun --show-sdk-version
Xcode 27.3 (27C47)
Apple Swift version 6.4.4
27.3

$ csrutil status
System Integrity Protection status: enabled.
```

## SMC key presence on this M2 (unprivileged, unsandboxed)

From `docs/evidence/smc_interesting.txt` and the full-index probe (`#KEY = 1758`):

| Key | Present? | Type / size | Observed value (at rest, AC hold) | Notes |
|---|---|---|---|---|
| `CHIE` | Yes | `hex_`, 1 byte, attr `0xD4` | `00` | Adapter input inhibit: `08` cut, `00` connect. Root write verified. |
| `CHTE` | No | — | — | macOS 26/Tahoe charge-inhibit key; absent from index on this M2. |
| `CH0B`, `CH0C` | No | — | — | Legacy charge-inhibit keys; absent. |
| `CH0I`, `CH0J` | No | — | — | Absent (`CH0J` listed in index but key info fails). |
| `bfD0`, `bfE0`, `bfF0` | Listed in index, hollow | no key info (`kIOReturnNotPrivileged` unprivileged) | — | Firmware charge-band interface not usable here; external root reports say hollow/unavailable on other Macs too. |
| `ACLC` | No | — | — | MagSafe LED key; no MagSafe on this model. |
| `PDTR` | Yes | `flt `, 4 | ≈ input W (e.g. 9.83) | Live adapter input power in W. |
| `VD0R` | Yes | `flt `, 4 | ≈ 20.17 V | Live adapter input voltage. |
| `ID0R` | Yes | `flt `, 4 | ≈ 0.49 A | Live adapter input current; `PDTR ≈ VD0R × ID0R`. |
| `PSTR` | Yes | `flt `, 4 | previous `PDTR − battery` | One-sample-lagged computed system power, not a direct live sensor. |
| `B0AV` | Yes | `ui16`, 2 | 12362 mV | Battery voltage. |
| `B0AC` | Yes | `si16`, 2 | 0 mA (signed) | + charging, − discharging. |
| `B0AP` | Yes | `si32`, 4 | 0 mW (signed) | Battery power; matches `B0AV × B0AC` to within rounding. |
| `TB0T` | Yes | `flt `, 4 | ≈ 34.6–35.9 °C | Battery temperature. |
| `AC-W` | Yes | `si8`, 1 | 1 | Adapter physically attached; stays 1 during MCL drain and CHIE inhibit. |
| `BUIC` | Yes | `ui8`, 1 | 85 | Battery charge %. |
| `CHIM`, `CHBI`, `CH0V`, `CHBV`, `CH0D`, … | Yes | read-only attributes | e.g. `CHIM=5000` | Undocumented charger-controller telemetry. Not written by MacPowerFlow because semantics and safe ranges are unverified. |

## What remains unverified by this investigation

- The sub-80% native-limit path (writing root's `com.apple.smartcharging.topoffprotection` `mclLimitValue` + posting `com.apple.smartcharging.defaultschanged`). It is documented by ChargePlan, Chargectl, and the Battery Toolkit macOS 27 fork, but MacPowerFlow did not write root preferences.
- Whether `bfD0/bfE0/bfF0` are readable by a root/entitled process on this exact M2. As user they return `kIOReturnNotPrivileged`; external M1 Pro/M3 Pro reports say hollow/unavailable even as root. No root read test was performed here.
- The exact private entitlement name protecting Apple's charge-inhibit SMC keys. It is not public; `CHTE/CH0B/CH0C` are absent from this M2's key index regardless.
- Wall-plug power and adapter/charger conversion efficiency (no inline power meter). `P_adapter` is DC input at USB-C; wall power is `P_adapter / η_adapter` with η not measured.
- Long-duration thermal/battery-protection behavior and behavior across sleep/wake or reboot. Tests were short and the original 85% native limit was restored.
- Live `0→1` transition of `SleepDisabled` for lid-closed awake was exercised later while the lid was open: the helper set the flag itself when another tool cleared it, and an explicit `SLEEP 0` cleared it and the running app re-armed it within 2 s (`helper_log_lid_awake.txt`). A full closed-lid overnight sleep test was not run.
- Hybrid charge mode pulse jitter: PowerUIAgent/powerd applies a 1 s native-limit pulse with ~1 s polling latency. Some pulses deliver a single charger step (~12–30 J) and occasionally a missed or double step; the measured-energy scheduler compensates over subsequent cycles. Peak battery power in tested runs stayed ≤~13.5 W (well below the ~20–25 W full charge), and average tracked the 1–5 W target within ~0.4–0.6 W.
