#!/usr/bin/env bash
set -euo pipefail

# Battery drain measurement harness for Pontual shared trips.
# Captures `dumpsys batterystats --charged` after a timed window and parses it.
# No secrets, no network. Requires adb and deno on PATH.
#
# This script collects a measurement; it does not claim battery numbers without
# a real device run. See README.md for the full field-test protocol and caveats.

usage() {
  cat <<'USAGE'
Usage: tools/battery/measure.sh [options]

Options:
  --duration SECONDS   Measurement window in seconds (required)
  --package NAME       Android package (default: com.spotnik.pontual)
  --output PATH        Where to save the raw dump (default: /tmp/pontual-batterystats-<ts>.txt)
  --serial SERIAL      adb device serial (passes -s to adb)
  --json               Pass --json to the parser
  -h, --help           Show this help

Manual steps (run before this script for a clean measurement):
  1. Charge the device to 100% and unplug it (or start from a known level).
  2. Close unrelated apps; disable background sync you do not want measured.
  3. Set screen state, brightness, GPS, and mobile data as documented in README.md.
  4. Start the Pontual trip you want to measure.
  5. Run this script with the intended duration. Keep conditions stable.
  6. After capture, stop the trip and record device/signal/brightness notes.

Caveats:
  - Battery stats are device- and condition-specific; do not generalize from one run.
  - Signal strength, GPS quality, screen state, brightness, and temperature affect drain.
  - Batterystats estimates are approximations; repeat runs and compare medians.
  - This harness measures; it does not certify a battery target.
USAGE
}

DURATION=""
PACKAGE="com.spotnik.pontual"
OUTPUT=""
SERIAL=""
JSON_FLAG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --duration)
      DURATION="${2:-}"
      shift 2
      ;;
    --duration=*)
      DURATION="${1#*=}"
      shift
      ;;
    --package)
      PACKAGE="${2:-}"
      shift 2
      ;;
    --package=*)
      PACKAGE="${1#*=}"
      shift
      ;;
    --output)
      OUTPUT="${2:-}"
      shift 2
      ;;
    --output=*)
      OUTPUT="${1#*=}"
      shift
      ;;
    --serial)
      SERIAL="${2:-}"
      shift 2
      ;;
    --serial=*)
      SERIAL="${1#*=}"
      shift
      ;;
    --json)
      JSON_FLAG="--json"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$DURATION" ]]; then
  echo "error: --duration SECONDS is required" >&2
  usage >&2
  exit 2
fi

if ! [[ "$DURATION" =~ ^[0-9]+$ ]] || [[ "$DURATION" -le 0 ]]; then
  echo "error: --duration must be a positive integer (seconds)" >&2
  exit 2
fi

if [[ -z "$OUTPUT" ]]; then
  OUTPUT="/tmp/pontual-batterystats-$(date +%Y%m%d-%H%M%S).txt"
fi

ADB=(adb)
if [[ -n "$SERIAL" ]]; then
  ADB+=( -s "$SERIAL" )
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

usage
echo
echo "== Measurement =="
echo "package:  $PACKAGE"
echo "duration: ${DURATION}s"
echo "output:   $OUTPUT"
echo

echo "Resetting batterystats..."
"${ADB[@]}" shell dumpsys batterystats --reset

echo "Waiting ${DURATION}s for measurement window..."
sleep "$DURATION"

echo "Capturing batterystats..."
"${ADB[@]}" shell dumpsys batterystats --charged > "$OUTPUT"

if [[ ! -s "$OUTPUT" ]]; then
  echo "error: captured file is empty: $OUTPUT" >&2
  exit 1
fi

echo "Parsing capture..."
(
  cd "$TOOLS_DIR"
  deno run --allow-read battery/measure.ts --file "$OUTPUT" --package "$PACKAGE" ${JSON_FLAG}
)
