#!/bin/bash
source /opt/cloud-iky/lib/common.sh

install_login_branding() {
    local rootfs="$1"

    rm -f "${rootfs}/etc/motd" "${rootfs}/etc/legal"
    rm -rf "${rootfs}/etc/update-motd.d"
    mkdir -p "${rootfs}/etc/update-motd.d"

    mkdir -p "${rootfs}/etc/profile.d"
    cat > "${rootfs}/etc/profile.d/99-cloudiky-welcome.sh" << 'BRANDEOF'
#!/bin/bash
[ -n "$CLOUDIKY_WELCOME_SHOWN" ] && return
export CLOUDIKY_WELCOME_SHOWN=1
[ -f /etc/cloudiky/vps.env ] || return
source /etc/cloudiky/vps.env

RESET='\033[0m'
BOLD='\033[1m'
CYAN='\033[1;36m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
RED='\033[1;31m'

echo -e "${CYAN}"
cat << 'ASCIIEOF'

   ██████╗██╗      ██████╗ ██╗   ██╗██████╗       ██╗██╗  ██╗██╗   ██╗
  ██╔════╝██║     ██╔═══██╗██║   ██║██╔══██╗      ██║██║ ██╔╝╚██╗ ██╔╝
  ██║     ██║     ██║   ██║██║   ██║██║  ██║█████╗██║█████╔╝  ╚████╔╝
  ██║     ██║     ██║   ██║██║   ██║██║  ██║╚════╝██║██╔═██╗   ╚██╔╝
  ╚██████╗███████╗╚██████╔╝╚██████╔╝██████╔╝      ██║██║  ██╗   ██║
   ╚═════╝╚══════╝ ╚═════╝  ╚═════╝ ╚═════╝       ╚═╝╚═╝  ╚═╝   ╚═╝

ASCIIEOF
echo -e "${RESET}"

echo -e "${BOLD}Welcome Back.${RESET}"
echo -e "VPS ID : ${CYAN}${VPS_ID}${RESET}"
echo ""

mem_total=$(awk '/MemTotal/ {print $2}' /proc/meminfo 2>/dev/null)
mem_total_mb=$((mem_total / 1024))
cpu_cores=$(nproc 2>/dev/null || echo "?")

disk_used=$(du -sb --exclude=/proc --exclude=/sys --exclude=/dev / 2>/dev/null | awk '{print $1}')
disk_used_gb=$(awk -v b="${disk_used:-0}" 'BEGIN{printf "%.2f", b/1024/1024/1024}')
disk_quota="${DISK_GB:-0}"
disk_percent=0
[ "$disk_quota" -gt 0 ] 2>/dev/null && disk_percent=$(awk -v u="$disk_used_gb" -v q="$disk_quota" 'BEGIN{printf "%d", (u/q)*100}')

disk_color="$GREEN"
[ "$disk_percent" -ge 85 ] 2>/dev/null && disk_color="$RED"
[ "$disk_percent" -ge 60 ] && [ "$disk_percent" -lt 85 ] 2>/dev/null && disk_color="$YELLOW"

echo -e "${BOLD}┌──────────────────────────────────────────────────┐${RESET}"
printf "${BOLD}│${RESET} %-10s ${BOLD}│${RESET} %-38s ${BOLD}│${RESET}\n" "RAM" "${mem_total_mb} MB (alokasi paket)"
printf "${BOLD}│${RESET} %-10s ${BOLD}│${RESET} %-38s ${BOLD}│${RESET}\n" "CPU" "${cpu_cores} core (alokasi paket)"
printf "${BOLD}│${RESET} %-10s ${BOLD}│${RESET} $(echo -e "${disk_color}")%-38s$(echo -e "${RESET}") ${BOLD}│${RESET}\n" "DISK" "${disk_used_gb} GB / ${disk_quota} GB (${disk_percent}%)"
echo -e "${BOLD}└──────────────────────────────────────────────────┘${RESET}"
echo ""
echo -e "Ketik ${BOLD}duration${RESET} untuk info lengkap sisa waktu VPS."
echo ""
BRANDEOF
    chmod +x "${rootfs}/etc/profile.d/99-cloudiky-welcome.sh"

    log "INFO" "Login branding dipasang di rootfs ${rootfs}"
}
