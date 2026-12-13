#!/usr/bin/env bash
# Runs on a lane VM (called by lane.sh): lane-remote.sh <lane> prep|build|test|walk [args...]
# Layout: ~/lanes/<lane>/{src,dd,out,lane.env}. Logs and artifacts land in ~/lanes/<lane>/out.
set -Eeuo pipefail

LANE="${1:?lane}"
STEP="${2:?step: prep|build|test|walk}"
shift 2

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
LANE_DIR="$HOME/lanes/${LANE}"
export LANE_DIR
if [[ -f "$LANE_DIR/lane.env" ]]; then
    # shellcheck disable=SC1091
    source "$LANE_DIR/lane.env"
fi

ulimit -n 65536
export PATH="$HOME/.local/bin:$PATH"

export REPO_DIR="${REPO_DIR:-$LANE_DIR/src}"
export DERIVED_DATA_DIR="${DERIVED_DATA_DIR:-$LANE_DIR/dd}"
export OUT_DIR="${OUT_DIR:-$LANE_DIR/out}"
export BUILD_BACKEND="${BUILD_BACKEND:-sweetpad}"
export LM_ENABLE_LINK_GENERATION="${LM_ENABLE_LINK_GENERATION:-NO}"
export GPU_MODE="${GPU_MODE:-cpu}"
export PHONE_NAME="${PHONE_NAME:-p}"
export APP_PROJECT="${APP_PROJECT:-MagicCabinet.xcodeproj}"
export APP_WORKSPACE="${APP_WORKSPACE:-}"
export APP_SCHEME="${APP_SCHEME:-MagicCabinet}"
BUNDLE_ID="${BUNDLE_ID:-}"
LANE_LAUNCH_ARGS="${LANE_LAUNCH_ARGS:--mc-api-dev -mc-launch-designer-home -mc-coach-done -mc-fresh-install -mc-seed-kitchen -mc-exact-finish 21stcn:BA}"
OVERLAY_DIR="${OVERLAY_DIR:-$HOME/lab-overlay}"
WALK_POLL_SECS="${WALK_POLL_SECS:-30}"
WALK_MAX_SECS="${WALK_MAX_SECS:-480}"
WALK_MIN_COLORS="${WALK_MIN_COLORS:-60}"
WALK_SEED_CMD="${WALK_SEED_CMD:-}"
TEST_ONLY="${TEST_ONLY:-}"
export SKIP_TESTING="${SKIP_TESTING-MagicCabinetTests/PlanImportRuntimeTests MagicCabinetTests/PlanImportEvidenceDumpTests MagicCabinetTests/StudioShareExperienceTests}"

mkdir -p "$LANE_DIR/out" "$DERIVED_DATA_DIR"

if [[ -n "${X86SIM_BIN:-}" ]]; then
    X86="$X86SIM_BIN"
elif [[ -x "$HOME/.local/bin/x86sim" ]]; then
    X86="$HOME/.local/bin/x86sim"
else
    X86="$HOME/.local/bin/x86sim.AppImage"
fi
x86() {
    if [[ "$(basename "$X86")" == *.AppImage ]]; then
        "$X86" x86sim "$@"
    else
        "$X86" "$@"
    fi
}

timed() {
    local label="$1" start end rc=0
    shift
    start=$(date +%s)
    "$@" || rc=$?
    end=$(date +%s)
    printf '%s rc=%s seconds=%s\n' "$label" "$rc" "$((end - start))" | tee -a "$LANE_DIR/out/timings.txt"
    return "$rc"
}

rkassets_hash() {
    (cd "$REPO_DIR/Packages/MagicCabinetContent/Sources/MagicCabinetContent" && find MagicCabinetContent.rkassets -type f | LC_ALL=C sort | xargs sha256sum | sha256sum | cut -d' ' -f1)
}

apply_reality_overlay() {
    local pkg="$REPO_DIR/Packages/MagicCabinetContent" reality="$OVERLAY_DIR/MagicCabinetContent.reality" now
    [[ -d "$pkg" ]] || return 0
    [[ -f "$reality" ]] || { echo "Error: ${reality} missing; compile .rkassets on a Mac with scripts/mac-prep.sh and copy it there" >&2; exit 1; }
    now="$(rkassets_hash)"
    if [[ -f "$OVERLAY_DIR/rkassets.sha256" && "$(cat "$OVERLAY_DIR/rkassets.sha256")" != "$now" ]]; then
        echo "Error: MagicCabinetContent.rkassets changed since ${reality} was compiled; rerun scripts/mac-prep.sh on a Mac" >&2
        exit 1
    fi
    [[ -f "$OVERLAY_DIR/rkassets.sha256" ]] || echo "$now" > "$OVERLAY_DIR/rkassets.sha256"
    cp "$reality" "$pkg/Sources/MagicCabinetContent/MagicCabinetContent.reality"
    grep -q 'MagicCabinetContent.reality' "$pkg/Package.swift" || python3 - "$pkg/Package.swift" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
s2 = re.sub(r'(\.target\(\s*name: "MagicCabinetContent",)', r'\1\n            exclude: ["MagicCabinetContent.rkassets"],\n            resources: [.copy("MagicCabinetContent.reality")],', s, count=1)
if s2 == s:
    sys.exit("could not patch " + p)
open(p, "w").write(s2)
PY
    echo "reality overlay applied (rkassets sha ${now:0:12})"
}

