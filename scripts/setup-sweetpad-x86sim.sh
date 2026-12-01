#!/usr/bin/env bash
# Installs SweetPad CLI 0.1.32, x86Sim 0.8.1, Darwin SDK bundle, iOS 27.2 (24B8117),
# Darling setuid runner, AOT image, and XCTest platform files on Ubuntu 24.04 x86_64.
set -Eeuo pipefail

SWEETPAD_VERSION="${SWEETPAD_VERSION:-0.1.32}"
X86SIM_VERSION="${X86SIM_VERSION:-0.8.1}"
IOS_RUNTIME_BUILD="${IOS_RUNTIME_BUILD:-24B8117}"
SDK_TARBALL="${SDK_TARBALL:?Set SDK_TARBALL to path of exported apple-sdk.tar.gz (from sweetpad sdk export on macOS)}"

WORK="$HOME/lab-tools"
mkdir -p "$WORK" "$HOME/.local/bin"

echo "=== 0. Shell & file-descriptor prerequisites ==="
# SweetPad bubblewrap invokes /bin/sh expecting bash features; Ubuntu defaults /bin/sh -> dash.
sudo ln -sf bash /bin/sh
# Minimal GCE VMs default soft RLIMIT_NOFILE to 1024; launchd_sim + darlingserver exhaust this on boot.
ulimit -n 65536
if ! grep -q '^.*nofile 65536' /etc/security/limits.d/99-x86sim.conf 2>/dev/null; then
    printf '* soft nofile 65536\n* hard nofile 65536\n' | sudo tee /etc/security/limits.d/99-x86sim.conf >/dev/null
fi

echo "=== 1. Install SweetPad CLI ${SWEETPAD_VERSION} ==="
CLI_ARCH="$(dpkg --print-architecture)"
SP_BASE="https://github.com/sweetpad-dev/sweetpad/releases/download/cli-v${SWEETPAD_VERSION}"
DEB_NAME="sweetpad_${SWEETPAD_VERSION}-1_${CLI_ARCH}.deb"
curl -fSL -o "${WORK}/${DEB_NAME}" "${SP_BASE}/${DEB_NAME}"
curl -fSL -o "${WORK}/${DEB_NAME}.sha256" "${SP_BASE}/${DEB_NAME}.sha256"
(cd "$WORK" && sha256sum -c "${DEB_NAME}.sha256")
sudo apt-get -qq update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${WORK}/${DEB_NAME}" libfuse2t64 llvm p7zip-full curl

LIPO_BIN="$(command -v llvm-lipo-18 || find /usr/lib/llvm-* -path '*/bin/llvm-lipo' 2>/dev/null | head -n1 || true)"
if [[ -n "$LIPO_BIN" ]]; then
    sudo ln -sfn "$LIPO_BIN" /usr/local/bin/llvm-lipo
fi

echo "=== 2. Install x86Sim ${X86SIM_VERSION} ==="
X86_BASE="https://github.com/x86sim/x86sim/releases/download/v${X86SIM_VERSION}"
AI_NAME="x86sim-${X86SIM_VERSION}-x86_64.AppImage"
curl -fSL -o "${WORK}/${AI_NAME}" "${X86_BASE}/${AI_NAME}"
curl -fSL -o "${WORK}/x86sim-SHA256SUMS" "${X86_BASE}/SHA256SUMS"
(cd "$WORK" && grep " ${AI_NAME}\$" x86sim-SHA256SUMS | sha256sum -c -)
chmod +x "${WORK}/${AI_NAME}"
ln -sfn "${WORK}/${AI_NAME}" "$HOME/.local/bin/x86sim.AppImage"
X86="$HOME/.local/bin/x86sim.AppImage"

echo "=== 3. Install SweetPad SDK (requires ${SDK_TARBALL} and ${SDK_TARBALL}.sha256) ==="
sweetpad setup --sdk "$SDK_TARBALL" --install-system-packages --non-interactive --json

echo "=== 4. Install Darling, iOS ${IOS_RUNTIME_BUILD} runtime, XCTest platform, and AOT cache ==="
sudo "$X86" aot setup install-darling || "$X86" aot setup install-darling
"$X86" x86sim runtime fetch "$IOS_RUNTIME_BUILD"
"$X86" x86sim test fetch-platform ios --platform "$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms"
"$X86" aot --jc "$HOME/.cache/x86sim/jc-${IOS_RUNTIME_BUILD}" build
"$X86" x86sim check || true
