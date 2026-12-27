#!/bin/zsh
# Measures what MacFan costs: processor time and memory, first with only the
# menu-bar item, then with the popover open in each of the four styles, then
# with the dashboard open.
#
#   zsh Scripts/measure-footprint.sh [path/to/MacFan.app] [seconds]
#
# Quit MacFan first. The open windows use sample readings, so those passes
# measure the drawing alone. MAX_REST, MAX_OPEN and MAX_DASHBOARD turn the
# report into a check: the script fails when an average share of one core goes
# above them, in percent.
set -euo pipefail

app=${1:-/Applications/MacFan.app}
seconds=${2:-20}
binary="$app/Contents/MacOS/MacFan"
[[ -x "$binary" ]] || { print -u2 "MacFan was not found at $app"; exit 1; }
if pgrep -x MacFan >/dev/null; then print -u2 "Quit MacFan first, then run this again."; exit 1; fi

pid=0
trap '(( pid )) && kill $pid 2>/dev/null || true' EXIT

# ps prints [[days-]hours:]minutes:seconds.hundredths
processor_seconds() {
  ps -o cputime= -p $1 | awk -F'[:-]' '{ total = 0; for (i = 1; i <= NF; i++) total = total * (i == 2 && NF == 4 ? 24 : 60) + $i; print total }'
}

measure() {
  local label=$1 limit=$2 style=$3; shift 3
  # Without the argument, a first launch opens the popover.
  # A measurement must not arm a saved fan override.
  env "$@" "$binary" -macfan.introduced YES -macfan.keepCoolAtLaunch NO -macfan.style "$style" >/dev/null 2>&1 &
  pid=$!
  sleep 10 # launch, first sample and first history read
  local before after stats memory peak
  before=$(processor_seconds $pid)
  sleep $seconds
  after=$(processor_seconds $pid)
  # Graphics buffers can already be reclaimable at the end of the run.
  # Each surface gets a fresh process, so its lifetime peak includes launch.
  stats=$(footprint -p "$pid" 2>/dev/null)
  memory=$(print -r -- "$stats" | awk '/Footprint:/ {print $5, $6; exit}')
  peak=$(print -r -- "$stats" | awk '/phys_footprint_peak:/ {print $2, $3; exit}')
  local share=$(awk -v a="$after" -v b="$before" -v s="$seconds" 'BEGIN { printf "%.2f", (a - b) / s * 100 }')
  print "$label: ${share}% of one core, ${memory:-unknown} at end, ${peak:-unknown} peak"
  kill $pid; wait $pid 2>/dev/null || true
  pid=0
  if [[ -n "$limit" ]] && awk -v v="$share" -v l="$limit" 'BEGIN { exit !(v > l) }'; then
    print -u2 "Above the limit of ${limit}%."
    return 1
  fi
}

measure "Menu bar only" "${MAX_REST:-}" horizon
for style in horizon paper pocket lines; do
  measure "Popover open, $style" "${MAX_OPEN:-}" $style \
    MACFAN_UI_TEST_MODE=1 MACFAN_UI_TEST_POPOVER=1 MACFAN_UI_TEST_MOTION=1 MACFAN_UI_TEST_SCENARIO=build
done
measure "Dashboard open" "${MAX_DASHBOARD:-}" horizon \
  MACFAN_UI_TEST_MODE=1 MACFAN_UI_TEST_MOTION=1 MACFAN_UI_TEST_SCENARIO=build
