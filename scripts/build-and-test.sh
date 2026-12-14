#!/usr/bin/env bash
# Builds an iOS app + test targets on Linux (SweetPad 0.1.36, x86sim tool xcodebuild,
# or xtool 2.0.0-beta.2) and runs XCTest / XCUITest on an arm64 simulator via x86Sim v0.12.6.
set -Eeuo pipefail

ulimit -n 65536
export PATH="$HOME/.local/bin:$PATH"
if [[ -f "$HOME/.config/sweetpad/linux-env.sh" ]]; then
    # shellcheck disable=SC1091
    source "$HOME/.config/sweetpad/linux-env.sh"
fi

if [[ -n "${X86SIM_BIN:-}" ]]; then
    X86="$X86SIM_BIN"
elif [[ -x "$HOME/.local/bin/x86sim" ]]; then
    X86="$HOME/.local/bin/x86sim"
else
    X86="$HOME/.local/bin/x86sim.AppImage"
fi

run_x86sim() {
    if [[ "$(basename "$X86")" == *.AppImage ]]; then
        "$X86" x86sim "$@"
    else
        "$X86" "$@"
    fi
}

REPO_DIR="${REPO_DIR:?Set REPO_DIR}"
APP_PROJECT="${APP_PROJECT:-HelloCloud.xcodeproj}"
APP_WORKSPACE="${APP_WORKSPACE:-}"
APP_SCHEME="${APP_SCHEME:-HelloCloud}"
DERIVED_DATA_DIR="${DERIVED_DATA_DIR:-$HOME/builds/tests}"
OUT_DIR="${OUT_DIR:-$HOME/logs/uitests}"
PHONE_NAME="${PHONE_NAME:-p}"
DEVICE_MODEL="${DEVICE_MODEL:-iPhone 17 Pro}"
GPU_MODE="${GPU_MODE:-auto}" # auto (uses discrete GPU when present) or cpu
BUILD_BACKEND="${BUILD_BACKEND:-sweetpad}" # sweetpad | x86sim-xcodebuild | xtool
LM_ENABLE_LINK_GENERATION="${LM_ENABLE_LINK_GENERATION:-NO}"
SKIP_TESTING="${SKIP_TESTING:-}"
STAGE="${STAGE:-all}" # all | build (stop after build) | sim (boot simulator only) | test (skip build)

mkdir -p "$OUT_DIR"

case "$STAGE" in
    all | build | sim | test) ;;
    *)
        echo "Error: unsupported STAGE=${STAGE} (expected: all | build | sim | test)" >&2
        exit 1
        ;;
esac

BUILD_SETTINGS=("LM_ENABLE_LINK_GENERATION=${LM_ENABLE_LINK_GENERATION}")

build_app() {
    case "$BUILD_BACKEND" in
        sweetpad)
            CONTAINER_ARGS=(--project "$APP_PROJECT")
            if [[ -n "$APP_WORKSPACE" ]]; then
                CONTAINER_ARGS=(--workspace "$APP_WORKSPACE")
            fi
            # Do NOT pass CODE_SIGNING_ALLOWED=NO if the app uses Keychain/Security entitlements:
            # SweetPad ad-hoc signs simulator binaries with application-identifier when omitted.
            sweetpad -C "$REPO_DIR" test build \
                "${CONTAINER_ARGS[@]}" \
                --scheme "$APP_SCHEME" \
                --configuration Debug \
                --destination 'generic/platform=iOS Simulator,arch=arm64' \
                --json --non-interactive -- \
                -derivedDataPath "$DERIVED_DATA_DIR" \
                "${BUILD_SETTINGS[@]}"
            ;;
        x86sim-xcodebuild)
            CONTAINER_ARGS=(-project "$APP_PROJECT")
            if [[ -n "$APP_WORKSPACE" ]]; then
                CONTAINER_ARGS=(-workspace "$APP_WORKSPACE")
            fi
            (
                cd "$REPO_DIR"
                run_x86sim tool xcodebuild \
                    "${CONTAINER_ARGS[@]}" \
                    -scheme "$APP_SCHEME" \
                    -configuration Debug \
                    -destination 'generic/platform=iOS Simulator' \
                    -derivedDataPath "$DERIVED_DATA_DIR" \
                    build-for-testing \
                    "${BUILD_SETTINGS[@]}"
            )
            ;;
        xtool)
            XTOOL_BIN="${XTOOL_BIN:-$(command -v xtool || echo "$HOME/.local/bin/xtool")}"
            [[ -x "$XTOOL_BIN" ]] || {
                echo "Error: xtool binary not found (run setup-sweetpad-x86sim.sh with INSTALL_XTOOL=1)" >&2
                exit 1
            }
            if [[ -f "${REPO_DIR}/xtool.yml" ]]; then
                (cd "$REPO_DIR" && "$XTOOL_BIN" dev build --triple arm64-apple-ios-simulator)
            fi
            ;;
        *)
            echo "Error: unsupported BUILD_BACKEND=${BUILD_BACKEND} (expected: sweetpad | x86sim-xcodebuild | xtool)" >&2
            exit 1
            ;;
    esac
}

