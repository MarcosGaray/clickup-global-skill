#Requires -Version 5.1
<#
.SYNOPSIS
    Deja una carpeta de clickup-global-skill trackeando el repositorio remoto.

.DESCRIPTION
    Detecta si la carpeta es un clon o una descarga. Si no tiene .git, la
    inicializa, agrega origin y la deja siguiendo la rama remota sin tocar el
    working tree. Si ya es un clon, no cambia el origin existente.

    Nunca hace pull, checkout, commit ni push.

.PARAMETER RepoRoot
    Carpeta del repositorio.

.PARAMETER Remote
    URL o ruta del remoto. Si se omite, usa el origin existente o REPOSITORY.

.PARAMETER TargetDir
    Instalación registrada a actualizar con source_repo y source_remote.

.PARAMETER NoFetch
    No consulta el remoto. Solo configura.
#>

param(
    [Parameter(Mandatory = $true)][string]$RepoRoot,
    [string]$Remote = '',
    [string]$TargetDir = '',
    [switch]$NoFetch
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'

function Write-Result {
    param($Result, [int]$Code = 0)
    $Result | ConvertTo-Json -Compress
    exit $Code
}

$result = [ordered]@{
    ok       = $false
    mode     = 'error'
    repo_root = ''
    remote   = ''
    branch   = ''
    tracking = ''
    fetch    = 'skipped'
    dirty    = $false
    ahead    = 0
    behind   = 0
    warning  = ''
    error    = ''
}

try {
    if (-not (Test-Path -LiteralPath $RepoRoot)) {
        throw "No existe la carpeta $RepoRoot."
    }
    $RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\')
    $result.repo_root = $RepoRoot

    $isSkill = Test-Path -LiteralPath (Join-Path $RepoRoot 'dist\MANIFEST.json')
    if (-not $isSkill) {
        throw 'La carpeta no tiene dist\MANIFEST.json. No parece el repositorio fuente.'
    }

    $gitOutput = & (Join-Path $PSScriptRoot 'ensure-git.ps1')
    $gitInfo = ($gitOutput -join "`n") | ConvertFrom-Json
    if (-not $gitInfo.ok) {
        throw "Git no está disponible: $($gitInfo.error)"
    }
    $git = [string]$gitInfo.path

    $hasGit = Test-Path -LiteralPath (Join-Path $RepoRoot '.git')

    if (-not $Remote -and $hasGit) {
        $existing = (& $git --no-pager -C $RepoRoot remote get-url origin 2>$null)
        if ($LASTEXITCODE -eq 0 -and $existing) {
            $Remote = [string]$existing
        }
    }
    if (-not $Remote) {
        $repoFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'REPOSITORY'
        if (Test-Path -LiteralPath $repoFile) {
            $Remote = ([System.IO.File]::ReadAllText($repoFile, [System.Text.Encoding]::UTF8)).Trim()
        }
    }
    if (-not $Remote) {
        throw 'No hay remoto configurado. Pasá -Remote o creá REPOSITORY.'
    }
    $result.remote = $Remote

    if (-not $hasGit) {
        & $git --no-pager -C $RepoRoot init 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'git init falló.' }

        & $git --no-pager -C $RepoRoot symbolic-ref HEAD refs/heads/main 2>$null | Out-Null
        & $git --no-pager -C $RepoRoot remote add origin $Remote 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'No se pudo agregar el remoto origin.' }

        $result.mode = 'descargado'
    }
    else {
        $result.mode = 'clonado'
        $current = (& $git --no-pager -C $RepoRoot remote get-url origin 2>$null)
        if ($LASTEXITCODE -ne 0 -or -not $current) {
            & $git --no-pager -C $RepoRoot remote add origin $Remote 2>$null | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'No se pudo agregar el remoto origin.' }
        }
        elseif ([string]$current -ne $Remote) {
            $result.warning = "origin existente distinto: $current"
        }
    }

    if (-not $NoFetch) {
        & $git --no-pager -C $RepoRoot fetch origin --prune 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) {
            $result.fetch = 'failed'
            $result.warning = (@($result.warning, 'fetch falló') | Where-Object { $_ }) -join ' | '
        }
        else {
            $result.fetch = 'ok'
        }
    }

    $branch = (& $git --no-pager -C $RepoRoot symbolic-ref --short HEAD 2>$null)
    if (-not $branch) {
        $branch = (& $git --no-pager -C $RepoRoot rev-parse --abbrev-ref HEAD 2>$null)
    }
    $result.branch = [string]$branch

    if ($result.fetch -eq 'ok' -and $result.branch) {
        $remoteRef = "origin/$($result.branch)"
        & $git --no-pager -C $RepoRoot rev-parse --verify $remoteRef 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0 -and $result.branch -ne 'main') {
            $remoteRef = 'origin/main'
            & $git --no-pager -C $RepoRoot rev-parse --verify $remoteRef 2>$null | Out-Null
        }

        if ($LASTEXITCODE -eq 0) {
            $hasHead = $true
            & $git --no-pager -C $RepoRoot rev-parse --verify HEAD 2>$null | Out-Null
            if ($LASTEXITCODE -ne 0) { $hasHead = $false }

            if (-not $hasHead) {
                & $git --no-pager -C $RepoRoot reset --mixed $remoteRef 2>$null | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    & $git --no-pager -C $RepoRoot update-ref "refs/heads/$($result.branch)" $remoteRef 2>$null | Out-Null
                    & $git --no-pager -C $RepoRoot symbolic-ref HEAD "refs/heads/$($result.branch)" 2>$null | Out-Null
                    & $git --no-pager -C $RepoRoot read-tree $remoteRef 2>$null | Out-Null
                }
            }

            & $git --no-pager -C $RepoRoot branch --set-upstream-to=$remoteRef $result.branch 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) {
                $result.tracking = $remoteRef
            }
        }
    }

    $status = (& $git --no-pager -C $RepoRoot status --porcelain 2>$null)
    $result.dirty = [bool]($status)

    if ($result.fetch -eq 'ok' -and $result.branch) {
        $remoteRef = "origin/$($result.branch)"
        $counts = (& $git --no-pager -C $RepoRoot rev-list --left-right --count "HEAD...$remoteRef" 2>$null)
        if ($LASTEXITCODE -eq 0 -and $counts) {
            $parts = ([string]$counts).Trim() -split '\s+'
            if ($parts.Count -ge 2) {
                $result.ahead = [int]$parts[0]
                $result.behind = [int]$parts[1]
            }
        }
    }

    if ($TargetDir) {
        try {
            . (Join-Path $PSScriptRoot 'ClickUpConfig.ps1')
            if (Test-Path -LiteralPath (Join-Path $TargetDir 'MANIFEST.json')) {
                Set-ClickUpInstallation -TargetDir $TargetDir -SourceRepo $RepoRoot -SourceRemote $Remote
            }
        }
        catch {
            $result.warning = (@($result.warning, "no se pudo registrar el origen: $($_.Exception.Message)") | Where-Object { $_ }) -join ' | '
        }
    }

    $result.ok = $true
    Write-Result $result 0
}
catch {
    $result.error = $_.Exception.Message
    Write-Result $result 1
}
