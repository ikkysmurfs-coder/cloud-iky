#!/bin/bash
source /opt/cloud-iky/lib/common.sh

echo "=== CLOUD-IKY SETUP - STEP 1: INSTALL ==="
echo ""

ensure_dirs

CHECK_FAIL=0
RESOURCE_LIMIT_ENFORCED=1

check() {
    local label="$1"
    local cmd="$2"
    printf "%-40s" "$label"
    if eval "$cmd" >/dev/null 2>&1; then
        echo "[OK]"
    else
        echo "[GAGAL]"
        CHECK_FAIL=1
    fi
}

check "Proot" "command -v proot"
check "Debootstrap" "command -v debootstrap"
check "jq" "command -v jq"
check "iproute2" "command -v ip"
check "quota tools" "command -v setquota"
check "python3" "command -v python3"
check "websockets module" "python3 -c 'import websockets'"

echo ""
echo ">> Cgroups v2 (resource limit CPU/RAM per VPS) ..."
if cgroup_v2_available && cgroup_v2_writable; then
    echo "   [OK] writable, resource limit akan aktif penuh."
else
    RESOURCE_LIMIT_ENFORCED=0
    echo "   [PERINGATAN] cgroups v2 tidak writable dari dalam container."
    echo "   Ini wajib didelegasikan dari sisi Wings/Docker host (bukan dari egg),"
    echo "   di luar kendali admin panel. VPS tetap bisa dibuat, TAPI limit"
    echo "   CPU/RAM/disk belum beneran dipaksakan sampai host mengaktifkan ini."
fi
echo "$RESOURCE_LIMIT_ENFORCED" > "${CLOUDIKY_METADATA_DIR}/.resource_limit_enforced"

echo ""
echo ">> Menyiapkan template distro (sekali saja, bisa makan waktu) ..."

mkdir -p "${CLOUDIKY_TEMPLATES_DIR}/ubuntu-24.04" "${CLOUDIKY_TEMPLATES_DIR}/debian-12"

if [ -z "$(ls -A "${CLOUDIKY_TEMPLATES_DIR}/ubuntu-24.04" 2>/dev/null)" ]; then
    echo "   Membuat template Ubuntu 24.04 ..."
    proot -0 --link2symlink debootstrap --arch=amd64 noble "${CLOUDIKY_TEMPLATES_DIR}/ubuntu-24.04" http://archive.ubuntu.com/ubuntu/ \
        >> "${CLOUDIKY_LOG_FILE}" 2>&1 \
        && echo "   [OK] Ubuntu 24.04 siap." \
        || { echo "   [GAGAL] Ubuntu 24.04, cek log: ${CLOUDIKY_LOG_FILE}"; CHECK_FAIL=1; }
else
    echo "   Template Ubuntu 24.04 sudah ada, dilewati."
fi

if [ -z "$(ls -A "${CLOUDIKY_TEMPLATES_DIR}/debian-12" 2>/dev/null)" ]; then
    echo "   Membuat template Debian 12 ..."
    proot -0 --link2symlink debootstrap --arch=amd64 bookworm "${CLOUDIKY_TEMPLATES_DIR}/debian-12" http://deb.debian.org/debian/ \
        >> "${CLOUDIKY_LOG_FILE}" 2>&1 \
        && echo "   [OK] Debian 12 siap." \
        || { echo "   [GAGAL] Debian 12, cek log: ${CLOUDIKY_LOG_FILE}"; CHECK_FAIL=1; }
else
    echo "   Template Debian 12 sudah ada, dilewati."
fi

if [ ! -f "$CLOUDIKY_PACKAGES_META" ]; then
    cat > "$CLOUDIKY_PACKAGES_META" <<EOF
{
  "packages": [
    { "id": "cv1", "number": 1, "cpu": 1, "ram_gb": 1, "disk_gb": 5 },
    { "id": "cv2", "number": 2, "cpu": 1, "ram_gb": 2, "disk_gb": 10 }
  ]
}
EOF
fi

mkdir -p "$CLOUDIKY_VPS_META_DIR"

echo ""
if [ "$CHECK_FAIL" -eq 0 ]; then
    echo "STEP 1 SELESAI."
    touch "${CLOUDIKY_METADATA_DIR}/.step1_complete"
    exit 0
else
    echo "STEP 1 GAGAL: ada komponen di atas yang belum lolos."
    echo "Perbaiki dulu, lalu jalankan: cloudiky setup"
    exit 1
fi
