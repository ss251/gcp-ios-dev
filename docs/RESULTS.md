# Measured Lab Results (`linux-lab` & `linux-lab-2`)

This document records every measured number from two structured evaluation rounds running **Magic Cabinet** (a multi-target SwiftUI + RealityKit 3D + Metal + App Intents + XCUITest iOS app) on Google Cloud Spot Linux VMs versus an Apple Silicon Mac baseline.

> **Note on log citations:** Log paths in parentheses (such as `exp1-c3d/logs/sweetpad-build-run4.log` or `linux-lab/mac-smoke.log`) identify the files in the lab's Round 1 (`linux-lab`) and Round 2 (`linux-lab-2`) raw evidence archives. Local workstation prefixes and private identifiers are omitted, and Mac log filenames are normalized to `mac-*.log` for publication.

---

## 1. Test Environments & Versions

| Host / Profile | Hardware & OS | Toolchain / Simulator Stack | Evaluated Date |
|---|---|---|---|
| **Mac Baseline (Apple M2 Max)** | Apple M2 Max, 32 GiB RAM, macOS `25G342` | Xcode `27.3 Beta 2` (`27C5035i`), iOS `27.3` (`24C5049d`) simulator; Xcode `27.2` (`27B52`) used for SDK export | 2026-11-30 to 2026-12-01 |
| **Round 1 CPU VM (`e2-standard-8`)** | 8 vCPU Intel Xeon @ `2.20 GHz` (Broadwell, no AVX-512), 31 GiB RAM, `100 GB pd-balanced`, Ubuntu `24.04` (`7.0.0-1018-gcp`), Mesa `llvmpipe` (LLVM `20.1.2`) | `agent-sim` `v0.1.0` -> `main @ 9d07a1c`, `x86Sim 0.5.2` / `0.7.3` (pinned) / `0.8.0` (AOT regressed), Swift `6.4.3`, `xtool 2.0.0-beta.2`, iOS `24B8117` | 2026-11-30 / 2026-12-01 |
| **Round 2 Exp 1 CPU VM (`c3d-standard-8`)** | 8 vCPU AMD EPYC `9B14` (Genoa, AVX-512), 32 GiB RAM (`31 GB` reported), `120 GB pd-balanced`, Ubuntu `24.04.5 LTS` (`7.0.0-1018-gcp`), Mesa `llvmpipe` `25.2.8` (LLVM `20.1.2`) | `SweetPad CLI 0.1.32` (Swift `6.4.2`, Swift Build `6.4.0`), `x86Sim 0.8.1` (Darling `549fe9ecc427df37`, system mode), iOS `27.2 (24B8117)`, `MetalToolchain 27B47` bridge | 2026-12-01 |
| **Round 2 Exp 2 GPU VM (`g2-standard-8`)** | 8 vCPU Intel Xeon @ `2.20 GHz` (Cascade Lake), 32 GiB RAM, `1x NVIDIA L4` (`23,034 MiB` VRAM, PCI `10de:27b8`), `150 GB pd-balanced`, Ubuntu `24.04.5 LTS`, `nvidia-driver-580-open` (`580.178.04`, CUDA `13.0`), Vulkan `1.4.312` | `SweetPad CLI 0.1.32`, `x86Sim 0.8.1`, iOS `27.2 (24B8117)`, `MetalToolchain 27B47` bridge | 2026-12-01 |

---

## 2. One-Time Mac Prep & Toolchain Setup Timings

### Mac Prep (Apple M2 Max, Xcode `27.2` `27B52`)

| Operation | Measured Result | Lab Log |
|---|---|---|
| **Precompile `.rkassets` (`xcrun realitytool compile`)** | **`8 s`** lock hold (`rc=0`), compiled `.rkassets` -> `.reality` (`17,713 B`) | `mac-realitytool.log` |
| **Export Darwin SDK (`sweetpad sdk export`)** | **`1,006,011,377 B`** `.tar.gz` (`109,663` files, `3,833,976,236 B` unpacked, `4,102,276,234 B` free required, `swift 6.4.2`, `swiftBuild 6.4.0`, `buildMachineOSBuild 25G342`) | `mac-sdk-export.log` |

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

## 3. Build Timings (Multi-Target `.xcodeproj`, 37 Targets)

