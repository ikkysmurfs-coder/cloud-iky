import asyncio
import json
import os
import pty
import crypt
import struct
import fcntl
import termios
import signal
import time

import aiohttp
import websockets
from websockets.http11 import Response
from websockets.datastructures import Headers

CLOUDIKY_ROOT = "/home/container/cloud-iky"
METADATA_DIR = f"{CLOUDIKY_ROOT}/metadata/vps"
PARENT_META_PATH = f"{CLOUDIKY_ROOT}/metadata/parent.json"
DIST_DIR = "/opt/cloud-iky/dist"
GATEWAY_LOG = f"{CLOUDIKY_ROOT}/logs/ssh-gateway.log"
WEB_DIR = f"{CLOUDIKY_ROOT}/web"
WEB_REGISTRY_DIR = os.path.join(WEB_DIR, "registry")
FAKEPROC_DIR = f"{CLOUDIKY_ROOT}/metadata/fakeproc"
DOWNLOADS_COUNTER = f"{CLOUDIKY_ROOT}/metadata/downloads.count"
CONNECTIONS_COUNTER = f"{CLOUDIKY_ROOT}/metadata/connections.count"

INSTALLER_TEMPLATE = """#!/bin/sh
set -e
ARCH=$(uname -m)
case "$ARCH" in
    x86_64) BIN=cloudiky-ssh-amd64 ;;
    aarch64|arm64) BIN=cloudiky-ssh-arm64 ;;
    *) echo "Arsitektur tidak didukung: $ARCH"; exit 1 ;;
esac

INSTALL_DIR="/usr/local/bin"
if [ -n "$PREFIX" ] && [ -d "$PREFIX/bin" ]; then
    INSTALL_DIR="$PREFIX/bin"
elif [ ! -w "$INSTALL_DIR" ] 2>/dev/null; then
    INSTALL_DIR="$HOME/.local/bin"
    mkdir -p "$INSTALL_DIR"
fi

echo "Mengunduh cloudiky-ssh (${{ARCH}}) ..."
curl -fsSL "https://{domain}/install/${{BIN}}" -o "${{INSTALL_DIR}}/cloudiky-ssh"
chmod +x "${{INSTALL_DIR}}/cloudiky-ssh"

echo "Berhasil dipasang di ${{INSTALL_DIR}}/cloudiky-ssh"
case ":$PATH:" in
    *":${{INSTALL_DIR}}:"*) ;;
    *) echo "Tambahkan ke PATH: export PATH=\\"${{INSTALL_DIR}}:\\$PATH\\"" ;;
esac
echo "Pemakaian: cloudiky-ssh {domain}/<vps_id>"
"""


def log(msg):
    os.makedirs(os.path.dirname(GATEWAY_LOG), exist_ok=True)
    with open(GATEWAY_LOG, "a") as f:
        f.write(f"{msg}\n")


def counter_increment(path):
    try:
        val = 0
        if os.path.isfile(path):
            with open(path) as f:
                val = int(f.read().strip() or "0")
        with open(path, "w") as f:
            f.write(str(val + 1))
    except Exception:
        pass


def load_vps_meta(vps_id):
    path = os.path.join(METADATA_DIR, f"{vps_id}.json")
    if not os.path.isfile(path):
        return None
    with open(path) as f:
        return json.load(f)


def verify_password(meta, password):
    stored_hash = meta.get("password_hash", "")
    if not stored_hash:
        return False
    return crypt.crypt(password, stored_hash) == stored_hash


def load_web_registry_by_host(host_header):
    if not host_header:
        return None
    hostname = host_header.split(":")[0].strip().lower()
    path = os.path.join(WEB_REGISTRY_DIR, f"{hostname}.json")
    if not os.path.isfile(path):
        return None
    with open(path) as f:
        return json.load(f)


async def proxy_web_request(request):
    host_header = request.headers.get("Host", "")
    entry = load_web_registry_by_host(host_header)
    if not entry:
        return Response(404, "Not Found", Headers(), b"website tidak ditemukan")

    port = entry["port"]
    rest = request.path.lstrip("/")
    target_url = f"http://127.0.0.1:{port}/{rest}"

    try:
        async with aiohttp.ClientSession() as session:
            async with session.get(target_url, timeout=aiohttp.ClientTimeout(total=10)) as resp:
                body = await resp.read()
                headers = Headers()
                headers["Content-Type"] = resp.headers.get("Content-Type", "application/octet-stream")
                headers["Content-Length"] = str(len(body))
                return Response(resp.status, "OK", headers, body)
    except Exception:
        return Response(502, "Bad Gateway", Headers(), b"gagal menghubungi web server internal VPS")


def get_domain():
    if not os.path.isfile(PARENT_META_PATH):
        return "localhost"
    with open(PARENT_META_PATH) as f:
        return json.load(f).get("domain", "localhost")


