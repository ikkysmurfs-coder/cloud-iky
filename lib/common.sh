#!/bin/bash

CLOUDIKY_ROOT="/home/container/cloud-iky"
CLOUDIKY_ROOTFS_DIR="${CLOUDIKY_ROOT}/rootfs"
CLOUDIKY_METADATA_DIR="${CLOUDIKY_ROOT}/metadata"
CLOUDIKY_PACKAGES_DIR="${CLOUDIKY_ROOT}/packages"
CLOUDIKY_WEB_DIR="${CLOUDIKY_ROOT}/web"
CLOUDIKY_LOGS_DIR="${CLOUDIKY_ROOT}/logs"
CLOUDIKY_TEMPLATES_DIR="${CLOUDIKY_ROOT}/templates"
CLOUDIKY_MOUNTS_DIR="${CLOUDIKY_ROOT}/mounts"
CLOUDIKY_FAKEPROC_DIR="${CLOUDIKY_METADATA_DIR}/fakeproc"

CLOUDIKY_PARENT_META="${CLOUDIKY_METADATA_DIR}/parent.json"
CLOUDIKY_VPS_META_DIR="${CLOUDIKY_METADATA_DIR}/vps"
CLOUDIKY_PACKAGES_META="${CLOUDIKY_PACKAGES_DIR}/packages.json"
CLOUDIKY_COUNTER_FILE="${CLOUDIKY_METADATA_DIR}/counter.txt"

CLOUDIKY_LOG_FILE="${CLOUDIKY_LOGS_DIR}/cloudiky.log"
CLOUDIKY_DOWNLOADS_COUNTER="${CLOUDIKY_METADATA_DIR}/downloads.count"
CLOUDIKY_CONNECTIONS_COUNTER="${CLOUDIKY_METADATA_DIR}/connections.count"
CLOUDIKY_BOOT_TIME_FILE="${CLOUDIKY_METADATA_DIR}/boot_time.epoch"

C_RESET='\033[0m'
C_BOLD='\033[1m'
C_CYAN='\033[1;36m'
C_GREEN='\033[1;32m'
C_YELLOW='\033[1;33m'
C_RED='\033[1;31m'
C_BLUE='\033[1;34m'

say() {
    local tag="$1"
    shift
    local color="$C_CYAN"
    case "$tag" in
        BOOT) color="$C_CYAN" ;;
        OK) color="$C_GREEN" ;;
        WARN) color="$C_YELLOW" ;;
        ERROR) color="$C_RED" ;;
        INFO) color="$C_BLUE" ;;
    esac
    echo -e "${color}[${tag}]${C_RESET} $*"
}

log() {
    local level="$1"
    shift
    local msg="$*"
    local ts
    ts=$(date '+%Y-%m-%d %H:%M:%S')
    mkdir -p "$CLOUDIKY_LOGS_DIR"
    echo "[${ts}] [${level}] ${msg}" >> "$CLOUDIKY_LOG_FILE"
}

die() {
    say "ERROR" "$*"
    log "ERROR" "$*"
    exit 1
}

ensure_dirs() {
    mkdir -p "$CLOUDIKY_ROOTFS_DIR" "$CLOUDIKY_METADATA_DIR" "$CLOUDIKY_PACKAGES_DIR" \
        "$CLOUDIKY_WEB_DIR" "$CLOUDIKY_LOGS_DIR" "$CLOUDIKY_TEMPLATES_DIR" \
        "$CLOUDIKY_VPS_META_DIR" "$CLOUDIKY_MOUNTS_DIR" "$CLOUDIKY_FAKEPROC_DIR"
}

counter_init() {
    [ -f "$CLOUDIKY_DOWNLOADS_COUNTER" ] || echo 0 > "$CLOUDIKY_DOWNLOADS_COUNTER"
    [ -f "$CLOUDIKY_CONNECTIONS_COUNTER" ] || echo 0 > "$CLOUDIKY_CONNECTIONS_COUNTER"
}

counter_increment() {
    local file="$1"
    local val
    val=$(cat "$file" 2>/dev/null || echo 0)
    echo $((val + 1)) > "$file"
}

counter_get() {
    cat "$1" 2>/dev/null || echo 0
}

is_setup_done() {
    [ -f "$CLOUDIKY_PARENT_META" ] && [ "$(jq -r '.setup_status // empty' "$CLOUDIKY_PARENT_META" 2>/dev/null)" = "complete" ]
}

