#Requires -Version 5.1
<#
.SYNOPSIS
    Instala el motor de clickup-global-skill.

.DESCRIPTION
    Copia dist/ al directorio de instalación y crea la configuración local si
    no existe. Nunca sobrescribe configuración existente.

.PARAMETER TargetDir
    Directorio de instalación del motor. Si se omite, usa opencode por
    compatibilidad. Para otro agente, pasar la carpeta global de skills.

.PARAMETER AgentName
    Nombre del agente que se registra en state.instalaciones.

.PARAMETER SourceRepo
    Carpeta del repositorio desde la que se instala. Se registra para que la
    configuración inicial pueda trackear el remoto.

.PARAMETER Force
    Reinstala el motor aunque ya exista. No toca la configuración.

.PARAMETER SkipAutoUpdateTask
    No registra la tarea programada de actualización automática al iniciar sesión.
    Se usa en las pruebas.
#>

param(
    [string]$TargetDir = (Join-Path $env:USERPROFILE '.config\opencode\skill\clickup-global-skill'),
    [string]$AgentName = 'opencode',
    [string]$SourceRepo = '',
    [switch]$Force,
    [switch]$SkipAutoUpdateTask
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $repoRoot 'dist'
$manifestPath = Join-Path $dist 'MANIFEST.json'

if (-not $SourceRepo) { $SourceRepo = $repoRoot }
$sourceRemote = ''
try {
    $gitCommand = Get-Command git -ErrorAction SilentlyContinue
    if ($null -ne $gitCommand) {
        $sourceRemote = [string](& $gitCommand.Source -C $SourceRepo remote get-url origin 2>$null)
        if ($LASTEXITCODE -ne 0) { $sourceRemote = '' }
    }
}
catch {
    $sourceRemote = ''
}

if (-not (Test-Path -LiteralPath $manifestPath)) {
    throw 'Falta dist/MANIFEST.json. Ejecutá scripts\build-manifest.ps1 antes de instalar.'
}

$version = [System.IO.File]::ReadAllText((Join-Path $repoRoot 'VERSION'), [System.Text.Encoding]::UTF8).Trim()

if ((Test-Path -LiteralPath $TargetDir) -and -not $Force) {
    $existing = @(Get-ChildItem -LiteralPath $TargetDir -Force -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
        throw "Ya hay una instalación en $TargetDir. Usá scripts\update.ps1 para actualizar, o -Force para reinstalar."
    }
}

if (-not (Test-Path -LiteralPath $TargetDir)) {
    New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
}

Copy-Item -Path (Join-Path $dist '*') -Destination $TargetDir -Recurse -Force

. (Join-Path $dist 'scripts\ClickUpConfig.ps1')
$configRoot = New-ClickUpConfig
Set-ClickUpInstallation -AgentName $AgentName -TargetDir $TargetDir -Version $version -SourceRepo $SourceRepo -SourceRemote $sourceRemote

$autoUpdateTask = Join-Path $PSScriptRoot 'install-autoupdate-task.ps1'
if (-not $SkipAutoUpdateTask -and (Test-Path -LiteralPath $autoUpdateTask)) {
    try {
        & $autoUpdateTask -RepoRoot $repoRoot | Out-Null
        Write-Host 'Actualización automática: tarea programada al iniciar sesión registrada.' -ForegroundColor Green
    }
    catch {
        Write-Host ('Aviso: no se pudo registrar la actualización automática: ' + $_.Exception.Message) -ForegroundColor Yellow
    }
}

Write-Host ''
Write-Host ("Motor instalado: {0}" -f $TargetDir) -ForegroundColor Green
Write-Host ("Versión:         {0}" -f $version)
Write-Host ("Configuración:   {0}" -f $configRoot)
Write-Host ''
Write-Host 'Siguiente paso: pedile a tu agente que ejecute workflows/setup-interview.md.'
Write-Host 'Hasta completar la entrevista, la skill no escribe nada.'
