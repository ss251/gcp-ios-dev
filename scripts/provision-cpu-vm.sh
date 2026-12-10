#!/usr/bin/env bash
# Checks Spot capacity advice and provisions a hardened c3d-standard-8 Ubuntu 24.04 VM.
# Prerequisites: IAP-only SSH firewall (tcp:22 from 35.235.240.0/20), no public ingress.
set -euo pipefail

export CLOUDSDK_CORE_DISABLE_PROMPTS=1

PROJECT_ID="${PROJECT_ID:?Set PROJECT_ID}"
REGION="${REGION:-us-west4}"
ZONE="${CPU_ZONE:-${REGION}-b}"
VM_NAME="${CPU_VM_NAME:-ios-lab-cpu-vm}"
SERVICE_ACCOUNT_NAME="${SERVICE_ACCOUNT_NAME:-ios-linux-lab-sa}"
SA_EMAIL="${SERVICE_ACCOUNT_EMAIL:-${SERVICE_ACCOUNT_NAME}@${PROJECT_ID}.iam.gserviceaccount.com}"
MACHINE_TYPE="${CPU_MACHINE_TYPE:-c3d-standard-8}"
DISK_TYPE="${DISK_TYPE:-pd-balanced}"
DISK_SIZE="${CPU_DISK_SIZE:-150GB}"
USE_NO_ADDRESS="${USE_NO_ADDRESS:-false}"
SUBNET="${SUBNET:-default}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

echo "=== Querying Spot capacity advice for ${MACHINE_TYPE} in ${REGION} ==="
gcloud beta compute advice capacity \
    --project="$PROJECT_ID" \
    --region="$REGION" \
    --provisioning-model=SPOT \
    --size=1 \
    --target-distribution-shape=ANY_SINGLE_ZONE \
    --instance-selection-machine-types="$MACHINE_TYPE" \
    --format=json || true

NET_ARGS=()
if [[ "$USE_NO_ADDRESS" == "true" ]]; then
    NET_ARGS+=(--subnet="$SUBNET" --no-address)
fi

gcloud compute instances create "$VM_NAME" \
    --project="$PROJECT_ID" \
    --zone="$ZONE" \
    --machine-type="$MACHINE_TYPE" \
    --provisioning-model=SPOT \
    --instance-termination-action=STOP \
    --maintenance-policy=TERMINATE \
    --no-restart-on-failure \
    --image-family=ubuntu-2404-lts-amd64 \
    --image-project=ubuntu-os-cloud \
    --boot-disk-size="$DISK_SIZE" \
    --boot-disk-type="$DISK_TYPE" \
    --service-account="$SA_EMAIL" \
    --scopes=https://www.googleapis.com/auth/logging.write,https://www.googleapis.com/auth/monitoring.write \
    --shielded-secure-boot \
    --shielded-vtpm \
    --shielded-integrity-monitoring \
    ${NET_ARGS[@]+"${NET_ARGS[@]}"} \
    --metadata-from-file="startup-script=${SCRIPT_DIR}/vm-startup.sh,shutdown-script=${SCRIPT_DIR}/vm-preemption-shutdown.sh" \
    --quiet

bash "${SCRIPT_DIR}/wait-iap-ssh.sh" "$VM_NAME" "$ZONE" "$PROJECT_ID"
