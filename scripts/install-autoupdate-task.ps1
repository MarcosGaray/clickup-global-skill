#Requires -Version 5.1
<#
.SYNOPSIS
    Registra la tarea programada que actualiza la skill al iniciar sesión.

.DESCRIPTION
    Crea el lanzador silencioso <config>\auto-update.vbs y la tarea programada
    ClickUp-GlobalSkill-AutoUpdate (al iniciar sesión del usuario actual).
    La tarea ejecuta scripts\auto-update.ps1: consulta el repositorio, baja los
    cambios y los instala en todos los agentes registrados en state.json.
    Es idempotente: se puede volver a ejecutar y reemplaza la tarea existente.
    Con -Unregister borra la tarea y el lanzador.

.PARAMETER RepoRoot
    Carpeta del repositorio. Por defecto, la carpeta padre de scripts\.

.PARAMETER TaskName
    Nombre de la tarea programada. Por defecto ClickUp-GlobalSkill-AutoUpdate.

.PARAMETER Unregister
    Elimina la tarea programada y el lanzador silencioso.

.PARAMETER Json
    Devuelve el resultado como JSON por stdout.
#>

param(
    [string]$RepoRoot = '',
    [string]$TaskName = 'ClickUp-GlobalSkill-AutoUpdate',
    [switch]$Unregister,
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

$vbsPath = Join-Path $configRoot 'auto-update.vbs'
$autoUpdate = Join-Path $RepoRoot 'scripts\auto-update.ps1'
$result = [ordered]@{ ok = $true; task = $TaskName; launcher = $vbsPath; script = $autoUpdate; action = '' }

if ($Unregister) {
    try {
        $existing = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        if ($null -ne $existing) { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop }
        $result.action = 'unregistered'
    }
    catch {
        & schtasks.exe /Delete /TN $TaskName /F 2>$null | Out-Null
        $result.action = 'unregistered'
    }
    if (Test-Path -LiteralPath $vbsPath) { Remove-Item -LiteralPath $vbsPath -Force -ErrorAction SilentlyContinue }
    if ($Json) { $result | ConvertTo-Json -Compress } else { 'Actualización automática eliminada.' }
    exit 0
}

if (-not (Test-Path -LiteralPath $autoUpdate)) {
    throw ("Falta {0}. No se registra la tarea." -f $autoUpdate)
}
if (-not (Test-Path -LiteralPath $configRoot)) {
    New-Item -ItemType Directory -Path $configRoot -Force | Out-Null
}

$vbsLines = @(
    ("' Lanzador silencioso de scripts\auto-update.ps1 (tarea {0})." -f $TaskName),
    'Dim sh, cmd',
    'Set sh = CreateObject("WScript.Shell")',
    ('cmd = "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File ""' + $autoUpdate + '"""'),
    'sh.Run cmd, 0, True'
)
[System.IO.File]::WriteAllText($vbsPath, ($vbsLines -join "`r`n") + "`r`n", [System.Text.Encoding]::ASCII)

$action = $null
$trigger = $null
$settings = $null
$registered = $false
try {
    $action = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('//B //Nologo "' + $vbsPath + '"')
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User (($env:USERDOMAIN) + '\' + $env:USERNAME)
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Description 'Actualiza clickup-global-skill al iniciar sesión: consulta el repositorio, baja los cambios y los instala en todos los agentes.' -Force -ErrorAction Stop | Out-Null
    $registered = $true
}
catch {
    $registered = $false
}

if (-not $registered) {
    $tr = 'wscript.exe //B //Nologo "' + $vbsPath + '"'
    & schtasks.exe /Create /SC ONLOGON /TN $TaskName /TR $tr /F | Out-Null
    if ($LASTEXITCODE -ne 0) { throw ('No se pudo registrar la tarea programada ' + $TaskName + '.') }
}

$result.action = 'registered'
if ($Json) { $result | ConvertTo-Json -Compress } else { ('Actualización automática registrada: tarea {0} (al iniciar sesión).' -f $TaskName) }
exit 0
