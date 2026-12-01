#!/usr/bin/env bash
# GCE startup script: powers off the VM after 30 minutes idle (no active SSH
# session/tunnel and no active x86Sim / SweetPad / Swift Build process).
set -euo pipefail

cat <<'EOF' > /usr/local/sbin/ios-lab-idle-shutdown
#!/usr/bin/env bash
set -euo pipefail

IDLE_FILE="/var/tmp/ios-lab-idle-since"
IDLE_LIMIT_SECS=1800

has_ssh_session() {
    if [ -n "$(who 2>/dev/null || true)" ]; then
        return 0
    fi
    if ss -Htn state established 'sport = :22' 2>/dev/null | grep -q .; then
        return 0
    fi
    return 1
}

has_lab_process() {
    ps -eo args= | grep -E '(^|/|[[:space:]])(x86sim(-aot|-mcp|-dev|-serve)?|sweetpad|darlingserver|mtlvk|swift-build|swiftc|swift-frontend|ld64\.lld|xcodebuild)([[:space:]]|$)' \
        | grep -v -E 'ios-lab-idle-shutdown|grep' >/dev/null 2>&1
}

if has_ssh_session || has_lab_process; then
    rm -f "$IDLE_FILE"
    exit 0
fi

now=$(date +%s)
if [ ! -f "$IDLE_FILE" ]; then
    printf '%s\n' "$now" > "$IDLE_FILE"
    exit 0
fi

since=$(cat "$IDLE_FILE" 2>/dev/null || printf '%s\n' "$now")
if ! [[ "$since" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "$now" > "$IDLE_FILE"
    exit 0
fi

elapsed=$((now - since))
if [ "$elapsed" -ge "$IDLE_LIMIT_SECS" ]; then
    logger -t ios-lab-idle-shutdown "Idle for ${elapsed}s (>= ${IDLE_LIMIT_SECS}s) with no ssh and no lab processes; powering off"
    rm -f "$IDLE_FILE"
    systemctl poweroff
fi
EOF
chmod 0755 /usr/local/sbin/ios-lab-idle-shutdown

cat <<'EOF' > /etc/systemd/system/ios-lab-idle-shutdown.service
[Unit]
Description=Stop VM after 30 minutes idle

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ios-lab-idle-shutdown
EOF

cat <<'EOF' > /etc/systemd/system/ios-lab-idle-shutdown.timer
[Unit]
Description=Check idle state every minute for ios-lab-idle-shutdown

[Timer]
OnBootSec=1min
OnUnitActiveSec=1min
AccuracySec=5s

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now ios-lab-idle-shutdown.timer
