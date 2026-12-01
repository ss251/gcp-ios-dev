#!/usr/bin/env bash
# Deletes a provisioned GCP lab VM and all attached disks (--delete-disks=all).
# Prompts interactively unless --yes is passed or CONFIRM_DELETE=yes is set.
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: delete-vm.sh [--cpu | --gpu] [--vm-name NAME] [--zone ZONE] [--project ID] [--yes]

Deletes the Compute Engine VM and its persistent boot disk (--delete-disks=all).
Defaults to CPU_VM_NAME / CPU_ZONE from environment unless --gpu or --vm-name is passed.
EOF
}

MODE="cpu"
VM_NAME_ARG=""
ZONE_ARG=""
PROJECT_ARG=""
AUTO_YES="${CONFIRM_DELETE:-false}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --cpu)
            MODE="cpu"
            shift
            ;;
        --gpu)
            MODE="gpu"
            shift
            ;;
        --vm-name)
            VM_NAME_ARG="${2:?--vm-name requires a value}"
            shift 2
            ;;
        --zone)
            ZONE_ARG="${2:?--zone requires a value}"
            shift 2
            ;;
        --project)
            PROJECT_ARG="${2:?--project requires a value}"
            shift 2
            ;;
        --yes|-y)
            AUTO_YES="true"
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

PROJECT_ID="${PROJECT_ARG:-${PROJECT_ID:?Set PROJECT_ID or pass --project}}"
REGION="${REGION:-us-west4}"

if [[ "$MODE" == "gpu" ]]; then
    DEFAULT_VM="${GPU_VM_NAME:-ios-lab-gpu-vm}"
    DEFAULT_ZONE="${GPU_ZONE:-${REGION}-a}"
else
    DEFAULT_VM="${CPU_VM_NAME:-ios-lab-cpu-vm}"
    DEFAULT_ZONE="${CPU_ZONE:-${REGION}-b}"
fi

VM_NAME="${VM_NAME_ARG:-$DEFAULT_VM}"
ZONE="${ZONE_ARG:-$DEFAULT_ZONE}"

QUIET_ARGS=()
if [[ "$AUTO_YES" == "true" ]] || [[ "$AUTO_YES" == "yes" ]]; then
    export CLOUDSDK_CORE_DISABLE_PROMPTS=1
    QUIET_ARGS+=(--quiet)
fi

echo "Deleting VM ${VM_NAME} in zone ${ZONE} (project: ${PROJECT_ID}) with --delete-disks=all..."
gcloud compute instances delete "$VM_NAME" \
    --project="$PROJECT_ID" \
    --zone="$ZONE" \
    --delete-disks=all \
    ${QUIET_ARGS[@]+"${QUIET_ARGS[@]}"}
