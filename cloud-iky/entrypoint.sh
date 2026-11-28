#!/bin/bash
source /opt/cloud-iky/lib/common.sh

ensure_dirs

echo ""
echo "========================================"
echo "        CLOUD-IKY VPS SYSTEM"
echo "========================================"
echo ""

if is_setup_done; then
    domain=$(jq -r '.domain' "$CLOUDIKY_PARENT_META")
    log "INFO" "Setup sudah selesai sebelumnya. Domain aktif: ${domain}"
    echo "Setup sudah selesai. Domain aktif: ${domain}"
    echo "Ketik 'cloudiky status' untuk cek status sistem."
else
    echo "Setup belum selesai."
    echo "Jalankan: cloudiky setup"
fi

echo ""

mkdir -p /home/container/bin
ln -sf /opt/cloud-iky/setup/cloudiky-cli.sh /home/container/bin/cloudiky
chmod +x /opt/cloud-iky/setup/cloudiky-cli.sh
export PATH="/home/container/bin:${PATH}"

exec /bin/bash
