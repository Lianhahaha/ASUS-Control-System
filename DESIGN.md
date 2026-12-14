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

Tokens are in `ui/css/tokens.css`.

- The greens are a TUF chassis: `--rail` for the sidebar, `--ground` for the
  page, `--well` for recessed areas, `--raised` for things you can press.
- `--gold` comes from the wordmark and means "this is on". Don't use it for
  decoration or for buttons that aren't a current state.
- `--good`, `--warn` and `--bad` are for state only.
- `--series-cpu` and `--series-gpu` are for the chart only, and were checked for
  colour-blind separation.

## Type

Archivo, one family. Headings are slightly expanded (`font-stretch`) and
semibold. Numbers are tabular so live readings don't jitter.

## The keyboard

The preview is the one expressive element. `scripts/make-keyboard.py` draws two
layers: the unlit caps, and a mask of everything the LEDs shine through. One
coloured layer animates behind the mask, so every effect is a few lines of CSS.
It pauses when the window loses focus.

## Words

Say what a control does in the user's terms. Leave out roadmap notes, daemon
internals and tips about gestures. An error says what failed and why.
