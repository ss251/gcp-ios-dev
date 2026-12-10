# Troubleshooting & Linux Fixes

Every blocker hit while bringing up iOS builds, the iOS `27.2` Simulator, NVIDIA Vulkan acceleration, XCTest/XCUITest, and agentic MCP tooling on Ubuntu 24.04 GCP VMs—along with the exact verified fix.

---

## 1. `ulimit -n 65536`: `launchd_sim` Crashes on Boot (`SIGABRT`)

- **Symptom:** Booting an `x86Sim` simulator on a fresh Ubuntu 24.04 cloud VM fails in ~53–54 seconds with `simhost: launchd_sim killed by signal 6` and `dserver_rpc_explicit_checkin` errors (`exp1-c3d/logs/exp1/diagnose-boot.log`).
- **Cause:** Minimal GCE Ubuntu cloud images default the soft file-descriptor limit (`RLIMIT_NOFILE`) to `1024`, which `darlingserver` and `launchd_sim` exhaust while spawning simulator daemons.
- **Fix:** Raise the soft and hard descriptor limit to `65536` before running `x86sim` and persist it across SSH logins:
  ```sh
  ulimit -n 65536
  printf '* soft nofile 65536\n* hard nofile 65536\n' | sudo tee /etc/security/limits.d/99-x86sim.conf
  ```
  Both [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh), [scripts/build-and-test.sh](../scripts/build-and-test.sh), and [scripts/setup-agent-mcp.sh](../scripts/setup-agent-mcp.sh) enforce `ulimit -n 65536`.

---

## 2. `/bin/sh` Pointing to `bash` for Bubblewrap

- **Symptom:** `sweetpad setup --sdk` fails during its validation build inside bubblewrap when build scripts or shell invocations rely on Bash syntax.
- **Cause:** Ubuntu 24.04 symlinks `/bin/sh -> dash` by default.
- **Fix:** Point `/bin/sh` to `bash`:
  ```sh
  sudo ln -sf bash /bin/sh
  ```
  Both [scripts/setup-gpu-nvidia-vulkan.sh](../scripts/setup-gpu-nvidia-vulkan.sh) and [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) apply this automatically.

---

## 3. Missing `llvm-lipo` Symlink on Ubuntu 24.04

- **Symptom:** `x86sim test` fails when staging/thinning `XCTest` platform binaries because `llvm-lipo` is not found on `PATH`.
- **Cause:** Ubuntu 24.04's `apt install llvm` installs versioned `llvm-lipo-18` (or `/usr/lib/llvm-*/bin/llvm-lipo`) without creating an unversioned `llvm-lipo` symlink.
- **Fix:** Symlink the installed binary to `/usr/local/bin/llvm-lipo`:
  ```sh
  sudo ln -sfn "$(command -v llvm-lipo-18)" /usr/local/bin/llvm-lipo
  ```
  Both [scripts/setup-gpu-nvidia-vulkan.sh](../scripts/setup-gpu-nvidia-vulkan.sh) and [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) create this symlink.

---

## 4. `x86Sim v0.12.6` AppImage `AppRun` `open` Fallback Trap

- **Symptom:** Calling `~/.local/bin/x86sim.AppImage pool up ...` or `x86sim.AppImage test ...` fails with `x86sim open: no page or device "pool"` (or `"test"`).
- **Cause:** `x86sim.AppImage`'s `AppRun` script dispatches only `open|aot|mcp|dev|serve|x86sim|shell|install-desktop|uninstall-desktop|version` directly and routes every other first argument (`*)`) into `x86sim open "$@"`.
- **Fix:** Always invoke simulator CLI commands as `x86sim.AppImage x86sim <cmd>` via the wrapper installed by [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) at `~/.local/bin/x86sim`:
  ```sh
  #!/usr/bin/env bash
  exec "$HOME/.local/bin/x86sim.AppImage" x86sim "$@"
  ```

---

## 5. Zero-`.xip` CoreSimulator Setup via `XcodeSystemResources.pkg`

