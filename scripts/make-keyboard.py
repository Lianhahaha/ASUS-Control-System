#!/usr/bin/env python3
"""Draw the keyboard preview as two SVGs that the UI stacks.

  keyboard-caps.svg   the unlit deck and keycaps
  keyboard-light.svg  everything the LEDs shine through: legends, the gaps
                      around each cap, and the translucent WASD caps

The UI uses the second file as a CSS mask over one animated colour layer, so
the light always comes out of the same places it does on the real keyboard.
Legends are converted to outlines, so no font is needed at runtime.

Needs: python-fonttools, python-brotli
"""

from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ASSETS = Path(__file__).resolve().parent.parent / "ui" / "assets"
UNIT, GAP, PAD = 56, 7, 20
ROW = [0, 40, 96, 152, 208, 264]  # top of each row
HEIGHT = [33, 49, 49, 49, 49, 49]
PAD_X = 15.3  # number pad starts here, in units

# (label, width in units); None is a spacer
ROWS = [
    [("esc", 1), (None, 0.25), ("f1", 1), ("f2", 1), ("f3", 1), ("f4", 1),
     (None, 0.25), ("f5", 1), ("f6", 1), ("f7", 1), ("f8", 1), (None, 0.25),
     ("f9", 1), ("f10", 1), ("f11", 1), ("f12", 1), (None, 0.25), ("del", 1)],
    [(c, 1) for c in "`1234567890-="] + [("backspace", 2)],
    [("tab", 1.5)] + [(c, 1) for c in "QWERTYUIOP[]"] + [("\\", 1.5)],
    [("caps", 1.75)] + [(c, 1) for c in "ASDFGHJKL;'"] + [("enter", 2.25)],
    [("shift", 2.25)] + [(c, 1) for c in "ZXCVBNM,./"] + [("shift", 2.75)],
    [("ctrl", 1.25), ("fn", 1), ("super", 1), ("alt", 1.25), ("", 5.5),
     ("alt", 1), ("ctrl", 1)],
]
NUMPAD = [
    ("home", 0, 0, 1, 1), ("end", 1, 0, 1, 1), ("pgup", 2, 0, 1, 1), ("pgdn", 3, 0, 1, 1),
    ("num", 0, 1, 1, 1), ("/", 1, 1, 1, 1), ("*", 2, 1, 1, 1), ("-", 3, 1, 1, 1),
    ("7", 0, 2, 1, 1), ("8", 1, 2, 1, 1), ("9", 2, 2, 1, 1), ("+", 3, 2, 1, 2),
    ("4", 0, 3, 1, 1), ("5", 1, 3, 1, 1), ("6", 2, 3, 1, 1),
    ("1", 0, 4, 1, 1), ("2", 1, 4, 1, 1), ("3", 2, 4, 1, 1), ("ent", 3, 4, 1, 2),
    ("0", 0, 5, 2, 1), (".", 2, 5, 1, 1),
]
ARROWS = {"left": "M5 0-4 0M0-4-4 0 0 4", "right": "M-5 0 4 0M0-4 4 0 0 4",
          "up": "M0 4 0-4M-4 0 0-4 4 0", "down": "M0-4 0 4M-4 0 0 4 4 0"}


def keys():
    """Yield (label, x, y, width, height) in pixels."""
    for r, row in enumerate(ROWS):
        x = 0.0
        for label, width in row:
            if label is not None:
                yield label, x * UNIT, ROW[r], width * UNIT - GAP, HEIGHT[r]
            x += width
    half = (HEIGHT[5] - 3) / 2
    yield "left", 12 * UNIT, ROW[5], UNIT - GAP, HEIGHT[5]
    yield "up", 13 * UNIT, ROW[5], UNIT - GAP, half
    yield "down", 13 * UNIT, ROW[5] + half + 3, UNIT - GAP, half
    yield "right", 14 * UNIT, ROW[5], UNIT - GAP, HEIGHT[5]
    for label, col, row, width, rows in NUMPAD:
        bottom = row + rows - 1
        yield (label, (PAD_X + col * 0.92) * UNIT, ROW[row],
               width * 0.92 * UNIT - GAP, ROW[bottom] + HEIGHT[bottom] - ROW[row])


def main():
    font = instantiateVariableFont(
        TTFont(ASSETS / "fonts" / "archivo.woff2"), {"wght": 560, "wdth": 108})
    glyphs, cmap, upem = font.getGlyphSet(), font.getBestCmap(), font["head"].unitsPerEm

    def legend(text, cx, cy, size):
        scale = size / upem
        names = [cmap[ord(c)] for c in text]
        x = cx - sum(glyphs[n].width for n in names) * scale / 2
        out = []
        for name in names:
            pen = SVGPathPen(glyphs, ntos=lambda v: f"{v:.1f}".rstrip("0").rstrip("."))
            glyphs[name].draw(TransformPen(pen, (scale, 0, 0, -scale, x, cy + size * 0.35)))
            out.append(pen.getCommands())
            x += glyphs[name].width * scale
        return "".join(out)

    layout = [(k, x + PAD, y + PAD, w, h) for k, x, y, w, h in keys()]
    width = round(max(x + w for _, x, _, w, _ in layout) + PAD)
    height = ROW[5] + HEIGHT[5] + PAD * 2
    size = f'xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}"'

    def rect(x, y, w, h, r=6, extra=""):
        return f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r}"{extra}/>'

    caps = "".join(rect(x, y, w, h) for _, x, y, w, h in layout)
    faces = "".join(rect(x + 2, y + 1.5, w - 4, h - 5, 5) for _, x, y, w, h in layout)
    (ASSETS / "keyboard-caps.svg").write_text(
        f'<svg {size}><rect width="{width}" height="{height}" rx="12" fill="#0c110e"/>'
        f'<g fill="#171e1a">{caps}</g><g fill="#232b26">{faces}</g></svg>\n')

    text, strokes = [], []
    for label, x, y, w, h in layout:
        cx, cy = x + w / 2, y + h / 2 - 1
        if label in ARROWS:
            strokes.append(f'<path transform="translate({cx:.1f} {cy:.1f})" d="{ARROWS[label]}"/>')
        elif label:
            text.append(legend(label, cx, cy, 17 if len(label) == 1 else 11.5))
    wasd = "".join(rect(x + 2, y + 1.5, w - 4, h - 5, 5)
                   for k, x, y, w, h in layout if k in tuple("WASD"))
    rims = "".join(rect(x, y, w, h) for _, x, y, w, h in layout)
    (ASSETS / "keyboard-light.svg").write_text(
        f'<svg {size}><defs><filter id="b" x="-5%" y="-5%" width="110%" height="110%">'
        f'<feGaussianBlur stdDeviation="2.6"/></filter></defs>'
        f'<g fill="none" stroke="#fff" stroke-width="3" opacity=".62" filter="url(#b)">{rims}</g>'
        f'<g fill="#fff" opacity=".34">{wasd}</g>'
        f'<path fill="#fff" d="{"".join(text)}"/>'
        f'<g fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" '
        f'stroke-linejoin="round">{"".join(strokes)}</g></svg>\n')
    print(f"keyboard artwork: {width}x{height}, {len(layout)} keys")


if __name__ == "__main__":
    main()
