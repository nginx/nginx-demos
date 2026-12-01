#!/usr/bin/env python3
"""Integration test helper for ngx_stream_radius_module (used by tests/ci.sh).

Starts a one-shot UDP RADIUS upstream returning Access-Accept, sends an
Access-Request for user "alice" through NGINX, and checks the reply.
"""
import socket
import struct
import sys
import threading


def build_access_request(identifier: int, username: str) -> bytes:
    user_bytes = username.encode("utf-8")
    attr = struct.pack("!BB", 1, 2 + len(user_bytes)) + user_bytes  # User-Name (type 1)
    total_len = 20 + len(attr)
    authenticator = bytes(range(16))
    return struct.pack("!BBH", 1, identifier, total_len) + authenticator + attr


def build_access_accept(identifier: int) -> bytes:
    return struct.pack("!BBH", 2, identifier, 20) + bytes(16)


def main() -> int:
    host = sys.argv[1] if len(sys.argv) > 1 else "127.0.0.1"
    nginx_port = int(sys.argv[2]) if len(sys.argv) > 2 else 1812
    upstream_port = int(sys.argv[3]) if len(sys.argv) > 3 else 18120

    upstream = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    upstream.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    upstream.bind((host, upstream_port))
    upstream.settimeout(2.0)

    upstream_err = []

    def serve_once():
        try:
            data, addr = upstream.recvfrom(4096)
            if len(data) < 20 or data[0] != 1:
                upstream_err.append(f"unexpected request packet: {data!r}")
                return
            upstream.sendto(build_access_accept(data[1]), addr)
        except Exception as exc:
            upstream_err.append(str(exc))
        finally:
            upstream.close()

    t = threading.Thread(target=serve_once, daemon=True)
    t.start()

    client = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    client.settimeout(2.0)
    try:
        client.sendto(build_access_request(42, "alice"), (host, nginx_port))
        reply, _ = client.recvfrom(4096)
    except Exception as exc:
        print(f"FAIL: no RADIUS reply from NGINX: {exc}", file=sys.stderr)
        return 1
    finally:
        client.close()
        t.join(timeout=2.0)

    if upstream_err:
        print(f"FAIL: upstream error: {upstream_err[0]}", file=sys.stderr)
        return 1
    if len(reply) < 20 or reply[0] != 2 or reply[1] != 42:
        print(f"FAIL: unexpected RADIUS reply: {reply!r}", file=sys.stderr)
        return 1

    print("ok: Access-Request proxied and Access-Accept received")
    return 0


if __name__ == "__main__":
    sys.exit(main())
