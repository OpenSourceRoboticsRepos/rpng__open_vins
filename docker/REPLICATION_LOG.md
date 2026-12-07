---
venue: ICRA
year: 2020
repo: rpng__open_vins
url: https://github.com/rpng/open_vins
commit: 6948812
paper: "OpenVINS: A Research Platform for Visual-Inertial Estimation"
languages: C++, Python (plotting via matplotlib-cpp)
ros: ROS 1 Noetic
upstream_docker: Dockerfile works (Dockerfile_ros1_20_04; installs deps only, no build/demo)
replication_files: CLAUDE.md, docker/Dockerfile.demo, docker/Dockerfile.demo.dockerignore, docker/run_demo.sh, docker/fetch_euroc_bags.sh, docker/remote_zip.py
base_image: osrf/ros:noetic-desktop-full (via upstream Dockerfile_ros1_20_04)
gpu_required: "no"
data: downloaded EuRoC MAV rosbags V1_01_easy, V1_02_medium, V2_01_easy, MH_01_easy, MH_03_medium (9.7 GB total; V2_01 1.66 GB newly fetched, others reused); simulator uses bundled ov_data trajectories
demo: monocular simulator run with perturbed + online calibration (ATE/RPE/NEES), then 5 EuRoC bags in stereo and mono with the serial node, ov_eval error_singlerun/error_comparison/timing_flamegraph
run_command: docker build -f Dockerfile_ros1_20_04 -t osrr/rpng__open_vins:upstream . && docker build -f docker/Dockerfile.demo -t osrr/rpng__open_vins:demo . && docker run --rm --cpus=3 -e ROS_DOMAIN_ID=369 -v <data>:/data:ro -v <out>:/out osrr/rpng__open_vins:demo
result: success
result_detail: "sim (mono, bad calib + online calib) ATE 0.16 deg / 0.052 m, NEES 2.25/0.40; EuRoC ATE (deg/m) stereo V1_01 0.647/0.055, V1_02 1.720/0.057, V2_01 1.130/0.072 vs paper 0.856/0.061, 1.813/0.047, 1.037/0.056; mono 0.587/0.057, 1.680/0.058, 0.881/0.130 vs paper 0.699/0.058, 1.675/0.076, 0.773/0.124; 2.2-6x realtime on 3 cores"
fixes: dead EuRoC server replaced by ranged extraction from ETH Research Collection zips; timing_percentages (psutil format) replaced by timing_flamegraph for OV timing files; MPLBACKEND=Agg for headless ov_eval plots; ROS master on port 11669
image_size: 8.5 GB (upstream deps image 5.3 GB)
build_minutes: 9
work_minutes: 50
date: "2026-12-07"
---

## Summary

OpenVINS (FEJ-MSCKF visual-inertial estimator with SLAM landmarks and online calibration, a B-spline VI simulator, and the ov_eval toolbox) builds and runs cleanly on CPU in the upstream ROS 1 Noetic Docker image. The repository HEAD is from 2025-11 (v2.7.x lineage). The paper corresponds to roughly the v2.0 release (April 2020). The clone is shallow and has no tags, so the v2.0 code was not run.

I ran two things:
- The built-in simulator, in the paper's setup: monocular, 10 Hz camera, 400 Hz IMU, perturbed initial calibration with online calibration.
- Five EuRoC MAV sequences in stereo and mono, using the documented `serial.launch` with `config:=euroc_mav` and the ov_eval tools.

The EuRoC ATE on the three Vicon-room sequences that also appear in the paper's Table II is in the same range as the paper. It is often slightly better, which is consistent with five years of improvements. The simulator's ATE is below the paper's Table I "bad w/ calib" row, and the orientation NEES matches it (2.25 vs 2.24).

## Repository

- Packages: `ov_core` (trackers, camera models, simulator helpers), `ov_init` (static/dynamic init), `ov_msckf` (estimator plus the ROS nodes `ros1_serial_msckf`, `run_subscribe_msckf` and `run_simulation`), `ov_eval` (pose recorder, ATE/RPE/NEES, comparison and timing tools), `ov_data` (groundtruth for EuRoC, TUM-VI, UZH-FPV and KAIST, plus simulator trajectories), `config/<dataset>/`.
- Upstream Docker: `Dockerfile_ros1_16_04/18_04/20_04` and `Dockerfile_ros2_18_04/20_04/22_04`. These only install the dependencies (Ceres, Eigen, catkin-tools, matplotlib, plus an sshd for CLion). The workspace is meant to be mounted and built by hand.
- HEAD 6948812 ("Merge pull request #530 from rpng/android", 2025-11-30), shallow clone.

## Steps