| Machine & Toolchain | Build Target & Configuration | Measured Result | Lab Log |
|---|---|---|---|
| **Mac Baseline (`Xcode 27.3`, `COMPILATION_CACHE_ENABLE_CACHING=NO`)** | Clean `arm64` simulator `build` (Magic Cabinet) | **`277.86 s`**, `BUILD SUCCEEDED` | `linux-lab/mac-app-build.log` |
| **Mac Baseline (`Xcode 27.3`, `COMPILATION_CACHE_ENABLE_CACHING=NO`)** | `build-for-testing` (external SSD DerivedData) | **`212 s`**, `TEST BUILD SUCCEEDED` | `linux-lab/mac-build-for-testing.log` |
| **Mac Baseline (`Xcode 27.3`, `COMPILATION_CACHE_ENABLE_CACHING=NO`)** | `build-for-testing` (internal APFS DerivedData) | **`112 s`**, `TEST BUILD SUCCEEDED` | `linux-lab/mac-build-for-testing-rerun.log` |
| **Round 1 `e2-standard-8` (`xtool 2.0.0-beta.2`, Swift `6.4.3`)** | Full `.xcodeproj` (`arm64-apple-ios` cold / `ios-simulator` warm) | **FAIL** (`526.00 s` cold / `19.54 s` warm): `actool` & `xcstringstool` missing | `linux-lab/test3-logs/xtool-build-ios.log`, `xtool-build-sim.log` |
| **Round 1 `e2-standard-8` (`xtool 2.0.0-beta.2`)** | Isolated pure-Swift render package + `ProbeApp` (`@Observable` + SwiftUI) | Render package Swift compiled **`28.80 s`**; `ProbeApp.app` (`7.4 MB`) linked **`8.32 s`** warm | `linux-lab/test3-logs/xtool-build-render.log`, `xtool-probe-macro-render-2-timing.log` |
| **Round 2 `c3d-standard-8` (`SweetPad 0.1.32`) Run 1** | Cold clean `.xcodeproj` to Metal gate (`sweetpad setup metal` failed without Apple ID) | **FAIL (`rc=3`)**: `300.01 s` app / `155.49 s` test | `exp1-c3d/logs/sweetpad-build-run1.log` |
| **Round 2 `c3d-standard-8` (`SweetPad 0.1.32`) Runs 2–3** | App build hitting iOS 26+ `AppIntents` metadata gaps (`supportedModes`, `EntityStringQuery`) | **FAIL**: `151.69 s` / `162.46 s` | `exp1-c3d/logs/sweetpad-app-build-run2.json`, `exp1-c3d/logs/sweetpad-app-build-run3.json` |
| **Round 2 `c3d-standard-8` (`SweetPad 0.1.32`) Run 4 (`LM_ENABLE_LINK_GENERATION=NO`)** | Incremental app + unit/UI test runner (`MagicCabinet.app` + unit tests + UI-test runner) | **PASS (`ok: true`)**: **`51.29 s`** (`durationMs: 48169`, `0` err, `20` warn) app; **`57.46 s`** (`durationMs: 55601`, `0` err, `233` warn) tests; **`17.54 s`** (`durationMs: 17535`) ad-hoc re-sign | `exp1-c3d/logs/sweetpad-build-run4.log`, `sweetpad-app-build-run4.json`, `sweetpad-test-build-run4.json`, `sweetpad-test-build-signed.json` |
| **Round 2 `g2-standard-8` (`SweetPad 0.1.32`, `LM_ENABLE_LINK_GENERATION=NO`)** | Clean cold `sweetpad test build` (all 37 targets + UI-test runner) | **PASS (`ok: true`)**: **`790.54 s`** wall (`durationMs: 510782` = `8 m 31 s` internal build, `0` err, `257` warn) | `exp2-g2/logs/exp2/sweetpad-setup-build-retry.log`, `exp2-g2/logs/exp2/sweetpad-test-build.json` |
| **Round 2 `g2-standard-8` (`SweetPad 0.1.32`) Pass B** | Incremental `sweetpad test build` after scratch `SimpleMaterial` change | **PASS (`ok: true`)**: **`33.78 s`** (`durationMs: 29362`, `0` err, `3` warn) | `exp2-g2/logs/exp2/simple/patch-and-build.log` |

---

## 4. Simulator Boot, Install, Launch & 3D Rendering Diagnostics

