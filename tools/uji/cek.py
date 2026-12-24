"""Tanya info server SA-MP (UDP). Keluar 0 kalau server menjawab. Pemakaian: cek.py <ip> <port>"""
import socket
import struct
import sys

ip, port = sys.argv[1], int(sys.argv[2])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(1.5)
try:
    s.sendto(b"SAMP" + bytes(map(int, ip.split("."))) + struct.pack("<H", port) + b"i", (ip, port))
    d, _ = s.recvfrom(4096)
except OSError as e:
    print("belum menjawab:", e)
    sys.exit(1)
pemain, maks = struct.unpack("<HH", d[12:16])
n = struct.unpack("<I", d[16:20])[0]
print(f"{d[20:20 + n].decode('cp1252')}: {pemain}/{maks} pemain")
