# gcp-ios-dev

Reproducible setup scripts, a sample project, and lab benchmarks for building and testing iOS apps on Google Cloud Spot Linux VMs (`~$34/mo` CPU or `~$155/mo` NVIDIA L4 GPU at `8 hours a day`, `240 hours a month`, boot disk included) using [SweetPad CLI](https://github.com/sweetpad-dev/sweetpad) and [x86Sim](https://github.com/x86sim/x86sim). Measured against Magic Cabinet, it builds the full 37-target app and test targets, boots the simulator, and writes real `.xcresult` result bundles, passing `7` of `13` smoke UI tests on an L4 GPU VM (versus `11` of `13` on a Mac and `5` of `13` on CPU) at `2.9x–5.5x` slower test speeds while RealityKit PBR does not render.

> **Apple Licensing Note:** This repository ships **no Apple software, SDKs, or simulator runtimes**. Exporting Xcode SDKs or downloading Apple simulator runtimes onto non-Apple hardware is governed by [Apple's Xcode and Apple SDKs Agreement](https://www.apple.com/legal/sla/docs/xcode.pdf) (and [Apple's Metal Developer Tools for Windows license](https://developer.apple.com/metal/tools/) if compiling `.metal` shaders); users must verify licensing compliance independently.

---

## Honest Status (Measured Against Magic Cabinet)

Evaluated on **2026-12-01** with **SweetPad CLI `0.1.32`** + **x86Sim `0.8.1`** (iOS `27.2`, build `24B8117`) on Ubuntu 24.04 x86-64 (`c3d-standard-8` CPU Spot and `g2-standard-8` NVIDIA L4 GPU Spot) against an Apple M2 Max baseline (`Xcode 27.3`, iOS `27.3`):

| Area | Status on Linux Cloud VM | Measured Detail |
|---|---|---|
| **App & Test Builds** | **Works** | Full `.xcodeproj` + `.xcassets` + `.xcstrings` + extensions + `.metal` + unit/UI test runners compile with `SweetPad 0.1.32` (`51.29 s` app / `57.46 s` test warm on `c3d`; `790.54 s` cold / `33.78 s` incremental on `g2`). Pass `LM_ENABLE_LINK_GENERATION=NO` for iOS 26+ `AppIntents` metadata. |
| **App Launch & 2D SwiftUI** | **Works** | Boots unmodified iOS `27.2` (`112.29 s` cold on `c3d`), installs cleanly (`69.57 s` on `c3d`), and runs 2D SwiftUI views cleanly once `ulimit -n 65536` and ad-hoc simulator signing are kept. |
| **UI Tests (`XCUITest`)** | **Partial (`7/13` on L4 GPU vs `11/13` on Mac; `5/13` on CPU)** | `x86Sim 0.8.1` runs each test once and writes Xcode-readable `.xcresult` bundles. On `g2-standard-8` (L4), `7/13` smoke tests pass in one run (`2,901.76 s` test sum / `3,069.59 s` wall); `2` fail on offscreen RealityKit reveal snapshot readiness, `1` matches a pre-existing Mac baseline failure, and `3` hit test/harness assumptions (catalog count, `/tmp` `EACCES` in Darling, pre-render tap timing). |
| **RealityKit 3D** | **PBR blocked; `SimpleMaterial` works on GPU** | RealityKit's physically based `ShaderGraphMaterial` (`realitykit::fsSurfacePbr` / `fsSurfaceShadow`) does **not** render on CPU or L4 GPU because `x86Sim`'s `metal2vulkan` layer lacks `ArgumentBufferTextures` (`needs NotImplemented`). Switching geometry to `SimpleMaterial` renders the full lit 3D scene on NVIDIA L4 with `0` failed shaders (`0` GPU stalls vs `68.5 s` hangs on CPU `llvmpipe`). |
| **UI Test Speed** | **`2.9x–5.5x` slower than Mac** | Across passing smoke tests on `g2-standard-8` (L4 + `SimpleMaterial`), UI tests ran **`2.86x` to `5.49x` slower** (`3.13x` aggregate passing-test sum) than on an Apple M2 Max Mac (`910.24 s` full suite baseline). CPU-only `c3d` ran `3.31x–9.37x` slower with software Vulkan stalls on 3D screens. |

See [docs/RESULTS.md](docs/RESULTS.md) for every measured timing and log reference, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) for required Linux fixes, [docs/STORY.md](docs/STORY.md) for the Round 1 → Deep Research → Round 2 narrative, and [docs/COLAB.md](docs/COLAB.md) for the (untested) Google Colab L4 route.

---

## What Still Needs a Mac Once

Even with the Linux toolchain working, **a real Mac is still required once** for:

1. **Initial SDK export (`sweetpad sdk export`):** Exports Apple's Darwin headers, frameworks, `XCTRunner.app`, and localized App Intents phrase resources into a portable `apple-sdk.tar.gz` (or supply your own private `Xcode.xip` directly to `sweetpad setup`).
2. **Precompiling Reality Composer Pro assets (`.rkassets`):** `realitytool` has no open-source Linux replacement (`SweetPad` stops on `.rkassets` files). Compile `.rkassets` once on macOS with `xcrun realitytool compile` into a `.reality` bundle and include it as a SwiftPM `.copy(...)` resource. (Apps without `.rkassets`, like [examples/HelloCloud](examples/HelloCloud), do not need this step.)
3. **Final App Store / RealityKit PBR visual sign-off:** Recommended on macOS (`xcodebuild` / Apple Silicon) until `metal2vulkan` implements `ArgumentBufferTextures` for `ShaderGraphMaterial`.

---

## Quickstart (From Zero)

All scripts live in [scripts/](scripts/) and are parameterized via [scripts/env.example](scripts/env.example). Security defaults: **Spot provisioning**, **IAP-only SSH (`35.235.240.0/20`)**, **zero public ingress**, **least-privilege service account**, **30-minute idle auto-shutdown**, and **preemption drain**.

### Prerequisites

- **Workstation / Mac (once):** Google Cloud CLI (`gcloud`), a GCP project with billing enabled, Xcode on macOS with about **4.2 GB free disk space** for `sweetpad sdk export` (`4.15 GB` observed during export), and macOS `/bin/bash 3.2+` (supported by all workstation scripts in `scripts/`).
- **IAM permissions — one-time project setup (`scripts/setup-project.sh` on an existing project):** **Service Usage Admin** (`roles/serviceusage.serviceUsageAdmin`), **Service Account Admin** (`roles/iam.serviceAccountAdmin`), **Project IAM Admin** (`roles/resourcemanager.projectIamAdmin`), and **Compute Security Admin** (`roles/compute.securityAdmin`), plus Billing Account Admin / Project Creator if creating a new project and budget guard.
- **IAM permissions — day-to-day VM operator (create, IAP SSH/SCP, delete):** **Compute Instance Admin (v1)** (`roles/compute.instanceAdmin.v1`), **Service Account User** (`roles/iam.serviceAccountUser`), and **IAP-secured Tunnel User** (`roles/iap.tunnelResourceAccessor`).
- **GPU quota (GPU VM only):** Verify `GPUS_ALL_REGIONS >= 1` and regional `NVIDIA_L4_GPUS` / `PREEMPTIBLE_NVIDIA_L4_GPUS` in your target region before running `provision-gpu-vm.sh` (`gcloud compute project-info describe --project="$PROJECT_ID"`).

### 1. Configure Environment & Bootstrap Hardened GCP Project

```sh
cp scripts/env.example scripts/.env
# Edit scripts/.env and set PROJECT_ID (and BILLING_ACCOUNT_ID if creating a new project).
# XCODE_APP defaults from `xcode-select -p`; override XCODE_APP or SDK_TARBALL here if needed.
set -a && source scripts/.env && set +a

bash scripts/setup-project.sh
```

### 2. Export the Apple SDK Once on macOS

Install SweetPad on macOS and export the SDK tarball (`apple-sdk.tar.gz` + `.sha256`; requires about **4.2 GB** free disk space at `"$SDK_TARBALL"`):

```sh
brew install sweetpad-dev/tap/sweetpad
sweetpad sdk export --xcode "$XCODE_APP" --output-file "$SDK_TARBALL"
```

*(If your own app uses `.rkassets`, compile it once on macOS via `xcrun realitytool compile` into a `.reality` resource before building on Linux.)*

### 3. Provision a Spot VM (CPU or GPU)

Choose **CPU** (`c3d-standard-8`, AMD EPYC Genoa — faster Swift compiles, ~$0.086/hr Spot, no GPU quota needed) or **GPU** (`g2-standard-8` + NVIDIA L4 — required for `SimpleMaterial` 3D and smooth CoreAnimation):

```sh
# Option A: CPU Spot VM (us-west4-b, 120 GB pd-balanced)
bash scripts/provision-cpu-vm.sh

# Option B: GPU Spot VM (us-west4-a, 150 GB pd-balanced, --no-shielded-secure-boot for DKMS nvidia.ko)
bash scripts/provision-gpu-vm.sh
```

Both scripts wait in a bounded loop (`scripts/wait-iap-ssh.sh`) until IAP SSH answers, so the first `scp` below succeeds cleanly. Set `VM_NAME="$CPU_VM_NAME"` and `ZONE="$CPU_ZONE"` (or `GPU_VM_NAME` / `GPU_ZONE`), then copy your SDK tarball (`"$(basename "$SDK_TARBALL")"` + `.sha256`), scripts (excluding local `scripts/.env`), and sample app to the VM over IAP:

```sh
gcloud compute scp "$SDK_TARBALL" "${SDK_TARBALL}.sha256" \
  "$VM_NAME":~/ --project="$PROJECT_ID" --zone="$ZONE" --tunnel-through-iap

gcloud compute ssh "$VM_NAME" --project="$PROJECT_ID" --zone="$ZONE" --tunnel-through-iap \
  --command="mkdir -p ~/gcp-ios-dev/scripts"

gcloud compute scp ./scripts/*.sh ./scripts/env.example \
  "$VM_NAME":~/gcp-ios-dev/scripts/ --project="$PROJECT_ID" --zone="$ZONE" --tunnel-through-iap

gcloud compute scp --recurse ./examples \
  "$VM_NAME":~/gcp-ios-dev/ --project="$PROJECT_ID" --zone="$ZONE" --tunnel-through-iap
```

### 4. Set Up the Linux Toolchain on the VM

Connect strictly over IAP SSH:

```sh
gcloud compute ssh "$VM_NAME" --project="$PROJECT_ID" --zone="$ZONE" --tunnel-through-iap
```

On a **GPU VM only**, install the NVIDIA open driver + Vulkan ICD and reboot once:

```sh
cd ~/gcp-ios-dev
bash scripts/setup-gpu-nvidia-vulkan.sh
sudo reboot
```

On your workstation, run `bash scripts/wait-iap-ssh.sh "$GPU_VM_NAME" "$GPU_ZONE"` (~20–30s) before reconnecting, then verify `nvidia-smi` and `vulkaninfo --summary` report the NVIDIA L4.

On **both CPU and GPU VMs**, install SweetPad `0.1.32`, x86Sim `0.8.1`, Darling (via `install-helper.sh` + `sudo`, no `pkexec` needed), iOS `27.2 (24B8117)`, and XCTest platform files:

```sh
cd ~/gcp-ios-dev
SDK_TARBALL="$HOME/apple-sdk.tar.gz" bash scripts/setup-sweetpad-x86sim.sh
```

*(Optional, only if your app compiles `.metal` shader files without an interactive Apple ID login:)*

```sh
bash scripts/setup-apple-metal-bridge.sh
```

### 5. Build and Test the Included Sample App (`examples/HelloCloud`)

Run the included SwiftUI sample app + unit test + UI test end to end:

```sh
REPO_DIR="$HOME/gcp-ios-dev/examples/HelloCloud" \
APP_PROJECT=HelloCloud.xcodeproj \
APP_SCHEME=HelloCloud \
bash scripts/build-and-test.sh
```

Results are written to `~/logs/uitests/` (`results.xcresult`, `results.json`, and `junit.xml`).

To inspect the running simulator in your local browser over an IAP SSH tunnel:

```sh
# From your workstation:
gcloud compute ssh "$VM_NAME" --project="$PROJECT_ID" --zone="$ZONE" --tunnel-through-iap \
  -- -L 7380:127.0.0.1:7380 "~/.local/bin/x86sim.AppImage x86sim serve"
# Then open http://127.0.0.1:7380
```

### 6. Clean Up When Done

Stop the VM between sessions (`gcloud compute instances stop "$VM_NAME" --project="$PROJECT_ID" --zone="$ZONE"` — note persistent disks still accrue storage charges while stopped), or delete the VM and its boot disk completely:

```sh
# Deletes CPU VM + disk (pass --gpu for GPU VM, or --yes to skip confirmation prompt)
bash scripts/delete-vm.sh
```

---

## Costs (Google Cloud Published Spot References as of 2026-12-01)

Google Cloud Spot VM prices fluctuate dynamically (up to once daily) by region and capacity. The table below uses published `us-west4` (Las Vegas) Spot reference rates checked on **2026-12-01** ([Compute Engine Pricing](https://cloud.google.com/compute/all-pricing), [GPUs Pricing](https://cloud.google.com/compute/gpus-pricing)):

| Configuration (`us-west4`) | Published Spot Rate (2026-12-01) | On-Demand Reference | Persistent Boot Disk (`pd-balanced`, `~$0.11/GB-mo`, always billed) | Measured Lab Session Cost | Est. Monthly (`8 hours a day`, `240 hours a month`, boot disk included) |
|---|---|---|---|---|---|
| **`c3d-standard-8`** (8 vCPU AMD Genoa, 32 GB RAM) | **`~$0.082–$0.0861/hr`** | `~$0.4091/hr` | `120 GB` (`~$13.20/mo`) | **`~$0.35`** (`3.083 hr` incl. disk + IAP) | **`~$33.84/mo`** *(at `8 hours a day`, `240 hours a month`, `120 GB` boot disk included)* |
| **`g2-standard-8`** (8 vCPU, 32 GB RAM, 1x NVIDIA L4) | **`~$0.5755/hr`** | `~$0.9614/hr` | `150 GB` (`~$16.50/mo`) | **`~$2.15–$2.30`** (`3.552 hr` incl. disk + IAP) | **`~$154.62/mo`** *(at `8 hours a day`, `240 hours a month`, `150 GB` boot disk included)* |
| **`e2-standard-8`** (Round 1 baseline, Broadwell CPU) | **`$0.0416/hr`** | `$0.3019/hr` | `100 GB` (`$11.00/mo`) | **`~$0.35–$0.45`** (`4.40 hr`) | **`~$21.60–$22.20/mo`** *(at `8 hours a day`, `240 hours a month`, `100 GB` boot disk included)* |

With idle auto-shutdown (`vm-startup.sh`) powering off after 30 minutes of inactivity, compute drops to `$0/hr` when idle and only persistent disk storage accrues until you run `scripts/delete-vm.sh`. Verify live rates before launching with `gcloud beta compute advice capacity` or the [Google Cloud Pricing Calculator](https://cloud.google.com/products/calculator).

---

## Sources & References

- **Google Cloud Guidance & Skills:** Google `google/skills` (`gcloud`, `compute-vm-creation`, `compute-spot-capacity-advice`, `google-cloud-recipe-auth`, `google-cloud-waf-cost-optimization`), [Spot VMs docs](https://cloud.google.com/compute/docs/instances/spot), [IAP TCP forwarding](https://cloud.google.com/iap/docs/using-tcp-forwarding) (`35.235.240.0/20`).
- **SweetPad CLI (`cli-v0.1.32`):** [SDK transfer & Linux setup](https://github.com/sweetpad-dev/sweetpad/blob/main/sweetpad-docs/docs/cli/linux/sdk-transfer.md), [Linux support reference](https://github.com/sweetpad-dev/sweetpad/blob/main/sweetpad-docs/docs/cli/linux/reference.md), [Signing & testing](https://github.com/sweetpad-dev/sweetpad/blob/main/sweetpad-docs/docs/cli/linux/signing-and-testing.md).
- **x86Sim (`v0.8.1`) & metal2vulkan:** [x86Sim Testing](https://github.com/x86sim/x86sim/blob/main/docs/TESTING.md), [x86Sim Metal](https://github.com/x86sim/x86sim/blob/main/docs/METAL.md), [x86Sim Release/nonroot](https://github.com/x86sim/x86sim/blob/main/docs/RELEASE.md), [steelbrain/metal2vulkan `REFUSALS.md`](https://github.com/steelbrain/metal2vulkan/blob/master/docs/REFUSALS.md).
- **Google Colab FAQ:** [Colaboratory FAQ — Disallowed Activities & Compute Units](https://research.google.com/colaboratory/faq.html#disallowed-activities).
