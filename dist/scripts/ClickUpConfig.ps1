#Requires -Version 5.1
<#
.SYNOPSIS
    Configuración local de clickup-global-skill.

.DESCRIPTION
    Rutas, lectura y escritura atómica de profile.json, state.json y grants.json,
    validación de forma y control de permisos.

    La configuración vive FUERA del motor instalado. Este archivo nunca escribe
    dentro del directorio de la skill.
#>

Set-StrictMode -Version Latest

function Get-ClickUpCanonicalConfigRoot {
    if ($env:CLICKUP_GLOBAL_HOME -and $env:CLICKUP_GLOBAL_HOME.Trim()) {
        return [System.IO.Path]::GetFullPath($env:CLICKUP_GLOBAL_HOME)
    }
    return (Join-Path $env:USERPROFILE '.config\clickup-global-skill')
}

function Get-ClickUpLegacyConfigRoot {
    if ($env:CLICKUP_NOC_HOME -and $env:CLICKUP_NOC_HOME.Trim()) {
        return [System.IO.Path]::GetFullPath($env:CLICKUP_NOC_HOME)
    }
    if ($env:CLICKUP_GLOBAL_HOME -and $env:CLICKUP_GLOBAL_HOME.Trim()) {
        return (Join-Path ([System.IO.Path]::GetFullPath($env:CLICKUP_GLOBAL_HOME)) '.legacy')
    }
    return (Join-Path $env:USERPROFILE '.config\clickup-noc')
}

function Get-ClickUpConfigRoot {
    $canonical = Get-ClickUpCanonicalConfigRoot
    if ($env:CLICKUP_GLOBAL_HOME -and $env:CLICKUP_GLOBAL_HOME.Trim()) { return $canonical }
    $legacy = Get-ClickUpLegacyConfigRoot
    if (Test-Path -LiteralPath (Join-Path $canonical 'profile.json')) { return $canonical }
    if (Test-Path -LiteralPath (Join-Path $legacy 'profile.json')) { return $legacy }
    return $canonical
}

