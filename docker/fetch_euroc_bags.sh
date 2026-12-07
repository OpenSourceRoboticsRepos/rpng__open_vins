#!/bin/bash
# Download EuRoC MAV rosbags into ${1:-data}/<SEQ>.bag from the ETH Research Collection (DOI 10.3929/ethz-b-000690084).
#   docker/fetch_euroc_bags.sh <data> [SEQ ...]   (default: V1_01_easy V1_02_medium V2_01_easy MH_01_easy MH_03_medium)
# The old robotics.ethz.ch/~asl-datasets server is gone; the collection only holds one 6-12 GB zip per environment.
# remote_zip.py reads the zip directory with HTTP range requests and streams just the stored .bag member out.
# Bag sizes: V1_01 2.1 GB, V1_02 1.25 GB, V2_01 1.66 GB, MH_01 2.7 GB, MH_03 2.0 GB.
set -e
OUT=${1:-data}; shift || true
SEQS=${*:-V1_01_easy V1_02_medium V2_01_easy MH_01_easy MH_03_medium}
API=https://www.research-collection.ethz.ch/server/api/core/bitstreams
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT"
for S in $SEQS; do
  case $S in
    MH_*) URL=$API/7b2419c1-62b5-4714-b7f8-485e5fe3e5fe/content; SIZE=12683729426; ENV=machine_hall;;
    V1_*) URL=$API/02ecda9a-298f-498b-970c-b7c44334d880/content; SIZE=6042263426;  ENV=vicon_room1;;
    V2_*) URL=$API/ea12bc01-3677-4b4c-853d-87c7870b8c44/content; SIZE=6013384949;  ENV=vicon_room2;;
    *) echo "unknown sequence $S"; exit 1;;
  esac
  [ -s "$OUT/$S.bag" ] && { echo "already present: $OUT/$S.bag"; continue; }
  python3 -I "$HERE/remote_zip.py" "$URL" $SIZE "$ENV/$S/$S.bag" "$OUT/$S.bag.part"
  mv "$OUT/$S.bag.part" "$OUT/$S.bag"; ls -la "$OUT/$S.bag"
done
