#!/bin/bash
source /opt/cloud-iky/lib/common.sh

ensure_dirs

mkdir -p /home/container/bin
ln -sf /opt/cloud-iky/setup/cloudiky-cli.sh /home/container/bin/cloudiky
chmod +x /opt/cloud-iky/setup/cloudiky-cli.sh
export PATH="/home/container/bin:${PATH}"

cat > /home/container/bin/addv << 'WRAPEOF'
#!/bin/bash
source /opt/cloud-iky/lib/package_manager.sh
package_add "$1" "$2" "$3" "$4"
WRAPEOF
chmod +x /home/container/bin/addv

source /opt/cloud-iky/lib/package_manager.sh
regenerate_cv_commands

echo ""
echo "========================================"
echo "        CLOUD-IKY VPS SYSTEM"
echo "========================================"
echo ""

if [ -f "$CLOUDIKY_PARENT_META" ]; then
    domain=$(jq -r '.domain' "$CLOUDIKY_PARENT_META")
    status=$(jq -r '.setup_status' "$CLOUDIKY_PARENT_META")
    echo "Domain       : ${domain}"
    echo "Status setup : ${status}"
    if [ "$status" != "complete" ]; then
        echo "Jalankan 'cloudiky gateway' untuk mengaktifkan SSH/Web Gateway."
    fi
    echo "Ketik 'cloudiky status' kapan saja untuk cek ulang."
else
    echo "Pertama kali nyala. Menjalankan Setup Wizard otomatis ..."
    echo ""
    if bash /opt/cloud-iky/setup/step1-install.sh; then
        echo ""
        bash /opt/cloud-iky/setup/step2-domain.sh
        echo ""
        echo "Lanjut jalankan: cloudiky gateway"
    else
        echo ""
        echo "Setup Wizard berhenti di Step 1. Perbaiki dulu, lalu jalankan manual: cloudiky setup"
    fi
fi

echo ""
exec /bin/bash
