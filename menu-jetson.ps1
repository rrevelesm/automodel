Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$OutputEncoding = [System.Text.UTF8Encoding]::new()
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()

$script:ConfigPath = (Join-Path $PSScriptRoot "menu-jetson.config.json")

$script:HostIP = "192.168.0.15"
$script:User   = "automodel"
$script:Port   = 22
$script:Key    = ""   # Ej: C:\Users\tuusuario\.ssh\id_rsa (vacío = sin -i)

# Sync local -> Jetson (destino fijo en la Jetson)
$script:LocalSyncDir  = (Join-Path $PSScriptRoot "Documentos\automodel")
$script:RemoteSyncDir = "~/Documentos/automodel"
$script:RemoteInstallScript = "install_docker_ros_noetic.sh"
$script:RemoteRealSenseScript = "install_realsense_noetic.sh"
$script:ContainerImageTag = "jetson-ros-noetic:ubuntu20.04"

# PlatformIO (local)
$script:PioDefaultEnv = "uno" # "uno" o "esp32dev"
$script:PioActiveSketch = ""  # ruta relativa desde el root del repo, ej: sketches\uno\hola_mundo.cpp

function Load-Config {
  if (-not (Test-Path -LiteralPath $script:ConfigPath)) { return }
  try {
    $cfg = Get-Content -LiteralPath $script:ConfigPath -Raw | ConvertFrom-Json
    if ($cfg.HostIP) { $script:HostIP = [string]$cfg.HostIP }
    if ($cfg.User) { $script:User = [string]$cfg.User }
    if ($cfg.Port) { $script:Port = [int]$cfg.Port }
    if ($null -ne $cfg.Key) { $script:Key = [string]$cfg.Key }
    if ($cfg.LocalSyncDir) { $script:LocalSyncDir = [string]$cfg.LocalSyncDir }
    if ($cfg.RemoteSyncDir) { $script:RemoteSyncDir = [string]$cfg.RemoteSyncDir }
    if ($cfg.PioDefaultEnv) { $script:PioDefaultEnv = [string]$cfg.PioDefaultEnv }
    if ($null -ne $cfg.PioActiveSketch) { $script:PioActiveSketch = [string]$cfg.PioActiveSketch }
  } catch {
    Write-Host "Aviso: no se pudo leer menu-jetson.config.json, se usaran valores por defecto." -ForegroundColor Yellow
  }

  # Evita rutas placeholder tipicas (ej. C:\Users\TU_USUARIO\...) que rompen ssh-keygen.
  if (Test-InvalidSshKeyPath -Path $script:Key) {
    $script:Key = ""
  }
}

function Save-Config {
  $cfg = [pscustomobject]@{
    HostIP       = $script:HostIP
    User         = $script:User
    Port         = $script:Port
    Key          = $script:Key
    LocalSyncDir = $script:LocalSyncDir
    RemoteSyncDir= $script:RemoteSyncDir
    PioDefaultEnv = $script:PioDefaultEnv
    PioActiveSketch = $script:PioActiveSketch
  }
  $json = $cfg | ConvertTo-Json -Depth 5
  Set-Content -LiteralPath $script:ConfigPath -Value $json -Encoding UTF8
}

function Pause-Ok {
  Write-Host ""
  Read-Host "Enter para continuar" | Out-Null
}

function Show-Config {
  Write-Host "Config actual:" -ForegroundColor Cyan
  Write-Host ("  Usuario : {0}" -f $script:User)
  Write-Host ("  Host    : {0}" -f $script:HostIP)
  Write-Host ("  Puerto  : {0}" -f $script:Port)
  Write-Host ("  Llave   : {0}" -f ($(if ($script:Key) { $script:Key } else { "(ninguna)" })))
  Write-Host ("  Local   : {0}" -f $script:LocalSyncDir)
  Write-Host ("  Remoto  : {0}" -f $script:RemoteSyncDir)
  Write-Host ("  PIO env : {0}" -f $script:PioDefaultEnv)
  Write-Host ("  Sketch  : {0}" -f ($(if ($script:PioActiveSketch) { $script:PioActiveSketch } else { "(sin seleccionar)" })))
}

