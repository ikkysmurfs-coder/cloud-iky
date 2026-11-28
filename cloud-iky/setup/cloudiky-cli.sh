#!/bin/bash
source /opt/cloud-iky/lib/common.sh

cmd="$1"
shift

case "$cmd" in
    setup)
        bash /opt/cloud-iky/setup/step1-install.sh && bash /opt/cloud-iky/setup/step2-domain.sh
        ;;
    status)
        bash /opt/cloud-iky/setup/status-check.sh
        ;;
    gateway)
        bash /opt/cloud-iky/setup/gateway-start.sh
        ;;
    tunnel)
        bash /opt/cloud-iky/setup/tunnel.sh "$1" "$2"
        ;;
    addv)
        source /opt/cloud-iky/lib/package_manager.sh
        package_add "$1" "$2" "$3" "$4"
        ;;
    cv*)
        pkg_number="${cmd#cv}"
        if ! [[ "$pkg_number" =~ ^[0-9]+$ ]]; then
            echo "Command tidak dikenal: ${cmd}"
            exit 1
        fi
        source /opt/cloud-iky/lib/vps_manager.sh
        vps_create "$pkg_number" "$1" "$2" "$3" "$4"
        ;;
    *)
        echo "Command tidak dikenal: ${cmd}"
        echo "Command tersedia: setup, status, addv, cv1, cv2, cv<N>"
        exit 1
        ;;
esac
