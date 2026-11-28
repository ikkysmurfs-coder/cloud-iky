#!/bin/bash
source /opt/cloud-iky/lib/common.sh

echo "=== CLOUD-IKY SETUP - STEP 1: INSTALL ==="
echo ""

ensure_dirs
log "INFO" "Direktori sistem disiapkan di ${CLOUDIKY_ROOT}"

CHECK_FAIL=0

check() {
    local label="$1"
    local cmd="$2"
    printf "%-45s" "$label"
    if eval "$cmd" >/dev/null 2>&1; then
        echo "[OK]"
    else
        echo "[GAGAL]"
        CHECK_FAIL=1
    fi
}

check "Proot terpasang" "command -v proot"
check "Debootstrap terpasang" "command -v debootstrap"
check "jq terpasang" "command -v jq"
check "iproute2 terpasang" "command -v ip"
check "quota tools terpasang" "command -v setquota"
check "python3 terpasang" "command -v python3"
check "websockets python module" "python3 -c 'import websockets'"

echo ""
echo ">> Verifikasi cgroups v2 ..."
if cgroup_v2_available; then
    echo "cgroups v2 terdeteksi."
    if cgroup_v2_writable; then
        echo "cgroups v2 writable: OK"
    else
        echo "cgroups v2 TIDAK writable dari dalam container."
        echo "Ini wajib di-delegasikan dari sisi Wings/Docker host, bukan dari dalam egg."
        CHECK_FAIL=1
    fi
else
    echo "cgroups v2 TIDAK terdeteksi di /sys/fs/cgroup."
    CHECK_FAIL=1
fi

echo ""
echo ">> Menyiapkan template distro ..."

mkdir -p "${CLOUDIKY_TEMPLATES_DIR}/ubuntu-24.04" "${CLOUDIKY_TEMPLATES_DIR}/debian-12"

if [ -z "$(ls -A "${CLOUDIKY_TEMPLATES_DIR}/ubuntu-24.04" 2>/dev/null)" ]; then
    log "INFO" "Membuat template Ubuntu 24.04 via debootstrap ..."
    debootstrap --arch=amd64 noble "${CLOUDIKY_TEMPLATES_DIR}/ubuntu-24.04" http://archive.ubuntu.com/ubuntu/ \
        || { log "ERROR" "Gagal membuat template Ubuntu 24.04"; CHECK_FAIL=1; }
else
    echo "Template Ubuntu 24.04 sudah ada, dilewati."
fi

if [ -z "$(ls -A "${CLOUDIKY_TEMPLATES_DIR}/debian-12" 2>/dev/null)" ]; then
    log "INFO" "Membuat template Debian 12 via debootstrap ..."
    debootstrap --arch=amd64 bookworm "${CLOUDIKY_TEMPLATES_DIR}/debian-12" http://deb.debian.org/debian/ \
        || { log "ERROR" "Gagal membuat template Debian 12"; CHECK_FAIL=1; }
else
    echo "Template Debian 12 sudah ada, dilewati."
fi

echo ""
echo ">> Menyiapkan metadata paket default (CV1, CV2) ..."

if [ ! -f "$CLOUDIKY_PACKAGES_META" ]; then
    cat > "$CLOUDIKY_PACKAGES_META" <<EOF
{
  "packages": [
    { "id": "cv1", "number": 1, "cpu": 1, "ram_gb": 1, "disk_gb": 5 },
    { "id": "cv2", "number": 2, "cpu": 1, "ram_gb": 2, "disk_gb": 10 }
  ]
}
EOF
    log "INFO" "File paket default dibuat: ${CLOUDIKY_PACKAGES_META}"
else
    echo "Metadata paket sudah ada, dilewati."
fi

mkdir -p "$CLOUDIKY_VPS_META_DIR"

echo ""
if [ "$CHECK_FAIL" -eq 0 ]; then
    echo "STEP 1 SELESAI: semua komponen lolos pemeriksaan."
    touch "${CLOUDIKY_METADATA_DIR}/.step1_complete"
    exit 0
else
    echo "STEP 1 GAGAL: ada komponen yang belum lolos pemeriksaan di atas."
    echo "Perbaiki dulu sebelum lanjut ke step 2."
    exit 1
fi
