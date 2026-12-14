# Design

The app is a settings panel: open it, change one thing, close it. Every choice
below serves that.

## Structure

- One sidebar item is one page. Nothing in the sidebar scrolls another page.
- A page is a list of sections, a section is a list of fields, and a field is a
  name on the left with one control beside it. Use `Ui.section` and `Ui.field`.
- Group with space and a hairline. Don't put sections in boxes.
- Show a reading once per page. Versions and service status live on System.
- Show only the settings that do something. The Keyboard page hides colour for
  the rainbow effects because they ignore it.

## Colour

Colours are in `ui/css/themes.css`, everything else in `ui/css/tokens.css`. Use
the tokens, never a literal colour, or the control breaks in the other themes.

- The default greens are a TUF chassis: `--rail` for the sidebar, `--ground` for the
  page, `--well` for recessed areas, `--raised` for things you can press.
- `--accent` (TUF gold unless changed) means "this is on". Don't use it for
  decoration or for buttons that aren't a current state.
- `--good`, `--warn` and `--bad` are for state only.
- `--series-cpu` and `--series-gpu` are for the chart only, and were checked for
  colour-blind separation.

- A dark theme is a hue, a tint strength and a lightness drop; the other colours
  follow. Add its line there and its name to `ui/src/Theme.elm`.

## Type

Archivo, one family. Headings are slightly expanded (`font-stretch`) and
semibold. Numbers are tabular so live readings don't jitter.

## The keyboard

The one expressive element: a model of the TUF A15 (FA506) deck you can turn.

- `scripts/make-keyboard.py` holds the measured layout and draws two
  straight-down views: the unlit deck, and a mask of everything the LEDs shine
  through. Change a key there, never in the generated files.
- `ui/keyboard-3d.js` extrudes that layout, uses the drawings as textures, and
  plays the running effect. No libraries.
- Drag turns it and the wheel zooms towards the pointer; arrow, plus and minus
  keys do the same. "Reset view" appears once it has been moved.
- Effects play even when the desktop has animations turned off, because the
  motion is the setting being shown. Everything else respects that preference.
- It only redraws while something moves, and stops when the window loses focus.
- Without WebGL 2 the same two drawings are stacked flat.

## Logo

`ui/assets/tuf-mark.svg` is the only source. `scripts/make-icon.py` renders the
app icons from it. Keep it in its own light grey (dark grey on the Light theme); don't tint it.

## Words

Say what a control does in the user's terms. Leave out roadmap notes, daemon
internals and tips about gestures. An error says what failed and why.
