#!/usr/bin/env bash
set -euo pipefail

REMOTE_DIR="${REMOTE_DIR:-$HOME/Documentos/automodel}"
IMAGE_SRC="${IMAGE_SRC:-ros:noetic-ros-base-focal}"
IMAGE_TAG="${IMAGE_TAG:-jetson-ros-noetic:ubuntu20.04}"

echo "[INFO] Directorio de trabajo remoto: ${REMOTE_DIR}"

if ! command -v sudo >/dev/null 2>&1; then
  echo "[ERROR] No encuentro 'sudo'. Ejecuta como usuario con sudo."
  exit 1
fi

echo "[INFO] Actualizando APT..."
sudo apt-get update -y

echo "[INFO] Instalando dependencias base..."
sudo apt-get install -y ca-certificates curl gnupg lsb-release

if ! command -v docker >/dev/null 2>&1; then
  echo "[INFO] Docker no está instalado. Instalando con get.docker.com..."
  curl -fsSL https://get.docker.com | sudo sh
else
  echo "[INFO] Docker ya está instalado."
fi

echo "[INFO] Habilitando servicio docker..."
sudo systemctl enable --now docker || true

if ! groups | grep -q "\bdocker\b"; then
  echo "[INFO] Añadiendo usuario '$USER' al grupo docker..."
  sudo usermod -aG docker "$USER" || true
  echo "[WARN] Para usar docker sin sudo, cierra sesión SSH y vuelve a entrar (o ejecuta: newgrp docker)."
fi

echo "[INFO] Verificando Docker..."
sudo docker version >/dev/null

echo "[INFO] Creando ${REMOTE_DIR}..."
mkdir -p "${REMOTE_DIR}"

echo "[INFO] Descargando imagen base (${IMAGE_SRC})..."
sudo docker pull "${IMAGE_SRC}"

echo "[INFO] Construyendo imagen final (${IMAGE_TAG}) con utilidades USB/cámara..."
BUILD_DIR="${REMOTE_DIR}/.docker_ros_noetic_build"
mkdir -p "${BUILD_DIR}"

cat > "${BUILD_DIR}/Dockerfile" <<EOF
FROM ${IMAGE_SRC}

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \\
    usbutils \\
    v4l-utils \\
    udev \\
    build-essential \\
    cmake \\
    pkg-config \\
    ca-certificates \\
    libc6-dev \\
    linux-libc-dev \\
    libstdc++-10-dev \\
    gcc \\
    g++ \\
    python3-pip \\
    python3-catkin-tools \\
    python3-rosdep \\
    python3-rosinstall-generator \\
    ros-noetic-rosserial-python \\
    ros-noetic-rosserial-arduino \\
    ros-noetic-ackermann-msgs \\
    ros-noetic-sensor-msgs \\
    ros-noetic-nav-msgs \\
    ros-noetic-tf2-ros \\
    ros-noetic-image-transport \\
    ros-noetic-cv-bridge \\
    ros-noetic-rqt-image-view \\
    ros-noetic-rqt \\
    ros-noetic-web-video-server \\
    tmux \\
    libgtk2.0-0 \\
    libcanberra-gtk-module \\
    x11-apps \\
 && rm -rf /var/lib/apt/lists/*

RUN echo "source /opt/ros/noetic/setup.bash" >> /root/.bashrc \\
 && echo "[[ -f /ws/devel/setup.bash ]] && source /ws/devel/setup.bash" >> /root/.bashrc \\
 && echo "export ROS_MASTER_URI=http://localhost:11311" >> /root/.bashrc
EOF

echo "[INFO] Compilando y etiquetando como ${IMAGE_TAG}..."
image_id="$(sudo docker build -q "${BUILD_DIR}")"
sudo docker tag "${image_id}" "${IMAGE_TAG}"
echo "[INFO] Imagen final: ${IMAGE_TAG} -> ${image_id}"

cat > "${REMOTE_DIR}/run_ros_noetic_container.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

IMAGE_TAG="${IMAGE_TAG:-jetson-ros-noetic:ubuntu20.04}"
WS_HOST="${WS_HOST:-$HOME/ws}"
WS_CONT="/ws"
CONTAINER_NAME="${CONTAINER_NAME:-ros_noetic}"
SCRIPTS_HOST_DIR="${SCRIPTS_HOST_DIR:-$HOME/Documentos/automodel}"

mkdir -p "${WS_HOST}"

# Contenedor persistente con tres casos:
# 1. No existe            → docker run (crear nuevo)
# 2. Existe y está PARADO → docker start -ai (reanudar sesión principal)
# 3. Existe y está CORRIENDO → docker exec (nueva shell, permite múltiples terminales)
if docker ps -a --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
  # Si fue creado sin el mount /host_scripts, lo recreamos.
  if ! docker inspect -f '{{range .Mounts}}{{.Destination}}{{"\n"}}{{end}}' "${CONTAINER_NAME}" | grep -qx "/host_scripts"; then
    echo "[INFO] Recreando contenedor (mounts cambiaron)..."
    docker rm -f "${CONTAINER_NAME}" >/dev/null 2>&1 || true
  elif docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
    # Contenedor YA corriendo → abrir nueva shell con exec
    echo "[INFO] Contenedor '${CONTAINER_NAME}' ya está corriendo. Abriendo nueva shell..."
    exec docker exec -it "${CONTAINER_NAME}" bash
  else
    # Contenedor existe pero está parado → reanudar
    echo "[INFO] Reanudando contenedor '${CONTAINER_NAME}'..."
    exec docker start -ai "${CONTAINER_NAME}"
  fi
fi

# USB / dispositivos
SERIAL_ARGS=()
for dev in /dev/ttyACM0 /dev/ttyACM1 /dev/ttyUSB0 /dev/ttyUSB1; do
  [[ -e "$dev" ]] && SERIAL_ARGS+=(--device "$dev":"$dev")
done

# X11: permite GUIs (rqt, rviz) si hay display disponible en el host
DISPLAY_ARGS=()
if [[ -n "${DISPLAY:-}" ]]; then
  xhost +local:docker >/dev/null 2>&1 || true
  DISPLAY_ARGS+=(-e DISPLAY="${DISPLAY}" -v /tmp/.X11-unix:/tmp/.X11-unix)
fi

exec docker run -it \
  --net=host \
  --ipc=host \
  --pid=host \
  --privileged \
  -v /dev/bus/usb:/dev/bus/usb \
  "${SERIAL_ARGS[@]}" \
  "${DISPLAY_ARGS[@]}" \
  -v "${WS_HOST}:${WS_CONT}" \
  -v "${SCRIPTS_HOST_DIR}:/host_scripts:ro" \
  -w "${WS_CONT}" \
  --name "${CONTAINER_NAME}" \
  "${IMAGE_TAG}" bash
EOF

chmod +x "${REMOTE_DIR}/run_ros_noetic_container.sh"

echo ""
echo "[OK] Listo."
echo "[OK] Para arrancar el contenedor:"
echo "     ${REMOTE_DIR}/run_ros_noetic_container.sh"
echo ""
