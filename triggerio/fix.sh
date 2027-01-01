#!/bin/bash
# Installs or removes the Trigger I/O USB fix. Read README.md first.
#   triggerio/fix.sh install | uninstall
set -euo pipefail
cd "$(dirname "$0")"
KEXT=/Library/Extensions/TriggerIOFix.kext

case "${1:-}" in
  install)
    # Needs all of System Integrity Protection off, or only its kext signing part
    if ! csrutil status | grep -qE 'status: disabled|Kext Signing: disabled'; then
      echo "macOS won't load this fix yet: kext signing protection is on. See README.md. Nothing was changed."
      exit 1
    fi
    sudo rm -rf "$KEXT"
    sudo cp -R TriggerIOFix.kext "$KEXT"
    sudo chown -R root:wheel "$KEXT"
    sudo chmod -R 755 "$KEXT"
    sudo kmutil load -p "$KEXT"
    echo "Installed. Unplug the Trigger I/O, plug it in again, then open Audio MIDI Setup."
    ;;
  uninstall)
    sudo rm -rf "$KEXT"
    echo "Removed. Restart the Mac, and turn System Integrity Protection back on (see README.md)."
    ;;
  *) echo "Usage: triggerio/fix.sh install | uninstall"; exit 2 ;;
esac
