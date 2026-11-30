#!/bin/bash
source /opt/cloud-iky/lib/common.sh

generate_fake_proc() {
    local vps_id="$1"
    local cpu_cores="$2"
    local ram_gb="$3"
    local dir="${CLOUDIKY_FAKEPROC_DIR}/${vps_id}"
    mkdir -p "$dir"

    local mem_kb=$((ram_gb * 1024 * 1024))
    cat > "${dir}/meminfo" <<MEMEOF
MemTotal:       ${mem_kb} kB
MemFree:        $((mem_kb / 2)) kB
MemAvailable:   $((mem_kb / 2)) kB
Buffers:               0 kB
Cached:                0 kB
SwapCached:            0 kB
SwapTotal:             0 kB
SwapFree:              0 kB
MEMEOF

    : > "${dir}/cpuinfo"
    local i=0
    while [ "$i" -lt "$cpu_cores" ]; do
        cat >> "${dir}/cpuinfo" <<CPUEOF
processor	: ${i}
vendor_id	: CloudIky
model name	: Cloud-Iky vCPU
cpu MHz		: 2000.000
cache size	: 1024 KB

CPUEOF
        i=$((i + 1))
    done
}

vps_proot_cmd() {
    local vps_id="$1"
    local meta="${CLOUDIKY_VPS_META_DIR}/${vps_id}.json"
    local rootfs fake_dir ram pids_max

    rootfs=$(jq -r '.rootfs_path' "$meta")
    ram=$(jq -r '.ram_gb' "$meta")
    fake_dir="${CLOUDIKY_FAKEPROC_DIR}/${vps_id}"
    pids_max=512

    local cg_path="/sys/fs/cgroup/cloudiky.slice/${vps_id}"
    local prefix=""
    if [ ! -d "$cg_path" ]; then
        prefix="ulimit -v $((ram * 1024 * 1024)); ulimit -u ${pids_max}; "
    fi

    echo "${prefix}exec proot -r \"${rootfs}\" -w /root -b /proc -b /sys -b /dev -b \"${fake_dir}/meminfo:/proc/meminfo\" -b \"${fake_dir}/cpuinfo:/proc/cpuinfo\" -b \"${CLOUDIKY_WEB_DIR}:/var/lib/cloudiky-web\" --kill-on-exit -0 /bin/bash -l"
}

vps_anchor_launch() {
    local vps_id="$1"
    local meta="${CLOUDIKY_VPS_META_DIR}/${vps_id}.json"
    [ -f "$meta" ] || die "VPS ${vps_id} tidak ditemukan"

    local cmd
    cmd=$(vps_proot_cmd "$vps_id")

    nohup bash -c "$cmd" > "${CLOUDIKY_LOGS_DIR}/${vps_id}.log" 2>&1 &
    local pid=$!
    disown

    local cg_path="/sys/fs/cgroup/cloudiky.slice/${vps_id}"
    if [ -d "$cg_path" ]; then
        echo "$pid" > "${cg_path}/cgroup.procs" 2>/dev/null
    else
        local cpu_cores
        cpu_cores=$(jq -r '.cpu' "$meta")
        command -v cpulimit >/dev/null 2>&1 && cpulimit -p "$pid" -l $((cpu_cores * 100)) -z >/dev/null 2>&1 &
    fi

    local tmp
    tmp=$(mktemp)
    jq --argjson pid "$pid" '.pid = $pid | .status = "active"' "$meta" > "$tmp" && mv "$tmp" "$meta"

    say "OK" "VPS ${vps_id} jalan (PID ${pid})"
}

