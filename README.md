# Fast Track Ultra mixer

A redesigned mixer app for the M-Audio Fast Track Ultra on modern Macs.

**Status:** the design is a clickable mockup. The Mac app has not been written yet.

## Try the mockup

Open `mockup/index.html` in a browser. It is one file and needs no install.
Sound levels and MIDI notes are simulated. It does not control the hardware.

- Drag knobs and faders up or down, and pan left or right. Hold Shift for fine steps.
- Double-click a control to reset it.
- The gear opens Settings. The MIDI button lists incoming notes.
- "Show as connected" at the bottom shows what happens when the interface is unplugged.

Colours are variables at the top of the CSS.

## What is here

| Path | Contents |
|---|---|
| `mockup/index.html` | The current design |
| `mockup/variants/flat.html` | An earlier flat version, kept for reference |
| `docs/design.md` | Design decisions, and how the controls behave |
| `docs/hardware.md` | Driver choice, setup and hardware limits |
| `docs/roadmap.md` | What it takes to turn this into the real app |
| `tests/check_mockup.py` | Browser checks for the mockup |

## Driver

The app will work with [open-ftu](https://github.com/altucor/open-ftu), a free Core Audio
driver by altucor. This repo does not contain the driver. See `docs/hardware.md`.

## Check the mockup

```sh
pip install playwright && playwright install chromium
python3 tests/check_mockup.py
```

## Licence

GPL-3.0, see `LICENSE`. The mockup reuses the level curve and theme colours of open-ftu's
FTU Mixer, which is GPL-3.0. Not affiliated with M-Audio, inMusic or Avid. Their names are used
only to identify the hardware.
