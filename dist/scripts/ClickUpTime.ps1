#Requires -Version 5.1
<#
.SYNOPSIS
    Registro de tiempo local y envío por API.

.DESCRIPTION
    El cronómetro nativo de ClickUp es único por usuario: iniciar uno detiene el
    anterior. Por eso el agente nunca lo usa. Registra localmente, por sesión, y
    envía entradas manuales que no modifican el cronómetro.

    Modelo genérico:
    - Fase: planificacion, ejecucion, verificacion.
      Se aceptan desarrollo y pruebas como alias heredados.
    - Tipo de registro: esfuerzo (tiempo trabajado) o ventana (período de un suceso).
      Una ventana no lleva fase.

    Requiere ClickUpConfig.ps1 y ClickUpApi.ps1.
#>

Set-StrictMode -Version Latest

if (-not (Get-Command Get-ClickUpConfigRoot -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'ClickUpConfig.ps1')
}
if (-not (Get-Command Get-ClickUpWorkspaceId -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'ClickUpApi.ps1')
}

$script:ClickUpPhases = @('planificacion', 'ejecucion', 'verificacion')
$script:ClickUpLegacyPhaseMap = @{ 'desarrollo' = 'ejecucion'; 'pruebas' = 'verificacion' }
$script:ClickUpRecordTypes = @('esfuerzo', 'ventana')
$script:ClickUpMaxWindowHours = 24

function Resolve-ClickUpPhase {
    <#
    .SYNOPSIS
        Normaliza una fase. Acepta las canónicas y los alias heredados.
    #>
    param(
        [string]$Phase,
        [switch]$AllowEmpty
    )

    $value = ([string]$Phase).Trim().ToLowerInvariant()
    if (-not $value) {
        if ($AllowEmpty) { return '' }
        throw "Falta la fase. Válidas: $($script:ClickUpPhases -join ', ')."
    }
    if ($script:ClickUpLegacyPhaseMap.ContainsKey($value)) {
        return $script:ClickUpLegacyPhaseMap[$value]
    }
    if ($script:ClickUpPhases -contains $value) { return $value }
    throw "Fase inválida: $Phase. Válidas: $($script:ClickUpPhases -join ', ') (heredadas: desarrollo, pruebas)."
}

function Get-ClickUpTimeRoot {
    $root = Join-Path (Get-ClickUpConfigRoot) 'time'
    if (-not (Test-Path -LiteralPath $root)) {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
    }
    return $root
}

function Get-ClickUpTimeSessionId {
    if ($env:CLICKUP_GLOBAL_SESSION -and $env:CLICKUP_GLOBAL_SESSION.Trim()) {
        $raw = $env:CLICKUP_GLOBAL_SESSION.Trim()
    }
    elseif ($env:CLICKUP_NOC_SESSION -and $env:CLICKUP_NOC_SESSION.Trim()) {
        $raw = $env:CLICKUP_NOC_SESSION.Trim()
    }
    elseif ($env:OPENCODE_SESSION_ID -and $env:OPENCODE_SESSION_ID.Trim()) {
        $raw = $env:OPENCODE_SESSION_ID.Trim()
    }
    else {
        $raw = 'default'
    }
    return ($raw -replace '[^A-Za-z0-9._-]', '-')
}

function Get-ClickUpTimeAgent {
    if ($env:CLICKUP_GLOBAL_AGENT -and $env:CLICKUP_GLOBAL_AGENT.Trim()) {
        return $env:CLICKUP_GLOBAL_AGENT.Trim()
    }
    if ($env:CLICKUP_NOC_AGENT -and $env:CLICKUP_NOC_AGENT.Trim()) {
        return $env:CLICKUP_NOC_AGENT.Trim()
    }
    return ''
}

function Get-ClickUpTimeStorePath {
    param([string]$SessionId)
    if (-not $SessionId) { $SessionId = Get-ClickUpTimeSessionId }
    return (Join-Path (Get-ClickUpTimeRoot) ($SessionId + '.json'))
}

