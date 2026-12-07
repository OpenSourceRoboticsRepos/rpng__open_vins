# CLAUDE.md

## What this is
OpenVINS (Geneva et al., "OpenVINS: A Research Platform for Visual-Inertial Estimation", ICRA 2020): a filter-based
visual-inertial estimator (FEJ-MSCKF with optional SLAM landmarks, ArUco features, online camera/IMU calibration,
time-offset estimation, zero-velocity updates), a B-spline visual-inertial simulator, and an evaluation toolbox.
HEAD (2025-11, v2.7.x lineage) is far past the paper version (the nearest tag in the history was v2.0, April 2020;
tags are not present in this clone).

## Layout (catkin / ament packages, one workspace)
- `ov_core/` - feature trackers (KLT, descriptor, ArUco), camera models, feature DB, B-spline + simulator helpers, printer, utils.
- `ov_init/` - static and dynamic visual-inertial initialization (Ceres-based dynamic init).
- `ov_msckf/` - the estimator: `src/core/VioManager*`, `src/state/` (type-based state + covariance helper),
  `src/update/` (MSCKF, SLAM, ZUPT updaters), `src/sim/Simulator`, ROS nodes:
  `ros1_serial_msckf` (reads a rosbag directly, fastest), `run_subscribe_msckf` (live topics), `run_simulation`.
  Launch: `launch/serial.launch`, `launch/subscribe.launch`, `launch/simulation.launch`; batch scripts in `scripts/`.
- `ov_eval/` - `pose_to_file` recorder, `error_singlerun`, `error_comparison`, `error_simulation`, `error_dataset`,
  `timing_*`, alignment (posyaw/se3/...) and ATE/RPE/NEES statistics.
- `ov_data/` - groundtruth trajectories (`euroc_mav/<SEQ>.txt`, TUM-VI, UZH-FPV, KAIST) and simulator trajectories (`sim/`).
- `config/<dataset>/` - `estimator_config.yaml`, `kalibr_imu_chain.yaml`, `kalibr_imucam_chain.yaml` per dataset.

## Build
ROS 1: put the repo in `catkin_ws/src`, `catkin build` (deps: Eigen, OpenCV, Boost, Ceres, ROS cv_bridge/rosbag).
ROS 2: `colcon build`. ROS-free: plain CMake in each package (`ENABLE_ROS=OFF`).

## Run
- Simulator: `roslaunch ov_msckf simulation.launch` (writes est/gt pose and full-state files), then
  `rosrun ov_eval error_singlerun posyaw gt.txt est.txt` and `rosrun ov_eval error_simulation est std gt`.
- EuRoC bag: `roslaunch ov_msckf serial.launch config:=euroc_mav dataset:=V1_01_easy bag:=<bag> dosave:=true path_est:=... dotime:=true path_time:=...`
  then `rosrun ov_eval error_singlerun posyaw $(rospack find ov_data)/euroc_mav/V1_01_easy.txt est.txt`.

## Docker (replication)
Upstream Dockerfiles `Dockerfile_ros1_16_04/18_04/20_04`, `Dockerfile_ros2_*` only install dependencies (no build).
`docker/Dockerfile.demo` layers on the upstream ROS 1 Noetic image (`osrr/rpng__open_vins:upstream`), builds the
workspace with `catkin build -j3`, and runs `docker/run_demo.sh`: roscore on port 11669, a monocular simulator run
with perturbed calibration + online calibration evaluated by ov_eval, then every EuRoC `<SEQ>.bag` mounted on `/data`
in stereo and mono with the serial node, `error_singlerun`, `error_comparison` and `timing_flamegraph`; prints
`[demo] RESULT: PASS|FAIL`. `docker/fetch_euroc_bags.sh <data> [SEQ..]` (via `docker/remote_zip.py`) extracts single EuRoC bags from the ETH Research Collection zips
with HTTP range requests (the old robotics.ethz.ch ASL server is gone).

```
docker build -f Dockerfile_ros1_20_04 -t osrr/rpng__open_vins:upstream .
docker build -f docker/Dockerfile.demo -t osrr/rpng__open_vins:demo .
docker run --rm --cpus=3 -v <bags>:/data:ro -v <out>:/out osrr/rpng__open_vins:demo
```

<!-- osrr-prebuilt-image -->
- Prebuilt image (instead of building): the fork's GitHub Actions workflow (`.github/workflows/osrr-docker.yml`)
  builds this Dockerfile on every push to `osrr-replication` and publishes it as a public package (linux/amd64):
  `docker pull ghcr.io/opensourceroboticsrepos/rpng__open_vins:demo`
  `docker tag ghcr.io/opensourceroboticsrepos/rpng__open_vins:demo osrr/rpng__open_vins:demo`
  then use the same `docker run` command as above. The demo itself still runs locally (data/GPU as noted above).
