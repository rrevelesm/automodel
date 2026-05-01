#!/usr/bin/env bash
# setup_host_jetson.sh
# Configura el HOST Jetson para auto-entrar al contenedor al abrir terminal.
# Ejecutar en el HOST Jetson una sola vez (o re-ejecutar para actualizar).

MARKER="# AUTO-DOCKER automodel"

# Eliminar bloque anterior si existe (para poder actualizar)
if grep -q "$MARKER" ~/.bashrc; then
  echo "[INFO] Eliminando configuración anterior..."
  sed -i "/$MARKER/,/^}_auto_docker$/d" ~/.bashrc
fi

cat >> ~/.bashrc <<'EOF'

# AUTO-DOCKER automodel
_auto_docker() {
  [[ -f /.dockerenv ]] && return  # ya estoy dentro, no hacer nada

  local container="ros_noetic"

  # Display: monitor local (:0) o SSH X11 (localhost:XX)
  export DISPLAY="${DISPLAY:-:0}"
  xhost +local:docker >/dev/null 2>&1 || true

  # Arrancar contenedor si está parado
  if ! docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "$container"; then
    echo "[INFO] Iniciando contenedor $container..."
    docker start "$container" >/dev/null 2>&1 || return
    sleep 1
  fi

  # Entrar con DISPLAY ya configurado
  docker exec -it -e DISPLAY="$DISPLAY" "$container" bash
}
_auto_docker
EOF

echo "[OK] ~/.bashrc configurado. Abre una nueva terminal para probar."