function Normalize-ClickUpTimeEntry {
    param($Entry)
    foreach ($pair in @(
            @('origin', 'cronometrado'),
            @('record_type', 'esfuerzo'),
            @('source', ''),
            @('confidence', '')
        )) {
        $name = $pair[0]
        $default = $pair[1]
        if ($null -eq $Entry.PSObject.Properties[$name]) {
            $Entry | Add-Member -NotePropertyName $name -NotePropertyValue $default -Force
        }
    }
    if ([string](Get-Prop $Entry 'record_type' '') -eq '') {
        $Entry.record_type = 'esfuerzo'
    }
    return $Entry
}

function Read-ClickUpTimeStore {
    param([string]$SessionId)
    $path = Get-ClickUpTimeStorePath -SessionId $SessionId
    $store = Read-ClickUpJson -Path $path
    if ($null -eq $store) {
        $store = [pscustomobject]@{
            schema_version = 2
            session        = if ($SessionId) { $SessionId } else { Get-ClickUpTimeSessionId }
            agent          = Get-ClickUpTimeAgent
            entries        = @()
        }
    }
    else {
        $store | Add-Member -NotePropertyName 'schema_version' -NotePropertyValue 2 -Force
        foreach ($entry in @(Get-Prop $store 'entries' @())) {
            $null = Normalize-ClickUpTimeEntry -Entry $entry
        }
    }
    return $store
}

function Save-ClickUpTimeStore {
    param(
        [Parameter(Mandatory = $true)]$Store,
        [string]$SessionId
    )
    $Store.schema_version = 2
    Write-ClickUpJson -Path (Get-ClickUpTimeStorePath -SessionId $SessionId) -Object $Store
}

function Get-ClickUpRunningEntry {
    param([string]$SessionId)
    $store = Read-ClickUpTimeStore -SessionId $SessionId
    foreach ($e in @(Get-Prop $store 'entries' @())) {
        if ((Get-Prop $e 'state' '') -eq 'running') { return $e }
    }
    return $null
}

function Get-ClickUpAllTimeEntries {
    <#
    .SYNOPSIS
        Entradas locales de todas las sesiones, con el campo session agregado.
    #>
    $root = Get-ClickUpTimeRoot
    $result = New-Object System.Collections.ArrayList
    foreach ($file in @(Get-ChildItem -LiteralPath $root -File -Filter '*.json' -ErrorAction SilentlyContinue)) {
        $store = Read-ClickUpJson -Path $file.FullName
        if ($null -eq $store) { continue }
        $session = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
        foreach ($e in @(Get-Prop $store 'entries' @())) {
            $entry = Normalize-ClickUpTimeEntry -Entry $e
            $copy = $entry | Select-Object *
            $copy | Add-Member -NotePropertyName 'session' -NotePropertyValue $session -Force
            [void]$result.Add($copy)
        }
    }
    return $result
}

function Test-ClickUpTimeWindow {
    <#
    .SYNOPSIS
        Valida una ventana explícita. No escribe ni llama a la API.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Start,
        [Parameter(Mandatory = $true)][string]$End,
        [int]$MaxHours = 24
    )

    $result = [ordered]@{
        valid       = $false
        start       = $null
        end         = $null
        duration_ms = 0
        message     = ''
    }

    try {
        $s = [DateTimeOffset]::Parse($Start, [System.Globalization.CultureInfo]::InvariantCulture)
    }
    catch {
        $result.message = 'Inicio inválido. Usá ISO 8601 con zona, por ejemplo 2026-12-11T10:28:58-03:00.'
        return [pscustomobject]$result
    }
    try {
        $e = [DateTimeOffset]::Parse($End, [System.Globalization.CultureInfo]::InvariantCulture)
    }
    catch {
        $result.message = 'Fin inválido. Usá ISO 8601 con zona.'
        return [pscustomobject]$result
    }

    if ($e -le $s) {
        $result.message = 'El fin debe ser posterior al inicio.'
        return [pscustomobject]$result
    }

    $ms = [int64]($e - $s).TotalMilliseconds
    if ($MaxHours -gt 0 -and $ms -gt ([int64]$MaxHours * 3600000)) {
        $result.message = "La ventana supera el máximo de $MaxHours horas. Dividila o revisá la fuente."
        return [pscustomobject]$result
    }

    $result.valid = $true
    $result.start = $s
    $result.end = $e
    $result.duration_ms = $ms
    $result.message = 'Válida.'
    return [pscustomobject]$result
}

