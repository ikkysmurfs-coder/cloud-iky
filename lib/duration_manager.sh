#!/bin/bash
source /opt/cloud-iky/lib/common.sh

duration_to_seconds() {
    local raw="$1"
    [ "$raw" = "0" ] && { echo 0; return; }

    local num unit
    num="${raw%?}"
    unit="${raw: -1}"

    if ! [[ "$num" =~ ^[0-9]+$ ]]; then
        die "Format durasi tidak valid: ${raw}"
    fi

    case "$unit" in
        m) echo $((num * 60)) ;;
        h) echo $((num * 3600)) ;;
        d) echo $((num * 86400)) ;;
        y) echo $((num * 31536000)) ;;
        *) die "Satuan durasi tidak dikenal: ${unit} (gunakan m/h/d/y atau 0)" ;;
    esac
}

compute_expiry_epoch() {
    local raw="$1"
    local created_epoch="$2"
    local seconds
    seconds=$(duration_to_seconds "$raw")
    if [ "$seconds" -eq 0 ]; then
        echo 0
    else
        echo $((created_epoch + seconds))
    fi
}

install_duration_command() {
    local rootfs="$1"
    local vps_id="$2"
    local created_epoch="$3"
    local expires_epoch="$4"
    local raw="$5"

    mkdir -p "${rootfs}/etc/cloudiky"
    cat > "${rootfs}/etc/cloudiky/vps.env" <<EOF
VPS_ID=${vps_id}
CREATED_AT=${created_epoch}
EXPIRES_AT=${expires_epoch}
DURATION_RAW=${raw}
EOF

    mkdir -p "${rootfs}/usr/local/bin"
    cat > "${rootfs}/usr/local/bin/duration" <<'DUREOF'
#!/bin/bash
source /etc/cloudiky/vps.env

echo "VPS ID         : ${VPS_ID}"
echo "Durasi         : ${DURATION_RAW}"

if [ "${EXPIRES_AT}" = "0" ]; then
    echo "Status         : Tidak kedaluwarsa (permanen)"
    exit 0
fi

now=$(date +%s)
remaining=$((EXPIRES_AT - now))

echo "Dibuat pada    : $(date -d @${CREATED_AT} '+%Y-%m-%d %H:%M:%S')"
echo "Kedaluwarsa    : $(date -d @${EXPIRES_AT} '+%Y-%m-%d %H:%M:%S')"

if [ "$remaining" -le 0 ]; then
    echo "Status         : SUDAH KEDALUWARSA"
else
    days=$((remaining / 86400))
    hours=$(((remaining % 86400) / 3600))
    minutes=$(((remaining % 3600) / 60))
    echo "Sisa waktu     : ${days} hari ${hours} jam ${minutes} menit"
fi
DUREOF
    chmod +x "${rootfs}/usr/local/bin/duration"
}
