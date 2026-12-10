#!/usr/bin/env bash
# One-time macOS prep script (zero Apple ID login, zero 10+ GB Xcode.xip download).
# Exports apple-sdk.tar.gz + .sha256 (sweetpad sdk export), copies XcodeSystemResources.pkg
# (162 MB CoreSimulator payload for x86Sim v0.12.6), and optionally builds darwin.xtoolsdk.tar.gz,
# compiles .rkassets -> .reality, and uploads the bundle to a private GCS bucket.
# Compatible with macOS stock /bin/bash 3.2+.
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: mac-prep.sh [OPTIONS]

Options:
  --xcode PATH               Path to Xcode.app (defaults to $XCODE_APP or xcode-select -p)
  --out-dir DIR              Output directory for artifacts (default: $MAC_PREP_OUT_DIR or $HOME)
  --with-xtool               Also build darwin.xtoolsdk.tar.gz + .sha256 using xtool
  --xtool-bin PATH           Path to xtool CLI (must not be Contents/MacOS/xtool GUI binary)
  --rkassets PATH            Optional .rkassets directory to compile via xcrun realitytool compile
  --reality-out PATH         Output .reality path (default: <out-dir>/<name>.reality)
  --reality-platform PLAT    realitytool platform (default: iphonesimulator)
  --deployment-target VER    realitytool deployment target (default: 26.0)
  --gcs-bucket gs://BUCKET   Optional private GCS bucket/prefix to upload prepared artifacts
  --no-gcs                   Skip GCS upload even if GCS_SDK_BUCKET is set in environment
  --skip-sweetpad            Skip sweetpad sdk export (e.g. when refreshing only .reality or xtool SDK)
  -h, --help                 Show this help message
EOF
}

resolve_xcode_app() {
    if [[ -n "${XCODE_APP:-}" ]]; then
        printf '%s\n' "$XCODE_APP"
        return 0
    fi
    if command -v xcode-select >/dev/null 2>&1; then
        local dev_dir
        dev_dir="$(xcode-select -p 2>/dev/null || true)"
        case "$dev_dir" in
            *.app/Contents/Developer)
                printf '%s\n' "${dev_dir%/Contents/Developer}"
                return 0
                ;;
        esac
    fi
    printf '%s\n' "/Applications/Xcode.app"
}

write_sha256() {
    local file="$1"
    local dir base sum
    dir="$(dirname "$file")"
    base="$(basename "$file")"
    if command -v sha256sum >/dev/null 2>&1; then
        (cd "$dir" && sha256sum "$base" > "${base}.sha256")
    else
        sum="$(shasum -a 256 "$file" | awk '{print $1}')"
        printf '%s  %s\n' "$sum" "$base" > "${file}.sha256"
    fi
}

resolve_xtool_cli() {
    local candidate="${1:-}"
    if [[ -z "$candidate" ]]; then
        if [[ -x "/Applications/xtool.app/Contents/Resources/bin/xtool" ]]; then
            candidate="/Applications/xtool.app/Contents/Resources/bin/xtool"
        elif [[ -x "$HOME/Applications/xtool.app/Contents/Resources/bin/xtool" ]]; then
            candidate="$HOME/Applications/xtool.app/Contents/Resources/bin/xtool"
        elif command -v xtool >/dev/null 2>&1; then
            candidate="$(command -v xtool)"
        fi
    fi
    case "$candidate" in
        */Contents/MacOS/xtool)
            echo "Error: refusing GUI launcher '$candidate'; pass xtool.app/Contents/Resources/bin/xtool with XTL_CLI=1 instead." >&2
            exit 1
            ;;
    esac
    if [[ -z "$candidate" ]] || [[ ! -x "$candidate" ]]; then
        echo "Error: xtool CLI not found. Install xtool.app or pass --xtool-bin /Applications/xtool.app/Contents/Resources/bin/xtool" >&2
        exit 1
    fi
    printf '%s\n' "$candidate"
}

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: mac-prep.sh must be run on macOS." >&2
    exit 1
fi

