# Alesis Trigger I/O over USB on modern macOS

The Trigger I/O (`13b2:0021`) is a standard USB MIDI device, but it declares a packet size of 4 bytes
for its bulk endpoints. USB allows 8, 16, 32 or 64 at its speed, and macOS appears to reject it for that.

`TriggerIOFix.kext` gives macOS the same USB description with the packet size set to 8, so macOS's own
MIDI driver should take over. It is a settings file with no program code. It uses the mechanism Apple has
for faulty devices, as does [dm2usbmididriver](https://github.com/omakayd/dm2usbmididriver).

**Status:** macOS 26.7 loads it. Not yet tested with a real Trigger I/O, or on macOS 27.

## The newer ddrum DDTi

ddrum's April 2025 firmware for the DDTi (units with a serial number from 2021 on) describes itself with
legal 64-byte bulk endpoints, as USB device `2e88:4607`. Its firmware is for another processor (HC32F460),
loaded over a serial port instead of SysEx. Don't try it on a Trigger I/O.

## The catch

macOS loads this only with the kext signing part of System Integrity Protection (SIP) off, and it has to
stay off while you use the fix. SIP stops malicious software from changing the system, so the Mac is less
protected. Some features, such as Apple Pay and iPhone apps, may stop working.

## Install

1. Shut down. Hold the power button until the startup options load, then choose Options.
2. In Utilities > Terminal, run `csrutil enable --without kext`. This turns off only the part that matters.
   If macOS refuses it, or step 3 fails, use `csrutil disable`, which turns off all of SIP. Restart.
3. From the repository folder, run `triggerio/fix.sh install`.
4. Unplug the Trigger I/O and plug it in again. Look for it in Audio MIDI Setup > Window > Show MIDI Studio.

## Remove

Run `triggerio/fix.sh uninstall`, then run `csrutil enable` in Recovery's Terminal and restart.

`make_plist.py` generates the kext's `Info.plist`.