- **Symptom:** On `x86Sim v0.12.6`, `x86sim check` fails on missing CoreSimulator parts (`SimulatorHID`, `CoreSimulatorBridge`), and `x86sim dev setup sdk` asks for a `10+ GB` `Xcode.xip` (tracked in [#5](https://github.com/ss251/gcp-ios-dev/issues/5)).
- **Fix:** Copy `XcodeSystemResources.pkg` (`162 MB`) directly from macOS `Xcode.app/Contents/Resources/Packages/XcodeSystemResources.pkg` via [scripts/mac-prep.sh](../scripts/mac-prep.sh), then run:
  ```sh
  x86sim ctl xip applesim "$HOME/XcodeSystemResources.pkg"
  ```
  [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) executes this automatically before `x86sim check` / `aot build` whenever `APPLESIM_PKG` is present—zero Apple ID login and zero `Xcode.xip` download required. (Note: `x86sim xcresulttool` CLI still reports `state: missing` without `.xip`, whereas `x86sim test --result-bundle` writes valid `.xcresult` bundles plus native Linux `results.json` and `junit.xml`.)

---

## 6. `setup-apple-metal-bridge.sh` Failure on `x86Sim v0.12.6` (`runtime-fetch.py` Removed)

- **Symptom:** Running the Round 2 Metal bridge script against `x86Sim v0.12.6` crashed at `FileNotFoundError` because `v0.12.x` consolidated `cli/libexec/arm64/runtime-fetch.py` and `aaextract.py` into the Rust `x86sim` binary. Also, naive payload reads into RAM risk `MemoryError` on large `.aea` payloads.
- **Fix:** [scripts/setup-apple-metal-bridge.sh](../scripts/setup-apple-metal-bridge.sh) now:
  1. Checks cached `$DEST/bin/metal` **before** any network call or `x86sim shell` re-exec.
  2. Queries Apple's `gdmf.apple.com/v2/assets` endpoint directly using system CA certs (with automatic Apple Root CA fallback only on curl error `60`).
  3. Decrypts `.aea` using `x86sim`'s bundled `ipsw fw aea` and extracts nested `AA01` + `pbzx` streams in bounded `1 MiB` pure-Python slices + `7z`.

---

## 7. Darling `#filePath` Fixtures Resolving to `/home/...` and `InstallCoordination` `/home` Symlink Hazard

- **Symptom 1 (`#filePath` ENOENT):** Swift unit/snapshot tests reading files via `#filePath` (`#filePath` fixtures, `__Snapshots__/`, or source-scanning tests) fail inside Darling with file-not-found errors because Linux `swiftc` embeds `/home/<user>/...` while Darling exposes the Linux root filesystem under `/Volumes/SystemRoot/home/<user>/...`. (In Round 3, this caused `117` missing-path events across `116` failing tests in a partial 695-test run while pure-Swift/FFI suites passed 100%.)
- **Symptom 2 (`InstallCoordination` `IXErrorDomain, code=2`):** Symlinking top-level `<prefix>/home -> /Volumes/SystemRoot/home` inside an `x86Sim` Darling simulator prefix breaks `x86sim install` and `x86sim test` with `Failed to create IXPlaceholder` (`IXErrorDomain, code=2`). `/home` and `/home/<user>` **must remain real directories** inside Darling's overlay prefix so `InstallCoordination` keeps its prefix-local home state instead of writing through `/Volumes/SystemRoot` (or recursing into `~/.cache/x86sim`).
- **Fix (applied automatically with zero test edits):** [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) keeps `<prefix>/home` and `<prefix>/home/<user>` as real directories (and safely replaces any stale `/home -> /Volumes/SystemRoot/home` symlink from earlier runs) inside Darling's root (`/opt/x86sim/darling/libexec/darling`, `${APP_DIR}/darling/libexec/darling`) and all existing simulator prefixes (`~/.cache/x86sim/a64prefix*` and `a64testprefix*`, strictly skipping `*.workdir` overlay directories and non-directories). It then symlinks only non-hidden host workspace subdirectories under `$HOME` (`<prefix>/home/<user>/<subdir> -> /Volumes/SystemRoot/home/<user>/<subdir>`, skipping dotfiles such as `.cache`/`.local` and recursion-loop paths — or restricted via `DARLING_HOME_SUBDIRS="repos work ..."`), plus non-`/home` top-level Linux host roots (`/srv`, `/mnt`, `/media`, `/data`, `/opt`, `/workspaces`, `/projects`). Both `#filePath` fixture lookups and genuine Linux host paths in DWARF, LLVM coverage, `results.json`, and `.xcresult` remain intact without breaking `InstallCoordination` or editing test code.

---

## 8. GCE AppArmor `kernel.apparmor_restrict_unprivileged_userns = 1`

- **Symptom:** Rootless `userns` Darling mode fails on GCE Ubuntu 24.04 (`kernel 7.0.0`), and `bwrap` namespace isolation inside `x86sim tool xcodebuild` is blocked without privileges (tracked in [#5](https://github.com/ss251/gcp-ios-dev/issues/5)).
- **Cause:** GCE Ubuntu 24.04 ships with `kernel.apparmor_restrict_unprivileged_userns = 1` enabled and without `pkexec` / polkit GUI prompts.
- **Fix:** [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) stages Darling as the non-root user and installs the setuid root Darling helper directly via `sudo sh "${APP_DIR}/install-helper.sh" install "$HOME/.cache/x86sim/darling-stage" "$DARLING_ID"`.

---

## 9. `xtool` macOS GUI Hang (`Contents/MacOS/xtool` vs. `Resources/bin/xtool`)

- **Symptom:** Invoking `/Applications/xtool.app/Contents/MacOS/xtool sdk build ...` on macOS hangs waiting as a GUI application.
- **Fix:** Always invoke `/Applications/xtool.app/Contents/Resources/bin/xtool` with `XTL_CLI=1` exported (never `Contents/MacOS/xtool`). [scripts/mac-prep.sh](../scripts/mac-prep.sh) enforces this automatically and refuses `*/Contents/MacOS/xtool`.

---

## 10. `LM_ENABLE_LINK_GENERATION=NO` for iOS 26/27 App Intents Metadata

- **Symptom:** `sweetpad build` or `sweetpad test build` fails inside `appintentsmetadataprocessor` on newer iOS 26/27 App Intents APIs (e.g., `EntityStringQuery` or unsupported `supportedModes` combinations — note `SweetPad 0.1.36` now runs `appintentsmetadataprocessor` natively on Linux and catches real Xcode 27.3 App Intents bugs such as combining `supportedModes` with `OpenIntent`).
- **Fix:** Pass `LM_ENABLE_LINK_GENERATION=NO` after `--`:
  ```sh
  sweetpad test build --project MyApp.xcodeproj --scheme MyApp ... -- LM_ENABLE_LINK_GENERATION=NO
  ```
  [scripts/build-and-test.sh](../scripts/build-and-test.sh) passes this by default (`LM_ENABLE_LINK_GENERATION=NO`).

---

## 11. Agentic UI Inspection: SwiftUI Sheet AX & `tap --after none` + `snapshot --diff`

- **SwiftUI modal sheets / alert popups:** On some SwiftUI sheets and system alerts, `x86sim snapshot` reports `front: com.apple.springboard` with only status-bar elements visible. Run `x86sim snapshot --all --ocr` (`463–942 ms`) to recover every sheet label and button with clickable coordinates, and use `x86sim type "..." --keys` for reliable text entry.
- **`snapshot --diff` after `tap`:** Default `x86sim tap` waits for screen settle and advances the internal diff baseline automatically, so calling `x86sim snapshot --diff` right after `tap` prints `no change`. Pass `x86sim tap <target> --after none` when you want a subsequent `x86sim snapshot --diff` (`~29 ms`) to show the exact delta.

---

## 12. Secure Boot Off (`--no-shielded-secure-boot`) for NVIDIA Kernel Modules

- **Symptom:** After installing `nvidia-driver-570-open` (which resolves to `580-open` on Ubuntu 24.04) and rebooting a `g2-standard-8` VM, `nvidia-smi` fails and `vulkaninfo` falls back to `llvmpipe` because `nvidia.ko` is not loaded.
- **Cause:** GCP Shielded VM Secure Boot rejects unsigned DKMS kernel modules (`nvidia-dkms-580-open`) unless you interactively enroll a custom Machine Owner Key (MOK).
- **Fix:** Create GPU VMs with `--no-shielded-secure-boot` while keeping `--shielded-vtpm` and `--shielded-integrity-monitoring` enabled ([scripts/provision-gpu-vm.sh](../scripts/provision-gpu-vm.sh)).

---

## 13. Do NOT Pass `CODE_SIGNING_ALLOWED=NO` for Apps Using Keychain

- **Symptom:** An app launches and immediately dies with `SIGTRAP` and Keychain error `OSStatus -34018` (`errSecMissingEntitlement`).
- **Cause:** Passing `CODE_SIGNING_ALLOWED=NO` strips ad-hoc simulator entitlements, leaving binaries without an `application-identifier` entitlement.
- **Fix:** Omit `CODE_SIGNING_ALLOWED=NO` in `sweetpad build` / `sweetpad test build` so SweetPad ad-hoc signs simulator binaries with `application-identifier` ([scripts/build-and-test.sh](../scripts/build-and-test.sh)).

---

## 14. `.metal` Shader Compilation Without Interactive Apple Login

- **Symptom:** `sweetpad setup metal --non-interactive` exits `1` reporting `"There is no Apple session file. Run 'sweetpad auth login --apple-id EMAIL'"`.
- **Fix:** Run [scripts/setup-apple-metal-bridge.sh](../scripts/setup-apple-metal-bridge.sh), which downloads `MetalToolchain 27B47` from Apple's CDN, builds `libmetalshim.dylib` against `MacOSX.sdk`, and registers `~/.cache/sweetpad/metal/installation.json` (`0600`). Review Apple's Metal Developer Tools license independently before use.

---

## 15. RealityKit `.rkassets` & `ShaderGraphMaterial` (`ArgumentBufferTextures`)

- **`.rkassets` compile fails on Linux:** `realitytool` is Mac-only (tracked in [#4](https://github.com/ss251/gcp-ios-dev/issues/4)). Precompile `.rkassets` once on macOS via [scripts/mac-prep.sh](../scripts/mac-prep.sh) (`xcrun realitytool compile`, `~3.3 s`) into `.reality`, cache it in GCS, and include it as a SwiftPM `.copy(...)` resource.
- **`ShaderGraphMaterial` (`fsSurfacePbr` / `fsSurfaceShadow`) draws are skipped:** `metal2vulkan 0.2.0` (`0d011965f`) does not yet implement `ArgumentBufferTextures` (tracked in [#2](https://github.com/ss251/gcp-ios-dev/issues/2)) on CPU `llvmpipe` or NVIDIA L4. Use the Hybrid Mac Utility Offload architecture: keep compilation, unit tests, and 2D UI walks on the Linux Spot VM, and send only the VM-built `arm64` `.app` bundle to a Mac utility simulator for native Apple-Silicon PBR visual verification when needed.

---

## 16. Other Useful Fixes

- **Darling `/tmp` `POSIX EACCES` (`Code=513`):** Unlike macOS Simulator, Darling leaves simulator `private/tmp` `0755 root:root`. Tests writing directly to `/tmp/...` fail with permission denied; use `FileManager.default.temporaryDirectory` instead.
- **macOS `._*` AppleDouble files break install (`IXErrorDomain Code=2`):** When tarring a `.app` or SDK on macOS for Linux, always strip resource forks and extended attributes (`COPYFILE_DISABLE=1 tar --no-xattrs -czf ...`, handled automatically by [scripts/mac-prep.sh](../scripts/mac-prep.sh)).
- **Cloud NVMe/PD I/O throttle:** Set `export X86SIM_IO_MAX=0` before `x86sim` runs so desktop I/O throttling does not slow down cloud Persistent Disks ([scripts/build-and-test.sh](../scripts/build-and-test.sh), [scripts/setup-agent-mcp.sh](../scripts/setup-agent-mcp.sh)).
- **GPU quota on GCP (`GPUS_ALL_REGIONS`):** Fresh projects often have `GPUS_ALL_REGIONS` set to `0` even when regional `NVIDIA_L4_GPUS` shows `1`. Check `gcloud compute project-info describe --project="$PROJECT_ID"` and request `GPUS_ALL_REGIONS >= 1` in Cloud Console Quotas before running `provision-gpu-vm.sh`.
- **Cold-boot `wait home` returns before `SpringBoard` / `openurl` answers:** `x86sim wait home` checks framebuffer brightness (`framecheck.py`), which can pass while `SpringBoard` and `openurl` are still initializing on first boot. [scripts/build-and-test.sh](../scripts/build-and-test.sh) polls `x86sim --phone "$PHONE_NAME" check` until `SpringBoard answers` appears (with a single `aot sim restart` fallback if stalled).
