#!/usr/bin/env bash
# Installs SweetPad CLI 0.1.36, x86Sim v0.12.6 (+ ~/.local/bin/x86sim wrapper),
# Darwin SDK bundle, optional CoreSimulator XcodeSystemResources.pkg (zero-.xip),
# Darling setuid runner (+ /home host-path symlink), iOS 27.2 (24B8117), AOT cache,
# XCTest platform files, and optional xtool 2.0.0-beta.2 on Ubuntu 24.04 x86_64.
set -Eeuo pipefail

SWEETPAD_VERSION="${SWEETPAD_VERSION:-0.1.36}"
X86SIM_VERSION="${X86SIM_VERSION:-0.12.6}"
IOS_RUNTIME_BUILD="${IOS_RUNTIME_BUILD:-24B8117}"
INSTALL_XTOOL="${INSTALL_XTOOL:-0}"
XTOOL_VERSION="${XTOOL_VERSION:-2.0.0-beta.2}"
SWIFT_VERSION="${SWIFT_VERSION:-6.4.3}"
SKIP_SWEETPAD_SDK="${SKIP_SWEETPAD_SDK:-0}"
GCS_SDK_BUCKET="${GCS_SDK_BUCKET:-}"

SDK_TARBALL="${SDK_TARBALL:-$HOME/apple-sdk.tar.gz}"
APPLESIM_PKG="${APPLESIM_PKG:-$HOME/XcodeSystemResources.pkg}"
XTOOL_SDK_TARBALL="${XTOOL_SDK_TARBALL:-$HOME/darwin.xtoolsdk.tar.gz}"

