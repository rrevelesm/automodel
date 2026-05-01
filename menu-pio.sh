#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# La config se guarda en /ws (writable) para no depender del mount read-only /host_scripts
CONFIG_DIR="${WS_CONT:-/ws}"
CONFIG_FILE="$CONFIG_DIR/menu-pio.config"

PIO_DEFAULT_ENV="uno"
PIO_ACTIVE_SKETCH=""

color() {
  local code="$1"; shift
  printf "\033[%sm%s\033[0m" "$code" "$*"
}

die() {
  echo
  color "31" "Error: "
  echo "$*"
  echo
  read -r -p "Enter para continuar: " _ || true
}

pause_ok() {
  echo
  read -r -p "Enter para continuar: " _ || true
}

load_config() {
  if [[ -f "$CONFIG_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$CONFIG_FILE" || true
  fi
}

save_config() {
  cat > "$CONFIG_FILE" <<EOF
PIO_DEFAULT_ENV="${PIO_DEFAULT_ENV}"
PIO_ACTIVE_SKETCH="${PIO_ACTIVE_SKETCH}"
EOF
}

ensure_platformio() {
  if ! python3 -m platformio --version >/dev/null 2>&1; then
    if ! python -m platformio --version >/dev/null 2>&1; then
      echo "PlatformIO no está disponible en este contenedor."
      echo "Instala con: python3 -m pip install -U platformio"
      return 1
    fi
  fi
}

pio_cmd() {
  if python3 -m platformio --version >/dev/null 2>&1; then
    python3 -m platformio "$@"
  else
    python -m platformio "$@"
  fi
}

ensure_project() {
  if [[ ! -f "$ROOT_DIR/platformio.ini" ]]; then
    echo "No encuentro platformio.ini en: $ROOT_DIR"
    return 1
  fi
  mkdir -p "$ROOT_DIR/src" "$ROOT_DIR/sketches/uno" "$ROOT_DIR/sketches/esp32dev"
}

prompt_select_env() {
  echo
  echo "$(color "36" "Entornos disponibles:")"
  echo "1) uno (Arduino UNO)"
  echo "2) esp32dev (ESP32 Dev Module)"
  echo
  read -r -p "Selecciona entorno (Enter = ${PIO_DEFAULT_ENV}): " v
  if [[ -z "${v}" ]]; then
    return 0
  fi
  case "$v" in
    1|uno) PIO_DEFAULT_ENV="uno" ;;
    2|esp32dev) PIO_DEFAULT_ENV="esp32dev" ;;
    *) echo "Entorno inválido"; return 1 ;;
  esac
}

list_sketches() {
  local env="$1"
  local dir="$ROOT_DIR/sketches/$env"
  shopt -s nullglob
  local files=("$dir"/*.cpp)
  shopt -u nullglob
  for f in "${files[@]}"; do
    echo "$(basename "$f")"
  done
}

ensure_active_sketch() {
  if [[ -z "${PIO_ACTIVE_SKETCH}" ]]; then
    local candidate="sketches/uno/hola_mundo.cpp"
    if [[ -f "$ROOT_DIR/$candidate" ]]; then
      PIO_DEFAULT_ENV="uno"
      PIO_ACTIVE_SKETCH="$candidate"
      save_config
    else
      echo "No hay sketch seleccionado."
      return 1
    fi
  fi
  if [[ ! -f "$ROOT_DIR/$PIO_ACTIVE_SKETCH" ]]; then
    echo "El sketch seleccionado no existe: $PIO_ACTIVE_SKETCH"
    return 1
  fi
}

sync_sketch_to_src() {
  ensure_active_sketch
  cp -f "$ROOT_DIR/$PIO_ACTIVE_SKETCH" "$ROOT_DIR/src/main.cpp"
}

do_select_sketch() {
  prompt_select_env
  local env="$PIO_DEFAULT_ENV"
  local sketches
  mapfile -t sketches < <(list_sketches "$env")

  if [[ "${#sketches[@]}" -eq 0 ]]; then
    echo "No hay sketches en sketches/$env (archivos .cpp)."
    return 1
  fi

  echo
  echo "$(color "36" "Sketche(s) en sketches/$env:")"
  local i=1
  for s in "${sketches[@]}"; do
    echo "$i) $s"
    i=$((i+1))
  done
  echo
  read -r -p "Selecciona un número: " pick
  [[ "$pick" =~ ^[0-9]+$ ]] || { echo "Selección inválida"; return 1; }
  local idx=$((pick-1))
  (( idx >= 0 && idx < ${#sketches[@]} )) || { echo "Selección inválida"; return 1; }

  PIO_ACTIVE_SKETCH="sketches/$env/${sketches[$idx]}"
  save_config

  echo
  echo "$(color "32" "Sketch activo:") $PIO_ACTIVE_SKETCH (env $PIO_DEFAULT_ENV)"
}

invoke_pio_run() {
  ensure_platformio
  ensure_project
  sync_sketch_to_src

  ( cd "$ROOT_DIR" && pio_cmd run -e "$PIO_DEFAULT_ENV" "$@" )
}

do_build() {
  echo "$(color "32" "Compilando (PlatformIO)...")"
  invoke_pio_run
}

do_build_upload() {
  echo "$(color "32" "Compilando y cargando (PlatformIO)...")"
  invoke_pio_run -t upload
}

do_upload() {
  echo "$(color "32" "Cargando (PlatformIO)...")"
  echo "$(color "33" "Nota: PlatformIO compila si hace falta antes de cargar.")"
  invoke_pio_run -t upload
}

do_monitor() {
  ensure_platformio
  ensure_project
  echo "$(color "32" "Monitor serial (env $PIO_DEFAULT_ENV)...")"
  ( cd "$ROOT_DIR" && pio_cmd device monitor -e "$PIO_DEFAULT_ENV" )
}

main_menu() {
  load_config

  while true; do
    clear || true
    echo "$(color "36" "=== PLATFORMIO (ARDUINO / ESP32) - CONTENEDOR ===")"
    echo "Root        : $ROOT_DIR"
    echo "Env activo   : ${PIO_DEFAULT_ENV}"
    echo "Sketch activo: ${PIO_ACTIVE_SKETCH:-"(sin seleccionar)"}"
    echo
    echo "1) Seleccionar sketch activo"
    echo "2) Compilar"
    echo "3) Compilar y cargar"
    echo "4) Cargar (compila si hace falta)"
    echo "5) Monitor serial"
    echo "0) Salir"
    echo
    read -r -p "Selecciona una opción: " opt

    case "$opt" in
      1) do_select_sketch; pause_ok ;;
      2) do_build; pause_ok ;;
      3) do_build_upload; pause_ok ;;
      4) do_upload; pause_ok ;;
      5) do_monitor; pause_ok ;;
      0) exit 0 ;;
      *) echo "Opción inválida"; pause_ok ;;
    esac
  done
}

if ! main_menu; then
  die "Falló el menú PlatformIO."
fi

