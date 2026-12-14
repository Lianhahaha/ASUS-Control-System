#!/usr/bin/env python3
"""Draw the ASUS TUF Gaming A15 (FA506) keyboard for the lighting preview.

Positions were measured from a straight-down photo of an FA506 and are kept in
that photo's pixels; one key pitch is about 85. Legends are the US layout.

  ui/assets/keyboard-caps.svg   the deck with its LEDs off
  ui/assets/keyboard-light.svg  everything the LEDs shine through
  ui/keyboard-layout.js         key outlines for the 3D model in keyboard-3d.js

Both drawings are straight-down views, so the model uses them as textures and
they also work stacked flat where WebGL is missing. Legends become outlines, so
no font is needed at runtime.

Needs: python-fonttools, python-brotli
"""

import json
from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

UI = Path(__file__).resolve().parent.parent / "ui"
WIDTH, HEIGHT, TOP = 1575, 716, 78  # TOP: photo y that becomes 0
CLEAR = "WASD"

ICONS = {  # 24 px box, centred on 12,12
    "mute": "M3 9.5h3.5L11 6v12l-4.5-3.5H3zM14.5 9.5l6 5M20.500 9.5l-6 5",
    "voldown": "M4 9.5h3.5L12 6v12l-4.5-3.5H4zM15.500 9.8q1.800 2.200 0 4.400",
    "volup": "M3 9.5h3.5L11 6v12l-4.5-3.5H3zM14.500 9.800q1.800 2.200 0 4.400M17.500 7.500q3.600 4.500 0 9",
    "mic": "M9.5 6.500q2.500-3 5 0v5q-2.500 3-5 0zM6.500 11q1 5.500 5.500 5.500t5.500-5.500M12 16.500V20M5 20 19 4",
    "fan": "M12 12q-5-3-2-8 5 1 2 8 3-5 8-2-1 5-8 2 5 3 2 8-5-1-2-8-3 5-8 2 1-5 8-2",
    "touch": "M4 5h16v14H4zM9 9l6 6M15 9l-6 6",
    "dim": "M4 5h16v14H4zM12 9.500v5M9.800 10.700l4.400 2.600M14.200 10.700l-4.400 2.600",
    "bright": "M4 5h16v14H4zM12 7.500v9M8 9.700l8 4.600M16 9.700l-8 4.600",
    "screens": "M1.500 7h8v8h-8zM11 17l3-11M15.500 6.500h7v7h-7zM14.500 16.500h9",
    "pad": "M5 4h14v16H5zM5 15h14M12 15v5M3.500 21 20.500 3",
    "plane": "M20 4 4 11l5 2.500L11.500 20zM9 13.500 20 4",
    "tab": "M4 8h15M4 8l3.500-3M4 8l3.500 3M4 4.500v7M20 16H5M20 16l-3.500-3M20 16l-3.500 3M20 12.500v7",
    "back": "M-6 12h36M-6 12l7-4M-6 12l7 4",
    "enter": "M24 7v6H1M1 13l6-4M1 13l6 4",
    "shift": "M12 5 5 12.500h3.500V18h7v-5.500H19z",
    "win": "M4 6.200 11 5.200v6.300H4zM12.500 5 20 4v7.500h-7.500zM4 12.800h7v6.300l-7-1zM12.500 12.800H20V20l-7.500-1z",
    "left": "M15 6 7 12l8 6", "right": "M9 6l8 6-8 6", "up": "M6 15l6-8 6 8", "down": "M6 9l6 8 6-8",
    "space": "M-26 5h76",
    "power": "M8.200 7.200a6.500 6.500 0 1 0 7.600 0M12 4v7.500",
}


def box(x, y, w, h):
    return [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]


