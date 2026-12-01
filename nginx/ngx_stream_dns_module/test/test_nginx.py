#!/usr/bin/env python3
"""Integration test for ngx_stream_dns_module, run by tests/ci.sh against tests/nginx.conf.

Runs a local DNS responder on UDP and TCP that answers every A query with 192.0.2.1 (TEST-NET-1),
then sends an A query for example.com through NGINX over each transport and checks the reply:
transaction ID, NOERROR, and the answer's address. Nothing leaves the container's network, so the
result doesn't depend on a public resolver.
"""
import socket
import socketserver
import struct
import sys
import threading

ANSWER_IP = bytes([192, 0, 2, 1])


def build_query(txid: int, name: str) -> bytes:
    qname = b"".join(bytes([len(label)]) + label.encode() for label in name.split(".")) + b"\0"
    return struct.pack("!HHHHHH", txid, 0x0100, 1, 0, 0, 0) + qname + struct.pack("!HH", 1, 1)


def build_answer(query: bytes) -> bytes:
    """An A answer for the query's question: header, the question, one RR via a name pointer."""
    txid = query[:2]
    question = query[12:]  # this test's queries carry only the question
    header = txid + struct.pack("!HHHHH", 0x8180, 1, 1, 0, 0)
    rr = struct.pack("!HHHIH", 0xC00C, 1, 1, 60, 4) + ANSWER_IP
    return header + question + rr


class UDPResponder(socketserver.BaseRequestHandler):
    def handle(self):
        data, sock = self.request
        sock.sendto(build_answer(data), self.client_address)


class TCPResponder(socketserver.BaseRequestHandler):
    def handle(self):
        length = struct.unpack("!H", recv_exact(self.request, 2))[0]
        reply = build_answer(recv_exact(self.request, length))
        self.request.sendall(struct.pack("!H", len(reply)) + reply)


def recv_exact(sock, n: int) -> bytes:
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("connection closed early")
        buf += chunk
    return buf


def check_reply(transport: str, reply: bytes, txid: int) -> bool:
    if len(reply) < 12:
        print(f"FAIL: {transport}: short reply {reply!r}", file=sys.stderr)
        return False
    rid, flags, _, ancount = struct.unpack("!HHHH", reply[:8])
    if rid != txid or flags & 0x8000 == 0 or flags & 0x000F != 0 or ancount != 1:
        print(f"FAIL: {transport}: unexpected reply header {reply[:12].hex()}", file=sys.stderr)
        return False
    if not reply.endswith(ANSWER_IP):
        print(f"FAIL: {transport}: answer isn't 192.0.2.1: {reply.hex()}", file=sys.stderr)
        return False
    print(f"ok: {transport} query proxied and answered")
    return True


def main() -> int:
    host = sys.argv[1] if len(sys.argv) > 1 else "127.0.0.1"
    nginx_port = int(sys.argv[2]) if len(sys.argv) > 2 else 5353
    upstream_port = int(sys.argv[3]) if len(sys.argv) > 3 else 15300

    socketserver.UDPServer.allow_reuse_address = True
    socketserver.TCPServer.allow_reuse_address = True
    servers = [
        socketserver.UDPServer((host, upstream_port), UDPResponder),
        socketserver.TCPServer((host, upstream_port), TCPResponder),
    ]
    for server in servers:
        threading.Thread(target=server.serve_forever, daemon=True).start()

    ok = True
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.settimeout(3.0)
            sock.sendto(build_query(0x1234, "example.com"), (host, nginx_port))
            ok &= check_reply("UDP", sock.recvfrom(4096)[0], 0x1234)
    except OSError as exc:
        print(f"FAIL: UDP: no reply from NGINX: {exc}", file=sys.stderr)
        ok = False

    try:
        with socket.create_connection((host, nginx_port), timeout=3.0) as sock:
            query = build_query(0x5678, "example.com")
            sock.sendall(struct.pack("!H", len(query)) + query)
            length = struct.unpack("!H", recv_exact(sock, 2))[0]
            ok &= check_reply("TCP", recv_exact(sock, length), 0x5678)
    except OSError as exc:
        print(f"FAIL: TCP: no reply from NGINX: {exc}", file=sys.stderr)
        ok = False

    for server in servers:
        server.shutdown()
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
