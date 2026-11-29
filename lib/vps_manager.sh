#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/rootfs_manager.sh
source /opt/cloud-iky/lib/resource_manager.sh
source /opt/cloud-iky/lib/package_manager.sh
source /opt/cloud-iky/lib/duration_manager.sh
source /opt/cloud-iky/lib/branding_manager.sh
source /opt/cloud-iky/lib/web_manager.sh

vps_create() {
    local pkg_number="$1"
    local username="$2"
    local password="$3"
    local distro="$4"
    local duration_raw="$5"

    [ -z "$username" ] || [ -z "$password" ] || [ -z "$distro" ] || [ -z "$duration_raw" ] \
        && die "Pemakaian: cv${pkg_number} <username> <password> <distro> <durasi>"

    if [ ! -f "${CLOUDIKY_METADATA_DIR}/.step1_complete" ] || [ ! -f "$CLOUDIKY_PARENT_META" ]; then
        die "Setup belum selesai. Jalankan 'cloudiky setup' dulu."
    fi

    local setup_status
    setup_status=$(jq -r '.setup_status' "$CLOUDIKY_PARENT_META")
    if [ "$setup_status" != "complete" ] && [ "$setup_status" != "pending_gateway" ]; then
        die "Pembuatan VPS masih terkunci. Selesaikan 'cloudiky setup' sampai status minimal pending_gateway."
    fi
    if [ "$setup_status" = "pending_gateway" ]; then
        log "WARN" "Status setup masih pending_gateway (SSH/Web Gateway belum aktif). VPS dibuat untuk keperluan uji Rootfs/Resource/VPS Manager, belum bisa diakses lewat domain sampai Gateway selesai."
    fi

    case "$distro" in
        ubuntu|debian) ;;
        *) die "Distro tidak didukung: ${distro} (pilihan: ubuntu, debian)" ;;
    esac

    if ! package_exists "$pkg_number"; then
        die "Paket CV${pkg_number} tidak ditemukan. Cek 'cloudiky status' atau tambah dulu pakai addv."
    fi

    local pkg_json cpu ram_gb disk_gb
    pkg_json=$(package_get "$pkg_number")
    cpu=$(echo "$pkg_json" | jq -r '.cpu')
    ram_gb=$(echo "$pkg_json" | jq -r '.ram_gb')
    disk_gb=$(echo "$pkg_json" | jq -r '.disk_gb')

    local capacity_err
    if ! capacity_err=$(capacity_can_allocate "$cpu" "$ram_gb" "$disk_gb"); then
        die "Gagal alokasi resource untuk CV${pkg_number}: ${capacity_err}"
    fi

    local vps_id
    vps_id=$(next_vps_id)
    log "INFO" "Membuat VPS ${vps_id} (CV${pkg_number}, ${distro}, durasi ${duration_raw}) ..."

    local rootfs
    rootfs=$(rootfs_prepare "$vps_id" "$distro" "$disk_gb") || die "Gagal menyiapkan rootfs ${vps_id}"

    cgroup_create "$vps_id" "$cpu" "$ram_gb" >/dev/null

    if [ "$username" = "root" ]; then
        proot -0 --link2symlink -r "$rootfs" /bin/bash -c "echo 'root:${password}' | chpasswd" \
            || die "Gagal set password root di ${vps_id}"
    else
        proot -0 --link2symlink -r "$rootfs" /usr/sbin/useradd -m -s /bin/bash "$username" \
            || die "Gagal membuat user ${username} di ${vps_id}"
        proot -0 --link2symlink -r "$rootfs" /bin/bash -c "echo '${username}:${password}' | chpasswd" \
            || die "Gagal set password ${username} di ${vps_id}"
        proot -0 --link2symlink -r "$rootfs" usermod -aG sudo "$username" 2>/dev/null
    fi

    local password_hash
    password_hash=$(openssl passwd -6 "$password")

    local created_epoch expires_epoch
    created_epoch=$(date +%s)
    expires_epoch=$(compute_expiry_epoch "$duration_raw" "$created_epoch")

    install_duration_command "$rootfs" "$vps_id" "$created_epoch" "$expires_epoch" "$duration_raw"
    install_login_branding "$rootfs"
    install_host_command "$rootfs"

    local parent_domain
    parent_domain=$(jq -r '.domain' "$CLOUDIKY_PARENT_META")
    echo "DOMAIN=${parent_domain}" >> "${rootfs}/etc/cloudiky/vps.env"

    log "INFO" "Mencoba pasang unzip di rootfs ${vps_id} (best-effort, butuh koneksi internet) ..."
    proot -0 --link2symlink -r "$rootfs" apt-get update -qq >/dev/null 2>&1 \
        && proot -0 --link2symlink -r "$rootfs" apt-get install -y -qq unzip >/dev/null 2>&1 \
        || log "WARN" "Gagal pasang unzip otomatis di ${vps_id}, user bisa install manual: apt install unzip"

    echo "cloudiky" > "${rootfs}/etc/hostname"
    sed -i "s/^root:.*/root:${password_hash}:19000:0:99999:7:::/" "${rootfs}/etc/shadow" 2>/dev/null || true

    cat > "${CLOUDIKY_VPS_META_DIR}/${vps_id}.json" <<EOF
{
  "id": "${vps_id}",
  "username": "${username}",
  "password_hash": "${password_hash}",
  "distro": "${distro}",
  "package": "cv${pkg_number}",
  "cpu": ${cpu},
  "ram_gb": ${ram_gb},
  "disk_gb": ${disk_gb},
  "created_at": ${created_epoch},
  "expires_at": ${expires_epoch},
  "duration_raw": "${duration_raw}",
  "status": "active",
  "rootfs_path": "${rootfs}"
}
EOF

    cat > "${CLOUDIKY_VPS_META_DIR}/${vps_id}-launch.sh" <<EOF
#!/bin/bash
proot -r "${rootfs}" -w "/root" -b /proc -b /sys -b /dev \\
    -b "${CLOUDIKY_WEB_DIR}:/var/lib/cloudiky-web" \\
    --kill-on-exit -0 \\
    /bin/bash -l
EOF
    chmod +x "${CLOUDIKY_VPS_META_DIR}/${vps_id}-launch.sh"

    log "INFO" "VPS ${vps_id} berhasil dibuat."
    echo ""
    echo "VPS berhasil dibuat."
    echo "ID VPS     : ${vps_id}"
    echo "Username   : ${username}"
    echo "Distro     : ${distro}"
    echo "Paket      : CV${pkg_number} (${cpu} core, ${ram_gb}GB RAM, ${disk_gb}GB disk)"
    echo "Durasi     : ${duration_raw}"
    echo "Rootfs     : ${rootfs}"
    echo ""
    echo "Uji manual sebelum SSH Gateway siap:"
    echo "  bash ${CLOUDIKY_VPS_META_DIR}/${vps_id}-launch.sh"
}
