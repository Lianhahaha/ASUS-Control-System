#!/usr/bin/env python3
"""Generate the ASUS Control System icon set without external assets."""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "src-tauri" / "icons"
OUT.mkdir(parents=True, exist_ok=True)

SIZE = 1024
BG = (14, 16, 20, 255)
PANEL = (22, 26, 33, 255)
BORDER = (41, 48, 60, 255)
CYAN = (85, 194, 255, 255)

image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
draw = ImageDraw.Draw(image)

draw.rounded_rectangle([0, 0, SIZE - 1, SIZE - 1], radius=220, fill=BG)
draw.rounded_rectangle([26, 26, SIZE - 27, SIZE - 27], radius=196, outline=BORDER, width=6)
draw.rounded_rectangle([48, 48, SIZE - 49, SIZE - 49], radius=176, fill=PANEL)

# Two subtle diagonal accents.
draw.polygon([(700, 150), (860, 150), (360, 874), (200, 874)], fill=(30, 52, 70, 190))
draw.polygon([(820, 150), (900, 150), (400, 874), (320, 874)], fill=(24, 38, 52, 160))

font_path = "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"
font = ImageFont.truetype(font_path, 610)
text = "A"
bbox = draw.textbbox((0, 0), text, font=font)
x = (SIZE - (bbox[2] - bbox[0])) / 2 - bbox[0]
y = (SIZE - (bbox[3] - bbox[1])) / 2 - bbox[1] - 24
draw.text((x, y), text, font=font, fill=CYAN)

# Baseline rule.
draw.rounded_rectangle([350, 790, 674, 812], radius=11, fill=CYAN)

for size, name in [
    (1024, "icon.png"),
    (512, "512x512.png"),
    (256, "128x128@2x.png"),
    (128, "128x128.png"),
    (32, "32x32.png"),
]:
    image.resize((size, size), Image.LANCZOS).save(OUT / name)

print(f"wrote {OUT}")