1. Built the upstream `Dockerfile_ros1_20_04` unchanged as `osrr/rpng__open_vins:upstream`. It was quick because `osrf/ros:noetic-desktop-full` was already on the host.
2. Wrote `docker/Dockerfile.demo` on top of the upstream image:
   - It copies only `ov_*` and `config/` into `/catkin_ws/src/open_vins`, so that edits to `docker/` do not invalidate the compile layer.
   - It runs `catkin build -j3 -p1` (Release). All 6 packages built without errors in about 8.5 min (ov_msckf took 3.6 min). The host load average was about 9 on 16 cores.
   - The first build attempt was cancelled by me (I restructured the COPY), not by an error.
3. Data:
   - The old `robotics.ethz.ch/~asl-datasets` bag links (still listed in `docs/gs-datasets.dox`) are dead. EuRoC is now only in the ETH Research Collection, as one 6-12 GB zip per environment.
   - `docker/remote_zip.py` (reused from earlier replications) lists the zip's central directory over HTTP range requests and streams a single `.bag` member out. This fetched V2_01_easy.bag (1.66 GB) in about 8 min.
   - V1_01_easy, V1_02_medium, MH_01_easy and MH_03_medium bags from earlier replications on this host were reused (bind-mounted read-only, no new download).
   - The groundtruth comes from `ov_data/euroc_mav/<SEQ>.txt`. For V1_01_easy this is OpenVINS' recomputed groundtruth, as in the paper.
4. `docker/run_demo.sh`:
   - Starts roscore on port 11669.
   - Runs `simulation.launch` with `max_cameras:=1` (the default trajectory is `tum_corridor1_512_16_okvis.txt`, seed 5, perturbation and calibration on), then `error_singlerun posyaw` and `error_simulation`.
   - For each `/data/<SEQ>.bag`, in stereo and mono, runs `serial.launch config:=euroc_mav` with `dosave` and `dotime`, using the bag start times from `scripts/run_ros_eth.sh` (MH_01: 40 s, MH_03: 5 s). It then runs `error_singlerun posyaw` and finally `error_comparison posyaw` over all runs.
   - Headless; `MPLBACKEND=Agg` keeps the matplotlib-cpp plots non-interactive.
5. `timing_percentages` aborted (`std::bad_alloc`). It expects psutil CPU/memory logs, not OV's own per-frame timing CSV. I replaced it with `timing_flamegraph`, which loads the 7-category timing file and prints mean, std, 99th percentile and max for each category.
6. Ran the full demo with `--cpus=3`; the whole run took about 8 min. Re-ran a short check (V1_02_medium mono, SKIP_SIM=1) after the timing fix, and it passed.

## Result

Full run (`--cpus=3`; host load average 5-30 during the run, caused by other jobs):

```
[demo] === simulation: tum_corridor1_512_16_okvis.txt (cams=1, 400 Hz IMU, 10 Hz cams, seed 5, perturbed calibration + online calibration) ===
[demo] sim wall time: 20.8 s  (load: 5.34 7.96 9.12)
rmse_ori = 0.156 | rmse_pos = 0.052
seg 8 - median_ori = 0.102 | median_pos = 0.024 (2778 samples)
seg 40 - median_ori = 0.129 | median_pos = 0.041 (2460 samples)
Normalized Estimation Error Squared
mean_ori = 2.255 | mean_pos = 0.403
[demo] V1_01_easy stereo wall time: 53.1 s for 139.9 s of estimated trajectory, ~2.63x realtime incl. startup  (load: 5.15 7.38 8.84)
[demo] V1_01_easy stereo ATE: rmse_ori = 0.647 | rmse_pos = 0.055
[demo] V1_01_easy mono wall time: 25.9 s for 139.8 s of estimated trajectory, ~5.39x realtime incl. startup  (load: 5.57 7.30 8.78)
[demo] V1_01_easy mono ATE: rmse_ori = 0.587 | rmse_pos = 0.057
...
ATE LATEX TABLE
 & MH_01_easy & MH_03_medium & V1_01_easy & V1_02_medium & V2_01_easy & Average
ov_mono   & 1.554 / 0.096 & 1.306 / 0.125 & 0.587 / 0.057 & 1.680 / 0.058 & 0.881 / 0.130 & 1.202 / 0.093
ov_stereo & 1.635 / 0.072 & 1.308 / 0.144 & 0.647 / 0.055 & 1.720 / 0.057 & 1.130 / 0.072 & 1.288 / 0.080
[demo] runs evaluated: 11
[demo] RESULT: PASS
```

ATE comparison with the paper's Table II, in deg / m. The paper reports the mean of ten runs with OV SLAM, the default `euroc_mav` config. Ours is a single run at HEAD.