XCODE_ARG=""
OUT_DIR_ARG=""
WITH_XTOOL=0
XTOOL_BIN_ARG="${XTOOL_CLI_BIN:-}"
RKASSETS_PATH=""
REALITY_OUT=""
REALITY_PLATFORM="${REALITY_PLATFORM:-iphonesimulator}"
REALITY_DEPLOYMENT_TARGET="${REALITY_DEPLOYMENT_TARGET:-26.0}"
GCS_BUCKET="${GCS_SDK_BUCKET:-}"
NO_GCS=0
SKIP_SWEETPAD=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --xcode)
            XCODE_ARG="${2:?--xcode requires a path}"
            shift 2
            ;;
        --out-dir)
            OUT_DIR_ARG="${2:?--out-dir requires a directory}"
            shift 2
            ;;
        --with-xtool)
            WITH_XTOOL=1
            shift
            ;;
        --xtool-bin)
            XTOOL_BIN_ARG="${2:?--xtool-bin requires a path}"
            shift 2
            ;;
        --rkassets)
            RKASSETS_PATH="${2:?--rkassets requires a path}"
            shift 2
            ;;
        --reality-out)
            REALITY_OUT="${2:?--reality-out requires a path}"
            shift 2
            ;;
        --reality-platform)
            REALITY_PLATFORM="${2:?--reality-platform requires a platform}"
            shift 2
            ;;
        --deployment-target)
            REALITY_DEPLOYMENT_TARGET="${2:?--deployment-target requires a version}"
            shift 2
            ;;
        --gcs-bucket)
            GCS_BUCKET="${2:?--gcs-bucket requires gs://...}"
            shift 2
            ;;
        --no-gcs)
            NO_GCS=1
            shift
            ;;
        --skip-sweetpad)
            SKIP_SWEETPAD=1
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [[ -n "$XCODE_ARG" ]]; then
    XCODE_APP="$XCODE_ARG"
else
    XCODE_APP="$(resolve_xcode_app)"
fi

[[ -d "${XCODE_APP}/Contents/Developer" ]] || {
    echo "Error: valid Xcode.app not found at XCODE_APP=${XCODE_APP}" >&2
    exit 1
}

OUT_DIR="${OUT_DIR_ARG:-${MAC_PREP_OUT_DIR:-$HOME}}"
mkdir -p "$OUT_DIR"

if [[ -n "$OUT_DIR_ARG" ]]; then
    SDK_OUT="${OUT_DIR}/apple-sdk.tar.gz"
    PKG_OUT="${OUT_DIR}/XcodeSystemResources.pkg"
    XTOOL_SDK_OUT="${OUT_DIR}/darwin.xtoolsdk.tar.gz"
else
    SDK_OUT="${SDK_TARBALL:-${OUT_DIR}/apple-sdk.tar.gz}"
    PKG_OUT="${APPLESIM_PKG:-${OUT_DIR}/XcodeSystemResources.pkg}"
    XTOOL_SDK_OUT="${XTOOL_SDK_TARBALL:-${OUT_DIR}/darwin.xtoolsdk.tar.gz}"
fi

export COPYFILE_DISABLE=1
UPLOAD_FILES=()

# Preflight all inputs before modifying any output files.
PKG_SRC="${XCODE_APP}/Contents/Resources/Packages/XcodeSystemResources.pkg"
[[ -f "$PKG_SRC" ]] || {
    echo "Error: XcodeSystemResources.pkg not found at ${PKG_SRC}" >&2
    exit 1
}
if [[ "$SKIP_SWEETPAD" -eq 0 ]]; then
    command -v sweetpad >/dev/null 2>&1 || {
        echo "Error: sweetpad CLI not found. Install via: brew install sweetpad-dev/tap/sweetpad" >&2
        exit 1
    }
fi
XTOOL_CLI=""
if [[ "$WITH_XTOOL" -eq 1 ]]; then
    XTOOL_CLI="$(resolve_xtool_cli "$XTOOL_BIN_ARG")"
fi
if [[ -n "$RKASSETS_PATH" ]] && [[ ! -e "$RKASSETS_PATH" ]]; then
    echo "Error: .rkassets path not found: ${RKASSETS_PATH}" >&2
    exit 1
fi
if [[ "$NO_GCS" -eq 0 ]] && [[ -n "$GCS_BUCKET" ]]; then
    command -v gcloud >/dev/null 2>&1 || {
        echo "Error: gcloud CLI not found for --gcs-bucket upload." >&2
        exit 1
    }
    case "$GCS_BUCKET" in
        gs://*) ;;
        *)
            echo "Error: --gcs-bucket must start with gs:// (got: ${GCS_BUCKET})" >&2
            exit 1
            ;;
    esac
