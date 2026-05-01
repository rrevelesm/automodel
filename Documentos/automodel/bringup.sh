#!/usr/bin/env bash
# Arranca el stack ROS del automodel y lo mantiene vivo aunque se cierre la terminal.
# Uso desde FUERA de tmux:  bash /host_scripts/bringup.sh
# Uso desde DENTRO de tmux: bash /host_scripts/bringup.sh --no-tmux

set -euo pipefail

SESSION="automodel"
NO_TMUX=0
[[ "${1:-}" == "--no-tmux" ]] && NO_TMUX=1

# ── Si no pedimos --no-tmux, relanzar dentro de una sesión tmux ──────────────
if [[ $NO_TMUX -eq 0 ]] && command -v tmux >/dev/null 2>&1; then
  if tmux has-session -t "$SESSION" 2>/dev/null; then
    echo "[INFO] Sesión tmux '$SESSION' ya existe. Adjuntando..."
    exec tmux attach -t "$SESSION"
  fi
  echo "[INFO] Iniciando dentro de tmux (sesión: $SESSION)..."
  exec tmux new-session -s "$SESSION" "bash /host_scripts/bringup.sh --no-tmux"
fi

# ── Stack principal ──────────────────────────────────────────────────────────
source /opt/ros/noetic/setup.bash
[[ -f /ws/devel/setup.bash ]] && source /ws/devel/setup.bash
export ROS_MASTER_URI=http://localhost:11311

LOG=/ws/bringup.log
exec > >(tee "$LOG") 2>&1

echo "=============================="
echo " automodel bringup  $(date)"
echo "=============================="

start_roscore() {
  echo "[1/3] Iniciando roscore..."
  roscore &
  echo $! > /tmp/pid_roscore
  sleep 3
}

start_camera() {
  echo "[2/3] Iniciando cámara RealSense..."
  roslaunch realsense2_camera rs_camera.launch \
    enable_infra1:=true enable_infra2:=false &
  echo $! > /tmp/pid_camera
  sleep 5
}

start_webvideo() {
  echo "[3/3] Iniciando web_video_server..."
  rosrun web_video_server web_video_server &
  echo $! > /tmp/pid_webvideo
}

start_roscore
start_camera
start_webvideo

echo ""
echo "Stack listo. Stream: http://$(hostname -I | awk '{print $1}'):8080/"
echo "Log: $LOG"
echo "Ctrl+C para detener todo."
echo ""

# ── Bucle watchdog: reinicia procesos caídos ─────────────────────────────────
cleanup() {
  echo "Deteniendo stack..."
  for f in /tmp/pid_roscore /tmp/pid_camera /tmp/pid_webvideo; do
    [[ -f "$f" ]] && kill "$(cat "$f")" 2>/dev/null || true
  done
  exit 0
}
trap cleanup INT TERM

while true; do
  sleep 10

  if ! kill -0 "$(cat /tmp/pid_roscore 2>/dev/null)" 2>/dev/null; then
    echo "[WARN] roscore caído, reiniciando..."
    start_roscore
    start_camera
    start_webvideo
    continue
  fi

  if ! kill -0 "$(cat /tmp/pid_camera 2>/dev/null)" 2>/dev/null; then
    echo "[WARN] cámara caída, reiniciando..."
    start_camera
  fi

  if ! kill -0 "$(cat /tmp/pid_webvideo 2>/dev/null)" 2>/dev/null; then
    echo "[WARN] web_video_server caído, reiniciando..."
    start_webvideo
  fi
done
