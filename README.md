# UltraMix

Full app name: **UltraMix (M-Audio Fast Track Ultra Mix)**, so Spotlight finds it by any of those words.

A mixer app for the M-Audio Fast Track Ultra on modern Macs. It works with
[open-ftu](https://github.com/altucor/open-ftu), a free driver by altucor, and can be used in place
of its FTU Mixer app.

**Status:** version 0.4.0. Builds and passes its self-test on macOS 15 and 26. Not yet tested with the
interface connected.

## Build and run

Needs macOS 14 or newer, Apple's command line tools (`xcode-select --install`) and the open-ftu
driver (see `docs/hardware.md`).

```sh
git clone https://github.com/umilan/fast-track-ultra.git
cd fast-track-ultra
./build.sh --install
open "/Applications/UltraMix (M-Audio Fast Track Ultra Mix).app"
```

Quit open-ftu's own FTU Mixer first. Both apps control the same hardware mixer, and each restores
its own saved mix.

GitHub also builds the app on every change: open the newest run under Actions and download
**UltraMix**. It is not notarized by Apple, so macOS asks before opening a downloaded copy.

## How it works

```
ui/index.html      the interface: HTML, CSS and JavaScript in one file
     |  messages
app/Sources        Swift app: window, menus, mixer model, presets, MIDI in
     |  Core Audio properties
open-ftu driver    talks to the interface over USB
```

The app sends the page nothing but its state, and the page sends nothing before it has that state,
so opening the app never changes your mix.

**Change the look:** edit `ui/index.html`. Colours are variables at the top. Opened in a browser, the
same file is a demo with simulated sound, so you can design without the hardware. In the running
app, Safari > Develop shows the page's inspector.

| Path | Contents |
|---|---|
| `ui/` | The interface |
| `app/` | The Mac app. `app/core` and part of `app/Sources` come from open-ftu |
| `triggerio/` | Separate: experimental USB fix for the Alesis Trigger I/O |
| `docs/` | Design, hardware notes, roadmap, an earlier flat design |
| `tests/check_ui.py` | Browser checks for the interface |

## Tests

```sh
pip install playwright && playwright install chromium
python3 tests/check_ui.py
"build/UltraMix (M-Audio Fast Track Ultra Mix).app/Contents/MacOS/UltraMix" --selftest
```

The self-test checks the app without touching the interface or your settings.
Set `FTU_PRESET_DIR` to a temporary folder first, because it saves a preset.

## Licence

GPL-3.0, see `LICENSE`. `app/core` and `MixerModel.swift`, `DeviceLink.swift` and `Presets.swift` are
from open-ftu, commit `864e426`, also GPL-3.0. Changes are noted at the top of each file. Not
affiliated with M-Audio, inMusic or Avid. Their names only identify the hardware.
