#Requires -Version 5.1
<#
.SYNOPSIS
    Actualiza el motor de clickup-global-skill sin tocar la configuración.

.DESCRIPTION
    Sin -TargetDir actualiza todas las instalaciones registradas en
    state.instalaciones. Con -TargetDir actualiza solo esa.

    Por cada destino:
    1. Detecta una instalación legada con el nombre anterior y la migra.
    2. Compara los archivos instalados contra el manifiesto anterior.
    3. Respalda en _conflicts/ los editados a mano.
    4. Borra los archivos que ya no existen en la versión nueva.
    5. Copia los nuevos.

    Después, una sola vez: migra configuración, actualiza las extensiones
    configuradas en profile.proyectos[], compara reglas y diagnostica.

    -DryRun muestra el plan sin escribir. -Json devuelve el resumen en JSON.
#>

param(
    [string]$TargetDir,
    [string]$SourceDir,
    [switch]$SkipDoctor,
    [switch]$Quiet,
    [switch]$DryRun,
    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $SourceDir) { $SourceDir = Join-Path $repoRoot 'dist' }

$sourceRemote = ''
try {
    $gitCommand = Get-Command git -ErrorAction SilentlyContinue
    if ($null -ne $gitCommand) {
        $sourceRemote = [string](& $gitCommand.Source -C $repoRoot remote get-url origin 2>$null)
        if ($LASTEXITCODE -ne 0) { $sourceRemote = '' }
    }
}
catch {
    $sourceRemote = ''
}

function Read-JsonFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    return ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Write-JsonFile {
    param([string]$Path, $Object)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = "$Path.tmp"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmp, ($Object | ConvertTo-Json -Depth 12), $utf8)
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Get-FileHashLower {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function ConvertTo-FileMap {
    param($Manifest)
    $map = @{}
    if ($null -eq $Manifest) { return $map }
    $files = $Manifest.PSObject.Properties['files']
    if ($null -eq $files) { return $map }
    foreach ($p in $files.Value.PSObject.Properties) {
        $map[$p.Name] = [string]$p.Value
    }
    return $map
}

function Resolve-TargetMigration {
    param([string]$Path)
    $normalized = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $leaf = Split-Path -Leaf $normalized
    if ($leaf -eq 'clickup-noc') {
        $parent = Split-Path -Parent $normalized
        return [pscustomobject]@{
            legacy = $true
            old    = $normalized
            new    = (Join-Path $parent 'clickup-global-skill')
        }
    }
    return [pscustomobject]@{
        legacy = $false
        old    = $null
        new    = $normalized
    }
}

function Backup-File {
    param([string]$Path, [string]$Name, [string]$ConflictRoot, [string]$Stamp)
    if (-not (Test-Path -LiteralPath $ConflictRoot)) {
        New-Item -ItemType Directory -Path $ConflictRoot -Force | Out-Null
    }
    $dest = Join-Path $ConflictRoot ("{0}.{1}.bak" -f $Name, $Stamp)
    Copy-Item -LiteralPath $Path -Destination $dest -Force
    return $dest
}

function Update-SkillReferences {
    param([Parameter(Mandatory = $true)][string]$Content)
    $updated = $Content
    $updated = $updated.Replace('clickup-noc-', 'clickup-global-skill-')
    $updated = $updated.Replace('clickup-noc', 'clickup-global-skill')
    $updated = $updated.Replace('CLICKUP_NOC_', 'CLICKUP_GLOBAL_')
    return $updated
}

function Update-SkillFrontmatter {
    param(
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][string]$Slug,
        [Parameter(Mandatory = $true)][string]$Version
    )

    $Content = $Content.TrimStart([char]0xFEFF)
    $nl = if ($Content.Contains("`r`n")) { "`r`n" } else { "`n" }
    $match = [regex]::Match($Content, '(?s)^---\r?\n(.*?)\r?\n---(\r?\n|$)')
    if (-not $match.Success) {
        return [pscustomobject]@{ ok = $false; content = $Content; requires_higher = $false; message = 'Frontmatter inválido.' }
    }

    $front = $match.Groups[1].Value
    $rest = $Content.Substring($match.Index + $match.Length)
    $lines = @($front -split "\r?\n")
    $name = "clickup-global-skill-$Slug"
    $out = New-Object System.Collections.ArrayList
    $seenName = $false
    $seenExtends = $false
    $seenRequires = $false
    $requiresHigher = $false

    foreach ($line in $lines) {
        if ($line -match '^name\s*:') {
            [void]$out.Add("name: $name")
            $seenName = $true
            continue
        }
        if ($line -match '^extends\s*:') {
            [void]$out.Add('extends: clickup-global-skill')
            $seenExtends = $true
            continue
        }
        if ($line -match '^requires\s*:') {
            $seenRequires = $true
            $value = ($line -replace '^requires\s*:\s*', '').Trim().Trim('"')
            $min = ($value -replace '^[>=<\s]+', '').Trim()
            $higher = $false
            try {
                if ($min -and ([version]$min -gt [version]$Version)) { $higher = $true }
            }
            catch {
                $higher = $false
            }
            if ($higher) {
                $requiresHigher = $true
                [void]$out.Add($line)
            }
            else {
                [void]$out.Add('requires: ">=' + $Version + '"')
            }
            continue
        }
        [void]$out.Add($line)
    }

    if (-not $seenName) { $out.Insert(0, "name: $name") }
    if (-not $seenExtends) { [void]$out.Add('extends: clickup-global-skill') }
    if (-not $seenRequires) { [void]$out.Add('requires: ">=' + $Version + '"') }

    $newContent = "---$nl$($out -join $nl)$nl---$nl$rest"
    return [pscustomobject]@{
        ok              = $true
        content         = $newContent
        requires_higher = $requiresHigher
        message         = if ($requiresHigher) { 'requires mayor: no se rebajó.' } else { 'Frontmatter actualizado.' }
    }
}

