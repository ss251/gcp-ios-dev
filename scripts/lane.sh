#!/usr/bin/env bash
# One command per iOS lane: a Spot Linux VM cloned from the saved toolchain machine image.
#   lane.sh image                      save the stopped warm VM as a machine image and delete older ones
#   lane.sh up <lane> <branch>         create or start the lane VM, sync the branch, ready to build
#   lane.sh build|test|walk <lane>     run that step on the lane VM (logs under ~/lanes/<lane>/out);
#                                      test takes [--label NAME] [Target/Class[/test] ...] and keeps out/test-NAME/
#   lane.sh run <lane> <branch>        up + build + test + walk + pull
#   lane.sh pull <lane>                copy results to ./lane-results/<lane>/
#   lane.sh shell <lane> [command]     IAP SSH into the lane VM
#   lane.sh status                     list lane VMs
#   lane.sh down <lane> [--keep]       delete the VM and its disk, or with --keep only stop it (the disk keeps billing)
# Settings come from the environment or an untracked file (LANE_CONFIG, default scripts/lane.env; see lane.env.example).
# Set LANE_DRY_RUN=1 to print every gcloud call instead of running it.
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
export CLOUDSDK_CORE_DISABLE_PROMPTS=1

LANE_CONFIG="${LANE_CONFIG:-$SCRIPT_DIR/lane.env}"
if [[ -f "$LANE_CONFIG" ]]; then
    # shellcheck disable=SC1090
    source "$LANE_CONFIG"
fi

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null || true)}"
LANE_ZONES="${LANE_ZONES:-us-west4-b us-west4-a}"
LANE_ZONE="${LANE_ZONE:-${CPU_ZONE:-${LANE_ZONES%% *}}}"
LANE_MACHINE_TYPE="${LANE_MACHINE_TYPE:-${CPU_MACHINE_TYPE:-c3d-standard-8}}"
IMAGE_SOURCE_VM="${IMAGE_SOURCE_VM:-ios-xtool-lab-vm}"
MACHINE_IMAGE_PREFIX="${MACHINE_IMAGE_PREFIX:-ios-lab-toolchain}"
MACHINE_IMAGE="${MACHINE_IMAGE:-}"
APP_REPO="${APP_REPO:-$PWD}"
LANE_EXTRA_PATHS="${LANE_EXTRA_PATHS:-}"
LANE_PREP_SCRIPT="${LANE_PREP_SCRIPT:-}"
LANE_SERVER_DIR="${LANE_SERVER_DIR:-}"
LANE_VM_PREFIX="${LANE_VM_PREFIX:-ios-lane-}"
LANE_LABEL="ios-lane"
LANE_REQUIRED_PREFIX="${LANE_REQUIRED_PREFIX:-ios-}"
LANE_SSH_USER="${LANE_SSH_USER:-}"
DRY="${LANE_DRY_RUN:-0}"

die() {
    echo "Error: $*" >&2
    exit 1
}

g() {
    if [[ "$DRY" == "1" ]]; then
        printf 'DRY: gcloud'
        printf ' %q' "$@"
        printf '\n'
        return 0
    fi
    gcloud "$@"
}

need_project() {
    [[ -n "$PROJECT_ID" ]] || die "set PROJECT_ID (environment, lane.env or gcloud config)"
    [[ -n "$LANE_SSH_USER" ]] || die "set LANE_SSH_USER to the account that owns the toolchain on the machine image (environment or lane.env)"
}

lane_vm() {
    local lane="$1"
    [[ "$lane" =~ ^[a-z][a-z0-9-]{0,40}$ ]] || die "lane '${lane}' must match [a-z][a-z0-9-]{0,40}"
    [[ "${LANE_VM_PREFIX}${lane}" == "${LANE_REQUIRED_PREFIX}"* ]] || die "VM name ${LANE_VM_PREFIX}${lane} must start with ${LANE_REQUIRED_PREFIX}"
    echo "${LANE_VM_PREFIX}${lane}"
}

