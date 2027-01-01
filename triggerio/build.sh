#!/bin/bash
# Builds the Trigger I/O driver. Needs Apple's command line tools: xcode-select --install
#   triggerio/build.sh              build/triggerio, for this Mac
#   triggerio/build.sh --install    also starts it now and at every login
#   triggerio/build.sh --uninstall  stops and removes it
set -euo pipefail
cd "$(dirname "$0")/.."
LABEL=com.umilan.triggerio
DIR="$HOME/Library/Application Support/TriggerIO"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/TriggerIO.log"

stop() {
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || return 0
  for _ in 1 2 3 4 5 6 7 8 9 10; do     # bootout can return before it has finished
    launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || return 0
    sleep 0.5
  done
}

case "${1:-}" in
  ""|--install) ;;
  --uninstall) stop; rm -f "$PLIST" "$DIR/triggerio" "$LOG"; rmdir "$DIR" 2>/dev/null || true; echo "Removed"; exit ;;
  *) echo "Unknown option: $1"; exit 2 ;;
esac

mkdir -p build
clang -O2 -Wall -Wextra -mmacosx-version-min=14.0 triggerio/triggerio.c -o build/triggerio \
  -framework CoreFoundation -framework CoreMIDI -framework IOKit
build/triggerio --selftest
echo "Built build/triggerio"
[ "${1:-}" = --install ] || exit 0

stop
mkdir -p "$DIR" "$(dirname "$PLIST")" "$(dirname "$LOG")"
install -m 755 build/triggerio "$DIR/triggerio"
rm -f "$PLIST"
plutil -create xml1 "$PLIST"
plutil -insert Label -string "$LABEL" "$PLIST"
plutil -insert ProgramArguments -json '[]' "$PLIST"
plutil -insert ProgramArguments.0 -string "$DIR/triggerio" "$PLIST"
plutil -insert RunAtLoad -bool true "$PLIST"
plutil -insert KeepAlive -bool true "$PLIST"
plutil -insert ProcessType -string Interactive "$PLIST"
plutil -insert StandardOutPath -string "$LOG" "$PLIST"
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Installed. Log: $LOG"