ensure_tools() {
    local pkgs=()
    command -v rsvg-convert >/dev/null || pkgs+=(librsvg2-bin)
    python3 -c 'import PIL' 2>/dev/null || pkgs+=(python3-pil)
    command -v rsync >/dev/null || pkgs+=(rsync)
    if [[ ${#pkgs[@]} -gt 0 ]]; then
        echo "installing ${pkgs[*]}"
        sudo apt-get update -qq && sudo apt-get install -y -qq "${pkgs[@]}"
    fi
}

step_prep() {
    [[ -d "$REPO_DIR" ]] || { echo "Error: no source at ${REPO_DIR}; run lane.sh up first" >&2; exit 1; }
    systemctl is-active --quiet ios-lab-idle-shutdown.timer || {
        echo "idle-shutdown timer inactive; installing vm-startup.sh"
        sudo bash "$SCRIPT_DIR/vm-startup.sh"
    }
    systemctl is-active ios-lab-idle-shutdown.timer
    ensure_tools
    apply_reality_overlay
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
    local rc=0
    set +e
    timed test env STAGE=test bash "$SCRIPT_DIR/build-and-test.sh" ${only[@]+"${only[@]}"} "$@" 2>&1 | tee "$LANE_DIR/out/test.log"
    rc="${PIPESTATUS[0]}"
    set -e
    if [[ -n "${TEST_LABEL:-}" ]]; then
        mkdir -p "$LANE_DIR/out/test-${TEST_LABEL}"
        cp "$LANE_DIR/out/test.log" "$LANE_DIR/out/results.json" "$LANE_DIR/out/junit.xml" "$LANE_DIR/out/test-${TEST_LABEL}/" 2>/dev/null || true
        tail -n 1 "$LANE_DIR/out/timings.txt" > "$LANE_DIR/out/test-${TEST_LABEL}/timing.txt"
    fi
    return "$rc"
}

built_app() {
    find "$DERIVED_DATA_DIR/Build/Products" -maxdepth 2 -name "${APP_SCHEME}.app" -type d | head -n 1
}

canvas_colors() {
    python3 -W ignore - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
w, h = im.size
box = im.crop((0, int(h * 0.15), w, int(h * 0.72))).resize((92, 120))
print(len({(r // 8, g // 8, b // 8) for r, g, b in box.getdata()}))
PY
}

step_walk() {
    exec > >(tee "$LANE_DIR/out/walk.log") 2>&1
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
    local waited=0 colors=0 relaunches=0 snap
    launch_app() {
        # shellcheck disable=SC2086
        timed walk-launch x86 --phone "$PHONE_NAME" launch --terminate-running-process "$BUNDLE_ID" $LANE_LAUNCH_ARGS 2>&1 | tee -a "$wdir/launch.log"
    }
    launch_app
    while true; do
        sleep "$WALK_POLL_SECS"
        waited=$((waited + WALK_POLL_SECS))
        x86 --phone "$PHONE_NAME" screenshot "$wdir/walk.png" 2>&1 | tee "$wdir/screenshot.log"
        colors="$(canvas_colors "$wdir/walk.png")"
        snap="$(x86 --phone "$PHONE_NAME" snapshot --compact 2>/dev/null || true)"
        echo "walk-settle waited=${waited}s canvas_colors=${colors} (need ${WALK_MIN_COLORS})"
        if grep -q "Couldn't reach the catalog" <<<"$snap" && [[ "$relaunches" -lt 3 ]]; then
            relaunches=$((relaunches + 1))
            echo "walk-relaunch ${relaunches}: catalog unreachable"
            launch_app
            continue
        fi
        if [[ "$colors" -ge "$WALK_MIN_COLORS" ]] && grep -q -E '[0-9]+ cabinets' <<<"$snap"; then
            break
        fi
        if [[ "$waited" -ge "$WALK_MAX_SECS" ]]; then
            echo "Error: kitchen not settled after ${waited}s (3D canvas and a '<n> cabinets' summary both required)" >&2
            exit 1
        fi
    done
    echo "walk-settled seconds=${waited} relaunches=${relaunches}" | tee -a "$LANE_DIR/out/timings.txt"
    python3 -c 'import sys; from PIL import Image; im=Image.open(sys.argv[1]).convert("RGB"); im.thumbnail((2000,2000)); im.save(sys.argv[2],"JPEG",quality=85)' \
        "$wdir/walk.png" "$wdir/walk.jpg" || convert "$wdir/walk.png" -resize '2000x2000>' -quality 85 "$wdir/walk.jpg"
    ls -l "$wdir/walk.jpg"
}

step_bg() {
    local step="${1:?step}"
    shift
    rm -f "$LANE_DIR/out/${step}.rc"
    # shellcheck disable=SC2016
    setsid nohup bash -c 'bash "$1" "$2" "$3" "${@:4}" >/dev/null 2>&1; echo $? > "$LANE_DIR/out/$3.rc"' _ "$0" "$LANE" "$step" "$@" >/dev/null 2>&1 </dev/null &
    echo "started ${step} in the background"
}

step_poll() {
    local step="${1:?step}" log="$LANE_DIR/out/${1}.log"
    if [[ -f "$LANE_DIR/out/${step}.rc" ]]; then
        echo "DONE rc=$(cat "$LANE_DIR/out/${step}.rc")"
    else
        echo "RUNNING"
    fi
    [[ -f "$log" ]] && tail -n 1 "$log" | cut -c1-160
    return 0
}

case "$STEP" in
    bg) step_bg "$@" ;;
    poll) step_poll "$@" ;;
    prep) step_prep ;;
    build) step_build ;;
    test) step_test "$@" ;;
    walk) step_walk ;;
    *) echo "Error: unknown step '${STEP}'" >&2; exit 1 ;;
esac