find_zone() {
    [[ "$DRY" == "1" ]] && return 0
    local z
    z="$(gcloud compute instances list --project="$PROJECT_ID" --filter="name=$1" --format='value(zone.basename())' 2>/dev/null | head -n 1)"
    [[ -z "$z" ]] || LANE_ZONE="$z"
}

vm_status() {
    [[ "$DRY" == "1" ]] && {
        echo "${DRY_VM_STATUS:-NOT_FOUND}"
        return 0
    }
    gcloud compute instances describe "$1" --project="$PROJECT_ID" --zone="$LANE_ZONE" \
        --format='value(status)' 2>/dev/null || echo NOT_FOUND
}

latest_machine_image() {
    if [[ -n "$MACHINE_IMAGE" ]]; then
        echo "$MACHINE_IMAGE"
        return 0
    fi
    [[ "$DRY" == "1" ]] && {
        echo "${MACHINE_IMAGE_PREFIX}-latest"
        return 0
    }
    local img
    img="$(gcloud compute machine-images list --project="$PROJECT_ID" \
        --filter="name~^${MACHINE_IMAGE_PREFIX}-" --sort-by=~name --limit=1 --format='value(name)')"
    [[ -n "$img" ]] || die "no machine image named ${MACHINE_IMAGE_PREFIX}-*; run: lane.sh image"
    echo "$img"
}

vm_ssh() {
    local vm="$1"
    shift
    g compute ssh "${LANE_SSH_USER}@${vm}" --project="$PROJECT_ID" --zone="$LANE_ZONE" --tunnel-through-iap \
        --strict-host-key-checking=no --quiet --ssh-flag="-oServerAliveInterval=30" \
        --ssh-flag="-oConnectTimeout=15" --command="$*"
}

wait_ssh() {
    if [[ "$DRY" == "1" ]]; then
        echo "DRY: wait-iap-ssh.sh $1"
        return 0
    fi
    SSH_USER="$LANE_SSH_USER" bash "${SCRIPT_DIR}/wait-iap-ssh.sh" "$1" "$LANE_ZONE" "$PROJECT_ID"
}

cmd_image() {
    need_project
    local name status
    name="${MACHINE_IMAGE_PREFIX}-$(date -u +%Y%m%d-%H%M)"
    status="$(vm_status "$IMAGE_SOURCE_VM")"
    [[ "$DRY" == "1" || "$status" == "TERMINATED" ]] || die "stop ${IMAGE_SOURCE_VM} first (status ${status}) so the image is consistent"
    g compute machine-images create "$name" --project="$PROJECT_ID" \
        --source-instance="$IMAGE_SOURCE_VM" --source-instance-zone="$LANE_ZONE" \
        --storage-location="${LANE_ZONE%-*}"
    echo "Machine image: ${name}"
    prune_machine_images "$name"
}

prune_machine_images() {
    local keep="$1" old
    [[ "$DRY" == "1" ]] && {
        echo "DRY: delete machine images ${MACHINE_IMAGE_PREFIX}-* except ${keep}"
        return 0
    }
    for old in $(gcloud compute machine-images list --project="$PROJECT_ID" \
        --filter="name~^${MACHINE_IMAGE_PREFIX}-" --format='value(name)'); do
        [[ "$old" == "$keep" ]] || gcloud compute machine-images delete "$old" --project="$PROJECT_ID" --quiet
    done
}

