#Requires -Version 5.1
<#
.SYNOPSIS
    Asegura que Git esté disponible.

.DESCRIPTION
    Si Git ya está instalado, devuelve su ruta. Si falta, intenta instalarlo
    con winget y, si no puede, descarga MinGit portable en el perfil del
    usuario. Nunca pregunta. Devuelve JSON.

.PARAMETER CheckOnly
    Solo detecta. No instala nada.
#>

param(
    [switch]$CheckOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'

function Update-ProcessPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $parts = @()
    if ($machine) { $parts += $machine }
    if ($user) { $parts += $user }
    if ($parts.Count -gt 0) {
        $env:Path = ($parts -join ';')
    }
}

function Add-UserPath {
    param([Parameter(Mandatory = $true)][string]$Directory)

    $current = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not $current) { $current = '' }
    $items = @($current -split ';' | Where-Object { $_ })
    if ($items -notcontains $Directory) {
        $items += $Directory
        try {
            [Environment]::SetEnvironmentVariable('Path', ($items -join ';'), 'User')
        }
        catch { }
    }
    Update-ProcessPath
}

function Get-ExistingGit {
    $command = Get-Command git -ErrorAction SilentlyContinue
    if ($null -ne $command) {
        return $command.Source
    }

    $candidates = New-Object System.Collections.ArrayList
    if ($env:ProgramFiles) {
        [void]$candidates.Add((Join-Path $env:ProgramFiles 'Git\cmd\git.exe'))
    }
    $programFilesX86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    if ($programFilesX86) {
        [void]$candidates.Add((Join-Path $programFilesX86 'Git\cmd\git.exe'))
    }
    if ($env:LOCALAPPDATA) {
        [void]$candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Git\cmd\git.exe'))
        [void]$candidates.Add((Join-Path $env:LOCALAPPDATA 'clickup-global-skill\git\cmd\git.exe'))
        [void]$candidates.Add((Join-Path $env:LOCALAPPDATA 'clickup-noc\git\cmd\git.exe'))
    }

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }
    return $null
}

function Install-WithWinget {
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($null -eq $winget) { return $false }

    $arguments = @(
        'install', '--id', 'Git.Git', '-e', '--source', 'winget',
        '--silent', '--accept-package-agreements', '--accept-source-agreements',
        '--disable-interactivity'
    )

    try {
        & $winget.Source @arguments 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) {
            $arguments = @(
                'install', '--id', 'Git.Git', '-e', '--source', 'winget',
                '--silent', '--accept-package-agreements', '--accept-source-agreements'
            )
            & $winget.Source @arguments 2>$null | Out-Null
        }
        Update-ProcessPath
        return ($null -ne (Get-ExistingGit))
    }
    catch {
        return $false
    }
}

function Install-MinGit {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $destination = Join-Path $env:LOCALAPPDATA 'clickup-global-skill\git'
    $gitExe = Join-Path $destination 'cmd\git.exe'
    if (Test-Path -LiteralPath $gitExe) {
        Add-UserPath (Join-Path $destination 'cmd')
        return $gitExe
    }

    $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/git-for-windows/git/releases/latest' `
        -Headers @{ 'User-Agent' = 'clickup-global-skill' } -TimeoutSec 30 -ErrorAction Stop
    $asset = @($release.assets | Where-Object {
            $_.name -match '^MinGit-.*-64-bit\.zip$' -and $_.name -notmatch 'busybox'
        })[0]
    if ($null -eq $asset) {
        throw 'No se encontró el paquete MinGit para descargar.'
    }

    $zip = Join-Path $env:TEMP ('clickup-global-skill-mingit-' + [guid]::NewGuid().ToString('N') + '.zip')
    try {
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing `
            -Headers @{ 'User-Agent' = 'clickup-global-skill' } -TimeoutSec 120 -ErrorAction Stop
        if (Test-Path -LiteralPath $destination) {
            Remove-Item -LiteralPath $destination -Recurse -Force
        }
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        Expand-Archive -LiteralPath $zip -DestinationPath $destination -Force
    }
    finally {
        if (Test-Path -LiteralPath $zip) {
            Remove-Item -LiteralPath $zip -Force
        }
    }

    if (-not (Test-Path -LiteralPath $gitExe)) {
        throw 'MinGit se descargó pero no se encontró cmd\git.exe.'
    }
    Add-UserPath (Join-Path $destination 'cmd')
    return $gitExe
}

$result = [ordered]@{
    ok        = $false
    path      = ''
    version   = ''
    method    = 'none'
    installed = $false
    error     = ''
}

try {
    $git = Get-ExistingGit
    if ($git) {
        $result.ok = $true
        $result.path = $git
        $result.method = 'existente'
        try { $result.version = [string](& $git --version 2>$null) } catch { }
        $result | ConvertTo-Json -Compress
        exit 0
    }

    if ($CheckOnly) {
        $result.error = 'Git no está instalado.'
        $result | ConvertTo-Json -Compress
        exit 1
    }

    if (Install-WithWinget) {
        $git = Get-ExistingGit
        if ($git) {
            $result.ok = $true
            $result.path = $git
            $result.method = 'winget'
            $result.installed = $true
            try { $result.version = [string](& $git --version 2>$null) } catch { }
            $result | ConvertTo-Json -Compress
            exit 0
        }
    }

    $git = Install-MinGit
    $result.ok = $true
    $result.path = $git
    $result.method = 'mingit'
    $result.installed = $true
    try { $result.version = [string](& $git --version 2>$null) } catch { }
    $result | ConvertTo-Json -Compress
    exit 0
}
catch {
    $result.ok = $false
    $result.error = $_.Exception.Message
    $result | ConvertTo-Json -Compress
    exit 1
}