# --- Manifiesto nuevo ---

$newManifestPath = Join-Path $SourceDir 'MANIFEST.json'
if (-not (Test-Path -LiteralPath $newManifestPath)) {
    throw "Falta el manifiesto nuevo en $SourceDir. Ejecutá scripts\build-manifest.ps1."
}

$newManifest = Read-JsonFile $newManifestPath
$newMap = ConvertTo-FileMap $newManifest
$newVersion = [string]$newManifest.version

. (Join-Path $SourceDir 'scripts\ClickUpConfig.ps1')

$legacyConfig = Get-ClickUpLegacyConfigRoot
$canonicalConfig = Get-ClickUpCanonicalConfigRoot
$configWasLegacy = (Test-Path -LiteralPath (Join-Path $legacyConfig 'profile.json')) -and -not (Test-Path -LiteralPath (Join-Path $canonicalConfig 'profile.json'))
$configRoot = if ($DryRun) { Get-ClickUpConfigRoot } else { New-ClickUpConfig }
$configMigrated = $configWasLegacy -and (Test-Path -LiteralPath (Join-Path $canonicalConfig 'profile.json'))
$defaultTarget = Join-Path $env:USERPROFILE '.config\opencode\skill\clickup-global-skill'

$actions = New-Object System.Collections.ArrayList
$warnings = New-Object System.Collections.ArrayList
$installations = New-Object System.Collections.ArrayList
$extensions = New-Object System.Collections.ArrayList
$totalConflicts = New-Object System.Collections.ArrayList
$totalRemoved = New-Object System.Collections.ArrayList

# --- Destinos ---

if ($TargetDir) {
    $rawTargets = @($TargetDir)
}
else {
    $registered = @(Get-ClickUpInstallations | ForEach-Object { [string](Get-Prop $_ 'target_dir' '') } | Where-Object { $_ })
    if ($registered.Count -gt 0) { $rawTargets = $registered }
    else { $rawTargets = @($defaultTarget) }
}

