#!/bin/bash
source /opt/cloud-iky/lib/common.sh

CLOUDIKY_ENV_FILE="${CLOUDIKY_ROOT}/.env"

ensure_env_file() {
    if [ ! -f "$CLOUDIKY_ENV_FILE" ]; then
        cat > "$CLOUDIKY_ENV_FILE" <<ENVEOF
ZONE_ID=
API_TOKEN=
ENVEOF
    fi
}

load_cf_env() {
    ensure_env_file
    ZONE_ID=""
    API_TOKEN=""
    source "$CLOUDIKY_ENV_FILE"
}

cf_create_subdomain() {
    local name="$1"
    local target_ip="$2"

    load_cf_env
    if [ -z "$ZONE_ID" ] || [ -z "$API_TOKEN" ]; then
        echo "FAIL: ZONE_ID/API_TOKEN belum diisi di .env"
        return 1
    fi

    local response
    response=$(curl -s -X POST "https://api.cloudflare.com/client/v4/zones/${ZONE_ID}/dns_records" \
        -H "Authorization: Bearer ${API_TOKEN}" \
        -H "Content-Type: application/json" \
        --data "{\"type\":\"A\",\"name\":\"${name}\",\"content\":\"${target_ip}\",\"proxied\":true,\"ttl\":1}")

    if echo "$response" | jq -e '.success == true' >/dev/null 2>&1; then
        echo "OK"
        return 0
    else
        local msg
        msg=$(echo "$response" | jq -r '.errors[0].message // "unknown error"' 2>/dev/null)
        echo "FAIL: ${msg}"
        return 1
    fi
}

cf_delete_subdomain() {
    local record_name="$1"
    load_cf_env
    [ -z "$ZONE_ID" ] || [ -z "$API_TOKEN" ] && return 1

    local record_id
    record_id=$(curl -s -X GET "https://api.cloudflare.com/client/v4/zones/${ZONE_ID}/dns_records?name=${record_name}" \
        -H "Authorization: Bearer ${API_TOKEN}" | jq -r '.result[0].id // empty')

    [ -z "$record_id" ] && return 1

    curl -s -X DELETE "https://api.cloudflare.com/client/v4/zones/${ZONE_ID}/dns_records/${record_id}" \
        -H "Authorization: Bearer ${API_TOKEN}" >/dev/null
}