function Invoke-ClickUpConfigMigration {
    <#
    .SYNOPSIS
        Copia la configuración legada a la raíz nueva sin borrar la anterior.
    #>
    param([switch]$Force)

    $legacy = Get-ClickUpLegacyConfigRoot
    $canonical = Get-ClickUpCanonicalConfigRoot
    if ([System.IO.Path]::GetFullPath($legacy).TrimEnd('\') -eq [System.IO.Path]::GetFullPath($canonical).TrimEnd('\')) { return $false }
    if (-not (Test-Path -LiteralPath (Join-Path $legacy 'profile.json'))) { return $false }
    if ((Test-Path -LiteralPath (Join-Path $canonical 'profile.json')) -and -not $Force) { return $false }

    if (-not (Test-Path -LiteralPath $canonical)) {
        New-Item -ItemType Directory -Path $canonical -Force | Out-Null
    }

    foreach ($item in @(Get-ChildItem -LiteralPath $legacy -Force -ErrorAction SilentlyContinue)) {
        $dest = Join-Path $canonical $item.Name
        if ($item.PSIsContainer) {
            if (-not (Test-Path -LiteralPath $dest)) {
                Copy-Item -LiteralPath $item.FullName -Destination $dest -Recurse -Force
            }
            else {
                foreach ($file in @(Get-ChildItem -LiteralPath $item.FullName -Recurse -File -ErrorAction SilentlyContinue)) {
                    $rel = $file.FullName.Substring($item.FullName.Length).TrimStart('\')
                    $target = Join-Path $dest $rel
                    if (-not (Test-Path -LiteralPath $target)) {
                        $parent = Split-Path -Parent $target
                        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
                        Copy-Item -LiteralPath $file.FullName -Destination $target -Force
                    }
                }
            }
        }
        elseif (-not (Test-Path -LiteralPath $dest)) {
            Copy-Item -LiteralPath $item.FullName -Destination $dest -Force
        }
    }

    $marker = [ordered]@{
        desde   = $legacy
        hacia   = $canonical
        fecha   = (Get-Date).ToString('o')
        version = '2.0.0'
    }
    Write-ClickUpJson -Path (Join-Path $canonical 'migration.json') -Object $marker
    return $true
}

function Get-ClickUpConfigPath {
    param([Parameter(Mandatory = $true)][string]$Name)
    return (Join-Path (Get-ClickUpConfigRoot) $Name)
}

function Get-Prop {
    param($Object, [string]$Name, $Default = $null)
    if ($null -eq $Object) { return $Default }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $Default }
    if ($null -eq $prop.Value) { return $Default }
    return $prop.Value
}

function Read-ClickUpJson {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    return ($raw | ConvertFrom-Json)
}

function Write-ClickUpJson {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Object
    )
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $json = $Object | ConvertTo-Json -Depth 12
    $tmp = "$Path.tmp"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmp, $json, $utf8)
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function New-ClickUpConfig {
    <#
    .SYNOPSIS
        Crea la configuración si no existe. Nunca sobrescribe.
    #>
    param([switch]$Force)

    $null = Invoke-ClickUpConfigMigration
    $root = Get-ClickUpConfigRoot
    foreach ($d in @($root, (Join-Path $root 'proposals'), (Join-Path $root 'pending_registry'), (Join-Path $root '_conflicts'))) {
        if (-not (Test-Path -LiteralPath $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }

    $profilePath = Join-Path $root 'profile.json'
    if (-not (Test-Path -LiteralPath $profilePath) -or $Force) {
        $skeleton = [ordered]@{
            schema_version = 1
            empresa        = [ordered]@{ team_id = ''; nombre = '' }
            workspaces     = [ordered]@{ principal = ''; habilitados = @() }
            canales        = [ordered]@{ mcp = $true; api = $false }
            areas          = @()
            proyectos      = @()
            propuestas     = [ordered]@{ list_id = '' }
        }
        Write-ClickUpJson -Path $profilePath -Object $skeleton
    }

    $statePath = Join-Path $root 'state.json'
    if (-not (Test-Path -LiteralPath $statePath) -or $Force) {
        $state = [ordered]@{
            setup  = [ordered]@{ paso = 'no_iniciado'; completo = $false; fecha = $null }
            motor  = [ordered]@{ version = '0.0.0'; perfil_esquema = 1; ultimo_chequeo = $null; version_remota = '' }
            reglas = [ordered]@{ aceptadas = @(); version_manifiesto = '' }
        }
        Write-ClickUpJson -Path $statePath -Object $state
    }

    $grantsPath = Join-Path $root 'grants.json'
    if (-not (Test-Path -LiteralPath $grantsPath) -or $Force) {
        $grants = [ordered]@{ schema_version = 2; grants = @() }
        Write-ClickUpJson -Path $grantsPath -Object $grants
    }

    return $root
}

function Get-ClickUpProfile {
    return (Read-ClickUpJson -Path (Get-ClickUpConfigPath 'profile.json'))
}

function Get-ClickUpState {
    return (Read-ClickUpJson -Path (Get-ClickUpConfigPath 'state.json'))
}

function Get-ClickUpGrantsDocument {
    $doc = Read-ClickUpJson -Path (Get-ClickUpConfigPath 'grants.json')
    if ($null -eq $doc) {
        return [pscustomobject]@{ schema_version = 2; grants = @() }
    }
    return $doc
}

function Get-ClickUpGrantTarget {
    param($Grant)
    $target = [string](Get-Prop $Grant 'target_id' '')
    if (-not $target) { $target = [string](Get-Prop $Grant 'list_id' '') }
    $type = [string](Get-Prop $Grant 'target_type' '')
    if (-not $type) { $type = 'list' }
    return [pscustomobject]@{ id = $target; type = $type }
}

function Update-ClickUpGrantsSchema {
    <#
    .SYNOPSIS
        Migra grants v1 (list_id) a v2 (target_id + target_type). Aditiva.
    #>
    param([string]$Path)

    if (-not $Path) { $Path = Get-ClickUpConfigPath 'grants.json' }
    if (-not (Test-Path -LiteralPath $Path)) { return $false }

    $doc = Read-ClickUpJson -Path $Path
    if ($null -eq $doc) { return $false }

    $grants = @(Get-Prop $doc 'grants' @())
    $changed = $false

    foreach ($g in $grants) {
        if (-not (Get-Prop $g 'target_id' '')) {
            $legacy = [string](Get-Prop $g 'list_id' '')
            if ($legacy) {
                $g | Add-Member -NotePropertyName 'target_id' -NotePropertyValue $legacy -Force
                $g | Add-Member -NotePropertyName 'target_type' -NotePropertyValue 'list' -Force
                $changed = $true
            }
        }
    }

    if ((Get-Prop $doc 'schema_version' 0) -lt 2) {
        $doc | Add-Member -NotePropertyName 'schema_version' -NotePropertyValue 2 -Force
        $changed = $true
    }

    if ($changed) {
        Write-ClickUpJson -Path $Path -Object $doc
    }
    return $changed
}

function Update-ClickUpStateSchema {
    <#
    .SYNOPSIS
        Agrega entrevista_version y pasos_completados a estados anteriores.
    #>
    param([string]$Path)

    if (-not $Path) { $Path = Get-ClickUpConfigPath 'state.json' }
    if (-not (Test-Path -LiteralPath $Path)) { return $false }

    $state = Read-ClickUpJson -Path $Path
    if ($null -eq $state) { return $false }
    $setup = Get-Prop $state 'setup'
    if ($null -eq $setup) { return $false }

    $changed = $false

    if ($null -eq $setup.PSObject.Properties['entrevista_version']) {
        $setup | Add-Member -NotePropertyName 'entrevista_version' -NotePropertyValue 2 -Force
        $changed = $true
    }

    if ($null -eq $setup.PSObject.Properties['pasos_completados']) {
        $map = @{
            'no_iniciado' = @()
            'mcp_ok'      = @('entorno', 'mcp')
            'api_ok'      = @('entorno', 'mcp', 'api')
            'lectura_ok'  = @('entorno', 'mcp', 'api', 'lectura')
            'rol'         = @('entorno', 'mcp', 'api', 'lectura', 'rol')
            'areas'       = @('entorno', 'mcp', 'api', 'lectura', 'rol', 'areas')
            'sensibles'   = @('entorno', 'mcp', 'api', 'lectura', 'rol', 'areas', 'sensibles')
            'proyectos'   = @('entorno', 'mcp', 'api', 'lectura', 'rol', 'areas', 'proyectos')
            'permisos'    = @('entorno', 'mcp', 'api', 'lectura', 'rol', 'areas', 'proyectos', 'permisos')
            'completo'    = @('entorno', 'mcp', 'api', 'lectura', 'rol', 'areas', 'sensibles', 'proyectos', 'permisos', 'cierre')
        }
        $paso = [string](Get-Prop $setup 'paso' 'no_iniciado')
        $steps = if ($map.ContainsKey($paso)) { $map[$paso] } else { @() }
        $setup | Add-Member -NotePropertyName 'pasos_completados' -NotePropertyValue @($steps) -Force
        $changed = $true
    }

    if ($changed) {
        Write-ClickUpJson -Path $Path -Object $state
    }
    return $changed
}

function Get-ClickUpInstallations {
    $state = Get-ClickUpState
    if ($null -eq $state) { return @() }
    return @(Get-Prop $state 'instalaciones' @())
}

function Set-ClickUpInstallation {
    param(
        [string]$AgentName = '',
        [Parameter(Mandatory = $true)][string]$TargetDir,
        [string]$Version = '',
        [string]$SourceRepo = '',
        [string]$SourceRemote = ''
    )

    $statePath = Get-ClickUpConfigPath 'state.json'
    $state = Get-ClickUpState
    if ($null -eq $state) { return }

    $normalized = [System.IO.Path]::GetFullPath($TargetDir).TrimEnd('\')
    $list = New-Object System.Collections.ArrayList
    foreach ($item in @(Get-Prop $state 'instalaciones' @())) { [void]$list.Add($item) }

    $existing = $null
    foreach ($item in $list) {
        $dir = [string](Get-Prop $item 'target_dir' '')
        if (-not $dir) { continue }
        if ([System.IO.Path]::GetFullPath($dir).TrimEnd('\') -eq $normalized) {
            $existing = $item
            break
        }
    }

    if ($null -ne $existing) {
        if ($AgentName) { $existing.agente = $AgentName }
        if ($Version) { $existing.version = $Version }
        if ($SourceRepo) { $existing | Add-Member -NotePropertyName 'source_repo' -NotePropertyValue $SourceRepo -Force }
        if ($SourceRemote) { $existing | Add-Member -NotePropertyName 'source_remote' -NotePropertyValue $SourceRemote -Force }
        $existing.registrado = (Get-Date).ToString('o')
    }
    else {
        $name = if ($AgentName) { $AgentName } else { 'desconocido' }
        $entry = [ordered]@{
            agente     = $name
            target_dir = $normalized
            version    = $Version
            registrado = (Get-Date).ToString('o')
        }
        if ($SourceRepo) { $entry['source_repo'] = $SourceRepo }
        if ($SourceRemote) { $entry['source_remote'] = $SourceRemote }
        [void]$list.Add([pscustomobject]$entry)
    }

    $state | Add-Member -NotePropertyName 'instalaciones' -NotePropertyValue @($list) -Force
    Write-ClickUpJson -Path $statePath -Object $state
}

function Remove-ClickUpInstallation {
    param([Parameter(Mandatory = $true)][string]$TargetDir)

    $statePath = Get-ClickUpConfigPath 'state.json'
    $state = Get-ClickUpState
    if ($null -eq $state) { return }

    $normalized = [System.IO.Path]::GetFullPath($TargetDir).TrimEnd('\')
    $list = New-Object System.Collections.ArrayList
    foreach ($item in @(Get-Prop $state 'instalaciones' @())) {
        $dir = [string](Get-Prop $item 'target_dir' '')
        if ($dir -and [System.IO.Path]::GetFullPath($dir).TrimEnd('\') -eq $normalized) { continue }
        [void]$list.Add($item)
    }

    $state | Add-Member -NotePropertyName 'instalaciones' -NotePropertyValue @($list) -Force
    Write-ClickUpJson -Path $statePath -Object $state
}

function Test-ClickUpSetupComplete {
    $state = Get-ClickUpState
    if ($null -eq $state) { return $false }
    $setup = Get-Prop $state 'setup'
    if ($null -eq $setup) { return $false }
    return ((Get-Prop $setup 'completo' $false) -eq $true)
}

function Set-ClickUpSetupStep {
    param(
        [Parameter(Mandatory = $true)][string]$Step,
        [switch]$Complete
    )
    $state = Get-ClickUpState
    if ($null -eq $state) { throw 'No existe state.json. Ejecutá New-ClickUpConfig primero.' }
    $setup = $state.setup
    $setup.paso = $Step
    $setup.completo = [bool]$Complete
    if ($Complete) { $setup.fecha = (Get-Date).ToString('o') }
    Write-ClickUpJson -Path (Get-ClickUpConfigPath 'state.json') -Object $state
}

function Add-ClickUpUnknownKeyErrors {
    param(
        $Object,
        [string[]]$Allowed,
        [string]$Context,
        $Errors
    )
    if ($null -eq $Object) { return }
    foreach ($p in $Object.PSObject.Properties) {
        if ($Allowed -notcontains $p.Name) {
            [void]$Errors.Add("${Context}: clave desconocida '$($p.Name)'.")
        }
    }
}

function Test-ClickUpProfileShape {
    <#
    .SYNOPSIS
        Validación mínima del perfil. Devuelve una lista de errores.
    #>
    param($Profile)

    $errors = New-Object System.Collections.ArrayList

    if ($null -eq $Profile) {
        [void]$errors.Add('profile.json no existe o está vacío.')
        return , $errors
    }

    if ((Get-Prop $Profile 'schema_version' 0) -ne 1) {
        [void]$errors.Add('schema_version debe ser 1.')
    }

    $empresa = Get-Prop $Profile 'empresa'
    if ($null -eq $empresa) {
        [void]$errors.Add('Falta empresa.')
    }
    else {
        if (-not (Get-Prop $empresa 'team_id' '')) { [void]$errors.Add('Falta empresa.team_id.') }
        if (-not (Get-Prop $empresa 'nombre' '')) { [void]$errors.Add('Falta empresa.nombre.') }
    }

    $workspaces = Get-Prop $Profile 'workspaces'
    if ($null -eq $workspaces) {
        [void]$errors.Add('Falta workspaces.')
    }
    else {
        $principal = Get-Prop $workspaces 'principal' ''
        if (-not $principal) { [void]$errors.Add('Falta workspaces.principal.') }
        $habilitados = @(Get-Prop $workspaces 'habilitados' @())
        if ($principal -and ($habilitados -notcontains $principal)) {
            [void]$errors.Add('workspaces.habilitados debe incluir el workspace principal.')
        }
    }

    $canales = Get-Prop $Profile 'canales'
    if ($null -eq $canales) { [void]$errors.Add('Falta canales.') }

    $areas = @(Get-Prop $Profile 'areas' @())
    if ($areas.Count -eq 0) {
        [void]$errors.Add('Debe haber al menos un área.')
    }
    $seen = @{}
    foreach ($area in $areas) {
        $id = Get-Prop $area 'id' ''
        if (-not $id) {
            [void]$errors.Add('Un área no tiene id.')
            continue
        }
        if ($id -notmatch '^[a-z0-9-]+$') {
            [void]$errors.Add("Área '$id': el id solo admite minúsculas, números y guiones.")
        }
        if ($seen.ContainsKey($id)) {
            [void]$errors.Add("Área '$id' duplicada.")
        }
        $seen[$id] = $true
        if (-not (Get-Prop $area 'nombre' '')) { [void]$errors.Add("Área '$id': falta nombre.") }
        $alcance = Get-Prop $area 'alcance' ''
        if ($alcance -notin @('propia', 'ajena')) {
            [void]$errors.Add("Área '$id': alcance debe ser propia o ajena.")
        }
        $lists = @(Get-Prop $area 'list_ids' @())
        if ($lists.Count -eq 0) { [void]$errors.Add("Área '$id': falta al menos una lista.") }
        $uso = Get-Prop $area 'uso'
        if ($null -ne $uso -and ($uso -notin @('trabajo', 'solicitudes'))) {
            [void]$errors.Add("Área '$id': uso debe ser trabajo o solicitudes.")
        }
    }

    foreach ($doc in @(Get-Prop $Profile 'docs' @())) {
        $docId = Get-Prop $doc 'id' ''
        if (-not $docId) { [void]$errors.Add('Un documento no tiene id.') }
        if (-not (Get-Prop $doc 'nombre' '')) { [void]$errors.Add("Documento '$docId': falta nombre.") }
    }

    $sensitiveIds = @{}
    foreach ($zone in @(Get-Prop $Profile 'sensitive' @())) {
        $zoneId = Get-Prop $zone 'id' ''
        if (-not $zoneId) { [void]$errors.Add('Una zona restringida no tiene id.'); continue }
        if ($sensitiveIds.ContainsKey($zoneId)) { [void]$errors.Add("Zona restringida '$zoneId' duplicada.") }
        $sensitiveIds[$zoneId] = $true
        $tipo = Get-Prop $zone 'tipo' ''
        if ($tipo -notin @('page', 'doc', 'list', 'task', 'comment')) {
            [void]$errors.Add("Zona restringida '$zoneId': tipo inválido.")
        }
        $clase = Get-Prop $zone 'clase' ''
        if ($clase -notin @('credenciales', 'personal', 'contractual', 'otro')) {
            [void]$errors.Add("Zona restringida '$zoneId': clase inválida.")
        }
    }

    foreach ($area in $areas) {
        $areaId = Get-Prop $area 'id' ''
        foreach ($listId in @(Get-Prop $area 'list_ids' @())) {
            if ($sensitiveIds.ContainsKey([string]$listId)) {
                [void]$errors.Add("Área '$areaId': la lista $listId está declarada como zona restringida.")
            }
        }
    }

    foreach ($proyecto in @(Get-Prop $Profile 'proyectos' @())) {
        $slug = Get-Prop $proyecto 'slug' ''
        if (-not $slug) { [void]$errors.Add('Un proyecto no tiene slug.') }
        if (-not (Get-Prop $proyecto 'root' '')) { [void]$errors.Add("Proyecto '$slug': falta root.") }
        if (-not (Get-Prop $proyecto 'area' '')) { [void]$errors.Add("Proyecto '$slug': falta area.") }
    }

    # Claves desconocidas. El esquema las prohíbe y esto las detecta sin dependencias.
    Add-ClickUpUnknownKeyErrors -Object $Profile -Context 'perfil' -Errors $errors -Allowed @(
        'schema_version', 'empresa', 'workspaces', 'canales', 'areas', 'proyectos', 'propuestas', 'time', 'docs', 'sensitive'
    )
    Add-ClickUpUnknownKeyErrors -Object (Get-Prop $Profile 'empresa') -Context 'empresa' -Errors $errors -Allowed @('team_id', 'nombre')
    Add-ClickUpUnknownKeyErrors -Object (Get-Prop $Profile 'workspaces') -Context 'workspaces' -Errors $errors -Allowed @('principal', 'habilitados')
    Add-ClickUpUnknownKeyErrors -Object (Get-Prop $Profile 'canales') -Context 'canales' -Errors $errors -Allowed @('mcp', 'api')
    Add-ClickUpUnknownKeyErrors -Object (Get-Prop $Profile 'propuestas') -Context 'propuestas' -Errors $errors -Allowed @('list_id')
    Add-ClickUpUnknownKeyErrors -Object (Get-Prop $Profile 'time') -Context 'time' -Errors $errors -Allowed @('min_segundos', 'fases')

    foreach ($area in $areas) {
        Add-ClickUpUnknownKeyErrors -Object $area -Context ("área '{0}'" -f (Get-Prop $area 'id' '')) -Errors $errors -Allowed @(
            'id', 'nombre', 'alcance', 'uso', 'space_id', 'folder_ids', 'list_ids', 'estados', 'campos', 'responsable_default'
        )
    }
    foreach ($proyecto in @(Get-Prop $Profile 'proyectos' @())) {
        Add-ClickUpUnknownKeyErrors -Object $proyecto -Context ("proyecto '{0}'" -f (Get-Prop $proyecto 'slug' '')) -Errors $errors -Allowed @('slug', 'root', 'area', 'skill', 'list_ids')
    }
    foreach ($doc in @(Get-Prop $Profile 'docs' @())) {
        Add-ClickUpUnknownKeyErrors -Object $doc -Context ("documento '{0}'" -f (Get-Prop $doc 'id' '')) -Errors $errors -Allowed @('id', 'nombre', 'uso')
    }
    foreach ($zone in @(Get-Prop $Profile 'sensitive' @())) {
        Add-ClickUpUnknownKeyErrors -Object $zone -Context ("zona '{0}'" -f (Get-Prop $zone 'id' '')) -Errors $errors -Allowed @('id', 'doc_id', 'tipo', 'clase', 'nombre')
    }

    return , $errors
}

function Get-ClickUpArea {
    param([Parameter(Mandatory = $true)][string]$Id)
    $profile = Get-ClickUpProfile
    foreach ($a in @(Get-Prop $profile 'areas' @())) {
        if ((Get-Prop $a 'id' '') -eq $Id) { return $a }
    }
    return $null
}

function Get-ClickUpAreaForList {
    param([Parameter(Mandatory = $true)][string]$ListId)
    $profile = Get-ClickUpProfile
    foreach ($a in @(Get-Prop $profile 'areas' @())) {
        if ((@(Get-Prop $a 'list_ids' @())) -contains $ListId) { return $a }
    }
    return $null
}

function Resolve-ClickUpProject {
    param([Parameter(Mandatory = $true)][string]$Path)
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $profile = Get-ClickUpProfile
    $best = $null
    $bestLength = -1
    foreach ($p in @(Get-Prop $profile 'proyectos' @())) {
        $root = (Get-Prop $p 'root' '').TrimEnd('\')
        if (-not $root) { continue }
        if ($full -eq $root -or $full.StartsWith($root + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
            if ($root.Length -gt $bestLength) {
                $best = $p
                $bestLength = $root.Length
            }
        }
    }
    return $best
}

function Get-ClickUpSensitiveZones {
    $profile = Get-ClickUpProfile
    return @(Get-Prop $profile 'sensitive' @())
}

function Test-ClickUpSensitiveTarget {
    param([Parameter(Mandatory = $true)][string]$Id)
    foreach ($zone in (Get-ClickUpSensitiveZones)) {
        if ([string](Get-Prop $zone 'id' '') -eq $Id) { return $true }
    }
    return $false
}

function Get-ClickUpWriteDecision {
    <#
    .SYNOPSIS
        Decide si una escritura está permitida, sin lanzar excepción.
    .DESCRIPTION
        Fuente única de la compuerta, independiente del canal. No usa red y no
        modifica archivos. Códigos: OK, INVALID_INPUT, SETUP_INCOMPLETE,
        SENSITIVE, DESTRUCTIVE_UNCONFIRMED y NO_GRANT.
    #>
    param(
        [string]$ListId,
        [string]$TargetId,
        [ValidateSet('list', 'doc')][string]$TargetType = 'list',
        [Parameter(Mandatory = $true)]
        [ValidateSet('crear', 'actualizar', 'cerrar', 'comentar', 'time_tracking', 'documentar', 'archivar', 'eliminar')]
        [string]$Operation,
        [switch]$ConfirmDestructive
    )

    $target = if ($TargetId) { $TargetId } else { $ListId }

    $decision = [ordered]@{
        allowed     = $false
        code        = 'INVALID_INPUT'
        target      = [string]$target
        target_type = $TargetType
        operation   = $Operation
        scope       = ''
        grant_id    = ''
        expires     = ''
        message     = ''
    }

    if (-not $target) {
        $decision.message = 'Falta el destino: usá -TargetId (o -ListId para listas).'
        return [pscustomobject]$decision
    }

    if (-not (Test-ClickUpSetupComplete)) {
        $decision.code = 'SETUP_INCOMPLETE'
        $decision.message = 'La configuración no está completa. Solo se permite la entrevista de configuración.'
        return [pscustomobject]$decision
    }

    if (Test-ClickUpSensitiveTarget -Id $target) {
        $decision.code = 'SENSITIVE'
        $decision.message = "El destino $target está declarado como zona restringida. No se escribe ni se modifica."
        return [pscustomobject]$decision
    }

    if ($Operation -in @('archivar', 'eliminar') -and -not $ConfirmDestructive) {
        $decision.code = 'DESTRUCTIVE_UNCONFIRMED'
        $decision.message = "La operación '$Operation' exige confirmación explícita en el momento de la acción."
        return [pscustomobject]$decision
    }

    $doc = Get-ClickUpGrantsDocument
    $now = Get-Date

    foreach ($g in @(Get-Prop $doc 'grants' @())) {
        $grantTarget = Get-ClickUpGrantTarget -Grant $g
        if ($grantTarget.id -ne $target) { continue }
        if ($grantTarget.type -ne $TargetType) { continue }
        if ((Get-Prop $g 'estado' '') -ne 'vigente') { continue }

        $vence = Get-Prop $g 'vigencia'
        if ($vence) {
            try {
                if ([datetime]$vence -lt $now) { continue }
            }
            catch {
                continue
            }
        }

        $ops = @(Get-Prop $g 'operaciones' @())
        if ($ops -contains $Operation) {
            $decision.allowed = $true
            $decision.code = 'OK'
            $decision.scope = [string](Get-Prop $g 'alcance' '')
            $decision.grant_id = [string](Get-Prop $g 'id' '')
            $decision.expires = [string](Get-Prop $g 'vigencia' '')
            $decision.message = 'Permitido.'
            return [pscustomobject]$decision
        }
    }

    $decision.code = 'NO_GRANT'
    $decision.message = "Sin permiso para '$Operation' sobre $TargetType $target. Pedí autorización y registrala con Add-ClickUpGrant."
    return [pscustomobject]$decision
}

function Assert-ClickUpWriteAllowed {
    <#
    .SYNOPSIS
        Puerta de escritura. Lanza excepción si no corresponde.
    .DESCRIPTION
        Envoltorio de Get-ClickUpWriteDecision. No escribe en la salida.
    #>
    param(
        [string]$ListId,
        [string]$TargetId,
        [ValidateSet('list', 'doc')][string]$TargetType = 'list',
        [Parameter(Mandatory = $true)]
        [ValidateSet('crear', 'actualizar', 'cerrar', 'comentar', 'time_tracking', 'documentar', 'archivar', 'eliminar')]
        [string]$Operation,
        [switch]$ConfirmDestructive
    )

    $decision = Get-ClickUpWriteDecision @PSBoundParameters
    if (-not $decision.allowed) { throw $decision.message }
}

function Add-ClickUpGrant {
    param(
        [string]$ListId,
        [string]$TargetId,
        [ValidateSet('list', 'doc')][string]$TargetType = 'list',
        [Parameter(Mandatory = $true)][string[]]$Operations,
        [ValidateSet('propia', 'ajena')][string]$Scope = 'propia',
        [string]$Motive = '',
        [string]$Expires = $null,
        [string]$GrantedBy = ''
    )

    $target = if ($TargetId) { $TargetId } else { $ListId }
    if (-not $target) { throw 'Falta el destino: usá -TargetId (o -ListId para listas).' }

    $doc = Get-ClickUpGrantsDocument
    $grants = New-Object System.Collections.ArrayList
    foreach ($g in @(Get-Prop $doc 'grants' @())) { [void]$grants.Add($g) }

    if (Test-ClickUpSensitiveTarget -Id $target) {
        throw "No se puede otorgar un permiso sobre ${target}: está declarado como zona restringida."
    }

    $existing = $null
    foreach ($g in $grants) {
        $grantTarget = Get-ClickUpGrantTarget -Grant $g
        if ($grantTarget.id -eq $target -and
            $grantTarget.type -eq $TargetType -and
            (Get-Prop $g 'alcance' '') -eq $Scope -and
            (Get-Prop $g 'estado' '') -eq 'vigente') {
            $existing = $g
            break
        }
    }

    if ($null -ne $existing) {
        $merged = @(@(Get-Prop $existing 'operaciones' @()) + $Operations | Select-Object -Unique)
        $existing.operaciones = @($merged)
        if ($Motive) { $existing.motivo = $Motive }
        if ($Expires) { $existing.vigencia = $Expires }
    }
    else {
        $grant = [ordered]@{
            id           = [guid]::NewGuid().ToString()
            target_id    = $target
            target_type  = $TargetType
            alcance      = $Scope
            operaciones  = @($Operations | Select-Object -Unique)
            otorgado_por = $GrantedBy
            fecha        = (Get-Date).ToString('o')
            motivo       = $Motive
            vigencia     = $Expires
            estado       = 'vigente'
        }
        if ($TargetType -eq 'list') { $grant['list_id'] = $target }
        [void]$grants.Add([pscustomobject]$grant)
    }

    $out = [ordered]@{ schema_version = 2; grants = @($grants) }
    Write-ClickUpJson -Path (Get-ClickUpConfigPath 'grants.json') -Object $out
}

function Revoke-ClickUpGrant {
    param([Parameter(Mandatory = $true)][string]$Id)

    $doc = Get-ClickUpGrantsDocument
    $grants = @(Get-Prop $doc 'grants' @())
    $found = $false
    foreach ($g in $grants) {
        if ((Get-Prop $g 'id' '') -eq $Id) {
            $g.estado = 'revocado'
            $found = $true
        }
    }
    if (-not $found) { throw "No existe el permiso $Id." }

    $out = [ordered]@{ schema_version = 2; grants = @($grants) }
    Write-ClickUpJson -Path (Get-ClickUpConfigPath 'grants.json') -Object $out
}
