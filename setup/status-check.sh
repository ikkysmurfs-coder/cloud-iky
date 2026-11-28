#!/bin/bash
source /opt/cloud-iky/lib/common.sh

echo "=== CLOUD-IKY STATUS ==="
echo ""

if [ ! -f "$CLOUDIKY_PARENT_META" ]; then
    echo "Setup belum pernah dijalankan. Jalankan: cloudiky setup"
    exit 0
fi

domain=$(jq -r '.domain' "$CLOUDIKY_PARENT_META")
ip=$(jq -r '.public_ip' "$CLOUDIKY_PARENT_META")
port=$(jq -r '.gateway_port' "$CLOUDIKY_PARENT_META")
status=$(jq -r '.setup_status' "$CLOUDIKY_PARENT_META")

echo "Domain          : ${domain}"
echo "IP Publik       : ${ip}"
echo "Gateway Port    : ${port}"
echo "Status Setup    : ${status}"

echo ""
if cgroup_v2_writable; then
    echo "Cgroups v2      : writable (OK)"
else
    echo "Cgroups v2      : TIDAK writable"
fi

vps_count=$(find "$CLOUDIKY_VPS_META_DIR" -name "*.json" 2>/dev/null | wc -l)
echo "Total VPS anak  : ${vps_count}"

pkg_count=$(jq '.packages | length' "$CLOUDIKY_PACKAGES_META" 2>/dev/null || echo 0)
echo "Total Paket     : ${pkg_count}"
