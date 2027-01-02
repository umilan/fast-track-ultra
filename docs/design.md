# Design

## Layout

- Everything fits on one screen: inputs on top, sound from the Mac (DAW) below, Master and
  Effects on the right. The four panels form an even grid.
- Tabs at the top left pick the output pair. Channels and Master belong to the open tab.
- Top right: Preset, MIDI activity, FTU status, Settings.
- Settings holds clock, sample rate, USB buffer, always-on meters, theme, high contrast,
  colored meters, Mac volume on Out 1/2 and Reset to defaults.

## Channel, top to bottom

Name, FX amount in %, FX knob, volume fader and meter, pan, MUTE, SOLO.

- Channels are separated by a divider in the page colour.
- A link button sits between MUTE and SOLO of two neighbouring channels.
- Linked channels share one fader in the middle, with a meter under each knob. The divider
  disappears and the link icon takes the fader colour.
- The level and peak show in a tooltip beside the fader, on hover or while dragging.
- Hovering anywhere in a channel lights the whole channel softly.

## MIDI control

- The MIDI button opens the list of incoming messages and, below it, **Map controls**.
- In mapping mode every control that can be mapped gets a dashed outline. Click one, then move a knob
  or press a button on the controller. Mapped controls show their message, such as CC 7.
- Mappable: all knobs, faders and pans, MUTE, SOLO, links, everything in Master, the effect types, the
  output tabs, and presets. Preset opens a list: previous, next, or one certain preset.
- Knobs and faders take control changes or pitch bend. Buttons take notes, control changes or program changes.
- One message moves one control. Mappings act on the open output, like the mouse.
- Prevent jumps, on by default: a knob takes over once it reaches the value on screen.
- All MIDI inputs are heard, and the channel matters. Endless knobs that send relative steps don't
  work. Buttons must send on press, not alternate between on and off.

## Colours

| Colour | Meaning |
|---|---|
| Teal | Hardware inputs |
| Purple | Sound from the Mac |
| Blue | Master and the open tab |
| Pink | Effects |
| White | Pan and balance |
| Red / yellow | Mute / solo |


## Themes

- Theme is Auto, Dark, Light or Flat dark. High contrast is a separate switch that works with both.
- All colours are variables at the top of `ui/index.html`. A new theme only changes those.
- Flat dark runs edge to edge: black header, underlined tab, dividers in place of cards, soft
  shadows under knobs and handles. It starts with grey meters and remembers that choice separately.
- High contrast adds outlines to buttons, panels and channels, and brightens the dimmed parts.
- The app remembers the choice, and its title bar follows the page.

## Style

- Lines, knob rings and dot borders are 2 px. No glows.
- Slider handles are small dots in the knob grey with a coloured border.
- Meters are 4 px dots. Unlit dots and the dB numbers are strongly dimmed.
- With colored meters off, activity is grey. A clipped channel still shows red until its meter
  is clicked.
- All panel buttons are 24 px high with the same font.

## Behaviour kept from FTU Mixer

- The fader curve: 0 dB at the top, −70 dB at the bottom, finer control near the top.
- Linking pans the pair hard left and right, and moves level, mute and solo together.
- FX amounts and the effect settings are shared by all outputs.
- By default each DAW channel plays on the output with the same number, at 0 dB.
