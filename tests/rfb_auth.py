"""rfb_auth.py <host> <port> <password>: one VNC handshake (RFB 3.8) against host:port, run inside a computer.

Prints `types <n>...` (the security types the server offers) and then `auth ok` or `auth failed`; exit 0 either way
when the handshake itself worked, 1 when it did not. VNC authentication is DES of the server's challenge with the
password (first 8 bytes, each byte's bits reversed) as the key; the DES comes from openssl's legacy provider.
"""
import socket
import subprocess
import sys


def recv(s, n):
    b = b""
    while len(b) < n:
        c = s.recv(n - len(b))
        if not c:
            raise EOFError("closed")
        b += c
    return b


def des(key, data):
    k = bytes(int("{:08b}".format(c)[::-1], 2) for c in key)
    r = subprocess.run(["openssl", "enc", "-des-ecb", "-nopad", "-K", k.hex(), "-provider", "legacy",
                        "-provider", "default"], input=data, capture_output=True, check=True)
    return r.stdout[:16]


def main():
    host, port, pw = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    s = socket.create_connection((host, port), timeout=5)
    if not recv(s, 12).startswith(b"RFB 003."):
        print("not a VNC server")
        return 1
    s.sendall(b"RFB 003.008\n")
    n = recv(s, 1)[0]
    types = list(recv(s, n)) if n else []
    print("types " + " ".join(str(t) for t in types))
    if 2 not in types:
        return 0
    s.sendall(bytes([2]))
    challenge = recv(s, 16)
    key = (pw.encode() + b"\0" * 8)[:8]
    s.sendall(des(key, challenge))
    status = int.from_bytes(recv(s, 4), "big")
    print("auth ok" if status == 0 else "auth failed")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, EOFError, subprocess.CalledProcessError) as e:
        print("handshake failed: %s" % e)
        sys.exit(1)
