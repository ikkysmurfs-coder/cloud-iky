#!/bin/bash
source /opt/cloud-iky/lib/common.sh

CLOUDIKY_WEB_REGISTRY_DIR="${CLOUDIKY_WEB_DIR}/registry"
CLOUDIKY_WEB_PORTS_DIR="${CLOUDIKY_WEB_DIR}/ports"

install_host_command() {
    local rootfs="$1"

    mkdir -p "$CLOUDIKY_WEB_REGISTRY_DIR" "$CLOUDIKY_WEB_PORTS_DIR"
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
    NAME="${NAME%.tar.gz}"
    NAME="${NAME%.tgz}"
    NAME="${NAME%.tar}"
    NAME="${NAME%.zip}"
fi

source /etc/cloudiky/vps.env

TARGET="${HOME}/public/${NAME}"
mkdir -p "$TARGET"

case "$ARCHIVE" in
    *.zip)
        command -v unzip >/dev/null 2>&1 || { echo "unzip belum terpasang. Jalankan: apt install unzip"; exit 1; }
        unzip -o -q "$ARCHIVE" -d "$TARGET"
        ;;
    *.tar.gz|*.tgz)
        tar -xzf "$ARCHIVE" -C "$TARGET"
        ;;
    *.tar)
        tar -xf "$ARCHIVE" -C "$TARGET"
        ;;
    *)
        echo "Format arsip tidak didukung: ${ARCHIVE}"
        exit 1
        ;;
esac

REGISTRY_DIR="/var/lib/cloudiky-web/registry"
PORTS_DIR="/var/lib/cloudiky-web/ports"
mkdir -p "$REGISTRY_DIR" "$PORTS_DIR"

PORT=8100
while [ -d "${PORTS_DIR}/${PORT}" ]; do
    PORT=$((PORT + 1))
done
mkdir "${PORTS_DIR}/${PORT}"

PIDFILE="${HOME}/public/${NAME}.pid"
if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    kill "$(cat "$PIDFILE")" 2>/dev/null
fi

nohup python3 -m http.server "$PORT" --directory "$TARGET" --bind 127.0.0.1 \
    > "${HOME}/public/${NAME}.log" 2>&1 &
echo $! > "$PIDFILE"

cat > "${REGISTRY_DIR}/${VPS_ID}-${NAME}.json" << JSONEOF
{"vps_id": "${VPS_ID}", "name": "${NAME}", "port": ${PORT}}
JSONEOF

echo ""
echo "Website '${NAME}' berhasil dipublikasikan."
echo "URL: https://${DOMAIN}/${VPS_ID}/${NAME}"
HOSTEOF

    chmod +x "${rootfs}/usr/local/bin/host"
    log "INFO" "Command 'host' dipasang di rootfs ${rootfs}"
}
