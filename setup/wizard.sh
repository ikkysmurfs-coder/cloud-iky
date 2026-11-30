#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/vps_lifecycle.sh

say "BOOT" "Step 1: instalasi komponen ..."
if ! bash /opt/cloud-iky/setup/step1-install.sh; then
    say "ERROR" "Step 1 gagal, cek log: ${CLOUDIKY_LOG_FILE}"
    exit 1
fi

say "BOOT" "Step 2: konfigurasi domain ..."
if ! bash /opt/cloud-iky/setup/step2-domain.sh; then
    say "ERROR" "Step 2 gagal."
    exit 1
fi

say "BOOT" "Mengaktifkan Gateway ..."
bash /opt/cloud-iky/setup/gateway-start.sh

echo ""
status
