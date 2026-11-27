#Requires -Version 5.1
<#
.SYNOPSIS
Paso 0 — Escanea una carpeta de mapas originales (SOLO LECTURA) y genera un borrador de project-config.json.
#>
param(
    [Parameter(Mandatory = $true)][string]$SourceDir,
    [Parameter(Mandatory = $true)][string]$OutputDir,
    [Parameter(Mandatory = $true)][string]$OutConfigPath,
    [string]$ProjectName = 'Nueva Campana TTRPG',
    [string]$ProjectTitle = 'MAPAS TTRPG A3',
    [double]$DefaultPxPerSquare = 0.0,
    [int]$BorderThreshold = 20,
    [switch]$Recurse
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common-A3MapLib.ps1')

if (-not ('A3IntakeScanner' -as [type])) {
$cs = @'
using System;
using System.Drawing;
using System.Drawing.Imaging;

public class A3IntakeInfo {
    public int Width, Height;
    public double DpiX, DpiY;
    public int BoxX0, BoxY0, BoxX1, BoxY1;
    public string MarginKind;
}

public static class A3IntakeScanner {
    public static A3IntakeInfo Scan(string path, int darkThreshold) {
        using (var img = Image.FromFile(path))
        using (var bmp = new Bitmap(img)) {
            int w = bmp.Width, h = bmp.Height;
            var info = new A3IntakeInfo {
                Width = w, Height = h,
                DpiX = Math.Round(img.HorizontalResolution, 1),
                DpiY = Math.Round(img.VerticalResolution, 1)
            };
            // Muestrear esquinas para detectar color de margen predominante (negro vs blanco)
            Color c0 = bmp.GetPixel(0, 0);
            Color c1 = bmp.GetPixel(w - 1, h - 1);
            bool nearWhiteBorder = (c0.R >= 242 && c0.G >= 242 && c0.B >= 242 && c1.R >= 242 && c1.G >= 242 && c1.B >= 242);
            bool nearBlackBorder = (c0.R <= darkThreshold && c0.G <= darkThreshold && c0.B <= darkThreshold &&
                                    c1.R <= darkThreshold && c1.G <= darkThreshold && c1.B <= darkThreshold);
            info.MarginKind = nearWhiteBorder ? "Blanco" : (nearBlackBorder ? "Negro" : "Ilustrado/Mixto");

            if (!nearWhiteBorder && !nearBlackBorder) {
                info.BoxX0 = 0; info.BoxY0 = 0; info.BoxX1 = w; info.BoxY1 = h;
                return info;
            }

            int step = Math.Max(1, Math.Min(w, h) / 400);
            int x0 = w, y0 = h, x1 = 0, y1 = 0;
            for (int y = 0; y < h; y += step) {
                for (int x = 0; x < w; x += step) {
                    Color p = bmp.GetPixel(x, y);
                    bool isMargin = nearWhiteBorder
                        ? (p.R >= 242 && p.G >= 242 && p.B >= 242)
                        : (p.R <= darkThreshold && p.G <= darkThreshold && p.B <= darkThreshold);
                    if (!isMargin) {
                        if (x < x0) x0 = x;
                        if (y < y0) y0 = y;
                        if (x > x1) x1 = x;
                        if (y > y1) y1 = y;
                    }
                }
            }
            if (x1 <= x0 || y1 <= y0) {
                info.BoxX0 = 0; info.BoxY0 = 0; info.BoxX1 = w; info.BoxY1 = h;
            } else {
                info.BoxX0 = Math.Max(0, x0 - step);
                info.BoxY0 = Math.Max(0, y0 - step);
                info.BoxX1 = Math.Min(w, x1 + step);
                info.BoxY1 = Math.Min(h, y1 + step);
            }
            return info;
        }
    }
}
'@
Add-Type -TypeDefinition $cs -ReferencedAssemblies System.Drawing
}

if (-not (Test-Path -LiteralPath $SourceDir)) { throw "No existe SourceDir: $SourceDir" }

$files = @(Get-ChildItem -LiteralPath $SourceDir -File -Recurse:$Recurse |
    Where-Object { $_.Extension -match '^\.(jpg|jpeg|png)$' } |
    Sort-Object Name)

if ($files.Count -eq 0) { throw "No se encontraron imagenes JPG/PNG en $SourceDir" }

$maps = New-Object 'System.Collections.Generic.List[object]'
$idx = 1
foreach ($f in $files) {
    $scan = [A3IntakeScanner]::Scan($f.FullName, $BorderThreshold)
    $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
    $cleanName = ($base -replace '[_-]+', ' ').Trim()
    $folderSlug = ('{0:D2}_{1}' -f $idx, ($base -replace '[^A-Za-z0-9_]+', '_'))

    # Inferir px/casilla del nombre de archivo si aparece formato _40x30_200ppi o _140px
    $pxSq = $DefaultPxPerSquare
    if ($pxSq -le 0) {
        if ($f.Name -match '(\d+)ppi') { $pxSq = [double]$Matches[1] }
        elseif ($f.Name -match '(\d+(?:\.\d+)?)px') { $pxSq = [double]$Matches[1] }
    }

    $cw = $scan.BoxX1 - $scan.BoxX0
    $ch = $scan.BoxY1 - $scan.BoxY0
    $ar = [math]::Round($cw / [math]::Max(1, $ch), 2)
    $defaultOpt = if ($cw -ge $ch) { 'C' } else { 'B' }

    $maps.Add([ordered]@{
        mapNum         = $idx
        sourceFile     = $f.Name
        displayName    = $cleanName
        mapFolder      = $folderSlug
        mapType        = 'Standard'
        scaleType      = '1:1'
        pxPerSquare    = $pxSq
        scaleNote      = if ($pxSq -gt 0) { "$pxSq px/cas." } else { 'PENDIENTE_CALIBRAR_PX_POR_CASILLA' }
        sourceInfo     = [ordered]@{
            widthPx    = $scan.Width
            heightPx   = $scan.Height
            dpiX       = $scan.DpiX
            dpiY       = $scan.DpiY
            aspectRatio = $ar
            marginKind = $scan.MarginKind
        }
        contentBox     = [ordered]@{
            x0 = $scan.BoxX0
            y0 = $scan.BoxY0
            x1 = $scan.BoxX1
            y1 = $scan.BoxY1
        }
        selectedOption = $defaultOpt
        strategies     = [ordered]@{
            A = [ordered]@{ description = 'Rejilla H centrada'; mode = 'Grid'; orient = 'H'; align = 'Center'; dropEmpty = $true }
            B = [ordered]@{ description = 'Rejilla V centrada'; mode = 'Grid'; orient = 'V'; align = 'Center'; dropEmpty = $true }
            C = [ordered]@{ description = 'Filas H desfasadas sin restriccion de alineacion'; mode = 'StaggeredRows'; orient = 'H' }
            D = [ordered]@{ description = 'Columnas V desfasadas sin restriccion de alineacion'; mode = 'StaggeredCols'; orient = 'V' }
        }
        adjustments    = [ordered]@{
            shiftAllGridX = 0.0
            shiftAllGridY = 0.0
            shiftSlices   = @()
            expandLabels  = @()
            dropLabels    = @()
        }
        circles        = @()
    })

    Write-Host ('{0,2} | {1,-36} | {2}x{3} ({4} DPI) | AR={5} | Margen={6} | px/cas={7}' -f $idx, $f.Name, $scan.Width, $scan.Height, $scan.DpiX, $ar, $scan.MarginKind, $pxSq)
    $idx++
}

$cfg = [ordered]@{
    projectName        = $ProjectName
    projectTitle       = $ProjectTitle
    sourceDir          = $SourceDir
    outputDir          = $OutputDir
    maxOptions         = 4
    anchorLastFileName = ''
    maps               = $maps
}

$cfgParent = Split-Path -Path $OutConfigPath -Parent
if ($cfgParent -and -not (Test-Path -LiteralPath $cfgParent)) {
    New-Item -ItemType Directory -Force -Path $cfgParent | Out-Null
}
$cfg | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $OutConfigPath -Encoding UTF8
Write-Host "`nConfiguracion borrador escrita en: $OutConfigPath ($($maps.Count) mapas)"