function Get-RepoRoot {
  return $PSScriptRoot
}

function Ensure-PlatformIO {
  try {
    python -m platformio --version | Out-Null
  } catch {
    throw "PlatformIO no está disponible. Instálalo con: python -m pip install -U platformio"
  }
}

function Ensure-PioProject {
  $root = Get-RepoRoot
  $ini = Join-Path $root "platformio.ini"
  if (-not (Test-Path -LiteralPath $ini)) {
    throw "No encuentro platformio.ini en $root"
  }
}

function Ensure-SketchesFolders {
  $root = Get-RepoRoot
  $paths = @(
    (Join-Path $root "sketches"),
    (Join-Path $root "sketches\\uno"),
    (Join-Path $root "sketches\\esp32dev"),
    (Join-Path $root "src")
  )
  foreach ($p in $paths) {
    if (-not (Test-Path -LiteralPath $p)) {
      New-Item -ItemType Directory -Force -Path $p | Out-Null
    }
  }
}

function Resolve-SketchPath {
  param([Parameter(Mandatory=$true)][string]$relativePath)
  $root = Get-RepoRoot
  return (Join-Path $root $relativePath)
}

function Set-ActiveSketch {
  param(
    [Parameter(Mandatory=$true)][string]$envName,
    [Parameter(Mandatory=$true)][string]$relativeSketchPath
  )
  $script:PioDefaultEnv = $envName
  $script:PioActiveSketch = $relativeSketchPath
  Save-Config
}

function Ensure-ActiveSketchSelected {
  Ensure-SketchesFolders
  if (-not $script:PioActiveSketch) {
    $candidate = "sketches\\uno\\hola_mundo.cpp"
    $candidateAbs = Resolve-SketchPath $candidate
    if (Test-Path -LiteralPath $candidateAbs) {
      Set-ActiveSketch -envName "uno" -relativeSketchPath $candidate
    } else {
      throw "No hay sketch seleccionado. Usa 'Seleccionar sketch activo' en el menú PlatformIO."
    }
  }

  $abs = Resolve-SketchPath $script:PioActiveSketch
  if (-not (Test-Path -LiteralPath $abs)) {
    throw "El sketch seleccionado no existe: $($script:PioActiveSketch)"
  }
}

function Sync-ActiveSketchToSrc {
  Ensure-ActiveSketchSelected
  $root = Get-RepoRoot
  $srcMain = Join-Path $root "src\\main.cpp"
  $sketchAbs = Resolve-SketchPath $script:PioActiveSketch

  $content = Get-Content -LiteralPath $sketchAbs -Raw
  Set-Content -LiteralPath $srcMain -Value $content -Encoding UTF8
}

function List-SketchesForEnv {
  param([Parameter(Mandatory=$true)][string]$envName)
  $root = Get-RepoRoot
  $dir = Join-Path $root ("sketches\\{0}" -f $envName)
  if (-not (Test-Path -LiteralPath $dir)) { return @() }
  return @(Get-ChildItem -LiteralPath $dir -File -Filter "*.cpp" | Sort-Object Name)
}

function Prompt-SelectEnv {
  Write-Host ""
  Write-Host "Entornos disponibles:" -ForegroundColor Cyan
  Write-Host "1) uno (Arduino UNO)"
  Write-Host "2) esp32dev (ESP32 Dev Module)"
  Write-Host ""
  $v = Read-Host ("Selecciona entorno (Enter = {0})" -f $script:PioDefaultEnv)
  if (-not $v) { return $script:PioDefaultEnv }
  switch ($v) {
    "1" { return "uno" }
    "2" { return "esp32dev" }
    "uno" { return "uno" }
    "esp32dev" { return "esp32dev" }
    default { throw "Entorno inválido." }
  }
}

