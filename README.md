# gcp-ios-dev

Reproducible setup scripts, a sample project, and lab benchmarks for building, testing, and driving iOS apps agentically on Google Cloud Spot Linux VMs (`~$34/mo` CPU or `~$155/mo` NVIDIA L4 GPU at `8 hours a day`, `240 hours a month`, boot disk included) using [SweetPad CLI](https://github.com/sweetpad-dev/sweetpad) (`0.1.36`), [x86Sim](https://github.com/x86sim/x86sim) (`v0.12.6`), and optional [xtool](https://github.com/xtool-org/xtool) (`2.0.0-beta.2`).

Measured against a 37-target production SwiftUI + RealityKit iOS app (plus `examples/HelloCloud` and SwiftPM sample targets), the Linux VM compiles the full app and unit/UI test targets (`14.02 s` warm incremental rebuild on `c3d-standard-8`, `0` errors), boots iOS `27.2` without an Apple ID or `10+ GB` `Xcode.xip` download (using [scripts/mac-prep.sh](scripts/mac-prep.sh) + `XcodeSystemResources.pkg`), runs XCTest / XCUITest writing valid `.xcresult` / `results.json` / `junit.xml`, and exposes **125 stdio MCP tools** (`80` scoped device-only Streamable HTTP MCP tools) alongside ephemeral simulator pools (`1.2 s` clones, `~3.3–4.1 GiB`/phone).

> **Apple Licensing Note:** This repository ships **no Apple software, SDKs, or simulator runtimes**. Exporting Xcode SDKs, copying `XcodeSystemResources.pkg`, or downloading Apple simulator runtimes onto non-Apple hardware is governed by [Apple's Xcode and Apple SDKs Agreement](https://www.apple.com/legal/sla/docs/xcode.pdf) (and [Apple's Metal Developer Tools for Windows license](https://developer.apple.com/metal/tools/) if compiling `.metal` shaders); users must verify licensing compliance independently.

---

> **Crew lanes:** [docs/LANES.md](docs/LANES.md) is the one-command-per-lane workflow (`scripts/lane.sh up|build|test|walk|down`) on Spot VMs cloned from a saved machine image; measurements are in [docs/RESULTS.md](docs/RESULTS.md) section 8.

## Honest Status (Round 3: 2026-12-10)

Evaluated on **2026-12-10** with **SweetPad CLI `0.1.36`** + **x86Sim `v0.12.6`** (`metal2vulkan 0.2.0`) + optional **xtool `2.0.0-beta.2`** on Ubuntu 24.04 x86-64 (`c3d-standard-8` CPU Spot, `150 GB pd-balanced`), building on Round 2 (`2026-12-01`) `g2-standard-8` NVIDIA L4 benchmarks:

| Area | Status on Linux Cloud VM | Measured Detail |
|---|---|---|
| **Zero-`.xip` Mac Prep** | **Works (`~23–70 s` once)** | [scripts/mac-prep.sh](scripts/mac-prep.sh) exports `apple-sdk.tar.gz` (`69.99 s`, `972 MiB`), copies `XcodeSystemResources.pkg` (`162 MB` from `Xcode.app` — zero Apple ID, zero `10+ GB` `Xcode.xip`), optionally exports `darwin.xtoolsdk.tar.gz` (`23.21 s`, `824 MiB`), compiles `.rkassets` -> `.reality` (`3.31 s`), and optionally uploads to a private GCS bucket. |
| **App & Test Builds (`SweetPad 0.1.36` / `x86sim tool xcodebuild`)** | **Works (`14.02 s` warm)** | Full 37-target `.xcodeproj` + `.xcassets` + `.xcstrings` + `.metal` + unit/UI test runners compile cleanly (`92.15 s` incremental combined build, `14.02 s` no-op warm rebuild, `0` errors). Native Linux `appintentsmetadataprocessor` now runs and flags invalid App Intents combinations (`LM_ENABLE_LINK_GENERATION=NO` bypasses unsupported App Shortcuts metadata). `HelloCloud` builds in `50.21 s` cold / `1.05 s` warm (`3.93–4.35 s` source-edit rebuild). |
| **Greenfield SwiftPM (`xtool 2.0.0-beta.2`)** | **Works for SwiftPM / asset-less apps** | SwiftPM SwiftUI apps (`8.30 s` cold / `1.95 s` warm) and asset-less `.xcodeproj` apps (`9.15 s` cold / `2.14 s` warm) build standalone and launch on `x86Sim v0.12.6`. Production apps with `.xcassets` / `.xcstrings` still fail planning due to missing `actool` / `xcstringstool` (tracked in [#3](https://github.com/ss251/gcp-ios-dev/issues/3)). |
| **Unit & UI Tests (`x86Sim v0.12.6`)** | **Works (`2/2` HelloCloud; `#filePath` symlinked)** | `HelloCloud` unit + UI tests pass `2/2` (`76.26 s`), pure-Swift / FFI unit suites pass `100%` (`38/38` across 3 suites), and 2D SwiftUI layout XCUITests pass (`96.9 s` / `104.2 s`, `2.9x–5.5x` slower than Mac on Round 2 L4 GPU). [scripts/setup-sweetpad-x86sim.sh](scripts/setup-sweetpad-x86sim.sh) keeps `/home` and `/home/<user>` as real directories inside Darling (required so iOS `InstallCoordination` / `IXPlaceholder` succeeds) and symlinks host workspace subdirectories (`/home/<user>/<subdir> -> /Volumes/SystemRoot/home/<user>/<subdir>`) plus non-`/home` host roots (`/srv`, `/mnt`, `/opt`, `/workspaces`, etc.) across Darling's root and existing `a64prefix*` / `a64testprefix*` prefixes so `#filePath` fixtures resolve without editing tests or mutating DWARF/coverage paths. |
| **Agentic Loop, MCP & Pools** | **Works end-to-end** | Edit -> rebuild (`3.93–4.08 s`) -> install (`13.07 s`) -> `snapshot --compact` -> `tap --after none` -> `snapshot --diff` (`29 ms`) -> `ax-audit` (`690 ms`) -> `--marks` screenshot. `x86sim mcp` exposes **125** stdio tools; `x86sim serve` exposes **80** scoped device-only HTTP MCP tools; `x86sim pool` clones simulators in **`1.2 s`** (`~3.3–4.1 GiB`/phone -> **4–6 concurrent phones** on `c3d-standard-8`). |
| **RealityKit 3D (`ShaderGraphMaterial`)** | **PBR skipped (`metal2vulkan 0.2.0`)** | Environment PBR surfaces, IBL lighting, shadows, and Liquid Glass HUD render on CPU `llvmpipe`, but `ShaderGraphMaterial` draws are skipped (`ArgumentBufferTextures; needs NotImplemented` — tracked in [#2](https://github.com/ss251/gcp-ios-dev/issues/2)). |

See [docs/RESULTS.md](docs/RESULTS.md) for every measured timing and benchmark table, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) for required Linux fixes, [docs/STORY.md](docs/STORY.md) for the Round 1 → Round 2 → Round 3 narrative, and [docs/COLAB.md](docs/COLAB.md) for the (untested) Google Colab L4 route.

---

## Tracked Remaining Gaps (Issues `#2`–`#5`)

1. **[#2 — RealityKit `ShaderGraphMaterial` PBR draws skipped under `metal2vulkan 0.2.0`](https://github.com/ss251/gcp-ios-dev/issues/2):** `realitykit::fsSurfacePbr` and `realitykit::fsSurfaceShadow` fail AIR-to-SPIR-V translation with `unsupported: ArgumentBufferTextures; needs NotImplemented` on both CPU `llvmpipe` and NVIDIA L4.
2. **[#3 — Standalone `xtool 2.0` on Linux lacks `actool`, `xcstringstool`, and App Intents metadata tools](https://github.com/ss251/gcp-ios-dev/issues/3):** `xtool 2.0.0-beta.2` handles SwiftPM and asset-less `.xcodeproj` targets cleanly, while `.xcassets`/`.xcstrings` Xcode projects require `SweetPad 0.1.36` or `x86sim tool xcodebuild`.
3. **[#4 — Compiling Reality Composer Pro `.rkassets` still requires macOS](https://github.com/ss251/gcp-ios-dev/issues/4):** No Linux `realitytool` exists yet; precompile `.rkassets` -> `.reality` once on macOS (`~3.31 s`) via `scripts/mac-prep.sh` and cache it alongside the SDK bundle.
4. **[#5 — `x86Sim v0.12.6`: non-`.xip` SDK/`xcresulttool` ingestion and GCE AppArmor userns restrictions](https://github.com/ss251/gcp-ios-dev/issues/5):** `x86sim dev setup sdk` and `x86sim xcresulttool` require `.xip` extraction (whereas `results.json` / `junit.xml` parse natively and `x86sim ctl xip applesim XcodeSystemResources.pkg` satisfies CoreSimulator without `.xip`), and GCE Ubuntu 24.04's `kernel.apparmor_restrict_unprivileged_userns=1` blocks rootless Darling and `bwrap` inside `x86sim tool xcodebuild` (so `setup-sweetpad-x86sim.sh` uses `install-helper.sh` via `sudo`).

---

## Hybrid Mac Utility Offload Architecture

Because Linux cloud Spot VMs handle **100% of heavy Swift/C++ compilation, unit tests, 2D SwiftUI UI tests, accessibility audits, and parallel simulator pools** at `~$0.086/hr` (`c3d-standard-8`), a lightweight Mac helper only needs to supply the **two missing Mac-only primitives** — with **zero `xcodebuild` compilation on the Mac**:

```text
  Workstation / Agent Control Plane
     │
     ├─► GCP Spot Linux VM (c3d-standard-8 @ ~$0.086/hr | g2-standard-8 @ ~$0.576/hr)
     │     • Compiles all targets (SweetPad 0.1.36 / x86sim tool xcodebuild / xtool)
     │     • Runs unit tests, 2D XCUITest suites, and 4-6 pooled simulators (`x86sim pool`)
     │     • Serves 125 stdio MCP tools (`x86sim mcp`) & 80 scoped HTTP MCP tools (`x86sim serve`)
     │
     └─► Lightweight Mac Utility Helper (zero Xcode builds)
           1. One-time / content-addressed `.rkassets` -> `.reality` compile (`xcrun realitytool compile`, ~3.3 s)
           2. Optional native Apple-Silicon simulator PBR render/visual verification of VM-built `arm64` `.app` bundles
```

Cache the one-time Mac bundle (`apple-sdk.tar.gz`, `XcodeSystemResources.pkg`, optional `darwin.xtoolsdk.tar.gz`, and precompiled `.reality` assets) in a private GCS bucket (`--gcs-bucket gs://...`) so new Spot VMs hydrate without touching a Mac again until Xcode upgrades or `.rkassets` files change.

---

## Quickstart (From Zero)

All scripts live in [scripts/](scripts/) and are parameterized via [scripts/env.example](scripts/env.example). Security defaults: **Spot provisioning**, **IAP-only SSH (`35.235.240.0/20`)**, **zero public ingress**, **least-privilege service account**, **30-minute idle auto-shutdown**, and **preemption drain**.

### Prerequisites

- **Workstation / Mac (once):** Google Cloud CLI (`gcloud`), a GCP project with billing enabled, Xcode on macOS with about **4.2 GB free disk space** for `sweetpad sdk export`, and macOS `/bin/bash 3.2+`.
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

### 2. Prepare the Mac Artifact Bundle Once (Zero `.xip`, Zero Apple ID)

Install SweetPad on macOS (`brew install sweetpad-dev/tap/sweetpad`) and run [scripts/mac-prep.sh](scripts/mac-prep.sh) to export `apple-sdk.tar.gz` + `.sha256` and copy `XcodeSystemResources.pkg` (`162 MB`, so `x86Sim v0.12.6` gets CoreSimulator without a `10+ GB` `Xcode.xip`):

```sh
bash scripts/mac-prep.sh
```

Optional flags:

```sh
# Also build xtool darwin.xtoolsdk.tar.gz (Track A), precompile .rkassets -> .reality, and upload to private GCS:
bash scripts/mac-prep.sh \
  --with-xtool \
  --rkassets path/to/YourAppContent.rkassets \
  --reality-out ~/YourAppContent.reality \
  --gcs-bucket gs://your-private-sdk-bucket
```

### 3. Provision a Spot VM (CPU or GPU)

Choose **CPU** (`c3d-standard-8`, AMD EPYC Genoa — fast Swift compiles, ~$0.086/hr Spot, `150 GB pd-balanced`, no GPU quota needed) or **GPU** (`g2-standard-8` + NVIDIA L4 — `150 GB pd-balanced`, `--no-shielded-secure-boot` for DKMS `nvidia.ko`):

```sh
# Option A: CPU Spot VM (us-west4-b, 150 GB pd-balanced)
bash scripts/provision-cpu-vm.sh

# Option B: GPU Spot VM (us-west4-a, 150 GB pd-balanced)
bash scripts/provision-gpu-vm.sh
```

Both scripts wait in a bounded loop ([scripts/wait-iap-ssh.sh](scripts/wait-iap-ssh.sh)) until IAP SSH answers. Set `VM_NAME="$CPU_VM_NAME"` and `ZONE="$CPU_ZONE"` (or `GPU_VM_NAME` / `GPU_ZONE`), then copy your prepared artifacts (or hydrate from `--gcs-bucket`), scripts (excluding local `scripts/.env`), and sample app over IAP:

```sh
gcloud compute scp "$SDK_TARBALL" "${SDK_TARBALL}.sha256" \
  "$APPLESIM_PKG" "${APPLESIM_PKG}.sha256" \
  "$VM_NAME":~/ --project="$PROJECT_ID" --zone="$ZONE" --tunnel-through-iap

# Optional (only if INSTALL_XTOOL=1):
# gcloud compute scp "$XTOOL_SDK_TARBALL" "${XTOOL_SDK_TARBALL}.sha256" \
#   "$VM_NAME":~/ --project="$PROJECT_ID" --zone="$ZONE" --tunnel-through-iap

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

On **both CPU and GPU VMs**, install SweetPad `0.1.36`, x86Sim `v0.12.6` (plus `~/.local/bin/x86sim` wrapper), CoreSimulator from `XcodeSystemResources.pkg`, Darling (`install-helper.sh` + `sudo` + `/home/<user>` workspace-subdir symlinks), iOS `27.2 (24B8117)`, AOT cache, XCTest platform files, and optional `xtool 2.0.0-beta.2` (`INSTALL_XTOOL=1`):

```sh
cd ~/gcp-ios-dev
SDK_TARBALL="$HOME/apple-sdk.tar.gz" APPLESIM_PKG="$HOME/XcodeSystemResources.pkg" \
  bash scripts/setup-sweetpad-x86sim.sh
```

*(Optional, only if your app compiles `.metal` shader files without an interactive Apple ID login:)*

```sh
bash scripts/setup-apple-metal-bridge.sh
```

### 5. Build, Test, & Launch the Agentic Pool + MCP Hub

Run the included SwiftUI sample app + unit test + UI test end to end (select `BUILD_BACKEND=sweetpad|x86sim-xcodebuild|xtool`; `sweetpad` is the default):

```sh
REPO_DIR="$HOME/gcp-ios-dev/examples/HelloCloud" \
APP_PROJECT=HelloCloud.xcodeproj \
APP_SCHEME=HelloCloud \
bash scripts/build-and-test.sh
```

Results are written to `~/logs/uitests/` (`results.xcresult`, `results.json`, and `junit.xml`).

To spin up a warm simulator pool (`x86sim pool`), launch the `x86sim serve` Streamable HTTP hub, mint a scoped device-only bearer link (**80 device tools**), and print the exact IAP SSH tunnel & stdio **125-tool** `x86sim mcp` commands for coding agents:

```sh
POOL_SIZE=2 TOKEN_TTL=60m bash scripts/setup-agent-mcp.sh
```

### 6. Clean Up When Done

Stop the VM between sessions (`gcloud compute instances stop "$VM_NAME" --project="$PROJECT_ID" --zone="$ZONE"` — note persistent disks still accrue storage charges while stopped, `~$16.50/mo` for `150 GB pd-balanced`), or delete the VM and its boot disk completely:

```sh
# Deletes CPU VM + disk (pass --gpu for GPU VM, or --yes to skip confirmation prompt)
bash scripts/delete-vm.sh
```

---

## Costs (Google Cloud Published Spot References)

Google Cloud Spot VM prices fluctuate dynamically (up to once daily) by region and capacity. The table below uses published `us-west4` (Las Vegas) Spot reference rates ([Compute Engine Pricing](https://cloud.google.com/compute/all-pricing), [GPUs Pricing](https://cloud.google.com/compute/gpus-pricing)):

| Configuration (`us-west4`) | Published Spot Rate | On-Demand Reference | Persistent Boot Disk (`pd-balanced`, `~$0.11/GB-mo`, always billed) | Measured Lab Session Cost | Est. Monthly (`8 hours a day`, `240 hours a month`, boot disk included) |
|---|---|---|---|---|---|
| **`c3d-standard-8`** (8 vCPU AMD Genoa, 32 GB RAM) | **`~$0.082–$0.0861/hr`** | `~$0.4091/hr` | `150 GB` (`~$16.50/mo`) | **`~$0.18`** (Round 3 `1.608 hr`) / **`~$0.35`** (Round 2 `3.083 hr`) | **`~$37.16/mo`** *(at `8 hours a day`, `240 hours a month`, `150 GB` boot disk included)* |
| **`g2-standard-8`** (8 vCPU, 32 GB RAM, 1x NVIDIA L4) | **`~$0.5755/hr`** | `~$0.9614/hr` | `150 GB` (`~$16.50/mo`) | **`~$2.15–$2.30`** (`3.552 hr` incl. disk + IAP) | **`~$154.62/mo`** *(at `8 hours a day`, `240 hours a month`, `150 GB` boot disk included)* |
| **`e2-standard-8`** (Round 1 baseline, Broadwell CPU) | **`$0.0416/hr`** | `$0.3019/hr` | `100 GB` (`$11.00/mo`) | **`~$0.35–$0.45`** (`4.40 hr`) | **`~$21.60–$22.20/mo`** *(at `8 hours a day`, `240 hours a month`, `100 GB` boot disk included)* |

With idle auto-shutdown (`vm-startup.sh`) powering off after 30 minutes of inactivity, compute drops to `$0/hr` when idle and only persistent disk storage accrues until you run `scripts/delete-vm.sh`. Verify live rates before launching with `gcloud beta compute advice capacity` or the [Google Cloud Pricing Calculator](https://cloud.google.com/products/calculator).

---

## Sources & References

- **Google Cloud Guidance & Skills:** Google `google/skills` (`gcloud`, `compute-vm-creation`, `compute-spot-capacity-advice`, `google-cloud-recipe-auth`, `google-cloud-waf-cost-optimization`), [Spot VMs docs](https://cloud.google.com/compute/docs/instances/spot), [IAP TCP forwarding](https://cloud.google.com/iap/docs/using-tcp-forwarding) (`35.235.240.0/20`).
- **SweetPad CLI (`cli-v0.1.36`):** [SDK transfer & Linux setup](https://github.com/sweetpad-dev/sweetpad/blob/main/sweetpad-docs/docs/cli/linux/sdk-transfer.md), [Linux support reference](https://github.com/sweetpad-dev/sweetpad/blob/main/sweetpad-docs/docs/cli/linux/reference.md), [Signing & testing](https://github.com/sweetpad-dev/sweetpad/blob/main/sweetpad-docs/docs/cli/linux/signing-and-testing.md).
- **x86Sim (`v0.12.6`) & metal2vulkan (`0.2.0`):** [x86Sim Testing](https://github.com/x86sim/x86sim/blob/main/docs/TESTING.md), [x86Sim Agent Tools](https://github.com/x86sim/x86sim/blob/main/docs/AGENT-TOOLS.md), [x86Sim Usage](https://github.com/x86sim/x86sim/blob/main/docs/USAGE.md), [x86Sim Building Apps](https://github.com/x86sim/x86sim/blob/main/docs/BUILDING-APPS.md), [x86Sim Metal](https://github.com/x86sim/x86sim/blob/main/docs/METAL.md), [steelbrain/metal2vulkan `REFUSALS.md`](https://github.com/steelbrain/metal2vulkan/blob/master/docs/REFUSALS.md).
- **xtool (`2.0.0-beta.2`):** [xtool repository](https://github.com/xtool-org/xtool).
- **Google Colab FAQ:** [Colaboratory FAQ — Disallowed Activities & Compute Units](https://research.google.com/colaboratory/faq.html#disallowed-activities).
