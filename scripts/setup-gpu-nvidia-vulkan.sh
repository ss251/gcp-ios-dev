#!/usr/bin/env bash
# Installs NVIDIA open kernel driver + Vulkan ICD + llvm-lipo on Ubuntu 24.04 g2-standard-8.
# On Ubuntu 24.04, nvidia-driver-570-open maps to 580-open (observed 580.178.04 + Vulkan 1.4.312).
# Reboot once after this completes so nvidia.ko loads, then verify nvidia-smi and vulkaninfo.
set -Eeuo pipefail

sudo ln -sf bash /bin/sh
sudo apt-get -qq update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ubuntu-drivers-common \
    nvidia-driver-570-open \
    nvidia-utils-570 \
    libvulkan1 \
    vulkan-tools \
    mesa-vulkan-drivers \
    curl \
    jq \
    llvm \
    p7zip-full \
    libfuse2t64 \
    build-essential \
    bubblewrap

LIPO_BIN="$(command -v llvm-lipo-18 || find /usr/lib/llvm-* -path '*/bin/llvm-lipo' 2>/dev/null | head -n1 || true)"
if [[ -n "$LIPO_BIN" ]]; then
    sudo ln -sfn "$LIPO_BIN" /usr/local/bin/llvm-lipo
fi

echo "Reboot required once before nvidia-smi / vulkaninfo detect the NVIDIA L4."