normalize_linux_artifact_path() {
    local current="$1"
    local fallback="$2"
    if [[ ! -f "$current" ]] && [[ "$current" == /Users/* || "$current" == /Volumes/* ]] && [[ -f "$fallback" ]]; then
        echo "Warning: ignoring macOS path (${current}); using ${fallback} instead." >&2
        printf '%s\n' "$fallback"
    else
        printf '%s\n' "$current"
    fi
}

hydrate_from_gcs_if_missing() {
    local target="$1"
    local fetch_sha="${2:-0}"
    if [[ -f "$target" ]] || [[ -z "$GCS_SDK_BUCKET" ]] || ! command -v gcloud >/dev/null 2>&1; then
        return 0
    fi
    local base bucket_prefix
    base="$(basename "$target")"
    bucket_prefix="${GCS_SDK_BUCKET%/}"
    mkdir -p "$(dirname "$target")"
    echo "Hydrating ${base} from ${bucket_prefix}/..."
    if gcloud storage cp "${bucket_prefix}/${base}" "$target"; then
        if [[ "$fetch_sha" -eq 1 ]]; then
            gcloud storage cp "${bucket_prefix}/${base}.sha256" "${target}.sha256" 2>/dev/null || true
        fi
    else
        echo "Note: could not hydrate ${base} from ${bucket_prefix}/ (check VM GCS scope/permissions)." >&2
    fi
}

verify_sha256_if_present() {
    local file="$1"
    if [[ -f "${file}.sha256" ]]; then
        (cd "$(dirname "$file")" && sha256sum -c "$(basename "${file}.sha256")")
    fi
}

ensure_darling_root_symlinks() {
    local darling_root="$1"
    local use_sudo="${2:-0}"
    if [[ ! -d "$darling_root" ]]; then
        return 0
    fi
    # Mirror x86Sim's dev/macos.rs link_roots helper for missing top-level host user paths
    # (e.g. /home -> /Volumes/SystemRoot/home) so #filePath test fixtures resolve inside
    # Darling while preserving real Linux paths in DWARF, coverage, results.json, and .xcresult.
    local top name link_path target
    for top in /home /srv /mnt /media /data /workspaces /projects; do
        [[ -d "$top" ]] || continue
        name="${top#/}"
        link_path="${darling_root}/${name}"
        target="/Volumes/SystemRoot/${name}"
        if [[ -L "$link_path" ]] && [[ "$(readlink "$link_path")" == "$target" ]]; then
            continue
        fi
        if [[ -d "$link_path" ]] && [[ ! -L "$link_path" ]]; then
            if [[ -z "$(ls -A "$link_path" 2>/dev/null)" ]]; then
                if [[ "$use_sudo" -eq 1 ]]; then
                    sudo rmdir "$link_path"
                    sudo ln -sfn "$target" "$link_path"
                else
                    rmdir "$link_path"
                    ln -sfn "$target" "$link_path"
                fi
            else
                echo "Warning: ${link_path} is a non-empty directory; skipping ${top} -> ${target} symlink." >&2
            fi
            continue
        fi
        if [[ ! -e "$link_path" ]] || [[ -L "$link_path" ]]; then
            if [[ "$use_sudo" -eq 1 ]]; then
                sudo ln -sfn "$target" "$link_path"
            else
                ln -sfn "$target" "$link_path"
            fi
        fi
    done
}

SDK_TARBALL="$(normalize_linux_artifact_path "$SDK_TARBALL" "$HOME/apple-sdk.tar.gz")"
APPLESIM_PKG="$(normalize_linux_artifact_path "$APPLESIM_PKG" "$HOME/XcodeSystemResources.pkg")"
XTOOL_SDK_TARBALL="$(normalize_linux_artifact_path "$XTOOL_SDK_TARBALL" "$HOME/darwin.xtoolsdk.tar.gz")"

if [[ "$SKIP_SWEETPAD_SDK" != "1" ]]; then
    hydrate_from_gcs_if_missing "$SDK_TARBALL" 1
    [[ -f "$SDK_TARBALL" ]] || {
        echo "Error: SDK tarball not found at SDK_TARBALL=${SDK_TARBALL} (run scripts/mac-prep.sh on macOS or set SKIP_SWEETPAD_SDK=1)" >&2
        exit 1
    }
fi
hydrate_from_gcs_if_missing "$APPLESIM_PKG" 1
if [[ "$INSTALL_XTOOL" == "1" ]]; then
    hydrate_from_gcs_if_missing "$XTOOL_SDK_TARBALL" 1
fi

WORK="$HOME/lab-tools"
mkdir -p "$WORK" "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"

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
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${WORK}/${DEB_NAME}" libfuse2t64 llvm p7zip-full curl bubblewrap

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

# Always route `x86sim <cmd>` through the `x86sim` entrypoint so AppImage AppRun never
# falls back to `x86sim open` on subcommands such as `pool`, `test`, or `ctl`.
cat <<'EOF' > "$HOME/.local/bin/x86sim"
#!/usr/bin/env bash
exec "$HOME/.local/bin/x86sim.AppImage" x86sim "$@"
EOF
chmod +x "$HOME/.local/bin/x86sim"

if [[ "$SKIP_SWEETPAD_SDK" != "1" ]]; then
    echo "=== 3. Install SweetPad SDK (requires ${SDK_TARBALL} and ${SDK_TARBALL}.sha256) ==="
    sweetpad setup --sdk "$SDK_TARBALL" --install-system-packages --non-interactive --json
    if [[ -f "$HOME/.config/sweetpad/linux-env.sh" ]]; then
        # shellcheck disable=SC1091
        source "$HOME/.config/sweetpad/linux-env.sh"
    fi
else
    echo "=== 3. Skipping SweetPad SDK setup (SKIP_SWEETPAD_SDK=1) ==="
fi

echo "=== 4. Install Darling, CoreSimulator parts, iOS ${IOS_RUNTIME_BUILD} runtime, XCTest platform, and AOT cache ==="
"$X86" x86sim version >/dev/null 2>&1 || true
APP_DIR="$HOME/.local/share/x86sim/app/${X86SIM_VERSION}"
if [[ ! -f "${APP_DIR}/DARLING_ID" ]]; then
    "$X86" x86sim check >/dev/null 2>&1 || true
fi
if [[ ! -f "${APP_DIR}/DARLING_ID" ]]; then
    "$X86" aot setup check >/dev/null 2>&1 || true
fi

if [[ -f "${APP_DIR}/DARLING_ID" ]]; then
    DARLING_ID="$(tr -d '[:space:]' < "${APP_DIR}/DARLING_ID")"
    DARLING_TARGET="/opt/x86sim/darling-${DARLING_ID}/bin/darling"
    if [[ ! -u "$DARLING_TARGET" ]] || [[ ! -u /opt/x86sim/darling/bin/darling ]]; then
        # GCE Ubuntu images set kernel.apparmor_restrict_unprivileged_userns=1 and lack pkexec;
        # stage Darling as current user, then invoke install-helper.sh via sudo.
        "$X86" aot setup install-darling || true
        sudo sh "${APP_DIR}/install-helper.sh" \
            install "$HOME/.cache/x86sim/darling-stage" "$DARLING_ID"
    fi
    test -u /opt/x86sim/darling/bin/darling
    # Workaround for #filePath test fixtures compiled on Linux (/home/...) running inside Darling (/Volumes/SystemRoot/home/...).
    ensure_darling_root_symlinks "/opt/x86sim/darling/libexec/darling" 1
    ensure_darling_root_symlinks "${APP_DIR}/darling/libexec/darling" 0
    for existing_prefix in "$HOME/.cache/x86sim"/a64prefix*; do
        if [[ -d "$existing_prefix" ]]; then
            ensure_darling_root_symlinks "$existing_prefix" 0
        fi
    done
fi

# Zero-.xip CoreSimulator ingestion (XcodeSystemResources.pkg from Xcode.app via scripts/mac-prep.sh).
if [[ -f "$APPLESIM_PKG" ]]; then
    verify_sha256_if_present "$APPLESIM_PKG"
    APPLESIM_STAMP="$HOME/.local/share/x86sim/applesim/stamp.json"
    if [[ ! -f "$APPLESIM_STAMP" ]] || [[ "$APPLESIM_PKG" -nt "$APPLESIM_STAMP" ]]; then
        echo "=== Installing CoreSimulator parts from ${APPLESIM_PKG} (zero .xip) ==="
        "$X86" x86sim ctl xip applesim "$APPLESIM_PKG"
    fi
fi

"$X86" x86sim check >/dev/null 2>&1 || true
"$X86" aot setup check >/dev/null 2>&1 || true

if ! compgen -G "$HOME/.local/share/x86sim/runtimes/ios-*-${IOS_RUNTIME_BUILD}-arm64/extracted/Library/Developer/CoreSimulator/Profiles/Runtimes" >/dev/null && \
   ! compgen -G "$HOME/.local/share/x86sim/runtimes/ios-*-${IOS_RUNTIME_BUILD}-arm64/RuntimeRoot" >/dev/null; then
    "$X86" x86sim runtime fetch "$IOS_RUNTIME_BUILD"
fi
if [[ -d "$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms" ]]; then
    "$X86" x86sim test fetch-platform ios --platform "$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms"
fi
"$X86" x86sim aot --jc "$HOME/.cache/x86sim/jc-${IOS_RUNTIME_BUILD}" build
"$X86" x86sim check || true

if [[ "$INSTALL_XTOOL" == "1" ]]; then
    echo "=== 5. Optional Track A: Install Swift 6.4 (if absent), xtool ${XTOOL_VERSION}, and darwin.xtoolsdk ==="
    if ! command -v swift >/dev/null 2>&1; then
        EXISTING_SWIFT_BIN="$(find "$HOME/swift" "$HOME/.local/share/x86sim-dev" -maxdepth 5 -path '*/usr/bin/swift' -type f 2>/dev/null | head -n 1 || true)"
        if [[ -n "$EXISTING_SWIFT_BIN" ]]; then
            EXISTING_SWIFT_DIR="$(dirname "$EXISTING_SWIFT_BIN")"
            export PATH="${EXISTING_SWIFT_DIR}:$PATH"
        fi
    fi

    if ! command -v swift >/dev/null 2>&1; then
        echo "Installing Swift ${SWIFT_VERSION} toolchain for Ubuntu 24.04..."
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
            binutils git gnupg2 libc6-dev libcurl4-openssl-dev libedit2 libgcc-13-dev \
            libpython3-dev libsqlite3-0 libstdc++-13-dev libxml2-dev libz3-dev \
            pkg-config tzdata unzip zlib1g-dev
        SWIFT_ARCHIVE="swift-${SWIFT_VERSION}-RELEASE-ubuntu24.04.tar.gz"
        SWIFT_URL="https://download.swift.org/swift-${SWIFT_VERSION}-release/ubuntu2404/swift-${SWIFT_VERSION}-RELEASE/${SWIFT_ARCHIVE}"
        curl -fSL -o "${WORK}/${SWIFT_ARCHIVE}" "$SWIFT_URL"
        mkdir -p "$HOME/swift"
        tar -xzf "${WORK}/${SWIFT_ARCHIVE}" -C "$HOME/swift"
        SWIFT_USR_BIN="$HOME/swift/swift-${SWIFT_VERSION}-RELEASE-ubuntu24.04/usr/bin"
        if [[ ! -d "$SWIFT_USR_BIN" ]]; then
            SWIFT_USR_BIN="$(find "$HOME/swift" -maxdepth 3 -path "*/swift-${SWIFT_VERSION}-RELEASE*/usr/bin" -type d | head -n 1)"
        fi
        ln -sfn "${SWIFT_USR_BIN}/swift" "$HOME/.local/bin/swift"
        ln -sfn "${SWIFT_USR_BIN}/swiftc" "$HOME/.local/bin/swiftc"
        mkdir -p "$HOME/.config/xtool"
        # shellcheck disable=SC2016
        printf 'export PATH="%s:$PATH"\n' "$SWIFT_USR_BIN" > "$HOME/.config/xtool/linux-env.sh"
        if [[ -f "$HOME/.bashrc" ]] && ! grep -qF "$SWIFT_USR_BIN" "$HOME/.bashrc" 2>/dev/null; then
            # shellcheck disable=SC2016
            printf '\nexport PATH="%s:$PATH"\n' "$SWIFT_USR_BIN" >> "$HOME/.bashrc"
        fi
        export PATH="${SWIFT_USR_BIN}:$PATH"
    else
        echo "Swift already installed: $(swift --version | head -n 1)"
    fi

    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y usbmuxd libimobiledevice-utils || true

    XTOOL_ARCH="$(uname -m)"
    XTOOL_AI="xtool-${XTOOL_VERSION}-${XTOOL_ARCH}.AppImage"
    XTOOL_URL="https://github.com/xtool-org/xtool/releases/download/${XTOOL_VERSION}/xtool-${XTOOL_ARCH}.AppImage"
    curl -fSL -o "${WORK}/${XTOOL_AI}" "$XTOOL_URL"
    chmod +x "${WORK}/${XTOOL_AI}"
    ln -sfn "${WORK}/${XTOOL_AI}" "$HOME/.local/bin/xtool"
    "$HOME/.local/bin/xtool" --help >/dev/null

    if [[ -f "$XTOOL_SDK_TARBALL" ]]; then
        verify_sha256_if_present "$XTOOL_SDK_TARBALL"
        XTOOL_UNPACK="${WORK}/xtoolsdk-unpack"
        rm -rf "$XTOOL_UNPACK"
        mkdir -p "$XTOOL_UNPACK"
        tar -xzf "$XTOOL_SDK_TARBALL" -C "$XTOOL_UNPACK"
        XTOOL_SDK_DIR="$(find "$XTOOL_UNPACK" -maxdepth 2 -name 'darwin.xtoolsdk' -type d | head -n 1 || true)"
        [[ -n "$XTOOL_SDK_DIR" ]] || {
            echo "Error: darwin.xtoolsdk directory not found inside ${XTOOL_SDK_TARBALL}" >&2
            exit 1
        }
        "$HOME/.local/bin/xtool" sdk install "$XTOOL_SDK_DIR"
        rm -rf "$XTOOL_UNPACK"
    else
        echo "Note: XTOOL_SDK_TARBALL not found at ${XTOOL_SDK_TARBALL}; run 'scripts/mac-prep.sh --with-xtool' on macOS and copy darwin.xtoolsdk.tar.gz to finish xtool SDK setup."
    fi
fi
