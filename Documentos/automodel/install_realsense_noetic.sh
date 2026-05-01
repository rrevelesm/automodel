#!/usr/bin/env bash
set -euo pipefail

# Instala Intel RealSense SDK (librealsense2) + wrapper ROS1 Noetic (realsense-ros)
# Pensado para Jetson (aarch64) y contenedor Ubuntu 20.04 / ROS Noetic.

WS_ROOT="${WS_ROOT:-/ws}"
RS_TAG="${RS_TAG:-v2.55.1}"                  # Puedes cambiarlo si necesitas otra versión
RS_ROS_BRANCH="${RS_ROS_BRANCH:-ros1-legacy}" # Wrapper ROS1 para Noetic

echo "[INFO] Workspace raíz: ${WS_ROOT}"
echo "[INFO] librealsense tag: ${RS_TAG}"
echo "[INFO] realsense-ros branch: ${RS_ROS_BRANCH}"

if [[ ! -d "${WS_ROOT}" ]]; then
  echo "[ERROR] No existe ${WS_ROOT}. Arranca el contenedor con el mount a /ws."
  exit 1
fi

if [[ -f /etc/os-release ]]; then
  . /etc/os-release
  echo "[INFO] OS: ${PRETTY_NAME:-unknown}"
fi

echo "[INFO] Instalando dependencias de build..."
apt-get update
apt-get install -y --no-install-recommends \
  git cmake build-essential pkg-config \
  libc6-dev linux-libc-dev libstdc++-10-dev \
  libusb-1.0-0-dev libssl-dev libgtk-3-dev \
  libglfw3-dev libgl1-mesa-dev libglu1-mesa-dev \
  python3 python3-pip \
  udev usbutils v4l-utils \
  wget curl ca-certificates

echo "[INFO] Compilando e instalando librealsense2 (SDK)..."
BUILD_ROOT="/tmp/librealsense_build"
rm -rf "${BUILD_ROOT}"
mkdir -p "${BUILD_ROOT}"
git clone --depth 1 --branch "${RS_TAG}" https://github.com/IntelRealSense/librealsense.git "${BUILD_ROOT}/librealsense"

mkdir -p "${BUILD_ROOT}/librealsense/build"
cd "${BUILD_ROOT}/librealsense/build"

# FORCE_RSUSB_BACKEND=ON activa el backend libusb (no V4L2).
# Dentro de Docker no están disponibles los módulos V4L2 del kernel del host,
# por eso usamos libusb — funciona con --privileged y /dev/bus/usb montado.
cmake .. \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_EXAMPLES=OFF \
  -DBUILD_GRAPHICAL_EXAMPLES=OFF \
  -DFORCE_RSUSB_BACKEND=ON \
  -DBUILD_WITH_CUDA=OFF

make -j"$(nproc)"
make install
ldconfig

echo "[INFO] Copiando reglas udev al workspace para instalarlas en el HOST..."
# Las reglas udev deben estar en el HOST (Jetson), no dentro del contenedor.
# Se copian aquí para que puedas instalarlas en el host manualmente:
#   sudo cp /ws/99-realsense-libusb.rules /etc/udev/rules.d/
#   sudo udevadm control --reload-rules && sudo udevadm trigger
if [[ -f "${BUILD_ROOT}/librealsense/config/99-realsense-libusb.rules" ]]; then
  cp "${BUILD_ROOT}/librealsense/config/99-realsense-libusb.rules" "${WS_ROOT}/" || true
  echo "[WARN] Instala las reglas udev EN EL HOST Jetson (fuera de Docker):"
  echo "       sudo cp ${WS_ROOT}/99-realsense-libusb.rules /etc/udev/rules.d/"
  echo "       sudo udevadm control --reload-rules && sudo udevadm trigger"
fi

echo "[INFO] Preparando wrapper ROS (realsense-ros) en ${WS_ROOT}/src ..."
mkdir -p "${WS_ROOT}/src"
cd "${WS_ROOT}/src"

if [[ -d realsense-ros/.git ]]; then
  echo "[INFO] realsense-ros ya existe, actualizando..."
  git -C realsense-ros fetch --all --tags
  git -C realsense-ros checkout "${RS_ROS_BRANCH}"
  git -C realsense-ros pull --ff-only || true
else
  git clone --depth 1 --branch "${RS_ROS_BRANCH}" https://github.com/IntelRealSense/realsense-ros.git
fi

echo "[INFO] Instalando dependencias ROS via rosdep..."
if [[ -f /opt/ros/noetic/setup.bash ]]; then
  # shellcheck disable=SC1091
  source /opt/ros/noetic/setup.bash
fi

apt-get install -y --no-install-recommends python3-rosdep
rosdep update || true
rosdep install --from-paths "${WS_ROOT}/src/realsense-ros" --ignore-src -r -y

echo ""
echo "[OK] RealSense SDK + wrapper descargado."
echo "[NEXT] Compila tu workspace:"
echo "       cd ${WS_ROOT} && source /opt/ros/noetic/setup.bash && catkin_make"
echo "[NEXT] Prueba cámara (tras compilar y source devel):"
echo "       source ${WS_ROOT}/devel/setup.bash && roslaunch realsense2_camera rs_camera.launch"
echo ""

