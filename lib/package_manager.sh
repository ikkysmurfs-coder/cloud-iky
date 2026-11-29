#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/resource_manager.sh

package_exists() {
    local number="$1"
    jq -e --argjson n "$number" '.packages[] | select(.number == $n)' "$CLOUDIKY_PACKAGES_META" >/dev/null 2>&1
}

package_get() {
    local number="$1"
    jq --argjson n "$number" '.packages[] | select(.number == $n)' "$CLOUDIKY_PACKAGES_META"
}

package_add() {
    local number="$1"
    local cpu="$2"
    local ram="$3"
    local disk="$4"

    if ! [[ "$number" =~ ^[0-9]+$ && "$cpu" =~ ^[0-9]+$ && "$ram" =~ ^[0-9]+$ && "$disk" =~ ^[0-9]+$ ]]; then
        die "Format salah. Pemakaian: addv <angka> <cpu> <ram_gb> <disk_gb>"
    fi

    if package_exists "$number"; then
        die "Paket CV${number} sudah ada. addv tidak bisa edit paket yang sudah ada."
    fi

    local host_cpu host_ram host_disk
    host_cpu=$(host_capacity_cpu)
    host_ram=$(host_capacity_ram_gb)
    host_disk=$(host_capacity_disk_gb)

    if [ "$cpu" -gt "$host_cpu" ] || [ "$ram" -gt "$host_ram" ] || [ "$disk" -gt "$host_disk" ]; then
        die "Spek paket CV${number} (cpu=${cpu}, ram=${ram}GB, disk=${disk}GB) melebihi kapasitas host (cpu=${host_cpu}, ram=${host_ram}GB, disk=${host_disk}GB)."
    fi

    local tmp
    tmp=$(mktemp)
    jq --argjson n "$number" --arg id "cv${number}" --argjson cpu "$cpu" --argjson ram "$ram" --argjson disk "$disk" \
        '.packages += [{"id": $id, "number": $n, "cpu": $cpu, "ram_gb": $ram, "disk_gb": $disk}]' \
        "$CLOUDIKY_PACKAGES_META" > "$tmp" && mv "$tmp" "$CLOUDIKY_PACKAGES_META"

    log "INFO" "Paket baru ditambahkan: CV${number} (cpu=${cpu}, ram=${ram}GB, disk=${disk}GB)"
    echo "Paket CV${number} berhasil ditambahkan: ${cpu} core, ${ram}GB RAM, ${disk}GB disk."

    regenerate_cv_commands
}

regenerate_cv_commands() {
    mkdir -p /home/container/bin
    [ -f "$CLOUDIKY_PACKAGES_META" ] || return 0

    local numbers
    numbers=$(jq -r '.packages[].number' "$CLOUDIKY_PACKAGES_META" 2>/dev/null)

    for n in $numbers; do
        cat > "/home/container/bin/cv${n}" << WRAPEOF
#!/bin/bash
source /opt/cloud-iky/lib/vps_manager.sh
vps_create ${n} "\$1" "\$2" "\$3" "\$4"
WRAPEOF
        chmod +x "/home/container/bin/cv${n}"
    done
}
