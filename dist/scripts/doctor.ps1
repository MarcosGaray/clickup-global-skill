#Requires -Version 5.1
<#
.SYNOPSIS
    Diagnóstico de clickup-global-skill.

.DESCRIPTION
    Valida configuración, motor, permisos, proyectos, documentación y zonas
    restringidas. Funciona con token (API) o sin token (evidencia MCP).

    Sin token no falla: acepta la evidencia que el agente registró al verificar
    por MCP. Sin token y sin evidencia, advierte, no bloquea.

.PARAMETER Offline
    Valida solo estructura, sin llamadas de red.

.EXAMPLE
    .\doctor.ps1
    .\doctor.ps1 -Offline
    .\doctor.ps1 -Json
#>

param(
    [switch]$Offline,
    [switch]$Json
)

Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot 'ClickUpConfig.ps1')
. (Join-Path $PSScriptRoot 'ClickUpApi.ps1')
. (Join-Path $PSScriptRoot 'ClickUpTime.ps1')

$engineRoot = Split-Path -Parent $PSScriptRoot
$script:checks = New-Object System.Collections.ArrayList

function Add-Check {
    param([string]$Name, [string]$Status, [string]$Detail = '')
    [void]$script:checks.Add([pscustomobject]@{ Check = $Name; Status = $Status; Detail = $Detail })
}

function Read-EngineJson {
    param([string]$Name)
    $path = Join-Path $engineRoot $Name
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $raw = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
    return ($raw | ConvertFrom-Json)
}

function Get-SkillFrontmatter {
    param([string[]]$Lines)
    $map = @{}
    if ($Lines.Length -lt 3) { return $map }
    if ($Lines[0].Trim() -ne '---') { return $map }
    for ($i = 1; $i -lt $Lines.Length; $i++) {
        $line = $Lines[$i].Trim()
        if ($line -eq '---') { break }
        if ($line -match '^([A-Za-z0-9_-]+):\s*(.*)$') {
            $map[$Matches[1]] = $Matches[2].Trim().Trim('"').Trim("'")
        }
    }
    return $map
}

function Get-ClickUpEvidence {
    $path = Join-Path (Get-ClickUpConfigRoot) 'evidence\mcp.json'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return (Read-ClickUpJson -Path $path)
}

function Get-EvidenceAgeDays {
    param($Evidence)
    $generated = [string](Get-Prop $Evidence 'generated' '')
    if (-not $generated) { return 9999 }
    try {
        $when = [DateTimeOffset]::Parse($generated, [System.Globalization.CultureInfo]::InvariantCulture)
        return [int][Math]::Floor(([DateTimeOffset]::Now - $when).TotalDays)
    }
    catch { return 9999 }
}

function Find-EvidenceList {
    param($Evidence, [string]$Id)
    foreach ($item in @(Get-Prop $Evidence 'lists' @())) {
        if ([string](Get-Prop $item 'id' '') -eq $Id) { return $item }
    }
    return $null
}

function Find-EvidenceDoc {
    param($Evidence, [string]$Id)
    foreach ($item in @(Get-Prop $Evidence 'docs' @())) {
        if ([string](Get-Prop $item 'id' '') -eq $Id) { return $item }
    }
    return $null
}

# --- Configuración ---

$profile = Get-ClickUpProfile
if ($null -eq $profile) {
    Add-Check 'Configuración' 'FAIL' 'No existe profile.json. Ejecutá la entrevista de configuración.'
}
else {
    $configRoot = Get-ClickUpConfigRoot
    Add-Check 'Configuración' 'OK' $configRoot
    if ($configRoot -match '\\\.config\\clickup-noc$') {
        Add-Check 'Configuración legada' 'WARN' 'La raíz heredada sigue en uso. Migrar con scripts\update.ps1.'
    }
}

$shapeErrors = Test-ClickUpProfileShape -Profile $profile
if ($shapeErrors.Count -eq 0) {
    Add-Check 'Perfil' 'OK' 'Forma válida'
}
else {
    Add-Check 'Perfil' 'FAIL' (($shapeErrors | Select-Object -First 3) -join ' | ')
}

