#!/usr/bin/env bash
# Abre una shell en el contenedor con soporte GUI via MobaXterm/SSH X11.
# Ejecutar en el HOST Jetson (no dentro del contenedor).
# Uso: bash ~/Documentos/automodel/docker_gui.sh

CONTAINER="${1:-ros_noetic}"

if [[ -z "${DISPLAY:-}" ]]; then
  echo "[ERROR] DISPLAY no está configurado."
  echo "        Conéctate desde MobaXterm con X11 forwarding activo."
  exit 1
fi

echo "[INFO] DISPLAY=$DISPLAY"

# Crear cookie xauth temporal en el host
XAUTH_TMP=$(mktemp /tmp/.xauth_docker_XXXXXX)
xauth nlist "$DISPLAY" | sed 's/^..../ffff/' | xauth -f "$XAUTH_TMP" nmerge - 2>/dev/null
chmod 644 "$XAUTH_TMP"

# Copiar la cookie al contenedor (docker exec no soporta -v)
docker cp "$XAUTH_TMP" "${CONTAINER}:/tmp/.xauth_docker" 2>/dev/null && \
  echo "[INFO] Cookie X11 copiada al contenedor." || \
  echo "[WARN] No se pudo copiar cookie X11, las ventanas pueden fallar."

rm -f "$XAUTH_TMP"

echo "[INFO] Abriendo shell GUI en '$CONTAINER'..."
docker exec -it \
  -e DISPLAY="$DISPLAY" \
  -e XAUTHORITY=/tmp/.xauth_docker \
  "$CONTAINER" bash
