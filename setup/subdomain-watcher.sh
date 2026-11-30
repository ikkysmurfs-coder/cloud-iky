#!/bin/bash
source /opt/cloud-iky/lib/common.sh
source /opt/cloud-iky/lib/cloudflare_manager.sh

REQUESTS_DIR="${CLOUDIKY_WEB_DIR}/requests"
RESULTS_DIR="${CLOUDIKY_WEB_DIR}/results"
REGISTRY_DIR="${CLOUDIKY_WEB_DIR}/registry"

mkdir -p "$REQUESTS_DIR" "$RESULTS_DIR" "$REGISTRY_DIR"

while true; do
    for req in "$REQUESTS_DIR"/*.json; do
        [ -e "$req" ] || continue
        reqid=$(basename "$req" .json)

        vps_id=$(jq -r '.vps_id' "$req" 2>/dev/null)
        name=$(jq -r '.name' "$req" 2>/dev/null)
        port=$(jq -r '.port' "$req" 2>/dev/null)

        domain=$(jq -r '.domain' "$CLOUDIKY_PARENT_META" 2>/dev/null)
        full_domain="${name}.${domain}"

        count=0
        for rf in "$REGISTRY_DIR"/*.json; do
            [ -e "$rf" ] || continue
            [ "$(jq -r '.vps_id' "$rf" 2>/dev/null)" = "$vps_id" ] && count=$((count + 1))
        done

        if [ "$count" -ge 2 ]; then
            echo '{"status":"FAIL","message":"Limit 2 web per VPS tercapai"}' > "${RESULTS_DIR}/${reqid}.json"
            rm -f "$req"
            continue
        fi

        if [ -f "${REGISTRY_DIR}/${full_domain}.json" ]; then
            echo '{"status":"FAIL","message":"Nama sudah dipakai"}' > "${RESULTS_DIR}/${reqid}.json"
            rm -f "$req"
            continue
        fi

        public_ip=$(jq -r '.public_ip' "$CLOUDIKY_PARENT_META" 2>/dev/null)
        result=$(cf_create_subdomain "$full_domain" "$public_ip")

        if [ "$result" = "OK" ]; then
            cat > "${REGISTRY_DIR}/${full_domain}.json" <<REGEOF
{"vps_id": "${vps_id}", "name": "${name}", "port": ${port}, "domain": "${full_domain}"}
REGEOF
            echo "{\"status\":\"OK\",\"domain\":\"${full_domain}\"}" > "${RESULTS_DIR}/${reqid}.json"
        else
            echo "{\"status\":\"FAIL\",\"message\":\"${result}\"}" > "${RESULTS_DIR}/${reqid}.json"
        fi
        rm -f "$req"
    done
    sleep 2
done
