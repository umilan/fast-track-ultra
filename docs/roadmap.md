# Roadmap

## Done in 0.1.0

- The design as a real Mac app, using open-ftu's mixer model and driver link
- Presets, shared with FTU Mixer and `ftu-ctl`
- MIDI in list, with drum names only on channel 10
- Undo after a reset or loading a preset
- One shared fader for linked channels

## Done in 0.4.0

- MIDI mapping for all mixer controls and presets

## To test with the interface

- Every fader, pan, mute, solo, link and output tab
- Effects, sample rate, clock and USB buffer
- Meters, with and without always-on
- Unplugging and reconnecting while sound plays
- MIDI through the interface's MIDI socket

- MIDI control with a real controller, also while a music app covers the window

## Ideas

- Grey out Feedback for the reverbs
- Let MUTE IN and MUTE DAW remember channels that were already muted
- Rename "Reset to defaults" to "Reset mix", because it leaves the settings alone
- MIDI sent out by other apps can't easily be shown on macOS
