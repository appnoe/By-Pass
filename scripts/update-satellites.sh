#!/bin/bash
# Refreshes the orbits that the app brings along. Run it once before a release.
#
# CelesTrak blocks whoever asks too often: at most one download per group and two
# hours, and silence after any answer that is not a 200. The script keeps to that
# when it is started again after an interruption.
# https://celestrak.org/usage-policy.php
#
# The path of the James Webb Space Telescope comes from NASA/JPL Horizons.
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

# from the arrival at L2 until the end of what is planned
webb=$cache/webb.txt
horizons() {
  curl --fail --silent --show-error --max-time 90 --retry 3 --retry-all-errors --retry-delay 5 \
    --get https://ssd.jpl.nasa.gov/api/horizons.api --data-urlencode "format=text" --data-urlencode "COMMAND='-170'" "$@"
}
horizons --data-urlencode "OBJ_DATA='YES'" --data-urlencode "MAKE_EPHEM='NO'" -o "$webb"
last=$(sed -nE 's/^ *5Y_SCHEDULE.* ([0-9]{4}-[A-Z][a-z]{2}-[0-9]{2}) .*/\1/p' "$webb" | tail -1)
[ -n "$last" ] || { echo "Horizons does not tell how long the path of James Webb is known." >&2; exit 1; }
horizons --data-urlencode "OBJ_DATA='NO'" --data-urlencode "EPHEM_TYPE='VECTORS'" --data-urlencode "CENTER='500@399'" \
  --data-urlencode "START_TIME='2022-01-25'" --data-urlencode "STOP_TIME='$last'" --data-urlencode "STEP_SIZE='4d'" \
  --data-urlencode "VEC_TABLE='1'" --data-urlencode "CSV_FORMAT='YES'" -o "$webb"
python3 -I - "$webb" webb.csv <<'PYTHON'
import sys
with open(sys.argv[1]) as source:
    text = source.read()
if "$$SOE" not in text or "Reference frame : Ecliptic of J2000.0" not in text or "Output units    : KM-S" not in text or "$$EOE" not in text:
    sys.exit(f"{sys.argv[2]}: unexpected answer")
rows = [line.split(",") for line in text.split("$$SOE")[1].split("$$EOE")[0].strip().splitlines()]
# days since J2000 and kilometres from the Earth in the ecliptic of J2000
lines = [f"{float(row[0]) - 2451545:.1f},{float(row[2]):.0f},{float(row[3]):.0f},{float(row[4]):.0f}" for row in rows]
if len(lines) < 500:
    sys.exit(f"{sys.argv[2]}: only {len(lines)} places")
with open(sys.argv[2], "w") as target:
    target.write("\n".join(["DAYS,X,Y,Z"] + lines) + "\n")
print(f"{sys.argv[2]}: {len(rows)}")
PYTHON
