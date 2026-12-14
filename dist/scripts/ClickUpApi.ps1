#Requires -Version 5.1
<#
.SYNOPSIS
    Cliente de API de ClickUp con guardas de transporte.

.DESCRIPTION
    - Codificación UTF-8 explícita en ambas direcciones.
    - Booleanos de query en minúscula.
    - Lista blanca de rutas que mutan datos.
    - DELETE y archivado bloqueados salvo -AllowDestructive.
    - Un reintento ante 429 respetando X-RateLimit-Reset.

    Requiere ClickUpConfig.ps1 para resolver el token y el workspace.
#>

Set-StrictMode -Version Latest

if (-not (Get-Command Get-ClickUpConfigRoot -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'ClickUpConfig.ps1')
}

if (-not ('System.Net.SecurityProtocolType' -as [type])) {
    Add-Type -AssemblyName System.Net
}
try {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
}
catch {
    # Entornos donde TLS 1.2 ya es el default.
}

$script:ClickUpApiBase = 'https://api.clickup.com/api/v2'
$script:ClickUpApiV3 = 'https://api.clickup.com/api/v3'

function Get-ClickUpApiBaseV3 {
    return $script:ClickUpApiV3
}

$script:ClickUpMutationAllowlist = @(
    '^list/[^/]+/task$',
    '^task/[^/]+$',
    '^task/[^/]+/field/[^/]+$',
    '^task/[^/]+/comment$',
    '^team/[^/]+/time_entries$',
    '^task/[^/]+/time$'
)

function Get-ClickUpTokenPath {
    return (Join-Path (Get-ClickUpConfigRoot) 'token')
}

function Get-ClickUpToken {
    if ($env:CLICKUP_GLOBAL_TOKEN -and $env:CLICKUP_GLOBAL_TOKEN.Trim()) {
        return $env:CLICKUP_GLOBAL_TOKEN.Trim()
    }
    if ($env:CLICKUP_NOC_TOKEN -and $env:CLICKUP_NOC_TOKEN.Trim()) {
        return $env:CLICKUP_NOC_TOKEN.Trim()
    }
    $path = Get-ClickUpTokenPath
    if (-not (Test-Path -LiteralPath $path)) {
        throw "No hay token. Escribilo en un archivo y avisá la ruta: $path"
    }
    $token = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8).Trim()
    if (-not $token) { throw "El archivo de token está vacío: $path" }
    return $token
}

function Get-ClickUpWorkspaceId {
    $profile = Get-ClickUpProfile
    $team = Get-Prop (Get-Prop $profile 'empresa') 'team_id' ''
    if (-not $team) { throw 'Falta empresa.team_id en el perfil.' }
    return [string]$team
}

function Build-ClickUpQuery {
    param([hashtable]$Query)

    if ($null -eq $Query -or $Query.Count -eq 0) { return '' }
    $parts = New-Object System.Collections.ArrayList

    foreach ($key in $Query.Keys) {
        $value = $Query[$key]
        if ($null -eq $value) { continue }

        if ($value -is [bool]) {
            $value = if ($value) { 'true' } else { 'false' }
        }

        if ($value -is [array]) {
            foreach ($item in $value) {
                [void]$parts.Add(('{0}={1}' -f [uri]::EscapeDataString($key), [uri]::EscapeDataString([string]$item)))
            }
            continue
        }

        [void]$parts.Add(('{0}={1}' -f [uri]::EscapeDataString($key), [uri]::EscapeDataString([string]$value)))
    }

    if ($parts.Count -eq 0) { return '' }
    return ('?' + ($parts -join '&'))
}

function Invoke-ClickUpHttp {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Uri,
        [hashtable]$Headers = @{},
        [byte[]]$BodyBytes = $null
    )

    $request = [System.Net.HttpWebRequest]::Create($Uri)
    $request.Method = $Method
    $request.Accept = 'application/json'
    $request.UserAgent = 'clickup-global-skill/2.0'

    foreach ($key in $Headers.Keys) {
        $request.Headers[$key] = $Headers[$key]
    }

    if ($null -ne $BodyBytes) {
        $request.ContentType = 'application/json; charset=utf-8'
        $request.ContentLength = $BodyBytes.Length
        $stream = $request.GetRequestStream()
        try {
            $stream.Write($BodyBytes, 0, $BodyBytes.Length)
        }
        finally {
            $stream.Close()
        }
    }

    $response = $null
    $errorText = ''
    try {
        $response = $request.GetResponse()
    }
    catch [System.Net.WebException] {
        $response = $_.Exception.Response
        if ($null -eq $response) { throw }
    }

    $status = [int]$response.StatusCode
    $resetHeader = $response.Headers['X-RateLimit-Reset']
    $reader = New-Object System.IO.StreamReader($response.GetResponseStream(), [System.Text.Encoding]::UTF8)
    try {
        $text = $reader.ReadToEnd()
    }
    finally {
        $reader.Close()
        $response.Close()
    }

    return [pscustomobject]@{
        Status = $status
        Text   = $text
        Reset  = $resetHeader
    }
}

function Get-ClickUpUri {
    <#
    .SYNOPSIS
        Construye la URL final. Acepta una ruta relativa y una base, o una URL absoluta.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [hashtable]$Query,
        [string]$BaseUrl = 'https://api.clickup.com/api/v2'
    )

    if ($Path -match '^https?://') {
        $resolved = $Path.TrimEnd('/')
    }
    else {
        $resolved = '{0}/{1}' -f $BaseUrl.TrimEnd('/'), $Path.TrimStart('/')
    }

    return ($resolved + (Build-ClickUpQuery -Query $Query))
}

