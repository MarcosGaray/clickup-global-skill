#Requires -Version 5.1
<#
.SYNOPSIS
    Tests de clickup-global-skill.

.DESCRIPTION
    Verifica manifiesto, validación de perfil, instalación, actualización,
    respaldo de conflictos, puerta de permisos y tamaño de SKILL.md.

    No toca el workspace real ni requiere token.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$script:passed = 0
$script:failed = 0
$script:failures = New-Object System.Collections.ArrayList

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ($Expected -ne $Actual) { throw "$Message (esperado: $Expected, actual: $Actual)" }
}

function Test-Case {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        $script:passed++
        Write-Host ("  OK   {0}" -f $Name) -ForegroundColor Green
    }
    catch {
        $script:failed++
        [void]$script:failures.Add("$Name -> $($_.Exception.Message)")
        Write-Host ("  FAIL {0}: {1}" -f $Name, $_.Exception.Message) -ForegroundColor Red
    }
}

function Read-JsonFile {
    param([string]$Path)
    return ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
}

$exeName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
$exe = Join-Path $PSHOME $exeName

function Invoke-RepoScript {
    param([string]$RelativePath, [string[]]$Arguments = @())
    & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot $RelativePath) @Arguments | Out-Null
    return $LASTEXITCODE
}

$tempRoot = Join-Path $env:TEMP ("clickup-global-skill-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
$env:CLICKUP_GLOBAL_HOME = Join-Path $tempRoot 'config'

try {
    Write-Host ''
    Write-Host 'Manifiesto y layout'

    Test-Case 'el manifiesto cubre todos los archivos de dist' {
        $manifest = Read-JsonFile (Join-Path $repoRoot 'dist\MANIFEST.json')
        $declared = @($manifest.files.PSObject.Properties.Name | Sort-Object)
        $actual = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'dist') -Recurse -File |
                Where-Object { $_.Name -ne 'MANIFEST.json' } |
                ForEach-Object { $_.FullName.Substring((Join-Path $repoRoot 'dist').Length).TrimStart('\') -replace '\\', '/' } |
                Sort-Object)
        Assert-Equal $actual.Count $declared.Count 'cantidad de archivos'
        foreach ($file in $actual) {
            Assert-True ($declared -contains $file) "archivo sin declarar: $file"
        }
    }

    Test-Case 'el manifiesto declara una versión' {
        $manifest = Read-JsonFile (Join-Path $repoRoot 'dist\MANIFEST.json')
        $version = [System.IO.File]::ReadAllText((Join-Path $repoRoot 'VERSION'), [System.Text.Encoding]::UTF8).Trim()
        Assert-Equal $version ([string]$manifest.version) 'versión del manifiesto'
    }

    Test-Case 'SKILL.md no supera 150 líneas' {
        $lines = [System.IO.File]::ReadAllLines((Join-Path $repoRoot 'dist\SKILL.md'), [System.Text.Encoding]::UTF8)
        Assert-True ($lines.Length -le 150) "tiene $($lines.Length) líneas"
    }

    Test-Case 'todos los .ps1 tienen BOM UTF-8' {
        $scripts = Get-ChildItem -LiteralPath $repoRoot -Recurse -Filter *.ps1 -File | Where-Object { $_.FullName -notmatch '\\(\.git|bin|obj)\\' }
        foreach ($s in $scripts) {
            $bytes = [System.IO.File]::ReadAllBytes($s.FullName)
            $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
            Assert-True $hasBom "sin BOM UTF-8: $($s.Name). PowerShell 5.1 lee mal los acentos sin BOM."
        }
    }

    Test-Case 'el manifiesto de reglas es consistente' {
        $rules = Read-JsonFile (Join-Path $repoRoot 'dist\rules-manifest.json')
        $ids = @()
        foreach ($rule in @($rules.rules)) {
            Assert-True ([bool]$rule.id) 'regla sin id'
            Assert-True ($ids -notcontains $rule.id) "id duplicado: $($rule.id)"
            $ids += $rule.id
            $file = Join-Path (Join-Path $repoRoot 'dist') ($rule.file -replace '/', '\')
            Assert-True (Test-Path -LiteralPath $file) "archivo inexistente: $($rule.file)"
        }
        Assert-True ($ids.Count -ge 30) "solo $($ids.Count) reglas"
        Assert-True ($ids -contains 'GRD-07') 'falta GRD-07 de precedencia'
    }

    Test-Case 'ningún archivo del repo contiene identificadores reales' {
        $code = Invoke-RepoScript 'scripts\scan-secrets.ps1' @('-Path', $repoRoot)
        Assert-Equal 0 $code 'scan-secrets'
    }

    Write-Host ''
    Write-Host 'Contrato de datos'

    . (Join-Path $repoRoot 'dist\scripts\ClickUpConfig.ps1')
    . (Join-Path $repoRoot 'dist\scripts\ClickUpTime.ps1')

    Test-Case 'el perfil de ejemplo es válido' {
        $demo = Read-JsonFile (Join-Path $repoRoot 'examples\profile.demo.json')
        $errors = Test-ClickUpProfileShape -Profile $demo
        Assert-Equal 0 $errors.Count (($errors | Select-Object -First 3) -join ' | ')
    }

    Test-Case 'un perfil sin áreas se rechaza' {
        $demo = Read-JsonFile (Join-Path $repoRoot 'examples\profile.demo.json')
        $demo.areas = @()
        $errors = Test-ClickUpProfileShape -Profile $demo
        Assert-True ($errors.Count -gt 0) 'debería rechazarse'
    }

    Test-Case 'un perfil con área duplicada se rechaza' {
        $demo = Read-JsonFile (Join-Path $repoRoot 'examples\profile.demo.json')
        $demo.areas = @($demo.areas[0], $demo.areas[0])
        $errors = Test-ClickUpProfileShape -Profile $demo
        Assert-True ($errors.Count -gt 0) 'debería rechazarse'
    }

    Test-Case 'un perfil con clave desconocida se rechaza' {
        $demo = Read-JsonFile (Join-Path $repoRoot 'examples\profile.demo.json')
        $demo | Add-Member -NotePropertyName 'identidad' -NotePropertyValue ([pscustomobject]@{ user = 'x' }) -Force
        $errors = Test-ClickUpProfileShape -Profile $demo
        Assert-True ($errors.Count -gt 0) 'debería rechazar la clave desconocida'
        Assert-True ((($errors -join ' ') -match 'clave desconocida')) 'el mensaje debe nombrar la clave'
    }

    Test-Case 'la URL del cliente respeta v2, v3 y los booleanos' {
        $u1 = Get-ClickUpUri -Path 'task/123'
        Assert-Equal 'https://api.clickup.com/api/v2/task/123' $u1 'base v2'

        $u2 = Get-ClickUpUri -Path 'workspaces/1/docs/2' -BaseUrl (Get-ClickUpApiBaseV3)
        Assert-Equal 'https://api.clickup.com/api/v3/workspaces/1/docs/2' $u2 'base v3'

        $u3 = Get-ClickUpUri -Path 'team/1/task' -Query @{ include_closed = $true; subtasks = $false }
        Assert-True ($u3 -match 'include_closed=true') "booleanos: $u3"
        Assert-True ($u3 -match 'subtasks=false') "booleanos: $u3"

        $u4 = Get-ClickUpUri -Path 'https://example.invalid/x'
        Assert-Equal 'https://example.invalid/x' $u4 'URL absoluta'
    }

    Test-Case 'la configuración legada se migra a la raíz nueva' {
        $previousHome = $env:CLICKUP_GLOBAL_HOME
        $migrationHome = Join-Path $tempRoot 'migration-home'
        $legacyRoot = Join-Path $migrationHome '.legacy'
        New-Item -ItemType Directory -Path $legacyRoot -Force | Out-Null
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $profile = Read-JsonFile (Join-Path $repoRoot 'examples\profile.demo.json')
        [System.IO.File]::WriteAllText((Join-Path $legacyRoot 'profile.json'), ($profile | ConvertTo-Json -Depth 12), $utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $legacyRoot 'state.json'), '{"setup":{"completo":true}}', $utf8NoBom)

        $env:CLICKUP_GLOBAL_HOME = $migrationHome
        try {
            $migrated = Invoke-ClickUpConfigMigration
            Assert-True $migrated 'debería migrar'
            Assert-True (Test-Path -LiteralPath (Join-Path $migrationHome 'profile.json')) 'falta el perfil nuevo'
            Assert-True (Test-Path -LiteralPath (Join-Path $legacyRoot 'profile.json')) 'no debe borrar la configuración vieja'
            Assert-True (Test-Path -LiteralPath (Join-Path $migrationHome 'migration.json')) 'falta la marca de migración'
        }
        finally {
            $env:CLICKUP_GLOBAL_HOME = $previousHome
        }
    }

    Write-Host ''
    Write-Host 'Instalación y actualización'

    $target = Join-Path $tempRoot 'skill'

    Test-Case 'instalación limpia' {
        $code = Invoke-RepoScript 'scripts\install.ps1' @('-TargetDir', $target, '-SkipAutoUpdateTask')
        Assert-Equal 0 $code 'install'
        Assert-True (Test-Path -LiteralPath (Join-Path $target 'SKILL.md')) 'falta SKILL.md'
        Assert-True (Test-Path -LiteralPath (Join-Path $target 'MANIFEST.json')) 'falta MANIFEST.json'
        Assert-True (Test-Path -LiteralPath (Join-Path $env:CLICKUP_GLOBAL_HOME 'profile.json')) 'falta perfil'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $target 'profile.json'))) 'la configuración no debe vivir en el motor'
    }

    Test-Case 'la instalación no sobrescribe configuración existente' {
        $profilePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'profile.json'
        $profile = Read-JsonFile $profilePath
        $profile.empresa.nombre = 'Marcador'
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($profilePath, ($profile | ConvertTo-Json -Depth 12), $utf8)

        $code = Invoke-RepoScript 'scripts\install.ps1' @('-TargetDir', $target, '-Force', '-SkipAutoUpdateTask')
        Assert-Equal 0 $code 'install -Force'

        $after = Read-JsonFile $profilePath
        Assert-Equal 'Marcador' $after.empresa.nombre 'la configuración fue pisada'
    }

    Test-Case 'la instalación registra origen y no borra versión al actualizar el registro' {
        $statePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'state.json'
        $state = Read-JsonFile $statePath
        $entry = @($state.instalaciones | Where-Object {
                [System.IO.Path]::GetFullPath($_.target_dir).TrimEnd('\') -eq [System.IO.Path]::GetFullPath($target).TrimEnd('\')
            })[0]
        Assert-True ($null -ne $entry) 'no se registró la instalación'
        Assert-True ([bool]$entry.source_repo) 'falta source_repo'
        $beforeVersion = [string]$entry.version
        $beforeRepo = [string]$entry.source_repo

        Set-ClickUpInstallation -TargetDir $target
        $after = @((Read-JsonFile $statePath).instalaciones | Where-Object {
                [System.IO.Path]::GetFullPath($_.target_dir).TrimEnd('\') -eq [System.IO.Path]::GetFullPath($target).TrimEnd('\')
            })[0]
        Assert-Equal $beforeVersion ([string]$after.version) 'la versión se borró'
        Assert-Equal $beforeRepo ([string]$after.source_repo) 'el origen se borró'
    }

    $source2 = Join-Path $tempRoot 'dist2'

    Test-Case 'preparar versión 9.9.9' {
        Copy-Item -Path (Join-Path $repoRoot 'dist') -Destination $source2 -Recurse -Force
        Add-Content -LiteralPath (Join-Path $source2 'rules\00-principles.md') -Value "`n<!-- 9.9.9 -->" -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $source2 'VERSION') -Value '9.9.9' -Encoding UTF8
        $code = Invoke-RepoScript 'scripts\build-manifest.ps1' @('-DistPath', $source2, '-Version', '9.9.9')
        Assert-Equal 0 $code 'build-manifest'
    }

    Test-Case 'un archivo editado a mano se respalda en _conflicts' {
        Add-Content -LiteralPath (Join-Path $target 'rules\00-principles.md') -Value "`n<!-- editado -->" -Encoding UTF8
    }

    Test-Case 'la actualización reemplaza el motor y preserva la configuración' {
        $code = Invoke-RepoScript 'scripts\update.ps1' @('-TargetDir', $target, '-SourceDir', $source2, '-SkipDoctor', '-Quiet')
        Assert-Equal 0 $code 'update'

        $profilePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'profile.json'
        $after = Read-JsonFile $profilePath
        Assert-Equal 'Marcador' $after.empresa.nombre 'la configuración fue modificada'

        $version = [System.IO.File]::ReadAllText((Join-Path $target 'VERSION'), [System.Text.Encoding]::UTF8).Trim()
        Assert-Equal '9.9.9' $version 'versión del motor'

        $rule = [System.IO.File]::ReadAllText((Join-Path $target 'rules\00-principles.md'), [System.Text.Encoding]::UTF8)
        Assert-True ($rule -match '9\.9\.9') 'el motor no se actualizó'
        Assert-True ($rule -notmatch 'editado') 'el archivo editado no fue reemplazado'

        $conflicts = @(Get-ChildItem -LiteralPath (Join-Path $env:CLICKUP_GLOBAL_HOME '_conflicts') -File)
        Assert-True ($conflicts.Count -ge 1) 'no se respaldó el archivo editado'
    }

    Test-Case 'un segundo agente se registra y se actualiza junto con el primero' {
        $target2 = Join-Path $tempRoot 'skill-claude'
        $code = Invoke-RepoScript 'scripts\install.ps1' @('-TargetDir', $target2, '-AgentName', 'claude', '-SkipAutoUpdateTask')
        Assert-Equal 0 $code 'install claude'

        $state = Read-JsonFile (Join-Path $env:CLICKUP_GLOBAL_HOME 'state.json')
        $installs = @($state.instalaciones)
        Assert-True ($installs.Count -ge 2) "instalaciones registradas: $($installs.Count)"

        $code = Invoke-RepoScript 'scripts\update.ps1' @('-SourceDir', $source2, '-SkipDoctor', '-Quiet')
        Assert-Equal 0 $code 'update all'

        foreach ($t in @($target, $target2)) {
            $v = [System.IO.File]::ReadAllText((Join-Path $t 'VERSION'), [System.Text.Encoding]::UTF8).Trim()
            Assert-Equal '9.9.9' $v "versión en $t"
        }
    }

    Test-Case 'la actualización migra extensiones configuradas' {
        $profilePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'profile.json'
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $profileBefore = [System.IO.File]::ReadAllText($profilePath, [System.Text.Encoding]::UTF8)
        $projectRoot = Join-Path $tempRoot 'proyecto-ext'
        $extDir = Join-Path $projectRoot '.agents\skills\clickup-noc-demo'
        New-Item -ItemType Directory -Path $extDir -Force | Out-Null
        $extLines = @(
            '---',
            'name: clickup-noc-demo',
            'description: Demo.',
            'extends: clickup-noc',
            'project: demo',
            'requires: ">=1.0.0"',
            '---',
            '',
            '# Demo',
            '',
            'Contenido de dominio.',
            'Referencia heredada: clickup-noc y %USERPROFILE%\.config\clickup-noc\token.'
        )
        [System.IO.File]::WriteAllText((Join-Path $extDir 'SKILL.md'), ($extLines -join "`n"), $utf8NoBom)

        $profile = Read-JsonFile $profilePath
        $profile.proyectos = @([pscustomobject]@{ slug = 'demo'; root = $projectRoot; area = 'demo'; skill = 'clickup-noc-demo' })
        [System.IO.File]::WriteAllText($profilePath, ($profile | ConvertTo-Json -Depth 12), $utf8NoBom)

        try {
            $code = Invoke-RepoScript 'scripts\update.ps1' @('-SourceDir', $source2, '-SkipDoctor', '-Quiet')
            Assert-Equal 0 $code 'update con extensión'

            $newExt = Join-Path $projectRoot '.agents\skills\clickup-global-skill-demo'
            Assert-True (Test-Path -LiteralPath $newExt) 'no se renombró la extensión'
            $content = [System.IO.File]::ReadAllText((Join-Path $newExt 'SKILL.md'), [System.Text.Encoding]::UTF8)
            Assert-True ($content -match 'name: clickup-global-skill-demo') 'name no actualizado'
            Assert-True ($content -match 'extends: clickup-global-skill') 'extends no actualizado'
            Assert-True ($content -match 'requires: ">=9.9.9"') 'requires no actualizado'
            Assert-True ($content -match 'Contenido de dominio') 'se perdió el contenido de dominio'
            Assert-True ($content -match 'clickup-global-skill') 'no se actualizaron las referencias al nombre nuevo'
            Assert-True ($content -notmatch 'clickup-noc') 'quedaron referencias al nombre anterior'

            $afterProfile = Read-JsonFile $profilePath
            Assert-Equal 'clickup-global-skill-demo' ([string]@($afterProfile.proyectos)[0].skill) 'profile.skill no actualizado'
        }
        finally {
            [System.IO.File]::WriteAllText($profilePath, $profileBefore, $utf8NoBom)
        }
    }

    Write-Host ''
    Write-Host 'Repositorio y actualizaciones'

    Test-Case 'ensure-git detecta sin instalar' {
        $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\ensure-git.ps1') -CheckOnly
        $json = (($output -join "`n") | ConvertFrom-Json)
        $gitCommand = Get-Command git -ErrorAction SilentlyContinue
        if ($null -ne $gitCommand) {
            Assert-True ($json.ok -eq $true) "no detectó git: $($json.error)"
        }
        else {
            Assert-True ($json.ok -eq $false) 'sin git debe devolver false'
        }
    }

    if ($null -ne (Get-Command git -ErrorAction SilentlyContinue)) {
        $previousGitEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $bare = Join-Path $tempRoot 'remote.git'
            $seed = Join-Path $tempRoot 'seed'
            $download = Join-Path $tempRoot 'download'
            $other = Join-Path $tempRoot 'other.git'

        & git init --bare $bare 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'git init --bare falló' }
        & git -C $bare symbolic-ref HEAD refs/heads/main
        & git clone --quiet $bare $seed 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'git clone falló' }
        New-Item -ItemType Directory -Path (Join-Path $seed 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $seed 'dist\MANIFEST.json') -Value '{"version":"1.0.0"}' -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $seed 'SKILL.md') -Value '# test' -Encoding UTF8
        & git -C $seed add . 2>$null | Out-Null
        & git -C $seed -c user.name='Test' -c user.email='test@example.invalid' commit -m 'init' 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'git commit falló' }
        & git -C $seed push --quiet origin HEAD:main 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'git push falló' }

        New-Item -ItemType Directory -Path (Join-Path $download 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $download 'dist\MANIFEST.json') -Value '{"version":"1.0.0"}' -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $download 'SKILL.md') -Value '# test' -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $download 'marker.txt') -Value 'keep' -Encoding UTF8

        Test-Case 'ensure-repo trackea una descarga sin tocar archivos' {
            $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\ensure-repo.ps1') -RepoRoot $download -Remote $bare -TargetDir $target
            $json = (($output -join "`n") | ConvertFrom-Json)
            Assert-True ($json.ok -eq $true) "ensure-repo: $($json.error)"
            Assert-Equal 'descargado' $json.mode 'modo'
            Assert-Equal 'origin/main' $json.tracking 'tracking'
            Assert-True (Test-Path -LiteralPath (Join-Path $download '.git')) 'falta .git'
            Assert-True (Test-Path -LiteralPath (Join-Path $download 'marker.txt')) 'se perdió un archivo del working tree'
            $origin = (& git -C $download remote get-url origin)
            Assert-Equal $bare $origin 'origin'
            $upstream = (& git -C $download for-each-ref --format='%(upstream:short)' refs/heads/main)
            Assert-Equal 'origin/main' $upstream 'upstream'

            $state = Read-JsonFile (Join-Path $env:CLICKUP_GLOBAL_HOME 'state.json')
            $entry = @($state.instalaciones | Where-Object {
                    [System.IO.Path]::GetFullPath($_.target_dir).TrimEnd('\') -eq [System.IO.Path]::GetFullPath($target).TrimEnd('\')
                })[0]
            Assert-Equal ([System.IO.Path]::GetFullPath($download)) ([string]$entry.source_repo) 'source_repo en state'
            Assert-Equal $bare ([string]$entry.source_remote) 'source_remote en state'
        }

        Test-Case 'ensure-repo es idempotente y no pisa un origin distinto' {
            $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\ensure-repo.ps1') -RepoRoot $download -Remote $bare -TargetDir $target
            $json = (($output -join "`n") | ConvertFrom-Json)
            Assert-True ($json.ok -eq $true) "segunda ejecución: $($json.error)"
            Assert-Equal 'clonado' $json.mode 'modo en la segunda ejecución'
            $remotes = @(& git -C $download remote)
            Assert-Equal 1 $remotes.Count 'cantidad de remotos'

            & git init --bare $other 2>$null | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'git init --bare del segundo remoto falló' }
            $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\ensure-repo.ps1') -RepoRoot $download -Remote $other -TargetDir $target
            $json = (($output -join "`n") | ConvertFrom-Json)
            Assert-True ($json.ok -eq $true) "tercera ejecución: $($json.error)"
            $origin = (& git -C $download remote get-url origin)
            Assert-Equal $bare $origin 'no debe pisar el origin'
            Assert-True ($json.warning -match 'origin existente distinto') 'debe avisar el origin distinto'
        }
        }
        finally {
            $ErrorActionPreference = $previousGitEap
        }
    }

    Test-Case 'check-updates compara, avisa y respeta el throttle' {
        $updatesHome = Join-Path $tempRoot 'updates'
        New-Item -ItemType Directory -Path $updatesHome -Force | Out-Null
        $prevHome = $env:CLICKUP_GLOBAL_HOME
        $env:CLICKUP_GLOBAL_HOME = $updatesHome
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        try {
            $state = [ordered]@{
                setup  = [ordered]@{ paso = 'completo'; completo = $true; fecha = $null }
                motor  = [ordered]@{ version = '1.6.0'; perfil_esquema = 1 }
                reglas = [ordered]@{ aceptadas = @(); version_manifiesto = '' }
            }
            [System.IO.File]::WriteAllText((Join-Path $updatesHome 'state.json'), ($state | ConvertTo-Json -Depth 12), $utf8)

            $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\check-updates.ps1') -RemoteVersion '99.0.0' -Force
            $json = (($output -join "`n") | ConvertFrom-Json)
            Assert-True ($json.ok -eq $true) "check-updates: $($json.error)"
            Assert-True ($json.hay_actualizacion -eq $true) 'debe detectar la versión nueva'
            Assert-True ($json.cambio_mayor -eq $true) 'debe marcar el cambio mayor'
            Assert-True ($json.renombre_requerido -eq $true) 'debe marcar la migración de nombre'
            Assert-Equal '99.0.0' $json.remota 'versión remota'

            $saved = Read-JsonFile (Join-Path $updatesHome 'state.json')
            Assert-True ([bool]$saved.motor.ultimo_chequeo) 'falta ultimo_chequeo'
            Assert-Equal '99.0.0' ([string]$saved.motor.version_remota) 'version_remota'

            $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\check-updates.ps1') -RemoteVersion '99.0.0'
            $json = (($output -join "`n") | ConvertFrom-Json)
            Assert-True ($json.omitido -eq $true) 'el segundo chequeo debe omitirse'

            $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\check-updates.ps1') -RemoteVersion '0.0.1' -Force
            $json = (($output -join "`n") | ConvertFrom-Json)
            Assert-True ($json.ok -eq $true) "check-updates sin novedad: $($json.error)"
            Assert-True ($json.hay_actualizacion -eq $false) 'no debe haber actualización'
        }
        finally {
            $env:CLICKUP_GLOBAL_HOME = $prevHome
        }
    }

    Write-Host ''
    Write-Host 'Permisos'

    Test-Case 'sin configuración completa no se puede escribir' {
        $statePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'state.json'
        $state = Read-JsonFile $statePath
        $state.setup.completo = $false
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 12), $utf8)

        $threw = $false
        try { Assert-ClickUpWriteAllowed -ListId 'LISTA' -Operation 'crear' } catch { $threw = $true }
        Assert-True $threw 'debería bloquear'
    }

    Test-Case 'con configuración completa pero sin permiso no se puede escribir' {
        $statePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'state.json'
        $state = Read-JsonFile $statePath
        $state.setup.completo = $true
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 12), $utf8)

        $threw = $false
        try { Assert-ClickUpWriteAllowed -ListId 'LISTA' -Operation 'crear' } catch { $threw = $true }
        Assert-True $threw 'debería bloquear'
    }

    Test-Case 'con permiso vigente se puede escribir' {
        Add-ClickUpGrant -ListId 'LISTA' -Operations @('crear', 'actualizar') -Scope 'propia' -Motive 'test' -GrantedBy 'test'
        Assert-ClickUpWriteAllowed -ListId 'LISTA' -Operation 'crear'
        Assert-ClickUpWriteAllowed -ListId 'LISTA' -Operation 'actualizar'
    }

    Test-Case 'eliminar exige confirmación aunque haya permiso' {
        Add-ClickUpGrant -ListId 'LISTA' -Operations @('eliminar') -Scope 'propia' -Motive 'test' -GrantedBy 'test'

        $threw = $false
        try { Assert-ClickUpWriteAllowed -ListId 'LISTA' -Operation 'eliminar' } catch { $threw = $true }
        Assert-True $threw 'debería exigir confirmación'

        Assert-ClickUpWriteAllowed -ListId 'LISTA' -Operation 'eliminar' -ConfirmDestructive
    }

    Test-Case 'revocar un permiso lo deshabilita' {
        $doc = Read-JsonFile (Join-Path $env:CLICKUP_GLOBAL_HOME 'grants.json')
        $grant = @($doc.grants | Where-Object { $_.list_id -eq 'LISTA' })[0]
        Revoke-ClickUpGrant -Id $grant.id

        $threw = $false
        try { Assert-ClickUpWriteAllowed -ListId 'LISTA' -Operation 'crear' } catch { $threw = $true }
        Assert-True $threw 'el permiso revocado debería bloquear'
    }

    Test-Case 'un permiso de documento usa target_type doc' {
        Add-ClickUpGrant -TargetId 'DOC1' -TargetType 'doc' -Operations @('documentar') -Scope 'propia' -Motive 'test' -GrantedBy 'test'
        Assert-ClickUpWriteAllowed -TargetId 'DOC1' -TargetType 'doc' -Operation 'documentar'

        $threw = $false
        try { Assert-ClickUpWriteAllowed -TargetId 'DOC1' -TargetType 'list' -Operation 'documentar' } catch { $threw = $true }
        Assert-True $threw 'no debe valer para una lista'
    }

    Test-Case 'los permisos v1 se migran a v2' {
        $path = Join-Path $tempRoot 'grants-v1.json'
        $v1 = '{"schema_version":1,"grants":[{"id":"g1","list_id":"L1","alcance":"propia","operaciones":["crear"],"otorgado_por":"t","fecha":"2026-01-01","motivo":"","vigencia":null,"estado":"vigente"}]}'
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($path, $v1, $utf8)

        Update-ClickUpGrantsSchema -Path $path | Out-Null
        $doc = Read-JsonFile $path
        Assert-Equal 2 $doc.schema_version 'schema_version'
        Assert-Equal 'L1' $doc.grants[0].target_id 'target_id'
        Assert-Equal 'list' $doc.grants[0].target_type 'target_type'
        Assert-Equal 'L1' $doc.grants[0].list_id 'list_id conservado'
    }

    Test-Case 'un estado en proyectos re-ejecuta los pasos nuevos' {
        $path = Join-Path $tempRoot 'state-v1.json'
        $v1 = '{"setup":{"paso":"proyectos","completo":false,"fecha":null},"motor":{"version":"1.2.0","perfil_esquema":1},"reglas":{"aceptadas":[],"version_manifiesto":""}}'
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($path, $v1, $utf8)

        Update-ClickUpStateSchema -Path $path | Out-Null
        $doc = Read-JsonFile $path
        Assert-Equal 2 $doc.setup.entrevista_version 'entrevista_version'
        Assert-True ($doc.setup.pasos_completados -contains 'proyectos') 'proyectos debe estar completo'
        Assert-True ($doc.setup.pasos_completados -notcontains 'sensibles') 'sensibles debe quedar pendiente'
    }

    Write-Host ''
    Write-Host 'Compuerta de escritura'

    Test-Case 'la decisión distingue permitido y denegado sin lanzar excepción' {
        Add-ClickUpGrant -ListId 'GATE' -Operations @('crear') -Scope 'propia' -Motive 'test' -GrantedBy 'test'

        $ok = Get-ClickUpWriteDecision -ListId 'GATE' -Operation 'crear'
        Assert-True $ok.allowed 'debería permitir'
        Assert-Equal 'OK' $ok.code 'código'
        Assert-Equal 'propia' $ok.scope 'alcance'

        $denied = Get-ClickUpWriteDecision -ListId 'GATE' -Operation 'actualizar'
        Assert-True (-not $denied.allowed) 'debería denegar'
        Assert-Equal 'NO_GRANT' $denied.code 'código'
    }

    Test-Case 'la decisión marca zona restringida' {
        $profilePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'profile.json'
        $original = [System.IO.File]::ReadAllText($profilePath, [System.Text.Encoding]::UTF8)
        $profile = Read-JsonFile $profilePath
        $profile | Add-Member -NotePropertyName 'sensitive' -NotePropertyValue @([pscustomobject]@{ id = 'ZONA'; tipo = 'page'; clase = 'credenciales' }) -Force
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($profilePath, ($profile | ConvertTo-Json -Depth 12), $utf8)

        try {
            $decision = Get-ClickUpWriteDecision -TargetId 'ZONA' -TargetType 'doc' -Operation 'documentar'
            Assert-Equal 'SENSITIVE' $decision.code 'código'
            Assert-True (-not $decision.allowed) 'no debe permitir'
        }
        finally {
            [System.IO.File]::WriteAllText($profilePath, $original, $utf8)
        }
    }

    Test-Case 'eliminar exige confirmación en la decisión' {
        Add-ClickUpGrant -ListId 'GATE' -Operations @('eliminar') -Scope 'propia' -Motive 'test' -GrantedBy 'test'

        $without = Get-ClickUpWriteDecision -ListId 'GATE' -Operation 'eliminar'
        Assert-Equal 'DESTRUCTIVE_UNCONFIRMED' $without.code 'sin confirmación'

        $with = Get-ClickUpWriteDecision -ListId 'GATE' -Operation 'eliminar' -ConfirmDestructive
        Assert-Equal 'OK' $with.code 'con confirmación'
    }

    Test-Case 'la configuración incompleta bloquea la decisión' {
        $statePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'state.json'
        $state = Read-JsonFile $statePath
        $state.setup.completo = $false
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 12), $utf8)

        $decision = Get-ClickUpWriteDecision -ListId 'GATE' -Operation 'crear'
        Assert-Equal 'SETUP_INCOMPLETE' $decision.code 'código'

        $state.setup.completo = $true
        [System.IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 12), $utf8)
    }

    Test-Case 'check-write devuelve JSON y código 0 al permitir' {
        $script = Join-Path $repoRoot 'dist\scripts\check-write.ps1'
        $output = & $exe -NoProfile -ExecutionPolicy Bypass -File $script -TargetId 'GATE' -Operation 'crear' -Json
        $code = $LASTEXITCODE
        $json = (($output -join "`n") | ConvertFrom-Json)
        Assert-Equal 0 $code 'salida'
        Assert-Equal $true $json.ok 'ok'
        Assert-Equal 'OK' $json.results[0].code 'código'
    }

    Test-Case 'check-write devuelve código 1 al denegar' {
        $script = Join-Path $repoRoot 'dist\scripts\check-write.ps1'
        $output = & $exe -NoProfile -ExecutionPolicy Bypass -File $script -TargetId 'GATE' -Operation 'cerrar' -Json
        $code = $LASTEXITCODE
        $json = (($output -join "`n") | ConvertFrom-Json)
        Assert-Equal 1 $code 'salida'
        Assert-Equal $false $json.ok 'ok'
        Assert-Equal 'NO_GRANT' $json.results[0].code 'código'
    }

    Test-Case 'check-write exige todos los destinos permitidos' {
        Add-ClickUpGrant -ListId 'GATE2' -Operations @('crear') -Scope 'propia' -Motive 'test' -GrantedBy 'test'
        $script = (Join-Path $repoRoot 'dist\scripts\check-write.ps1').Replace("'", "''")
        $script = "'$script'"

        & $exe -NoProfile -ExecutionPolicy Bypass -Command "& $script -TargetId GATE,GATE2 -Operation crear -Json" | Out-Null
        Assert-Equal 0 $LASTEXITCODE 'los dos permitidos'

        & $exe -NoProfile -ExecutionPolicy Bypass -Command "& $script -TargetId GATE,SIN-PERMISO -Operation crear -Json" | Out-Null
        Assert-Equal 1 $LASTEXITCODE 'uno denegado'
    }

    Test-Case 'check-write rechaza entradas inválidas con código 2' {
        $script = Join-Path $repoRoot 'dist\scripts\check-write.ps1'
        & $exe -NoProfile -ExecutionPolicy Bypass -File $script -Operation 'crear' -Json | Out-Null
        Assert-Equal 2 $LASTEXITCODE 'sin destino'

        & $exe -NoProfile -ExecutionPolicy Bypass -File $script -TargetId 'GATE' -TaskId 'T1' -Operation 'crear' -Json | Out-Null
        Assert-Equal 2 $LASTEXITCODE 'destino y tarea a la vez'

        & $exe -NoProfile -ExecutionPolicy Bypass -File $script -TaskId 'T1' -Operation 'crear' -Json | Out-Null
        Assert-Equal 2 $LASTEXITCODE 'tarea sin resolver lista'
    }

    Write-Host ''
    Write-Host 'Skills de proyecto'

    $projectsBase = Join-Path $tempRoot 'projects'
    $okRoot = Join-Path $projectsBase 'ok'
    $noExtRoot = Join-Path $projectsBase 'noext'
    $longRoot = Join-Path $projectsBase 'long'
    $legacyRoot = Join-Path $projectsBase 'legacy'
    $legacyExtRoot = Join-Path $projectsBase 'legacyext'

    foreach ($root in @($okRoot, $noExtRoot, $longRoot, $legacyRoot, $legacyExtRoot)) {
        New-Item -ItemType Directory -Path (Join-Path $root '.agents\skills') -Force | Out-Null
    }

    $utf8 = New-Object System.Text.UTF8Encoding($false)

    $okDir = Join-Path $okRoot '.agents\skills\clickup-global-skill-ok'
    New-Item -ItemType Directory -Path $okDir -Force | Out-Null
    $okLines = @(
        '---',
        'name: clickup-global-skill-ok',
        'description: Reglas del proyecto ok.',
        'extends: clickup-global-skill',
        'project: ok',
        'requires: ">=1.0.0"',
        '---',
        '',
        '# Ok',
        '',
        '- Regla local.'
    )
    [System.IO.File]::WriteAllText((Join-Path $okDir 'SKILL.md'), ($okLines -join "`n"), $utf8)

    $noExtDir = Join-Path $noExtRoot '.agents\skills\clickup-global-skill-noext'
    New-Item -ItemType Directory -Path $noExtDir -Force | Out-Null
    $noExtLines = @('---', 'name: clickup-global-skill-noext', 'description: Sin extends.', '---', '', '# Noext')
    [System.IO.File]::WriteAllText((Join-Path $noExtDir 'SKILL.md'), ($noExtLines -join "`n"), $utf8)

    $longDir = Join-Path $longRoot '.agents\skills\clickup-global-skill-long'
    New-Item -ItemType Directory -Path $longDir -Force | Out-Null
    $longLines = @('---', 'name: clickup-global-skill-long', 'description: Demasiado larga.', 'extends: clickup-global-skill', '---', '')
    for ($i = 0; $i -lt 70; $i++) { $longLines += "- linea $i" }
    [System.IO.File]::WriteAllText((Join-Path $longDir 'SKILL.md'), ($longLines -join "`n"), $utf8)

    $legacyDir = Join-Path $legacyRoot '.agents\skills\clickup-task-lifecycle'
    New-Item -ItemType Directory -Path $legacyDir -Force | Out-Null
    $legacyLines = @('---', 'name: clickup-task-lifecycle', 'description: Skill ajeno.', '---', '', '# Legacy')
    [System.IO.File]::WriteAllText((Join-Path $legacyDir 'SKILL.md'), ($legacyLines -join "`n"), $utf8)

    $legacyExtDir = Join-Path $legacyExtRoot '.agents\skills\clickup-noc-legacyext'
    New-Item -ItemType Directory -Path $legacyExtDir -Force | Out-Null
    $legacyExtLines = @(
        '---',
        'name: clickup-noc-legacyext',
        'description: Extensión legada.',
        'extends: clickup-noc',
        'project: legacyext',
        'requires: ">=1.0.0"',
        '---',
        '',
        '# LegacyExt'
    )
    [System.IO.File]::WriteAllText((Join-Path $legacyExtDir 'SKILL.md'), ($legacyExtLines -join "`n"), $utf8)

    $projectProfile = [ordered]@{
        schema_version = 1
        empresa        = [ordered]@{ team_id = 'DEMO_TEAM'; nombre = 'Demo' }
        workspaces     = [ordered]@{ principal = 'DEMO_TEAM'; habilitados = @('DEMO_TEAM') }
        canales        = [ordered]@{ mcp = $true; api = $false }
        areas          = @([ordered]@{ id = 'demo'; nombre = 'Demo'; alcance = 'propia'; list_ids = @('DEMO_LIST') })
        proyectos      = @(
            [ordered]@{ slug = 'ok'; root = $okRoot; area = 'demo'; skill = 'clickup-global-skill-ok' },
            [ordered]@{ slug = 'noext'; root = $noExtRoot; area = 'demo' },
            [ordered]@{ slug = 'long'; root = $longRoot; area = 'demo' },
            [ordered]@{ slug = 'legacy'; root = $legacyRoot; area = 'demo' },
            [ordered]@{ slug = 'legacyext'; root = $legacyExtRoot; area = 'demo'; skill = 'clickup-noc-legacyext' }
        )
        propuestas     = [ordered]@{ list_id = 'DEMO_LIST' }
    }
    [System.IO.File]::WriteAllText((Join-Path $env:CLICKUP_GLOBAL_HOME 'profile.json'), ($projectProfile | ConvertTo-Json -Depth 12), $utf8)

    Test-Case 'doctor valida las skills de proyecto' {
        $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\doctor.ps1') -Offline -Json
        $result = (($output -join "`n") | ConvertFrom-Json)
        $checks = @($result.checks)

        $ok = @($checks | Where-Object { $_.Check -eq 'Proyecto ok' })[0]
        Assert-Equal 'OK' $ok.Status "proyecto ok: $($ok.Detail)"

        $noExt = @($checks | Where-Object { $_.Check -eq 'Proyecto noext' })[0]
        Assert-Equal 'FAIL' $noExt.Status 'un skill sin extends debe fallar'

        $long = @($checks | Where-Object { $_.Check -eq 'Proyecto long' })[0]
        Assert-Equal 'OK' $long.Status 'un skill largo con extends debe aceptarse: no hay límite de líneas'

        $legacy = @($checks | Where-Object { $_.Check -eq 'Proyecto legacy' })[0]
        Assert-Equal 'FAIL' $legacy.Status 'un proyecto sin extensión debe fallar'
        Assert-True ($legacy.Detail -match 'extensión') 'el aviso debe explicar la falta de extensión'

        $legacyExt = @($checks | Where-Object { $_.Check -eq 'Proyecto legacyext' })[0]
        Assert-Equal 'WARN' $legacyExt.Status 'una extensión con el nombre anterior debe avisar, no fallar'
        Assert-True ($legacyExt.Detail -match 'heredada|migrar') 'el aviso debe indicar la migración'

        Assert-True ($result.ok -eq $false) 'el resultado global debe reflejar los fallos'
    }

    Test-Case 'install-project escribe un esqueleto con extends' {
        $fresh = Join-Path $projectsBase 'fresh'
        New-Item -ItemType Directory -Path $fresh -Force | Out-Null
        $code = Invoke-RepoScript 'scripts\install-project.ps1' @('-ProjectRoot', $fresh, '-Slug', 'fresh', '-ProjectName', 'Fresh')
        Assert-Equal 0 $code 'install-project'
        $file = Join-Path $fresh '.agents\skills\clickup-global-skill-fresh\SKILL.md'
        Assert-True (Test-Path -LiteralPath $file) 'no se creó el archivo'
        $content = [System.IO.File]::ReadAllText($file, [System.Text.Encoding]::UTF8)
        Assert-True ($content -match 'extends: clickup-global-skill') 'falta extends'
        Assert-True ($content -match 'name: clickup-global-skill-fresh') 'falta el nombre'
    }

    Write-Host ''
    Write-Host 'Zonas restringidas y evidencia'

    Test-Case 'una zona restringida bloquea permisos y escrituras' {
        $profilePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'profile.json'
        $current = Read-JsonFile $profilePath
        $current | Add-Member -NotePropertyName 'sensitive' -NotePropertyValue @(
            [pscustomobject]@{ id = 'SENSITIVE'; tipo = 'list'; clase = 'credenciales'; nombre = 'Passwords' }
        ) -Force
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($profilePath, ($current | ConvertTo-Json -Depth 12), $utf8)

        $grantBlocked = $false
        try { Add-ClickUpGrant -ListId 'SENSITIVE' -Operations @('crear') -Scope 'propia' -Motive 'test' -GrantedBy 'test' } catch { $grantBlocked = $true }
        Assert-True $grantBlocked 'no debería permitir otorgar un permiso'

        $writeBlocked = $false
        try { Assert-ClickUpWriteAllowed -ListId 'SENSITIVE' -Operation 'crear' } catch { $writeBlocked = $true }
        Assert-True $writeBlocked 'no debería permitir escribir'
    }

    Test-Case 'una zona restringida no puede ser un área' {
        $profilePath = Join-Path $env:CLICKUP_GLOBAL_HOME 'profile.json'
        $current = Read-JsonFile $profilePath
        $current.areas = @([pscustomobject]@{ id = 'x'; nombre = 'X'; alcance = 'propia'; list_ids = @('SENSITIVE') })
        $errors = Test-ClickUpProfileShape -Profile $current
        Assert-True ($errors.Count -gt 0) 'debería rechazar el perfil'
    }

    Test-Case 'sin token, la evidencia MCP cierra el diagnóstico' {
        $evHome = Join-Path $tempRoot 'ev'
        New-Item -ItemType Directory -Path $evHome -Force | Out-Null
        $prevHome = $env:CLICKUP_GLOBAL_HOME
        $prevToken = $env:CLICKUP_GLOBAL_TOKEN
        $env:CLICKUP_GLOBAL_HOME = $evHome
        $env:CLICKUP_GLOBAL_TOKEN = $null
        $utf8 = New-Object System.Text.UTF8Encoding($false)

        try {
            $p = [ordered]@{
                schema_version = 1
                empresa        = [ordered]@{ team_id = 'DEMO_TEAM'; nombre = 'Demo' }
                workspaces     = [ordered]@{ principal = 'DEMO_TEAM'; habilitados = @('DEMO_TEAM') }
                canales        = [ordered]@{ mcp = $true; api = $false }
                areas          = @([ordered]@{
                        id = 'demo'; nombre = 'Demo'; alcance = 'propia'; list_ids = @('EV_LIST')
                        estados = [ordered]@{ abierto = 'pendiente' }
                    })
                proyectos      = @()
                propuestas     = [ordered]@{ list_id = '' }
                docs           = @([ordered]@{ id = 'EV_DOC'; nombre = 'Doc'; uso = 'documentacion' })
                sensitive      = @()
            }
            [System.IO.File]::WriteAllText((Join-Path $evHome 'profile.json'), ($p | ConvertTo-Json -Depth 12), $utf8)
            [System.IO.File]::WriteAllText((Join-Path $evHome 'grants.json'), '{"schema_version":1,"grants":[]}', $utf8)
            [System.IO.File]::WriteAllText((Join-Path $evHome 'state.json'), '{"setup":{"paso":"completo","completo":true,"fecha":null},"motor":{"version":"1.3.0","perfil_esquema":1},"reglas":{"aceptadas":[],"version_manifiesto":""}}', $utf8)

            $evidence = [ordered]@{
                schema_version = 1
                generated      = (Get-Date).ToString('o')
                source         = 'mcp'
                agent          = 'test'
                user           = [ordered]@{ id = '1'; username = 'Test'; email = 'test@example.invalid'; timezone = 'America/Buenos_Aires' }
                workspace      = [ordered]@{ id = 'DEMO_TEAM'; name = 'Demo' }
                lists          = @([ordered]@{ id = 'EV_LIST'; name = 'Lista'; space_id = 'SP'; folder_id = 'F'; statuses = @('pendiente'); fields = @() })
                docs           = @([ordered]@{ id = 'EV_DOC'; name = 'Doc'; pages = 3 })
            }
            $evDir = Join-Path $evHome 'evidence'
            New-Item -ItemType Directory -Path $evDir -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $evDir 'mcp.json'), ($evidence | ConvertTo-Json -Depth 8), $utf8)

            $output = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\doctor.ps1') -Json
            $result = (($output -join "`n") | ConvertFrom-Json)
            $area = @($result.checks | Where-Object { $_.Check -eq 'Área Demo' })[0]
            Assert-Equal 'OK' $area.Status "área: $($area.Detail)"
            $doc = @($result.checks | Where-Object { $_.Check -eq 'Documento Doc' })[0]
            Assert-Equal 'OK' $doc.Status "doc: $($doc.Detail)"
            Assert-True ($result.ok -eq $true) 'no debería haber fallos con evidencia'

            Remove-Item -LiteralPath (Join-Path $evDir 'mcp.json') -Force
            $output2 = & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'dist\scripts\doctor.ps1') -Json
            $result2 = (($output2 -join "`n") | ConvertFrom-Json)
            $evCheck = @($result2.checks | Where-Object { $_.Check -eq 'Evidencia MCP' })[0]
            Assert-Equal 'WARN' $evCheck.Status 'sin evidencia debe advertir'
            Assert-True ($result2.ok -eq $true) 'sin token y sin evidencia no debe fallar'
        }
        finally {
            $env:CLICKUP_GLOBAL_HOME = $prevHome
            $env:CLICKUP_GLOBAL_TOKEN = $prevToken
        }
    }

    Write-Host ''
    Write-Host 'Tiempo'

    Test-Case 'una entrada se abre y se cierra' {
        $entry = Start-ClickUpTimeEntry -TaskId 'TASK1' -ListId 'LISTA-TIME' -Phase 'desarrollo' -Description 'prueba' -SessionId 'time-a'
        Assert-Equal 'running' $entry.state 'estado inicial'
        Start-Sleep -Milliseconds 20
        $stopped = Stop-ClickUpTimeEntry -SessionId 'time-a'
        Assert-Equal 'stopped' $stopped.state 'estado final'
        $ms = Get-ClickUpTimeDurationMs -Entry $stopped
        Assert-True ($ms -gt 0) "duración inválida: $ms"
    }

    Test-Case 'no se permiten dos entradas activas en la misma sesión' {
        Start-ClickUpTimeEntry -TaskId 'TASK1' -Phase 'desarrollo' -SessionId 'time-b' | Out-Null
        $threw = $false
        try {
            Start-ClickUpTimeEntry -TaskId 'TASK2' -Phase 'pruebas' -SessionId 'time-b' | Out-Null
        }
        catch { $threw = $true }
        Assert-True $threw 'debería bloquear la segunda entrada'
    }

    Test-Case 'dos sesiones registran en paralelo sin pisarse' {
        $a = Start-ClickUpTimeEntry -TaskId 'TASK-A' -Phase 'desarrollo' -SessionId 'time-c'
        $b = Start-ClickUpTimeEntry -TaskId 'TASK-B' -Phase 'desarrollo' -SessionId 'time-d'
        Assert-True ($a.id -ne $b.id) 'las entradas deben ser distintas'
        Stop-ClickUpTimeEntry -SessionId 'time-c' | Out-Null
        Stop-ClickUpTimeEntry -SessionId 'time-d' | Out-Null
    }

    Test-Case 'enviar una entrada sin tarea se rechaza' {
        $entry = Start-ClickUpTimeEntry -Phase 'planificacion' -WorkId 'trabajo-sin-tarea' -SessionId 'time-e'
        Start-Sleep -Milliseconds 10
        Stop-ClickUpTimeEntry -SessionId 'time-e' | Out-Null
        $threw = $false
        try { Send-ClickUpTimeEntry -Id $entry.id -SessionId 'time-e' -DryRun | Out-Null } catch { $threw = $true }
        Assert-True $threw 'debería rechazar una entrada sin tarea'
    }

    Test-Case 'enviar exige permiso de time_tracking' {
        $entry = Start-ClickUpTimeEntry -TaskId 'TASK1' -ListId 'LISTA-TIME' -Phase 'desarrollo' -SessionId 'time-f'
        Start-Sleep -Milliseconds 10
        Stop-ClickUpTimeEntry -SessionId 'time-f' | Out-Null

        $threw = $false
        try { Send-ClickUpTimeEntry -Id $entry.id -SessionId 'time-f' -DryRun | Out-Null } catch { $threw = $true }
        Assert-True $threw 'debería exigir permiso'

        Add-ClickUpGrant -ListId 'LISTA-TIME' -Operations @('time_tracking') -Scope 'propia' -Motive 'test' -GrantedBy 'test'
        $result = Send-ClickUpTimeEntry -Id $entry.id -SessionId 'time-f' -DryRun
        Assert-Equal 'TASK1' $result.payload.tid 'tid'
        Assert-True ($result.payload.duration -gt 0) 'duración inválida'
        Assert-True ($result.payload.description -match '^\[ejecucion\]') 'la descripción debe indicar la fase canónica'
    }

    Test-Case 'reenviar una entrada ya enviada no duplica' {
        $entry = Start-ClickUpTimeEntry -TaskId 'TASK1' -ListId 'LISTA-TIME' -Phase 'pruebas' -SessionId 'time-g'
        Start-Sleep -Milliseconds 10
        Stop-ClickUpTimeEntry -SessionId 'time-g' | Out-Null

        $store = Read-ClickUpTimeStore -SessionId 'time-g'
        $target = @($store.entries | Where-Object { $_.id -eq $entry.id })[0]
        $target.state = 'pushed'
        $target.clickup_entry_id = 'EXISTING'
        Save-ClickUpTimeStore -Store $store -SessionId 'time-g'

        $result = Send-ClickUpTimeEntry -Id $entry.id -SessionId 'time-g' -DryRun
        Assert-True ($result.already -eq $true) 'debería devolver la existente'
        Assert-Equal 'EXISTING' $result.clickup_entry_id 'identificador existente'
    }

    Test-Case 'las pendientes listan solo las cerradas sin enviar' {
        $pending = @(Get-ClickUpPendingTimeEntries)
        Assert-True ($pending.Count -ge 3) "pendientes: $($pending.Count)"
        foreach ($p in $pending) {
            Assert-True ($p.duration_ms -gt 0) 'duración inválida en pendiente'
        }
    }

    Test-Case 'las fases heredadas se normalizan y las inválidas se rechazan' {
        Assert-Equal 'ejecucion' (Resolve-ClickUpPhase 'desarrollo') 'alias desarrollo'
        Assert-Equal 'verificacion' (Resolve-ClickUpPhase 'pruebas') 'alias pruebas'
        Assert-Equal 'planificacion' (Resolve-ClickUpPhase 'planificacion') 'canónica'
        $threw = $false
        try { Resolve-ClickUpPhase 'inventada' | Out-Null } catch { $threw = $true }
        Assert-True $threw 'debería rechazar una fase inválida'
    }

    Test-Case 'una ventana deducida se registra con fuente y confianza' {
        $entry = Register-ClickUpTimeEntry -TaskId 'TASK-W' -ListId 'LISTA-TIME' `
            -RecordType ventana -Start '2026-12-11T10:28:58-03:00' -End '2026-12-11T11:31:49-03:00' `
            -Description 'Ventana del suceso' -Source 'log de monitoreo' -Confidence alta -SessionId 'time-w1'
        Assert-Equal 'stopped' $entry.state 'estado'
        Assert-Equal 'ventana' $entry.record_type 'tipo'
        Assert-Equal '' $entry.phase 'la ventana no lleva fase'
        Assert-Equal 3771000 (Get-ClickUpTimeDurationMs -Entry $entry) 'duración exacta'

        $dry = Send-ClickUpTimeEntry -Id $entry.id -SessionId 'time-w1' -DryRun
        Assert-True ($dry.payload.description -match '^\[ventana\]') 'prefijo de ventana'
        Assert-True ($dry.payload.description -match 'fuente: log de monitoreo') 'fuente'
        Assert-True ($dry.payload.description -match 'confianza: alta') 'confianza'
    }

    Test-Case 'una ventana inválida o solapada se rechaza' {
        $threw = $false
        try {
            Register-ClickUpTimeEntry -TaskId 'TASK-W2' -RecordType ventana `
                -Start '2026-12-11T11:00:00-03:00' -End '2026-12-11T10:00:00-03:00' -SessionId 'time-w2' | Out-Null
        }
        catch { $threw = $true }
        Assert-True $threw 'debería rechazar fin anterior al inicio'

        $threw = $false
        try {
            Register-ClickUpTimeEntry -TaskId 'TASK-W' -RecordType ventana `
                -Start '2026-12-11T10:30:00-03:00' -End '2026-12-11T11:00:00-03:00' -SessionId 'time-w2' | Out-Null
        }
        catch { $threw = $true }
        Assert-True $threw 'debería rechazar el solapamiento'

        $threw = $false
        try {
            Register-ClickUpTimeEntry -TaskId 'TASK-W3' -RecordType ventana `
                -Start '2026-12-10T00:00:00-03:00' -End '2026-12-11T12:00:00-03:00' -SessionId 'time-w2' | Out-Null
        }
        catch { $threw = $true }
        Assert-True $threw 'debería rechazar una ventana mayor a 24 horas'
    }

    Test-Case 'los campos de tiempo se detectan por tipo y nombre' {
        $fields = @(
            [pscustomobject]@{ id = '1'; name = 'Fecha Planificación'; type = 'date'; type_config = $null },
            [pscustomobject]@{ id = '2'; name = 'Impacto'; type = 'drop_down'; type_config = $null },
            [pscustomobject]@{ id = '3'; name = 'Duración'; type = 'number'; type_config = $null },
            [pscustomobject]@{ id = '4'; name = 'Notas'; type = 'text'; type_config = $null }
        )
        $defs = @(Get-ClickUpTimeFieldDefinitions -Fields $fields)
        Assert-Equal 2 $defs.Count 'campos detectados'
        Assert-True (@($defs | ForEach-Object name) -contains 'Fecha Planificación') 'fecha'
        Assert-True (@($defs | ForEach-Object name) -contains 'Duración') 'duración'
    }

    Test-Case 'una entrada legada sin tarea no bloquea el registro' {
        $timeRoot = Get-ClickUpTimeRoot
        $legacyPath = Join-Path $timeRoot 'legacy-sin-tarea.json'
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $legacyJson = '{"entries":[{"phase":"desarrollo","start":"2026-12-14T12:11:00-03:00","end":"2026-12-14T12:35:00-03:00","description":""}]}'
        [System.IO.File]::WriteAllText($legacyPath, $legacyJson, $utf8NoBom)

        $entry = Register-ClickUpTimeEntry -TaskId 'TASK-LEGACY' -RecordType ventana `
            -Start '2026-12-14T12:15:00-03:00' -End '2026-12-14T12:20:00-03:00' `
            -Description 'No debe solaparse con una entrada sin tarea' -SessionId 'time-legacy' -DryRun
        Assert-True ($entry.dry_run -eq $true) 'debería permitir el registro'
        Assert-Equal 300000 $entry.duration_ms 'duración'
    }

    Test-Case 'el cronómetro activo local se reporta' {
        $entry = Start-ClickUpTimeEntry -TaskId 'TASK1' -Phase 'desarrollo' -SessionId 'time-h'
        $running = Get-ClickUpRunningEntry -SessionId 'time-h'
        Assert-True ($null -ne $running) 'debería haber una entrada activa'
        Assert-Equal $entry.id $running.id 'entrada distinta'
        Stop-ClickUpTimeEntry -SessionId 'time-h' | Out-Null
    }
}
finally {
    if (Test-Path -LiteralPath $tempRoot) {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ''
if ($script:failed -eq 0) {
    Write-Host ("Tests: {0} en verde." -f $script:passed) -ForegroundColor Green
    exit 0
}

Write-Host ("Tests: {0} en verde, {1} con fallos." -f $script:passed, $script:failed) -ForegroundColor Red
$script:failures | ForEach-Object { Write-Host " - $_" -ForegroundColor Red }
exit 1
