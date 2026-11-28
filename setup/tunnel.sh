#!/bin/bash
source /opt/cloud-iky/lib/common.sh

ACTION="$1"
TOKEN="$2"

TUNNEL_PIDFILE="${CLOUDIKY_METADATA_DIR}/tunnel.pid"
TUNNEL_LOG="${CLOUDIKY_LOGS_DIR}/cloudflared.log"

case "$ACTION" in
    start)
        [ -z "$TOKEN" ] && die "Pemakaian: cloudiky tunnel start <token>
Token diambil dari Cloudflare Zero Trust dashboard > Networks > Tunnels > buat tunnel baru > Install connector."

        if [ -f "$TUNNEL_PIDFILE" ] && kill -0 "$(cat "$TUNNEL_PIDFILE")" 2>/dev/null; then
            echo "Cloudflare Tunnel sudah berjalan (PID $(cat "$TUNNEL_PIDFILE"))."
            exit 0
        fi

        command -v cloudflared >/dev/null 2>&1 || die "cloudflared tidak ditemukan di image."

        echo "Menjalankan Cloudflare Tunnel ..."
        nohup cloudflared tunnel run --token "$TOKEN" >> "$TUNNEL_LOG" 2>&1 &
        echo $! > "$TUNNEL_PIDFILE"
        sleep 2

        if kill -0 "$(cat "$TUNNEL_PIDFILE")" 2>/dev/null; then
            log "INFO" "Cloudflare Tunnel aktif (PID $(cat "$TUNNEL_PIDFILE"))."
            echo "Cloudflare Tunnel aktif."
            echo "Arahkan Public Hostname tunnel ini ke salah satu:"
            echo "  - Web VPS: http://127.0.0.1:<port_internal_website> (lihat port dari registry web)"
            echo "  - SSH/Web Gateway utama: http://127.0.0.1:$(jq -r '.gateway_port' "$CLOUDIKY_PARENT_META" 2>/dev/null)"
        else
            log "ERROR" "Cloudflare Tunnel gagal start, cek ${TUNNEL_LOG}"
            die "Gagal menjalankan Cloudflare Tunnel. Cek log: ${TUNNEL_LOG}"
        fi
        ;;
    stop)
        if [ -f "$TUNNEL_PIDFILE" ] && kill -0 "$(cat "$TUNNEL_PIDFILE")" 2>/dev/null; then
            kill "$(cat "$TUNNEL_PIDFILE")"
            rm -f "$TUNNEL_PIDFILE"
            echo "Cloudflare Tunnel dihentikan."
        else
            echo "Cloudflare Tunnel tidak sedang berjalan."
        fi
        ;;
    status)
        if [ -f "$TUNNEL_PIDFILE" ] && kill -0 "$(cat "$TUNNEL_PIDFILE")" 2>/dev/null; then
            echo "Cloudflare Tunnel: AKTIF (PID $(cat "$TUNNEL_PIDFILE"))"
        else
            echo "Cloudflare Tunnel: TIDAK AKTIF"
        fi
        ;;
    *)
        echo "Pemakaian: cloudiky tunnel <start|stop|status> [token]"
        exit 1
        ;;
esac