sync_branch() {
    local vm="$1" lane="$2" branch="$3" ref sha
    git -C "$APP_REPO" rev-parse --git-dir >/dev/null 2>&1 || die "APP_REPO=${APP_REPO} is not a git checkout"
    git -C "$APP_REPO" fetch --quiet origin "$branch" 2>/dev/null || true
    ref="origin/${branch}"
    git -C "$APP_REPO" rev-parse --verify --quiet "${ref}^{commit}" >/dev/null || ref="$branch"
    sha="$(git -C "$APP_REPO" rev-parse --verify "${ref}^{commit}")" || die "branch '${branch}' not found in ${APP_REPO}"
    echo "=== Syncing ${branch} (${sha:0:8}) to ${vm}:~/lanes/${lane}/src ==="
    if [[ "$DRY" == "1" ]]; then
        echo "DRY: git archive ${sha} | gcloud compute ssh ${vm} (extract + rsync --checksum --delete)"
        return 0
    fi
    local stage p
    stage="$(mktemp -d "${TMPDIR:-/tmp}/lane-sync.XXXXXX")"
    git -C "$APP_REPO" archive --format=tar "$sha" | tar -x -C "$stage"
    for p in $LANE_EXTRA_PATHS; do
        [[ -e "$APP_REPO/$p" ]] || die "extra path ${p} missing in ${APP_REPO} (untracked build input; see LANE_EXTRA_PATHS)"
        mkdir -p "$stage/$(dirname "$p")"
        cp -a "$APP_REPO/$p" "$stage/$p"
    done
    tar -C "$stage" -cf - . | gzip -1 | gcloud compute ssh "${LANE_SSH_USER}@${vm}" \
        --project="$PROJECT_ID" --zone="$LANE_ZONE" --tunnel-through-iap --strict-host-key-checking=no --quiet \
        --command="set -e; L=\$HOME/lanes/${lane}; mkdir -p \$L/src \$L/out \$L/incoming; rm -rf \$L/incoming/*; tar -xzf - -C \$L/incoming; command -v rsync >/dev/null || sudo apt-get install -y -qq rsync >/dev/null; rsync -a --checksum --delete \$L/incoming/ \$L/src/; echo ${sha} > \$L/src.sha; echo ${branch} > \$L/src.branch; rm -rf \$L/incoming"
    rm -rf "$stage"
}

push_remote_scripts() {
    local vm="$1" lane="$2"
    echo "=== Updating lane scripts on ${vm} ==="
    if [[ "$DRY" == "1" ]]; then
        echo "DRY: tar scripts | gcloud compute ssh ${vm} (extract to ~/gcp-ios-dev/scripts, write lane.env)"
        return 0
    fi
    tar -C "$SCRIPT_DIR/.." --exclude=scripts/lane.env -cz scripts | gcloud compute ssh "${LANE_SSH_USER}@${vm}" \
        --project="$PROJECT_ID" --zone="$LANE_ZONE" --tunnel-through-iap --strict-host-key-checking=no --quiet \
        --command="set -e; mkdir -p \$HOME/gcp-ios-dev \$HOME/lanes/${lane}; tar -xzf - -C \$HOME/gcp-ios-dev; printf '%s\\n' $(printf %q "$(lane_env_exports)") > \$HOME/lanes/${lane}/lane.env; rm -f \$HOME/lanes/${lane}/prep-hook.sh"
    if [[ -n "$LANE_SERVER_DIR" ]]; then
        [[ -d "$LANE_SERVER_DIR" ]] || die "LANE_SERVER_DIR=${LANE_SERVER_DIR} not found"
        tar -C "$LANE_SERVER_DIR" -cz . | gcloud compute ssh "${LANE_SSH_USER}@${vm}" \
            --project="$PROJECT_ID" --zone="$LANE_ZONE" --tunnel-through-iap --strict-host-key-checking=no --quiet \
            --command="rm -rf \$HOME/lanes/${lane}/server; mkdir -p \$HOME/lanes/${lane}/server; tar -xzf - -C \$HOME/lanes/${lane}/server"
    fi
    if [[ -n "$LANE_PREP_SCRIPT" ]]; then
        [[ -f "$LANE_PREP_SCRIPT" ]] || die "LANE_PREP_SCRIPT=${LANE_PREP_SCRIPT} not found"
        gcloud compute ssh "${LANE_SSH_USER}@${vm}" \
            --project="$PROJECT_ID" --zone="$LANE_ZONE" --tunnel-through-iap --strict-host-key-checking=no --quiet \
            --command="cat > \$HOME/lanes/${lane}/prep-hook.sh" < "$LANE_PREP_SCRIPT"
    fi
}

