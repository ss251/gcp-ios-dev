# Google Colab GPU Route (**UNTESTED**)

> **Status: UNTESTED.** None of the Round 1 or Round 2 lab experiments ran inside Google Colab. Every step below is derived from primary documentation ([x86Sim `RELEASE.md`](https://github.com/x86sim/x86sim/blob/main/docs/RELEASE.md), [Google Colab FAQ](https://research.google.com/colaboratory/faq.html), and [Google AI plans](https://one.google.com/about/google-ai-plans/)) and requires live verification before relying on it.

---

## 1. Why Look at Colab (Google AI Ultra / Pro+ Compute Units)

For developers who already hold a **Google AI Ultra** (or Colab Pro / Pro+) subscription, Colab includes a monthly pool of **compute units** and higher-spec GPU runtimes without waiting for GCP GPU quota approval (`GPUS_ALL_REGIONS`):

- **Google AI Ultra Colab CCU allowance:** *"Google AI Ultra members get 1,000 or 2,000 CCUs depending on your plan"* ([Google One Help — Google Colab benefits](https://support.google.com/googleone/answer/16286513); checked **2026-12-01**), pooling with any standalone Colab Pro/Pro+ balance ([Colab FAQ](https://research.google.com/colaboratory/faq.html)). Because Google Colab does not publish a fixed per-hour CCU table (consumption scales dynamically by runtime hardware and availability, shown live in the notebook's resource panel), exact L4 hours per monthly CCU grant are not estimated ahead of running a session.
  - *Google Developer Program GenAI & Cloud credits:* Paid Google AI plans also include monthly Cloud credits—**`$10/user/month`** on Google AI Pro, **`$40/user/month`** on Google AI Ultra 20TB, and **`$100/user/month`** on Google AI Ultra 30TB ([Google Developer Program plans & pricing](https://developers.google.com/program/plans-and-pricing); checked **2026-12-01**). Using Google Cloud's published `us-west4` Spot rates (2026-12-01), `$40/user/month` covers our `~$33.84/mo` Spot `c3d-standard-8` VM (`8 hours a day`, `240 hours a month`, `120 GB pd-balanced` boot disk included) or `~40` L4 Spot compute hours/month on `g2-standard-8` (`$0.5755/hr` compute + `~$16.50/mo` `150 GB pd-balanced` boot disk), while `$100/user/month` covers up to `~145` L4 Spot compute hours/month on `g2-standard-8` (with the `150 GB` boot disk included).
- **Host RAM note (untested on Colab):** Colab's paid hardware availability and burn rates vary dynamically; we did **not** benchmark a Colab L4 or T4 container in Round 1 or Round 2. Because `x86Sim` recommends `>= 16 GB` host RAM, verify allocated system memory and live CCU burn rate directly inside Colab's Resources panel before testing.

---

## 2. What Google Colab's FAQ Says About Compute Units & Restrictions

From [Google Colab's Frequently Asked Questions (`#disallowed-activities`)](https://research.google.com/colaboratory/faq.html#disallowed-activities) (checked **2026-12-01**):

1. **Always disallowed on all managed Colab runtimes (paid or free):**
   - File hosting, media serving, or other web service offerings not related to interactive compute with Colab
   - Downloading torrents or engaging in peer-to-peer file-sharing
   - **Connecting to remote proxies** (so do **not** run third-party tunnels like `ngrok`, `cloudflared`, or `colab-ssh`)
   - Mining cryptocurrency, denial-of-service attacks, password cracking, using multiple accounts to circumvent limits, creating deepfakes, or employing containerization to circumvent anti-abuse policies

2. **Disallowed when running free of charge without a positive compute unit balance (removed by paid plans with a positive compute unit balance):**
   - **Remote control such as SSH shells and remote desktops**
   - **Bypassing the notebook UI to interact primarily via a web UI**
   - Chess training and running distributed computing workers

   As the FAQ states directly: *"You can remove these types of restrictions by purchasing one of our paid plans here and maintaining a positive compute unit balance."* Even with a positive compute unit balance, keep traffic inside Google's supported interactive workflows—such as the official **Colab VS Code Extension** or Colab's built-in `google.colab.output.serve_kernel_port_as_window(...)`—rather than running external proxies or unattended CI servers.

---

## 3. Why Colab Differs Technologically from a GCP VM (Untested Gaps)

1. **Container Darling mode (`X86SIM_DARLING_MODE=nonroot`):**
   - Colab runs inside a managed Docker container where `systemd`, `CAP_SYS_ADMIN`, and `overlayfs`-on-overlay are unavailable (`agent-sim` system mode will fail).
   - `x86Sim v0.12.6` ships `darling-nonroot.sh` (`X86SIM_DARLING_MODE=nonroot` / `DARLING_NONROOT=1`, documented in [`x86sim/docs/RELEASE.md`](https://github.com/x86sim/x86sim/blob/main/docs/RELEASE.md)), which copies the ~690 MB prefix instead of mounting `overlayfs`.
   - **Untested live checks needed on Colab:** Whether Colab's container seccomp profile permits `darlingserver` + `libarm64jit.so` (`memfd_create`, JIT `mprotect`), and whether `x86sim.AppImage --appimage-extract` works cleanly when `/dev/fuse` is absent.
2. **Vulkan ICD wiring on Colab L4:**
   - Colab mounts NVIDIA driver libraries under `/usr/lib64-nvidia/` (`libGLX_nvidia.so.0`), but often omits `libvulkan1`, `vulkan-tools`, and `/usr/share/vulkan/icd.d/nvidia_icd.json`.
   - **Untested live checks needed:** Installing `libvulkan1 vulkan-tools libxext6`, creating `nvidia_icd.json` pointing to `libGLX_nvidia.so.0`, setting `LD_LIBRARY_PATH=/usr/lib64-nvidia`, and verifying `vulkaninfo` exposes `VK_EXT_external_memory_host` and `VK_KHR_swapchain` for `mtlvk`.
   - **RealityKit PBR caveat still holds:** Even if Colab L4 Vulkan works, `realitykit::fsSurfacePbr` still fails `metal2vulkan`'s `ArgumentBufferTextures` check—only `2D` SwiftUI and `SimpleMaterial` 3D benefit.
3. **Ephemeral storage:**
   - Every Colab runtime recycle wipes the container's ephemeral local disk, forcing a fresh ~8 GB iOS runtime download and AOT build unless cached as a compressed tarball in Google Cloud Storage or Drive.

---

## 4. Untested Colab Sketch (Reference Only)

For interactive experiments inside a paid Colab L4 notebook (maintaining a positive compute unit balance):

```sh
# 1. Install Vulkan loader/tools + configure NVIDIA ICD (untested on Colab)
apt-get update && apt-get install -y libvulkan1 vulkan-tools libxext6 llvm p7zip-full
mkdir -p /usr/share/vulkan/icd.d
cat <<'EOF' > /usr/share/vulkan/icd.d/nvidia_icd.json
{
  "file_format_version": "1.0.0",
  "ICD": {
    "library_path": "libGLX_nvidia.so.0",
    "api_version": "1.3.0"
  }
}
EOF
export LD_LIBRARY_PATH="/usr/lib64-nvidia:${LD_LIBRARY_PATH:-}"
vulkaninfo --summary

# 2. Extract x86Sim AppImage without FUSE and test nonroot mode (untested)
export X86SIM_DARLING_MODE=nonroot
./x86sim-0.12.6-x86_64.AppImage --appimage-extract
./squashfs-root/AppRun x86sim check
```

To inspect `x86sim serve` inside the notebook UI without third-party proxies:

```python
from google.colab import output
output.serve_kernel_port_as_window(7380)
```

For unattended CI, reproducible IAP SSH access, persistent disks, and predictable multi-agent runs, use the Spot GCP VM path in [README.md](../README.md) instead.
