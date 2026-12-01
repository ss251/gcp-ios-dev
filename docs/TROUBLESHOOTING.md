# Troubleshooting & Linux Fixes

Every blocker hit while bringing up iOS builds, the iOS `27.2` Simulator, NVIDIA Vulkan acceleration, and XCTest/XCUITest on Ubuntu 24.04 GCP VMs—along with the exact verified fix.

---

## 1. `ulimit -n 65536`: `launchd_sim` Crashes on Boot (`SIGABRT`)

- **Symptom:** Booting an `x86Sim 0.8.1` simulator on a fresh Ubuntu 24.04 cloud VM fails in ~53–54 seconds with `simhost: launchd_sim killed by signal 6` and `dserver_rpc_explicit_checkin` errors (`exp1-c3d/logs/exp1/diagnose-boot.log`).
- **Cause:** Minimal GCE Ubuntu cloud images default the soft file-descriptor limit (`RLIMIT_NOFILE`) to `1024`, which `darlingserver` and `launchd_sim` exhaust while spawning simulator daemons.
- **Fix:** Raise the soft and hard descriptor limit to `65536` before running `x86sim` and persist it across SSH logins:
  ```sh
  ulimit -n 65536
  printf '* soft nofile 65536\n* hard nofile 65536\n' | sudo tee /etc/security/limits.d/99-x86sim.conf
  ```
  Both [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) and [scripts/build-and-test.sh](../scripts/build-and-test.sh) enforce `ulimit -n 65536`.

---

## 2. `/bin/sh` Pointing to `bash` for Bubblewrap

