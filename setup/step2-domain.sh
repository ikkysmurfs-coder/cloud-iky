#!/bin/bash
source /opt/cloud-iky/lib/common.sh

echo ""
echo "=== CLOUD-IKY SETUP - STEP 2: KONFIGURASI DOMAIN ==="
echo ""

if [ ! -f "${CLOUDIKY_METADATA_DIR}/.step1_complete" ]; then
    die "Step 1 belum selesai. Jalankan 'cloudiky setup' dari awal."
fi

echo ">> Mendeteksi IP publik parent ..."
PUBLIC_IP=$(get_public_ip)
if [ -z "$PUBLIC_IP" ]; then
    die "Gagal mendeteksi IP publik. Cek koneksi internet container."
fi
echo "IP publik terdeteksi: ${PUBLIC_IP}"
echo ""

read -rp "Masukkan domain utama (contoh: cloud.iky.web.id): " DOMAIN
if [ -z "$DOMAIN" ]; then
    die "Domain tidak boleh kosong."
fi

echo ""
echo ">> Mendeteksi port gateway dari alokasi server ..."
if [ -z "$SERVER_PORT" ]; then
    die "Variable \$SERVER_PORT tidak ditemukan. Pastikan server dibuat dengan primary allocation terpasang (set 2053 atau 2083 di tab Network/Allocation panel)."
fi
GATEWAY_PORT="$SERVER_PORT"
echo "Port gateway terdeteksi dari allocation panel: ${GATEWAY_PORT}"

if [ "$GATEWAY_PORT" != "2053" ] && [ "$GATEWAY_PORT" != "2083" ]; then
    echo "Peringatan: port allocation ini (${GATEWAY_PORT}) di luar rekomendasi (2053/2083). Tetap dilanjutkan, tapi pastikan port ini juga dibuka di DNS/firewall Cloudflare kalau perlu."
fi

echo ""
echo "=== PANDUAN KONFIGURASI DNS CLOUDFLARE ==="
cat <<EOF
| Field   | Nilai                          |
|---------|---------------------------------|
| Type    | A                               |
| Name    | $(echo "$DOMAIN" | cut -d. -f1) |
| IPv4    | ${PUBLIC_IP}                    |
| Proxy   | Proxied (Orange Cloud ON)       |
| TTL     | Auto                            |
EOF

echo ""
read -rp "Tekan ENTER setelah DNS record dibuat di Cloudflare untuk lanjut verifikasi ..." _

echo ""
echo ">> Memeriksa resolusi domain ..."
if check_domain_resolves "$DOMAIN" "$PUBLIC_IP"; then
    echo "Domain ${DOMAIN} terdeteksi punya DNS record."
else
    log "ERROR" "Domain ${DOMAIN} belum resolve. Setup dibatalkan."
    die "Domain belum bisa di-resolve. Cek lagi DNS record di Cloudflare lalu ulangi step 2."
fi

echo ""
echo ">> Memeriksa konektivitas gateway di port ${GATEWAY_PORT} ..."
if check_port_reachable "127.0.0.1" "$GATEWAY_PORT"; then
    echo "Port ${GATEWAY_PORT} sudah listening secara lokal."
else
    echo "Port ${GATEWAY_PORT} BELUM listening (wajar jika SSH/Web Gateway belum diimplementasikan)."
    echo "Setup akan tetap ditandai menunggu gateway berjalan sebelum status jadi 'complete'."
fi

cat > "$CLOUDIKY_PARENT_META" <<EOF
{
  "domain": "${DOMAIN}",
  "public_ip": "${PUBLIC_IP}",
  "gateway_port": ${GATEWAY_PORT},
  "setup_status": "pending_gateway",
  "configured_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF

log "INFO" "Konfigurasi domain disimpan: domain=${DOMAIN} ip=${PUBLIC_IP} port=${GATEWAY_PORT}"

echo ""
echo "STEP 2 SELESAI."
echo "Status setup: pending_gateway (akan jadi 'complete' otomatis setelah SSH/Web Gateway aktif)."
echo "Pembuatan VPS anak (cv1/cv2) masih TERKUNCI sampai status 'complete'."
