# Measured Lab Results (Rounds 1, 2, & 3)

This document records every measured number from three structured evaluation rounds running a **benchmarked 37-target production SwiftUI + RealityKit iOS app** (multi-target SwiftUI + RealityKit 3D + Metal + App Intents + Rust FFI `.xcframework` + XCUITest) alongside [examples/HelloCloud](../examples/HelloCloud) and SwiftPM targets on Google Cloud Spot Linux VMs versus an Apple Silicon Mac baseline.

> **Note on log citations:** Log paths in parentheses (such as `exp1-c3d/logs/sweetpad-build-run4.log` or `linux-lab/mac-smoke.log`) identify files in the lab's raw evidence archives. Local workstation prefixes and private identifiers are omitted, and Mac log filenames are normalized to `mac-*.log` for publication.

---

## 1. Test Environments & Versions

| Host / Profile | Hardware & OS | Toolchain / Simulator Stack | Evaluated Date |
|---|---|---|---|
| **Mac Baseline (Apple M2 Max)** | Apple M2 Max, 32 GiB RAM, macOS `25G342` | Xcode `27.3 Beta 2` (`27C5035i`), iOS `27.3` (`24C5049d`) simulator; Xcode `27.2` (`27B52`) used for Round 2 SDK export | 2026-11-30 to 2026-12-10 |
| **Round 1 CPU VM (`e2-standard-8`)** | 8 vCPU Intel Xeon @ `2.20 GHz` (Broadwell, no AVX-512), 31 GiB RAM, `100 GB pd-balanced`, Ubuntu `24.04` (`7.0.0-1018-gcp`), Mesa `llvmpipe` (LLVM `20.1.2`) | `agent-sim` `v0.1.0` -> `main @ 9d07a1c`, `x86Sim 0.5.2` / `0.7.3` (pinned) / `0.8.0` (AOT regressed), Swift `6.4.3`, `xtool 2.0.0-beta.2`, iOS `24B8117` | 2026-11-30 / 2026-12-01 |
| **Round 2 Exp 1 CPU VM (`c3d-standard-8`)** | 8 vCPU AMD EPYC `9B14` (Genoa, AVX-512), 32 GiB RAM (`31 GB` reported), `120 GB pd-balanced`, Ubuntu `24.04.5 LTS` (`7.0.0-1018-gcp`), Mesa `llvmpipe` `25.2.8` (LLVM `20.1.2`) | `SweetPad CLI 0.1.32` (Swift `6.4.2`, Swift Build `6.4.0`), `x86Sim 0.8.1` (Darling `549fe9ecc427df37`, system mode), iOS `27.2 (24B8117)`, `MetalToolchain 27B47` bridge | 2026-12-01 |
| **Round 2 Exp 2 GPU VM (`g2-standard-8`)** | 8 vCPU Intel Xeon @ `2.20 GHz` (Cascade Lake), 32 GiB RAM, `1x NVIDIA L4` (`23,034 MiB` VRAM, PCI `10de:27b8`), `150 GB pd-balanced`, Ubuntu `24.04.5 LTS`, `nvidia-driver-580-open` (`580.178.04`, CUDA `13.0`), Vulkan `1.4.312` | `SweetPad CLI 0.1.32`, `x86Sim 0.8.1`, iOS `27.2 (24B8117)`, `MetalToolchain 27B47` bridge | 2026-12-01 |
| **Round 3 CPU VM (`c3d-standard-8`)** | 8 vCPU AMD EPYC `9B14` (Genoa, AVX-512), 31 GiB RAM, `150 GB pd-balanced`, Ubuntu `24.04.5 LTS` (`7.0.0-1021-gcp`), Mesa `llvmpipe` `25.2.8` / Vulkan `1.4.318` | `SweetPad CLI 0.1.36` (Swift `6.4.2`, Swift Build `6.4.0`), `x86Sim v0.12.6` (`metal2vulkan 0.2.0` `0d011965f`, `x86sim dev/tool/mcp/pool/serve`), optional `xtool 2.0.0-beta.2` (`pre/2.x` `f5c7f053` inspected, Swift `6.4.3`), iOS `27.2 (24B8117)`, `MetalToolchain 27B47` bridge | 2026-12-10 |

---

## 2. One-Time Mac Prep & Toolchain Setup Timings

### Mac Prep (Round 2: Xcode `27.2` `27B52` | Round 3: Xcode `27.3 Beta 2` `27C5035i`, Zero Apple ID / Zero `.xip`)

| Operation | Measured Result | Notes / Lab Log |
|---|---|---|
| **Round 2: Precompile `.rkassets` (`xcrun realitytool compile`)** | **`8 s`** lock hold (`rc=0`), `.rkassets` -> `.reality` (`17,713 B`) | `mac-realitytool.log` |
| **Round 2: Export Darwin SDK (`sweetpad sdk export`)** | **`1,006,011,377 B`** `.tar.gz` (`109,663` files, `3,833,976,236 B` unpacked, `4,102,276,234 B` free required) | `mac-sdk-export.log` |
| **Round 3: Export `xtool` cross-SDK (`xtool sdk build ... --arch x86_64`)** | **`23.21 s`**, `1.2 GiB` (`82,000+` files) unpacked, **`824 MiB`** (`863,593,696 B`) `.tar.gz`, IAP SCP **`2m 06s`** (`7.0 MB/s`) | Must invoke `xtool.app/Contents/Resources/bin/xtool` (`XTL_CLI=1`); `Contents/MacOS/xtool` hangs as GUI. Stamp: `epoch=6,darwinTools=1.2.0,oam=1.4.1`. |
| **Round 3: Export SweetPad SDK (`sweetpad sdk export`)** | **`69.99 s`**, `3.6 GiB` (`109,849` files, `3,885,821,763 B`) unpacked, **`972 MiB`** (`1,019,525,253 B`) `.tar.gz`, IAP SCP **`2m 20s`** (`7.5 MB/s`) | Needed for `sweetpad setup --sdk` (`0.1.36`) and `x86sim tool xcodebuild`. |
| **Round 3: Copy `XcodeSystemResources.pkg` (`Xcode.app`)** | Direct copy, **`162 MB`** | Enables `x86sim ctl xip applesim` (`CoreSimulator 1215.2`, `192` files) on `x86Sim v0.12.6` with **no `.xip`** and **no Apple ID**. |
| **Round 3: Precompile `.rkassets` -> `.reality` (`xcrun realitytool compile`)** | **`3.31 s`**, `17,713 B` (`17 KB`) | Compiled for `iphonesimulator`, deployment target `26.0`. |
| **Round 3: Prebuilt Rust FFI `.xcframework`** | **`4.6 MB`** (`4,637 KB`) | Note: macOS-only `ditto` steps in external XCFramework sync scripts do not run natively on Linux. |

### Round 1 Setup & Disk Footprint (`e2-standard-8`, `100 GB pd-balanced`)

| Stage | Measured Time | Disk Footprint (`/dev/root` `96 GiB`) | Lab Log / Record |
|---|---|---|---|
| Base Ubuntu 24.04 image | — | `2.3 GiB` / `96 GiB` used | Round 1 setup record (`reports/linux-lab.md`) |
| `agent-sim v0.1.0` `install.sh` + `setup` (`x86Sim 0.5.2`) | **`1,368 s`** (`1 s` install, `1,367 s` setup); initial cold boot **`410 s`** | **`41 GiB`** used (+`38.7 GiB`) | Round 1 setup record (`reports/linux-lab.md`) |
| Upgrade to `agent-sim main` + `x86Sim 0.7.3` | **`274 s`** (`73 s` `cargo build --release`, `201 s` `setup-vm.sh`) | **`45 GiB`** used (`x86sim` `31 G`, `agent-sim` `2.6 G`, cache `4.5 G`) | Round 1 setup record (`reports/linux-lab.md`) |
| Install `xtool 2.0.0-beta.2` + Swift `6.4.3` + `--slim` SDK | **`121.65 s`** (`2.54 s` xtool, `44.81 s` swiftly, `16.12 s` apt, `37.78 s` tar, `35.73 s` SDK install) | **`56 GiB`** used -> **`63 GiB`** after SPM checkouts | Round 1 setup record (`reports/linux-lab.md`) |

### Round 2 Setup (`c3d-standard-8` vs `g2-standard-8`)

