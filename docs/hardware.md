# Hardware and driver

Tested setup: plain Fast Track Ultra (USB `0763:2080`, not the 8R), Apple Silicon MacBook Pro,
macOS 27, open-ftu. Sound works.

## Install the driver

1. Connect the interface by USB and its 5 V power supply. Turn volumes down.
2. Download the newest version from [open-ftu releases](https://github.com/altucor/open-ftu/releases).
3. Run **Install open-ftu.pkg**. It is not notarized by Apple, so macOS may block it. Then use
   System Settings > Privacy & Security > Open Anyway.
4. Pick **Fast Track Ultra 8R** as the output. The driver uses that name for both models.

## Good to know

- On USB power alone, only analog inputs and outputs 1/2 and S/PDIF work. The power plug does not
  lock and can work loose.
- On this model, inputs 7/8 are S/PDIF only. They need the clock set to S/PDIF.
- Effects run inside the interface. There is one effect at a time, shared by all channels, and it
  can be heard only on outputs 1 to 4. It is not recorded.
- Feedback only affects Delay and Echo, according to Sound On Sound's 2008 review.
- MIDI works through macOS itself. The interface can stop passing MIDI after large bursts, over
  64 bytes in one transfer, until it is power cycled. Reported by vjustov's project.
- An iPhone cannot use the interface for sound. An M-series iPad would need a new driver.

## Alesis Trigger I/O

Use its 5-pin MIDI OUT into the Fast Track Ultra's MIDI IN. Its USB port does not work on macOS 27.

- It is a standard USB MIDI device (`13b2:0021`), but declares a packet size of 4 bytes for its bulk
  endpoints (`07 05 81 02 04 00 00`). USB allows only 8, 16, 32 or 64 at this speed.
- macOS appears to reject those endpoints, so no normal program can read them. A test driver found the
  device but got no usable endpoint (`0xe00002f0`). It is in the history of this branch, commit `40dbf10`.
- A codeless kext can correct a USB description, but needs System Integrity Protection off. A DriverKit
  version needs a paid Apple developer account and Apple's permission. See
  [dm2usbmididriver](https://github.com/omakayd/dm2usbmididriver), which fixes a similar fault.

## Sources

- open-ftu, commit `864e426adfe5eb7c1f7ed2c3fdc0cd6bbdb90f23`
- [vjustov's driver](https://github.com/vjustov/m-audio-fast-track-ultra-macos-driver), protocol and MIDI notes
- [Sound On Sound review](https://www.soundonsound.com/reviews/m-audio-fast-track-ultra)
