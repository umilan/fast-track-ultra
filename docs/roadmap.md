# From mockup to app

FTU Mixer in open-ftu is a SwiftUI app of about 1,700 lines, separate from the driver. Nearly all
of its interface is in `mixer/macos/FTUMixer/Views.swift`. The model and the driver link can stay
as they are, so the working driver is not touched.

1. Start from open-ftu's mixer source and build it unchanged on the Mac.
2. Rebuild the views to match `mockup/index.html`.
3. Hide the 8R-only parts, and show the real model name.
4. Add the new parts below.
5. Test with the interface connected.

## New compared with FTU Mixer

- Linked pair with one shared fader
- Colored meters setting
- Undo after a reset or loading a preset
- MIDI in activity. macOS lets several apps listen to the same input. MIDI sent out by other apps
  can't easily be shown.

## Open questions

- MIDI list: show note numbers and the channel on every row, and use drum names only on channel 10.
- Grey out Feedback for the reverbs.
- Should MUTE IN and MUTE DAW remember channels that were already muted?
- Should "Reset to defaults" be called "Reset mix"? It does not change the settings.