$state = Get-ClickUpState
if ($null -eq $state) {
    Add-Check 'Estado' 'FAIL' 'No existe state.json.'
}
elseif (-not (Test-ClickUpSetupComplete)) {
    Add-Check 'Configuración completa' 'WARN' "Paso actual: $(Get-Prop (Get-Prop $state 'setup') 'paso' 'desconocido'). Solo se permite la entrevista."
}
else {
    Add-Check 'Configuración completa' 'OK' 'Entrevista completada'
}

# --- Motor ---

$versionFile = Join-Path $engineRoot 'VERSION'
$installedVersion = ''
if (Test-Path -LiteralPath $versionFile) {
    $installedVersion = [System.IO.File]::ReadAllText($versionFile, [System.Text.Encoding]::UTF8).Trim()
}

$manifest = Read-EngineJson 'MANIFEST.json'
if ($null -eq $manifest) {
    Add-Check 'Manifiesto' 'WARN' 'No existe MANIFEST.json en la instalación.'
}
else {
    $manifestVersion = [string](Get-Prop $manifest 'version' '')
    if ($installedVersion -and $manifestVersion -and $installedVersion -ne $manifestVersion) {
        Add-Check 'Manifiesto' 'FAIL' "VERSION $installedVersion no coincide con el manifiesto $manifestVersion."
    }
    else {
        Add-Check 'Manifiesto' 'OK' "Versión $manifestVersion"
    }
}

$rulesManifest = Read-EngineJson 'rules-manifest.json'
if ($null -eq $rulesManifest) {
    Add-Check 'Reglas' 'FAIL' 'No existe rules-manifest.json.'
}
else {
    $ruleVersion = [string](Get-Prop $rulesManifest 'version' '')
    $acceptedVersion = ''
    $accepted = @()
    if ($null -ne $state) {
        $reglas = Get-Prop $state 'reglas'
        $acceptedVersion = [string](Get-Prop $reglas 'version_manifiesto' '')
        $accepted = @(Get-Prop $reglas 'aceptadas' @())
    }

    if ($acceptedVersion -ne $ruleVersion) {
        Add-Check 'Reglas aceptadas' 'WARN' "Manifiesto $ruleVersion, aceptado $acceptedVersion. Se requiere aceptación antes de escribir."
    }
    else {
        $missing = @()
        foreach ($rule in @(Get-Prop $rulesManifest 'rules' @())) {
            $id = [string](Get-Prop $rule 'id' '')
            if ($id -and ($accepted -notcontains $id)) { $missing += $id }
        }
        if ($missing.Count -gt 0) {
            Add-Check 'Reglas aceptadas' 'WARN' ("Faltan aceptar: " + ($missing -join ', '))
        }
        else {
            Add-Check 'Reglas aceptadas' 'OK' "$($accepted.Count) reglas"
        }
    }
}

# --- Permisos ---

$grantsDoc = Get-ClickUpGrantsDocument
$activeGrants = @(Get-Prop $grantsDoc 'grants' @() | Where-Object { (Get-Prop $_ 'estado' '') -eq 'vigente' })
if ($activeGrants.Count -eq 0) {
    Add-Check 'Permisos' 'WARN' 'Sin permisos vigentes: la skill solo puede leer.'
}
else {
    Add-Check 'Permisos' 'OK' "$($activeGrants.Count) permisos vigentes"
}

# --- Zonas restringidas ---

$sensitive = @()
$sensitiveIds = @{}
if ($null -ne $profile) {
    $sensitive = @(Get-Prop $profile 'sensitive' @())
}

