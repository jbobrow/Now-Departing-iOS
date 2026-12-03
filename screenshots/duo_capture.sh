#!/bin/bash
# Saves what the booted iPhone Duo simulator shows on one of its two screens.
# Device Hub's screenshot button can't choose between the two displays, so this
# asks simctl for one by its ID.
#
#   ./duo_capture.sh inner dashboard-portrait
#   ./duo_capture.sh outer nearby
#
# Captures land in captures/duo-2.0/<screen>-<name>.png at the screen's own size:
# inner 2007 x 2853 (or 2853 x 2007 sideways), outer 1398 x 2034. Those are the
# App Store's iPhone Duo screenshot sizes, so nothing needs scaling.
#
# The display IDs below are the "iPhone Duo" simulator's, as Device Hub reported
# them. For another simulator, pass its IDs in INNER_DISPLAY / OUTER_DISPLAY.
set -euo pipefail

INNER_DISPLAY="${INNER_DISPLAY:-86ACFD72-7BEB-4F89-9CC2-CE0DF19D3762}"
OUTER_DISPLAY="${OUTER_DISPLAY:-0260353B-FAFA-418E-855E-FADE8B97FD60}"

screen="${1:?Say which screen: inner or outer}"
name="${2:?Give the capture a name, such as dashboard-portrait}"
case "$screen" in
  inner) display="$INNER_DISPLAY" ;;
  outer) display="$OUTER_DISPLAY" ;;
  *) echo "The screen is inner or outer, not $screen" >&2; exit 1 ;;
esac

out="$(cd "$(dirname "$0")" && pwd)/captures/duo-2.0/$screen-$name.png"
mkdir -p "$(dirname "$out")"
xcrun simctl io booted screenshot --type=png --display="$display" "$out"
echo "$out"