function Do-PioSelectSketch {
  Clear-Host
  Ensure-PlatformIO
  Ensure-PioProject
  Ensure-SketchesFolders

  $envName = Prompt-SelectEnv
  $files = List-SketchesForEnv -envName $envName
  if ($files.Count -eq 0) {
    throw "No hay sketches en sketches\\$envName. Usa 'Crear sketch nuevo' primero."
  }

  Write-Host ""
  Write-Host ("Sketche(s) en sketches\\{0}:" -f $envName) -ForegroundColor Cyan
  for ($i = 0; $i -lt $files.Count; $i++) {
    Write-Host ("{0}) {1}" -f ($i + 1), $files[$i].Name)
  }
  Write-Host ""
  $pick = Read-Host "Selecciona un número"
  if (-not ($pick -as [int])) { throw "Selección inválida." }
  $idx = [int]$pick - 1
  if ($idx -lt 0 -or $idx -ge $files.Count) { throw "Selección inválida." }

  $rel = Join-Path ("sketches\\{0}" -f $envName) $files[$idx].Name
  Set-ActiveSketch -envName $envName -relativeSketchPath $rel

  Write-Host ""
  Write-Host ("Sketch activo: {0} (env {1})" -f $script:PioActiveSketch, $script:PioDefaultEnv) -ForegroundColor Green
  Pause-Ok
}

function New-SketchTemplate {
  param([Parameter(Mandatory=$true)][string]$envName, [Parameter(Mandatory=$true)][string]$title)

  if ($envName -eq "uno") {
    return @"
#include <Arduino.h>

void setup()
{
  pinMode(LED_BUILTIN, OUTPUT);
  Serial.begin(115200);
  delay(200);
  Serial.println("$title");
}

void loop()
{
  digitalWrite(LED_BUILTIN, HIGH);
  Serial.println("LED ON");
  delay(500);
  digitalWrite(LED_BUILTIN, LOW);
  Serial.println("LED OFF");
  delay(500);
}
"@
  }

  # ESP32
  return @"
#include <Arduino.h>

static uint8_t builtinLedPin()
{
#if defined(LED_BUILTIN)
  return LED_BUILTIN;
#else
  return 2; // común en muchas dev boards ESP32
#endif
}

void setup()
{
  pinMode(builtinLedPin(), OUTPUT);
  Serial.begin(115200);
  delay(200);
  Serial.println("$title");
}

void loop()
{
  digitalWrite(builtinLedPin(), HIGH);
  Serial.println("LED ON");
  delay(300);
  digitalWrite(builtinLedPin(), LOW);
  Serial.println("LED OFF");
  delay(300);
}
"@
}

function Do-PioCreateSketch {
  Clear-Host
  Ensure-PlatformIO
  Ensure-PioProject
  Ensure-SketchesFolders

  $envName = Prompt-SelectEnv
  Write-Host ""
  $name = Read-Host "Nombre del sketch (sin extensión, ej: blink_serial)"
  if (-not $name) { throw "Nombre vacío." }
  if ($name -match '[\\/:*?"<>| ]') { throw "Nombre inválido (sin espacios ni caracteres especiales)." }

  $root = Get-RepoRoot
  $targetDir = Join-Path $root ("sketches\\{0}" -f $envName)
  $targetFile = Join-Path $targetDir ("{0}.cpp" -f $name)
  if (Test-Path -LiteralPath $targetFile) { throw "Ya existe: sketches\\$envName\\$name.cpp" }

  $title = ("Hola mundo ({0}) - {1}" -f $envName, $name)
  $content = New-SketchTemplate -envName $envName -title $title
  Set-Content -LiteralPath $targetFile -Value $content -Encoding UTF8

  $rel = Join-Path ("sketches\\{0}" -f $envName) ("{0}.cpp" -f $name)
  Set-ActiveSketch -envName $envName -relativeSketchPath $rel

  Write-Host ""
  Write-Host ("Creado y seleccionado: {0} (env {1})" -f $script:PioActiveSketch, $script:PioDefaultEnv) -ForegroundColor Green
  Pause-Ok
}

