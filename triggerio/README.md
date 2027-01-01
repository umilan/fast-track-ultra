# Alesis Trigger I/O on modern macOS

A small background program that reads the Trigger I/O (USB `13b2:0021`) and offers it to music apps
as a MIDI input called **Trigger IO**. Separate from UltraMix. No kernel extension or admin rights.

**Status:** compiles and passes its decoder test. Not yet tested with a real Trigger I/O.

Run these from the repository folder. Test first, with the Trigger I/O connected, and hit some pads:

```sh
triggerio/build.sh
build/triggerio --probe
```

If hits are printed, stop it with Control-C and install it, so it starts at every login:

```sh
triggerio/build.sh --install
```

To remove it: `triggerio/build.sh --uninstall`

It only receives from the Trigger I/O. Sending to it, such as SysEx settings, is not supported.
