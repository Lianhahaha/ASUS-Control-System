#!/usr/bin/env python3
"""Render the app icon set from ui/assets/tuf-mark.svg.

Needs: python-pillow, librsvg (rsvg-convert)
"""

import io
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "src-tauri" / "icons"
MARK = ROOT / "ui" / "assets" / "tuf-mark.svg"
SIZE = 1024

tile = Image.new("RGBA", (SIZE * 2, SIZE * 2), (0, 0, 0, 0))
ImageDraw.Draw(tile).rounded_rectangle(
    [0, 0, SIZE * 2 - 1, SIZE * 2 - 1], radius=440, fill=(22, 22, 22, 255))
icon = tile.resize((SIZE, SIZE), Image.LANCZOS)

png = subprocess.run(
    ["rsvg-convert", "-w", "680", str(MARK)], check=True, capture_output=True).stdout
mark = Image.open(io.BytesIO(png)).convert("RGBA")
icon.alpha_composite(mark, ((SIZE - mark.width) // 2, (SIZE - mark.height) // 2 + 12))

for size, name in [
    (1024, "icon.png"),
    (512, "512x512.png"),
    (256, "128x128@2x.png"),
    (128, "128x128.png"),
    (32, "32x32.png"),
]:
    icon.resize((size, size), Image.LANCZOS).save(OUT / name)
print(f"wrote {OUT}")
