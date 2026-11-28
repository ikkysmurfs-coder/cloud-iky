package main

import (
	"bufio"
	"crypto/rand"
	"crypto/tls"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"io"
	"net"
	"os"
	"strings"
	"syscall"
	"unsafe"
)

var cloudflarePorts = []string{"443", "2053", "2083", "2087", "2096", "8443"}

type termiosT struct {
	Iflag, Oflag, Cflag, Lflag uint32
	Line                       byte
	Cc                         [19]byte
	Ispeed, Ospeed             uint32
}

const (
	tcgets = 0x5401
	tcsets = 0x5402
)

func ioctl(fd int, req uintptr, arg unsafe.Pointer) error {
	_, _, errno := syscall.Syscall(syscall.SYS_IOCTL, uintptr(fd), req, uintptr(arg))
	if errno != 0 {
		return errno
	}
	return nil
}

func setRawMode(fd int) (*termiosT, error) {
	var old termiosT
	if err := ioctl(fd, tcgets, unsafe.Pointer(&old)); err != nil {
		return nil, err
	}
	n := old
	n.Iflag &^= syscall.IGNBRK | syscall.BRKINT | syscall.PARMRK | syscall.ISTRIP |
		syscall.INLCR | syscall.IGNCR | syscall.ICRNL | syscall.IXON
	n.Oflag &^= syscall.OPOST
	n.Lflag &^= syscall.ECHO | syscall.ECHONL | syscall.ICANON | syscall.ISIG | syscall.IEXTEN
	n.Cflag &^= syscall.CSIZE | syscall.PARENB
	n.Cflag |= syscall.CS8
	n.Cc[syscall.VMIN] = 1
	n.Cc[syscall.VTIME] = 0
	if err := ioctl(fd, tcsets, unsafe.Pointer(&n)); err != nil {
		return nil, err
	}
	return &old, nil
}

func restoreMode(fd int, old *termiosT) {
	_ = ioctl(fd, tcsets, unsafe.Pointer(old))
}

func wsHandshake(host, path, port string) (net.Conn, *bufio.Reader, error) {
	conn, err := tls.Dial("tcp", net.JoinHostPort(host, port), &tls.Config{ServerName: host})
	if err != nil {
		return nil, nil, err
	}

	keyBytes := make([]byte, 16)
	rand.Read(keyBytes)
	key := base64.StdEncoding.EncodeToString(keyBytes)

	req := fmt.Sprintf(
		"GET /%s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n",
		path, host, key,
	)
	if _, err := conn.Write([]byte(req)); err != nil {
		conn.Close()
		return nil, nil, err
	}

	reader := bufio.NewReader(conn)
	statusLine, err := reader.ReadString('\n')
	if err != nil || !strings.Contains(statusLine, "101") {
		conn.Close()
		return nil, nil, fmt.Errorf("handshake gagal: %s", strings.TrimSpace(statusLine))
	}
	for {
		line, err := reader.ReadString('\n')
		if err != nil {
			conn.Close()
			return nil, nil, err
		}
		if strings.TrimSpace(line) == "" {
			break
		}
	}
	return conn, reader, nil
}

func dialAnyPort(host, path string) (net.Conn, *bufio.Reader, string) {
	for _, port := range cloudflarePorts {
		conn, reader, err := wsHandshake(host, path, port)
		if err == nil {
			return conn, reader, port
		}
	}
	return nil, nil, ""
}

func writeTextFrame(conn net.Conn, payload []byte) error {
	var header []byte
	header = append(header, 0x81)
	length := len(payload)
	mask := make([]byte, 4)
	rand.Read(mask)
	if length <= 125 {
		header = append(header, 0x80|byte(length))
	} else if length <= 65535 {
		ext := make([]byte, 2)
		binary.BigEndian.PutUint16(ext, uint16(length))
		header = append(header, 0x80|126)
		header = append(header, ext...)
	} else {
		ext := make([]byte, 8)
		binary.BigEndian.PutUint64(ext, uint64(length))
		header = append(header, 0x80|127)
		header = append(header, ext...)
	}
	header = append(header, mask...)
	masked := make([]byte, length)
	for i := 0; i < length; i++ {
		masked[i] = payload[i] ^ mask[i%4]
	}
	if _, err := conn.Write(header); err != nil {
		return err
	}
	_, err := conn.Write(masked)
	return err
}

func readFrame(r *bufio.Reader) (opcode byte, payload []byte, err error) {
	b0, err := r.ReadByte()
	if err != nil {
		return
	}
	opcode = b0 & 0x0F
	b1, err := r.ReadByte()
	if err != nil {
		return
	}
	masked := b1&0x80 != 0
	length := int64(b1 & 0x7F)
	if length == 126 {
		ext := make([]byte, 2)
		if _, err = io.ReadFull(r, ext); err != nil {
			return
		}
		length = int64(binary.BigEndian.Uint16(ext))
	} else if length == 127 {
		ext := make([]byte, 8)
		if _, err = io.ReadFull(r, ext); err != nil {
			return
		}
		length = int64(binary.BigEndian.Uint64(ext))
	}
	var maskKey [4]byte
	if masked {
		if _, err = io.ReadFull(r, maskKey[:]); err != nil {
			return
		}
	}
	payload = make([]byte, length)
	if _, err = io.ReadFull(r, payload); err != nil {
		return
	}
	if masked {
		for i := range payload {
			payload[i] ^= maskKey[i%4]
		}
	}
	return
}

func main() {
	if len(os.Args) < 2 {
		fmt.Println("Pemakaian: cloudiky-ssh <domain>/<vps_id>")
		os.Exit(1)
	}

	target := os.Args[1]
	idx := strings.Index(target, "/")
	if idx == -1 {
		fmt.Println("Format salah. Contoh: cloudiky-ssh cloud.iky.web.id/iky001")
		os.Exit(1)
	}
	host := target[:idx]
	path := target[idx+1:]

	fmt.Println("=== Cloudiky SSH ===")
	fmt.Printf("Menghubungkan ke %s ...\n", path)

	conn, reader, port := dialAnyPort(host, path)
	if conn == nil {
		fmt.Println("Gagal terhubung ke gateway Cloudiky.")
		os.Exit(1)
	}
	_ = port
	defer conn.Close()

	fd := int(os.Stdin.Fd())
	oldState, err := setRawMode(fd)
	if err == nil {
		defer restoreMode(fd, oldState)
	}

	done := make(chan struct{})

	go func() {
		buf := make([]byte, 4096)
		for {
			n, err := os.Stdin.Read(buf)
			if err != nil {
				close(done)
				return
			}
			if err := writeTextFrame(conn, buf[:n]); err != nil {
				close(done)
				return
			}
		}
	}()

	for {
		opcode, payload, err := readFrame(reader)
		if err != nil {
			break
		}
		if opcode == 0x8 {
			break
		}
		if opcode == 0x1 || opcode == 0x2 {
			os.Stdout.Write(payload)
		}
	}

	select {
	case <-done:
	default:
	}
}