function Find-ClickUpTimeOverlap {
    <#
    .SYNOPSIS
        Busca una entrada local que se solape con la ventana indicada.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$TaskId,
        [Parameter(Mandatory = $true)][datetimeoffset]$Start,
        [Parameter(Mandatory = $true)][datetimeoffset]$End,
        [string]$IgnoreId = ''
    )

    foreach ($entry in @(Get-ClickUpAllTimeEntries)) {
        $id = [string](Get-Prop $entry 'id' '')
        if ($IgnoreId -and $id -eq $IgnoreId) { continue }
        $entryTask = [string](Get-Prop $entry 'task_id' '')
        if ($entryTask -and $entryTask -ne $TaskId) { continue }
        $state = [string](Get-Prop $entry 'state' '')
        $startRaw = [string](Get-Prop $entry 'start' '')
        if (-not $startRaw) { continue }
        try {
            $entryStart = [DateTimeOffset]::Parse($startRaw, [System.Globalization.CultureInfo]::InvariantCulture)
        }
        catch {
            continue
        }
        if ($state -eq 'running') {
            $entryEnd = [DateTimeOffset]::Now
        }
        else {
            $endRaw = [string](Get-Prop $entry 'end' '')
            if (-not $endRaw) { continue }
            try {
                $entryEnd = [DateTimeOffset]::Parse($endRaw, [System.Globalization.CultureInfo]::InvariantCulture)
            }
            catch {
                continue
            }
        }
        if ($Start -lt $entryEnd -and $End -gt $entryStart) { return $entry }
    }
    return $null
}

function Start-ClickUpTimeEntry {
    <#
    .SYNOPSIS
        Abre una entrada local. No toca ClickUp.
    #>
    param(
        [string]$TaskId = $null,
        [string]$WorkId = '',
        [Parameter(Mandatory = $true)][string]$Phase,
        [string]$Description = '',
        [string]$ListId = $null,
        [string]$Start = $null,
        [string]$SessionId
    )

    $phase = Resolve-ClickUpPhase -Phase $Phase
    $store = Read-ClickUpTimeStore -SessionId $SessionId
    $entries = New-Object System.Collections.ArrayList
    foreach ($e in @(Get-Prop $store 'entries' @())) { [void]$entries.Add($e) }

    foreach ($e in $entries) {
        if ((Get-Prop $e 'state' '') -eq 'running') {
            throw "Ya hay una entrada activa ($($e.phase), tarea $($e.task_id)). Cerrala antes de abrir otra."
        }
    }

    if (-not $WorkId) { $WorkId = if ($TaskId) { $TaskId } else { [guid]::NewGuid().ToString() } }
    $startValue = if ($Start) {
        try {
            [DateTimeOffset]::Parse($Start, [System.Globalization.CultureInfo]::InvariantCulture)
        }
        catch {
            throw 'Inicio inválido. Usá ISO 8601 con zona, por ejemplo 2026-12-11T10:28:58-03:00.'
        }
    }
    else {
        [DateTimeOffset]::Now
    }

    $entry = [ordered]@{
        id               = [guid]::NewGuid().ToString()
        work_id          = $WorkId
        task_id          = $TaskId
        list_id          = $ListId
        phase            = $phase
        record_type      = 'esfuerzo'
        origin           = 'cronometrado'
        source           = ''
        confidence       = ''
        description      = $Description
        start            = $startValue.ToString('o')
        end              = $null
        state            = 'running'
        pushed_at        = $null
        clickup_entry_id = $null
    }

    [void]$entries.Add([pscustomobject]$entry)
    $store.entries = @($entries)
    Save-ClickUpTimeStore -Store $store -SessionId $SessionId

    return [pscustomobject]$entry
}