| Operation / Diagnostic | Mac Baseline | Round 1 `e2` (`x86Sim 0.5.2` / `0.7.3`) | Round 2 `c3d` (`x86Sim 0.8.1`, `llvmpipe`) | Round 2 `g2` (`x86Sim 0.8.1`, NVIDIA L4) | Lab Log |
|---|---|---|---|---|---|
| **Boot** | `38.80 s` | `410 s` cold (`0.5.2`); `51.46 s` warm (`0.7.3`) | Aborted at `53.38–54.10 s` (`ulimit -n 1024`); **`112.29 s`** cleanly with `ulimit -n 65536` | Booted cleanly (`EXP2_DEFAULT_BOOT_ALREADY_RUNNING=1`) | `exp1-c3d/logs/exp1/diagnose-boot.log`, `boot-install-launch.log`, `exp2-g2/logs/exp2/default/walk.log` |
| **Install `.app`** | `130.17 s` (`300 MB` unpacked) | `144.04 s` (`0.5.2`) / `117.89 s` (`0.7.3`) | `121.62 s` (unsigned, `2` AOT chunks failed) / **`69.57 s`** (ad-hoc signed, `201 MB` tier) | **`112.23 s`** (`1741 MB` AOT) | `boot-install-launch.log`, `walk-step1.log`, `default/walk.log` |
| **App Launch** | Immediate | `3.07 s` launch / `3.52 s` snapshot (`0.7.3`) | `99.75 s` unsigned `SIGTRAP` (`OSStatus -34018`); **`69.67 s`** launch (signed) -> `18.86 s` `Scenes` (`715 ms` snap) | Clean launch | `boot-install-launch.log`, `walk-step1.log`, `walk-step2.log` |
| **Studio 3D (Default `ShaderGraphMaterial`)** | **`0.69 s`**; full 3D scene | Blank grey 3D canvas; `cb 0xd0e` stalled `273.9 s`, `cb 0xf5b` `>7 min` (`6.16 GB` RSS) | `44.70–64.70 s` settle + **`4` `mtlvk hang` stalls** up to `68.5 s` (`cb 0x12aa`, `cb 0x25d8/d9/da`); **blank grey 3D canvas**, `4` failed `ArgumentBufferTextures` pipelines (`13c1`, `140b`, `1436`, `145a`) | **`0` `mtlvk hang` stalls**, `74.80 s` studio walk, `1070 MiB` VRAM, **still blank grey 3D canvas**, exact same `4` `ArgumentBufferTextures` failures (`5b26`, `5b47`, `5ba3`, `5c01`) | `walk-step3.log`, `walk-step4.log`, `studio3-mtlvk-delta.log`, `default/walk.log` |
| **Studio 3D (Scratch `SimpleMaterial`)** | N/A | N/A | Not tested on CPU | **`0` failed shaders (`FAILED_COUNT=0`, `FAILED_COUNT_AFTER=0`), `0` hangs, `41%` L4 util (`1,186 MiB` `mtlvk` / `1,210 MiB` total VRAM); full lit 3D scene rendered** | `exp2-g2/logs/exp2/simple/final-shots.log` |

### Exact `metal2vulkan` Shader Refusal Sites (Identical on CPU `llvmpipe` and `NVIDIA L4`)

Captured with `X86SIM_VKMTL_DUMP=1 MTLVK_LOG=1` (`exp1-c3d/logs/exp1/walk-step4.log`, `exp2-g2/logs/exp2/default/walk.log`):

1. `realitykit::vsGeometryModifier` + `realitykit::fsSurfaceShadow` (`30,021 B` vert / `44,807 B` frag) — `unsupported: ArgumentBufferTextures; needs NotImplemented at function realitykit::fsSurfaceShadow, block 27, instruction 264` (`13c1` CPU / `5b26` GPU).
2. `realitykit::vsGeometryModifier` + `realitykit::fsSurfaceShadow` (`24,677 B` vert / `37,015 B` frag) — `unsupported: ArgumentBufferTextures; needs NotImplemented at function realitykit::fsSurfaceShadow, block 3, instruction 5` (`140b` CPU / `5b47` GPU).
3. `realitykit::vsGeometryModifier` + `realitykit::fsSurfacePbr` (`24,741 B` vert / `62,468 B` frag) — `unsupported: ArgumentBufferTextures; needs NotImplemented at function realitykit::fsSurfacePbr, block 3, instruction 137` (`1436` CPU / `5ba3` GPU).
4. `realitykit::vsGeometryModifier` + `realitykit::fsSurfacePbr` (`24,741 B` vert / `99,972 B` frag) — `unsupported: ArgumentBufferTextures; needs NotImplemented at function realitykit::fsSurfacePbr, block 3, instruction 194` (`145a` CPU / `5c01` GPU).

