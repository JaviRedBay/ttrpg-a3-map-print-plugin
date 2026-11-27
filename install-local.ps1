#Requires -Version 5.1
<#
.SYNOPSIS
Instala o vincula el plugin ttrpg-a3-map-print-plugin en la carpeta de plugins locales de Antigravity.
#>
param(
    [ValidateSet('Junction', 'Copy')]
    [string]$Mode = 'Junction',

    [string]$TargetRoot = (Join-Path $env:USERPROFILE '.gemini\config\plugins'),

    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = $PSScriptRoot
$pluginDirName = Split-Path -Path $repoRoot -Leaf
$destPath = Join-Path $TargetRoot $pluginDirName

if (-not (Test-Path -LiteralPath (Join-Path $repoRoot 'plugin.json'))) {
    throw "No se encuentra plugin.json en $repoRoot"
}

if (-not (Test-Path -LiteralPath $TargetRoot)) {
    New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null
}

if (Test-Path -LiteralPath $destPath) {
    $existing = Get-Item -LiteralPath $destPath -Force
    $isReparse = (($existing.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
    if ($isReparse -and -not $Force) {
        Write-Host "El plugin ya esta vinculado en: $destPath"
        return
    }
    if (-not $Force) {
        throw "Ya existe '$destPath'. Ejecuta con -Force para reemplazarlo."
    }
    if ($isReparse) {
        cmd /c rmdir "`"$destPath`"" | Out-Null
    } else {
        Remove-Item -LiteralPath $destPath -Recurse -Force
    }
}

if ($Mode -eq 'Junction') {
    try {
        New-Item -ItemType Junction -Path $destPath -Target $repoRoot | Out-Null
        Write-Host "Plugin vinculado mediante NTFS Junction: $destPath -> $repoRoot"
        return
    } catch {
        Write-Warning "No se pudo crear Junction ($($_.Exception.Message)). Se realizara una copia local."
    }
}

New-Item -ItemType Directory -Force -Path $destPath | Out-Null
$excludeDirs = @('.git', '_tmp', '_test_output', '_compact_guide_build', '_guide_pages_preview')
Get-ChildItem -LiteralPath $repoRoot -Force | Where-Object {
    $_.Name -notin $excludeDirs -and $_.Name -ne 'thumbs'
} | ForEach-Object {
    Copy-Item -LiteralPath $_.FullName -Destination $destPath -Recurse -Force
}

Write-Host "Plugin copiado en: $destPath"
