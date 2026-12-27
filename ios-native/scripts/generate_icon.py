#!/usr/bin/env python3
"""生成 TrackFerry iOS 应用图标（1024x1024 PNG，纯标准库）。"""
import math
import struct
import zlib
from pathlib import Path

SIZE = 1024
OUT = Path(__file__).resolve().parents[1] / "TrackFerry" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"


def lerp(a, b, t):
    return a + (b - a) * t


def main():
    rows = []
    cx = cy = SIZE / 2.0
    for y in range(SIZE):
        row = bytearray([0])  # filter type 0
        ny = (y - cy) / (SIZE / 2.0)
        for x in range(SIZE):
            nx = (x - cx) / (SIZE / 2.0)
            dist = math.sqrt(nx * nx + ny * ny)
            # 背景：夜渡深青渐变
            t = max(0.0, min(1.0, (y / SIZE) * 0.7 + (1.0 - dist) * 0.25))
            r = lerp(13, 26, t)
            g = lerp(20, 54, t)
            b = lerp(23, 62, t)
            # 中心暖金圆
            if dist < 0.56:
                glow = max(0.0, 1.0 - dist / 0.56)
                r = lerp(r, 244, 0.92)
                g = lerp(g, 201, 0.92)
                b = lerp(b, 93, 0.92)
                r = min(255, r + glow * 10)
                # 圆形内的三道波纹（深青）
                for radius, width in [(0.26, 0.022), (0.38, 0.018), (0.49, 0.015)]:
                    if abs(dist - radius) < width:
                        r, g, b = 16, 34, 39
                # 中心音符圆点
                if dist < 0.13:
                    r, g, b = 16, 34, 39
                # 音符竖杆与旗
                if 0.10 < nx < 0.17 and -0.36 < ny < 0.02:
                    r, g, b = 16, 34, 39
                if -0.02 < ny < 0.05 and 0.08 < nx < 0.34:
                    r, g, b = 16, 34, 39
            row.extend((int(r), int(g), int(b), 255))
        rows.append(bytes(row))

    raw = b"".join(rows)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    OUT.write_bytes(png)
    print(f"generated {OUT} ({len(png)} bytes)")


if __name__ == "__main__":
    main()
