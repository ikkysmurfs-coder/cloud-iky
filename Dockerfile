FROM golang:1.22-alpine AS client-builder
WORKDIR /build
COPY client/go.mod .
COPY client/main.go .
RUN GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -o cloudiky-ssh-amd64 main.go
RUN GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go build -o cloudiky-ssh-arm64 main.go

FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Asia/Jakarta

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl wget gnupg jq openssl \
    proot debootstrap \
    iproute2 iptables \
    cgroup-tools \
    quota xfsprogs \
    openssh-client \
    sqlite3 \
    python3 python3-pip \
    socat \
    unzip tar gzip rsync \
    net-tools dnsutils \
    sudo \
    && rm -rf /var/lib/apt/lists/*

RUN pip3 install --break-system-packages --no-cache-dir \
    "websockets>=12,<13" \
    aiohttp \
    cryptography

RUN curl -fsSL -o /usr/local/bin/cloudflared \
    https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 \
    && chmod +x /usr/local/bin/cloudflared

RUN mkdir -p /var/lib/cloud-iky/rootfs \
    /var/lib/cloud-iky/metadata \
    /var/lib/cloud-iky/packages \
    /var/lib/cloud-iky/web \
    /var/lib/cloud-iky/logs \
    /var/lib/cloud-iky/templates \
    /opt/cloud-iky/dist

WORKDIR /opt/cloud-iky

COPY entrypoint.sh /entrypoint.sh
COPY setup/ /opt/cloud-iky/setup/
COPY lib/ /opt/cloud-iky/lib/
COPY --from=client-builder /build/cloudiky-ssh-amd64 /opt/cloud-iky/dist/cloudiky-ssh-amd64
COPY --from=client-builder /build/cloudiky-ssh-arm64 /opt/cloud-iky/dist/cloudiky-ssh-arm64

RUN chmod +x /entrypoint.sh /opt/cloud-iky/setup/*.sh /opt/cloud-iky/lib/*.sh \
    /opt/cloud-iky/dist/cloudiky-ssh-amd64 /opt/cloud-iky/dist/cloudiky-ssh-arm64

CMD ["/bin/bash", "/entrypoint.sh"]