async def process_request(connection, request):
    if request.path == "/install/cloudiky-ssh":
        counter_increment(DOWNLOADS_COUNTER)
        body = INSTALLER_TEMPLATE.format(domain=get_domain()).encode()
        headers = Headers()
        headers["Content-Type"] = "text/x-shellscript"
        headers["Content-Length"] = str(len(body))
        return Response(200, "OK", headers, body)

    if request.path in ("/install/cloudiky-ssh-amd64", "/install/cloudiky-ssh-arm64"):
        bin_path = os.path.join(DIST_DIR, request.path.split("/")[-1])
        if not os.path.isfile(bin_path):
            return Response(404, "Not Found", Headers(), b"binary not found")
        with open(bin_path, "rb") as f:
            body = f.read()
        headers = Headers()
        headers["Content-Type"] = "application/octet-stream"
        headers["Content-Length"] = str(len(body))
        return Response(200, "OK", headers, body)

    is_upgrade = request.headers.get("Upgrade", "").lower() == "websocket"
    own_domain = get_domain()
    host_header = (request.headers.get("Host", "") or "").split(":")[0].strip().lower()

    if not is_upgrade and host_header and host_header != own_domain:
        return await proxy_web_request(request)

    return None


def set_winsize(fd, rows, cols):
    try:
        winsize = struct.pack("HHHH", rows, cols, 0, 0)
        fcntl.ioctl(fd, termios.TIOCSWINSZ, winsize)
    except Exception:
        pass


async def bridge_pty(websocket, master_fd, child_pid):
    loop = asyncio.get_event_loop()
    queue = asyncio.Queue()

    def on_readable():
        try:
            data = os.read(master_fd, 65536)
        except OSError:
            data = b""
        loop.call_soon_threadsafe(queue.put_nowait, data)

    loop.add_reader(master_fd, on_readable)

    async def pty_to_ws():
        while True:
            data = await queue.get()
            if not data:
                break
            try:
                await websocket.send(data)
            except websockets.ConnectionClosed:
                break

    async def ws_to_pty():
        try:
            async for message in websocket:
                if isinstance(message, str) and message.startswith("__resize__:"):
                    _, rows, cols = message.split(":")
                    set_winsize(master_fd, int(rows), int(cols))
                    continue
                if isinstance(message, str):
                    message = message.encode()
                os.write(master_fd, message)
        except websockets.ConnectionClosed:
            pass

    try:
        await asyncio.gather(pty_to_ws(), ws_to_pty())
    finally:
        loop.remove_reader(master_fd)
        try:
            os.kill(child_pid, signal.SIGTERM)
        except ProcessLookupError:
            pass


async def handler(websocket):
    path = websocket.request.path
    vps_id = path.strip("/").split("/")[0]

    meta = load_vps_meta(vps_id)
    if not meta:
        await websocket.send("VPS tidak ditemukan.\n")
        await websocket.close()
        return

    if meta.get("status") not in ("active",):
        await websocket.send("VPS tidak aktif.\n")
        await websocket.close()
        return

    expires_at = meta.get("expires_at", 0)
    if expires_at != 0 and time.time() > expires_at:
        await websocket.send("VPS sudah kedaluwarsa.\n")
        await websocket.close()
        return

    await websocket.send("Password: ")
    try:
        password = await asyncio.wait_for(websocket.recv(), timeout=30)
    except asyncio.TimeoutError:
        await websocket.close()
        return

    if not verify_password(meta, password):
        await websocket.send("Password salah.\n")
        log(f"AUTH_FAIL vps={vps_id}")
        await websocket.close()
        return

    log(f"AUTH_OK vps={vps_id}")
    counter_increment(CONNECTIONS_COUNTER)

    rootfs = meta["rootfs_path"]
    fake_dir = os.path.join(FAKEPROC_DIR, vps_id)
    pid, master_fd = pty.fork()

    if pid == 0:
        os.execvp(
            "proot",
            [
                "proot", "-r", rootfs, "-w", "/root",
                "-b", "/proc", "-b", "/sys", "-b", "/dev",
                "-b", f"{fake_dir}/meminfo:/proc/meminfo",
                "-b", f"{fake_dir}/cpuinfo:/proc/cpuinfo",
                "-b", f"{WEB_DIR}:/var/lib/cloudiky-web",
                "--kill-on-exit", "-0",
                "/bin/bash", "-l",
            ],
        )
        os._exit(1)

    await websocket.send("\n")
    await bridge_pty(websocket, master_fd, pid)


async def main():
    port = int(os.environ.get("CLOUDIKY_GATEWAY_PORT", "2053"))
    async with websockets.serve(
        handler, "0.0.0.0", port, process_request=process_request
    ):
        log(f"SSH Gateway listening on port {port}")
        await asyncio.Future()


if __name__ == "__main__":
    asyncio.run(main())
