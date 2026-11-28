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

CGROUP_PATH="/sys/fs/cgroup/cloudiky.slice/${VPS_ID}"

cat << 'ASCIIEOF'

   ██████╗██╗      ██████╗ ██╗   ██╗██████╗       ██╗██╗  ██╗██╗   ██╗
  ██╔════╝██║     ██╔═══██╗██║   ██║██╔══██╗      ██║██║ ██╔╝╚██╗ ██╔╝
  ██║     ██║     ██║   ██║██║   ██║██║  ██║█████╗██║█████╔╝  ╚████╔╝
  ██║     ██║     ██║   ██║██║   ██║██║  ██║╚════╝██║██╔═██╗   ╚██╔╝
  ╚██████╗███████╗╚██████╔╝╚██████╔╝██████╔╝      ██║██║  ██╗   ██║
   ╚═════╝╚══════╝ ╚═════╝  ╚═════╝ ╚═════╝       ╚═╝╚═╝  ╚═╝   ╚═╝

ASCIIEOF

echo "Welcome Back."
echo "VPS ID : ${VPS_ID}"
echo ""

mem_current=0
mem_max=0
if [ -f "${CGROUP_PATH}/memory.current" ]; then
    mem_current=$(cat "${CGROUP_PATH}/memory.current" 2>/dev/null)
    mem_max=$(cat "${CGROUP_PATH}/memory.max" 2>/dev/null)
fi
mem_current_mb=$((mem_current / 1024 / 1024))
mem_max_mb=$((mem_max / 1024 / 1024))
mem_percent=0
[ "$mem_max_mb" -gt 0 ] && mem_percent=$((mem_current_mb * 100 / mem_max_mb))

read -r disk_used disk_total < <(df -B1 --output=used,size / 2>/dev/null | tail -n1)
disk_used_gb=$(awk -v b="$disk_used" 'BEGIN{printf "%.1f", b/1024/1024/1024}')
disk_total_gb=$(awk -v b="$disk_total" 'BEGIN{printf "%.1f", b/1024/1024/1024}')
disk_percent=0
[ -n "$disk_total" ] && [ "$disk_total" -gt 0 ] && disk_percent=$(( (disk_used * 100) / disk_total ))

cpu_cores=1
cpu_period=100000
if [ -f "${CGROUP_PATH}/cpu.max" ]; then
    read -r cpu_quota cpu_period < "${CGROUP_PATH}/cpu.max"
    if [ "$cpu_quota" != "max" ] && [ "$cpu_period" -gt 0 ]; then
        cpu_cores=$((cpu_quota / cpu_period))
    fi
fi

cpu_load_percent=0
if [ -f "${CGROUP_PATH}/cpu.stat" ]; then
    usage1=$(awk '/usage_usec/ {print $2}' "${CGROUP_PATH}/cpu.stat")
    sleep 0.4
    usage2=$(awk '/usage_usec/ {print $2}' "${CGROUP_PATH}/cpu.stat")
    delta=$((usage2 - usage1))
    window_usec=$((400000 * cpu_cores))
    [ "$window_usec" -gt 0 ] && cpu_load_percent=$((delta * 100 / window_usec))
    [ "$cpu_load_percent" -gt 100 ] && cpu_load_percent=100
fi

printf "+--------------------------------------------------+\n"
printf "| %-10s | %-37s |\n" "RAM" "${mem_current_mb} MB / ${mem_max_mb} MB (${mem_percent}%)"
printf "| %-10s | %-37s |\n" "DISK" "${disk_used_gb} GB / ${disk_total_gb} GB (${disk_percent}%)"
printf "| %-10s | %-37s |\n" "CPU" "${cpu_cores} core / ${cpu_cores} thread (alokasi)"
printf "| %-10s | %-37s |\n" "CPU LOAD" "${cpu_load_percent}% dari alokasi"
printf "+--------------------------------------------------+\n"

echo ""
if [ "$mem_percent" -ge 85 ]; then
    echo "Rekomendasi: RAM hampir penuh (${mem_percent}%). Pertimbangkan upgrade paket atau matikan proses yang tidak perlu."
elif [ "$disk_percent" -ge 85 ]; then
    echo "Rekomendasi: Disk hampir penuh (${disk_percent}%). Bersihkan file lama atau upgrade paket disk."
elif [ "$cpu_load_percent" -ge 90 ]; then
    echo "Rekomendasi: Beban CPU tinggi (${cpu_load_percent}%). Cek proses yang memakan resource dengan 'top'."
else
    echo "Rekomendasi: Resource VPS dalam kondisi aman."
fi
echo ""
BRANDEOF
    chmod +x "${rootfs}/etc/profile.d/99-cloudiky-welcome.sh"

    log "INFO" "Login branding dipasang di rootfs ${rootfs}"
}
