#!/bin/bash
# Refreshes the orbits that the app brings along. Run it once before a release.
#
# CelesTrak blocks whoever asks too often: at most one download per group and two
# hours, and silence after any answer that is not a 200. The script keeps to that
# when it is started again after an interruption.
# https://celestrak.org/usage-policy.php
set -euo pipefail
cd "$(dirname "$0")/../Graviton/SolarSystem"
cache=${TMPDIR:-/tmp}/by-pass-satellites
mkdir -p "$cache"

is_recent() { [ -n "$(find "$1" -mmin -120 2>/dev/null)" ]; }

if is_recent "$cache/refused"; then
  echo "CelesTrak refused less than two hours ago, try again later." >&2
  exit 1
fi
for entry in iss:CATNR=25544 gps:GROUP=gps-ops geostationary:GROUP=geo starlink:GROUP=starlink; do
  name=${entry%%:*}
  if ! is_recent "$cache/$name.csv"; then
    status=0
    curl --fail --silent --show-error --max-time 90 --compressed \
      "https://celestrak.org/NORAD/elements/gp.php?${entry#*:}&FORMAT=CSV" -o "$cache/$name.part" || status=$?
    if [ "$status" -eq 22 ]; then touch "$cache/refused"; fi
    if [ "$status" -ne 0 ]; then exit "$status"; fi
    mv "$cache/$name.part" "$cache/$name.csv"
    sleep 2
  fi
  python3 -I - "$cache/$name.csv" "satellites-$name.csv" <<'PYTHON'
import csv, sys
# the app needs no more than this
columns = ["OBJECT_NAME", "EPOCH", "MEAN_MOTION", "ECCENTRICITY", "INCLINATION", "RA_OF_ASC_NODE",
           "ARG_OF_PERICENTER", "MEAN_ANOMALY", "MEAN_MOTION_DOT"]
with open(sys.argv[1], newline="") as source:
    rows = list(csv.DictReader(source))
if not rows or any(row.get(column) is None for row in rows for column in columns):
    sys.exit(f"{sys.argv[2]}: unexpected answer")
with open(sys.argv[2], "w", newline="") as target:
    writer = csv.DictWriter(target, columns, extrasaction="ignore", lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
print(f"{sys.argv[2]}: {len(rows)}")
PYTHON
done
