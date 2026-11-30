#!/bin/bash
source /opt/cloud-iky/lib/common.sh

[ -f "$CLOUDIKY_PARENT_META" ] || die "Setup belum dijalankan."

PORT=$(jq -r '.gateway_port' "$CLOUDIKY_PARENT_META")
DOMAIN=$(jq -r '.domain' "$CLOUDIKY_PARENT_META")
PIDFILE="${CLOUDIKY_METADATA_DIR}/gateway.pid"
WATCHER_PIDFILE="${CLOUDIKY_METADATA_DIR}/watcher.pid"

if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    say "INFO" "Gateway sudah jalan."
else
    CLOUDIKY_GATEWAY_PORT="$PORT" nohup python3 /opt/cloud-iky/lib/ssh_gateway.py \
        >> "${CLOUDIKY_LOGS_DIR}/ssh-gateway.out" 2>&1 &
    echo $! > "$PIDFILE"
    sleep 2
fi

if [ -f "$WATCHER_PIDFILE" ] && kill -0 "$(cat "$WATCHER_PIDFILE")" 2>/dev/null; then
    say "INFO" "Subdomain watcher sudah jalan."
else
    nohup bash /opt/cloud-iky/setup/subdomain-watcher.sh >> "${CLOUDIKY_LOGS_DIR}/watcher.out" 2>&1 &
    echo $! > "$WATCHER_PIDFILE"
fi

if kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    tmp=$(mktemp)
    jq '.setup_status = "complete"' "$CLOUDIKY_PARENT_META" > "$tmp" && mv "$tmp" "$CLOUDIKY_PARENT_META"
    say "OK" "Gateway aktif."
    say "OK" "Install client: curl -fsSL https://${DOMAIN}/install/cloudiky-ssh | sh"
    say "OK" "Konek: cloudiky-ssh ${DOMAIN}/<vps_id>"
else
    die "Gateway gagal start, cek log: ${CLOUDIKY_LOGS_DIR}/ssh-gateway.out"
fi