vps_is_alive() {
    local vps_id="$1"
    local meta="${CLOUDIKY_VPS_META_DIR}/${vps_id}.json"
    [ -f "$meta" ] || return 1
    local pid
    pid=$(jq -r '.pid // empty' "$meta")
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

vps_start() {
    local vps_id="$1"
    [ -z "$vps_id" ] && die "Pemakaian: start-vps <id-vps>"
    [ -f "${CLOUDIKY_VPS_META_DIR}/${vps_id}.json" ] || die "VPS ${vps_id} tidak ditemukan"
    if vps_is_alive "$vps_id"; then
        say "INFO" "VPS ${vps_id} sudah nyala."
        return 0
    fi
    vps_anchor_launch "$vps_id"
}

vps_stop() {
    local vps_id="$1"
    local sig="${2:-TERM}"
    [ -z "$vps_id" ] && die "Pemakaian: stop-vps <id-vps>"
    local meta="${CLOUDIKY_VPS_META_DIR}/${vps_id}.json"
    [ -f "$meta" ] || die "VPS ${vps_id} tidak ditemukan"

    local pid
    pid=$(jq -r '.pid // empty' "$meta")
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill -"$sig" "$pid" 2>/dev/null
        sleep 1
    fi

    local tmp
    tmp=$(mktemp)
    jq '.status = "stopped"' "$meta" > "$tmp" && mv "$tmp" "$meta"
    say "OK" "VPS ${vps_id} dihentikan (sinyal ${sig})"
}

vps_restart() {
    local vps_id="$1"
    [ -z "$vps_id" ] && die "Pemakaian: restart-vps <id-vps>"
    [ -f "${CLOUDIKY_VPS_META_DIR}/${vps_id}.json" ] || die "VPS ${vps_id} tidak ditemukan"
    vps_stop "$vps_id" TERM
    sleep 1
    vps_anchor_launch "$vps_id"
}

vps_delete() {
    local vps_id="$1"
    [ -z "$vps_id" ] && die "Pemakaian: del-vps <id-vps>"
    local meta="${CLOUDIKY_VPS_META_DIR}/${vps_id}.json"
    [ -f "$meta" ] || die "VPS ${vps_id} tidak ditemukan"

    vps_stop "$vps_id" KILL 2>/dev/null

    source /opt/cloud-iky/lib/rootfs_manager.sh
    source /opt/cloud-iky/lib/resource_manager.sh
    rootfs_destroy "$vps_id"
    cgroup_destroy "$vps_id"
    rm -rf "${CLOUDIKY_FAKEPROC_DIR}/${vps_id}"
    rm -f "$meta"

    say "OK" "VPS ${vps_id} dihapus total."
}

vps_status_table() {
    echo -e "${C_BOLD}┌──────────┬────────────┬──────────┬────────┬─────────┐${C_RESET}"
    printf "${C_BOLD}│${C_RESET} %-8s ${C_BOLD}│${C_RESET} %-10s ${C_BOLD}│${C_RESET} %-8s ${C_BOLD}│${C_RESET} %-6s ${C_BOLD}│${C_RESET} %-7s ${C_BOLD}│${C_RESET}\n" \
        "ID" "Username" "Distro" "Paket" "Status"
    echo -e "${C_BOLD}├──────────┼────────────┼──────────┼────────┼─────────┤${C_RESET}"

    local f id user distro pkg pid status_text status_color
    for f in "${CLOUDIKY_VPS_META_DIR}"/*.json; do
        [ -e "$f" ] || continue
        id=$(jq -r '.id' "$f")
        user=$(jq -r '.username' "$f")
        distro=$(jq -r '.distro' "$f")
        pkg=$(jq -r '.package' "$f")
        pid=$(jq -r '.pid // empty' "$f")
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            status_text="HIDUP"
            status_color="$C_GREEN"
        else
            status_text="MATI"
            status_color="$C_RED"
        fi
        printf "${C_BOLD}│${C_RESET} %-8s ${C_BOLD}│${C_RESET} %-10s ${C_BOLD}│${C_RESET} %-8s ${C_BOLD}│${C_RESET} %-6s ${C_BOLD}│${C_RESET} ${status_color}%-7s${C_RESET} ${C_BOLD}│${C_RESET}\n" \
            "$id" "$user" "$distro" "$pkg" "$status_text"
    done
    echo -e "${C_BOLD}└──────────┴────────────┴──────────┴────────┴─────────┘${C_RESET}"
}

status() {
    print_banner
    echo -e "${C_BOLD}Welcome Back, Dev.${C_RESET}"
    echo ""
    print_welcome_table
    echo ""
    if [ -f "$CLOUDIKY_PARENT_META" ]; then
        local domain setup_status
        domain=$(jq -r '.domain' "$CLOUDIKY_PARENT_META")
        setup_status=$(jq -r '.setup_status' "$CLOUDIKY_PARENT_META")
        echo -e "${C_BOLD}Domain${C_RESET}       : ${domain}"
        echo -e "${C_BOLD}Status Setup${C_RESET} : ${setup_status}"
    else
        echo -e "${C_YELLOW}Setup belum pernah dijalankan.${C_RESET}"
    fi
}

install_bare_commands() {
    mkdir -p /home/container/bin

    cat > /home/container/bin/status << 'WRAPEOF'
#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh
status
WRAPEOF

    cat > /home/container/bin/status-vps << 'WRAPEOF'
#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh
vps_status_table
WRAPEOF

    cat > /home/container/bin/start-vps << 'WRAPEOF'
#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh
vps_start "$1"
WRAPEOF

    cat > /home/container/bin/stop-vps << 'WRAPEOF'
#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh
vps_stop "$1" TERM
WRAPEOF

    cat > /home/container/bin/restart-vps << 'WRAPEOF'
#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh
vps_restart "$1"
WRAPEOF

    cat > /home/container/bin/kill-vps << 'WRAPEOF'
#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh
vps_stop "$1" KILL
WRAPEOF

    cat > /home/container/bin/del-vps << 'WRAPEOF'
#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh
vps_delete "$1"
WRAPEOF

    chmod +x /home/container/bin/status /home/container/bin/status-vps \
        /home/container/bin/start-vps /home/container/bin/stop-vps \
        /home/container/bin/restart-vps /home/container/bin/kill-vps \
        /home/container/bin/del-vps
}
