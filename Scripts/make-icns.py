#!/usr/bin/env python3
import pathlib
import struct
import sys

iconset = pathlib.Path(sys.argv[1])
output = pathlib.Path(sys.argv[2])
representations = [
    (b"ic07", "icon_128x128.png", 128),
    (b"ic08", "icon_256x256.png", 256),
    (b"ic09", "icon_512x512.png", 512),
    (b"ic10", "icon_512x512@2x.png", 1024),
]

chunks = []
for chunk_type, filename, expected_size in representations:
    png = (iconset / filename).read_bytes()
    if png[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"{filename} is not a PNG")
    width, height = struct.unpack(">II", png[16:24])
    if (width, height) != (expected_size, expected_size):
        raise SystemExit(f"{filename} is {width}x{height}, expected {expected_size}x{expected_size}")
    chunks.append(chunk_type + struct.pack(">I", len(png) + 8) + png)

payload = b"".join(chunks)
output.parent.mkdir(parents=True, exist_ok=True)
output.write_bytes(b"icns" + struct.pack(">I", len(payload) + 8) + payload)
