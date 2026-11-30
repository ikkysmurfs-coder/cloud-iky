#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/package_manager.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh
source /opt/cloud-iky/lib/cloudflare_manager.sh

ensure_dirs
ensure_env_file
mkdir -p /home/container/bin
date +%s > "$CLOUDIKY_BOOT_TIME_FILE"
counter_init

export PATH="/home/container/bin:${PATH}"
export PS1="\[${C_CYAN}\]dev@cloudiky\[${C_RESET}\]:\[${C_BLUE}\]~\[${C_RESET}\]# "
hostname cloudiky 2>/dev/null

install_bare_commands
regenerate_cv_commands

clear
print_banner
echo -e "${C_BOLD}Welcome Back, Dev.${C_RESET}"
echo ""
print_welcome_table
echo ""

if [ -f "$CLOUDIKY_PARENT_META" ]; then
    say "BOOT" "Setup sudah pernah dijalankan."
    echo ""
    status
else
    echo -e "${C_YELLOW}Mau Melakukan Wizard? y/n${C_RESET}"
    read -rp "> " ans
    echo ""
    if [ "$ans" = "y" ] || [ "$ans" = "Y" ]; then
        bash /opt/cloud-iky/setup/wizard.sh
    else
        say "BOOT" "Wizard dilewati. Jalankan manual kapan saja: bash /opt/cloud-iky/setup/wizard.sh"
    fi
fi

echo ""
exec /bin/bash
