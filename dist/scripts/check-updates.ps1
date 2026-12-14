#Requires -Version 5.1
<#
.SYNOPSIS
    Compara la versión instalada con la versión remota del repositorio.

.DESCRIPTION
    Consulta VERSION en el repositorio remoto y avisa si hay una versión
    nueva. No actualiza nada. Guarda la fecha del chequeo en state.json para
    no repetirlo antes de 24 horas.

.PARAMETER Force
    Ignora el intervalo de 24 horas.

.PARAMETER RemoteVersion
    Versión remota explícita. Se usa para tests o para evitar la red.
#>

param(
    [switch]$Force,
    [string]$RemoteVersion = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$IntervalHours = 24

function Write-Result {
    param($Result, [int]$Code = 0)
    $Result | ConvertTo-Json -Compress
    exit $Code
}

function ConvertTo-GitHubSlug {
    param([string]$Value)

    $text = $Value.Trim()
    if ($text -match '^https?://github\.com/([^/]+)/([^/]+?)(\.git)?/?$') {
        return "$($Matches[1])/$($Matches[2])"
    }
    if ($text -match '^git@github\.com:([^/]+)/([^/]+?)(\.git)?$') {
        return "$($Matches[1])/$($Matches[2])"
    }
    return ''
}

$result = [ordered]@{
    ok                  = $false
    actual              = ''
    remota              = ''
    hay_actualizacion   = $false
    cambio_mayor        = $false
    renombre_requerido  = $false
    omitido             = $false
    revisado            = ''
    error               = ''
}

try {
    $manifestPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'MANIFEST.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) {
        throw 'No se encontró MANIFEST.json del motor.'
    }
    $manifest = ([System.IO.File]::ReadAllText($manifestPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
    $result.actual = [string]$manifest.version
    if (-not $result.actual) {
        throw 'El manifiesto no tiene versión.'
    }

    . (Join-Path $PSScriptRoot 'ClickUpConfig.ps1')
    $state = Get-ClickUpState
    if ($null -eq $state) {
        $result.omitido = $true
        $result.error = 'No existe state.json.'
        Write-Result $result 1
    }

    $setup = Get-Prop $state 'setup'
    if ($null -eq $setup -or (Get-Prop $setup 'completo' $false) -ne $true) {
        $result.omitido = $true
        $result.error = 'La configuración no está completa.'
        Write-Result $result 1
    }

    $motor = Get-Prop $state 'motor'
    $last = [string](Get-Prop $motor 'ultimo_chequeo' '')
    if ($last -and -not $Force) {
        try {
            $lastDate = [datetime]$last
            if (((Get-Date) - $lastDate).TotalHours -lt $IntervalHours) {
                $result.ok = $true
                $result.omitido = $true
                $result.revisado = $last
                Write-Result $result 0
            }
        }
        catch { }
    }

    $remote = $RemoteVersion
    if (-not $remote) {
        $repo = ''
        $motorRoot = Split-Path -Parent $PSScriptRoot
        foreach ($install in @(Get-Prop $state 'instalaciones' @())) {
            $target = [string](Get-Prop $install 'target_dir' '')
            if (-not $target) { continue }
            if ([System.IO.Path]::GetFullPath($target).TrimEnd('\') -eq [System.IO.Path]::GetFullPath($motorRoot).TrimEnd('\')) {
                $repo = [string](Get-Prop $install 'source_remote' '')
                break
            }
        }

        $slug = ConvertTo-GitHubSlug $repo
        if (-not $slug) {
            $repoFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'REPOSITORY'
            if (Test-Path -LiteralPath $repoFile) {
                $repo = ([System.IO.File]::ReadAllText($repoFile, [System.Text.Encoding]::UTF8)).Trim()
                $slug = ConvertTo-GitHubSlug $repo
            }
        }
        if (-not $slug) {
            throw "No hay un repositorio de GitHub configurado: $repo"
        }

        $url = "https://raw.githubusercontent.com/$slug/HEAD/VERSION"
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $response = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 5 `
            -Headers @{ 'User-Agent' = 'clickup-global-skill' }
        $remote = ([string]$response.Content).Trim()
    }

    $remote = $remote.Trim().TrimStart('v', 'V')
    if (-not $remote) {
        throw 'La versión remota está vacía.'
    }
    $result.remota = $remote

    try {
        $result.hay_actualizacion = ([version]$remote -gt [version]$result.actual)
        $actualParsed = [version]$result.actual
        $remoteParsed = [version]$remote
        $result.cambio_mayor = ($remoteParsed.Major -gt $actualParsed.Major)

        $skillFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'SKILL.md'
        $installedName = ''
        if (Test-Path -LiteralPath $skillFile) {
            $skillText = [System.IO.File]::ReadAllText($skillFile, [System.Text.Encoding]::UTF8)
            $nameMatch = [regex]::Match($skillText, '(?m)^name\s*:\s*(\S+)')
            if ($nameMatch.Success) { $installedName = $nameMatch.Groups[1].Value }
        }
        $result.renombre_requerido = ($result.cambio_mayor -or ($installedName -and $installedName -ne 'clickup-global-skill'))
    }
    catch {
        throw "Versión remota inválida: $remote"
    }

    $result.ok = $true
    $result.revisado = (Get-Date).ToString('o')

    if ($null -ne $motor) {
        $motor | Add-Member -NotePropertyName 'ultimo_chequeo' -NotePropertyValue $result.revisado -Force
        $motor | Add-Member -NotePropertyName 'version_remota' -NotePropertyValue $remote -Force
        Write-ClickUpJson -Path (Get-ClickUpConfigPath 'state.json') -Object $state
    }

    Write-Result $result 0
}
catch {
    $result.ok = $false
    $result.error = $_.Exception.Message
    $result.revisado = (Get-Date).ToString('o')

    try {
        . (Join-Path $PSScriptRoot 'ClickUpConfig.ps1')
        $state = Get-ClickUpState
        $motor = Get-Prop $state 'motor'
        if ($null -ne $motor) {
            $motor | Add-Member -NotePropertyName 'ultimo_chequeo' -NotePropertyValue $result.revisado -Force
            Write-ClickUpJson -Path (Get-ClickUpConfigPath 'state.json') -Object $state
        }
    }
    catch { }

    Write-Result $result 1
}