function Invoke-Pio {
  param(
    [Parameter(Mandatory=$true)][string]$envName,
    [string[]]$extraArgs = @()
  )

  Ensure-PlatformIO
  Ensure-PioProject
  Sync-ActiveSketchToSrc

  $root = Get-RepoRoot
  Push-Location $root
  try {
    python -m platformio run -e $envName @extraArgs
  } finally {
    Pop-Location
  }
}

function Do-PioBuild {
  Clear-Host
  Write-Host "Compilando (PlatformIO)..." -ForegroundColor Green
  Ensure-ActiveSketchSelected
  Invoke-Pio -envName $script:PioDefaultEnv -extraArgs @()
  Pause-Ok
}

function Do-PioBuildUpload {
  Clear-Host
  Write-Host "Compilando y cargando (PlatformIO)..." -ForegroundColor Green
  Ensure-ActiveSketchSelected
  Invoke-Pio -envName $script:PioDefaultEnv -extraArgs @("-t", "upload")
  Pause-Ok
}

function Do-PioUploadOnly {
  Clear-Host
  Write-Host "Cargando (PlatformIO)..." -ForegroundColor Green
  Write-Host "Nota: PlatformIO compila si hace falta antes de cargar." -ForegroundColor Yellow
  Ensure-ActiveSketchSelected
  Invoke-Pio -envName $script:PioDefaultEnv -extraArgs @("-t", "upload")
  Pause-Ok
}

function Do-PioMonitor {
  Clear-Host
  Ensure-PlatformIO
  Ensure-PioProject
  Write-Host ("Monitor serial (env {0})..." -f $script:PioDefaultEnv) -ForegroundColor Green
  $root = Get-RepoRoot
  Push-Location $root
  try {
    python -m platformio device monitor -e $script:PioDefaultEnv
  } finally {
    Pop-Location
  }
  Pause-Ok
}

function Do-PioMenu {
  while ($true) {
    Clear-Host
    Write-Host "=== PLATFORMIO (ARDUINO / ESP32) ===" -ForegroundColor Cyan
    Write-Host ("Env activo   : {0}" -f $script:PioDefaultEnv)
    Write-Host ("Sketch activo: {0}" -f ($(if ($script:PioActiveSketch) { $script:PioActiveSketch } else { "(sin seleccionar)" })))
    Write-Host ""
    Write-Host "1) Seleccionar sketch activo"
    Write-Host "2) Crear sketch nuevo (y seleccionarlo)"
    Write-Host "3) Compilar"
    Write-Host "4) Compilar y cargar"
    Write-Host "5) Cargar (compila si hace falta)"
    Write-Host "6) Monitor serial"
    Write-Host "0) Volver"
    Write-Host ""
    $opt = Read-Host "Selecciona una opción"

    try {
      switch ($opt) {
        "1" { Do-PioSelectSketch }
        "2" { Do-PioCreateSketch }
        "3" { Do-PioBuild }
        "4" { Do-PioBuildUpload }
        "5" { Do-PioUploadOnly }
        "6" { Do-PioMonitor }
        "0" { return }
        default { Write-Host "Opción inválida." -ForegroundColor Red; Pause-Ok }
      }
    } catch {
      Write-Host ""
      Write-Host ("Error: {0}" -f $_.Exception.Message) -ForegroundColor Red
      Pause-Ok
    }
  }
}

function Build-SshArgs {
  param([switch]$Tty)
  $argList = @()
  if ($Tty) { $argList += "-t" }
  if ($script:Port -and $script:Port -ne 22) { $argList += @("-p", "$script:Port") }
  if ($script:Key) { $argList += @("-i", "$script:Key") }
  $argList += @("$($script:User)@$($script:HostIP)")
  return ,$argList
}

function Build-ScpArgs {
  $argList = @()
  if ($script:Port -and $script:Port -ne 22) { $argList += @("-P", "$script:Port") }
  if ($script:Key) { $argList += @("-i", "$script:Key") }
  return ,$argList
}

