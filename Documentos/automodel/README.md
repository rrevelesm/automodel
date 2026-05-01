## Sync a Jetson: `~/Documentos/automodel`

Esta carpeta está pensada para **sincronizarse** desde Windows usando el menú `menu-jetson.ps1` hacia la Jetson Nano en:

- `~/Documentos/automodel`

### Instalación (remota)

Desde `menu-jetson.ps1`:

- Opción **5**: sube los archivos a la Jetson
- Opción **6**: sube (opcional) y ejecuta `install_docker_ros_noetic.sh`

### Qué instala

- Docker en la Jetson (si no existe)
- Descarga `ros:noetic-ros-base-focal` (Ubuntu 20.04 + ROS Noetic, multi-arch)
- Crea un lanzador: `~/Documentos/automodel/run_ros_noetic_container.sh`

