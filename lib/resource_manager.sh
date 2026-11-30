#!/bin/bash
source /opt/cloud-iky/lib/common.sh

CGROUP_ROOT="/sys/fs/cgroup"
CGROUP_SLICE="${CGROUP_ROOT}/cloudiky.slice"

cgroup_init_slice() {
    cgroup_v2_writable || return 1
    mkdir -p "$CGROUP_SLICE"
    for ctrl in cpu memory pids; do
        if grep -qw "$ctrl" "${CGROUP_ROOT}/cgroup.controllers" 2>/dev/null; then
            echo "+${ctrl}" > "${CGROUP_ROOT}/cgroup.subtree_control" 2>/dev/null
        fi
    done
    return 0
}

cgroup_create() {
    local vps_id="$1"
    local cpu_cores="$2"
    local ram_gb="$3"
    local pids_max="${4:-1024}"

    if ! cgroup_init_slice; then
        log "WARN" "cgroups v2 tidak writable, VPS ${vps_id} pakai fallback ulimit+cpulimit"
        return 1
    fi

    local cg_path="${CGROUP_SLICE}/${vps_id}"
    mkdir -p "$cg_path"

    local period=100000
    local quota=$((cpu_cores * period))
    echo "${quota} ${period}" > "${cg_path}/cpu.max" 2>/dev/null \
        || log "WARN" "Gagal set cpu.max untuk ${vps_id}"

    local ram_bytes=$((ram_gb * 1024 * 1024 * 1024))
    echo "$ram_bytes" > "${cg_path}/memory.max" 2>/dev/null \
        || log "WARN" "Gagal set memory.max untuk ${vps_id}"

    echo "$pids_max" > "${cg_path}/pids.max" 2>/dev/null \
        || log "WARN" "Gagal set pids.max untuk ${vps_id}"

    log "INFO" "Cgroup ${vps_id} dibuat: cpu=${cpu_cores} core, ram=${ram_gb}GB, pids=${pids_max}"
    echo "$cg_path"
}

cgroup_attach_pid() {
    local vps_id="$1"
    local pid="$2"
    echo "$pid" > "${CGROUP_SLICE}/${vps_id}/cgroup.procs" 2>/dev/null \
        || log "WARN" "Gagal attach PID ${pid} ke cgroup ${vps_id}"
}

cgroup_destroy() {
    local vps_id="$1"
    local cg_path="${CGROUP_SLICE}/${vps_id}"
    [ -d "$cg_path" ] && rmdir "$cg_path" 2>/dev/null
}

host_capacity_cpu() {
    nproc
}

host_capacity_ram_gb() {
    awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo
}

host_capacity_disk_gb() {
    df --output=avail -BG "$CLOUDIKY_ROOT" 2>/dev/null | tail -n1 | tr -dc '0-9'
}

allocated_totals() {
    local total_cpu=0
    local total_ram=0
    local total_disk=0
    local f
    for f in "${CLOUDIKY_VPS_META_DIR}"/*.json; do
        [ -e "$f" ] || continue
        [ "$(jq -r '.status' "$f")" = "active" ] || continue
        total_cpu=$((total_cpu + $(jq -r '.cpu' "$f")))
        total_ram=$((total_ram + $(jq -r '.ram_gb' "$f")))
        total_disk=$((total_disk + $(jq -r '.disk_gb' "$f")))
    done
    echo "${total_cpu} ${total_ram} ${total_disk}"
}

capacity_can_allocate() {
    local need_cpu="$1"
    local need_ram="$2"
    local need_disk="$3"

    read -r used_cpu used_ram used_disk <<< "$(allocated_totals)"

    local host_cpu host_ram host_disk
    host_cpu=$(host_capacity_cpu)
    host_ram=$(host_capacity_ram_gb)
    host_disk=$(host_capacity_disk_gb)

    if [ $((used_cpu + need_cpu)) -gt "$host_cpu" ]; then
        echo "CPU tidak cukup: dipakai ${used_cpu}, butuh ${need_cpu}, kapasitas host ${host_cpu} core"
        return 1
    fi
    if [ $((used_ram + need_ram)) -gt "$host_ram" ]; then
        echo "RAM tidak cukup: dipakai ${used_ram}GB, butuh ${need_ram}GB, kapasitas host ${host_ram}GB"
        return 1
    fi
    if [ $((used_disk + need_disk)) -gt "$host_disk" ]; then
        echo "Disk tidak cukup: dipakai ${used_disk}GB, butuh ${need_disk}GB, sisa disk host ${host_disk}GB"
        return 1
    fi
    return 0
}