fi

echo "=== 0. Source Xcode: ${XCODE_APP} ==="

if [[ "$SKIP_SWEETPAD" -eq 0 ]]; then
    echo "=== 1. Exporting SweetPad Darwin SDK -> ${SDK_OUT} ==="
    mkdir -p "$(dirname "$SDK_OUT")"
    rm -f "$SDK_OUT" "${SDK_OUT}.sha256"
    sweetpad sdk export --xcode "$XCODE_APP" --output-file "$SDK_OUT"
    if [[ ! -f "${SDK_OUT}.sha256" ]]; then
        write_sha256 "$SDK_OUT"
    fi
    UPLOAD_FILES+=("$SDK_OUT" "${SDK_OUT}.sha256")
else
    echo "=== 1. Skipping sweetpad sdk export (--skip-sweetpad) ==="
fi

echo "=== 2. Copying XcodeSystemResources.pkg (CoreSimulator zero-.xip payload) ==="
mkdir -p "$(dirname "$PKG_OUT")"
cp "$PKG_SRC" "${PKG_OUT}.tmp"
mv -f "${PKG_OUT}.tmp" "$PKG_OUT"
write_sha256 "$PKG_OUT"
UPLOAD_FILES+=("$PKG_OUT" "${PKG_OUT}.sha256")

if [[ "$WITH_XTOOL" -eq 1 ]]; then
    echo "=== 3. Building xtool darwin.xtoolsdk.tar.gz ==="
    TMP_XTOOL_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mac-prep-xtool.XXXXXX")"
    trap 'rm -rf "$TMP_XTOOL_DIR"' EXIT
    XTL_CLI=1 "$XTOOL_CLI" sdk build "$XCODE_APP" "$TMP_XTOOL_DIR" --arch x86_64
    [[ -d "${TMP_XTOOL_DIR}/darwin.xtoolsdk" ]] || {
        echo "Error: expected ${TMP_XTOOL_DIR}/darwin.xtoolsdk was not created" >&2
        exit 1
    }
    mkdir -p "$(dirname "$XTOOL_SDK_OUT")"
    tar --no-xattrs -C "$TMP_XTOOL_DIR" -czf "${XTOOL_SDK_OUT}.tmp" darwin.xtoolsdk
    mv -f "${XTOOL_SDK_OUT}.tmp" "$XTOOL_SDK_OUT"
    write_sha256 "$XTOOL_SDK_OUT"
    rm -rf "$TMP_XTOOL_DIR"
    trap - EXIT
    UPLOAD_FILES+=("$XTOOL_SDK_OUT" "${XTOOL_SDK_OUT}.sha256")
fi

if [[ -n "$RKASSETS_PATH" ]]; then
    echo "=== 4. Compiling Reality Composer Pro .rkassets -> .reality ==="
    if [[ -z "$REALITY_OUT" ]]; then
        rk_base="$(basename "${RKASSETS_PATH%/}")"
        REALITY_OUT="${OUT_DIR}/${rk_base%.rkassets}.reality"
    fi
    mkdir -p "$(dirname "$REALITY_OUT")"
    DEVELOPER_DIR="${XCODE_APP}/Contents/Developer" xcrun realitytool compile \
        --output-reality "$REALITY_OUT" \
        --platform "$REALITY_PLATFORM" \
        --deployment-target "$REALITY_DEPLOYMENT_TARGET" \
        "$RKASSETS_PATH"
    write_sha256 "$REALITY_OUT"
    UPLOAD_FILES+=("$REALITY_OUT" "${REALITY_OUT}.sha256")
fi

if [[ "$NO_GCS" -eq 0 ]] && [[ -n "$GCS_BUCKET" ]]; then
    echo "=== 5. Uploading bundle to private GCS bucket (${GCS_BUCKET}) ==="
    GCS_DEST="${GCS_BUCKET%/}/"
    gcloud storage cp ${UPLOAD_FILES[@]+"${UPLOAD_FILES[@]}"} "$GCS_DEST"
fi

echo "=== mac-prep complete ==="
for f in ${UPLOAD_FILES[@]+"${UPLOAD_FILES[@]}"}; do
    ls -lh "$f"
done
