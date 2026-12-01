#!/usr/bin/env bash
# Builds an iOS app + test targets on Linux using SweetPad 0.1.32 and runs
# XCTest / XCUITest on an arm64 simulator via x86Sim 0.8.1 (CPU or NVIDIA Vulkan GPU).
set -Eeuo pipefail

ulimit -n 65536
if [[ -f "$HOME/.config/sweetpad/linux-env.sh" ]]; then
    # shellcheck disable=SC1091
    source "$HOME/.config/sweetpad/linux-env.sh"
fi

X86="${X86SIM_BIN:-$HOME/.local/bin/x86sim.AppImage}"
REPO_DIR="${REPO_DIR:?Set REPO_DIR}"
APP_PROJECT="${APP_PROJECT:-HelloCloud.xcodeproj}"
APP_SCHEME="${APP_SCHEME:-HelloCloud}"
DERIVED_DATA_DIR="${DERIVED_DATA_DIR:-$HOME/builds/tests}"
OUT_DIR="${OUT_DIR:-$HOME/logs/uitests}"
PHONE_NAME="${PHONE_NAME:-p}"
GPU_MODE="${GPU_MODE:-auto}" # auto (uses discrete GPU when present) or cpu
LM_ENABLE_LINK_GENERATION="${LM_ENABLE_LINK_GENERATION:-NO}"

mkdir -p "$OUT_DIR"

# Do NOT pass CODE_SIGNING_ALLOWED=NO if the app uses Keychain/Security entitlements:
# SweetPad ad-hoc signs simulator binaries with application-identifier when omitted.
# LM_ENABLE_LINK_GENERATION=NO bypasses iOS 26+ AppIntents metadata gaps in SweetPad 0.1.32.
sweetpad -C "$REPO_DIR" test build \
    --project "$APP_PROJECT" \
    --scheme "$APP_SCHEME" \
    --configuration Debug \
    --destination 'generic/platform=iOS Simulator,arch=arm64' \
    --json --non-interactive -- \
    -derivedDataPath "$DERIVED_DATA_DIR" \
    "LM_ENABLE_LINK_GENERATION=${LM_ENABLE_LINK_GENERATION}"

XCTESTRUN="${DERIVED_DATA_DIR}/Build/Products/${APP_SCHEME}-Debug-iphonesimulator.xctestrun"

sim_ready() {
    local check_out line
    check_out="$("$X86" x86sim --phone "$PHONE_NAME" check 2>&1 || true)"
    while IFS= read -r line; do
        case "$line" in
            *"phone ${PHONE_NAME} "*"SpringBoard answers"*) return 0 ;;
        esac
    done <<< "$check_out"
    return 1
}

if ! sim_ready; then
    "$X86" x86sim device create --model "iPhone 17 Pro" "$PHONE_NAME" 2>/dev/null || true
    "$X86" x86sim gpu "$PHONE_NAME" set "$GPU_MODE"
    "$X86" aot --device "$PHONE_NAME" sim start
    "$X86" x86sim --phone "$PHONE_NAME" wait home 300 || true
fi

WAIT_READY_ATTEMPTS="${WAIT_READY_ATTEMPTS:-30}"
WAIT_READY_SLEEP="${WAIT_READY_SLEEP:-5}"
sim_answered=false
for ((i = 1; i <= WAIT_READY_ATTEMPTS; i++)); do
    if sim_ready; then
        sim_answered=true
        echo "Simulator '${PHONE_NAME}' answered (SpringBoard ready, attempt ${i}/${WAIT_READY_ATTEMPTS})."
        break
    fi
    if [[ "$i" -eq $((WAIT_READY_ATTEMPTS / 2)) ]]; then
        echo "Simulator '${PHONE_NAME}' not answering after $((i * WAIT_READY_SLEEP))s; restarting simulator once..."
        "$X86" aot --device "$PHONE_NAME" sim restart >/dev/null 2>&1 || {
            "$X86" aot --device "$PHONE_NAME" sim stop >/dev/null 2>&1 || true
            "$X86" aot --device "$PHONE_NAME" sim start
        }
        "$X86" x86sim --phone "$PHONE_NAME" wait home 300 || true
    else
        sleep "$WAIT_READY_SLEEP"
    fi
done

if [[ "$sim_answered" != "true" ]]; then
    echo "Error: Simulator '${PHONE_NAME}' did not reach 'SpringBoard answers' within $((WAIT_READY_ATTEMPTS * WAIT_READY_SLEEP))s." >&2
    "$X86" x86sim --phone "$PHONE_NAME" check || true
    exit 1
fi

ONLY_ARGS=()
for t in "$@"; do
    ONLY_ARGS+=(--only-testing "$t")
done

export X86SIM_IO_MAX=0
export X86SIM_METAL=all
export MTLVK_LOG=1

"$X86" x86sim --phone "$PHONE_NAME" test \
    --xctestrun "$XCTESTRUN" \
    ${ONLY_ARGS[@]+"${ONLY_ARGS[@]}"} \
    --parallel-testing=NO \
    --default-test-execution-time-allowance 300 \
    --maximum-test-execution-time-allowance 600 \
    --timeout 3600 \
    --xcodebuild test-without-building \
    --out "$OUT_DIR/run" \
    --result-bundle "$OUT_DIR/results.xcresult" \
    --json "$OUT_DIR/results.json" \
    --junit "$OUT_DIR/junit.xml"
