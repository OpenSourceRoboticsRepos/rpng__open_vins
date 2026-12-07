#!/bin/bash
# Headless OpenVINS demo: (1) built-in simulator + ov_eval, (2) EuRoC MAV bags (if mounted on /data) with the
# serial (bag-reading) ROS 1 node + ov_eval error_singlerun / error_comparison / timing_percentages.
# Env: SEQS (EuRoC sequences, default: all <SEQ>.bag in /data that have groundtruth in ov_data/euroc_mav),
#      MODES (default "stereo mono"), SKIP_SIM=1, SIM_DATASET (default tum_corridor1_512_16_okvis.txt), OUT (default /out)
source /opt/ros/noetic/setup.bash
source /catkin_ws/devel/setup.bash
export MPLBACKEND=Agg
OUT=${OUT:-/out}; mkdir -p "$OUT"
PORT=$(echo "$ROS_MASTER_URI" | sed 's/.*://')
OVD=$(rospack find ov_data)
FAIL=0; NOK=0
roscore -p "$PORT" > "$OUT/roscore.log" 2>&1 &
RC=$!; sleep 5
echo "[demo] host load: $(cat /proc/loadavg)  nproc=$(nproc)"

# ---------------- (1) simulator ----------------
if [ "${SKIP_SIM:-0}" != "1" ]; then
  SIMD=${SIM_DATASET:-tum_corridor1_512_16_okvis.txt}
  mkdir -p "$OUT/sim"
  echo "[demo] === simulation: $SIMD (cams=${SIM_CAMS:-1}, 400 Hz IMU, 10 Hz cams, seed 5, perturbed calibration + online calibration) ==="
  t0=$(date +%s.%N)
  roslaunch -p "$PORT" ov_msckf simulation.launch verbosity:=WARNING dataset:="$SIMD" max_cameras:=${SIM_CAMS:-1} \
     path_est:="$OUT/sim/traj_estimate.txt" path_gt:="$OUT/sim/traj_groundtruth.txt" \
     path_state_est:="$OUT/sim/state_estimate.txt" path_state_std:="$OUT/sim/state_deviation.txt" \
     path_state_gt:="$OUT/sim/state_groundtruth.txt" > "$OUT/sim/launch.log" 2>&1
  t1=$(date +%s.%N)
  echo "[demo] sim wall time: $(python3 -c "print(round($t1-$t0,1))") s  (load: $(cut -d' ' -f1-3 /proc/loadavg))"
  rosrun ov_eval error_singlerun posyaw "$OUT/sim/traj_groundtruth.txt" "$OUT/sim/traj_estimate.txt" 2>&1 | tee "$OUT/sim/error_singlerun.txt" | grep -E "Absolute|Relative|Normalized|rmse|seg |mean_"
  timeout 300 rosrun ov_eval error_simulation "$OUT/sim/state_estimate.txt" "$OUT/sim/state_deviation.txt" "$OUT/sim/state_groundtruth.txt" > "$OUT/sim/error_simulation.txt" 2>&1
  ATE=$(grep -m1 "rmse_ori" "$OUT/sim/error_singlerun.txt")
  if [ -s "$OUT/sim/traj_estimate.txt" ] && [ -n "$ATE" ]; then NOK=$((NOK+1)); else echo "[demo] sim FAILED"; FAIL=1; fi
fi

# ---------------- (2) EuRoC MAV ----------------
declare -A START=( [MH_01_easy]=40 [MH_02_easy]=35 [MH_03_medium]=5 [MH_04_difficult]=10 [MH_05_difficult]=5 )
if [ -z "$SEQS" ]; then SEQS=$(ls /data/*.bag 2>/dev/null | xargs -r -n1 basename | sed 's/\.bag$//'); fi
MODES=${MODES:-stereo mono}
mkdir -p "$OUT/euroc/gt" "$OUT/euroc/algorithms" "$OUT/euroc/timings"
for S in $SEQS; do
  [ -f "$OVD/euroc_mav/$S.txt" ] || { echo "[demo] no groundtruth for $S, skipping"; continue; }
  cp "$OVD/euroc_mav/$S.txt" "$OUT/euroc/gt/"
  for M in $MODES; do
    if [ "$M" = mono ]; then NC=1; ST=true; else NC=2; ST=true; fi
    E="$OUT/euroc/algorithms/ov_$M/$S/00_estimate.txt"; T="$OUT/euroc/timings/ov_$M/$S/00_timing.txt"
    mkdir -p "$(dirname "$E")" "$(dirname "$T")"; rm -f "$E" "$T"
    echo "[demo] === EuRoC $S ($M, bag_start=${START[$S]:-0}) ==="
    t0=$(date +%s.%N)
    roslaunch -p "$PORT" ov_msckf serial.launch verbosity:=WARNING config:=euroc_mav dataset:="$S" \
      bag:="/data/$S.bag" bag_start:="${START[$S]:-0}" max_cameras:=$NC use_stereo:=$ST \
      dosave:=true path_est:="$E" dotime:=true path_time:="$T" > "$OUT/euroc/launch_${M}_$S.log" 2>&1
    t1=$(date +%s.%N)
    DUR=$(awk '!/^#/ && NF>=8 {if(f=="")f=$1; l=$1} END{if(f!="")printf "%.1f", l-f; else print 0}' "$E" 2>/dev/null)
    echo "[demo] $S $M wall time: $(python3 -c "print(round($t1-$t0,1))") s for ${DUR} s of estimated trajectory, ~$(python3 -c "print(round(${DUR:-0}/max($t1-$t0,1e-3),2))")x realtime incl. startup  (load: $(cut -d' ' -f1-3 /proc/loadavg))"
    rosrun ov_eval error_singlerun posyaw "$OVD/euroc_mav/$S.txt" "$E" > "$OUT/euroc/err_${M}_$S.txt" 2>&1
    L=$(grep -m2 -E "rmse_ori|rmse_pos" "$OUT/euroc/err_${M}_$S.txt" | tr '\n' ' ')
    echo "[demo] $S $M ATE: $L"
    if [ -n "$L" ]; then NOK=$((NOK+1)); else echo "[demo] $S $M FAILED"; tail -5 "$OUT/euroc/launch_${M}_$S.log"; FAIL=1; fi
  done
done
if ls "$OUT/euroc/gt/"*.txt >/dev/null 2>&1; then
  echo "[demo] === ov_eval error_comparison (posyaw) ==="
  rosrun ov_eval error_comparison posyaw "$OUT/euroc/gt" "$OUT/euroc/algorithms" > "$OUT/euroc/error_comparison.txt" 2>&1
  sed -n '/ATE LATEX TABLE/,/RPE LATEX/p' "$OUT/euroc/error_comparison.txt" | head -30
  echo "[demo] === ov_eval timing_flamegraph (per-frame mean seconds; total = whole update per camera frame) ==="
  for T in "$OUT"/euroc/timings/ov_*/*/00_timing.txt; do
    A=$(basename "$(dirname "$(dirname "$T")")"); D=$(basename "$(dirname "$T")")
    rosrun ov_eval timing_flamegraph "$T" > "$OUT/euroc/timing_${A}_$D.txt" 2>&1
    echo "[demo] $D $A $(grep -E '\(total\)' "$OUT/euroc/timing_${A}_$D.txt")"
  done
fi
kill $RC; wait $RC 2>/dev/null
echo "[demo] runs evaluated: $NOK"
if [ $FAIL = 0 ] && [ $NOK -gt 0 ]; then echo "[demo] RESULT: PASS"; else echo "[demo] RESULT: FAIL"; exit 1; fi