function Invoke-ClickUpApi {
    <#
    .SYNOPSIS
        Llamada HTTP con guardas. Devuelve el objeto deserializado.
    .DESCRIPTION
        La base por defecto es v2. ClickUp Docs vive en v3: pasar -BaseUrl.
    #>
    param(
        [ValidateSet('GET', 'POST', 'PUT', 'DELETE')][string]$Method = 'GET',
        [Parameter(Mandatory = $true)][string]$Path,
        [hashtable]$Query,
        $Body = $null,
        [string]$BaseUrl = 'https://api.clickup.com/api/v2',
        [switch]$AllowDestructive,
        [switch]$AllowUnlisted,
        [int]$MaxRetries = 1
    )

    $clean = $Path.TrimStart('/')

    if ($Method -eq 'DELETE' -and -not $AllowDestructive) {
        throw "DELETE bloqueado. La operación exige -AllowDestructive y confirmación explícita."
    }

    if ($Method -ne 'GET') {
        if (-not $AllowUnlisted) {
            $allowed = $false
            foreach ($pattern in $script:ClickUpMutationAllowlist) {
                if ($clean -match $pattern) { $allowed = $true; break }
            }
            if (-not $allowed) {
                throw "Ruta de escritura no permitida: $Method $clean"
            }
        }
        if ($clean -match '(?i)(archive|/delete)') {
            if (-not $AllowDestructive) {
                throw "Archivar o borrar exige -AllowDestructive y confirmación explícita."
            }
        }
    }

    $token = Get-ClickUpToken
    $uri = Get-ClickUpUri -Path $clean -Query $Query -BaseUrl $BaseUrl

    $headers = @{ Authorization = $token }
    $bytes = $null
    if ($null -ne $Body) {
        $json = $Body | ConvertTo-Json -Depth 12 -Compress
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    }

    $attempt = 0
    while ($true) {
        $result = Invoke-ClickUpHttp -Method $Method -Uri $uri -Headers $headers -BodyBytes $bytes

        if ($result.Status -eq 429 -and $attempt -lt $MaxRetries) {
            $wait = 5
            if ($result.Reset) {
                try {
                    $resetAt = [DateTimeOffset]::FromUnixTimeSeconds([int64]$result.Reset)
                    $seconds = [int][Math]::Ceiling(($resetAt - [DateTimeOffset]::UtcNow).TotalSeconds)
                    if ($seconds -gt 0 -and $seconds -le 120) { $wait = $seconds }
                }
                catch { }
            }
            Start-Sleep -Seconds $wait
            $attempt++
            continue
        }

        break
    }

    if ($result.Status -lt 200 -or $result.Status -ge 300) {
        throw "ClickUp API $($result.Status) en $Method $clean`: $($result.Text)"
    }

    if ([string]::IsNullOrWhiteSpace($result.Text)) { return $null }
    return ($result.Text | ConvertFrom-Json)
}

function Test-ClickUpConnection {
    $response = Invoke-ClickUpApi -Method GET -Path 'user'
    $user = Get-Prop $response 'user'
    if ($null -ne $user) { return $user }
    return $response
}

function Get-ClickUpAllTasks {
    <#
    .SYNOPSIS
        Barrido paginado de una lista, 100 por página.
    .DESCRIPTION
        Usa el endpoint de team con list_ids[] porque el endpoint de lista puede
        truncar y marcar última página antes de tiempo.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$ListId,
        [switch]$IncludeClosed,
        [switch]$Subtasks,
        [int]$MaxPages = 50
    )

    $team = Get-ClickUpWorkspaceId
    $all = New-Object System.Collections.ArrayList

    for ($page = 0; $page -lt $MaxPages; $page++) {
        $resp = Invoke-ClickUpApi -Method GET -Path "team/$team/task" -Query @{
            'list_ids[]'   = $ListId
            page           = $page
            subtasks       = [bool]$Subtasks
            include_closed = [bool]$IncludeClosed
        }
        $count = @($resp.tasks).Count
        foreach ($t in @($resp.tasks)) { [void]$all.Add($t) }
        if ($resp.last_page -or $count -lt 100) { break }
    }

    return $all
}

function ConvertTo-ClickUpTimestamp {
    param(
        [Parameter(Mandatory = $true)][datetime]$DateTime,
        [int]$OffsetHours = -3
    )
    $offset = [TimeSpan]::FromHours($OffsetHours)
    $dto = New-Object System.DateTimeOffset($DateTime, $offset)
    return [int64]$dto.ToUnixTimeMilliseconds()
}

function Set-ClickUpDateField {
    <#
    .SYNOPSIS
        Escribe un campo de fecha con hora visible.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$TaskId,
        [Parameter(Mandatory = $true)][string]$FieldId,
        [Parameter(Mandatory = $true)][datetime]$DateTime,
        [int]$OffsetHours = -3
    )

    $value = ConvertTo-ClickUpTimestamp -DateTime $DateTime -OffsetHours $OffsetHours
    $body = @{ value = $value; value_options = @{ time = $true } }
    return (Invoke-ClickUpApi -Method POST -Path "task/$TaskId/field/$FieldId" -Body $body)
}

function Get-ClickUpDateFieldValue {
    param(
        [Parameter(Mandatory = $true)]$Task,
        [Parameter(Mandatory = $true)][string]$FieldId,
        [int]$OffsetHours = -3
    )
    foreach ($f in @(Get-Prop $Task 'custom_fields' @())) {
        if ((Get-Prop $f 'id' '') -ne $FieldId) { continue }
        $value = Get-Prop $f 'value'
        if ($null -eq $value) { return $null }
        $dto = [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$value)
        return $dto.ToOffset([TimeSpan]::FromHours($OffsetHours))
    }
    return $null
}
