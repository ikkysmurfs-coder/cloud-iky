#!/bin/bash
source /opt/cloud-iky/lib/common.sh

rootfs_template_path() {
    local distro="$1"
    case "$distro" in
        ubuntu) echo "${CLOUDIKY_TEMPLATES_DIR}/ubuntu-24.04" ;;
        debian) echo "${CLOUDIKY_TEMPLATES_DIR}/debian-12" ;;
        *) echo "" ;;
    esac
}

template_is_complete() {
    local template_dir="$1"
    [ -f "${template_dir}/.cloudiky-complete" ]
}

rootfs_prepare() {
    local vps_id="$1"
    local distro="$2"

    mkdir -p "$CLOUDIKY_MOUNTS_DIR"

    local template
    template=$(rootfs_template_path "$distro")
    [ -z "$template" ] && die "Distro tidak dikenal: ${distro}"
    template_is_complete "$template" || die "Template ${distro} belum siap, jalankan wizard dulu"

    local target="${CLOUDIKY_MOUNTS_DIR}/${vps_id}"
    mkdir -p "$target"

    rsync -aHAX "${template}/" "${target}/" || die "Gagal menyalin template ke rootfs ${vps_id}"

    echo "$target"
}

rootfs_destroy() {
    local vps_id="$1"
    rm -rf "${CLOUDIKY_MOUNTS_DIR}/${vps_id}"
}

rootfs_mount_path() {
    local vps_id="$1"
    echo "${CLOUDIKY_MOUNTS_DIR}/${vps_id}"
}

rootfs_disk_usage_bytes() {
    local vps_id="$1"
    du -sb "${CLOUDIKY_MOUNTS_DIR}/${vps_id}" 2>/dev/null | awk '{print $1}'
}
