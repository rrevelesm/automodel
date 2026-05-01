#!/usr/bin/env bash
# _calibracion_inner.sh
# Se ejecuta DENTRO del contenedor, llamado por bringup_calibracion.sh.
# No ejecutar directamente.

set -eo pipefail

# Debe definirse ANTES del source de ROS para evitar "unbound variable"
export ROS_MASTER_URI=http://localhost:11311

source /opt/ros/noetic/setup.bash
[[ -f /ws/devel/setup.bash ]] && source /ws/devel/setup.bash

cleanup() {
  echo ""
  echo "[INFO] Cerrando stack de calibración..."
  [[ -f /tmp/pid_camera  ]] && kill "$(cat /tmp/pid_camera)"  2>/dev/null || true
  [[ -f /tmp/pid_roscore ]] && kill "$(cat /tmp/pid_roscore)" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# ── 1. Roscore ────────────────────────────────────────────────────────────────
if pgrep -x rosmaster >/dev/null 2>&1; then
  echo "[INFO] roscore ya está corriendo, reutilizando."
else
  echo "[1/3] Iniciando roscore..."
  roscore >/tmp/roscore_cal.log 2>&1 &
  echo $! > /tmp/pid_roscore
  sleep 3
fi

# ── 2. Cámara ─────────────────────────────────────────────────────────────────
echo "[2/3] Iniciando cámara RealSense (infra1 habilitado)..."
roslaunch realsense2_camera rs_camera.launch \
  enable_infra1:=true enable_infra2:=false >/tmp/camera_cal.log 2>&1 &
echo $! > /tmp/pid_camera

# Esperar a que el topic esté disponible
echo "[3/3] Esperando topic /camera/infra1/image_rect_raw ..."
for i in $(seq 1 30); do
  if rostopic list 2>/dev/null | grep -q "/camera/infra1/image_rect_raw"; then
    echo "[OK] Cámara lista."
    break
  fi
  echo "  ... ($i/30)"
  sleep 1
  if [[ $i -eq 30 ]]; then
    echo "[ERROR] Timeout esperando la cámara. Revisa la conexión USB."
    exit 1
  fi
done

# ── 3. Calibración ────────────────────────────────────────────────────────────
echo ""
echo "[INFO] Abriendo calibración Mercedes..."
echo "[INFO]  Sliders → ajustar líneas y perspectiva"
echo "[INFO]  's'     → imprimir parámetros finales"
echo "[INFO]  'q'     → cerrar"
echo ""
python3 /host_scripts/camaramercedes.py
