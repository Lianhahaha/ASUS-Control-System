#!/usr/bin/env python3
"""Generate the app icon set from the official TUF wordmark mark."""

import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "src-tauri" / "icons"
MARK = ROOT / "ui" / "assets" / "tuf-mark.svg"
OUT.mkdir(parents=True, exist_ok=True)

SIZE = 1024
BG = (12, 15, 20, 255)
BORDER = (230, 167, 74, 90)

image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
draw = ImageDraw.Draw(image)
draw.rounded_rectangle([0, 0, SIZE - 1, SIZE - 1], radius=220, fill=BG)
draw.rounded_rectangle([28, 28, SIZE - 29, SIZE - 29], radius=196, outline=BORDER, width=4)

rendered = Path(tempfile.gettempdir()) / "tuf-mark-icon.png"
try:
    subprocess.run(
        ["rsvg-convert", "-w", "700", "-h", "360", str(MARK), "-o", str(rendered)],
        check=True,
        capture_output=True,
    )
    mark = Image.open(rendered).convert("RGBA")
    image.alpha_composite(mark, ((SIZE - mark.width) // 2, (SIZE - mark.height) // 2))
except Exception:
    font = ImageFont.truetype("/usr/share/fonts/TTF/DejaVuSans-Bold.ttf", 610)
    draw.text((362, 150), "A", font=font, fill=(230, 167, 74, 255))

for size, name in [
    (1024, "icon.png"),
    (512, "512x512.png"),
    (256, "128x128@2x.png"),
    (128, "128x128.png"),
    (32, "32x32.png"),
]:
    image.resize((size, size), Image.LANCZOS).save(OUT / name)

print(f"wrote {OUT}")