def keys():
    """Yield (code, outline, marks). A mark is (text or icon, dx, dy, size)."""
    def icon(name, size=26, dx=0, dy=0):
        return ("@" + name, dx, dy, size)

    y, h = 232, 43
    yield "Escape", box(24, y, 72, h), [("ESC", 0, 0, 15)]
    function = ["mute", "voldown", "volup", "mic", "fan", "touch", "dim", "bright", "screens", "pad", None, "plane"]
    for n, (x, name) in enumerate(zip([193, 278, 363, 449, 561, 646, 732, 818, 930, 1015, 1101, 1187], function), 1):
        glyph = icon(name, 23, -3, 3) if name else ("Zz", -3, 4, 16)
        yield f"F{n}", box(x, y, 72, h), [glyph, (f"F{n}", 19, -11, 10)]
    for code, x, w, a, b in [("Delete", 1274, 56, "DELETE", "INSERT"), ("Pause", 1345, 56, "PAUSE", "BREAK"),
                             ("PrintScreen", 1416, 56, "PRTSC", "SYSRQ"), ("Home", 1486, 58, "HOME", "END")]:
        yield code, box(x, y, w, h), [(a, 0, -9, 9), (b, 0, 10, 9)]

    y, h = 288, 70
    for i, (code, low, high) in enumerate(
            [("Backquote", "`", "~")] + [(f"Digit{d}", d, s) for d, s in zip("1234567890", "!@#$%^&*()")]
            + [("Minus", "-", "_"), ("Equal", "=", "+")]):
        yield code, box(22 + i * 84.9, y, 72, h), [(low, 0, 2, 25), (high, -21, -18, 18)]
    yield "Backspace", box(1125, y, 136, h), [icon("back", 27)]
    yield "NumLock", box(1275, y, 56, h), [("NUM LK", 0, 0, 9.5)]
    yield "NumpadDivide", box(1346, y, 56, h), [("/", 0, 0, 22)]
    yield "NumpadMultiply", box(1417, y, 56, h), [("*", 0, 4, 26)]
    yield "NumpadSubtract", box(1488, y, 57, h), [("-", 0, 0, 24)]

    y = 371
    yield "Tab", box(20, y, 115, h), [icon("tab", 26)]
    for i, c in enumerate("QWERTYUIOP"):
        yield f"Key{c}", box(148 + i * 85, y, 71, h), [(c, 0, 0, 25)]
    yield "BracketLeft", box(998, y, 71, h), [("[", 0, 2, 23), ("{", -21, -18, 18)]
    yield "BracketRight", box(1083, y, 71, h), [("]", 0, 2, 23), ("}", -21, -18, 18)]
    yield "Backslash", box(1168, y, 93, h), [("\\", 0, 2, 23), ("|", -30, -18, 18)]

    y = 454
    yield "CapsLock", box(18, y, 137, h), [("CAPS", 0, -9, 15), ("LOCK", 0, 9, 15)]
    for i, c in enumerate("ASDFGHJKL"):
        yield f"Key{c}", box(168 + i * 85, y, 71, h), [(c, 0, 0, 25)]
    yield "Semicolon", box(933, y, 72, h), [(";", 0, 2, 23), (":", -21, -18, 18)]
    yield "Quote", box(1019, y, 72, h), [("'", 0, 4, 23), ('"', -21, -16, 18)]
    yield "Enter", box(1105, y, 157, h), [icon("enter", 25)]

    y = 538
    yield "ShiftLeft", box(16, y, 178, h), [icon("shift", 27)]
    for i, c in enumerate("ZXCVBNM"):
        yield f"Key{c}", box(208 + i * 85.3, y, 72, h), [(c, 0, 0, 25)]
    for code, x, low, high in [("Comma", 805, ",", "<"), ("Period", 891, ".", ">"), ("Slash", 977, "/", "?")]:
        yield code, box(x, y, 72, h), [(low, 0, 2, 23), (high, -21, -18, 18)]
    yield "ShiftRight", box(1062, y, 201, h), [icon("shift", 27)]

    y = 621
    yield "ControlLeft", box(15, y, 93, h), [("CTRL", 0, 0, 15)]
    yield "Fn", box(120, y, 73, h), [("FN", 0, 0, 15)]
    yield "MetaLeft", box(206, y, 72, h), [icon("win", 30)]
    yield "AltLeft", box(291, y, 72, h), [("ALT", 0, 0, 15)]
    yield "Space", [(377, y), (792, y), (792, 691), (606, 691), (586, 711), (394, 711), (377, 694)], \
        [icon("space", 24, 0, -20)]
    yield "AltRight", box(805, y, 72, h), [("ALT", 0, 0, 15)]
    yield "FnRight", box(890, y, 73, h), [("FN", 0, 0, 15)]
    yield "ControlRight", box(976, y, 72, h), [("CTRL", 0, 0, 15)]
    yield "ArrowUp", box(1134, 622, 58, 46), [icon("up", 21)]
    for code, x, name in [("ArrowLeft", 1062, "left"), ("ArrowDown", 1134, "down"), ("ArrowRight", 1206, "right")]:
        yield code, box(x, 681, 58, 45), [icon(name, 21)]

    for digit, x, y, sub in [("7", 1276, 371, "HOME"), ("8", 1347, 371, "@up"), ("9", 1418, 371, "PGUP"),
                             ("4", 1276, 454, "@left"), ("5", 1347, 454, None), ("6", 1418, 454, "@right"),
                             ("1", 1276, 538, "END"), ("2", 1347, 538, "@down"), ("3", 1418, 538, "PGDN")]:
        marks = [(digit, 0, -8 if sub else 0, 24)]
        if sub:
            marks.append((sub, 0, 16, 15 if sub[0] == "@" else 9))
        yield f"Numpad{digit}", box(x, y, 57, 70), marks
    yield "Numpad0", box(1276, 621, 130, 71), [("0", 0, -8, 24), ("INSERT", 0, 16, 9)]
    yield "NumpadDecimal", box(1419, 621, 59, 71), [(".", 0, -12, 24), ("DELETE", 0, 16, 9)]
    yield "NumpadAdd", box(1488, 371, 59, 154), [("+", 0, 0, 25)]
    yield "NumpadEnter", box(1490, 538, 59, 155), [("ENTER", 0, 0, 9)]


