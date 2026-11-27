#Requires -Version 5.1
<#
.SYNOPSIS
Paso 2 — Detecta retales parciales, propone emparejamientos Multi-Mapa (-Mode Propose) y los aplica (-Mode Apply) moviendo originales a backup.
#>
param(
    [Parameter(Mandatory = $true)][string]$WorkDir,
    [string]$ManifestPath = '',
    [ValidateSet('Propose', 'Apply')]
    [string]$Mode = 'Propose',
    [string]$PlanPath = '',
    [double]$MinWhitePct = 25.0,
    [int]$MinGapPx = 40,
    [int]$JpegQuality = 94
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common-A3MapLib.ps1')

if (-not $ManifestPath) {
    foreach ($cand in @('MANIFEST_HOJAS_A3.csv', 'MANIFEST_HOJAS_A3_FINAL.csv')) {
        $p = Join-Path $WorkDir $cand
        if (Test-Path -LiteralPath $p) { $ManifestPath = $p; break }
    }
}
if (-not $ManifestPath -or -not (Test-Path -LiteralPath $ManifestPath)) {
    throw "No se encontro MANIFEST CSV en $WorkDir"
}
if (-not $PlanPath) { $PlanPath = Join-Path $WorkDir 'multimap-plan.json' }

$rows = @(Import-Csv -LiteralPath $ManifestPath)

if ($Mode -eq 'Propose') {
    $partials = New-Object 'System.Collections.Generic.List[PSObject]'
    foreach ($r in $rows) {
        if ($r.Opcion -eq 'MM') { continue }
        $wp = Parse-InvDouble $r.WhitePct
        if ($wp -ge $MinWhitePct) {
            $partials.Add([PSCustomObject]@{
                MapNum     = [int]$r.MapNum
                Mapa       = $r.Mapa
                SourceFile = $r.SourceFile
                FileName   = $r.FileName
                Etiqueta   = $r.Etiqueta
                Orient     = $r.Orientacion
                CW         = [int]$r.ContentW
                CH         = [int]$r.ContentH
                WhitePct   = $wp
            })
        }
    }

    function Get-Dims($item, [bool]$rot) {
        if (-not $rot) { return @($item.CW, $item.CH) }
        return @($item.CH, $item.CW)
    }

    $candidates = New-Object 'System.Collections.Generic.List[PSObject]'
    for ($i = 0; $i -lt $partials.Count; $i++) {
        for ($j = $i + 1; $j -lt $partials.Count; $j++) {
            $a = $partials[$i]; $b = $partials[$j]
            if ($a.MapNum -eq $b.MapNum) { continue } # Regla: nunca 2 piezas del mismo mapa

            foreach ($rotA in @($false, $true)) {
                foreach ($rotB in @($false, $true)) {
                    $da = Get-Dims $a $rotA
                    $db = Get-Dims $b $rotB
                    # Probar lienzo H (3307x2339) y V (2339x3307), apilado H o V
                    foreach ($tOr in @('H', 'V')) {
                        $tW = if ($tOr -eq 'H') { $script:A3_LONG_PX } else { $script:A3_SHORT_PX }
                        $tH = if ($tOr -eq 'H') { $script:A3_SHORT_PX } else { $script:A3_LONG_PX }
                        # Apilado vertical (Y): ambas anchuras <= tW y suma alturas + MinGapPx <= tH
                        if ($da[0] -le $tW -and $db[0] -le $tW -and ($da[1] + $db[1] + $MinGapPx) -le $tH) {
                            $gap = $tH - ($da[1] + $db[1])
                            $candidates.Add([PSCustomObject]@{
                                A = $a; B = $b; RotA = $rotA; RotB = $rotB; TargetOrient = $tOr; Axis = 'Y'
                                CutCoord = [int]($da[1] + [math]::Floor($gap / 2)); GapPx = $gap
                                Score = ($a.WhitePct + $b.WhitePct) + $(if ($rotA -or $rotB) { 0 } else { 15 })
                            })
                        }
                        # Apilado horizontal (X): ambas alturas <= tH y suma anchuras + MinGapPx <= tW
                        if ($da[1] -le $tH -and $db[1] -le $tH -and ($da[0] + $db[0] + $MinGapPx) -le $tW) {
                            $gap = $tW - ($da[0] + $db[0])
                            $candidates.Add([PSCustomObject]@{
                                A = $a; B = $b; RotA = $rotA; RotB = $rotB; TargetOrient = $tOr; Axis = 'X'
                                CutCoord = [int]($da[0] + [math]::Floor($gap / 2)); GapPx = $gap
                                Score = ($a.WhitePct + $b.WhitePct) + $(if ($rotA -or $rotB) { 0 } else { 15 })
                            })
                        }
                    }
                }
            }
        }
    }

    # Seleccion greedy sin reutilizar hojas
    $usedFiles = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $selected = New-Object 'System.Collections.Generic.List[PSObject]'
    foreach ($cand in ($candidates | Sort-Object Score -Descending)) {
        if ($usedFiles.Contains($cand.A.FileName) -or $usedFiles.Contains($cand.B.FileName)) { continue }
        [void]$usedFiles.Add($cand.A.FileName)
        [void]$usedFiles.Add($cand.B.FileName)
        $selected.Add($cand)
    }

    $pairsOut = New-Object 'System.Collections.Generic.List[object]'
    $md = New-Object 'System.Collections.Generic.List[string]'
    $md.Add("# Propuesta de Empaquetado Multi-Mapa A3")
    $md.Add("")
    $md.Add("- **Hojas parciales detectadas (`WhitePct >= $MinWhitePct%`):** $($partials.Count)")
    $md.Add("- **Emparejamientos propuestos (ahorro directo):** $($selected.Count) hojas A3 menos")
    $md.Add("")
    $md.Add("| MM | Pieza A | Rot A | Pieza B | Rot B | Lienzo | Corte | Margen libre |")
    $md.Add("|---:|---|:---:|---|:---:|:---:|---|---:|")

    $totMM = $selected.Count
    for ($k = 0; $k -lt $totMM; $k++) {
        $s = $selected[$k]; $idx = $k + 1
        $outName = ("MultiMapa_{0:D2}_de_{1:D2}.jpg" -f $idx, $totMM)
        $pairsOut.Add([ordered]@{
            mmIndex        = $idx
            outputFileName = $outName
            targetOrient   = $s.TargetOrient
            cutAxis        = $s.Axis
            cutCoordPx     = $s.CutCoord
            pieceA         = [ordered]@{
                mapNum     = $s.A.MapNum
                sourceFile = $s.A.SourceFile
                fileName   = $s.A.FileName
                etiqueta   = $s.A.Etiqueta
                rotate90   = $s.RotA
                placement  = $(if ($s.Axis -eq 'Y') { 'Top' } else { 'Left' })
            }
            pieceB         = [ordered]@{
                mapNum     = $s.B.MapNum
                sourceFile = $s.B.SourceFile
                fileName   = $s.B.FileName
                etiqueta   = $s.B.Etiqueta
                rotate90   = $s.RotB
                placement  = $(if ($s.Axis -eq 'Y') { 'Bottom' } else { 'Right' })
            }
        })
        $md.Add("| MM-$($idx.ToString('D2')) | #$($s.A.MapNum) $($s.A.Mapa) [$($s.A.Etiqueta)] | $($s.RotA) | #$($s.B.MapNum) $($s.B.Mapa) [$($s.B.Etiqueta)] | $($s.RotB) | $($s.TargetOrient) | $($s.Axis)=$($s.CutCoord) px | $($s.GapPx) px |")
    }

    ([ordered]@{ workDir = $WorkDir; minGapPx = $MinGapPx; pairs = $pairsOut } | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath $PlanPath -Encoding UTF8
    [System.IO.File]::WriteAllLines((Join-Path $WorkDir 'PROPUESTA_MULTIMAPA.md'), $md.ToArray(), [System.Text.Encoding]::UTF8)
    Write-Host "Propuesta MultiMapa generada ($($selected.Count) pares) -> $PlanPath"
    return
}

# Mode = Apply
if (-not (Test-Path -LiteralPath $PlanPath)) { throw "No existe el plan MultiMapa: $PlanPath" }
$plan = Get-Content -LiteralPath $PlanPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($plan.pairs.Count -eq 0) { Write-Host "Plan MultiMapa vacio; sin cambios."; return }

$rowByFile = @{}
foreach ($r in $rows) { $rowByFile[$r.FileName] = $r }

$mmDir  = Join-Path $WorkDir 'Mapas_Combinados_MultiMapa_A3'
$bkpDir = Join-Path $WorkDir '_HOJAS_REEMPLAZADAS_BACKUP'
New-Item -ItemType Directory -Force -Path $mmDir, $bkpDir | Out-Null

function Get-TightContentCrop($imgPath, [int]$cw, [int]$ch, [bool]$rot90) {
    $src = [System.Drawing.Bitmap]::new($imgPath)
    try {
        # Extraer el bloque contenido centrado que genero RenderA3Slice
        $ix0 = [math]::Max(0, [int][math]::Floor(($src.Width - $cw) * 0.5))
        $iy0 = [math]::Max(0, [int][math]::Floor(($src.Height - $ch) * 0.5))
        $rw = [math]::Min($src.Width - $ix0, $cw)
        $rh = [math]::Min($src.Height - $iy0, $ch)
        $crop = New-Object System.Drawing.Bitmap($rw, $rh, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $g = [System.Drawing.Graphics]::FromImage($crop)
        try {
            $g.DrawImage($src, (New-Object System.Drawing.Rectangle(0, 0, $rw, $rh)), $ix0, $iy0, $rw, $rh, [System.Drawing.GraphicsUnit]::Pixel)
        } finally { $g.Dispose() }
        if ($rot90) { $crop.RotateFlip([System.Drawing.RotateFlipType]::Rotate90FlipNone) }
        return $crop
    } finally { $src.Dispose() }
}

$replacedFiles = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
$newRows = New-Object 'System.Collections.Generic.List[PSObject]'
$mmPieces = New-Object 'System.Collections.Generic.List[PSObject]'

foreach ($pair in $plan.pairs) {
    $rA = $rowByFile[$pair.pieceA.fileName]
    $rB = $rowByFile[$pair.pieceB.fileName]
    if (-not $rA -or -not $rB) { throw "No se encuentran ambas hojas en el MANIFEST para $($pair.outputFileName)" }
    if ([int]$rA.MapNum -eq [int]$rB.MapNum) { throw "VIOLACION MULTI-MAPA: Mismo mapa $($rA.MapNum) en $($pair.outputFileName)" }

    $bmpA = Get-TightContentCrop $rA.FullPath ([int]$rA.ContentW) ([int]$rA.ContentH) ([bool]$pair.pieceA.rotate90)
    $bmpB = Get-TightContentCrop $rB.FullPath ([int]$rB.ContentW) ([int]$rB.ContentH) ([bool]$pair.pieceB.rotate90)
    $tW = if ($pair.targetOrient -eq 'H') { $script:A3_LONG_PX } else { $script:A3_SHORT_PX }
    $tH = if ($pair.targetOrient -eq 'H') { $script:A3_SHORT_PX } else { $script:A3_LONG_PX }

    $canvas = New-Object System.Drawing.Bitmap($tW, $tH, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $g = [System.Drawing.Graphics]::FromImage($canvas)
        try {
            $g.Clear([System.Drawing.Color]::White)
            if ($pair.cutAxis -eq 'Y') {
                $ax = [int][math]::Floor(($tW - $bmpA.Width) * 0.5)
                $bx = [int][math]::Floor(($tW - $bmpB.Width) * 0.5)
                $by = $tH - $bmpB.Height
                $g.DrawImage($bmpA, $ax, 0, $bmpA.Width, $bmpA.Height)
                $g.DrawImage($bmpB, $bx, $by, $bmpB.Width, $bmpB.Height)
                $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(160, 160, 160), 2.0)
                $pen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
                $g.DrawLine($pen, 0, [int]$pair.cutCoordPx, $tW, [int]$pair.cutCoordPx)
                $pen.Dispose()
            } else {
                $ay = [int][math]::Floor(($tH - $bmpA.Height) * 0.5)
                $by = [int][math]::Floor(($tH - $bmpB.Height) * 0.5)
                $bx = $tW - $bmpB.Width
                $g.DrawImage($bmpA, 0, $ay, $bmpA.Width, $bmpA.Height)
                $g.DrawImage($bmpB, $bx, $by, $bmpB.Width, $bmpB.Height)
                $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(160, 160, 160), 2.0)
                $pen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
                $g.DrawLine($pen, [int]$pair.cutCoordPx, 0, [int]$pair.cutCoordPx, $tH)
                $pen.Dispose()
            }
        } finally { $g.Dispose() }

        $outMmPath = Join-Path $mmDir $pair.outputFileName
        Save-JpegImage -Bitmap $canvas -OutPath $outMmPath -Quality $JpegQuality -Dpi 200.0
    } finally {
        $bmpA.Dispose(); $bmpB.Dispose(); $canvas.Dispose()
    }

    # Mover sustituidas a backup
    foreach ($orig in @($rA, $rB)) {
        [void]$replacedFiles.Add($orig.FileName)
        Move-Item -LiteralPath $orig.FullPath -Destination (Join-Path $bkpDir $orig.FileName) -Force
    }

    $mmTag = ('MM-{0:D2}' -f [int]$pair.mmIndex)
    $newRows.Add([PSCustomObject]@{
        MapNum           = 99
        Mapa             = ("MultiMapa {0:D2} ({1} {2} + {3} {4})" -f [int]$pair.mmIndex, $rA.Mapa, $rA.Etiqueta, $rB.Mapa, $rB.Etiqueta)
        SourceFile       = "$($rA.SourceFile) + $($rB.SourceFile)"
        MapFolder        = 'Mapas_Combinados_MultiMapa_A3'
        Opcion           = 'MM'
        SheetNum         = [int]$pair.mmIndex
        TotalMapSheets   = $plan.pairs.Count
        Etiqueta         = $mmTag
        Orientacion      = $pair.targetOrient
        WidthPx          = $tW
        HeightPx         = $tH
        ContentW         = $tW
        ContentH         = $tH
        WhitePct         = '0.0'
        SrcX0            = '0'
        SrcY0            = '0'
        SrcX1            = '0'
        SrcY1            = '0'
        CustomAdjustment = "Corte $($pair.cutAxis)=$($pair.cutCoordPx) px"
        FileName         = $pair.outputFileName
        FullPath         = $outMmPath
    })

    foreach ($pTuple in @(@($rA, $pair.pieceA), @($rB, $pair.pieceB))) {
        $origR = $pTuple[0]; $pCfg = $pTuple[1]
        $mmPieces.Add([PSCustomObject]@{
            MMTag          = $mmTag
            OutputFileName = $pair.outputFileName
            CutAxis        = $pair.cutAxis
            CutCoordPx     = $pair.cutCoordPx
            MapNum         = $origR.MapNum
            Mapa           = $origR.Mapa
            SourceFile     = $origR.SourceFile
            Etiqueta       = $origR.Etiqueta
            SortKey        = $origR.SheetNum
            Orientacion    = $origR.Orientacion
            Rotate90       = $pCfg.rotate90
            Placement      = $pCfg.placement
            ContentW       = $origR.ContentW
            ContentH       = $origR.ContentH
            WhitePct       = $origR.WhitePct
            SrcX0          = $origR.SrcX0
            SrcY0          = $origR.SrcY0
            SrcX1          = $origR.SrcX1
            SrcY1          = $origR.SrcY1
        })
    }
}

$updatedManifest = New-Object 'System.Collections.Generic.List[PSObject]'
foreach ($r in $rows) {
    if (-not $replacedFiles.Contains($r.FileName)) { $updatedManifest.Add($r) }
}
foreach ($nr in $newRows) { $updatedManifest.Add($nr) }

$updatedManifest | Export-Csv -Path $ManifestPath -NoTypeInformation -Encoding UTF8
$mmPieces | Export-Csv -Path (Join-Path $WorkDir 'MULTIMAP_PIECES.csv') -NoTypeInformation -Encoding UTF8
Write-Host "MultiMapa aplicado: $($newRows.Count) hojas combinadas, $($replacedFiles.Count) respaldadas en _HOJAS_REEMPLAZADAS_BACKUP."