lane_env_exports() {
    local k
    for k in APP_PROJECT APP_WORKSPACE APP_SCHEME BUNDLE_ID LANE_LAUNCH_ARGS WALK_MAX_SECS WALK_MIN_COLORS WALK_SEED_CMD WALK_READY_REGEX WALK_RETRY_REGEX LANE_API_PROXY LANE_SERVER_CMD LANE_SERVER_PORT OVERLAY_DIR \
        BUILD_BACKEND LM_ENABLE_LINK_GENERATION GPU_MODE DEVICE_MODEL TEST_ONLY SKIP_TESTING; do
        if [[ -n "${!k:-}" ]]; then
            printf 'export %s=%q; ' "$k" "${!k}"
        fi
    done
}

create_vm() {
    local vm="$1" lane="$2" img="$3" z err
    for z in $LANE_ZONES; do
        echo "=== Creating ${vm} from machine image ${img} (Spot ${LANE_MACHINE_TYPE}, ${z}) ==="
        if [[ "$DRY" == "1" ]]; then
            LANE_ZONE="$z"
            g compute instances create "$vm" --project="$PROJECT_ID" --zone="$z" \
                --source-machine-image="$img" --machine-type="$LANE_MACHINE_TYPE" \
                --provisioning-model=SPOT --instance-termination-action=STOP \
                --labels="${LANE_LABEL}=${lane},purpose=ios-lane" --quiet
            return 0
        fi
        if err="$(gcloud compute instances create "$vm" --project="$PROJECT_ID" --zone="$z" \
            --source-machine-image="$img" --machine-type="$LANE_MACHINE_TYPE" \
            --provisioning-model=SPOT --instance-termination-action=STOP \
            --labels="${LANE_LABEL}=${lane},purpose=ios-lane" --quiet 2>&1)"; then
            LANE_ZONE="$z"
            return 0
        fi
        grep -q -E 'stockout|RESOURCE_POOL_EXHAUSTED|QUOTA' <<<"$err" || { echo "$err" >&2; die "could not create ${vm}"; }
        echo "No Spot capacity in ${z}; trying the next zone"
    done
    die "no Spot ${LANE_MACHINE_TYPE} capacity in: ${LANE_ZONES}"
}

cmd_up() {
    need_project
    local lane="${1:?lane}" branch="${2:?branch}" vm status img tries
    vm="$(lane_vm "$lane")"
    find_zone "$vm"
    status="$(vm_status "$vm")"
    case "$status" in
        NOT_FOUND)
            img="$(latest_machine_image)"
            create_vm "$vm" "$lane" "$img"
            ;;
        TERMINATED | STOPPED | SUSPENDED)
            echo "=== Starting ${vm} ==="
            for tries in 1 2 3; do
                g compute instances start "$vm" --project="$PROJECT_ID" --zone="$LANE_ZONE" --quiet && break
                [[ "$tries" -lt 3 ]] || die "could not start ${vm} (Spot capacity?); retry later or try another LANE_ZONE"
                sleep 20
            done
            ;;
        RUNNING | STAGING | PROVISIONING) echo "${vm} already ${status}" ;;
        *) die "${vm} is in unexpected state ${status}" ;;
    esac
    wait_ssh "$vm"
    push_remote_scripts "$vm" "$lane"
    sync_branch "$vm" "$lane" "$branch"
    vm_ssh "$vm" "bash \$HOME/gcp-ios-dev/scripts/lane-remote.sh ${lane} prep"
    echo "Lane ${lane} ready on ${vm}. Next: lane.sh build|test|walk ${lane}"
}