if [[ "$STAGE" == "all" || "$STAGE" == "build" ]]; then
    build_app
fi
if [[ "$STAGE" == "build" ]]; then
    exit 0
fi

sim_ready() {
    local check_out line
    check_out="$(run_x86sim --phone "$PHONE_NAME" check 2>&1 || true)"
    while IFS= read -r line; do
        case "$line" in
            *"phone ${PHONE_NAME} "*"SpringBoard answers"*) return 0 ;;
        esac
    done <<< "$check_out"
    return 1
}

if ! sim_ready; then
    run_x86sim device create --model "$DEVICE_MODEL" "$PHONE_NAME" 2>/dev/null || true
    run_x86sim gpu "$PHONE_NAME" set "$GPU_MODE"
    run_x86sim aot --device "$PHONE_NAME" sim start
    run_x86sim --phone "$PHONE_NAME" wait home 300 || true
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
        run_x86sim aot --device "$PHONE_NAME" sim restart >/dev/null 2>&1 || {
            run_x86sim aot --device "$PHONE_NAME" sim stop >/dev/null 2>&1 || true
            run_x86sim aot --device "$PHONE_NAME" sim start
        }
        run_x86sim --phone "$PHONE_NAME" wait home 300 || true
    else
        sleep "$WAIT_READY_SLEEP"
    fi
done

if [[ "$sim_answered" != "true" ]]; then
    echo "Error: Simulator '${PHONE_NAME}' did not reach 'SpringBoard answers' within $((WAIT_READY_ATTEMPTS * WAIT_READY_SLEEP))s." >&2
    run_x86sim --phone "$PHONE_NAME" check || true
    exit 1
fi

if [[ "$STAGE" == "sim" ]]; then
    exit 0
fi

ONLY_ARGS=()
for t in "$@"; do
    ONLY_ARGS+=(--only-testing "$t")
done

SKIP_ARGS=()
if [[ -n "$SKIP_TESTING" ]]; then
    for s in $SKIP_TESTING; do
        SKIP_ARGS+=(--skip-testing "$s")
    done
fi

export X86SIM_IO_MAX=0
export X86SIM_METAL=all
export MTLVK_LOG=1

if [[ "$BUILD_BACKEND" == "xtool" ]]; then
    if [[ -d "${REPO_DIR}/Tests" ]] || [[ "${XTOOL_RUN_TESTS:-0}" == "1" ]]; then
        run_x86sim --phone "$PHONE_NAME" test \
            --spm "$REPO_DIR" \
            ${ONLY_ARGS[@]+"${ONLY_ARGS[@]}"} \
            ${SKIP_ARGS[@]+"${SKIP_ARGS[@]}"} \
            --out "$OUT_DIR/run" \
            --result-bundle "$OUT_DIR/results.xcresult" \
            --json "$OUT_DIR/results.json" \
            --junit "$OUT_DIR/junit.xml"
    else
        BUILT_APP="$(find "$REPO_DIR" -maxdepth 4 -name '*.app' -type d 2>/dev/null | head -n 1 || true)"
        [[ -n "$BUILT_APP" ]] || {
            echo "Error: no Tests/ directory and no built .app found in ${REPO_DIR}" >&2
            exit 1
        }
        run_x86sim --phone "$PHONE_NAME" install "$BUILT_APP"
        echo "Installed ${BUILT_APP} on simulator '${PHONE_NAME}'."
    fi
else
    XCTESTRUN="${DERIVED_DATA_DIR}/Build/Products/${APP_SCHEME}-Debug-iphonesimulator.xctestrun"
    if [[ ! -f "$XCTESTRUN" ]]; then
        XCTESTRUN="$(find "${DERIVED_DATA_DIR}/Build/Products" -maxdepth 1 -name "${APP_SCHEME}*.xctestrun" 2>/dev/null | head -n 1 || true)"
    fi
    [[ -n "$XCTESTRUN" ]] && [[ -f "$XCTESTRUN" ]] || {
        echo "Error: .xctestrun not found under ${DERIVED_DATA_DIR}/Build/Products" >&2
        exit 1
    }

    run_x86sim --phone "$PHONE_NAME" test \
        --xctestrun "$XCTESTRUN" \
        ${ONLY_ARGS[@]+"${ONLY_ARGS[@]}"} \
        ${SKIP_ARGS[@]+"${SKIP_ARGS[@]}"} \
        --out "$OUT_DIR/run" \
        --result-bundle "$OUT_DIR/results.xcresult" \
        --json "$OUT_DIR/results.json" \
        --junit "$OUT_DIR/junit.xml"
fi