---

## 5. Full 13-Test UI Smoke Matrix

Measured against the Mac baseline (`linux-lab/mac-smoke.log`, `linux-lab/mac-smoke-results.json`), Round 2 Exp 1 CPU (`exp1-c3d/logs/exp1/uitests/results.json` + `uitests-part2/results.json`), Round 2 Exp 2 GPU Pass A (`exp2-g2/logs/exp2/uitests-default/results.json` + `uitests-default-part2/results.json`), and Round 2 Exp 2 GPU Pass B (`exp2-g2/logs/exp2/uitests-simple/results.json` + `runner.log`):

| # | Smoke Test Case | Mac Baseline (`Xcode 27.3`, iOS `27.3`) | Round 2 Exp 1 CPU (`c3d`, `llvmpipe`) | Round 2 Exp 2 GPU Pass A (`g2`, PBR Default) | Round 2 Exp 2 GPU Pass B (`g2`, `SimpleMaterial`) | Root Cause of Linux Failure / Difference |
|---|---|---|---|---|---|---|
| 1 | Cabinet edits & undo restore | **Pass** `88.022 s` | **Fail** `55.328 s` (`0.63x`) | **Fail** `60.615 s` (`0.69x`) | **Fail** `63.183 s` (`0.72x`) | Test line 78 asserts `"12 cabinets"` seeded snapshot; live catalog API returned **14 cabinets**. |
| 2 | First tap on 3D cabinet offers edits | **Pass** `27.972 s` | **Fail** `77.981 s` (`2.79x`) | **Fail** `78.058 s` (`2.79x`) | **Fail** `74.307 s` (`2.66x`) | XCTest tapped cabinet element immediately when count badge appeared, before async 3D `SimpleMaterial` scene finished presenting. |
| 3 | Guest estimate breakdown (no price) | **Pass** `68.806 s` | **Pass** `475.593 s` (`6.91x`) | **Pass** `355.510 s` (`5.17x`) | **Pass** `269.535 s` (**`3.92x`**) | True parity. |
| 4 | Signed-in estimate total | **Pass** `85.014 s` | **Pass** `697.009 s` (`8.20x`) | **Pass** `482.940 s` (`5.68x`) | **Pass** `357.775 s` (**`4.21x`**) | True parity. |
| 5 | Share picture keeps actions readable | **Pass** `65.649 s` | **Fail** `95.233 s` (`1.45x`) | **Fail** `90.991 s` (`1.39x`) | **Fail** `89.762 s` (`1.37x`) | Offscreen RealityKit reveal capture stayed on `"Still drawing your kitchen"` / `"Try again"` instead of exposing `"Share kitchen photo"`. |
| 6 | First-minute onboarding relaunch flow | **Fail** `25.965 s` (`line 203`) | **Fail** `30.648 s` (`1.18x`) | **Fail** `32.501 s` (`1.25x`) | **Fail** `32.776 s` (`1.26x`) | Baseline match: fails identically at line 203 on both Mac and Linux. |
| 7 | Multi-project persistence across opens | **Pass** `25.700 s` | **Pass** `102.899 s` (`4.00x`) | **Pass** `127.699 s` (`4.97x`) | **Pass** `121.605 s` (`4.73x`) | True parity. |
| 8 | Summary and tools sheet navigation | **Pass** `169.415 s` | **Fail** `1586.877 s` (`9.37x`) | **Pass** `1559.256 s` (`9.20x`) | **Pass** `929.507 s` (**`5.49x`**) | Unblocked by L4 GPU (`Pass A`) and sped up `40%` by `SimpleMaterial` (`Pass B`); CPU stalled before room measurements element. |
| 9 | 3D hit-test visible band occlusion gate | **Pass** `13.915 s` | **Pass** `50.135 s` (`3.60x`) | **Pass** `51.902 s` (`3.73x`) | **Pass** `51.988 s` (`3.74x`) | True parity. |
| 10 | Floor-plan placement commit / rejection | **Pass** `206.664 s` | **Fail** `743.407 s` (`p2`; `p1` timed out `3600s`) | **Pass** `1023.105 s` (`p2`; `p1` timed out `3600s`) | **Pass** `778.047 s` (**`3.76x`**, single run) | Unblocked by L4 GPU; `SimpleMaterial` trimmed `245 s` so all 13 tests finished in one run below `3600 s`. |
| 11 | Export to Files journey | **Fail** `59.485 s` (`line 664`) | **Fail** `63.293 s` (`line 656`) | **Fail** `64.106 s` (`line 656`) | **Fail** `63.318 s` (`line 656`) | Linux failed earlier at `line 656: RealityKit reveal image was not ready`; Mac failed at PDF `Save` picker (`line 664`). |
| 12 | Room resize gesture isolation | **Pass** `24.292 s` | **Pass** `80.294 s` (`3.31x`) | **Pass** `71.239 s` (`2.93x`) | **Pass** `69.580 s` (**`2.86x`**) | True parity (fastest ratio to Mac). |
| 13 | USDZ share & Quick Look sheet | **Pass** `49.343 s` | **Fail** `3.160 s` (`0.06x`) | **Fail** `0.430 s` (`0.01x`) | **Fail** `0.375 s` (`0.01x`) | Test hardcoded `/tmp/...`; Darling `private/tmp` is `0755 root:root` -> `NSCocoaErrorDomain Code=513` (`POSIX EACCES`). |
| **Total** | **13-Test Suite** | **11 Pass, 2 Fail**<br>`910.243 s` (`15 m 10 s`) | **5 Pass, 8 Fail**<br>`4,061.857 s` sum (`4,692.57 s` wall) | **7 Pass, 6 Fail**<br>`3,998.352 s` sum (`5,065.69 s` wall) | **7 Pass, 6 Fail**<br>**`2,901.758 s`** sum (**`3,069.59 s` wall**, single run) | **Passing-test ratio range (`g2` Pass B vs Mac):** **`2.86x–5.49x`** (`3.13x` aggregate passing-test sum). |