function Stop-ClickUpTimeEntry {
    param(
        [string]$Id,
        [string]$End = $null,
        [string]$SessionId
    )

    $store = Read-ClickUpTimeStore -SessionId $SessionId
    $found = $null
    foreach ($e in @(Get-Prop $store 'entries' @())) {
        if ((Get-Prop $e 'state' '') -eq 'running') { $found = $e; break }
        if ($Id -and (Get-Prop $e 'id' '') -eq $Id) { $found = $e; break }
    }

    if ($null -eq $found) { throw 'No hay entrada activa para cerrar.' }
    if ($Id -and (Get-Prop $found 'id' '') -ne $Id) { throw "La entrada $Id no está activa." }

    $endValue = if ($End) {
        $window = Test-ClickUpTimeWindow -Start ([string](Get-Prop $found 'start' '')) -End $End -MaxHours 0
        if (-not $window.valid) { throw $window.message }
        $window.end
    }
    else {
        [DateTimeOffset]::Now
    }

    $found.end = $endValue.ToString('o')
    $found.state = 'stopped'
    Save-ClickUpTimeStore -Store $store -SessionId $SessionId

    return $found
}

function Register-ClickUpTimeEntry {
    <#
    .SYNOPSIS
        Registra una entrada cerrada con inicio y fin explícitos, sin tocar ClickUp.
    .DESCRIPTION
        Para tiempo deducido de evidencia. La entrada queda lista para enviar.
        Valida fin > inicio, máximo de horas y solapamiento local.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$TaskId,
        [string]$ListId = $null,
        [string]$Phase = '',
        [ValidateSet('esfuerzo', 'ventana')][string]$RecordType = 'esfuerzo',
        [Parameter(Mandatory = $true)][string]$Start,
        [Parameter(Mandatory = $true)][string]$End,
        [string]$Description = '',
        [string]$Source = '',
        [ValidateSet('alta', 'media', 'baja')][string]$Confidence = 'media',
        [switch]$DryRun,
        [string]$SessionId
    )

    if ([string]::IsNullOrWhiteSpace($TaskId)) { throw 'Falta TaskId.' }

    $phase = Resolve-ClickUpPhase -Phase $Phase -AllowEmpty:($RecordType -eq 'ventana')
    if ($RecordType -eq 'esfuerzo' -and -not $phase) { throw 'La fase es obligatoria para un registro de esfuerzo.' }
    if ($RecordType -eq 'ventana' -and $phase) { throw 'Un registro de ventana no lleva fase.' }

    $window = Test-ClickUpTimeWindow -Start $Start -End $End -MaxHours $script:ClickUpMaxWindowHours
    if (-not $window.valid) { throw $window.message }

    $overlap = Find-ClickUpTimeOverlap -TaskId $TaskId -Start $window.start -End $window.end
    if ($null -ne $overlap) {
        throw "La ventana se solapa con la entrada $($overlap.id) ($($overlap.phase) $($overlap.start) - $($overlap.end))."
    }

    $payload = [ordered]@{
        tid         = $TaskId
        start       = [int64]$window.start.ToUnixTimeMilliseconds()
        end         = [int64]$window.end.ToUnixTimeMilliseconds()
        duration    = $window.duration_ms
        description = $Description
        billable    = $false
    }

    if ($DryRun) {
        return [pscustomobject]@{
            dry_run      = $true
            task_id      = $TaskId
            list_id      = $ListId
            phase        = $phase
            record_type  = $RecordType
            start        = $window.start.ToString('o')
            end          = $window.end.ToString('o')
            duration_ms  = $window.duration_ms
            source       = $Source
            confidence   = $Confidence
            payload      = $payload
        }
    }

    $store = Read-ClickUpTimeStore -SessionId $SessionId
    $entries = New-Object System.Collections.ArrayList
    foreach ($e in @(Get-Prop $store 'entries' @())) { [void]$entries.Add($e) }
    foreach ($e in $entries) {
        if ((Get-Prop $e 'state' '') -eq 'running') {
            throw "Ya hay una entrada activa ($($e.phase), tarea $($e.task_id)). Cerrala antes de registrar una deducida."
        }
    }

    $entry = [ordered]@{
        id               = [guid]::NewGuid().ToString()
        work_id          = $TaskId
        task_id          = $TaskId
        list_id          = $ListId
        phase            = $phase
        record_type      = $RecordType
        origin           = 'deducido'
        source           = $Source
        confidence       = $Confidence
        description      = $Description
        start            = $window.start.ToString('o')
        end              = $window.end.ToString('o')
        state            = 'stopped'
        pushed_at        = $null
        clickup_entry_id = $null
    }

    [void]$entries.Add([pscustomobject]$entry)
    $store.entries = @($entries)
    Save-ClickUpTimeStore -Store $store -SessionId $SessionId

    return [pscustomobject]$entry
}

