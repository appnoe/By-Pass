#!/bin/bash
# Refreshes the orbits that the app brings along. Run it once before a release.
#
# CelesTrak blocks whoever asks too often: at most one download per group and two
# hours, and stop after any answer that is not a 200.
# https://celestrak.org/usage-policy.php
set -euo pipefail
cd "$(dirname "$0")/../Graviton/SolarSystem"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT

for entry in iss:CATNR=25544 gps:GROUP=gps-ops geostationary:GROUP=geo starlink:GROUP=starlink; do
  name=${entry%%:*}
  curl --fail --silent --show-error --max-time 90 --compressed \
    "https://celestrak.org/NORAD/elements/gp.php?${entry#*:}&FORMAT=CSV" -o "$folder/$name.csv"
  python3 -I - "$folder/$name.csv" "satellites-$name.csv" <<'PYTHON'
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
  sleep 2
done
