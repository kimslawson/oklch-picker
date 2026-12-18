# Feedback Assistant reports (drafts)

Two separate reports, since Feedback Assistant wants one issue per report:

1. [Picker removed for good when its helper exits](#report-1-picker-removed-when-its-helper-exits)
2. [Colors window lets a third-party picker be squeezed below its minimum size](#report-2-picker-squeezed-below-its-minimum-size)

---

# Report 1: Picker removed when its helper exits

**Area:** AppKit (Developer Technologies & SDKs → AppKit)
**Type:** Incorrect/Unexpected Behavior

## Title

NSColorPanel permanently removes a third-party color picker when its LegacyExternalColorPickerService helper exits, and never restores it until the app is relaunched

## Description

Third-party color pickers (`.colorPicker` bundles in `~/Library/ColorPickers`) now run out of process in `LegacyExternalColorPickerService`. If that helper process exits for any reason (the picker crashes, the helper is killed, a debugger session ends), NSColorPanel logs

```
[com.apple.AppKit:ColorPanel] Remote color picker at <private> was invalidated and removed
```

and removes the picker from the Colors window. It does not relaunch the helper or re-add the picker, even when the Colors window is closed and reopened or the picker's mode is requested again via `NSColorPanel.mode`. The picker only comes back after the host app is quit and relaunched.

So one crash in a third-party picker silently removes it from that app for the rest of the session, and the user sees no explanation. It also makes picker development painful: any crash while testing means relaunching every app whose Colors window was open.

## Steps to reproduce

1. Install any third-party color picker in `~/Library/ColorPickers` (a sample is attached).
2. Open an app that uses the shared Colors window (TextEdit: Format → Font → Show Colors) and select the third-party picker in the toolbar.
3. Make the picker's helper exit, for example:
   `pkill -f LegacyExternalColorPickerService-arm64` (or let the picker crash).
4. Close the Colors window and reopen it. Try selecting the picker again.

The attached `reinstall-repro` tool does steps 2–4 automatically and prints the Colors window's state at each step.

## Expected results

NSColorPanel relaunches the helper (as with other XPC services after an interruption) and the picker is still available, ideally without the user noticing. At minimum, closing and reopening the Colors window should bring it back.

## Actual results

The picker's toolbar item disappears, the panel falls back to another mode, and the picker cannot be reached again until the app is relaunched. Output from the attached repro tool:

```
[1. panel open on third-party picker] toolbar items: 6, mode: 4248, helper pids: [83626]
   killed helper pid 83626
[2. after the helper died] toolbar items: 5, mode: 7
[3. after closing and reopening the Colors window] toolbar items: 5, mode: 7
   mode request 4248 -> panel now in mode 7
```

Replacing the picker bundle on disk while the panel is open does **not** trigger this (tested with an identical copy and with a rebuilt, re-signed bundle); only the helper exiting does.

## Configuration

- macOS Sequoia 15.7.7 (24G720), Apple silicon
- Built with Xcode 26.2 (macOS 26.2 SDK)
- Reproduces in TextEdit and in a minimal AppKit test app

## Attachments

- `OKLCHPicker.colorPicker` (sample third-party picker): `build/OKLCHPicker.colorPicker`
- Repro tool source: `Tools/ReinstallRepro/main.swift`, run with `scripts/reinstall-repro.sh kill`
- Log from the run above: `build/repro/helper-kill.log`
- A sysdiagnose taken right after reproducing (Feedback Assistant offers to collect one)

## Note (optional, separate request)

Pickers installed while an app is running only appear after that app is relaunched, because the Colors window scans `~/Library/ColorPickers` once. Rescanning when the Colors window is reopened (or watching the folder) would make installing a picker immediate.

---

# Report 2: Picker squeezed below its minimum size

**Area:** AppKit (Developer Technologies & SDKs → AppKit)
**Type:** Incorrect/Unexpected Behavior

## Title

NSColorPanel lets a third-party color picker be squeezed below its minContentSize, cutting off the picker and sending mouse and tooltip positions to the wrong controls

## Description

A third-party color picker reports how much room it needs through `-[NSColorPicker minContentSize]`. The Colors window doesn't reliably give it that room, in two ways.

**1. The divider ignores the picker's minimum.** The divider between the picker area and the saved-color swatches at the bottom of the Colors window can be dragged upward past the picker's `minContentSize`. The picker's view, which runs out of process in `LegacyExternalColorPickerService`, stays at its minimum height. But the Colors window shows only the bottom part of it, so the top of the picker is cut off.

Worse, pointer positions no longer match what's on screen. In my picker, hovering over the row of shade swatches near the bottom showed the tooltip of the Lightness field, a row much higher up that was cut off and not visible. Clicks are presumably misdirected the same way. The picker gets no signal that this has happened, so it can't adapt.

**2. The window's minimum size undercounts the space around the picker.** When the window is resized to its smallest, the picker area comes out shorter than the `minContentSize` the picker reported:

| Opacity slider | Picker reports | Picker area at window minimum | Short by |
| :-- | --: | --: | --: |
| shown | 231 pt | 198 pt | 33 pt |
| hidden | 231 pt | 205 pt | 26 pt |

(`NSColorPanel.contentMinSize` was 299 pt and 254 pt respectively.) A picker has to pad its `minContentSize` by a measured, version-specific amount to avoid being clipped at the window's minimum size.

## Steps to reproduce

1. Install a third-party color picker in `~/Library/ColorPickers` (a sample is attached) and open its page in the Colors window (TextEdit: Format → Font → Show Colors).
2. Drag the divider just above the saved-color swatches upward as far as it goes.
3. Hover over a control near the bottom of the picker until its tooltip appears, or click it.

For part 2, run `scripts/panel-test.sh build/snapshots --min` and `--min --noalpha` from the attached project. The tool sets the Colors window to its `contentMinSize` and prints the size the picker actually gets. The attached picker already pads its `minContentSize` by 33 pt to work around this; set `panelUndercount` to 0 in `Sources/OKLCHPicker/OKLCHColorPicker.swift` and run `scripts/build.sh --install` to see the raw numbers above.

## Expected results

- The divider stops where the picker area reaches the picker's `minContentSize`.
- At the window's minimum size, the picker area equals the picker's `minContentSize`.
- If a picker is ever shown smaller than its view, pointer positions still map to the controls under the pointer.

## Actual results

- The divider can be dragged past the picker's minimum. The top of the picker is cut off, and hovering shows tooltips for controls that are not under the pointer.
- At the window's minimum size, the picker gets 33 pt less than it asked for (26 pt with the Opacity slider hidden).

## Configuration

- macOS Sequoia 15.7.7 (24G720), Apple silicon
- Built with Xcode 26.2 (macOS 26.2 SDK)
- Seen in a minimal AppKit test app (the divider issue) and measured with a second one (the minimum size)
- I have not checked whether Apple's built-in pickers are affected by the divider issue; they don't run out of process.

## Attachments

- `OKLCHPicker.colorPicker` (sample third-party picker): `build/OKLCHPicker.colorPicker`
- Measurement tool: `Tools/PanelHost/main.swift`, run with `scripts/panel-test.sh build/snapshots --min [--noalpha]`
- Screenshots: (1) the Colors window with the divider dragged up and the picker's top cut off, (2) the wrong tooltip showing while hovering the bottom row