if ($sensitive.Count -eq 0) {
    Add-Check 'Zonas restringidas' 'OK' 'Ninguna declarada'
}
else {
    foreach ($zone in $sensitive) {
        $zoneId = [string](Get-Prop $zone 'id' '')
        if ($zoneId) { $sensitiveIds[$zoneId] = $true }
    }

    $contradictions = @()
    foreach ($grant in $activeGrants) {
        $grantTarget = Get-ClickUpGrantTarget -Grant $grant
        if ($grantTarget.id -and $sensitiveIds.ContainsKey($grantTarget.id)) {
            $contradictions += "permiso vigente sobre $($grantTarget.id)"
        }
    }

    if ($contradictions.Count -gt 0) {
        Add-Check 'Zonas restringidas' 'FAIL' ("Contradicción: " + ($contradictions -join ', '))
    }
    else {
        Add-Check 'Zonas restringidas' 'OK' ("{0} declaradas, sin permisos" -f $sensitive.Count)
    }
}

# --- Skills de proyecto ---

if ($null -ne $profile) {
    foreach ($proyecto in @(Get-Prop $profile 'proyectos' @())) {
        $slug = [string](Get-Prop $proyecto 'slug' '')
        $root = [string](Get-Prop $proyecto 'root' '')
        if (-not $root) { continue }

        if (-not (Test-Path -LiteralPath $root)) {
            Add-Check "Proyecto $slug" 'WARN' "El directorio no existe en esta máquina: $root"
            continue
        }

        $skillsDir = Join-Path $root '.agents\skills'
        $newOwn = @()
        $legacyOwn = @()
        $foreign = @()
        if (Test-Path -LiteralPath $skillsDir) {
            $newOwn = @(Get-ChildItem -LiteralPath $skillsDir -Directory -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -like 'clickup-global-skill-*' })
            $legacyOwn = @(Get-ChildItem -LiteralPath $skillsDir -Directory -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -like 'clickup-noc-*' })
            $foreign = @(Get-ChildItem -LiteralPath $skillsDir -Directory -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -like 'clickup*' -and $_.Name -notlike 'clickup-global-skill*' -and $_.Name -notlike 'clickup-noc-*' })
        }

        $own = @(if ($newOwn.Count -gt 0) { $newOwn } else { $legacyOwn })
        if ($legacyOwn.Count -gt 0) {
            Add-Check "Proyecto $slug" 'WARN' 'Extensión heredada clickup-noc-*: migrar con scripts\update.ps1.'
        }

        if ($own.Count -eq 0) {
            Add-Check "Proyecto $slug" 'FAIL' 'Falta la skill de extensión obligatoria (.agents/skills/clickup-global-skill-<slug> o clickup-noc-<slug>).'
            continue
        }

        foreach ($dir in $own) {
            $skillFile = Join-Path $dir.FullName 'SKILL.md'
            if (-not (Test-Path -LiteralPath $skillFile)) {
                Add-Check "Proyecto $slug" 'FAIL' "La carpeta $($dir.Name) no tiene SKILL.md."
                continue
            }

            $lines = [System.IO.File]::ReadAllLines($skillFile, [System.Text.Encoding]::UTF8)
            $front = Get-SkillFrontmatter -Lines $lines
            $extends = [string]$front['extends']
            if ($extends -eq 'clickup-noc') {
                Add-Check "Proyecto $slug" 'WARN' "$($dir.Name) usa extends: clickup-noc. Migrar con scripts\update.ps1."
            }
            elseif ($extends -ne 'clickup-global-skill') {
                Add-Check "Proyecto $slug" 'FAIL' "$($dir.Name) no declara extends: clickup-global-skill."
                continue
            }

            $declared = [string](Get-Prop $proyecto 'skill' '')
            if ($declared -and $declared -ne $dir.Name) {
                Add-Check "Proyecto $slug" 'FAIL' "El perfil declara '$declared' pero la carpeta es '$($dir.Name)'."
                continue
            }

            $requires = [string]$front['requires']
            if ($requires -and $installedVersion) {
                $min = ($requires -replace '^[>=<\s]+', '').Trim()
                try {
                    if ([version]$installedVersion -lt [version]$min) {
                        Add-Check "Proyecto $slug" 'FAIL' "Requiere clickup-global-skill $requires y está instalado $installedVersion."
                        continue
                    }
                }
                catch {
                    Add-Check "Proyecto $slug" 'WARN' "No se pudo interpretar requires: $requires"
                }
            }

            if ($foreign.Count -gt 0) {
                Add-Check "Proyecto $slug" 'OK' ("Extensión {0} ({1} líneas). Se aplica la extensión; el skill previo queda intacto." -f $dir.Name, $lines.Length)
            }
            else {
                Add-Check "Proyecto $slug" 'OK' ("Extensión {0} ({1} líneas)" -f $dir.Name, $lines.Length)
            }
        }
    }
}

