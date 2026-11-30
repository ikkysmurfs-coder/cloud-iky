#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/rootfs_manager.sh

ensure_dirs
FAIL=0

for bin in proot debootstrap jq ip setquota python3; do
    command -v "$bin" >/dev/null 2>&1 || { say "ERROR" "Komponen hilang: ${bin}"; FAIL=1; }
done
python3 -c 'import websockets' 2>/dev/null || { say "ERROR" "Modul python websockets hilang"; FAIL=1; }

if cgroup_v2_available && cgroup_v2_writable; then
    say "OK" "cgroups v2 aktif, resource limit penuh."
else
    say "WARN" "cgroups v2 tidak writable, pakai fallback ulimit/cpulimit."
fi

build_template() {
    local name="$1"
    local release="$2"
    local mirror="$3"
    local dir
    dir=$(rootfs_template_path "$name")

    if template_is_complete "$dir"; then
        say "OK" "Template ${name} sudah ada."
        return 0
    fi

    rm -rf "$dir"
    mkdir -p "$dir"
    say "BOOT" "Membangun template ${name}, tunggu sebentar ..."
    if proot -0 --link2symlink debootstrap --arch=amd64 "$release" "$dir" "$mirror" >> "$CLOUDIKY_LOG_FILE" 2>&1; then
        touch "${dir}/.cloudiky-complete"
        say "OK" "Template ${name} siap."
        return 0
    else
        say "ERROR" "Gagal bikin template ${name}, cek log."
        return 1
    fi
}

build_template "ubuntu" "noble" "http://archive.ubuntu.com/ubuntu/" || FAIL=1
build_template "debian" "bookworm" "http://deb.debian.org/debian/" || FAIL=1

if [ ! -f "$CLOUDIKY_PACKAGES_META" ]; then
    cat > "$CLOUDIKY_PACKAGES_META" <<JSONEOF
{"packages": [{"id":"cv1","number":1,"cpu":1,"ram_gb":1,"disk_gb":5},{"id":"cv2","number":2,"cpu":1,"ram_gb":2,"disk_gb":10}]}
JSONEOF
fi

mkdir -p "$CLOUDIKY_VPS_META_DIR"

if [ "$FAIL" -eq 0 ]; then
    touch "${CLOUDIKY_METADATA_DIR}/.step1_complete"
    exit 0
else
    exit 1
fi