function Ensure-LocalSyncDir {
  if (-not (Test-Path -LiteralPath $script:LocalSyncDir)) {
    throw "No existe la carpeta local para sincronizar: $($script:LocalSyncDir)"
  }
}

function Test-InvalidSshKeyPath {
  param([string]$Path)
  if (-not $Path) { return $true }
  if ($Path -match '(?i)TU_USUARIO') { return $true }
  if ($Path -match '(?i)YOURUSERNAME') { return $true }
  if ($Path -match '(?i)CHANGE_ME') { return $true }
  return $false
}

function Ensure-SshDir {
  $sshDir = Join-Path $env:USERPROFILE ".ssh"
  if (-not (Test-Path -LiteralPath $sshDir)) {
    New-Item -ItemType Directory -Path $sshDir | Out-Null
  }
}

function Ensure-SshReady {
  # Si no hay llave configurada, la crea/instala automáticamente para evitar contraseñas repetidas.
  if (Test-InvalidSshKeyPath -Path $script:Key) { $script:Key = "" }

  $pub = ""
  if ($script:Key) { $pub = "$($script:Key).pub" }
  if (-not $script:Key -or -not (Test-Path -LiteralPath $script:Key) -or -not $pub -or -not (Test-Path -LiteralPath $pub)) {
    Write-Host ""
    Write-Host "No hay llave SSH valida. La voy a crear/instalar ahora para que no te pida contraseña cada rato." -ForegroundColor Yellow
    Pause-Ok
    Do-SetupSshKey
  }
}

function Do-SyncFiles {
  Clear-Host
  Show-Config
  Write-Host ""
  Ensure-LocalSyncDir
  Ensure-SshReady

  Write-Host "Creando carpeta remota si no existe..." -ForegroundColor Green
  $sshArgs = Build-SshArgs
  ssh @sshArgs "mkdir -p $($script:RemoteSyncDir)"

  Write-Host "Sincronizando archivos (scp -r)..." -ForegroundColor Green
  $scpArgs = Build-ScpArgs
  $dst = "$($script:User)@$($script:HostIP):$($script:RemoteSyncDir)/"

  # PowerShell NO expande globs al llamar programas externos, por eso scp
  # con "ruta\*" recibe literalmente el asterisco y no transfiere nada.
  # Enumeramos con Get-ChildItem y copiamos cada elemento explícitamente.
  $items = @(Get-ChildItem -LiteralPath $script:LocalSyncDir)
  if ($items.Count -eq 0) {
    Write-Host "Carpeta local vacía: $($script:LocalSyncDir)" -ForegroundColor Yellow
  } else {
    foreach ($item in $items) {
      Write-Host ("  -> {0}" -f $item.Name)
      scp @scpArgs -r $item.FullName $dst
    }
    Write-Host ("Total: {0} elemento(s) enviado(s)." -f $items.Count) -ForegroundColor Green
  }

  Write-Host "Normalizando fin de línea (LF) en scripts .sh remotos..." -ForegroundColor Green
  ssh @sshArgs "find $($script:RemoteSyncDir) -maxdepth 1 -type f -name '*.sh' -exec sed -i 's/\r$//' {} \;"

  Write-Host "Sync OK." -ForegroundColor Green
  Pause-Ok
}

function Do-RunInstaller {
  Clear-Host
  Show-Config
  Write-Host ""
  Ensure-LocalSyncDir
  Ensure-SshReady

  Write-Host "1) Subir archivos (sync) y ejecutar instalador" -ForegroundColor Cyan
  Write-Host "2) Solo ejecutar instalador (sin sync)"
  Write-Host ""
  $sub = Read-Host "Selecciona una opción"

  if ($sub -eq "1") {
    Do-SyncFiles
  }

  Write-Host "Ejecutando instalador en la Jetson..." -ForegroundColor Green
  $sshArgs = Build-SshArgs -Tty
  $remoteScriptPath = "$($script:RemoteSyncDir)/$($script:RemoteInstallScript)"
  $remoteScriptPathAbs = $remoteScriptPath -replace '^~', "/home/$($script:User)"
  ssh @sshArgs "chmod +x '$remoteScriptPathAbs' && bash '$remoteScriptPathAbs'"
  Pause-Ok
}