function Get-ClickUpTimeDurationMs {
    param($Entry)
    $start = [DateTimeOffset]::Parse([string](Get-Prop $Entry 'start'), [System.Globalization.CultureInfo]::InvariantCulture)
    $end = [DateTimeOffset]::Parse([string](Get-Prop $Entry 'end'), [System.Globalization.CultureInfo]::InvariantCulture)
    return [int64]($end - $start).TotalMilliseconds
}

function Send-ClickUpTimeEntry {
    <#
    .SYNOPSIS
        Envía una entrada cerrada como entrada manual. No toca el cronómetro.
    .DESCRIPTION
        Idempotente: si ya fue enviada, devuelve la existente sin duplicar.
        Con -DryRun devuelve el payload sin llamar a la API.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [string]$SessionId,
        [switch]$DryRun
    )

    $store = Read-ClickUpTimeStore -SessionId $SessionId
    $entry = $null
    foreach ($e in @(Get-Prop $store 'entries' @())) {
        if ((Get-Prop $e 'id' '') -eq $Id) { $entry = $e; break }
    }

    if ($null -eq $entry) { throw "No existe la entrada $Id." }
    if ((Get-Prop $entry 'state' '') -eq 'running') { throw 'La entrada sigue activa. Cerrala antes de enviarla.' }
    if ((Get-Prop $entry 'state' '') -eq 'pushed') {
        return [pscustomobject]@{ already = $true; clickup_entry_id = (Get-Prop $entry 'clickup_entry_id') }
    }
    if (-not (Get-Prop $entry 'task_id' '')) {
        throw 'La entrada no tiene tarea asociada. Vinculá la tarea antes de enviarla.'
    }

    $taskId = [string](Get-Prop $entry 'task_id')
    $listId = [string](Get-Prop $entry 'list_id')
    if ($listId) {
        Assert-ClickUpWriteAllowed -ListId $listId -Operation 'time_tracking'
    }

    $start = [DateTimeOffset]::Parse([string](Get-Prop $entry 'start'), [System.Globalization.CultureInfo]::InvariantCulture)
    $end = [DateTimeOffset]::Parse([string](Get-Prop $entry 'end'), [System.Globalization.CultureInfo]::InvariantCulture)
    $duration = [int64]($end - $start).TotalMilliseconds

    $phase = [string](Get-Prop $entry 'phase' '')
    $recordType = [string](Get-Prop $entry 'record_type' 'esfuerzo')
    $origin = [string](Get-Prop $entry 'origin' 'cronometrado')
    $source = [string](Get-Prop $entry 'source' '')
    $confidence = [string](Get-Prop $entry 'confidence' '')
    $description = [string](Get-Prop $entry 'description' '')

    $prefix = if ($phase) { "[$phase]" } elseif ($recordType -eq 'ventana') { '[ventana]' } else { '' }
    if ($prefix) { $description = "$prefix $description".Trim() }
    if ($origin -eq 'deducido') {
        $meta = @('deducido')
        if ($source) { $meta += "fuente: $source" }
        if ($confidence) { $meta += "confianza: $confidence" }
        $description = "$description ($($meta -join '; '))".Trim()
    }

    $payload = [ordered]@{
        tid         = $taskId
        start       = [int64]$start.ToUnixTimeMilliseconds()
        end         = [int64]$end.ToUnixTimeMilliseconds()
        duration    = $duration
        description = $description
        billable    = $false
    }

    if ($DryRun) {
        return [pscustomobject]@{ dry_run = $true; payload = $payload; duration_ms = $duration }
    }

    $teamId = Get-ClickUpWorkspaceId
    $response = Invoke-ClickUpApi -Method POST -Path "team/$teamId/time_entries" -Body $payload

    # La respuesta puede venir como { data: {...} }, { data: [ {...} ] } o { id: ... }.
    $entryId = ''
    $data = Get-Prop $response 'data'
    if ($null -ne $data) {
        $candidate = if ($data -is [array]) { @($data)[0] } else { $data }
        $entryId = [string](Get-Prop $candidate 'id' '')
        if (-not $entryId) {
            $intervals = @(Get-Prop $candidate 'intervals' @())
            if ($intervals.Count -gt 0) { $entryId = [string](Get-Prop $intervals[0] 'id' '') }
        }
    }
    if (-not $entryId) { $entryId = [string](Get-Prop $response 'id' '') }

    $entry.pushed_at = (Get-Date).ToString('o')
    $entry.state = 'pushed'
    $entry.clickup_entry_id = $entryId
    Save-ClickUpTimeStore -Store $store -SessionId $SessionId

    return [pscustomobject]@{
        already          = $false
        clickup_entry_id = $entryId
        duration_ms      = $duration
    }
}

