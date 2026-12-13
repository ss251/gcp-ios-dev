#!/usr/bin/env bash
# Runs on a lane VM (called by lane.sh): lane-remote.sh <lane> prep|build|test|walk [args...]
# Layout: ~/lanes/<lane>/{src,dd,out,lane.env}. Logs and artifacts land in ~/lanes/<lane>/out.
set -Eeuo pipefail

LANE="${1:?lane}"
STEP="${2:?step: prep|build|test|walk}"
shift 2

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
LANE_DIR="$HOME/lanes/${LANE}"
if [[ -f "$LANE_DIR/lane.env" ]]; then
    # shellcheck disable=SC1091
    source "$LANE_DIR/lane.env"
fi

ulimit -n 65536
export PATH="$HOME/.local/bin:$PATH"

export REPO_DIR="${REPO_DIR:-$LANE_DIR/src}"
export DERIVED_DATA_DIR="${DERIVED_DATA_DIR:-$LANE_DIR/dd}"
export OUT_DIR="${OUT_DIR:-$LANE_DIR/out}"
export BUILD_BACKEND="${BUILD_BACKEND:-x86sim-xcodebuild}"
export LM_ENABLE_LINK_GENERATION="${LM_ENABLE_LINK_GENERATION:-NO}"
export GPU_MODE="${GPU_MODE:-cpu}"
export PHONE_NAME="${PHONE_NAME:-p}"
export APP_PROJECT="${APP_PROJECT:-MagicCabinet.xcodeproj}"
export APP_WORKSPACE="${APP_WORKSPACE:-}"
export APP_SCHEME="${APP_SCHEME:-MagicCabinet}"
BUNDLE_ID="${BUNDLE_ID:-}"
LANE_LAUNCH_ARGS="${LANE_LAUNCH_ARGS:--mc-api-dev}"
WALK_SETTLE_SECS="${WALK_SETTLE_SECS:-150}"
WALK_SEED_CMD="${WALK_SEED_CMD:-}"
TEST_ONLY="${TEST_ONLY:-}"

mkdir -p "$LANE_DIR/out" "$DERIVED_DATA_DIR"

if [[ -n "${X86SIM_BIN:-}" ]]; then
    X86="$X86SIM_BIN"
else
    X86="$HOME/.local/bin/x86sim"
fi
x86() { "$X86" "$@"; }

timed() {
    local label="$1" start end rc=0
    shift
    start=$(date +%s)
    "$@" || rc=$?
    end=$(date +%s)
    printf '%s rc=%s seconds=%s\n' "$label" "$rc" "$((end - start))" | tee -a "$LANE_DIR/out/timings.txt"
    return "$rc"
}

step_prep() {
    [[ -d "$REPO_DIR" ]] || { echo "Error: no source at ${REPO_DIR}; run lane.sh up first" >&2; exit 1; }
    systemctl is-active --quiet ios-lab-idle-shutdown.timer || {
        echo "idle-shutdown timer inactive; installing vm-startup.sh"
        sudo bash "$SCRIPT_DIR/vm-startup.sh"
    }
    systemctl is-active ios-lab-idle-shutdown.timer
    x86 check 2>&1 | tail -5
    echo "branch=$(cat "$LANE_DIR/src.branch") sha=$(cat "$LANE_DIR/src.sha")"
}

step_build() {
    timed build env STAGE=build bash "$SCRIPT_DIR/build-and-test.sh" 2>&1 | tee "$LANE_DIR/out/build.log"
    return "${PIPESTATUS[0]}"
}

step_test() {
    local -a only=()
    # shellcheck disable=SC2206
    [[ -n "$TEST_ONLY" ]] && only=($TEST_ONLY)
    timed test env STAGE=test bash "$SCRIPT_DIR/build-and-test.sh" ${only[@]+"${only[@]}"} "$@" 2>&1 | tee "$LANE_DIR/out/test.log"
    return "${PIPESTATUS[0]}"
}

built_app() {
    find "$DERIVED_DATA_DIR/Build/Products" -maxdepth 2 -name "${APP_SCHEME}.app" -type d | head -n 1
}

step_walk() {
    local app wdir="$LANE_DIR/out/walk"
    mkdir -p "$wdir"
    STAGE=sim bash "$SCRIPT_DIR/build-and-test.sh" >"$wdir/sim.log" 2>&1
    app="$(built_app)"
    [[ -n "$app" ]] || { echo "Error: ${APP_SCHEME}.app not found; run build first" >&2; exit 1; }
    BUNDLE_ID="${BUNDLE_ID:-$(python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb"))["CFBundleIdentifier"])' "$app/Info.plist" 2>/dev/null || true)}"
    [[ -n "$BUNDLE_ID" ]] || { echo "Error: set BUNDLE_ID" >&2; exit 1; }
    timed walk-install x86 --phone "$PHONE_NAME" install "$app" 2>&1 | tee "$wdir/install.log"
    if [[ -n "$WALK_SEED_CMD" ]]; then
        timed walk-seed bash -c "$WALK_SEED_CMD" 2>&1 | tee "$wdir/seed.log"
    fi
    # shellcheck disable=SC2086
    timed walk-launch x86 --phone "$PHONE_NAME" launch "$BUNDLE_ID" -- $LANE_LAUNCH_ARGS 2>&1 | tee "$wdir/launch.log"
    sleep "$WALK_SETTLE_SECS"
    x86 --phone "$PHONE_NAME" screenshot "$wdir/walk.png" 2>&1 | tee "$wdir/screenshot.log"
    python3 -c 'import sys; from PIL import Image; im=Image.open(sys.argv[1]).convert("RGB"); im.thumbnail((2000,2000)); im.save(sys.argv[2],"JPEG",quality=85)' \
        "$wdir/walk.png" "$wdir/walk.jpg" || convert "$wdir/walk.png" -resize '2000x2000>' -quality 85 "$wdir/walk.jpg"
    ls -l "$wdir/walk.jpg"
}

case "$STEP" in
    prep) step_prep ;;
    build) step_build ;;
    test) step_test "$@" ;;
    walk) step_walk ;;
    *) echo "Error: unknown step '${STEP}'" >&2; exit 1 ;;
esac