function Do-InstallRealSense {
  Clear-Host
  Show-Config
  Write-Host ""
  Ensure-LocalSyncDir
  Ensure-SshReady

  Write-Host "1) Subir archivos (sync) y ejecutar instalador RealSense (SDK + wrapper ROS)" -ForegroundColor Cyan
  Write-Host "2) Solo ejecutar instalador RealSense (sin sync)"
  Write-Host ""
  $sub = Read-Host "Selecciona una opción"

  if ($sub -eq "1") {
    Do-SyncFiles
  }

  $sshArgs = Build-SshArgs -Tty
  $remoteScriptPath = "$($script:RemoteSyncDir)/$($script:RemoteRealSenseScript)"
  $remoteScriptPathAbs = $remoteScriptPath -replace '^~', "/home/$($script:User)"
  $remoteScriptsDirAbs = $script:RemoteSyncDir -replace '^~', "/home/$($script:User)"

  Write-Host "Ejecutando instalador RealSense dentro de un contenedor..." -ForegroundColor Green

  # Comando en una sola linea para evitar CRLF/quoting raro por SSH.
  # Asume que el usuario ya puede ejecutar docker (grupo docker). Si no, corre primero el instalador Docker (opcion 6) y re-login.
  $remoteCmd = "set -euo pipefail; sed -i 's/\r$//' `"$remoteScriptPathAbs`"; chmod +x `"$remoteScriptPathAbs`"; docker run --rm -t --net=host --ipc=host --pid=host --privileged -v /dev/bus/usb:/dev/bus/usb -v `$HOME/ws:/ws -w /ws -v `"$remoteScriptsDirAbs`":/host_scripts:ro '$($script:ContainerImageTag)' bash -lc '/host_scripts/$($script:RemoteRealSenseScript)'"
  ssh @sshArgs $remoteCmd

  Pause-Ok
}

function Do-SshConnect {
  Clear-Host
  Show-Config
  Write-Host ""
  Write-Host "Abriendo SSH..." -ForegroundColor Green
  $sshArgs = Build-SshArgs
  ssh @sshArgs
  Pause-Ok
}

function Do-Ping {
  Clear-Host
  Write-Host "Ping a $script:HostIP ..." -ForegroundColor Green
  ping $script:HostIP
  Pause-Ok
}

function Do-RemoveKnownHost {
  Clear-Host
  Write-Host "Eliminando entrada de known_hosts para $script:HostIP ..." -ForegroundColor Yellow
  ssh-keygen -R $script:HostIP
  Pause-Ok
}

function Do-EditConfig {
  Clear-Host
  Show-Config
  Write-Host ""

  $v = Read-Host "Nuevo host/IP (Enter para mantener: $script:HostIP)"
  if ($v) { $script:HostIP = $v }

  $v = Read-Host "Nuevo usuario (Enter para mantener: $script:User)"
  if ($v) { $script:User = $v }

  $v = Read-Host "Nuevo puerto (Enter para mantener: $script:Port)"
  if ($v) {
    if ($v -as [int]) { $script:Port = [int]$v } else { Write-Host "Puerto inválido, se mantiene." -ForegroundColor Red }
  }

  $v = Read-Host "Ruta a llave privada -i (Enter para mantener / '-' para quitar)"
  if ($v -eq "-") { $script:Key = "" }
  elseif ($v) { $script:Key = $v }

  Save-Config
  Pause-Ok
}

