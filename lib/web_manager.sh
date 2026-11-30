#!/bin/bash
source /opt/cloud-iky/lib/common.sh

install_host_command() {
    local rootfs="$1"
    mkdir -p "${rootfs}/usr/local/bin"

    cat > "${rootfs}/usr/local/bin/host" << 'HOSTEOF'
#!/bin/bash
set -e

ARCHIVE="$1"
NAME="$2"

if [ -z "$ARCHIVE" ]; then
    echo "Pemakaian: host <file.zip|file.tar.gz|file.tar> [nama-web]"
    exit 1
fi
if [ ! -f "$ARCHIVE" ]; then
    echo "File tidak ditemukan: ${ARCHIVE}"
    exit 1
fi
if [ -z "$NAME" ]; then
    NAME=$(basename "$ARCHIVE")
    NAME="${NAME%.tar.gz}"; NAME="${NAME%.tgz}"; NAME="${NAME%.tar}"; NAME="${NAME%.zip}"
fi

source /etc/cloudiky/vps.env

TARGET="${HOME}/public/${NAME}"
mkdir -p "$TARGET"

case "$ARCHIVE" in
    *.zip)
        command -v unzip >/dev/null 2>&1 || { echo "unzip belum terpasang."; exit 1; }
        unzip -o -q "$ARCHIVE" -d "$TARGET" ;;
    *.tar.gz|*.tgz) tar -xzf "$ARCHIVE" -C "$TARGET" ;;
    *.tar) tar -xf "$ARCHIVE" -C "$TARGET" ;;
    *) echo "Format arsip tidak didukung: ${ARCHIVE}"; exit 1 ;;
esac

PORTS_DIR="/var/lib/cloudiky-web/ports"
REQUESTS_DIR="/var/lib/cloudiky-web/requests"
RESULTS_DIR="/var/lib/cloudiky-web/results"
mkdir -p "$PORTS_DIR" "$REQUESTS_DIR" "$RESULTS_DIR"

PORT=8100
while [ -d "${PORTS_DIR}/${PORT}" ]; do
    PORT=$((PORT + 1))
done
mkdir "${PORTS_DIR}/${PORT}"

REQID=$(date +%s%N)
cat > "${REQUESTS_DIR}/${REQID}.json" <<JSONEOF
{"vps_id": "${VPS_ID}", "name": "${NAME}", "port": ${PORT}}
JSONEOF

echo "Meminta subdomain ${NAME}.${DOMAIN} ..."

RESULT_FILE="${RESULTS_DIR}/${REQID}.json"
WAITED=0
while [ ! -f "$RESULT_FILE" ] && [ "$WAITED" -lt 20 ]; do
    sleep 1
    WAITED=$((WAITED + 1))
done

if [ ! -f "$RESULT_FILE" ]; then
    echo "Timeout menunggu respon dari parent. Coba lagi nanti."
    exit 1
fi

STATUS=$(grep -o '"status":"[A-Z]*"' "$RESULT_FILE" | cut -d'"' -f4)

if [ "$STATUS" = "OK" ]; then
    FULLDOMAIN=$(grep -o '"domain":"[^"]*"' "$RESULT_FILE" | cut -d'"' -f4)
    PIDFILE="${HOME}/public/${NAME}.pid"
    nohup python3 -m http.server "$PORT" --directory "$TARGET" --bind 127.0.0.1 \
        > "${HOME}/public/${NAME}.log" 2>&1 &
    echo $! > "$PIDFILE"
    echo ""
    echo "Website '${NAME}' berhasil dipublikasikan."
    echo "URL: https://${FULLDOMAIN}"
else
    MESSAGE=$(grep -o '"message":"[^"]*"' "$RESULT_FILE" | cut -d'"' -f4)
    echo "Gagal: ${MESSAGE}"
    exit 1
fi
HOSTEOF

    chmod +x "${rootfs}/usr/local/bin/host"
    log "INFO" "Command 'host' dipasang di rootfs ${rootfs}"
}
