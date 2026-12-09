#!/usr/bin/env python3
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
"""Clean-room zero-metadata macOS AppIcon.icns generator for Tockslip.

Renders Tockslip's original minimalist editorial icon (dark slate squircle,
warm archival paper slip, subtle clock tick accent, and amber blinking body caret)
writing ONLY standard PNG IHDR, IDAT, and IEND chunks (zero tEXt/zTXt/iTXt/eXIf
metadata chunks) and compiles AppIcon.icns via macOS `/usr/bin/iconutil`.
"""

from __future__ import annotations

import math
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

PNG_SIG = b"\x89PNG\r\n\x1a\n"

ICNS_PNG_TYPES = [
    (b"icp4", 16),
    (b"icp5", 32),
    (b"icp6", 64),
    (b"ic07", 128),
    (b"ic08", 256),
    (b"ic09", 512),
    (b"ic10", 1024),
]


def _png_chunk(chunk_type: bytes, payload: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + payload) & 0xFFFFFFFF
    return struct.pack(">I", len(payload)) + chunk_type + payload + struct.pack(">I", crc)


def _inside_rounded_rect(px: float, py: float, x0: float, y0: float, x1: float, y1: float, r: float) -> bool:
    if px < x0 or px > x1 or py < y0 or py > y1:
        return False
    cx = min(max(px, x0 + r), x1 - r)
    cy = min(max(py, y0 + r), y1 - r)
    dx = px - cx
    dy = py - cy
    return (dx * dx + dy * dy) <= (r * r)


def render_icon_png_bytes(size: int) -> bytes:
    """Renders an RGBA PNG buffer containing strictly IHDR, IDAT, and IEND chunks."""
    s = float(size)
    pad = s * 0.08
    outer_r = s * 0.21

    slip_x0, slip_y0 = s * 0.23, s * 0.19
    slip_x1, slip_y1 = s * 0.77, s * 0.81
    slip_r = s * 0.06

    # Blinking body caret bar at Line 1, Column 0 of the note slip
    caret_x0 = s * 0.31
    caret_x1 = caret_x0 + max(2.0, s * 0.038)
    caret_y0 = s * 0.30
    caret_y1 = s * 0.48

    # Subtle plain-text horizontal rules symbolizing clean monospaced body lines
    line1_x0, line1_x1 = caret_x1 + s * 0.035, s * 0.67
    line1_y0, line1_y1 = s * 0.35, s * 0.35 + max(1.5, s * 0.032)

    line2_x0, line2_x1 = s * 0.31, s * 0.69
    line2_y0, line2_y1 = s * 0.55, s * 0.55 + max(1.5, s * 0.028)

    line3_x0, line3_x1 = s * 0.31, s * 0.58
    line3_y0, line3_y1 = s * 0.65, s * 0.65 + max(1.5, s * 0.028)

    # Subtle timestamp clock ring in top-right badge of slip
    clk_cx, clk_cy = s * 0.67, s * 0.28
    clk_r_outer = s * 0.045
    clk_r_inner = s * 0.026

    rows: list[bytes] = []
    for y in range(size):
        py = y + 0.5
        row = bytearray(1 + size * 4)
        row[0] = 0  # PNG filter type 0 (None)
        offset = 1

        for x in range(size):
            px = x + 0.5
            if not _inside_rounded_rect(px, py, pad, pad, s - pad, s - pad, outer_r):
                r, g, b, a = (0, 0, 0, 0)
            elif _inside_rounded_rect(px, py, slip_x0, slip_y0, slip_x1, slip_y1, slip_r):
                dist_clk = math.hypot(px - clk_cx, py - clk_cy)
                if caret_x0 <= px <= caret_x1 and caret_y0 <= py <= caret_y1:
                    # Warm amber blinking body caret (#D97706)
                    r, g, b, a = (217, 119, 6, 255)
                elif clk_r_inner <= dist_clk <= clk_r_outer:
                    # Precision timestamp clock ring (#475569)
                    r, g, b, a = (71, 85, 105, 255)
                elif (
                    (line1_x0 <= px <= line1_x1 and line1_y0 <= py <= line1_y1)
                    or (line2_x0 <= px <= line2_x1 and line2_y0 <= py <= line2_y1)
                    or (line3_x0 <= px <= line3_x1 and line3_y0 <= py <= line3_y1)
                ):
                    # Crisp ink rules (#94A3B8)
                    r, g, b, a = (148, 163, 184, 255)
                else:
                    # Archival paper slip (#F8FAFC)
                    r, g, b, a = (248, 250, 252, 255)
            else:
                # Deep slate background (#111827)
                r, g, b, a = (17, 24, 39, 255)

            row[offset] = r
            row[offset + 1] = g
            row[offset + 2] = b
            row[offset + 3] = a
            offset += 4

        rows.append(bytes(row))

    raw_scanlines = b"".join(rows)
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    idat = zlib.compress(raw_scanlines, level=9)
    return PNG_SIG + _png_chunk(b"IHDR", ihdr) + _png_chunk(b"IDAT", idat) + _png_chunk(b"IEND", b"")


def build_icns(output_icns_path: Path) -> None:
    """Packs standard zero-metadata PNG representations directly into an Apple ICNS container."""
    output_icns_path.parent.mkdir(parents=True, exist_ok=True)
    elements: list[bytes] = []
    for ostype, dim in ICNS_PNG_TYPES:
        png_bytes = render_icon_png_bytes(dim)
        elements.append(ostype + struct.pack(">I", 8 + len(png_bytes)) + png_bytes)

    body = b"".join(elements)
    icns_bytes = b"icns" + struct.pack(">I", 8 + len(body)) + body
    output_icns_path.write_bytes(icns_bytes)


def main() -> int:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("dist/AppIcon.icns")
    build_icns(out)
    print(f"Generated zero-metadata AppIcon.icns -> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
