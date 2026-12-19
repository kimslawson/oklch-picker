# OKLCH Picker

[![CI](https://github.com/kimslawson/oklch-picker/actions/workflows/ci.yml/badge.svg)](https://github.com/kimslawson/oklch-picker/actions/workflows/ci.yml)

A compact OKLCH color picker for the standard macOS Colors window, based on
[Oklchroma](https://slawson.org/oklchroma/). Once installed, it appears as an
extra page (a hue ring with a checkmark) in the Colors window of any app that
uses it: TextEdit, Pages, Keynote, Pixelmator Pro, and many others.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/colors-window-dark.png">
  <img src="docs/images/colors-window-light.png" width="225" alt="The macOS Colors window showing the OKLCH picker: swatch, oklch() and hex values, sRGB and P3 pills, L, C and H sliders with out-of-gamut areas marked, and a ramp of ten shades">
</picture>

There's also a [script and a floating panel for Affinity](#affinity), which
handles colors from the Colors window inaccurately.

**Contents:** [Install](#build-and-install) · [What's in it](#whats-in-it) ·
[Development](#development) · [Affinity](#affinity)

## Quick start

With macOS 14 or later and Xcode (or its command-line tools) installed:

```bash
git clone https://github.com/kimslawson/oklch-picker.git
cd oklch-picker
scripts/build.sh --install
```

Then reopen an app, show its Colors window (in TextEdit: Format → Font → Show
Colors, or ⇧⌘C) and click the hue ring with the checkmark.

## What's in it

- **Swatch, `oklch()` value and hex.** Click the swatch to copy the
  `oklch()` value, or double-click it to copy the hex value. Below 100%
  Opacity, the copy includes it: `oklch(62.0% 0.150 260 / 50%)` or
  `#4d84df80`. Click the `oklch()` line to type or paste a color
  (`oklch(62% 0.15 260)`, `0.62 0.15 260`, or `#4d84df`); a pasted opacity
  (`/ 50%` or `#rrggbbaa`, also in the hex field) sets the Opacity slider. The
  hex value is gamut-mapped to sRGB.
- **Undo / redo.** The tiny arrows above the swatch's corners step back and
  forward through your color changes (a drag or a typed value is one step).
  Changing the color after going back drops the steps ahead, as usual.
- **Eyedropper.** Beside the pills; picks a color from anywhere on the screen
  with the system loupe (Esc cancels). The Opacity stays as it is.
- **sRGB / P3 pills.** Outlined green when the color fits that gamut, filled
  orange/red when it doesn't.
- **L, C, H sliders.** Each track shows the colors you'd actually get at the
  current values of the other two (gamut-mapped like the swatch, so at 100%
  lightness the C and H tracks are plain white). Diagonal stripes mark colors
  outside sRGB; cross-hatching marks colors outside Display P3 as well. The
  two checkboxes under the shades switch each marking on or off (both on by
  default), for example to see the sliders unobstructed while choosing a
  color. Click the track to jump there, or drag. Clicking the thumb itself
  only selects the slider, so the arrow keys can make fine changes (Shift for
  bigger steps). Or type into the value fields.
- **Shades.** Oklchroma's 10-step ramp. Click a shade to pick it; the ramp
  stays put, so you can pick several shades from one ramp. Once a shade is
  focused, ← and → pick the neighboring shade (Home and End jump to the ends).
  **10% / 1%** switches between the ten main shades and steps of 1%: the ten
  swatches then center on the selected shade, and the ‹ › arrows in the
  margins move them along by 1% (hold to keep going, 1–100) without changing
  the color. Going back to 10% picks the closest 10% shade. *As is / sRGB /
  P3* (labeled "Fit to gamut" when the window is wide enough) applies
  Oklchroma's non-destructive gamut fit to the shades.
- **Advanced…** opens a popover with the ramp settings: hue shift, chroma
  floor, and the chroma curve (Linear, Ease out, or Custom: click to add a
  point, drag to move, double-click to remove). Below those, **Pattern
  opacity** (10–80%, default 35%) sets how strongly the out-of-gamut stripes
  and cross-hatching show on the sliders. The line next to the button
  summarizes the settings and turns blue when they differ from the defaults.

<table>
<tr><th>1% shades</th><th>Advanced…</th></tr>
<tr valign="top"><td>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/shades-1-percent-dark.png">
  <img src="docs/images/shades-1-percent-light.png" width="225" alt="The picker with 1% shades: ten close shades centered on the selected one, with arrows in the margins on both sides">
</picture>

</td><td>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/advanced-dark.png">
  <img src="docs/images/advanced-light.png" width="264" alt="The Advanced popover: hue shift, chroma floor, a custom chroma curve with draggable points, and pattern opacity">
</picture>

</td></tr>
</table>

### What the picker hands to the app

Colors inside sRGB are passed as sRGB, so hex values round-trip exactly.
Colors outside sRGB are passed as Display P3, gamut-mapped into P3 if needed
(CSS Color 4 chroma reduction, the same method Oklchroma uses). The app's own
document color handling takes it from there.

The color math is a port of Oklchroma's `color.ts` using culori's
coefficients. The unit tests check the shade ramps (including gamut-fitted
ones) and hex output against values produced by Oklchroma itself.

## Build and install

Requires macOS 14 or later and Xcode (or the Xcode command-line tools).

```bash
scripts/build.sh --install
```

This builds a universal `OKLCHPicker.colorPicker` and copies it into
`~/Library/ColorPickers`. Apps that already had their Colors window open need
to be quit and reopened to see it (or to pick up a new build).

To uninstall, delete `~/Library/ColorPickers/OKLCHPicker.colorPicker`.

The build is ad-hoc signed, which is enough on your own Mac. Giving it to
other people needs a Developer ID signature and notarization.

## Test app

<img src="Resources/Icons/OKLCHSwatch.iconset/icon_128x128@2x.png" width="128" align="left" alt="OKLCH Test Host's icon: a color swatch card labeled OKLCH">

**OKLCH Test Host** is a small single-window scratch app with some text to color, 
serving as a testbed for the color picker, with the Colors window already open. 
Use it to try the installed picker without disturbing your other apps. 
`scripts/test-host.sh` builds and opens it, replacing a copy that's already running.

<br clear="left">

## Development

| Command | What it does |
| :-- | :-- |
| `swift test` | Unit tests for the color math (`Sources/OKLCHCore`). |
| `scripts/build.sh [--install]` | Builds the picker bundle into `build/` (and installs it). |
| `scripts/snapshot.sh` | Renders the picker and Advanced views to PNGs in `build/snapshots/`, light and dark, without installing. |
| `scripts/readme-images.sh` | Regenerates the pictures in this README (`docs/images`). The Colors window ones need Screen Recording permission for the terminal. |
| `scripts/interaction-test.sh` | Drives the real controls offscreen: checks that every slider and its field follow each other, and the 10% / 1% shades. |
| `scripts/test-host.sh` | Opens "OKLCH Test Host", a scratch app with a text view and the Colors window, for trying the installed picker. |
| `scripts/panel-test.sh [dir] [--min] [--noalpha]` | Opens the Colors window and confirms the picker loads (check logs below). `--min` shrinks it to its minimum and prints the height the picker gets. |
| `scripts/icons.sh` | Renders extra icon artwork into `Resources/Icons` (not used by the picker): an OKLCH swatch-card icon as PNGs, `.iconset` and `.icns` (the test host's app icon), and the toolbar icon (hue ring, white center, checkmark) with its variants. |
| `scripts/reinstall-repro.sh [replace\|changed\|kill]` | Reproduces the macOS bug where the picker disappears once its helper process exits. See [docs/feedback-color-picker-helper.md](docs/feedback-color-picker-helper.md). |

macOS runs third-party color pickers in a sandboxed helper process
(`LegacyExternalColorPickerService`), not inside the app. Some consequences:

- **The picker's log:** Option-click **Advanced…** and press **Show log** to
  open it. It records loading, colors arriving from the app, shades picked,
  copies, setting changes and conversion errors, and it survives a crash of
  the helper. The file is
  `~/Library/Containers/com.apple.appkit.xpc.LegacyExternalColorPickerService.arm64/Data/Library/Logs/OKLCHPicker.log`
  (kept under 256 KB). More detail is in the unified log:
  `log show --last 5m --debug --predicate 'subsystem == "org.slawson.OKLCHPicker"'`
- Settings (Advanced and the shade fit) are stored in the helper's container,
  so they're shared by all apps:
  `~/Library/Containers/com.apple.appkit.xpc.LegacyExternalColorPickerService.arm64/Data/Library/Preferences/org.slawson.OKLCHPicker.plist`
- The helper usually isn't the active app, and windows don't show tooltips
  then, so the picker sets `allowsToolTipsWhenApplicationIsInactive`.
- An app scans `~/Library/ColorPickers` once, when its Colors window first
  opens. A newly installed picker appears in apps that haven't opened the
  Colors window yet; others need a relaunch. Replacing the bundle (a rebuild)
  is safe while the Colors window is open, but if the helper process exits
  for any reason, the Colors window drops the picker until the app is
  relaunched (filed as feedback; see docs/).
- The Colors window undercounts its own chrome when it turns the picker's
  `minContentSize` into a window minimum, so the picker asks for 33pt extra
  (measured with `scripts/panel-test.sh --min`). At the window's minimum size
  the controls fit exactly.
- The divider between the picker and the saved-color swatches at the bottom
  of the Colors window can be dragged up past the picker's minimum, which
  cuts off the top of the picker. Drag it back down if that happens.

### Layout

```
Sources/OKLCHCore/     color math: conversions, gamut mapping, ramp, parsing
Sources/OKLCHPicker/   AppKit picker: NSColorPicker class, views, Advanced popover
Resources/Info.plist   bundle info (principal class OKLCHColorPicker)
Tests/                 unit tests (swift test)
Tools/                 snapshot renderer, interaction test and test host apps
scripts/               build, install, and test scripts
affinity/              Affinity script: src/ is the source, dist/ is what Affinity runs
docs/                  README images, and draft bug reports for Apple
.github/workflows/     CI: builds everything and runs the tests on each push
```

## Affinity

### The OKLCH script (recommended)

`affinity/` holds an Affinity 3 script (Affinity 3.2 or later) with the same
color math, ported to JavaScript. Run it from Affinity's **Scripts** panel
with one or more objects selected:

- **Color:** paste or type `oklch()` or hex values (with alpha, too), or set
  Lightness, Chroma, Hue and Opacity with Affinity's pop-up sliders. The color
  well and the hex value show the result, and the gamut line says whether it
  fits sRGB and P3. Picking a color in the well with Affinity's own picker
  converts it to OKLCH.
- **Apply to:** fill, stroke or both. Changes preview live on the selection;
  OK applies them as one undo step, Cancel leaves everything as it was.
- **Shades:** use one of the ten Oklchroma shades instead of the color, or
  spread the shades across the selected objects, left to right (ten objects
  get all ten; fewer get evenly spaced shades 10–90, since 100 is pure
  white). Fit the shades into sRGB or P3, as in Oklchroma.
- **Advanced settings:** hue shift, chroma floor, and the Linear / Ease out
  chroma curve (Affinity's dialogs can't draw, so there's no custom curve).

The color is written in the document's own terms: exact RGB for sRGB and
Display P3 documents (gamut-mapped as in Oklchroma), through Affinity's color
management for other RGB profiles, and as a Lab color in CMYK, Lab and
grayscale documents. The script starts from the selection's current color;
Affinity has no way for scripts to remember settings between runs.

Build and test:

| Command | What it does |
| :-- | :-- |
| `scripts/build-affinity.sh` | Combines `affinity/src` into `affinity/dist/OKLCH.js`, the single file Affinity runs. |
| `node --test affinity/test` | Tests the JavaScript color math (Oklchroma reference values, and culori if `../oklchroma` is checked out). |
| `scripts/affinity-mcp.py` | Client for Affinity's built-in MCP server: run scripts, render pages, read the SDK docs. See below. |

Affinity's MCP server (Settings > Model Context Protocol > Enable Affinity MCP,
then restart Affinity) listens on `http://localhost:6767/sse`. With it on:

```bash
python3 scripts/affinity-mcp.py run "$(scripts/build-affinity.sh --test affinity/test/apply.affinity.js)"
```

runs the headless test (scratch sRGB, Display P3, Adobe RGB and CMYK documents;
close them with `affinity/test/cleanup.affinity.js`), and

```bash
python3 scripts/affinity-mcp.py run affinity/dist/OKLCH.js
```

opens the dialog. The client refuses the server's tools that send data to
Canva (`add_sdk_hint`, `report_sdk_issue`, `search_sdk_hints`). Calls time out
after about a minute, so a dialog left open longer than that ends with
`ABORTED`; run from the Scripts panel, it has no limit.

### OKLCH Panel (prototype)

Affinity's scripts can only show modal dialogs, and those can't draw, so the
full picker can't live inside Affinity. OKLCH Panel puts it next to Affinity
instead: a small floating window with the same picker as the native one
(sliders, shades, gamut markings, Advanced settings), plus **Apply to**
(Fill / Stroke / Both) and **Opacity**.

```bash
scripts/build-panel.sh --open
```

builds `build/OKLCH Panel.app` and opens it. It needs Affinity's MCP server
turned on (see below). At launch, and from its **Connect** button, the panel
starts the OKLCH Live helper script in Affinity through that server; the
status line shows the selection it's working on.

- Edits preview live on the selection; when a drag, a typed value or a click
  ends, the panel commits it, so each gesture is one undo step.
- Selecting objects in Affinity loads their fill color into the panel.
- Colors are written exactly as the script writes them (exact RGB in sRGB and
  P3 documents, color-managed otherwise).
- Quitting the panel stops the helper; so does the panel being unreachable
  for 5 seconds.

How it works: the panel serves a tiny JSON API on `127.0.0.1:6768`, and the
helper (`affinity/src/live.js`, built into `affinity/dist/OKLCHLive.js`)
polls it every 40 ms, since Affinity's scripts can make HTTP requests but
can't receive them. Limitations: it's a separate window rather than a panel
docked in Affinity; it follows the first object's fill, not strokes; and it
depends on Affinity's MCP server being on.

### Window → Apple Color Picker…

Affinity can also open the macOS Colors window, and the native OKLCH picker
appears there and applies to the selection. But Affinity converts colors
from that window into Generic RGB (gamma 1.8) and uses the numbers as
document values without color management, so every color picked there
lands darker than chosen and saturated ones shift too (`oklch(60% 0 0)`
became `oklch(53.4% 0 0)`). That's Affinity's bug, not the picker's: it
affects all of the Colors window's pickers. Use the script for accurate
colors.