# --- Documentación ---

$docs = @()
if ($null -ne $profile) { $docs = @(Get-Prop $profile 'docs' @()) }
if ($docs.Count -eq 0) {
    Add-Check 'Documentación' 'SKIP' 'Sin documentos declarados'
}
else {
    Add-Check 'Documentación' 'OK' ("{0} documentos declarados" -f $docs.Count)

    $docIds = @($docs | ForEach-Object { [string](Get-Prop $_ 'id' '') })
    $docOnList = @()
    foreach ($grant in $activeGrants) {
        $grantTarget = Get-ClickUpGrantTarget -Grant $grant
        if ($grantTarget.type -eq 'doc' -and ($docIds -notcontains $grantTarget.id)) {
            Add-Check 'Documentación' 'WARN' "Permiso documentar sobre $($grantTarget.id), que no está declarado."
        }
        $ops = @(Get-Prop $grant 'operaciones' @())
        if ($grantTarget.type -eq 'list' -and ($ops -contains 'documentar')) {
            $docOnList += $grantTarget.id
        }
    }
    if ($docOnList.Count -gt 0) {
        Add-Check 'Documentación' 'WARN' ("{0} permisos 'documentar' sobre listas. Deben otorgarse sobre el documento." -f $docOnList.Count)
    }
}

foreach ($zone in $sensitive) {
    $docId = [string](Get-Prop $zone 'doc_id' '')
    if (-not $docId) { continue }
    $known = @($docs | ForEach-Object { [string](Get-Prop $_ 'id' '') })
    if ($known -notcontains $docId) {
        Add-Check 'Zonas restringidas' 'WARN' "La zona $(Get-Prop $zone 'id' '') referencia el documento $docId, que no está declarado."
    }
}

# --- Tiempo ---

try {
    $pending = @(Get-ClickUpPendingTimeEntries)
    if ($pending.Count -gt 0) {
        Add-Check 'Tiempo' 'WARN' ("{0} entradas cerradas sin enviar. Se confirman una por una." -f $pending.Count)
    }
    else {
        Add-Check 'Tiempo' 'OK' 'Sin entradas pendientes'
    }

    $running = Get-ClickUpRunningEntry
    if ($null -ne $running) {
        Add-Check 'Tiempo local' 'WARN' ("Entrada activa: {0} desde {1}" -f (Get-Prop $running 'phase' ''), (Get-Prop $running 'start' ''))
    }
}
catch {
    Add-Check 'Tiempo' 'WARN' $_.Exception.Message
}

# --- Instalaciones ---

$installations = @()
if ($null -ne $state) { $installations = @(Get-Prop $state 'instalaciones' @()) }
if ($installations.Count -gt 1) {
    $drift = @()
    foreach ($item in $installations) {
        $dir = [string](Get-Prop $item 'target_dir' '')
        if (-not $dir) { continue }
        $versionFileForTarget = Join-Path $dir 'VERSION'
        $targetVersion = if (Test-Path -LiteralPath $versionFileForTarget) {
            [System.IO.File]::ReadAllText($versionFileForTarget, [System.Text.Encoding]::UTF8).Trim()
        }
        else { '?' }
        if ($targetVersion -ne $installedVersion) {
            $drift += ("{0}={1}" -f (Get-Prop $item 'agente' '?'), $targetVersion)
        }
    }

    if ($drift.Count -gt 0) {
        Add-Check 'Instalaciones' 'WARN' ("Versiones distintas: esta {0}; {1}" -f $installedVersion, ($drift -join ', '))
    }
    else {
        Add-Check 'Instalaciones' 'OK' ("{0} destinos en {1}" -f $installations.Count, $installedVersion)
    }
}