$targets = New-Object System.Collections.ArrayList
$legacyTargets = New-Object System.Collections.ArrayList
$agentByOldTarget = @{}
foreach ($item in @(Get-ClickUpInstallations)) {
    $dir = [string](Get-Prop $item 'target_dir' '')
    if ($dir) {
        $agentByOldTarget[[System.IO.Path]::GetFullPath($dir).TrimEnd('\')] = [string](Get-Prop $item 'agente' '')
    }
}

foreach ($raw in $rawTargets) {
    $migration = Resolve-TargetMigration -Path $raw
    if ($migration.legacy) {
        if (Test-Path -LiteralPath $migration.new) {
            [void]$targets.Add($migration.new)
            if (Test-Path -LiteralPath $migration.old) { [void]$legacyTargets.Add($migration.old) }
            [void]$actions.Add("Instalación legada detectada: $($migration.old) -> $($migration.new)")
        }
        elseif (Test-Path -LiteralPath $migration.old) {
            [void]$targets.Add($migration.new)
            [void]$legacyTargets.Add($migration.old)
            if ($DryRun) {
                [void]$actions.Add("Copiar instalación legada: $($migration.old) -> $($migration.new)")
            }
            else {
                if (-not (Test-Path -LiteralPath $migration.new)) {
                    New-Item -ItemType Directory -Path $migration.new -Force | Out-Null
                }
                Copy-Item -Path (Join-Path $migration.old '*') -Destination $migration.new -Recurse -Force
                [void]$actions.Add("Instalación legada copiada: $($migration.old) -> $($migration.new)")
            }
        }
        else {
            [void]$warnings.Add("Instalación legada inexistente: $($migration.old)")
        }
    }
    else {
        [void]$targets.Add($migration.new)
    }
}
$targets = @($targets | Select-Object -Unique)
if ($targets.Count -eq 0) {
    throw 'No se encontró ninguna instalación para actualizar.'
}

$conflictRoot = Join-Path $configRoot '_conflicts'
if (-not $DryRun -and -not (Test-Path -LiteralPath $conflictRoot)) {
    New-Item -ItemType Directory -Path $conflictRoot -Force | Out-Null
}

$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$upgraded = 0

foreach ($target in $targets) {
    $normalized = [System.IO.Path]::GetFullPath($target).TrimEnd('\')
    $oldManifestPath = Join-Path $normalized 'MANIFEST.json'

    if (-not (Test-Path -LiteralPath $normalized)) {
        if ($DryRun) {
            [void]$actions.Add("Crear $normalized y copiar motor $newVersion")
            [void]$installations.Add([pscustomobject]@{ target = $normalized; action = 'crear' })
            $upgraded++
            continue
        }
        New-Item -ItemType Directory -Path $normalized -Force | Out-Null
        Copy-Item -Path (Join-Path $SourceDir '*') -Destination $normalized -Recurse -Force
        [void]$actions.Add("Creada instalación $normalized con $newVersion")
        [void]$installations.Add([pscustomobject]@{ target = $normalized; action = 'crear' })
        $upgraded++
        continue
    }

    if (-not (Test-Path -LiteralPath $oldManifestPath)) {
        if ($DryRun) {
            [void]$actions.Add("Copiar motor $newVersion en $normalized")
        }
        else {
            Copy-Item -Path (Join-Path $SourceDir '*') -Destination $normalized -Recurse -Force
            [void]$actions.Add("Motor copiado en $normalized")
        }
        [void]$installations.Add([pscustomobject]@{ target = $normalized; action = 'instalar' })
        $upgraded++
        continue
    }

    $oldManifest = Read-JsonFile $oldManifestPath
    $oldMap = ConvertTo-FileMap $oldManifest
    $oldVersion = [string]$oldManifest.version
    $leaf = Split-Path -Leaf $normalized

    foreach ($rel in $oldMap.Keys) {
        $path = Join-Path $normalized ($rel -replace '/', '\')
        if (-not (Test-Path -LiteralPath $path)) { continue }
        if ((Get-FileHashLower $path) -ne $oldMap[$rel]) {
            $safeName = ($rel -replace '/', '__')
            if ($DryRun) {
                [void]$actions.Add("Respaldar edición manual: $leaf/$rel")
            }
            else {
                $backup = Join-Path $conflictRoot ("{0}.{1}.{2}.bak" -f $leaf, $safeName, $stamp)
                Copy-Item -LiteralPath $path -Destination $backup -Force
                [void]$totalConflicts.Add("$leaf/$rel")
            }
        }
    }

    foreach ($rel in $oldMap.Keys) {
        if ($newMap.ContainsKey($rel)) { continue }
        $path = Join-Path $normalized ($rel -replace '/', '\')
        if (Test-Path -LiteralPath $path) {
            if ($DryRun) {
                [void]$actions.Add("Retirar archivo obsoleto: $leaf/$rel")
            }
            else {
                Remove-Item -LiteralPath $path -Force
                [void]$totalRemoved.Add("$leaf/$rel")
            }
        }
    }

    if ($DryRun) {
        [void]$actions.Add("Actualizar motor en $normalized ($oldVersion -> $newVersion)")
    }
    else {
        Copy-Item -Path (Join-Path $SourceDir '*') -Destination $normalized -Recurse -Force
        [void]$actions.Add("Motor actualizado en $normalized ($oldVersion -> $newVersion)")
    }
    [void]$installations.Add([pscustomobject]@{ target = $normalized; action = 'actualizar'; from = $oldVersion; to = $newVersion })
    $upgraded++
}

# --- Perfil y extensiones ---

$profilePath = Join-Path $configRoot 'profile.json'
$profileChanged = $false
$profile = Read-JsonFile $profilePath
if ($null -ne $profile) {
    $defaults = [ordered]@{
        schema_version = 1
        empresa        = [pscustomobject]@{ team_id = ''; nombre = '' }
        workspaces     = [pscustomobject]@{ principal = ''; habilitados = @() }
        canales        = [pscustomobject]@{ mcp = $true; api = $false }
        areas          = @()
        proyectos      = @()
        propuestas     = [pscustomobject]@{ list_id = '' }
    }
    foreach ($key in $defaults.Keys) {
        if ($null -eq $profile.PSObject.Properties[$key]) {
            $profile | Add-Member -NotePropertyName $key -NotePropertyValue $defaults[$key] -Force
            $profileChanged = $true
        }
    }

    foreach ($proyecto in @(Get-Prop $profile 'proyectos' @())) {
        $slug = [string](Get-Prop $proyecto 'slug' '')
        $root = [string](Get-Prop $proyecto 'root' '')
        if (-not $slug -or -not $root) { continue }

        $skillsDir = Join-Path $root '.agents\skills'
        $oldDir = Join-Path $skillsDir ('clickup-noc-' + $slug)
        $newDir = Join-Path $skillsDir ('clickup-global-skill-' + $slug)
        $targetExtensionDir = $null
        $extensionAction = ''

        if (Test-Path -LiteralPath $newDir) {
            $targetExtensionDir = $newDir
            if (Test-Path -LiteralPath $oldDir) {
                [void]$warnings.Add("Extensión ${slug}: existen la carpeta vieja y la nueva. Se usa la nueva; la vieja no se toca.")
            }
            $extensionAction = 'actualizar'
        }
        elseif (Test-Path -LiteralPath $oldDir) {
            $extensionAction = 'migrar'
            if ($DryRun) {
                $targetExtensionDir = $oldDir
                [void]$actions.Add("Renombrar extensión ${slug}: $oldDir -> $newDir")
            }
            else {
                try {
                    Move-Item -LiteralPath $oldDir -Destination $newDir -Force
                    $targetExtensionDir = $newDir
                    [void]$actions.Add("Extensión $slug renombrada a clickup-global-skill-$slug")
                }
                catch {
                    [void]$warnings.Add("Extensión ${slug}: no se pudo renombrar la carpeta. $($_.Exception.Message)")
                    continue
                }
            }
        }
        else {
            [void]$warnings.Add("Extensión ${slug}: no se encontró clickup-noc-$slug ni clickup-global-skill-$slug.")
            continue
        }

        $skillFile = Join-Path $targetExtensionDir 'SKILL.md'
        if (-not (Test-Path -LiteralPath $skillFile)) {
            [void]$warnings.Add("Extensión ${slug}: falta SKILL.md en $targetExtensionDir.")
            continue
        }

        try {
            $content = [System.IO.File]::ReadAllText($skillFile, [System.Text.Encoding]::UTF8)
        }
        catch {
            [void]$warnings.Add("Extensión ${slug}: no se pudo leer SKILL.md. $($_.Exception.Message)")
            continue
        }
        $updated = Update-SkillFrontmatter -Content $content -Slug $slug -Version $newVersion
        if (-not $updated.ok) {
            [void]$warnings.Add("Extensión ${slug}: $($updated.message) No se editó.")
            continue
        }
        $updated.content = Update-SkillReferences -Content $updated.content

        if ($updated.requires_higher) {
            [void]$warnings.Add("Extensión ${slug}: requiere una versión mayor que $newVersion. No se rebajó.")
        }

        if ($updated.content -ne $content) {
            if ($DryRun) {
                [void]$actions.Add("Actualizar frontmatter de $skillFile")
            }
            else {
                try {
                    $null = Backup-File -Path $skillFile -Name "$slug.SKILL" -ConflictRoot $conflictRoot -Stamp $stamp
                    $enc = New-Object System.Text.UTF8Encoding($false)
                    [System.IO.File]::WriteAllText($skillFile, $updated.content, $enc)
                    [void]$actions.Add("Frontmatter actualizado en $skillFile")
                }
                catch {
                    [void]$warnings.Add("Extensión ${slug}: no se pudo actualizar SKILL.md. $($_.Exception.Message)")
                    continue
                }
            }
        }

        $newSkillName = "clickup-global-skill-$slug"
        if ([string](Get-Prop $proyecto 'skill' '') -ne $newSkillName) {
            if ($DryRun) {
                [void]$actions.Add("Actualizar profile.proyectos[$slug].skill a $newSkillName")
            }
            else {
                $proyecto | Add-Member -NotePropertyName 'skill' -NotePropertyValue $newSkillName -Force
                $profileChanged = $true
            }
        }

        [void]$extensions.Add([pscustomobject]@{
                slug    = $slug
                path    = $targetExtensionDir
                action  = $extensionAction
                warning = if ($updated.requires_higher) { 'requires mayor' } else { '' }
            })
    }

    if ($profileChanged -and -not $DryRun) {
        Write-JsonFile -Path $profilePath -Object $profile
    }
}

# --- Estado del motor y registro de destinos ---

$statePath = Join-Path $configRoot 'state.json'
if (-not $DryRun) {
    foreach ($legacy in $legacyTargets) {
        Remove-ClickUpInstallation -TargetDir $legacy
    }
    foreach ($target in $targets) {
        $normalized = [System.IO.Path]::GetFullPath($target).TrimEnd('\')
        $agent = ''
        foreach ($key in $agentByOldTarget.Keys) {
            $resolved = Resolve-TargetMigration -Path $key
            if ($resolved.legacy -and $resolved.new -eq $normalized) { $agent = $agentByOldTarget[$key] }
        }
        Set-ClickUpInstallation -AgentName $agent -TargetDir $normalized -Version $newVersion -SourceRepo $repoRoot -SourceRemote $sourceRemote
    }

    $state = Read-JsonFile $statePath
    if ($null -ne $state) {
        $motor = $state.PSObject.Properties['motor']
        if ($null -ne $motor) {
            $motor.Value.version = $newVersion
            $motor.Value | Add-Member -NotePropertyName 'ultimo_chequeo' -NotePropertyValue ((Get-Date).ToString('o')) -Force
            $motor.Value | Add-Member -NotePropertyName 'version_remota' -NotePropertyValue $newVersion -Force
        }
        $migrations = @(Get-Prop $state 'migraciones' @())
        $alreadyLogged = @($migrations | Where-Object { (Get-Prop $_ 'version' '') -eq $newVersion -and (Get-Prop $_ 'nombre' '') -eq 'clickup-global-skill' }).Count -gt 0
        if (-not $alreadyLogged) {
            $migrations += [pscustomobject]@{
                version = $newVersion
                nombre  = 'clickup-global-skill'
                fecha   = (Get-Date).ToString('o')
            }
        }
        $state | Add-Member -NotePropertyName 'migraciones' -NotePropertyValue @($migrations) -Force
        Write-JsonFile -Path $statePath -Object $state
    }
}

# --- Configuración: migraciones aditivas ---

$grantsMigrated = $false
$stateMigrated = $false
if (-not $DryRun) {
    $grantsMigrated = Update-ClickUpGrantsSchema
    $stateMigrated = Update-ClickUpStateSchema
}

# --- Reglas ---

$rulesNewPath = if ($DryRun) { Join-Path $SourceDir 'rules-manifest.json' } else { Join-Path $targets[0] 'rules-manifest.json' }
$rulesNew = $null
if (Test-Path -LiteralPath $rulesNewPath) { $rulesNew = Read-JsonFile $rulesNewPath }

$acceptedVersion = ''
if (-not $DryRun) {
    $state = Read-JsonFile $statePath
    if ($null -ne $state) {
        $reglas = $state.PSObject.Properties['reglas']
        if ($null -ne $reglas) {
            $v = $reglas.Value.PSObject.Properties['version_manifiesto']
            if ($null -ne $v) { $acceptedVersion = [string]$v.Value }
        }
    }
}

$rulesChanged = $false
if ($null -ne $rulesNew) {
    if ($acceptedVersion -ne [string]$rulesNew.version) { $rulesChanged = $true }
}

# --- Diagnóstico (una sola vez) ---

$doctorCode = 0
if (-not $DryRun -and -not $SkipDoctor) {
    $doctor = Join-Path $targets[0] 'scripts\doctor.ps1'
    if (Test-Path -LiteralPath $doctor) {
        $exeName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
        $exe = Join-Path $PSHOME $exeName
        & $exe -NoProfile -ExecutionPolicy Bypass -File $doctor
        $doctorCode = $LASTEXITCODE
    }
}

# --- Resumen ---

$summary = [ordered]@{
    ok               = ($doctorCode -eq 0)
    dry_run          = [bool]$DryRun
    version          = $newVersion
    config_root              = $configRoot
    config_migrated          = $configMigrated
    config_migration_planned = $configWasLegacy
    installations    = @($installations)
    extensions       = @($extensions)
    actions          = @($actions)
    warnings         = @($warnings)
    removed          = @($totalRemoved)
    conflicts        = @($totalConflicts)
    grants_migrated  = $grantsMigrated
    state_migrated   = $stateMigrated
    rules_changed    = $rulesChanged
    doctor_code      = $doctorCode
}

if ($Json) {
    $summary | ConvertTo-Json -Depth 8
    exit $doctorCode
}

if (-not $Quiet) {
    Write-Host ''
    Write-Host ("Motor:            {0} destinos en {1}" -f $upgraded, $newVersion) -ForegroundColor Green
    if ($configMigrated) { Write-Host "Configuración migrada a $configRoot" -ForegroundColor Green }
    foreach ($line in $actions) { Write-Host "  $line" }
    if ($totalRemoved.Count -gt 0) { Write-Host ("Archivos retirados: {0}" -f ($totalRemoved -join ', ')) }
    if ($totalConflicts.Count -gt 0) {
        Write-Host ("Editados a mano, respaldados en _conflicts: {0}" -f ($totalConflicts -join ', ')) -ForegroundColor Yellow
    }
    if ($extensions.Count -gt 0) {
        Write-Host ("Extensiones: {0}" -f (($extensions | ForEach-Object { "$($_.slug) [$($_.action)]" }) -join ', '))
    }
    foreach ($warning in $warnings) { Write-Host "Aviso: $warning" -ForegroundColor Yellow }
    if ($grantsMigrated) { Write-Host 'Permisos migrados a v2 (target_id + target_type).' }
    if ($stateMigrated) { Write-Host 'Estado migrado (entrevista_version + pasos_completados).' }
    if ($rulesChanged) {
        Write-Host 'Reglas nuevas o modificadas: requieren aceptación antes de escribir.' -ForegroundColor Yellow
    }
    if ($doctorCode -ne 0) {
        Write-Host 'Diagnóstico con fallos: la skill queda en modo lectura.' -ForegroundColor Red
    }
    Write-Host ''
}

exit $doctorCode