| Stage | `c3d-standard-8` (Exp 1) | `g2-standard-8` (Exp 2) | Lab Log |
|---|---|---|---|
| **NVIDIA driver + Vulkan (`nvidia-driver-570-open` -> `580.178.04`, CUDA `13.0`, Vulkan `1.4.312`)** | N/A | **`175.05 s`** + 1 reboot (`588 MB` downloaded) | `exp2-g2/logs/exp2/install-nvidia-vulkan.log` |
| **SweetPad `0.1.32` `.deb` + `x86Sim 0.8.1` AppImage** | **`35.27 s`** (`25.99 s` SweetPad `61.9 MiB`, `8.23 s` x86Sim `264 MiB`) | Included in prep | `exp1-c3d/logs/vm-install-tools.log` |
| **SweetPad SDK setup + sample iOS app build** | **`55.05 s`** (`durationMs: 49278` sample check after `/bin/sh -> bash` fix) | **`174.83 s`** (`durationMs: 79949` sample check) | `exp1-c3d/logs/sweetpad-build-run1.log`, `exp2-g2/logs/exp2/sweetpad-setup-build.log`, `exp2-g2/logs/exp2/sweetpad-sdk-setup.json` |
| **Apple-ID-free `MetalToolchain 27B47` Darling bridge (`.metal` -> `9.7K` `.air` / `8.2K` `default.metallib`)** | **`3.97 s`** smoke test (after cached fetch) | **`2.54–2.57 s`** smoke test (`800 MiB` / `838.9 MB` CDN fetch @ `230 MB/s`) | `exp1-c3d/logs/setup-apple-metal-bridge.log`, `exp2-g2/logs/exp2/sweetpad-setup-build-retry.log` |
| **iOS `27.2 (24B8117)` runtime fetch + AOT build** | `26 s` download (`7936M` @ `296 MB/s`, `~7 min` extract); **`44 s`** final AOT pass (`1744 MB`, `1720` chunks) | `~7.5 min` fetch + **`91.30 s`** AOT | `exp1-c3d/logs/x86sim-runtime-fetch.log`, `exp1-c3d/logs/x86sim-aot-build-24B8117.log` |

---

## 3. Build Timings (37-Target Production App, Round 1 & Round 2)

| Machine & Toolchain | Build Target & Configuration | Measured Result | Lab Log |
|---|---|---|---|
| **Mac Baseline (`Xcode 27.3`, `COMPILATION_CACHE_ENABLE_CACHING=NO`)** | Clean `arm64` simulator `build` (37-target production app) | **`277.86 s`**, `BUILD SUCCEEDED` | `linux-lab/mac-app-build.log` |
| **Mac Baseline (`Xcode 27.3`, `COMPILATION_CACHE_ENABLE_CACHING=NO`)** | `build-for-testing` (external SSD DerivedData) | **`212 s`**, `TEST BUILD SUCCEEDED` | `linux-lab/mac-build-for-testing.log` |
| **Mac Baseline (`Xcode 27.3`, `COMPILATION_CACHE_ENABLE_CACHING=NO`)** | `build-for-testing` (internal APFS DerivedData) | **`112 s`**, `TEST BUILD SUCCEEDED` | `linux-lab/mac-build-for-testing-rerun.log` |
| **Round 1 `e2-standard-8` (`xtool 2.0.0-beta.2`, Swift `6.4.3`)** | Full `.xcodeproj` (`arm64-apple-ios` cold / `ios-simulator` warm) | **FAIL** (`526.00 s` cold / `19.54 s` warm): `actool` & `xcstringstool` missing | `linux-lab/test3-logs/xtool-build-ios.log`, `xtool-build-sim.log` |
| **Round 1 `e2-standard-8` (`xtool 2.0.0-beta.2`)** | Isolated pure-Swift render package + `ProbeApp` (`@Observable` + SwiftUI) | Render package Swift compiled **`28.80 s`**; `ProbeApp.app` (`7.4 MB`) linked **`8.32 s`** warm | `linux-lab/test3-logs/xtool-build-render.log`, `xtool-probe-macro-render-2-timing.log` |
| **Round 2 `c3d-standard-8` (`SweetPad 0.1.32`) Run 1** | Cold clean `.xcodeproj` to Metal gate (`sweetpad setup metal` failed without Apple ID) | **FAIL (`rc=3`)**: `300.01 s` app / `155.49 s` test | `exp1-c3d/logs/sweetpad-build-run1.log` |
| **Round 2 `c3d-standard-8` (`SweetPad 0.1.32`) Runs 2–3** | App build hitting iOS 26+ `AppIntents` metadata gaps (`supportedModes`, `EntityStringQuery`) | **FAIL**: `151.69 s` / `162.46 s` | `exp1-c3d/logs/sweetpad-app-build-run2.json`, `exp1-c3d/logs/sweetpad-app-build-run3.json` |
| **Round 2 `c3d-standard-8` (`SweetPad 0.1.32`) Run 4 (`LM_ENABLE_LINK_GENERATION=NO`)** | Incremental app + unit/UI test runner (`YourApp.app` + unit tests + UI-test runner) | **PASS (`ok: true`)**: **`51.29 s`** (`durationMs: 48169`, `0` err, `20` warn) app; **`57.46 s`** (`durationMs: 55601`, `0` err, `233` warn) tests; **`17.54 s`** (`durationMs: 17535`) ad-hoc re-sign | `exp1-c3d/logs/sweetpad-build-run4.log`, `sweetpad-app-build-run4.json`, `sweetpad-test-build-run4.json`, `sweetpad-test-build-signed.json` |
| **Round 2 `g2-standard-8` (`SweetPad 0.1.32`, `LM_ENABLE_LINK_GENERATION=NO`)** | Clean cold `sweetpad test build` (all 37 targets + UI-test runner) | **PASS (`ok: true`)**: **`790.54 s`** wall (`durationMs: 510782` = `8 m 31 s` internal build, `0` err, `257` warn) | `exp2-g2/logs/exp2/sweetpad-setup-build-retry.log`, `exp2-g2/logs/exp2/sweetpad-test-build.json` |
| **Round 2 `g2-standard-8` (`SweetPad 0.1.32`) Diagnostic Pass B** | Incremental `sweetpad test build` after scratch `SimpleMaterial` diagnostic edit | **PASS (`ok: true`)**: **`33.78 s`** (`durationMs: 29362`, `0` err, `3` warn) | `exp2-g2/logs/exp2/simple/patch-and-build.log` |

---

## 4. Simulator Boot, Install, Launch & 3D Rendering Diagnostics (Rounds 1 & 2)

| Operation / Diagnostic | Mac Baseline | Round 1 `e2` (`x86Sim 0.5.2` / `0.7.3`) | Round 2 `c3d` (`x86Sim 0.8.1`, `llvmpipe`) | Round 2 `g2` (`x86Sim 0.8.1`, NVIDIA L4) | Lab Log |
|---|---|---|---|---|---|
| **Boot** | `38.80 s` | `410 s` cold (`0.5.2`); `51.46 s` warm (`0.7.3`) | Aborted at `53.38–54.10 s` (`ulimit -n 1024`); **`112.29 s`** cleanly with `ulimit -n 65536` | Booted cleanly (`EXP2_DEFAULT_BOOT_ALREADY_RUNNING=1`) | `exp1-c3d/logs/exp1/diagnose-boot.log`, `boot-install-launch.log`, `exp2-g2/logs/exp2/default/walk.log` |
| **Install `.app`** | `130.17 s` (`300 MB` unpacked) | `144.04 s` (`0.5.2`) / `117.89 s` (`0.7.3`) | `121.62 s` (unsigned, `2` AOT chunks failed) / **`69.57 s`** (ad-hoc signed, `201 MB` tier) | **`112.23 s`** (`1741 MB` AOT) | `boot-install-launch.log`, `walk-step1.log`, `default/walk.log` |
| **App Launch** | Immediate | `3.07 s` launch / `3.52 s` snapshot (`0.7.3`) | `99.75 s` unsigned `SIGTRAP` (`OSStatus -34018`); **`69.67 s`** launch (signed) -> `18.86 s` `Scenes` (`715 ms` snap) | Clean launch | `boot-install-launch.log`, `walk-step1.log`, `walk-step2.log` |
| **Studio 3D (Default `ShaderGraphMaterial`)** | **`0.69 s`**; full 3D scene | Blank grey 3D canvas; `cb 0xd0e` stalled `273.9 s`, `cb 0xf5b` `>7 min` (`6.16 GB` RSS) | `44.70–64.70 s` settle + **`4` `mtlvk hang` stalls** up to `68.5 s` (`cb 0x12aa`, `cb 0x25d8/d9/da`); **blank grey 3D canvas**, `4` failed `ArgumentBufferTextures` pipelines (`13c1`, `140b`, `1436`, `145a`) | **`0` `mtlvk hang` stalls**, `74.80 s` studio walk, `1070 MiB` VRAM, **still blank grey 3D canvas**, exact same `4` `ArgumentBufferTextures` failures (`5b26`, `5b47`, `5ba3`, `5c01`) | `walk-step3.log`, `walk-step4.log`, `studio3-mtlvk-delta.log`, `default/walk.log` |
| **Studio 3D (Round 2 Diagnostic `SimpleMaterial` check)** | N/A | N/A | Not tested on CPU | **`0` failed shaders (`FAILED_COUNT=0`, `FAILED_COUNT_AFTER=0`), `0` hangs, `41%` L4 util (`1,186 MiB` `mtlvk` / `1,210 MiB` total VRAM); full lit 3D scene rendered** | `exp2-g2/logs/exp2/simple/final-shots.log` |

