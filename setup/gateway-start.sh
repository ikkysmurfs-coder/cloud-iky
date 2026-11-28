#!/bin/bash
source /opt/cloud-iky/lib/common.sh

[ -f "$CLOUDIKY_PARENT_META" ] || die "Setup belum dijalankan. Jalankan 'cloudiky setup' dulu."

PORT=$(jq -r '.gateway_port' "$CLOUDIKY_PARENT_META")
DOMAIN=$(jq -r '.domain' "$CLOUDIKY_PARENT_META")

PIDFILE="${CLOUDIKY_METADATA_DIR}/gateway.pid"

if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    echo "SSH Gateway sudah berjalan (PID $(cat "$PIDFILE")) di port ${PORT}."
    exit 0
fi

echo "Menjalankan SSH Gateway di port ${PORT} ..."
CLOUDIKY_GATEWAY_PORT="$PORT" nohup python3 /opt/cloud-iky/lib/ssh_gateway.py \
    >> "${CLOUDIKY_LOGS_DIR}/ssh-gateway.out" 2>&1 &
echo $! > "$PIDFILE"

sleep 2

if kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    echo "SSH Gateway berhasil dijalankan (PID $(cat "$PIDFILE"))."

    tmp=$(mktemp)
    jq '.setup_status = "complete"' "$CLOUDIKY_PARENT_META" > "$tmp" && mv "$tmp" "$CLOUDIKY_PARENT_META"
    log "INFO" "SSH Gateway aktif di port ${PORT}. Status setup diubah jadi complete."

    echo ""
    echo "Status setup sekarang: complete"
    echo "Install client (Termux/Linux/VPS mana saja, tanpa dependency apapun):"
    echo '  for p in 443 2053 2083 2087 2096 8443; do curl -fsSL "https://'"${DOMAIN}"':${p}/install/cloudiky-ssh" -o /tmp/cik.sh 2>/dev/null && break; done; sh /tmp/cik.sh'
    echo "Setelah itu konek tanpa port sama sekali: cloudiky-ssh ${DOMAIN}/<vps_id>"
else
    log "ERROR" "SSH Gateway gagal start, cek ${CLOUDIKY_LOGS_DIR}/ssh-gateway.out"
    die "Gagal menjalankan SSH Gateway. Cek log: ${CLOUDIKY_LOGS_DIR}/ssh-gateway.out"
fi
