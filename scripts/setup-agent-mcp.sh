#!/usr/bin/env bash
# Turnkey launcher for the agentic iOS workflow on a GCP Spot Linux VM (x86Sim v0.12.6):
# - Boots a warm simulator pool (`x86sim pool up`: ~3.3-4.1 GiB RAM/phone -> 4-6 concurrent
#   phones on a 31 GiB c3d-standard-8 VM).
# - Starts the HTTP hub + Streamable HTTP MCP server (`x86sim serve --bg --listen 127.0.0.1:7380`).
# - Mints an expiring scoped `--agent --devices` bearer link (80 scoped device-only tools).
# - Prints IAP SSH tunnel instructions and stdio `x86sim mcp` (125 full dev+device tools) wiring.
set -Eeuo pipefail

usage() {
    cat <<'EOF'
Usage: setup-agent-mcp.sh [OPTIONS]

Options:
  --pool-size N       Number of warm pool simulators to boot (default: $POOL_SIZE or 2)
  --pool-name NAME    Pool name (default: $POOL_NAME or pool)
  --model MODEL       Simulator model (default: $DEVICE_MODEL or "iPhone 17 Pro")
  --preset PRESET     Feature preset: lean|minimal|full (default: $POOL_PRESET or lean)
  --listen ADDR       Hub/HTTP MCP bind address (default: $SERVE_LISTEN or 127.0.0.1:7380)
  --ttl DURATION      Scoped bearer link TTL (default: $TOKEN_TTL or 60m)
  --phone NAME        Optional single-device scope for --agent --devices link
  --label LABEL       Optional human label for the minted agent link
  --no-pool           Skip booting the pool; only start x86sim serve and mint an agent link
  --status            Print pool status and serve status, then exit
  --stop              Stop x86sim serve and tear down the pool (--delete), then exit
  -h, --help          Show this help message
EOF
}

ulimit -n 65536
export PATH="$HOME/.local/bin:$PATH"
export X86SIM_IO_MAX="${X86SIM_IO_MAX:-0}"
export X86SIM_METAL="${X86SIM_METAL:-all}"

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

POOL_SIZE="${POOL_SIZE:-2}"
POOL_NAME="${POOL_NAME:-pool}"
DEVICE_MODEL="${DEVICE_MODEL:-iPhone 17 Pro}"
POOL_PRESET="${POOL_PRESET:-lean}"
SERVE_LISTEN="${SERVE_LISTEN:-127.0.0.1:7380}"
TOKEN_TTL="${TOKEN_TTL:-60m}"
PHONE_SCOPE="${PHONE_SCOPE:-}"
LINK_LABEL="${LINK_LABEL:-agent-worker}"
ACTION="start"
NO_POOL=0

PROJECT_ID="${PROJECT_ID:-your-gcp-project-id}"
VM_NAME="${VM_NAME:-${CPU_VM_NAME:-ios-lab-cpu-vm}}"
ZONE="${ZONE:-${CPU_ZONE:-us-west4-b}}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --pool-size)
            POOL_SIZE="${2:?--pool-size requires a value}"
            shift 2
            ;;
        --pool-name)
            POOL_NAME="${2:?--pool-name requires a value}"
            shift 2
            ;;
        --model)
            DEVICE_MODEL="${2:?--model requires a value}"
            shift 2
            ;;
        --preset)
            POOL_PRESET="${2:?--preset requires a value}"
            shift 2
            ;;
        --listen)
            SERVE_LISTEN="${2:?--listen requires HOST:PORT}"
            shift 2
            ;;
        --ttl)
            TOKEN_TTL="${2:?--ttl requires a duration (e.g. 60m)}"
            shift 2
            ;;
        --phone)
            PHONE_SCOPE="${2:?--phone requires a device name}"
            shift 2
            ;;
        --label)
            LINK_LABEL="${2:?--label requires a name}"
            shift 2
            ;;
        --no-pool)
            NO_POOL=1
            shift
            ;;
        --status)
            ACTION="status"
            shift
            ;;
        --stop)
            ACTION="stop"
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

case "$ACTION" in
    status)
        run_x86sim pool status --pool "$POOL_NAME" || true
        run_x86sim serve status || true
        exit 0
        ;;
    stop)
        run_x86sim serve stop || true
        run_x86sim pool down --pool "$POOL_NAME" --delete || true
        exit 0
        ;;
esac

if [[ "$NO_POOL" -eq 0 ]]; then
    echo "=== 1. Starting warm simulator pool (${POOL_SIZE}x '${DEVICE_MODEL}', preset=${POOL_PRESET}) ==="
    echo "Note: ~3.3-4.1 GiB RAM/phone (~4-6 concurrent phones fit on a 31 GiB c3d-standard-8 VM)."
    run_x86sim pool up "$POOL_SIZE" \
        --pool "$POOL_NAME" \
        --model "$DEVICE_MODEL" \
        --preset "$POOL_PRESET"
    run_x86sim pool status --pool "$POOL_NAME"
fi

echo "=== 2. Starting x86sim serve hub & Streamable HTTP MCP on ${SERVE_LISTEN} ==="
run_x86sim serve --bg --listen "$SERVE_LISTEN"

echo "=== 3. Minting scoped device-only bearer link (80 device tools, TTL=${TOKEN_TTL}) ==="
LINK_ARGS=(serve link --agent --devices --ttl "$TOKEN_TTL" --label "$LINK_LABEL")
if [[ -n "$PHONE_SCOPE" ]]; then
    LINK_ARGS+=(--phone "$PHONE_SCOPE")
fi
LINK_OUTPUT="$(run_x86sim "${LINK_ARGS[@]}")"
printf '%s\n' "$LINK_OUTPUT"

LISTEN_PORT="${SERVE_LISTEN##*:}"
LISTEN_HOST="${SERVE_LISTEN%:*}"
if [[ "$LISTEN_HOST" == "0.0.0.0" ]] || [[ -z "$LISTEN_HOST" ]]; then
    LISTEN_HOST="127.0.0.1"
fi

cat <<EOF

=== Agentic Client Wiring ===
1. IAP SSH tunnel (run on workstation to expose Streamable HTTP MCP + browser UI locally):
   gcloud compute ssh ${VM_NAME} --project=${PROJECT_ID} --zone=${ZONE} --tunnel-through-iap -- -N -L ${LISTEN_PORT}:${LISTEN_HOST}:${LISTEN_PORT}
   # Browser streaming UI: http://127.0.0.1:${LISTEN_PORT}
   # Scoped HTTP MCP (80 device-only tools): http://127.0.0.1:${LISTEN_PORT}/mcp (Authorization: Bearer <token above>)

2. Full stdio MCP (125 dev + build + device tools for local/coding agents over IAP SSH):
   gcloud compute ssh ${VM_NAME} --project=${PROJECT_ID} --zone=${ZONE} --tunnel-through-iap --command="~/.local/bin/x86sim mcp"
   # Or directly inside the VM: ~/.local/bin/x86sim mcp
   # Claude Code stdio registration over IAP SSH:
   claude mcp add x86sim -- gcloud compute ssh ${VM_NAME} --project=${PROJECT_ID} --zone=${ZONE} --tunnel-through-iap --command="~/.local/bin/x86sim mcp"
EOF
