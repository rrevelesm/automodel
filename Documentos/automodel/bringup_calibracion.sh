#!/usr/bin/env bash
# bringup_calibracion.sh
# Ejecutar en el HOST Jetson (no dentro del contenedor).
# Funciona con monitor local conectado a la Jetson o con SSH + MobaXterm.
# Uso: bash ~/Documentos/automodel/bringup_calibracion.sh

set -euo pipefail

CONTAINER="ros_noetic"
IMAGE_TAG="jetson-ros-noetic:ubuntu20.04"
SCRIPTS_DIR="$HOME/Documentos/automodel"

# ── 1. Display ────────────────────────────────────────────────────────────────
# Si no hay DISPLAY (monitor local), usar :0
if [[ -z "${DISPLAY:-}" ]]; then
  export DISPLAY=:0
  echo "[INFO] Monitor local detectado. DISPLAY=$DISPLAY"
else
  echo "[INFO] SSH X11 detectado.     DISPLAY=$DISPLAY"
fi

# Permitir que el contenedor use el servidor X del host
xhost +local:docker >/dev/null 2>&1 || true

# ── 2. Asegurar que el contenedor está corriendo ──────────────────────────────
if docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  echo "[INFO] Contenedor '$CONTAINER' ya está corriendo."
else
  echo "[INFO] Iniciando contenedor '$CONTAINER'..."
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    SERIAL_ARGS=()
    for dev in /dev/ttyACM0 /dev/ttyACM1 /dev/ttyUSB0 /dev/ttyUSB1; do
      [[ -e "$dev" ]] && SERIAL_ARGS+=(--device "$dev":"$dev")
    done
    docker run -d \
      --name "$CONTAINER" \
      --net=host --ipc=host --pid=host --privileged \
      -v /dev/bus/usb:/dev/bus/usb \
      "${SERIAL_ARGS[@]}" \
      -v "$HOME/ws:/ws" \
      -v "$SCRIPTS_DIR:/host_scripts:ro" \
      -w /ws \
      "$IMAGE_TAG" sleep infinity
  fi
  sleep 2
fi

# ── 3. Cookie X11 para el contenedor ─────────────────────────────────────────
XAUTH_TMP=$(mktemp /tmp/.xauth_cal_XXXXXX)
xauth nlist "$DISPLAY" 2>/dev/null | sed 's/^..../ffff/' \
  | xauth -f "$XAUTH_TMP" nmerge - 2>/dev/null || true
chmod 644 "$XAUTH_TMP"
docker cp "$XAUTH_TMP" "${CONTAINER}:/tmp/.xauth_cal" 2>/dev/null || true
rm -f "$XAUTH_TMP"

# ── 4. Lanzar stack + calibración dentro del contenedor ──────────────────────
echo "[INFO] Lanzando stack ROS y calibración..."
docker exec -it \
  -e DISPLAY="$DISPLAY" \
  -e XAUTHORITY=/tmp/.xauth_cal \
  "$CONTAINER" bash /host_scripts/_calibracion_inner.sh