### Exact `metal2vulkan` Shader Refusal Sites (Identical on CPU `llvmpipe` and `NVIDIA L4`, Unchanged in `0.2.0`)

Captured with `X86SIM_VKMTL_DUMP=1 MTLVK_LOG=1` (`exp1-c3d/logs/exp1/walk-step4.log`, `exp2-g2/logs/exp2/default/walk.log`, and verified again on `metal2vulkan 0.2.0` `0d011965f` in Round 3 — tracked in [#2](https://github.com/ss251/gcp-ios-dev/issues/2)):

1. `realitykit::vsGeometryModifier` + `realitykit::fsSurfaceShadow` (`30,021 B` vert / `44,807 B` frag) — `unsupported: ArgumentBufferTextures; needs NotImplemented at function realitykit::fsSurfaceShadow, block 27, instruction 264`.
2. `realitykit::vsGeometryModifier` + `realitykit::fsSurfaceShadow` (`24,677 B` vert / `37,015 B` frag) — `unsupported: ArgumentBufferTextures; needs NotImplemented at function realitykit::fsSurfaceShadow, block 3, instruction 5`.
3. `realitykit::vsGeometryModifier` + `realitykit::fsSurfacePbr` (`24,741 B` vert / `62,468 B` frag) — `unsupported: ArgumentBufferTextures; needs NotImplemented at function realitykit::fsSurfacePbr, block 3, instruction 137`.
4. `realitykit::vsGeometryModifier` + `realitykit::fsSurfacePbr` (`24,741 B` vert / `99,972 B` frag) — `unsupported: ArgumentBufferTextures; needs NotImplemented at function realitykit::fsSurfacePbr, block 3, instruction 194`.

---

## 5. Full 13-Test UI Smoke Matrix (Round 2 Baseline)

Measured against the Mac baseline (`linux-lab/mac-smoke.log`, `linux-lab/mac-smoke-results.json`), Round 2 Exp 1 CPU (`exp1-c3d/logs/exp1/uitests/results.json` + `uitests-part2/results.json`), Round 2 Exp 2 GPU Pass A (`exp2-g2/logs/exp2/uitests-default/results.json` + `uitests-default-part2/results.json`), and Round 2 Exp 2 GPU Pass B (`exp2-g2/logs/exp2/uitests-simple/results.json` + `runner.log`):

| # | Smoke Test Case | Mac Baseline (`Xcode 27.3`, iOS `27.3`) | Round 2 Exp 1 CPU (`c3d`, `llvmpipe`) | Round 2 Exp 2 GPU Pass A (`g2`, PBR Default) | Round 2 Exp 2 GPU Pass B (`g2`, `SimpleMaterial` diagnostic) | Root Cause of Linux Failure / Difference |
|---|---|---|---|---|---|---|
| 1 | 3D item edits & undo restore | **Pass** `88.022 s` | **Fail** `55.328 s` (`0.63x`) | **Fail** `60.615 s` (`0.69x`) | **Fail** `63.183 s` (`0.72x`) | Test asserted `12` seeded items; live catalog API returned `14` items. |
| 2 | First tap on 3D object offers edits | **Pass** `27.972 s` | **Fail** `77.981 s` (`2.79x`) | **Fail** `78.058 s` (`2.79x`) | **Fail** `74.307 s` (`2.66x`) | XCTest tapped 3D element immediately when count badge appeared, before async 3D scene finished presenting. |
| 3 | Guest estimate breakdown (no price) | **Pass** `68.806 s` | **Pass** `475.593 s` (`6.91x`) | **Pass** `355.510 s` (`5.17x`) | **Pass** `269.535 s` (**`3.92x`**) | True parity. |
| 4 | Signed-in estimate total | **Pass** `85.014 s` | **Pass** `697.009 s` (`8.20x`) | **Pass** `482.940 s` (`5.68x`) | **Pass** `357.775 s` (**`4.21x`**) | True parity. |
| 5 | Share picture keeps actions readable | **Pass** `65.649 s` | **Fail** `95.233 s` (`1.45x`) | **Fail** `90.991 s` (`1.39x`) | **Fail** `89.762 s` (`1.37x`) | Offscreen RealityKit reveal capture stayed on loading/retry state instead of exposing share action. |
| 6 | First-minute onboarding relaunch flow | **Fail** `25.965 s` (`line 203`) | **Fail** `30.648 s` (`1.18x`) | **Fail** `32.501 s` (`1.25x`) | **Fail** `32.776 s` (`1.26x`) | Baseline match: fails identically at line 203 on both Mac and Linux. |
| 7 | Multi-project persistence across opens | **Pass** `25.700 s` | **Pass** `102.899 s` (`4.00x`) | **Pass** `127.699 s` (`4.97x`) | **Pass** `121.605 s` (`4.73x`) | True parity. |
| 8 | Summary and tools sheet navigation | **Pass** `169.415 s` | **Fail** `1586.877 s` (`9.37x`) | **Pass** `1559.256 s` (`9.20x`) | **Pass** `929.507 s` (**`5.49x`**) | Unblocked by L4 GPU (`Pass A`); CPU stalled before room measurements element. |
| 9 | 3D hit-test visible band occlusion gate | **Pass** `13.915 s` | **Pass** `50.135 s` (`3.60x`) | **Pass** `51.902 s` (`3.73x`) | **Pass** `51.988 s` (`3.74x`) | True parity. |
| 10 | Floor-plan placement commit / rejection | **Pass** `206.664 s` | **Fail** `743.407 s` (`p2`; `p1` timed out `3600s`) | **Pass** `1023.105 s` (`p2`; `p1` timed out `3600s`) | **Pass** `778.047 s` (**`3.76x`**, single run) | Unblocked by L4 GPU; diagnostic pass trimmed `245 s` so all 13 tests finished in one run below `3600 s`. |
| 11 | Export to Files journey | **Fail** `59.485 s` (`line 664`) | **Fail** `63.293 s` (`line 656`) | **Fail** `64.106 s` (`line 656`) | **Fail** `63.318 s` (`line 656`) | Linux failed earlier at `line 656` (offscreen reveal image not ready); Mac failed at PDF `Save` picker (`line 664`). |
| 12 | Room resize gesture isolation | **Pass** `24.292 s` | **Pass** `80.294 s` (`3.31x`) | **Pass** `71.239 s` (`2.93x`) | **Pass** `69.580 s` (**`2.86x`**) | True parity (fastest ratio to Mac). |
| 13 | USDZ share & Quick Look sheet | **Pass** `49.343 s` | **Fail** `3.160 s` (`0.06x`) | **Fail** `0.430 s` (`0.01x`) | **Fail** `0.375 s` (`0.01x`) | Test hardcoded `/tmp/...`; Darling `private/tmp` is `0755 root:root` -> `NSCocoaErrorDomain Code=513` (`POSIX EACCES`). |
| **Total** | **13-Test Suite** | **11 Pass, 2 Fail**<br>`910.243 s` (`15 m 10 s`) | **5 Pass, 8 Fail**<br>`4,061.857 s` sum (`4,692.57 s` wall) | **7 Pass, 6 Fail**<br>`3,998.352 s` sum (`5,065.69 s` wall) | **7 Pass, 6 Fail**<br>**`2,901.758 s`** sum (**`3,069.59 s` wall**, single run) | **Passing-test ratio range (`g2` Pass B vs Mac):** **`2.86x–5.49x`** (`3.13x` aggregate passing-test sum). |

*(Note on Round 1 `x86Sim 0.7.3` UI tests, `linux-lab/test2-logs/*.log`: Round 1 ran `11` of `13` tests under an upstream `0.7.3` bug that executed every `--only-testing` test twice and masked pass-1 failures in JUnit output, scoring `4` pass, `1` mixed, `6` fail, `2` not run at `4.8x–11.3x` slower per pass. Upgrading to `x86Sim 0.8.1` in Round 2 eliminated double execution and produced valid `.xcresult` bundles.)*

---

## 6. Round 3 (2026-12-10): `SweetPad 0.1.36` + `x86Sim v0.12.6` + `xtool 2.0.0-beta.2` + Agentic MCP/Pool

Evaluated on a fresh `c3d-standard-8` Spot VM (`us-west4-b`, `150 GB pd-balanced`, Ubuntu `24.04.5 LTS`, kernel `7.0.0-1021-gcp`, Mesa `llvmpipe 25.2.8` / Vulkan `1.4.318`, IAP SSH ready in `46 s` over 3 attempts) with **zero Apple ID login** and **zero `Xcode.xip` download**.

### 6.1 Round 3 Setup, Boot & Toolchain Integration

- `x86sim ctl xip applesim XcodeSystemResources.pkg`: extracted `CoreSimulator 1215.2` (`192` files) -> `x86sim check` reported `ready: a phone can boot here` without `.xip`.
- `x86sim runtime fetch 24B8117`: **`325.16 s`** (`7936M` downloaded in `22 s` @ `350 MB/s`).
- `x86sim aot --jc ~/.cache/x86sim/jc-24B8117 build`: **`36.60 s`** (`1743 MB`, `115` of `598` chunks).
- `iPhone 17 Pro` (iOS `27.2`, `llvmpipe`) boot: **`160.46 s`** cold `wait_home` (`168.54 s` SpringBoard) / **`38.28 s`** warm `wait_home` (`45.10 s` SpringBoard), vs **`112.29 s`** in Round 2 (`x86Sim 0.8.1`).
- `x86sim dev setup swift-frontend`: installed `swift-6.4.3-RELEASE x86sim1`; `x86sim dev setup swiftbuild` installed `sweetpad 0.1.29` in **`4.54 s`**. Note: `x86sim dev setup sdk` still requires `--xip` (tracked in [#5](https://github.com/ss251/gcp-ios-dev/issues/5)), whereas `sweetpad setup --sdk` + `x86sim ctl xip applesim` works with zero `.xip`.
- `scripts/setup-apple-metal-bridge.sh` broke on stock `x86Sim v0.12.6` because `v0.12.x` removed `cli/libexec/arm64/runtime-fetch.py` and `aaextract.py`; replacing them with direct gdmf lookup + `ipsw fw aea` + streaming `AA01`+`pbzx`+`7z` extraction installed `MetalToolchain 27B47` cleanly and compiled `default.metallib`.

### 6.2 Track A (`xtool 2.0.0-beta.2`) vs Track B (`SweetPad 0.1.36` / `x86sim tool xcodebuild`)

| Workload / Command | Cold | Warm / Incr. | Result | Notes & Artifact Highlights |
|---|---:|---:|---|---|
| **Track A: `HelloXtool` (SwiftPM SwiftUI, `xtool 2.0.0-beta.2`)** | **`8.30 s`** | **`1.95 s`** | **PASS** | `100K` binary, launched & rendered identically on `x86Sim v0.12.6` (`@e3 image "Globe"`, `@e4 text "Hello, world!"`). |
| **Track A: `DemoXcode.xcodeproj` (asset-less `.xcodeproj`)** | **`9.15 s`** | **`2.14 s`** | **PASS** | `153K` binary + bundled resource, launched on `x86Sim v0.12.6`. |
| **Track A: `HelloCloud.xcodeproj` (`xtool 2.0.0-beta.2`)** | **`0.84 s`** | **`0.83 s`** | **FAIL** | Halted in SwiftBuild planning: missing `actool` ([#3](https://github.com/ss251/gcp-ios-dev/issues/3)). |
| **Track A: 37-target production app (`xtool 2.0.0-beta.2` & `pre/2.x` `f5c7f053`)** | **`239.47 s`** | — | **FAIL** | Resolved SPM dependencies & PIF conversion, then halted on missing `actool` + `xcstringstool` ([#3](https://github.com/ss251/gcp-ios-dev/issues/3)). |
| **Track B: `HelloCloud` (`SweetPad 0.1.36`)** | **`50.21 s`** (`50,095 ms`) | **`1.05 s`** (`935 ms`) | **PASS** | `0` errors, `0` warnings; SwiftUI edit rebuild: **`4.35 s`** (`4,084 ms`). |
| **Track B: `HelloCloud` (`x86sim tool xcodebuild`)** | **`51.39 s`** | **`0.99 s`** | **PASS** | `** TEST BUILD SUCCEEDED **`; SwiftUI edit rebuild: **`3.93 s`**. |
| **Track B: `HelloCloud` tests (`x86sim test`)** | **`76.26 s`** (`76.84 s` wall) | — | **2/2 PASS** | Unit test (`0.013 s`) + UI test (`15.032 s`); wrote `.xcresult`, `results.json`, `junit.xml`. |
| **Track B: 37-target production app unmodified (`SweetPad 0.1.36`)** | **`125.80 s`** | — | **FAIL** | Failed solely on `type 'Bundle' has no member 'module'` (`.rkassets` ignored on Linux; [#4](https://github.com/ss251/gcp-ios-dev/issues/4)). |
| **Track B: + `.reality`, NO `LM_ENABLE_LINK_GENERATION=NO` (`SweetPad 0.1.36`)** | **`254.20 s`** | — | **FAIL** | Linked `165 MB` `.app`, then native Linux `appintentsmetadataprocessor` caught a genuine Xcode 27.3 App Intents bug (`ExampleOpenIntent` combining `supportedModes` with `OpenIntent`). |
| **Track B: + `.reality` + `LM_ENABLE_LINK_GENERATION=NO` (`SweetPad 0.1.36`)** | **`92.15 s`** (`95.27 s` real; incr. over linked tree) | **`14.02 s`** (`14,015 ms`, `16.83 s` real) | **PASS** | **`0` errors** (`1,450` warnings cold / `1` warm). Built app (`Assets.car`, `default.metallib`, `Localizable.strings`, `.reality`, `LinkKit.framework`), unit tests, UI-test runner, and `.xctestrun` (vs Round 2 `126.29 s`). |

### 6.3 Round 3 Unit, UI, Rendering, & Agentic MCP/Pool Benchmarks

- **Production app install & 3D render (`x86Sim v0.12.6`, `metal2vulkan 0.2.0` `0d011965f`):** Installed (`64.02 s`, AOT `1739 MB`) and launched (`6.15 s`). RealityKit PBR room surfaces, IBL lighting, shadows, Liquid Glass frosted controls, and post-processing rendered on CPU `llvmpipe` (with `6.4 s` / `13.7 s` software-rasterization stalls), while `ShaderGraphMaterial` shaders remained skipped on `ArgumentBufferTextures` ([#2](https://github.com/ss251/gcp-ios-dev/issues/2)).
- **Production unit tests (`x86Sim v0.12.6`):**
  - Partial full-suite run (`~11 min`): **`695` test executions across `87` suites (`524 passed`, `116 failed`, `5 skipped`)**. Nearly every failure (`110` missing JSON fixtures, `3` missing snapshot PNGs, `4` source-scan checks) came from compile-time `#filePath` resolving to `/home/...` instead of Darling's `/Volumes/SystemRoot/home/...` — resolved cleanly by keeping `/home` and `/home/<user>` as real directories (so iOS `InstallCoordination` / `IXPlaceholder` succeeds; never symlinking top-level `/home`) and symlinking host workspace subdirectories (`/home/<user>/<subdir> -> /Volumes/SystemRoot/home/<user>/<subdir>`, plus non-`/home` host roots) inside Darling's root and existing `a64prefix*` / `a64testprefix*` prefixes in [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh), keeping genuine Linux paths intact in DWARF, coverage, `results.json`, and `.xcresult`.
  - Targeted 4-suite verification (`47` tests): **`43 passed, 4 failed`** in **`95.265 s`** (`97.74 s` real); pure-Swift & Rust FFI suites passed **`100%`** (`16/16`, `12/12`, `10/10`, plus `5/9` in the mixed FFI/fixture suite where the `4` failures were `#filePath` lookups).
- **Production UI smoke runs:** Two 2D layout XCUITests **passed** (`96.857 s` and `104.194 s` in a `208.3 s` / `266.5 s` session); one 3D interactive tap XCUITest failed (`68.130 s`) because the isolated VM could not reach the external catalog API endpoint.
- **Track C — End-to-End Agentic Loop, MCP & Ephemeral Pool (`c3d-standard-8`):**
  - **Edit-build-inspect-act loop:** `HelloCloud` SwiftUI edit -> incremental rebuild (`3.93 s` `x86sim tool xcodebuild`, `4.084 s` / `4.35 s` real `SweetPad 0.1.36`) -> `install` (`13.07 s`) -> `launch` -> `snapshot --compact` (`rev` hash update + stable `@e*` refs) -> `tap --after none` -> `snapshot --diff` (**`29 ms`**) -> `ax-audit` (**`690 ms`**, caught real WCAG contrast warnings `2.96:1` and `3.41:1`) -> `--marks` overlay screenshot. On SwiftUI modal sheets/alerts where AX reported `front: com.apple.springboard`, `snapshot --all --ocr` read sheet controls with coordinates in **`463–942 ms`**.
  - **MCP servers:** `x86sim mcp` (stdio JSON-RPC) exposed **`125` live tools** (`phones_list`, `pool_status`, `phone_take`, `phone_park`, `phone_release`, `snapshot`, `tap`, `fill`, `drag`, `set_value`, `batch`, `expect`, `ax_audit`, `xctest_run`, `dev_status`, `dev_build`, `dev_test`, `dev_ship`, `net_capture`, `net_mock`, `debug_start`, `profile_start`, etc.). `x86sim serve` (`127.0.0.1:7380`) + `x86sim serve link --agent --devices` exposed **`80` scoped device-only tools** over Streamable HTTP (`/mcp`, `Mcp-Session-Id` + expiring Bearer auth, rejecting unauthenticated/invalid requests `400`/`401`).
  - **Simulator pool (`x86sim pool up 1 --model 'iPhone 17 Pro' --preset lean`):** **`211.79 s`** total (template create + cold boot, full clone in **`1.2 s`** on GCE ext4), **`3,328–4,063 MB`** (`~3.3–4.1 GiB`) live RAM/device -> **4–6 concurrent booted iPhones** on one `31 GiB` `c3d-standard-8` Spot VM without KSM. `pool take --ttl 120 --reset apps` / `pool release` / `pool down --delete` verified cleanly.

---

## 7. Spot Lab Costs (`us-west4`)

Combined from exact GCP VM audit lifetimes (`instances.insert` to `instances.delete` / `stop`) and published `us-west4` Spot reference rates (`c3d-standard-8` `~$0.082–$0.0861/hr` Spot / `~$0.4091/hr` on-demand; `g2-standard-8` `~$0.5755/hr` Spot / `~$0.9614/hr` on-demand; `e2-standard-8` `$0.0416/hr` Spot / `$0.3019/hr` on-demand; `pd-balanced` `~$0.11/GB-month`):

| Lab Session | Machine & Disk | Active Lifetime | Est. Session Total (Compute + Prorated Disk + IAP) | Monthly Estimate (`8 hours a day`, `240 hours a month`, boot disk included) |
|---|---|---|---|---|
| **Round 1 (`e2-standard-8`)** | `100 GB pd-balanced`, `us-west4-a` | `4.40 hr` (`0.443 hr` + `3.956 hr`) | **`~$0.35–$0.45`** | **`~$21.60–$22.20/mo`** *(at `8 hours a day`, `240 hours a month`, `100 GB` boot disk included)* |
| **Round 2 Exp 1 (`c3d-standard-8`)** | `120 GB pd-balanced`, `us-west4-b` | **`3.083 hr`** (`02:23:58Z`–`05:28:56Z`) | **`~$0.35`** | **`~$33.84/mo`** *(at `8 hours a day`, `240 hours a month`, `120 GB` boot disk included)* |
| **Round 2 Exp 2 (`g2-standard-8` + L4)** | `150 GB pd-balanced`, `us-west4-a` | **`3.552 hr`** (`04:06:05Z`–`07:39:13Z`) | **`~$2.15–$2.30`** | **`~$154.62/mo`** *(at `8 hours a day`, `240 hours a month`, `150 GB` boot disk included)* |
| **Round 3 (`c3d-standard-8`)** | `150 GB pd-balanced`, `us-west4-b` | **`1.608 hr`** (`12:14:28Z`–`13:50:58Z`) | **`~$0.18`** (`~$0.14` compute + `~$0.04` disk/IAP) | **`~$37.16/mo`** *(at `8 hours a day`, `240 hours a month`, `150 GB` boot disk included; `$0/hr` compute when stopped, `~$16.50/mo` warm disk)* |

---

## 8. Round 4 (2026-12-13/14): lanes from a machine image, `magic-cabinet-ios` `main` at `98a0a5a6`

Run from a Linux control host (no Mac) with `scripts/lane.sh`: `c3d-standard-8` Spot VMs in `us-west4-a/b` cloned from a `59.6 GB` machine image of the warm toolchain (`x86Sim 0.12.9`, `SweetPad 0.1.36`, iOS `27.2`, AOT cache current, precompiled `.reality`). Numbers below come from each lane's `out/timings.txt` and `results.json`.

| Step | Result |
|---|---|
| Machine image from the stopped warm VM | `~5 min`, `59.6 GB` stored, `$0` compute |
| `up` (create from image, IAP SSH, sync branch) | `~5 min` |
| App + test targets, cold DerivedData (SweetPad `0.1.36`) | `271 s` (warm single lane), `407 s` / `414 s` (two fresh lanes building at once) |
| Walk: `-mc-api-dev -mc-seed-kitchen -mc-exact-finish 21stcn:BA` | Barley L-shape, `15 cabinets`, 3D settled at `180 s` (`~70 s` app install, cold USDZ load); the gate needs both a non-blank canvas and a `<n> cabinets` summary |
| Unit suite, first pass, one session | `566` passed, `4` failed, `804` not reached when the `x86sim` session hit its `1800 s` cap (replaced by the sharded run in 8.2) |


Build blockers found on this app and their fixes (no app code changed): `librsvg2-bin` for Stripe SVG assets (`actool` shim), the SweetPad backend because `x86sim tool xcodebuild` does not wire the Metal bridge for `LiquidShaders.metal`, the untracked `McEngineFFI.xcframework` (it has an `ios-arm64-simulator` slice, which is all `x86Sim` needs), and the precompiled `.reality` overlay.

### 8.1 UI smoke matrix on CPU, `x86Sim 0.12.9`: all 13 tests run

Two lanes, UI target built once (`407 s`), tests run in four shards on one lane with `LANE_API_PROXY=3000=<dev API>` (see the cold/warm note below). Mac baselines are the ones held in section 5 (nothing was run on a Mac for this round).

| # | Test | Mac | Linux | Same as Mac? | Reason / evidence |
|---|---|---|---|---|---|
| 1 | CabinetEdit `testFourCabinetEditsAndUndoRestore` | Pass `88.0 s` | Fail `47.6 s`, `CabinetEditUITests.swift:78` | No | Expects the 14-cabinet seeded Barley kitchen, the lane got `15 cabinets` (the walk showed 15 as well). Cause not established: the app is built from a newer commit than the Mac run, and the dev catalogue moves. |
| 2 | CabinetEdit `testTheFirstTapOnACabinetOffersItsEdits` | Pass `28.0 s` | Fail `100.5 s`, line `70` | No | Passes the `<n> cabinets` wait (line `22`) only with the proxy; then `Move is offered on the first card` is missing. The proxy log has `404` on some catalogue finish codes; whether the dev API or the proxy causes them is unproven. |
| 3 | Estimate `testAGuestSeesTheListPriceInGroups` | Pass `68.8 s` | Fail `89.4 s`, `EstimateUITests.swift:44` | No | Not investigated further. |
| 4 | Estimate `testASignedInEstimateLeadsWithTheTotal` | Pass `85.0 s` | Fail: the UI-test runner crashed | No | Crash report not examined. |
| 5 | Estimate `testSharePictureKeepsItsActionsReadable` | Pass `65.6 s` | **Pass** `1155.8 s` (`17.6x`) | Yes | |
| 6 | FirstMinute `testStartMyKitchenBuildsAKitchenWithARealPictureThatSurvivesRelaunch` | Fail `26.0 s`, line `203` | Fail `29.7 s`, line `297` (`startKitchen.waitForExistence(timeout: 20)`) | No | Same test fails on both, at different lines; the test file changed since the Mac run, so same assertion is not shown. |
| 7 | KeptKitchen | Pass `25.7 s` | **Pass** `98.4 s` (`3.8x`) | Yes | |
| 8 | KitchenScreen `testTheSummaryAndToolsUnderTheKitchen` | Pass `169.4 s` | Fail `75.4 s`, line `41` | No | `Lost connection to the application`: the app process ended mid-test. |
| 9 | OcclusionGate | Pass `13.9 s` | **Pass** `35.5 s` (`2.5x`) | Yes | |
| 10 | RailState `testFloorPlanPlacementCommitsOrExplainsRejection` | Pass `206.7 s` | Fail: `timed out after 1800 s` (session cap) | No | Passed in Round 2 on a GPU VM in `1023 s`; here the 30-minute cap hit. |
| 11 | RailState `testVisibleCoreKitchenExportToFilesJourney` | Fail `59.5 s`, line `664` | Fail `193.4 s`, line `841` | Same kind | Both: the Files picker never exposes `Save` for the PDF. Line numbers differ because the test file changed since the Mac run. |
| 12 | ScanRecovery | Pass `24.3 s` | **Pass** `92.2 s` (`3.8x`) | Yes | |
| 13 | ShareQuickLook | Pass `49.3 s` | Fail `2.2 s` | No | `NSCocoaErrorDomain 513` writing the USDZ under `/tmp` (same cause as Round 2: the simulated `/private/tmp` is not writable). |

**4 pass, 9 fail, against the Mac's 11 pass, 2 fail.** Counting a failure as "same as Mac" only where the failing assertion matches, tests 5, 7, 9 and 12 pass and test 11 fails the same way; the other 8 differ from the Mac. The goal "every UI test passes or fails like the Mac" is **not met**.

Cold vs warm catalogue (the earlier hypothesis): `testTheFirstTapOnACabinetOffersItsEdits` was run on a cold simulator and again on a warm one, and both fail at line `22`, so the first-launch "Couldn't reach the catalog" screen was not the cause. The UI tests launch without `-mc-api-dev`, so a Debug simulator build calls `http://localhost:3000`, where nothing listens on a lane. With `LANE_API_PROXY` the same test passes line `22` and fails later (row 2).

### 8.2 Unit suite, 8 shards on two lanes (`scripts/lane-shards.py`)

Shards by suite, alphabetical, 27 suites each. A session is capped at `1800 s`; a test the cap cut off shows as `timed out after 1800 s` and is counted here as **not reached**, not as a code failure. Two simulators ran at once on each lane for part of the time (a third failed to boot, `no frame`), so slow tests overlap with other load.

| Shard | Tests | Passed | Failed | Skipped | Not reached | Session |
|---|---|---|---|---|---|---|
| u1 | 195 | 195 | 0 | 0 | 0 | `656 s` |
| u2 | 121 | 104 | 0 | 0 | 17 | cap hit |
| u3 | 342 | 338 | 4 | 0 | 0 | `1175 s` |
| u4 | 282 | 272 | 4 | 5 | 1 | cap hit |
| u5 | `157` seen, **shard not finished** | 149 | 8 | 0 | rest of shard unknown | stopped at the VM-hour limit (`1870 s` and still running) |
| u6 | 207 | 207 | 0 | 0 | 0 | `230 s` |
| u7 | 197 | 196 | 1 | 0 | 0 | `743 s` |
| u8 | 202 | 202 | 0 | 0 | 0 | `278 s` (a second run of u8 on the other lane: `201` passed, `1` failed) |
| **Total** | `1703` seen | **`1663`** | **`17`** | `5` | `18` plus the unfinished tail of u5 | |

The first pass counted `1375` tests; the shards add up to more (`1546` without u5), and the difference was not reconciled. **Coverage is not complete: u2's 17 and u4's 1 were never executed, and u5 was cut off.** Those need a re-run in smaller shards (`lane-shards.py` with `16` shards).

`5` skipped tests are `KitchenAssistantModelEvaluationTests` (they skip themselves; they need the on-device model).

No Mac unit run is held, so no failure below is marked "Mac fails it too". The classification is by repeat evidence on Linux:

| Failure | Evidence | Reading |
|---|---|---|
| `PlanImportRuntimeTests.anImageOnlyPlanIsReadByOCR` (`180 s` limit), `PlanImportEvidenceDumpTests.dumpEvidence` (`300 s` limit) | Fails in the first pass, and again in u5 on both lanes | Linux only, deterministic: OCR does not finish in the limit under emulation |
| `PlanImportSceneCommitTests.aFailedReadNeverLeaksIntoTheReadQueuedBehindIt` (`.readTimedOut`) | u5, queued behind the OCR read | Same cause as the OCR tests, likely |
| `FinishFidelityTests` colour delta `5.61` vs `5.5` (`Dove White`) | Fails in the first pass and in u3 | Linux only, deterministic: software renderer colour differs slightly |
| `StudioShareExperienceTests.designerRevealView...` offscreen colour count | Fails in the first pass and in one u8 run; passes in the other u8 run | Offscreen render; intermittent on Linux |
| `FirstMinuteTests.aRunDrawsEachFurtherCardInTheStudioItPrepared` image difference `4.64` (limit `1`), `KitchenPaletteTests` x2 (grain, `isAuthoredFrontWarmed`), `OrbitCabinetVisibilityTests` (`opacityDiff <= 8`), `PhotoIslandTests` (`flow.stage == .result`) | One run each | Offscreen RealityKit render differs; Linux, not repeated |
| `FirstKitchenTests` x2 (`20 s` limit took `215 s`), `KitchenDoctorTests` (`50 ms` limit took `55 s`), `ImportFlowTests` observer, `RustKernelStage2Tests` (`p50` `30.5 ms` vs `25 ms`) | One run each | Time budgets; the first three overshoot by `10x` to `1000x`, which means the test was stalled, not slow: suspected load from the second simulator, not proven |
| `islandSwitch...`, `wallCabinetsSwitch...`, `hoodSwitch...UpdatesDesignScene...` (u5, `20` to `28 s`, `2` issues each) | One run, fail fast | Not examined |

### 8.3 Cost (first pass)

Billing is per second while a VM exists. Total VM time for this round: `~5.2 h` over `4` VMs (`2.33 h` + `1.58 h` + `1.27 h`, plus the image build, which runs against a stopped VM). At published `us-west4` rates (Spot `c3d-standard-8` `$0.0861/h`; `pd-balanced` `$0.11/GB-month`, so `150 GB` is `$0.0226/h`): **`~$0.11` per lane-hour** and `~$0.57` for the whole round. Billed while no lane exists: the machine image (`59.6 GB`, `~$3 to $3.5/month` at snapshot-storage rates) and the retained lab VM's `150 GB` disk (`~$16.50/month`). Retiring the lab disk in favour of the image saves `~$13/month`.

### 8.4 Cost (second pass, 2 lanes from the image)

`ios-lane-uia` and `ios-lane-unit`, Spot `c3d-standard-8`, each up `3.02 h` (created `22:57`, deleted `01:58` UTC): **`6.04` VM-hours** (`0.04 h` over the `6` limit, the time deletion took after u5 stopped), about `$0.66`. The limit was read as per pass (the first pass used `5.2 h` and is counted in 8.3). `0.9 h` of that was lost early to a bug that wrote an empty `lane.env` on the VM (fixed). All lane VMs and disks are deleted; one machine image remains.

---

## 9. Round 5 (2026-12-14): the same commit against the Macs' catalogue stand-in

Same app commit (`main` at `98a0a5a6`), two fresh lanes, `4.0 VM-hours` in total (`ios-lane-uia` `2.00 h`, `ios-lane-unit` `2.00 h`, about `$0.44`), both deleted at the end. Mac results come from the app repo's CI on this commit: one green run whose smoke job ran the `10` core UI tests (all passed, `MC_CATALOG_UI=1`, `240 s` per-test allowance) and the full unit suite (`1863` tests, `1862` passed, `1` expected failure); the three nightly runs for this commit hold no UI results because their UI jobs failed before running any test.

### 9.1 Which API the UI tests talk to

The UI tests launch without `-mc-api-dev`, so a Debug simulator build calls `http://localhost:3000`. On the Macs that port is a shared stand-in (`GET /api/catalog/*` served from a disk cache filled from production, `POST` passed through, any other path `404`). Round 4's lane sent that port to the dev API. A lane now runs the same stand-in on `127.0.0.1:3000` (`LANE_SERVER_DIR` / `LANE_SERVER_CMD` / `LANE_SERVER_PORT`, see docs/LANES.md).

Proof that the API choice mattered: against the dev API `CabinetEditUITests.testFourCabinetEditsAndUndoRestore` failed (`15 cabinets`, expected `14`) and `testTheFirstTapOnACabinetOffersItsEdits` failed (line `70`); against the stand-in both pass. The estimate tests, which also failed against the dev API, pass too. The `404`s on some catalogue finish codes (`ocean`, `kingka`, `coline`) are not caused by a proxy: production returns `404` for them as well (the stand-in log of this round: `450` answered, `1852` cache misses that production answered `404`, which the stand-in relays as `502`; the Macs' stand-in does the same).

### 9.2 UI tests: 10 of 13 ran against the stand-in, 3 did not run

Lane times are `5x` to `17x` the Mac's. `*` marks a test that ran while a second simulator was running on the lane (load average `16` to `48`), which can slow a test and move a timing assertion.

| # | Test | Mac (this commit unless noted) | Lane, stand-in | Reading |
|---|---|---|---|---|
| 1 | CabinetEdit `testFourCabinetEditsAndUndoRestore` | Pass (CI) | **Pass** `1425 s` | Round 4's failure came from the dev API |
| 2 | CabinetEdit `testTheFirstTapOnACabinetOffersItsEdits` | Pass `28 s` (Round 2 Mac) | **Pass** `94 s` | same |
| 3 | Estimate `testAGuestSeesTheListPriceInGroups` | Pass (CI) | **Pass** `578 s` * | same |
| 4 | Estimate `testASignedInEstimateLeadsWithTheTotal` | Pass `85 s` (Round 2 Mac) | **Pass** `965 s` | same |
| 5 | Estimate `testSharePictureKeepsItsActionsReadable` | Pass `66 s` (Round 2 Mac) | not run | passed against the dev API in Round 4 (`1156 s`) |
| 6 | FirstMinute `testStartMyKitchenBuildsAKitchenWithARealPictureThatSurvivesRelaunch` | Fail, line `203` (Round 2 Mac) | Fail `40.6 s`, line `297` | unexplained: `startKitchen.waitForExistence(timeout: 20)` (`FirstMinuteUITests.swift:297`) fails with the stand-in as with the dev API; the Mac result is from an older commit, so the lines cannot be compared |
| 7 | KeptKitchen | Pass (CI) | **Pass** `334 s` * | |
| 8 | KitchenScreen `testTheSummaryAndToolsUnderTheKitchen` | Pass `169 s` (Round 2 Mac) | Fail: `timed out after 1800 s` | unexplained: against the dev API it lost the app connection at line `41` after `75 s` |
| 9 | OcclusionGate | Pass (CI) | **Pass** `249 s` * | |
| 10 | ScanRecovery `testRoomResizeGestureDoesNotScrollThePlan` | Pass (CI) | Fail `113 s` * , `ScanRecoveryUITests.swift:124`: `79.3` not greater than `200.0` ("the target must be the canvas") | unexplained: passed against the dev API in Round 4 (`92 s`, no second simulator); not re-run alone |
| 11 | RailState export to Files journey | Pass (CI) | not run | failed against the dev API in Round 4 at line `841` (the Files picker shows no `Save`); the Mac passes it on this commit, so that is a lane difference, not re-checked here |
| 12 | RailState `testFloorPlanPlacementCommitsOrExplainsRejection` | Pass `207 s` (Round 2 Mac) | not run | hit the `1800 s` cap in Round 4 |
| 13 | ShareQuickLook | Pass (CI) | Fail `1.2 s`, `NSCocoaErrorDomain 513` | proven: the USDZ is written under `/tmp`, and the simulated `/private/tmp` is not writable (same in Rounds 1 to 4); a lane difference |

Totals: `6` pass, `4` fail, `3` not run. The not-run tests and the 3 extra smoke tests the Macs run (`testDesignFromScratch...`, `testKitchenToolsOpen...`, `testVisibleFloorPlanCommitJourney`) were cut by the VM-hour limit. Several UI tests take `10` to `25` minutes on a lane, so a session with more than one of them hits the `1800 s` cap: test 3 was first lost that way in a three-test session and passed on its own; test 8 hit the cap on its own.

### 9.3 Unit suite: one suite per session, two simulators

Round 4's cap hits came from one slow suite starving the rest of a shard's tests, not from the tests themselves: the `17` tests that were `timed out after 1800 s` in shard `u2` all pass when their suites run alone (for example `CabinetReorderTests` `3` of `3`, `CatalogSnapshotTests` `31` of `31`). Result across both rounds, by test identifier, taking each test's runs together:

| Outcome | Tests |
|---|---|
| Passed in every run that completed | `1725` |
| Failed in every run (`9`) or in some runs (`4`) | `13` |
| Skipped (`KitchenAssistantModelEvaluationTests`, they skip themselves) | `5` |
| Not completed (`KitchenAssistantToolLayerTests.anAdjacentMove...`: cut by the cap, then by the VM-hour limit) | `1` |
| **Distinct test identifiers with a result** | **`1744`** |

The Mac total is `1896`, not `1863`: `85` XCTest, `1778` Swift Testing core and `33` in a separate KitchenPalette run (section 10 corrects this). The gap to the lane's `1744` ids was `152`, and it was the lane's fault: `lane-shards.py` missed 20 suites declared as `@MainActor @Suite("name")` on one line, so they were never selected (fixed in Round 6, section 10).

Every failure below passes on the Mac (CI run: `1862` passed, `1` expected failure), so each is a lane difference; the last column says what is proven.

| Test | Lane runs | Class | Evidence |
|---|---|---|---|
| `PlanImportRuntimeTests.anImageOnlyPlanIsReadByOCR` | fails in `4` of `4` | Linux, proven cause | the app's own read gives up: `plan read failed after 98 s: That plan took too long to read` (OCR is too slow on the CPU simulator) |
| `PlanImportSceneCommitTests.aFailedReadNeverLeaksIntoTheReadQueuedBehindIt` | fails `2` of `2` | Linux, same cause | `.readTimedOut`, queued behind the OCR read |
| `PlanImportEvidenceDumpTests.dumpEvidence` | fails `3`, passes `1` | timing | `300 s` limit exceeded in the failing runs |
| `FinishFidelityTests.testEachFinishReadsAsItsSupplierPhotograph` | fails `2` of `2` | Linux, deterministic | colour distance `5.61` vs limit `5.5` (software renderer) |
| `ImportFlowTests.mckitPresentationObserverWaitsPast1500msUntilReady` | fails `2` of `2` | Linux, cause not proven | `Expectation failed: settled`, also when run with only `5` tests |
| `RustKernelStage2Tests.measureStage2RustVsJSCTimings` | fails `2` of `2` | Linux speed | `sessionReorder.p50Ms` `30.5`, `27.7` vs limit `25` |
| `KitchenDoctorTests.evaluatesAllStandardsOffMainUnderBudget...` | fails `2`, passes `1` | timing | limit `50 ms`; took `55 s` under load, `4.9 s` on its own, passed once; always far over on this CPU |
| `FirstKitchenTests` x2 (`20 s` limit) | failed once at `215 s`, pass `2` of `2` when re-run | timing | proven by the re-run alone: the one failure was load |
| `StudioShareExperienceTests.designerRevealView...` | fails `2`, passes `1` (two runs of the same shard) | intermittent render | offscreen colour count |
| `FirstMinuteTests.aRunDrawsEachFurtherCardInTheStudioItPrepared` | fails `1` | unexplained | image difference `4.64` vs limit `1` |
| `KitchenPaletteTests` x2 (`aRailsSurfaceTurnsWithItsGrain`, `studioViewWarms...`) | fail `1` each | unexplained | one run; render checks |
| `CatalogRunBreakTests.theTypedRoomTakesEachFinishOnItsOwnSeed(layout:)` | crashes `1` | unexplained | `Crash: MagicCabinet at ...`, one run, not re-run |
| `KitchenAssistantToolLayerTests.anAdjacentMove...` | never completed | not run | cut by the cap, then by the limit |

### 9.4 Lessons for running lanes

- A simulator booted for a one-off job stays up and holds `3` to `4 GB` of memory and a `darlingserver`; after `6` of them the host refused new boots (`host limit reached: load 48, 1.7 GB free`, `X86SIM_MAX_LOAD` / `X86SIM_MIN_FREE_MEM`). Kill a finished job's simulator, or reuse the one phone.
- Two simulators on a lane worked; more make every test slower and move timing assertions. Run timing checks with nothing else on the lane.
- Test ids with `()` need `\(\)` through `lane.sh test` (the arguments go through a remote shell).

---

## 10. Round 6 (2026-12-14): the remaining UI tests and the missing unit suites

Same commit, two fresh lanes with the Macs' catalogue stand-in, `2.85 VM-hours` in total (`1.43 h` each, about `$0.31`), both deleted at the end. Every UI test ran alone on its lane (one simulator, nothing else running); unit suites ran two at a time. Mac results are the app repo's CI on this commit where a test is in its smoke set (`10` tests, all passed), otherwise the older Round 2 Mac baseline.

### 10.1 All UI tests against the stand-in (13 + the 3 extra smoke tests)

| # | Test | Mac | Lane | Class and evidence |
|---|---|---|---|---|
| 1 | CabinetEdit `testFourCabinetEditsAndUndoRestore` | Pass (CI) | **Pass** `1425 s` | |
| 2 | CabinetEdit `testTheFirstTapOnACabinetOffersItsEdits` | Pass `28 s` | **Pass** `94 s` | |
| 3 | Estimate `testAGuestSeesTheListPriceInGroups` | Pass (CI) | **Pass** `578 s` | |
| 4 | Estimate `testASignedInEstimateLeadsWithTheTotal` | Pass `85 s` | **Pass** `965 s` | |
| 5 | Estimate `testSharePictureKeepsItsActionsReadable` | Pass `66 s` | **Pass** `1119 s` | |
| 6 | FirstMinute `testStartMyKitchenBuilds...Relaunch` | Fail line `203` (old commit) | Fail line `297` in `4` of `4` runs (`30 s` to `41 s`, once alone) | unexplained, consistent: `startKitchen.waitForExistence(timeout: 20)` for `kitchens.start` after a fresh launch fails; no screenshot kept (the result bundle is overwritten by the next session) |
| 7 | KeptKitchen | Pass (CI) | **Pass** `334 s` | |
| 8 | KitchenScreen `testTheSummaryAndToolsUnderTheKitchen` | Pass `169 s` | not finished: `timed out after 1800 s` alone (Round 5); a `3600 s` limit run was cut at `1624 s` by the VM-hour limit | unexplained, consistent: still tapping through the screen after `27 min` |
| 9 | OcclusionGate | Pass (CI) | **Pass** `249 s` | |
| 10 | ScanRecovery `testRoomResizeGestureDoesNotScrollThePlan` | Pass (CI) | **Pass** `87 s` alone | proven load: it failed at line `124` (`79.3` not greater than `200`) when a second simulator ran, and passes alone |
| 11 | RailState export to Files journey | Pass (CI) | Fail line `841` in `2` of `2` runs (`193 s`, `176 s`) | unexplained, consistent: `Direct PDF file picker did not expose Save. buttons=["Sheet Grabber", "Close", "Share Photo", "Edit Photo", "Drawing PDF", "Kitchen File", "More", "Finish", ...]`; the list holds only the app's buttons, so the Files picker (a system view) never shows up in the accessibility tree: probable cause, not proven |
| 12 | RailState `testFloorPlanPlacementCommitsOrExplainsRejection` | Pass `207 s` | Fail: `timed out after 1800 s`, alone | unexplained, consistent with Round 4 (same cap) |
| 13 | ShareQuickLook | Pass (CI) | Fail `1.1 s`: `NSCocoaErrorDomain 513`, `Permission denied` creating `/tmp/mc-sai75-shots` | proven: the simulated `/tmp` is not writable; setting the lane's `private/tmp` to `1777` did not change it, so the restriction is in the Darling overlay, not the lane prefix |
| 14 | FirstMinute `testDesignFromScratch...` (Mac smoke) | Pass (CI) | **Pass** `78 s` | |
| 15 | RailState `testKitchenToolsOpenTheirSheets...` (Mac smoke) | Pass (CI) | **Pass** `187 s` | |
| 16 | RailState `testVisibleFloorPlanCommitJourney` (Mac smoke) | Pass (CI) | **Pass** `235 s` | |

`11` of `16` pass; `5` fail (6, 8, 11, 12, 13). Of the `10` smoke tests the Mac CI passed, `8` pass on the lane (the export journey and ShareQuickLook do not).

### 10.2 Unit suites that were missing

The lane's earlier unit runs left `152` Mac test ids without a result. They sat in `20` suites that `lane-shards.py` never selected (`@MainActor @Suite("name")` on one line). The script now finds them (`232` suites instead of `207`). Run this round:

| Suite set | Result |
|---|---|
| `KitchenEngineTests`, `MeasuredDoorTests` | `36` tests: `34` passed, `1` expected failure (the Mac has `1` expected failure too), `1` failed: `largestGoldenResolveTimeIsMeasured` took `2.64 s` against a `2 s` limit (Linux speed) |
| `CabinetEditTests`, `RoomRule*`, `RoomDoorTests`, `SignOutTests`, `FirstView*`, `RoomSizeEntryTests`, `KitchenTitleTests`, `ScenesHomeTopTests` | `58` of `58` passed |

Still without a result (`64` test functions, cut by the VM-hour limit): `PhotoFinishMatchTests` `22` (`9` seen passing in a cut-off session), `KitchenAssistantToolLayerTests` `15`, `PhotoPositionsPlacementAndCameraTests` `7`, `PhotoStudioTests` `6`, `PhotoIslandTests` `5`, `PhotoFeaturesPlacementTests` `5`, `CatalogRunBreakTests` `3` (the cases after the one that crashed), `OrbitCabinetVisibilityTests` `1`. That is `1896 - 64 = 1832` ids expected with a result; the lane has `1838` (`1744 + 94`), so the Mac count is reconciled to within the parameterised and renamed ids.

The unexplained unit failures seen once (`FirstMinuteTests`, `KitchenPaletteTests` x2, `CatalogRunBreakTests` crash, `StudioShareExperienceTests`) were not re-run alone twice in this round; their section 9.3 labels stand.

### 10.3 Notes

- The Files picker and the `/tmp` write failures are tied to the simulator's userland, not to timing; the CPU renderer shows up as slow tests (`3x` to `17x`), not as wrong results.
- Running a test alone mattered: ScanRecovery failed with a second simulator and passes without one.

---

## 11. Round 7 (2026-12-14): the last unit suites, and the verdict for crews

One lane, `0.93 VM-hours` (about `$0.10`), deleted at the end. Total across Rounds 5 to 7 on this commit: `2.85 + 0.93` plus Round 5's `4.0`; the VM-hour log of each round is kept with the run.

### 11.1 Unit suites that were missing

| Suite | Result |
|---|---|
| `KitchenAssistantToolLayerTests` | `33` of `33` passed in `1718 s` (includes `anAdjacentMove...`, which had never completed) |
| `PhotoIslandTests` | `4` passed, `1` failed: `photoFlowFromScratchBuildsIslandAndSyncsEditStateWhereasSmallMeasuredRoomRefusesCleanly` (`flow.stage == .result`, line `260`); it failed in Round 4 too, so it is consistent on the lane, cause not found |
| `PhotoFeaturesPlacementTests`, `PhotoPositionsPlacementAndCameraTests`, `PhotoStudioTests`, `OrbitCabinetVisibilityTests` | `19` tests: `18` passed, `1` failed: `photoStudioShareItemExportsCleanPhotoAndKitchenCardPNGs` (`[CoreTransferable] Exporting the item failed for an unknown reason`, line `123`), one run, unexplained. `OrbitCabinetVisibilityTests` passed here after failing once in Round 4, so it is intermittent |
| `PhotoFinishMatchTests` | cut off by the VM-hour limit: `8` of `22` seen passing (`0` failing) |
| `CatalogRunBreakTests` (the `3` cases after the crashing one) | not run: my test ids matched no test (`Executed 0 tests`) |

Mac ids still without a lane result: `17` (`PhotoFinishMatchTests` `14`, `CatalogRunBreakTests` `3`), so `1879` of `1896` have one. Reason: VM-hour limit, plus a wrong test id for the `CatalogRunBreakTests` cases (they need the `(layout:)` / `(layout:opening:)` forms and a run on their own, because the first case in that suite crashes the process).

Not done (cap): the five single-run unit failures (`FirstMinuteTests` image diff, `KitchenPaletteTests` x2, `CatalogRunBreakTests` crash, `StudioShareExperienceTests`) were not re-run alone twice, so each stays "seen once, unexplained"; and no screenshot was taken at the failure point of `FirstMinute` line `297` or of the export journey line `841`.

### 11.2 Two UI tests recorded as too slow for a lane session

| Test | Mac | Lane |
|---|---|---|
| KitchenScreen `testTheSummaryAndToolsUnderTheKitchen` | `169 s` | not finished after `1800 s` alone, and not after `1624 s` of a `3600 s` limit |
| RailState `testFloorPlanPlacementCommitsOrExplainsRejection` | `207 s` | not finished after `1800 s`, alone |

### 11.3 Verdict for crews

**Run on a lane** (Linux, no Mac, about `$0.11` per lane-hour):
- Builds of the app and its test targets.
- The unit suite: about `99%` of the Mac's ids have a result; `1879` of `1896`. Run one slow suite per session and give a heavy suite (photo, plan import, assistant) a session of its own; two simulators at a time are fine for unit tests.
- Most UI tests: against the same catalogue stand-in the Macs use, one test per session with nothing else on the lane. `11` of the `16` UI tests pass, including every test that reads or edits the kitchen. Expect `3x` to `17x` the Mac's time.
- Walks and screenshots of the running app.

**Still needs a Mac:**
- UI tests that touch the system: `ShareQuickLook` (the simulated `/tmp` is not writable) and the export-to-Files journey (the Files picker never appears).
- UI tests that take more than 30 minutes on a lane: KitchenScreen and floor-plan placement.
- The FirstMinute relaunch test (fails at line `297` on every lane run; the Mac's result for this commit is still missing).
- Pixel and renderer checks (`FinishFidelityTests`, `KitchenPaletteTests`, `FirstMinuteTests` image diff, `StudioShareExperienceTests`, the photo export) and any test with a tight time limit (`RustKernelStage2Tests`, `KitchenDoctorTests`, the `KitchenEngineTests` golden resolve), which fail on the CPU renderer for speed or colour reasons.
- OCR (`PlanImport*`): the app's own read gives up on a lane.
- `.rkassets` compiles (`scripts/mac-prep.sh`) and motion or feel judgements.

