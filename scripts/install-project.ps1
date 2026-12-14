#Requires -Version 5.1
<#
.SYNOPSIS
    Instala el esqueleto de una skill de proyecto.

.DESCRIPTION
    Escribe .agents/skills/clickup-global-skill-<slug>/SKILL.md en el repositorio indicado.
    La skill del proyecto es un delta de la global: no la copia.

.PARAMETER ProjectRoot
    Raíz del repositorio donde se instala.

.PARAMETER Slug
    Identificador corto del proyecto. Minúsculas, números y guiones.

.PARAMETER ProjectName
    Nombre visible. Si se omite, se usa el slug.

.PARAMETER Requires
    Versión mínima de clickup-global-skill. Por defecto ">=1.0.0".

.EXAMPLE
    .\install-project.ps1 -ProjectRoot C:\dev\demo -Slug demo -ProjectName "Demo"
#>

param(
    [Parameter(Mandatory = $true)][string]$ProjectRoot,
    [Parameter(Mandatory = $true)][string]$Slug,
    [string]$ProjectName,
    [string]$Requires = '>=2.0.0',
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($Slug -notmatch '^[a-z0-9-]+$') {
    throw "Slug inválido: $Slug. Solo minúsculas, números y guiones."
}
if (-not (Test-Path -LiteralPath $ProjectRoot)) {
    throw "No existe el directorio del proyecto: $ProjectRoot"
}
if (-not $ProjectName) { $ProjectName = $Slug }

$repoRoot = Split-Path -Parent $PSScriptRoot
$template = Join-Path $repoRoot 'templates\project-skill\SKILL.md'
if (-not (Test-Path -LiteralPath $template)) {
    throw "Falta la plantilla: $template"
}

$targetDir = Join-Path $ProjectRoot ('.agents\skills\clickup-global-skill-' + $Slug)
$targetFile = Join-Path $targetDir 'SKILL.md'

if ((Test-Path -LiteralPath $targetFile) -and -not $Force) {
    throw "Ya existe $targetFile. Usá -Force para sobrescribir."
}

if (-not (Test-Path -LiteralPath $targetDir)) {
    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
}

$content = [System.IO.File]::ReadAllText($template, [System.Text.Encoding]::UTF8)
$content = $content.Replace('<slug>', $Slug)
$content = $content.Replace('<nombre>', $ProjectName)
$content = $content.Replace('>=2.0.0', $Requires)

$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($targetFile, $content, $utf8)

Write-Host ''
Write-Host ("Skill de proyecto creada: {0}" -f $targetFile) -ForegroundColor Green
Write-Host ''
Write-Host 'Siguiente paso: completar el alcance, las reglas y las diferencias.'
Write-Host 'Sin límite de líneas. Si duplica una regla global, no es un delta: es un fork.'
Write-Host 'Después, registrar el proyecto en el perfil con el slug y la ruta.'