def rounded(points, inset=0.0, r=7.0):
    """SVG path for a clockwise polygon, inset and with filleted corners."""
    n, out = len(points), []
    def unit(a, b):
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = (dx * dx + dy * dy) ** 0.5
        return dx / length, dy / length
    moved = []
    for i, p in enumerate(points):
        a, b = unit(points[i - 1], p), unit(p, points[(i + 1) % n])
        na, nb = (-a[1], a[0]), (-b[1], b[0])
        k = inset / (1 + na[0] * nb[0] + na[1] * nb[1])
        moved.append((p[0] + (na[0] + nb[0]) * k, p[1] + (na[1] + nb[1]) * k))
    for i, p in enumerate(moved):
        a, b = unit(moved[i - 1], p), unit(p, moved[(i + 1) % n])
        out.append(f"{'L' if out else 'M'}{p[0] - a[0] * r:.1f} {p[1] - a[1] * r:.1f}"
                   f"Q{p[0]:.1f} {p[1]:.1f} {p[0] + b[0] * r:.1f} {p[1] + b[1] * r:.1f}")
    return "".join(out) + "Z"


def main():
    font = instantiateVariableFont(
        TTFont(UI / "assets" / "fonts" / "archivo.woff2"), {"wght": 620, "wdth": 125})
    glyphs, cmap, upem = font.getGlyphSet(), font.getBestCmap(), font["head"].unitsPerEm

    def lettering(string, cx, cy, size):
        scale = size / upem
        names = [cmap[ord(c)] for c in string]
        x = cx - sum(glyphs[n].width for n in names) * scale / 2
        out = []
        for name in names:
            pen = SVGPathPen(glyphs, ntos=lambda v: f"{v:.1f}".rstrip("0").rstrip("."))
            glyphs[name].draw(TransformPen(pen, (scale, 0, 0, -scale, x, cy + size * 0.35)))
            out.append(pen.getCommands())
            x += glyphs[name].width * scale
        return "".join(out)

    def drawing(name, cx, cy, size):
        s = size / 24
        fill = ' fill="currentColor" stroke="none"' if name == "win" else ""
        return (f'<path transform="translate({cx - 12 * s:.1f} {cy - 12 * s:.1f}) scale({s:.3f})" '
                f'stroke-width="{1.9 / s:.2f}"{fill} d="{ICONS[name]}"/>')

    layout = [(code, [(x, y - TOP) for x, y in shape], marks) for code, shape, marks in keys()]
    text, icons, clear, clear_text = [], [], [], []
    for code, shape, marks in layout:
        x0, x1 = min(p[0] for p in shape), max(p[0] for p in shape)
        y0, y1 = min(p[1] for p in shape), max(p[1] for p in shape)
        is_clear = code[:3] == "Key" and code[3] in CLEAR
        for mark, dx, dy, size in marks:
            cx, cy = (x0 + x1) / 2 + dx, (y0 + y1) / 2 + dy
            if mark[0] == "@" and len(mark) > 1:
                icons.append(drawing(mark[1:], cx, cy, size))
            elif is_clear:
                clear.append(rounded(shape, 4, 5) + lettering(mark, cx, cy, size))
                clear_text.append(lettering(mark, cx, cy, size))
            else:
                text.append(lettering(mark, cx, cy, size))

    legends = (f'<path d="{"".join(text)}"/><g fill="none" stroke="currentColor" '
               f'stroke-linecap="round" stroke-linejoin="round">{"".join(icons)}</g>')
    size = f'xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {WIDTH} {HEIGHT}" width="{WIDTH}" height="{HEIGHT}"'

    # Deck details: the slanted vents and the hexagonal power button.
    vents = "".join(f"M{x} {147 - TOP}l28 38h7l-28-38z" for x in range(648, 1100, 15))
    faint = "".join(f"M{x} {147 - TOP}l28 38h5l-28-38z" for x in [*range(333, 640, 15), *range(1104, 1200, 15)])
    cy = 164 - TOP
    hexagon = rounded([(1483, cy - 29), (1520, cy - 29), (1538, cy), (1520, cy + 29), (1483, cy + 29), (1465, cy)], 0, 4)
    well = rounded([(8, 214 - TOP), (1567, 214 - TOP), (1567, 702 - TOP), (1556, 713 - TOP), (1290, 713 - TOP),
                    (1270, 738 - TOP), (1052, 738 - TOP), (1032, 722 - TOP), (8, 722 - TOP)], 0, 8)
    caps = "".join(rounded(shape) for _, shape, _ in layout)
    faces = "".join(rounded(shape, 3, 5) for _, shape, _ in layout)
    clear_faces = "".join(rounded(shape, 2, 5) for code, shape, _ in layout if code[:3] == "Key" and code[3] in CLEAR)

    (UI / "assets" / "keyboard-caps.svg").write_text(
        f'<svg {size} color="#8d9491" fill="currentColor">'
        f'<rect width="{WIDTH}" height="{HEIGHT}" rx="16" fill="#2b2f32"/>'
        f'<path d="{faint}" fill="#232629"/><path d="{vents}" fill="#111315"/>'
        f'<path d="{well}" fill="#1d2022"/>'
        f'<path d="{hexagon}" fill="#191b1d" stroke="#3b4044" stroke-width="3"/>'
        f'<g fill="none" stroke="currentColor" stroke-linecap="round">{drawing("power", 1501.5, cy + 1, 30)}</g>'
        f'<path d="{caps}" fill="#131517"/><path d="{faces}" fill="#282b2e"/>'
        f'<path d="{clear_faces}" fill="#a9aeac"/>{legends}'
        f'<path d="{"".join(clear_text)}" fill="#1c1f20"/></svg>\n')
    (UI / "assets" / "keyboard-light.svg").write_text(
        f'<svg {size} color="#fff" fill="#fff"><defs><filter id="b" x="-3%" y="-3%" width="106%" height="106%">'
        f'<feGaussianBlur stdDeviation="3"/></filter></defs>'
        f'<path d="{caps}" fill="none" stroke="#fff" stroke-width="5" opacity=".6" filter="url(#b)"/>'
        f'<path d="{"".join(clear)}" fill-rule="evenodd" opacity=".8"/>{legends}</svg>\n')

    data = {"width": WIDTH, "height": HEIGHT, "keys": [
        {"code": code, "outline": [[round(x, 1), round(y, 1)] for x, y in shape]} for code, shape, _ in layout]}
    (UI / "keyboard-layout.js").write_text(
        "// Generated by scripts/make-keyboard.py\n"
        f"window.KEYBOARD_LAYOUT = {json.dumps(data, separators=(',', ':'))};\n")
    print(f"{len(layout)} keys")


if __name__ == "__main__":
    main()