| Sequence | stereo (ours) | stereo ov slam (paper) | mono (ours) | mono ov slam (paper) |
|---|---|---|---|---|
| V1_01_easy | 0.647 / 0.055 | 0.856 / 0.061 | 0.587 / 0.057 | 0.699 / 0.058 |
| V1_02_medium | 1.720 / 0.057 | 1.813 / 0.047 | 1.680 / 0.058 | 1.675 / 0.076 |
| V2_01_easy | 1.130 / 0.072 | 1.037 / 0.056 | 0.881 / 0.130 | 0.773 / 0.124 |
| MH_01_easy | 1.635 / 0.072 | - | 1.554 / 0.096 | - |
| MH_03_medium | 1.308 / 0.144 | - | 1.306 / 0.125 | - |

- On the three shared sequences, our position ATE stays within about 1.6 cm of the paper. In the paper, stereo OKVIS reaches 0.039-0.079 m and Basalt 0.035-0.059 m, so ours is in the same band.
- The OpenVINS docs example for V1_01_easy (`eval-error.dox`) gives rmse 0.677 / 0.055, close to our 0.647 / 0.055.

Simulator vs Table I "bad w/ calib" (paper mean of 20 runs; the trajectory is not stated in the paper):

| | ATE | NEES (ori / pos) |
|---|---|---|
| ours (single run, seed 5) | 0.16 deg / 0.052 m | 2.25 / 0.40 |
| paper | 0.218 deg / 0.139 m | 2.235 / 2.007 |

Two runs of the same seed gave 0.163 and 0.156 deg (multi-threaded nondeterminism).

Timing: `timing_flamegraph` total per camera frame, at 3 CPUs (`num_opencv_threads: 4` from the config), SLAM features on:
- Mono: 6.6-10.4 ms. With 20 Hz images that is about 5-7.5x realtime for the estimator alone.
- Stereo: 9.3-16.6 ms, about 3-5x.
- End to end, including bag reading and node startup: mono 3.9-6.0x and stereo 2.2-2.8x realtime.

The paper reports 2.7x (mono SLAM), 4.3x (mono VIO), 1.2x (stereo SLAM) and 1.9x (stereo VIO) on V1_01_easy, single-threaded on a Xeon E3-1505M. Our numbers are faster, but the configuration and thread count differ, and the host load average was 5-30 (other jobs), so they are only indicative.

## How to reproduce

```
git clone -b osrr-replication https://github.com/OpenSourceRoboticsRepos/rpng__open_vins.git
cd rpng__open_vins
docker build -f Dockerfile_ros1_20_04 -t osrr/rpng__open_vins:upstream .
docker build --progress=plain -f docker/Dockerfile.demo -t osrr/rpng__open_vins:demo .
# EuRoC bags (about 9.7 GB for the 5 default sequences; pass fewer names to keep it small, e.g. V1_02_medium = 1.25 GB)
docker/fetch_euroc_bags.sh <data> V1_01_easy V1_02_medium V2_01_easy MH_01_easy MH_03_medium
docker run --rm --cpus=3 --name osrr_openvins -e ROS_DOMAIN_ID=369 \
  -v <data>:/data:ro -v <out>:/out osrr/rpng__open_vins:demo
# simulator only: docker run --rm --cpus=3 -e SEQS=none -v <out>:/out osrr/rpng__open_vins:demo
# options: SEQS="V1_01_easy ...", MODES="stereo mono", SKIP_SIM=1, SIM_CAMS=2, SIM_DATASET=udel_gore.txt
```

Outputs in `<out>`:
- `sim/`: estimate, groundtruth, state files, `error_singlerun.txt`.
- `euroc/algorithms/ov_{stereo,mono}/<SEQ>/00_estimate.txt`, `euroc/timings/...`.
- `euroc/err_*.txt`, `euroc/error_comparison.txt` (ATE/RPE/NEES LaTeX tables), `euroc/timing_*.txt`.

## Limitations / notes

- HEAD (2025-11) is used, not the 2020 paper code (about v2.0). Config defaults have changed since then (stereo KLT, init, feature counts). The paper's "VIO" variant (no SLAM features, `max_slam: 0`) was not run, and V1_03_difficult and V2_02_medium were not run, to keep the data modest.
- One run per sequence, against the paper's mean of 10; the simulator ran once, against the paper's mean of 20. The front ends are multi-threaded, so results vary slightly from run to run.
- Timings were measured on a shared, loaded host with a 3-CPU cap and are not comparable one-to-one with the paper's single-threaded timings.
- CPU only; no GPU is needed.
- The upstream Dockerfiles also add an sshd/CLion user; this is unused here. The ROS 2 Dockerfiles were not tried.
