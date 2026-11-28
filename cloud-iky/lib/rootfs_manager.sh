#!/bin/bash
source /opt/cloud-iky/lib/common.sh

CLOUDIKY_IMAGES_DIR="${CLOUDIKY_ROOT}/images"
CLOUDIKY_MOUNTS_DIR="${CLOUDIKY_ROOT}/mounts"

rootfs_template_path() {
    local distro="$1"
    case "$distro" in
        ubuntu) echo "${CLOUDIKY_TEMPLATES_DIR}/ubuntu-24.04" ;;
        debian) echo "${CLOUDIKY_TEMPLATES_DIR}/debian-12" ;;
        *) echo "" ;;
    esac
}

rootfs_prepare() {
    local vps_id="$1"
    local distro="$2"
    local disk_gb="$3"

    mkdir -p "$CLOUDIKY_IMAGES_DIR" "$CLOUDIKY_MOUNTS_DIR"

    local template
    template=$(rootfs_template_path "$distro")
    [ -z "$template" ] && die "Distro tidak dikenal: ${distro}"
    [ -d "$template" ] || die "Template ${distro} belum ada, jalankan 'cloudiky setup' dulu"

    local image_path="${CLOUDIKY_IMAGES_DIR}/${vps_id}.img"
    local mount_path="${CLOUDIKY_MOUNTS_DIR}/${vps_id}"

    mkdir -p "$mount_path"

    log "INFO" "Membuat disk image ${disk_gb}GB untuk ${vps_id} ..."
    fallocate -l "${disk_gb}G" "$image_path" || dd if=/dev/zero of="$image_path" bs=1M count=$((disk_gb * 1024))
    mkfs.ext4 -q -F "$image_path" || die "Gagal format image ${image_path}"

    mount -o loop "$image_path" "$mount_path" || die "Gagal mount image ${vps_id}"

    log "INFO" "Menyalin template ${distro} ke rootfs ${vps_id} ..."
    rsync -aHAX "${template}/" "${mount_path}/" || die "Gagal menyalin template ke rootfs ${vps_id}"

    echo "$mount_path"
}

rootfs_destroy() {
    local vps_id="$1"
    local mount_path="${CLOUDIKY_MOUNTS_DIR}/${vps_id}"
    local image_path="${CLOUDIKY_IMAGES_DIR}/${vps_id}.img"

    if mountpoint -q "$mount_path" 2>/dev/null; then
        umount "$mount_path" || die "Gagal unmount rootfs ${vps_id}, cek proses yang masih pakai"
    fi
    rm -rf "$mount_path"
    rm -f "$image_path"
    log "INFO" "Rootfs dan disk image ${vps_id} dihapus"
}

rootfs_mount_path() {
    local vps_id="$1"
    echo "${CLOUDIKY_MOUNTS_DIR}/${vps_id}"
}
