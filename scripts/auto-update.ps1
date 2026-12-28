#Requires -Version 5.1
<#
.SYNOPSIS
    Actualiza el motor desde el repositorio si hay cambios y lo instala en todos los agentes.

.DESCRIPTION
    Se ejecuta al iniciar sesión mediante la tarea programada que registra
    scripts\install.ps1 (ClickUp-GlobalSkill-AutoUpdate).

    1. Consulta el repositorio (git fetch).
    2. Si hay cambios, los baja en avance rápido (fast-forward).
    3. Ejecuta scripts\update.ps1: actualiza todas las instalaciones registradas
       en state.json (todos los agentes).
    4. Deja el resultado en %USERPROFILE%\.config\clickup-global-skill\logs\auto-update.log

    Nunca acepta reglas nuevas por su cuenta: si el manifiesto de reglas cambió,
    la skill queda en lectura hasta que el usuario acepte. Nunca toca la configuración.

.PARAMETER RepoRoot
    Carpeta del repositorio. Por defecto, la carpeta padre de scripts\.

.PARAMETER DryRun
    Muestra qué haría sin escribir ni ejecutar la actualización.

.PARAMETER Json
    Devuelve el resultado como JSON por stdout.
#>

param(
    [string]$RepoRoot = '',
    [switch]$DryRun,
    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent $PSScriptRoot }
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)

$configRoot = Join-Path $env:USERPROFILE '.config\clickup-global-skill'
$configScript = Join-Path $RepoRoot 'dist\scripts\ClickUpConfig.ps1'
if (Test-Path -LiteralPath $configScript) {
    . $configScript
    $configRoot = Get-ClickUpConfigRoot
}

$logDir = Join-Path $configRoot 'logs'
$logFile = Join-Path $logDir 'auto-update.log'

function Write-AutoUpdateLog {
    param([string]$Message, [string]$Level = 'info')
    if ($DryRun) { return }
    try {
        if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $line = ('{0} [{1}] {2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Level, $Message)
        Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8
        $item = Get-Item -LiteralPath $logFile
        if ($item.Length -gt 524288) {
            $tail = @(Get-Content -LiteralPath $logFile -Tail 200)
            Set-Content -LiteralPath $logFile -Value $tail -Encoding UTF8
        }
    }
    catch { }
}

$result = [ordered]@{
    ok      = $true
    repo    = $RepoRoot
    changed = $false
    from    = ''
    to      = ''
    action  = 'none'
    message = ''
}

function Complete {
    param([string]$Message, [string]$Action = 'none', [bool]$Ok = $true)
    $result.message = $Message
    $result.action = $Action
    $result.ok = $Ok
    $level = if ($Ok) { 'info' } else { 'warn' }
    Write-AutoUpdateLog ('{0} (action={1}; changed={2}; versión {3} -> {4})' -f $Message, $Action, $result.changed, $result.from, $result.to) $level
    if ($Json) { $result | ConvertTo-Json -Compress } else { $Message }
    exit 0
}

$versionFile = Join-Path $RepoRoot 'VERSION'
if (Test-Path -LiteralPath $versionFile) {
    $result.from = [System.IO.File]::ReadAllText($versionFile, [System.Text.Encoding]::UTF8).Trim()
}

if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot '.git'))) {
    Complete ('El origen no es un repositorio git ({0}); no se actualiza automáticamente.' -f $RepoRoot) 'skip'
}

$gitCommand = Get-Command git -ErrorAction SilentlyContinue
if ($null -eq $gitCommand) {
    Complete 'No se encontró git en el PATH; no se puede consultar el repositorio.' 'skip' $false
}
$git = $gitCommand.Source

$branch = ''
try { $branch = [string](& $git -C $RepoRoot rev-parse --abbrev-ref HEAD 2>$null) } catch { $branch = '' }
if ($LASTEXITCODE -ne 0 -or -not $branch -or $branch -eq 'HEAD') {
    Complete 'El repositorio no está en una rama; no se actualiza automáticamente.' 'skip'
}

$local = ''
try { $local = [string](& $git -C $RepoRoot rev-parse HEAD 2>$null) } catch { $local = '' }

& $git -C $RepoRoot fetch --quiet origin 2>$null
if ($LASTEXITCODE -ne 0) {
    Complete 'No se pudo consultar el remoto (git fetch).' 'error' $false
}

$remote = ''
try { $remote = [string](& $git -C $RepoRoot rev-parse ('origin/{0}' -f $branch) 2>$null) } catch { $remote = '' }
if (-not $remote) {
    Complete ('No existe la rama remota origin/{0}.' -f $branch) 'error' $false
}
if ($remote -eq $local) {
    Complete 'Sin cambios en el repositorio.' 'none'
}

if ($DryRun) {
    $remoteVersion = ''
    try { $remoteVersion = [string](& $git -C $RepoRoot show ('origin/{0}:VERSION' -f $branch) 2>$null) } catch { $remoteVersion = '' }
    $result.to = $remoteVersion.Trim()
    $result.changed = $true
    Complete ('Hay cambios disponibles ({0} -> {1}).' -f $result.from, $result.to) 'would-update'
}

& $git -C $RepoRoot merge --ff-only ('origin/{0}' -f $branch) 2>$null
if ($LASTEXITCODE -ne 0) {
    Complete 'El repositorio local tiene cambios propios o divergió; no se actualiza automáticamente.' 'error' $false
}

$result.changed = $true
if (Test-Path -LiteralPath $versionFile) {
    $result.to = [System.IO.File]::ReadAllText($versionFile, [System.Text.Encoding]::UTF8).Trim()
}

$updateScript = Join-Path $RepoRoot 'scripts\update.ps1'
if (-not (Test-Path -LiteralPath $updateScript)) {
    Complete ('No se encontró scripts\update.ps1 en {0}.' -f $RepoRoot) 'error' $false
}

$updateOutput = @()
$updateCode = 1
try {
    $updateOutput = @(& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $updateScript -Json 2>$null)
    $updateCode = $LASTEXITCODE
}
catch {
    $updateCode = 1
    $updateOutput = @($_.Exception.Message)
}

$detail = ''
try {
    $summary = ($updateOutput -join '') | ConvertFrom-Json
    $detail = ('acciones={0}; retirados={1}; conflictos={2}; reglas_cambiadas={3}; doctor={4}' -f @($summary.actions).Count, @($summary.removed).Count, @($summary.conflicts).Count, [string]$summary.rules_changed, [string]$summary.doctor_code)
}
catch {
    $detail = ''
}

if ($updateCode -ne 0) {
    if ($detail) { Write-AutoUpdateLog ('update.ps1: ' + $detail) 'warn' }
    Complete ('Se bajaron los cambios ({0} -> {1}) pero la instalación terminó con código {2}.' -f $result.from, $result.to, $updateCode) 'update-failed' $false
}

Complete ('Actualizado: {0} -> {1}. Instalaciones actualizadas en todos los agentes.' -f $result.from, $result.to) 'updated'