- **Symptom:** `sweetpad setup --sdk` fails during its validation build inside bubblewrap when build scripts or shell invocations rely on Bash syntax.
- **Cause:** Ubuntu 24.04 symlinks `/bin/sh -> dash` by default.
- **Fix:** Point `/bin/sh` to `bash`:
  ```sh
  sudo ln -sf bash /bin/sh
  ```
  Both [scripts/setup-gpu-nvidia-vulkan.sh](../scripts/setup-gpu-nvidia-vulkan.sh) and [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) apply this automatically. (SweetPad's container documentation also recommends `ln -sf bash /bin/sh`.)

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

## 4. `LM_ENABLE_LINK_GENERATION=NO` for iOS 26/27 App Intents Metadata

- **Symptom:** `sweetpad build` or `sweetpad test build` fails inside `appintentsmetadataprocessor` on newer iOS 26/27 App Intents APIs:
  - `explicit supportedModes metadata is not supported yet`
  - `App Intents string/property queries need additional metadata support` (`EntityStringQuery`)
- **Cause:** `SweetPad CLI 0.1.32`'s App Intents metadata processor supports core intents, enums, entities, and shortcuts, but rejects these newer iOS 26/27 schemas.
- **Fix:** Pass `LM_ENABLE_LINK_GENERATION=NO` as an `xcodebuild` setting after `--`:
  ```sh
  sweetpad test build --project MyApp.xcodeproj --scheme MyApp ... -- LM_ENABLE_LINK_GENERATION=NO
  ```
  This compiles the unmodified Swift source cleanly without registering App Shortcuts metadata on Linux ([scripts/build-and-test.sh](../scripts/build-and-test.sh)).

---

## 5. Secure Boot Off (`--no-shielded-secure-boot`) for NVIDIA Kernel Modules

- **Symptom:** After installing `nvidia-driver-570-open` (which resolves to `580-open` on Ubuntu 24.04) and rebooting a `g2-standard-8` VM, `nvidia-smi` fails and `vulkaninfo` falls back to `llvmpipe` because `nvidia.ko` is not loaded.
- **Cause:** GCP Shielded VM Secure Boot rejects unsigned DKMS kernel modules (`nvidia-dkms-580-open`) unless you interactively enroll a custom Machine Owner Key (MOK).
- **Fix:** Create GPU VMs with `--no-shielded-secure-boot` while keeping `--shielded-vtpm` and `--shielded-integrity-monitoring` enabled ([scripts/provision-gpu-vm.sh](../scripts/provision-gpu-vm.sh)).

---

## 6. Do NOT Pass `CODE_SIGNING_ALLOWED=NO` for Apps Using Keychain

- **Symptom:** An app launches and immediately dies with `SIGTRAP` and Keychain error `OSStatus -34018` (`errSecMissingEntitlement`).
- **Cause:** Passing `CODE_SIGNING_ALLOWED=NO` strips ad-hoc simulator entitlements, leaving binaries without an `application-identifier` entitlement.
- **Fix:** Omit `CODE_SIGNING_ALLOWED=NO` in `sweetpad build` / `sweetpad test build` so SweetPad ad-hoc signs simulator binaries with `application-identifier` ([scripts/build-and-test.sh](../scripts/build-and-test.sh)).

---

## 7. `.metal` Shader Compilation Without Interactive Apple Login

- **Symptom:** `sweetpad setup metal --non-interactive` exits `1` reporting `"There is no Apple session file. Run 'sweetpad auth login --apple-id EMAIL'"`.
- **Fix:** If your project compiles `.metal` shaders, run the optional [scripts/setup-apple-metal-bridge.sh](../scripts/setup-apple-metal-bridge.sh), which fetches Apple's public `MetalToolchain 27B47` asset from Apple's CDN, builds `libmetalshim.dylib` against the exported `MacOSX.sdk`, and registers a Darling bridge in `~/.cache/sweetpad/metal/installation.json` (`0600`). Review Apple's Metal Developer Tools license independently before use.

---

## 8. RealityKit `.rkassets` & `ShaderGraphMaterial` (`fsSurfacePbr`)

- **`.rkassets` compile fails on Linux:** `realitytool` is Mac-only. Precompile `.rkassets` once on macOS via `xcrun realitytool compile` into `.reality`, then bundle it as a SwiftPM `.copy(...)` resource.
- **RealityKit PBR / `ShaderGraphMaterial` draws are invisible:** `x86Sim`'s `metal2vulkan` layer does not yet implement `ArgumentBufferTextures` (`needs NotImplemented` in `realitykit::fsSurfacePbr` and `realitykit::fsSurfaceShadow`) on **either** CPU `llvmpipe` or NVIDIA L4 Vulkan.
- **Workaround for 3D geometry & hit-testing on GPU:** Switching geometries to `RealityKit.SimpleMaterial` eliminates all failed shader pipelines (`0` failures) and renders full lit 3D scenes on NVIDIA L4 (`g2-standard-8`). Note offscreen RealityKit reveal snapshot capture still failed readiness checks during UI tests even with `SimpleMaterial`.

---

## 9. Other Useful Fixes

- **Darling `/tmp` `POSIX EACCES` (`Code=513`):** Unlike macOS Simulator, Darling leaves simulator `private/tmp` `0755 root:root`. Tests writing directly to `/tmp/...` fail with permission denied; use `FileManager.default.temporaryDirectory` instead.
- **macOS `._*` AppleDouble files break install (`IXErrorDomain Code=2`):** When tarring a `.app` on macOS to copy to Linux, always strip resource forks/extended attributes:
  ```sh
  COPYFILE_DISABLE=1 tar --no-xattrs -czf MyApp.app.tar.gz MyApp.app
  ```
- **Cloud NVMe/PD I/O throttle:** Set `export X86SIM_IO_MAX=0` before `x86sim` runs so desktop I/O throttling does not slow down cloud Persistent Disks ([scripts/build-and-test.sh](../scripts/build-and-test.sh)).
- **GPU quota on GCP (`GPUS_ALL_REGIONS`):** Fresh projects often have `GPUS_ALL_REGIONS` set to `0` even when regional `NVIDIA_L4_GPUS` shows `1`. Check `gcloud compute project-info describe --project="$PROJECT_ID"` and request `GPUS_ALL_REGIONS >= 1` in Cloud Console Quotas before running `provision-gpu-vm.sh`.
- **Headless Darling install when `pkexec` is absent:** Minimal GCE Ubuntu 24.04 images lack `pkexec` and GUI polkit agents, causing `x86sim-aot setup install-darling` to abort. [scripts/setup-sweetpad-x86sim.sh](../scripts/setup-sweetpad-x86sim.sh) stages Darling as the non-root user and calls `sudo sh "$HOME/.local/share/x86sim/app/${X86SIM_VERSION}/install-helper.sh" install "$HOME/.cache/x86sim/darling-stage" "$DARLING_ID"` only when `/opt/x86sim/darling/bin/darling` is not yet installed.
- **Cold-boot `wait home` returns before `SpringBoard` / `openurl` answer:** `x86sim wait home` checks framebuffer brightness (`framecheck.py`), which can pass while `SpringBoard` and `openurl` are still initializing on first boot (causing `no answer in 60 s` / `120 s` during install/launch). [scripts/build-and-test.sh](../scripts/build-and-test.sh) polls `x86sim --phone "$PHONE_NAME" check` in a bounded loop until `SpringBoard answers` appears (with a single `aot sim restart` fallback if stalled).