function Get-ClickUpPendingTimeEntries {
    <#
    .SYNOPSIS
        Entradas cerradas sin enviar, de todas las sesiones.
    #>
    $root = Get-ClickUpTimeRoot
    $pending = New-Object System.Collections.ArrayList

    foreach ($file in @(Get-ChildItem -LiteralPath $root -File -Filter '*.json' -ErrorAction SilentlyContinue)) {
        $store = Read-ClickUpJson -Path $file.FullName
        if ($null -eq $store) { continue }
        $session = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
        foreach ($e in @(Get-Prop $store 'entries' @())) {
            if ((Get-Prop $e 'state' '') -ne 'stopped') { continue }
            $entry = [pscustomobject]@{
                id           = Get-Prop $e 'id' ''
                session      = $session
                task_id      = Get-Prop $e 'task_id' $null
                phase        = Get-Prop $e 'phase' ''
                record_type  = Get-Prop $e 'record_type' 'esfuerzo'
                origin       = Get-Prop $e 'origin' 'cronometrado'
                source       = Get-Prop $e 'source' ''
                confidence   = Get-Prop $e 'confidence' ''
                start        = Get-Prop $e 'start' ''
                end          = Get-Prop $e 'end' ''
                duration_ms  = (Get-ClickUpTimeDurationMs -Entry $e)
                description  = Get-Prop $e 'description' ''
            }
            [void]$pending.Add($entry)
        }
    }

    return $pending
}

function Get-ClickUpTimeFieldDefinitions {
    <#
    .SYNOPSIS
        Filtra los campos de una lista que pueden representar tiempo.
    #>
    param($Fields)

    $result = New-Object System.Collections.ArrayList
    foreach ($field in @($Fields)) {
        $type = [string](Get-Prop $field 'type' '')
        $name = [string](Get-Prop $field 'name' '')
        $typeConfig = Get-Prop $field 'type_config'
        $sub = [string](Get-Prop $typeConfig 'subfield_type' '')
        $isDate = ($type -in @('date', 'date_time')) -or ($sub -eq 'date')
        $isTimeName = ($name -match '(?i)fecha|inicio|fin|duraci|tiempo|hora|estimaci|plazo|vencimiento')
        if (-not ($isDate -or $isTimeName)) { continue }
        [void]$result.Add([pscustomobject]@{
                id         = [string](Get-Prop $field 'id' '')
                name       = $name
                type       = $type
                subfield   = $sub
                date_field = $isDate
            })
    }
    return $result
}