*(Note on Round 1 `x86Sim 0.7.3` UI tests, `linux-lab/test2-logs/*.log`: Round 1 ran `11` of `13` tests under an upstream `0.7.3` bug that executed every `--only-testing` test twice and masked pass-1 failures in JUnit output, scoring `4` pass, `1` mixed, `6` fail, `2` not run at `4.8x–11.3x` slower per pass. Upgrading to `x86Sim 0.8.1` in Round 2 eliminated double execution and produced valid `.xcresult` bundles.)*

---

## 6. Spot Lab Costs (`us-west4`, 2026-12-01 Estimates)

Combined from exact GCP VM audit lifetimes (`instances.insert` to `instances.delete`) and published `us-west4` Spot reference rates checked **2026-12-01** (`c3d-standard-8` `~$0.082–$0.0861/hr` Spot / `~$0.4091/hr` on-demand; `g2-standard-8` `~$0.5755/hr` Spot / `~$0.9614/hr` on-demand; `e2-standard-8` `$0.0416/hr` Spot / `$0.3019/hr` on-demand; `pd-balanced` `~$0.11/GB-month`):

| Lab Session | Machine & Disk | Active Lifetime | Est. Session Total (Compute + Prorated Disk + IAP) | Monthly Estimate (`8 hours a day`, `240 hours a month`, boot disk included) |
|---|---|---|---|---|
| **Round 1 (`e2-standard-8`)** | `100 GB pd-balanced`, `us-west4-a` | `4.40 hr` (`0.443 hr` + `3.956 hr`) | **`~$0.35–$0.45`** | **`~$21.60–$22.20/mo`** *(at `8 hours a day`, `240 hours a month`, `100 GB` boot disk included)* |
| **Round 2 Exp 1 (`c3d-standard-8`)** | `120 GB pd-balanced`, `us-west4-b` | **`3.083 hr`** (`02:23:58Z`–`05:28:56Z`) | **`~$0.35`** | **`~$33.84/mo`** *(at `8 hours a day`, `240 hours a month`, `120 GB` boot disk included)* |
| **Round 2 Exp 2 (`g2-standard-8` + L4)** | `150 GB pd-balanced`, `us-west4-a` | **`3.552 hr`** (`04:06:05Z`–`07:39:13Z`) | **`~$2.15–$2.30`** | **`~$154.62/mo`** *(at `8 hours a day`, `240 hours a month`, `150 GB` boot disk included)* |
