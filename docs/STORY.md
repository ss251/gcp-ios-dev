# How We Got iOS App Development Running on a Linux Cloud VM

We wanted to see if a developer—and coding agents—could build, boot, drive, and UI-test a real iOS app (SwiftUI, RealityKit 3D, Metal shaders, App Intents, Rust FFI, and XCUITest) on cheap Linux Spot VMs in Google Cloud instead of buying or renting Mac hardware for every parallel branch.

Here is the honest story of how Round 1 failed, what Round 2 proved on CPU and NVIDIA L4 GPU Spot VMs, and how Round 3 (`2026-12-10`) upgraded the stack to `SweetPad CLI 0.1.36` + `x86Sim v0.12.6` + zero-`.xip` Mac prep + a full 125-tool / 80-scoped-tool MCP and simulator-pool workflow.

---

## Round 1: The Reality Check on `e2-standard-8`

On **2026-11-30**, we spun up a hardened GCP Spot VM (`e2-standard-8`: 8 Broadwell vCPUs from 2016, no AVX-512, 31 GiB RAM, `100 GB pd-balanced`, ~$0.0416/hr Spot) with IAP-only SSH, zero public ingress, and an idle auto-shutdown timer.

We tested the tools we knew about at the time: `agent-sim` (wrapping `x86Sim 0.7.3`) and `xtool 2.0.0-beta.2`.

Things broke fast—and taught us a lot:

1. **The build stopped before compiling Swift.** `xtool 2.0.0-beta.2` resolved all 37 targets of the benchmarked production `.xcodeproj` (including SwiftUI, `@Observable` macros, auth/payments SDKs, and binary XCFrameworks), then halted because `xtool` did not ship `actool`, `xcstringstool`, `.metal`, or `.rkassets` support on Linux. Only an isolated pure-Swift sub-package built into a `7.4 MB` `.app` in `8.32 s`.
2. **2D screens booted, 3D froze.** `x86Sim 0.7.3` booted an unmodified iOS `27.2` Simulator and drew crisp 2D SwiftUI screens. When we opened the 3D scene, RealityKit's `ShaderGraphMaterial` shaders failed `metal2vulkan` with `ArgumentBufferTextures; needs NotImplemented`, and remaining render passes ran on CPU `llvmpipe`—stalling the main thread for **274 seconds to over 7 minutes per frame** at `6.16 GB` RSS.
3. **UI tests ran twice and took 4.8x–11.3x longer.** Every `--only-testing` test ran **twice** under `x86Sim 0.7.3`, JUnit masked pass-1 failures when pass 2 succeeded, hardcoded `/tmp/...` paths hit `EACCES` inside Darling (`0755 root:root`), and UI tests crawled.

Round 1's verdict was clear: **not viable yet** on that stack. Total cloud bill for 4.40 hours of experiments: roughly **$0.35–$0.45**.

---

## The Deep Research Breakthrough

Before giving up, we dug into primary sources—and realized the open-source Linux-for-Apple ecosystem had shipped huge upgrades within days of our first test:

