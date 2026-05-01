# PlatformIO (ESP32 / Arduino) en este directorio

## Requisitos

- Python ya instalado (en tu caso funciona con `python -m pip`).
- PlatformIO Core (CLI) ya instalado.

## Verificar instalación

```powershell
python -m platformio --version
```

## Compilar

- ESP32:

```powershell
cd D:\Repositorios_Git\automodel
python -m platformio run -e esp32dev
```

- Arduino UNO:

```powershell
cd D:\Repositorios_Git\automodel
python -m platformio run -e uno
```

## Subir al microcontrolador

Conecta la placa por USB y ejecuta:

- ESP32:

```powershell
cd D:\Repositorios_Git\automodel
python -m platformio run -e esp32dev -t upload
```

- UNO:

```powershell
cd D:\Repositorios_Git\automodel
python -m platformio run -e uno -t upload
```

## Monitor serial

```powershell
cd D:\Repositorios_Git\automodel
python -m platformio device monitor -e esp32dev
```

Si necesitas forzar un puerto (por ejemplo `COM5`), agrega en `platformio.ini`:

```ini
upload_port = COM5
monitor_port = COM5
```

