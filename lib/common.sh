#!/bin/bash

CLOUDIKY_ROOT="/home/container/cloud-iky"
CLOUDIKY_ROOTFS_DIR="${CLOUDIKY_ROOT}/rootfs"
CLOUDIKY_METADATA_DIR="${CLOUDIKY_ROOT}/metadata"
CLOUDIKY_PACKAGES_DIR="${CLOUDIKY_ROOT}/packages"
CLOUDIKY_WEB_DIR="${CLOUDIKY_ROOT}/web"
CLOUDIKY_LOGS_DIR="${CLOUDIKY_ROOT}/logs"
CLOUDIKY_TEMPLATES_DIR="${CLOUDIKY_ROOT}/templates"

CLOUDIKY_PARENT_META="${CLOUDIKY_METADATA_DIR}/parent.json"
CLOUDIKY_VPS_META_DIR="${CLOUDIKY_METADATA_DIR}/vps"
CLOUDIKY_PACKAGES_META="${CLOUDIKY_PACKAGES_DIR}/packages.json"
CLOUDIKY_COUNTER_FILE="${CLOUDIKY_METADATA_DIR}/counter.txt"

CLOUDIKY_LOG_FILE="${CLOUDIKY_LOGS_DIR}/cloudiky.log"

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
    echo "ERROR: $*"
    log "ERROR" "$*"
    exit 1
}

ensure_dirs() {
    mkdir -p "$CLOUDIKY_ROOTFS_DIR" "$CLOUDIKY_METADATA_DIR" "$CLOUDIKY_PACKAGES_DIR" \
        "$CLOUDIKY_WEB_DIR" "$CLOUDIKY_LOGS_DIR" "$CLOUDIKY_TEMPLATES_DIR" "$CLOUDIKY_VPS_META_DIR"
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
    local ip="$2"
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