1. **We missed `SweetPad CLI 0.1.32` (released 2026-11-30).** While `xtool` lacked `actool` and `xcstringstool`, SweetPad already shipped native Rust `actool` (`224/224` Xcode 27 fixture parity), native Rust `xcstringstool`, `ibtool`, `momc`, `mapc`, App Intents metadata, build-tool plugins, and UI-test runner bundles (`<Target>-Runner.app`).
2. **`x86Sim 0.8.1` (released 2026-11-30) fixed the test runner.** It removed `0.7.3`'s `--only-testing` double-execution bug, stopped masking pass-1 failures, generated real Xcode-readable `.xcresult` bundles, added AVX-512 JIT codegen, and supported discrete NVIDIA GPUs via Vulkan.
3. **Why RealityKit 3D stayed invisible—and how to separate hardware vs. software limits.** Inspecting `steelbrain/metal2vulkan`'s `REFUSALS.md` showed two separate problems: CPU `llvmpipe` caused the multi-minute frame hangs, while `ArgumentBufferTextures; needs NotImplemented` inside `metal2vulkan` caused `ShaderGraphMaterial` (`fsSurfacePbr`) draws to be skipped on **every** GPU. Meanwhile, `x86Sim`'s own test suite showed `SimpleMaterial` and `UnlitMaterial` rendering cleanly.
4. **The remaining Mac-only piece (`.rkassets`) could be precompiled once.** Reality Composer Pro's `realitytool` has no Linux replacement, so precompiling `.rkassets` once on macOS into `.reality` could unblock the entire `.xcodeproj` build on Linux.
5. **Google AI Pro / Ultra perks:** Depending on plan tier, **Google AI Ultra** includes `1,000` or `2,000` Colab compute units (CCUs) per month ([Google One Help](https://support.google.com/googleone/answer/16286513); checked 2026-12-01), while Google Developer Program premium GenAI and Cloud credits add **`$10/user/month`** on Google AI Pro, **`$40/user/month`** on Google AI Ultra 20TB, and **`$100/user/month`** on Google AI Ultra 30TB ([Google Developer Program plans & pricing](https://developers.google.com/program/plans-and-pricing); checked 2026-12-01)—covering a `c3d-standard-8` CPU Spot VM (`~$34–$37/mo` at `8 hours a day`, `240 hours a month`, boot disk included) or burst L4 Spot (`g2-standard-8`) sessions while making Colab L4 an intriguing (still untested) interactive option.

---

## Round 2: Proving CPU (`c3d-standard-8`) and L4 GPU (`g2-standard-8`)

On **2026-12-01**, we tested the upgraded stack (`SweetPad 0.1.32` + `x86Sim 0.8.1`) across two fresh GCP Spot VMs:

### Experiment 1: AMD EPYC Genoa CPU Spot (`c3d-standard-8`, ~$0.086/hr)

- **Hit & fixed three Ubuntu 24.04 gotchas:**
  1. `sweetpad setup` bubblewrap failed until `sudo ln -sf bash /bin/sh`.
  2. `launchd_sim` aborted at boot (`signal 6`) until we raised `ulimit -n 65536`.
  3. `x86sim test` needed `/usr/local/bin/llvm-lipo -> /usr/bin/llvm-lipo-18`.
- **Built an Apple-ID-free Metal bridge:** `sweetpad setup metal` wanted an interactive Apple login, so we fetched Apple's public `MetalToolchain 27B47` asset, built a 17-line `libmetalshim.dylib` against the exported `MacOSX.sdk`, and bridged `metal` / `air-lld` into Darling—compiling Metal shaders in `3.97 s`.
- **Bypassed iOS 26/27 App Intents metadata gaps:** Passing `LM_ENABLE_LINK_GENERATION=NO` (plus keeping SweetPad's ad-hoc simulator signing so Keychain didn't `SIGTRAP` with `OSStatus -34018`) compiled **100% unmodified Swift source**—the full app, unit tests, and UI-test runner—in **`51.29 s`** app / **`57.46 s`** tests.
- **UI tests ran once and wrote real `.xcresult` bundles:** `xcrun xcresulttool get test-results summary` parsed them cleanly on macOS. Score on CPU: `5/13` pass (`4,061.86 s` test time), with `llvmpipe` stalls up to `68.5 s` and invisible PBR geometry.

### Experiment 2: NVIDIA L4 GPU Spot (`g2-standard-8`, ~$0.576/hr)

- **Secure Boot note:** Booting with `--no-shielded-secure-boot` let Ubuntu's open DKMS `nvidia-driver-580-open` (`580.178.04`, Vulkan `1.4.312`) load headless on the first reboot.
- **Pass A (Default `ShaderGraphMaterial` on L4):** All `mtlvk hang` stalls vanished (`0` hangs vs `4` on CPU), unblocking two heavy UI tests (`7/13` pass). Yet the exact same 4 `ArgumentBufferTextures` failures popped up—proving cleanly that PBR refusal lives in `metal2vulkan`'s AIR→SPIR-V translator, not the GPU driver.
- **Pass B (Diagnostic `SimpleMaterial` comparison on L4):** Switching 3D asset geometries in the VM scratch checkout to `SimpleMaterial` dropped failed shader pipelines from `4` to **`0` (`FAILED_COUNT_AFTER=0`)**, kept L4 utilization at `41%` (`1,186 MiB` VRAM), rendered lit 3D scenes, and cut the entire 13-test UI suite into **one 48-minute run** (`2,901.76 s` test time, **`2.86x–5.49x` slower than M2 Max** on passing tests, `7/13` pass vs `11/13` on Mac).

Total cloud spend for **all of Round 2** (3.08 hr CPU + 3.55 hr L4 GPU): **~$2.50–$2.65**, and both VMs were cleanly deleted afterward.

---

## Round 3 (2026-12-10): Zero-`.xip`, `SweetPad 0.1.36`, `x86Sim v0.12.6`, & Full Agentic Workflow

On **2026-12-10**, we ran a three-track evaluation on a fresh `c3d-standard-8` Spot VM (`150 GB pd-balanced`) comparing standalone `xtool 2.0.0-beta.2` (`pre/2.x` `f5c7f053`), `SweetPad CLI 0.1.36`, and `x86Sim v0.12.6` (`metal2vulkan 0.2.0` `0d011965f`):

1. **Zero-`.xip`, zero-Apple-ID Mac prep:** `x86sim ctl xip applesim XcodeSystemResources.pkg` (`162 MB` copied from `Xcode.app`) gave `x86Sim v0.12.6` full `CoreSimulator 1215.2` (`192` files) without touching a `10+ GB` `Xcode.xip` or Apple ID. `xtool sdk build` (`23.21 s` / `824 MiB`) and `sweetpad sdk export` (`69.99 s` / `972 MiB`) packed everything else cleanly via [scripts/mac-prep.sh](../scripts/mac-prep.sh).
2. **Track A (`xtool 2.0.0-beta.2`) vs. Track B (`SweetPad 0.1.36` / `x86sim tool xcodebuild`):** Standalone `xtool` built SwiftPM (`8.30 s` cold / `1.95 s` warm) and asset-less `.xcodeproj` apps (`9.15 s` cold / `2.14 s` warm) cleanly, but still halted in SwiftBuild planning on `.xcassets` / `.xcstrings` apps ([#3](https://github.com/ss251/gcp-ios-dev/issues/3)). Meanwhile, `SweetPad 0.1.36` compiled the entire 37-target production app + unit/UI tests in **`92.15 s`** (`14.02 s` no-op warm rebuild, `0` errors), and its native Linux `appintentsmetadataprocessor` even caught a genuine Xcode 27.3 `OpenIntent` + `supportedModes` bug!
3. **Fixing `v0.12.6` breakages in `gcp-ios-dev`:** `x86Sim v0.12.6` removed `cli/libexec/arm64/runtime-fetch.py` & `aaextract.py` (breaking our Metal bridge script), routes direct AppImage calls to `open` without an explicit `x86sim` wrapper, and runs compiled Linux tests with `#filePath` pointing to `/home/...` instead of Darling's `/Volumes/SystemRoot/home/...` (causing `117` fixture/snapshot errors in our partial 695-test sweep while pure-Swift / FFI suites passed `100%`). All three are now fixed cleanly in [scripts/](../scripts/)—keeping `/home` and `/home/<user>` as real directories for iOS `InstallCoordination` (`IXPlaceholder`) while symlinking host workspace subdirectories (`/home/<user>/<subdir> -> /Volumes/SystemRoot/home/<user>/<subdir>`) and non-`/home` host roots inside Darling so fixtures resolve while preserving genuine Linux paths in DWARF, coverage, `results.json`, and `.xcresult`.
4. **Full agentic loop verified (`~$0.18` total cloud spend for `1.608 hr`):** Edit -> incremental rebuild (`3.93–4.08 s`) -> install (`13.07 s`) -> `snapshot --compact` -> `tap --after none` -> `snapshot --diff` (`29 ms`) -> `ax-audit` (`690 ms`) -> `--marks` screenshots worked seamlessly alongside **125 stdio MCP tools** (`x86sim mcp`), **80 scoped device-only HTTP MCP tools** (`x86sim serve`), and **`1.2 s` simulator pool clones** (`x86sim pool`, `~3.3–4.1 GiB`/phone -> 4–6 concurrent phones on one `c3d-standard-8` VM).

---

## Where It Lands Today (Hybrid Mac Utility Offload)

You do **not** get full 3D Parity yet (`metal2vulkan 0.2.0` still tracks `ArgumentBufferTextures` in [#2](https://github.com/ss251/gcp-ios-dev/issues/2)), and UI tests run `2.9x–5.5x` slower than Apple Silicon. Instead of treating Linux VMs as an all-or-nothing Mac replacement—or hacking app materials with bandaid overrides—the clean architecture is **Hybrid Mac Utility Offload**:

- **GCP Spot Linux VMs** run 100% of heavy builds, unit test suites, 2D SwiftUI UI flows, accessibility audits, and multi-agent simulator pools (`~$0.086/hr` Spot CPU, `$0/hr` compute when stopped).
- **A lightweight Mac utility helper** handles only the two missing Mac-only primitives—content-addressed `realitytool` `.rkassets` compilation (`~3.3 s`) and optional native Apple-Silicon simulator PBR render checks of **VM-built `arm64` `.app` bundles**—with **zero Xcode compilation on the Mac**.