function Get-ClickUpTaskTimeInventory {
    <#
    .SYNOPSIS
        Inventaria los campos y registros de tiempo de una tarea.
    .DESCRIPTION
        Lee la tarea, los campos de su lista, las entradas propias y el cronómetro
        nativo. No escribe nada. Si un endpoint de tiempo no está disponible, lo
        informa en warnings y sigue.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$TaskId,
        [string]$ListId = ''
    )

    $warnings = New-Object System.Collections.ArrayList
    $task = Invoke-ClickUpApi -Method GET -Path "task/$TaskId"
    if ($null -eq $task) { throw "No se pudo leer la tarea $TaskId." }

    if (-not $ListId) {
        $list = Get-Prop $task 'list'
        $ListId = [string](Get-Prop $list 'id' '')
    }

    $fields = @()
    if ($ListId) {
        try {
            $fieldsResponse = Invoke-ClickUpApi -Method GET -Path "list/$ListId/field"
            $fields = @(Get-Prop $fieldsResponse 'fields' @())
        }
        catch {
            [void]$warnings.Add("No se pudieron leer los campos de la lista ${ListId}: $($_.Exception.Message)")
        }
    }

    $timeFields = @(Get-ClickUpTimeFieldDefinitions -Fields $fields)
    $customFields = @(Get-Prop $task 'custom_fields' @())
    $customById = @{}
    foreach ($cf in $customFields) {
        $id = [string](Get-Prop $cf 'id' '')
        if ($id) { $customById[$id] = $cf }
    }

    foreach ($field in $timeFields) {
        $cf = $customById[$field.id]
        $value = Get-Prop $cf 'value'
        $field | Add-Member -NotePropertyName 'value' -NotePropertyValue $value -Force
        if ($null -ne $value -and $field.date_field) {
            try {
                $iso = [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$value).ToString('o')
                $field | Add-Member -NotePropertyName 'value_iso' -NotePropertyValue $iso -Force
            }
            catch {
                $field | Add-Member -NotePropertyName 'value_iso' -NotePropertyValue '' -Force
            }
        }
    }

    $entries = @()
    $entriesAvailable = $false
    try {
        $timeResponse = Invoke-ClickUpApi -Method GET -Path "task/$TaskId/time"
        $entries = @(Get-Prop $timeResponse 'data' @())
        $entriesAvailable = $true
    }
    catch {
        [void]$warnings.Add("No se pudieron leer las entradas de tiempo de la tarea: $($_.Exception.Message)")
    }

    $nativeTimer = $null
    try {
        $nativeTimer = Get-ClickUpNativeTimer
    }
    catch {
        [void]$warnings.Add("No se pudo leer el cronómetro nativo: $($_.Exception.Message)")
    }

    return [pscustomobject]@{
        task_id           = $TaskId
        list_id           = $ListId
        time_estimate_ms  = [int64](Get-Prop $task 'time_estimate' 0)
        time_spent_ms     = [int64](Get-Prop $task 'time_spent' 0)
        start_date        = Get-Prop $task 'start_date' $null
        due_date          = Get-Prop $task 'due_date' $null
        date_created      = Get-Prop $task 'date_created' $null
        date_updated      = Get-Prop $task 'date_updated' $null
        date_closed       = Get-Prop $task 'date_closed' $null
        date_fields       = @($timeFields)
        entries           = @($entries)
        entries_available = $entriesAvailable
        native_timer      = $nativeTimer
        warnings          = @($warnings)
    }
}

function Get-ClickUpNativeTimer {
    <#
    .SYNOPSIS
        Lee el cronómetro nativo. Solo lectura: nunca lo inicia ni lo detiene.
    #>
    try {
        $teamId = Get-ClickUpWorkspaceId
        $response = Invoke-ClickUpApi -Method GET -Path "team/$teamId/time_entries/current"
        $data = Get-Prop $response 'data'
        if ($null -eq $data) { return $null }
        return $data
    }
    catch {
        return $null
    }
}

function Test-ClickUpNativeTimerConflict {
    <#
    .SYNOPSIS
        Verdadero si hay un cronómetro nativo activo sobre la misma tarea.
    #>
    param([Parameter(Mandatory = $true)][string]$TaskId)
    $timer = Get-ClickUpNativeTimer
    if ($null -eq $timer) { return $false }
    $timerTask = Get-Prop $timer 'task'
    if ($timerTask -is [string]) {
        $timerTaskId = $timerTask
    }
    else {
        $timerTaskId = [string](Get-Prop $timerTask 'id' '')
    }
    return ($timerTaskId -eq $TaskId)
}