cmd_step() {
    local step="$1" lane="${2:?lane}" vm out rc label=""
    shift 2
    if [[ "${1:-}" == "--label" ]]; then
        label="${2:?--label needs a name}"
        [[ "$label" =~ ^[A-Za-z0-9._-]+$ ]] || die "label '${label}' must match [A-Za-z0-9._-]+"
        shift 2
    fi
    need_project
    vm="$(lane_vm "$lane")"
    find_zone "$vm"
    [[ "$(vm_status "$vm")" == "RUNNING" || "$DRY" == "1" ]] || die "${vm} is not running; run: lane.sh up ${lane} <branch>"
    vm_ssh "$vm" "TEST_LABEL=${label} bash \$HOME/gcp-ios-dev/scripts/lane-remote.sh ${lane} bg ${step} $*"
    [[ "$DRY" == "1" ]] && return 0
    while true; do
        sleep "${LANE_POLL_SECS:-30}"
        out="$(vm_ssh "$vm" "bash \$HOME/gcp-ios-dev/scripts/lane-remote.sh ${lane} poll ${step}" 2>/dev/null || true)"
        if grep -q '^DONE rc=' <<<"$out"; then
            rc="$(sed -n 's/^DONE rc=//p' <<<"$out" | head -n 1)"
            echo "${step} finished rc=${rc}"
            return "${rc:-1}"
        fi
        echo "[${step}] $(sed -n '2p' <<<"$out")"
    done
}

cmd_pull() {
    need_project
    local lane="${1:?lane}" vm dest
    vm="$(lane_vm "$lane")"
    find_zone "$vm"
    dest="${LANE_RESULTS_DIR:-$PWD/lane-results}/${lane}"
    mkdir -p "$dest"
    g compute scp --recurse --project="$PROJECT_ID" --zone="$LANE_ZONE" --tunnel-through-iap \
        --strict-host-key-checking=no --quiet "${LANE_SSH_USER}@${vm}:lanes/${lane}/out/*" "$dest/"
    echo "Results in ${dest}"
}

cmd_shell() {
    need_project
    local lane="${1:?lane}" vm
    shift
    vm="$(lane_vm "$lane")"
    find_zone "$vm"
    if [[ $# -gt 0 ]]; then
        vm_ssh "$vm" "$*"
    else
        g compute ssh "${LANE_SSH_USER}@${vm}" --project="$PROJECT_ID" --zone="$LANE_ZONE" --tunnel-through-iap --strict-host-key-checking=no
    fi
}

cmd_status() {
    need_project
    g compute instances list --project="$PROJECT_ID" --filter="labels.purpose=ios-lane" \
        --format='table(name,zone.basename(),status,machineType.basename(),labels.ios-lane,creationTimestamp.date())'
}

cmd_down() {
    need_project
    local lane="${1:?lane}" mode="${2:-}" vm
    vm="$(lane_vm "$lane")"
    find_zone "$vm"
    if [[ "$mode" == "--keep" ]]; then
        g compute instances stop "$vm" --project="$PROJECT_ID" --zone="$LANE_ZONE" --quiet
        echo "Stopped ${vm}; compute billing stopped, the boot disk still bills. 'up ${lane}' restarts it."
    else
        [[ -z "$mode" ]] || die "unknown option '${mode}' (only --keep)"
        g compute instances delete "$vm" --project="$PROJECT_ID" --zone="$LANE_ZONE" --delete-disks=all --quiet
    fi
}

cmd_run() {
    local lane="${1:?lane}" branch="${2:?branch}"
    cmd_up "$lane" "$branch"
    cmd_step build "$lane"
    cmd_step test "$lane"
    cmd_step walk "$lane"
    cmd_pull "$lane"
}

main() {
    local sub="${1:-help}"
    shift || true
    case "$sub" in
        image) cmd_image "$@" ;;
        up) cmd_up "$@" ;;
        build | test | walk) cmd_step "$sub" "$@" ;;
        run) cmd_run "$@" ;;
        pull) cmd_pull "$@" ;;
        shell) cmd_shell "$@" ;;
        status) cmd_status "$@" ;;
        down) cmd_down "$@" ;;
        help | -h | --help) sed -n '2,12p' "${BASH_SOURCE[0]:-$0}" | sed 's/^# \{0,1\}//' ;;
        *) die "unknown command '${sub}' (try: lane.sh help)" ;;
    esac
}

if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
    main "$@"
fi