function Do-SetupSshKey {
  Clear-Host
  Show-Config
  Write-Host ""

  $defaultKey = Join-Path $env:USERPROFILE ".ssh\jetson_ed25519"
  if (Test-InvalidSshKeyPath -Path $script:Key) { $script:Key = "" }
  if (-not $script:Key) { $script:Key = $defaultKey }

  $v = Read-Host "Ruta a llave a usar/crear (Enter = $script:Key)"
  if ($v) { $script:Key = $v }
  if (Test-InvalidSshKeyPath -Path $script:Key) {
    Write-Host "Ruta invalida (placeholder). Se usara la por defecto: $defaultKey" -ForegroundColor Yellow
    $script:Key = $defaultKey
  }

  Ensure-SshDir

  $pub = "$($script:Key).pub"
  if (-not (Test-Path -LiteralPath $script:Key)) {
    Write-Host "Creando llave nueva..." -ForegroundColor Green
    ssh-keygen -t ed25519 -a 64 -f $script:Key
  }
  if (-not (Test-Path -LiteralPath $pub)) {
    throw "No existe la llave publica: $pub"
  }

  Write-Host "Instalando llave en la Jetson (te pedira la contrasena UNA vez)..." -ForegroundColor Green
  $target = "$($script:User)@$($script:HostIP)"
  $portArgs = @()
  if ($script:Port -and $script:Port -ne 22) { $portArgs += @("-p", "$script:Port") }

  $pubContent = Get-Content -LiteralPath $pub -Raw
  $cmd = "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys"
  $pubContent | ssh @portArgs $target $cmd

  Write-Host "Probando login sin contrasena..." -ForegroundColor Green
  $sshArgs = Build-SshArgs
  ssh @sshArgs "echo OK"

  Save-Config
  Write-Host "Listo. La opcion Sync ya no deberia pedir contrasena." -ForegroundColor Green
  Pause-Ok
}

function Do-SetupAutodocker {
  Clear-Host
  Show-Config
  Write-Host ""
  Write-Host "Configurando auto-docker en ~/.bashrc de la Jetson..." -ForegroundColor Green
  Ensure-SshReady
  $sshArgs = Build-SshArgs -Tty
  $scriptPath = "$($script:RemoteSyncDir)/setup_host_jetson.sh" -replace '^~', "/home/$($script:User)"
  ssh @sshArgs "bash '$scriptPath'"
  Pause-Ok
}

Load-Config

while ($true) {
  Clear-Host
  Write-Host "=== MENU JETSON SSH ===" -ForegroundColor Cyan
  Show-Config
  Write-Host ""
  Write-Host "1) Conectarme por SSH"
  Write-Host "2) Ping al host"
  Write-Host "3) Limpiar known_hosts (ssh-keygen -R)"
  Write-Host "4) Editar configuracion (host/usuario/puerto/llave)"
  Write-Host "5) Sync archivos -> ~/Documentos/automodel"
  Write-Host "6) Ejecutar instalador (Docker + ROS Noetic)"
  Write-Host "7) Configurar llave SSH (sin contrasena)"
  Write-Host "8) Instalar Intel RealSense (SDK + wrapper ROS Noetic)"
  Write-Host "9) PlatformIO (Arduino/ESP32)"
  Write-Host "10) Configurar auto-docker en ~/.bashrc de la Jetson"
  Write-Host "0) Salir"
  Write-Host ""
  $opt = Read-Host "Selecciona una opción"

  try {
    switch ($opt) {
      "1" { Do-SshConnect }
      "2" { Do-Ping }
      "3" { Do-RemoveKnownHost }
      "4" { Do-EditConfig }
      "5" { Do-SyncFiles }
      "6" { Do-RunInstaller }
      "7" { Do-SetupSshKey }
      "8" { Do-InstallRealSense }
      "9" { Do-PioMenu }
      "10" { Do-SetupAutodocker }
      "0" { break }
      default { Write-Host "Opción inválida." -ForegroundColor Red; Pause-Ok }
    }
  } catch {
    Write-Host ""
    Write-Host ("Error: {0}" -f $_.Exception.Message) -ForegroundColor Red
    Pause-Ok
  }
}

