#!/bin/bash
source /opt/cloud-iky/lib/common.sh

[ -f "${CLOUDIKY_METADATA_DIR}/.step1_complete" ] || die "Step 1 belum selesai."

say "BOOT" "Mendeteksi IP publik ..."
PUBLIC_IP=$(get_public_ip)
[ -z "$PUBLIC_IP" ] && die "Gagal mendeteksi IP publik."
say "OK" "IP publik: ${PUBLIC_IP}"

read -rp "Domain utama (contoh: cloud.iky.web.id): " DOMAIN
[ -z "$DOMAIN" ] && die "Domain tidak boleh kosong."

[ -z "$SERVER_PORT" ] && die "\$SERVER_PORT kosong, pastikan allocation server sudah dipasang di panel."
GATEWAY_PORT="$SERVER_PORT"

echo ""
echo -e "${C_BOLD}Tambahkan DNS record ini di Cloudflare:${C_RESET}"
echo -e "  Type  : A"
echo -e "  Name  : $(echo "$DOMAIN" | cut -d. -f1)"
echo -e "  IPv4  : ${PUBLIC_IP}"
echo -e "  Proxy : Proxied (Orange Cloud ON)"
echo ""

confirm=""
while [ "$confirm" != "d" ]; do
    read -rp "Ketik 'd' kalau sudah selesai nambah DNS record: " confirm
done

say "BOOT" "Memeriksa resolusi domain ..."
if check_domain_resolves "$DOMAIN"; then
    say "OK" "Domain terdeteksi."
else
    die "Domain belum resolve. Cek DNS record lalu jalankan ulang wizard."
fi

cat > "$CLOUDIKY_PARENT_META" <<JSONEOF
{
  "domain": "${DOMAIN}",
  "public_ip": "${PUBLIC_IP}",
  "gateway_port": ${GATEWAY_PORT},
  "setup_status": "pending_gateway",
  "configured_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
JSONEOF

say "OK" "Step 2 selesai."