# --- Red ---

if ($Offline) {
    Add-Check 'Conexión' 'SKIP' 'Modo sin red'
}
else {
    $tokenPath = Get-ClickUpTokenPath
    $hasToken = ((Test-Path -LiteralPath $tokenPath) -or [bool]$env:CLICKUP_GLOBAL_TOKEN -or [bool]$env:CLICKUP_NOC_TOKEN)

    if ($hasToken) {
        Add-Check 'Token' 'OK' 'Presente: validación por API'
    }
    else {
        Add-Check 'Token' 'SKIP' 'Sin token: validación por evidencia MCP'
    }

    $teamId = ''
    if ($null -ne $profile) { $teamId = [string](Get-Prop (Get-Prop $profile 'empresa') 'team_id' '') }

    if ($hasToken) {
        try {
            $user = Test-ClickUpConnection
            $tz = [string](Get-Prop $user 'timezone' '')
            if ($tz) {
                Add-Check 'Identidad' 'OK' ("{0} <{1}> {2}" -f (Get-Prop $user 'username' ''), (Get-Prop $user 'email' ''), $tz)
            }
            else {
                Add-Check 'Identidad' 'FAIL' 'El usuario no tiene zona horaria definida.'
            }
        }
        catch {
            Add-Check 'Identidad' 'FAIL' $_.Exception.Message
        }

        $nativeTimer = Get-ClickUpNativeTimer
        if ($null -ne $nativeTimer) {
            Add-Check 'Cronómetro nativo' 'WARN' 'Activo. El agente no lo inicia ni lo detiene.'
        }
        else {
            Add-Check 'Cronómetro nativo' 'OK' 'Sin cronómetro activo'
        }

        if ($teamId) {
            try {
                $teams = Invoke-ClickUpApi -Method GET -Path 'team'
                $ids = @(@($teams.teams) | ForEach-Object { [string](Get-Prop $_ 'id' '') })
                if ($ids -contains $teamId) {
                    Add-Check 'Workspace' 'OK' "team $teamId accesible"
                }
                else {
                    Add-Check 'Workspace' 'FAIL' "team $teamId no aparece en la lista de workspaces accesibles."
                }
            }
            catch {
                Add-Check 'Workspace' 'FAIL' $_.Exception.Message
            }
        }

        foreach ($area in @(Get-Prop $profile 'areas' @())) {
            $areaName = [string](Get-Prop $area 'nombre' (Get-Prop $area 'id' ''))
            foreach ($listId in @(Get-Prop $area 'list_ids' @())) {
                $listId = [string]$listId
                try {
                    $list = Invoke-ClickUpApi -Method GET -Path "list/$listId"

                    $spaceId = [string](Get-Prop (Get-Prop $list 'space') 'id' '')
                    $declaredSpace = [string](Get-Prop $area 'space_id' '')
                    if ($declaredSpace -and $spaceId -and $declaredSpace -ne $spaceId) {
                        Add-Check "Área $areaName" 'FAIL' "La lista $listId pertenece al space $spaceId, no a $declaredSpace."
                        continue
                    }

                    $folderId = [string](Get-Prop (Get-Prop $list 'folder') 'id' '')
                    $declaredFolders = @(Get-Prop $area 'folder_ids' @())
                    if ($folderId -and $declaredFolders.Count -gt 0 -and ($declaredFolders -notcontains $folderId)) {
                        Add-Check "Área $areaName" 'FAIL' "La lista $listId pertenece a la carpeta $folderId, no declarada."
                        continue
                    }

                    $statusNames = @(@(Get-Prop $list 'statuses' @()) | ForEach-Object { [string](Get-Prop $_ 'status' '') })
                    $badStatus = @()
                    $estados = Get-Prop $area 'estados'
                    if ($null -ne $estados) {
                        foreach ($p in $estados.PSObject.Properties) {
                            $wanted = [string]$p.Value
                            if ($wanted -and ($statusNames -notcontains $wanted)) { $badStatus += $wanted }
                        }
                    }
                    if ($badStatus.Count -gt 0) {
                        Add-Check "Área $areaName" 'FAIL' ("Estados inexistentes en la lista {0}: {1}" -f $listId, ($badStatus -join ', '))
                        continue
                    }

                    $fieldIds = @()
                    $fieldsReadable = $true
                    try {
                        $fieldsResp = Invoke-ClickUpApi -Method GET -Path "list/$listId/field"
                        $fieldIds = @(@(Get-Prop $fieldsResp 'fields' @()) | ForEach-Object { [string](Get-Prop $_ 'id' '') })
                    }
                    catch {
                        $fieldsReadable = $false
                    }

                    $badFields = @()
                    $campos = Get-Prop $area 'campos'
                    if ($fieldsReadable -and $null -ne $campos) {
                        foreach ($p in $campos.PSObject.Properties) {
                            $wanted = [string]$p.Value
                            if ($wanted -and ($fieldIds -notcontains $wanted)) { $badFields += "$($p.Name)=$wanted" }
                        }
                    }
                    elseif (-not $fieldsReadable) {
                        Add-Check "Área $areaName" 'WARN' "No se pudieron leer los campos de la lista $listId."
                    }

                    if ($badFields.Count -gt 0) {
                        Add-Check "Área $areaName" 'FAIL' ("Campos inexistentes en la lista {0}: {1}" -f $listId, ($badFields -join ', '))
                        continue
                    }

                    Add-Check "Área $areaName" 'OK' ("lista {0} · {1} estados · {2} campos" -f $listId, $statusNames.Count, $fieldIds.Count)
                }
                catch {
                    Add-Check "Área $areaName" 'FAIL' "No se pudo leer la lista $($listId): $($_.Exception.Message)"
                }
            }
        }

        foreach ($doc in $docs) {
            $docId = [string](Get-Prop $doc 'id' '')
            $docName = [string](Get-Prop $doc 'nombre' $docId)
            if (-not $teamId -or -not $docId) { continue }
            try {
                $remote = Invoke-ClickUpApi -Method GET -BaseUrl (Get-ClickUpApiBaseV3) -Path "workspaces/$teamId/docs/$docId"
                Add-Check "Documento $docName" 'OK' "Doc $docId accesible"
            }
            catch {
                Add-Check "Documento $docName" 'FAIL' "No se pudo leer el doc $($docId): $($_.Exception.Message)"
            }
        }
    }
    else {
        $evidence = Get-ClickUpEvidence
        if ($null -eq $evidence) {
            Add-Check 'Evidencia MCP' 'WARN' 'Sin token y sin evidencia. El cierre de la entrevista exige evidencia.'
        }
        else {
            $age = Get-EvidenceAgeDays -Evidence $evidence
            if ($age -gt 30) {
                Add-Check 'Evidencia MCP' 'WARN' "Tiene $age días. Conviene volver a verificar con MCP."
            }
            else {
                Add-Check 'Evidencia MCP' 'OK' "Registrada hace $age días"
            }

            $evUser = Get-Prop $evidence 'user'
            $evTz = [string](Get-Prop $evUser 'timezone' '')
            if ($evTz) {
                Add-Check 'Identidad' 'OK' ("{0} <{1}> {2} (MCP)" -f (Get-Prop $evUser 'username' ''), (Get-Prop $evUser 'email' ''), $evTz)
            }
            else {
                Add-Check 'Identidad' 'WARN' 'La evidencia no incluye zona horaria.'
            }

            $evWorkspace = [string](Get-Prop (Get-Prop $evidence 'workspace') 'id' '')
            if ($teamId -and $evWorkspace -and $teamId -ne $evWorkspace) {
                Add-Check 'Workspace' 'FAIL' "La evidencia es del workspace $evWorkspace, no de $teamId."
            }
            elseif ($teamId) {
                Add-Check 'Workspace' 'OK' "team $teamId verificado por MCP"
            }

            foreach ($area in @(Get-Prop $profile 'areas' @())) {
                $areaName = [string](Get-Prop $area 'nombre' (Get-Prop $area 'id' ''))
                foreach ($listId in @(Get-Prop $area 'list_ids' @())) {
                    $listId = [string]$listId
                    $evList = Find-EvidenceList -Evidence $evidence -Id $listId
                    if ($null -eq $evList) {
                        Add-Check "Área $areaName" 'FAIL' "La lista $listId no está en la evidencia MCP."
                        continue
                    }

                    $evStatuses = @(Get-Prop $evList 'statuses' @())
                    $badStatus = @()
                    $estados = Get-Prop $area 'estados'
                    if ($null -ne $estados) {
                        foreach ($p in $estados.PSObject.Properties) {
                            $wanted = [string]$p.Value
                            if ($wanted -and ($evStatuses -notcontains $wanted)) { $badStatus += $wanted }
                        }
                    }
                    if ($badStatus.Count -gt 0) {
                        Add-Check "Área $areaName" 'FAIL' ("Estados no verificados para {0}: {1}" -f $listId, ($badStatus -join ', '))
                        continue
                    }

                    $evFields = @(Get-Prop $evList 'fields' @())
                    $badFields = @()
                    $campos = Get-Prop $area 'campos'
                    if ($null -ne $campos) {
                        foreach ($p in $campos.PSObject.Properties) {
                            $wanted = [string]$p.Value
                            if ($wanted -and ($evFields -notcontains $wanted)) { $badFields += "$($p.Name)=$wanted" }
                        }
                    }
                    if ($badFields.Count -gt 0) {
                        Add-Check "Área $areaName" 'FAIL' ("Campos no verificados para {0}: {1}" -f $listId, ($badFields -join ', '))
                        continue
                    }

                    Add-Check "Área $areaName" 'OK' ("lista {0} verificada por MCP · {1} estados · {2} campos" -f $listId, $evStatuses.Count, $evFields.Count)
                }
            }

            foreach ($doc in $docs) {
                $docId = [string](Get-Prop $doc 'id' '')
                $docName = [string](Get-Prop $doc 'nombre' $docId)
                if (-not $docId) { continue }
                if ($null -ne (Find-EvidenceDoc -Evidence $evidence -Id $docId)) {
                    Add-Check "Documento $docName" 'OK' "Doc $docId verificado por MCP"
                }
                else {
                    Add-Check "Documento $docName" 'FAIL' "El doc $docId no está en la evidencia MCP."
                }
            }
        }
    }
}

# --- Salida ---

$failures = @($script:checks | Where-Object { $_.Status -eq 'FAIL' })
$warnings = @($script:checks | Where-Object { $_.Status -eq 'WARN' })

if ($Json) {
    [pscustomobject]@{
        ok       = ($failures.Count -eq 0)
        failures = $failures.Count
        warnings = $warnings.Count
        checks   = $script:checks
    } | ConvertTo-Json -Depth 6
}
else {
    $script:checks | Format-Table -AutoSize Check, Status, Detail | Out-String -Width 200
    if ($failures.Count -gt 0) {
        Write-Host ("FALLOS: {0}. La skill queda en modo lectura." -f $failures.Count) -ForegroundColor Red
    }
    elseif ($warnings.Count -gt 0) {
        Write-Host ("Advertencias: {0}." -f $warnings.Count) -ForegroundColor Yellow
    }
    else {
        Write-Host 'Diagnóstico en verde.' -ForegroundColor Green
    }
}

if ($failures.Count -gt 0) { exit 1 }
exit 0