get_public_ip() {
    curl -fsSL --max-time 5 https://api.ipify.org 2>/dev/null || \
    curl -fsSL --max-time 5 https://ifconfig.me 2>/dev/null
}

check_port_reachable() {
    local host="$1"
    local port="$2"
    timeout 5 bash -c "echo > /dev/tcp/${host}/${port}" 2>/dev/null
}

check_domain_resolves() {
    local domain="$1"
    local resolved
    resolved=$(dig +short "$domain" | tail -n1)
    [ -n "$resolved" ]
}

cgroup_v2_available() {
    [ -d /sys/fs/cgroup ] && [ -f /sys/fs/cgroup/cgroup.controllers ]
}

cgroup_v2_writable() {
    cgroup_v2_available || return 1
    local test_dir="/sys/fs/cgroup/cloud-iky-write-test"
    mkdir "$test_dir" 2>/dev/null
    local ok=$?
    rmdir "$test_dir" 2>/dev/null
    [ "$ok" -eq 0 ]
}

next_vps_id() {
    ensure_dirs
    local counter=1
    if [ -f "$CLOUDIKY_COUNTER_FILE" ]; then
        counter=$(($(cat "$CLOUDIKY_COUNTER_FILE") + 1))
    fi
    echo "$counter" > "$CLOUDIKY_COUNTER_FILE"
    printf "iky%03d" "$counter"
}

print_banner() {
    echo -e "${C_CYAN}"
    cat << 'ASCIIEOF'
   CLOUD-IKY
   ██████╗██╗      ██████╗ ██╗   ██╗██████╗       ██╗██╗  ██╗██╗   ██╗
  ██╔════╝██║     ██╔═══██╗██║   ██║██╔══██╗      ██║██║ ██╔╝╚██╗ ██╔╝
  ██║     ██║     ██║   ██║██║   ██║██║  ██║█████╗██║█████╔╝  ╚████╔╝
  ██║     ██║     ██║   ██║██║   ██║██║  ██║╚════╝██║██╔═██╗   ╚██╔╝
  ╚██████╗███████╗╚██████╔╝╚██████╔╝██████╔╝      ██║██║  ██╗   ██║
   ╚═════╝╚══════╝ ╚═════╝  ╚═════╝ ╚═════╝       ╚═╝╚═╝  ╚═╝   ╚═╝
ASCIIEOF
    echo -e "${C_RESET}"
}

print_welcome_table() {
    counter_init
    mkdir -p "$CLOUDIKY_VPS_META_DIR"

    local total_vps=0
    local alive_vps=0
    local f pid

    for f in "${CLOUDIKY_VPS_META_DIR}"/*.json; do
        [ -e "$f" ] || continue
        total_vps=$((total_vps + 1))
        pid=$(jq -r '.pid // empty' "$f" 2>/dev/null)
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            alive_vps=$((alive_vps + 1))
        fi
    done

    local downloads connections
    downloads=$(counter_get "$CLOUDIKY_DOWNLOADS_COUNTER")
    connections=$(counter_get "$CLOUDIKY_CONNECTIONS_COUNTER")

    local boot_epoch now diff rh rm
    boot_epoch=$(cat "$CLOUDIKY_BOOT_TIME_FILE" 2>/dev/null || date +%s)
    now=$(date +%s)
    diff=$((now - boot_epoch))
    rh=$((diff / 3600))
    rm=$(((diff % 3600) / 60))

    echo -e "${C_BOLD}┌────────────────────────────────────────────┐${C_RESET}"
    printf "${C_BOLD}│${C_RESET} %-21s : %-18s ${C_BOLD}│${C_RESET}\n" "Total VPS" "$total_vps"
    printf "${C_BOLD}│${C_RESET} %-21s : %-18s ${C_BOLD}│${C_RESET}\n" "VPS Hidup" "$alive_vps"
    printf "${C_BOLD}│${C_RESET} %-21s : %-18s ${C_BOLD}│${C_RESET}\n" "Total Client Download" "$downloads"
    printf "${C_BOLD}│${C_RESET} %-21s : %-18s ${C_BOLD}│${C_RESET}\n" "Total Koneksi VPS" "$connections"
    printf "${C_BOLD}│${C_RESET} %-21s : %-18s ${C_BOLD}│${C_RESET}\n" "Total Runtime Parent" "${rh}j ${rm}m"
    echo -e "${C_BOLD}└────────────────────────────────────────────┘${C_RESET}"
}
