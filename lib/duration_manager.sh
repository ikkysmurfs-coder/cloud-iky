#!/bin/bash
source /opt/cloud-iky/lib/common.sh

duration_to_seconds() {
    local raw="$1"
    [ "$raw" = "0" ] && { echo 0; return; }

    local num unit
    num="${raw%?}"
    unit="${raw: -1}"

    if ! [[ "$num" =~ ^[0-9]+$ ]]; then
        die "Format durasi tidak valid: ${raw}"
    fi

    case "$unit" in
        m) echo $((num * 60)) ;;
        h) echo $((num * 3600)) ;;
        d) echo $((num * 86400)) ;;
        y) echo $((num * 31536000)) ;;
        *) die "Satuan durasi tidak dikenal: ${unit} (gunakan m/h/d/y atau 0)" ;;
    esac
}

compute_expiry_epoch() {
    local raw="$1"
    local created_epoch="$2"
    local seconds
    seconds=$(duration_to_seconds "$raw")
    if [ "$seconds" -eq 0 ]; then
        echo 0
    else
        echo $((created_epoch + seconds))
    fi
}

install_duration_command() {
    local rootfs="$1"
    local vps_id="$2"
    local created_epoch="$3"
    local expires_epoch="$4"
    local raw="$5"

    mkdir -p "${rootfs}/etc/cloudiky"
    cat > "${rootfs}/etc/cloudiky/vps.env" <<EOF
VPS_ID=${vps_id}
CREATED_AT=${created_epoch}
EXPIRES_AT=${expires_epoch}
DURATION_RAW=${raw}
EOF

    mkdir -p "${rootfs}/usr/local/bin"
    cat > "${rootfs}/usr/local/bin/duration" <<'DUREOF'
#!/bin/bash
source /etc/cloudiky/vps.env

RESET='\033[0m'
BOLD='\033[1m'
CYAN='\033[1;36m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
RED='\033[1;31m'

disk_used=$(du -sb --exclude=/proc --exclude=/sys --exclude=/dev / 2>/dev/null | awk '{print $1}')
disk_used_gb=$(awk -v b="${disk_used:-0}" 'BEGIN{printf "%.2f", b/1024/1024/1024}')
disk_quota="${DISK_GB:-?}"

mem_total=$(awk '/MemTotal/ {print $2}' /proc/meminfo 2>/dev/null)
mem_total_gb=$(awk -v k="${mem_total:-0}" 'BEGIN{printf "%.1f", k/1024/1024}')
cpu_cores=$(nproc 2>/dev/null || echo "?")

echo -e "${BOLD}┌────────────────────────────────────────────┐${RESET}"
printf "${BOLD}│${RESET} ${CYAN}VPS %-39s${RESET} ${BOLD}│${RESET}\n" "${VPS_ID}"
echo -e "${BOLD}├────────────────────────────────────────────┤${RESET}"
printf "${BOLD}│${RESET} %-12s: %-29s ${BOLD}│${RESET}\n" "CPU"  "${cpu_cores} core"
printf "${BOLD}│${RESET} %-12s: %-29s ${BOLD}│${RESET}\n" "RAM"  "${mem_total_gb} GB"
printf "${BOLD}│${RESET} %-12s: %-29s ${BOLD}│${RESET}\n" "Disk" "${disk_used_gb} GB / ${disk_quota} GB"
echo -e "${BOLD}├────────────────────────────────────────────┤${RESET}"

if [ "${EXPIRES_AT}" = "0" ]; then
    printf "${BOLD}│${RESET} %-12s: ${GREEN}%-29s${RESET} ${BOLD}│${RESET}\n" "Durasi" "permanen"
else
    now=$(date +%s)
    remaining=$((EXPIRES_AT - now))
    printf "${BOLD}│${RESET} %-12s: %-29s ${BOLD}│${RESET}\n" "Dibuat" "$(date -d @${CREATED_AT} '+%Y-%m-%d %H:%M')"
    printf "${BOLD}│${RESET} %-12s: %-29s ${BOLD}│${RESET}\n" "Kedaluwarsa" "$(date -d @${EXPIRES_AT} '+%Y-%m-%d %H:%M')"
    if [ "$remaining" -le 0 ]; then
        printf "${BOLD}│${RESET} %-12s: ${RED}%-29s${RESET} ${BOLD}│${RESET}\n" "Status" "SUDAH KEDALUWARSA"
    else
        days=$((remaining / 86400))
        hours=$(((remaining % 86400) / 3600))
        minutes=$(((remaining % 3600) / 60))
        color="$GREEN"
        [ "$days" -lt 3 ] && color="$YELLOW"
        [ "$days" -lt 1 ] && color="$RED"
        printf "${BOLD}│${RESET} %-12s: ${color}%-29s${RESET} ${BOLD}│${RESET}\n" "Sisa waktu" "${days}h ${hours}j ${minutes}m"
    fi
fi
echo -e "${BOLD}└────────────────────────────────────────────┘${RESET}"
DUREOF
    chmod +x "${rootfs}/usr/local/bin/duration"
}
