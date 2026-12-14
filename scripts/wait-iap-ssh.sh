#!/usr/bin/env bash
# Waits in a bounded loop until IAP-tunneled SSH answers on a newly created or rebooted VM.
set -euo pipefail

VM_NAME="${1:-${VM_NAME:?Pass VM_NAME as arg 1 or set VM_NAME}}"
ZONE="${2:-${ZONE:?Pass ZONE as arg 2 or set ZONE}}"
PROJECT_ID="${3:-${PROJECT_ID:?Pass PROJECT_ID as arg 3 or set PROJECT_ID}}"
WAIT_SSH_ATTEMPTS="${WAIT_SSH_ATTEMPTS:-18}"
WAIT_SSH_SLEEP="${WAIT_SSH_SLEEP:-10}"
SSH_USER="${SSH_USER:-}"
TARGET="${SSH_USER:+${SSH_USER}@}${VM_NAME}"

export CLOUDSDK_CORE_DISABLE_PROMPTS=1

echo "=== Waiting for IAP SSH readiness on ${VM_NAME} (up to $((WAIT_SSH_ATTEMPTS * WAIT_SSH_SLEEP))s) ==="
for ((i = 1; i <= WAIT_SSH_ATTEMPTS; i++)); do
    if gcloud compute ssh "$TARGET" \
        --project="$PROJECT_ID" \
        --zone="$ZONE" \
        --tunnel-through-iap \
        --strict-host-key-checking=no \
        --ssh-flag="-oConnectTimeout=10" \
        --command="true" \
        --quiet >/dev/null 2>&1; then
        echo "IAP SSH is ready (${VM_NAME}, attempt ${i}/${WAIT_SSH_ATTEMPTS})."
        exit 0
    fi
    echo "Waiting for IAP SSH on ${VM_NAME} (attempt ${i}/${WAIT_SSH_ATTEMPTS})..."
    if (( i < WAIT_SSH_ATTEMPTS )); then
        sleep "$WAIT_SSH_SLEEP"
    fi
done

echo "Error: IAP SSH did not become ready on ${VM_NAME} within $((WAIT_SSH_ATTEMPTS * WAIT_SSH_SLEEP))s." >&2
exit 1
