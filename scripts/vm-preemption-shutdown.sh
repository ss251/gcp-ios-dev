#!/usr/bin/env bash
# GCE shutdown-script: handles Spot 30-second ACPI preemption notice cleanly.
set -euo pipefail

PREEMPTED=$(curl -s --max-time 3 "http://metadata.google.internal/computeMetadata/v1/instance/preempted" -H "Metadata-Flavor: Google" || echo "FALSE")
if [ "$PREEMPTED" = "TRUE" ]; then
    logger -t ios-lab-spot-preemption "Spot VM preemption detected; stopping simulator processes within 30s ACPI window"
    pkill -TERM -f 'x86sim|darlingserver|mtlvk|sweetpad' 2>/dev/null || true
    sync
fi
