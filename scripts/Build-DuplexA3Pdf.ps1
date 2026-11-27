#Requires -Version 5.1
<#
.SYNOPSIS
Paso 3 — Secuencia hojas A3 en bloques puros H+H y V+V con 0 conflictos cara/dorso y genera PDF /DCTDecode 1:1 a 200 DPI.
#>
param(
    [Parameter(Mandatory = $true)][string]$WorkDir,
    [string]$ManifestPath = '',
    [string]$OutPdfName = 'MAPAS_A3_DOBLE_CARA.pdf',
    [string]$AnchorLastFileName = '',
    [int]$MaxAttempts = 400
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

$rows = @(Import-Csv -LiteralPath $ManifestPath)
if ($rows.Count -eq 0) { throw "El MANIFEST esta vacio." }

$items = New-Object 'System.Collections.Generic.List[PSObject]'
foreach ($r in $rows) {
    if (-not (Test-Path -LiteralPath $r.FullPath)) { throw "Falta hoja en disco: $($r.FullPath)" }
    $img = [System.Drawing.Image]::FromFile($r.FullPath)
    try {
        $w = [int]$img.Width; $h = [int]$img.Height
        $dx = [int][math]::Round($img.HorizontalResolution)
        $dy = [int][math]::Round($img.VerticalResolution)
        $pf = $img.PixelFormat
    } finally { $img.Dispose() }
    if ($dx -ne 200 -or $dy -ne 200 -or $pf -ne [System.Drawing.Imaging.PixelFormat]::Format24bppRgb) {
        throw "Formato invalido en $($r.FileName): ${dx}x${dy} DPI, $pf"
    }
    $orient = if ($w -eq $script:A3_LONG_PX -and $h -eq $script:A3_SHORT_PX) { 'H' } elseif ($w -eq $script:A3_SHORT_PX -and $h -eq $script:A3_LONG_PX) { 'V' } else { throw "Dimensiones fuera de A3 en $($r.FileName)" }

    $tags = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($t in ($r.SourceFile -split '\s*\+\s*')) {
        $tr = $t.Trim()
        if ($tr) { [void]$tags.Add($tr) }
    }

    $items.Add([PSCustomObject]@{
        MapNum     = [int]$r.MapNum
        Mapa       = $r.Mapa
        SourceFile = $r.SourceFile
        Opcion     = $r.Opcion
        Etiqueta   = $r.Etiqueta
        Orient     = $orient
        Width      = $w
        Height     = $h
        FileName   = $r.FileName
        FullPath   = $r.FullPath
        Tags       = $tags
    })
}

function Has-Conflict($a, $b) {
    if ($null -eq $a -or $null -eq $b) { return $false }
    foreach ($t in $a.Tags) { if ($b.Tags.Contains($t)) { return $true } }
    return $false
}

function Build-PoolSeq($poolSrc, $forbFirst, $forbLast, [int]$tries) {
    if ($poolSrc.Count -eq 0) { return @() }
    for ($att = 1; $att -le $tries; $att++) {
        $pool = New-Object 'System.Collections.Generic.List[PSObject]'
        foreach ($x in $poolSrc) { $pool.Add($x) }
        $firstCands = @($pool | Where-Object { -not (Has-Conflict $_ $forbFirst) })
        if ($firstCands.Count -eq 0) { return $null }

        $initFreq = @{}
        foreach ($p in $pool) { foreach ($t in $p.Tags) { if (-not $initFreq.ContainsKey($t)) { $initFreq[$t] = 0 }; $initFreq[$t]++ } }
        $start = $firstCands | Sort-Object {
            $mx = 0; foreach ($t in $_.Tags) { if ($initFreq[$t] -gt $mx) { $mx = $initFreq[$t] } }
            -($_.Tags.Count * 500 + $mx * 50) + (Get-Random -Maximum 25)
        } | Select-Object -First 1

        $order = New-Object 'System.Collections.Generic.List[PSObject]'
        $order.Add($start); [void]$pool.Remove($start)

        $fail = $false
        while ($pool.Count -gt 0) {
            $last = $order[$order.Count - 1]
            $isEnd = ($pool.Count -eq 1)
            $cands = @($pool | Where-Object { (-not (Has-Conflict $last $_)) -and (-not ($isEnd -and (Has-Conflict $_ $forbLast))) })
            if ($cands.Count -eq 0) { $fail = $true; break }
            $freq = @{}
            foreach ($p in $pool) { foreach ($t in $p.Tags) { if (-not $freq.ContainsKey($t)) { $freq[$t] = 0 }; $freq[$t]++ } }
            $pick = $cands | Sort-Object {
                $mx = 0; foreach ($t in $_.Tags) { if ($freq[$t] -gt $mx) { $mx = $freq[$t] } }
                -($mx * 100 + $_.Tags.Count * 20) + (Get-Random -Maximum 35)
            } | Select-Object -First 1
            $order.Add($pick); [void]$pool.Remove($pick)
        }
        if (-not $fail -and $order.Count -eq $poolSrc.Count) {
            if ((Has-Conflict $order[0] $forbFirst) -or (Has-Conflict $order[$order.Count - 1] $forbLast)) { continue }
            $ok = $true
            for ($i = 0; $i -lt ($order.Count - 1); $i++) { if (Has-Conflict $order[$i] $order[$i + 1]) { $ok = $false; break } }
            if ($ok) { return $order }
        }
    }
    return $null
}

$anchorItem = $null
if ($AnchorLastFileName) {
    $anchorItem = @($items | Where-Object { $_.FileName -eq $AnchorLastFileName } | Select-Object -First 1)[0]
    if (-not $anchorItem) { throw "AnchorLastFileName no encontrado en MANIFEST: $AnchorLastFileName" }
}

$hPool = @($items | Where-Object { $_.Orient -eq 'H' -and (-not $anchorItem -or $_.FileName -ne $anchorItem.FileName) })
$vPool = @($items | Where-Object { $_.Orient -eq 'V' -and (-not $anchorItem -or $_.FileName -ne $anchorItem.FileName) })

$finalSeq = $null
for ($ga = 1; $ga -le 30; $ga++) {
    $hForbLast = if ($anchorItem -and $anchorItem.Orient -eq 'H' -and $vPool.Count -eq 0) { $anchorItem } else { $null }
    $hSeq = Build-PoolSeq $hPool $null $hForbLast $MaxAttempts
    if ($null -eq $hSeq) { continue }
    $lastH = if ($hSeq.Count -gt 0) { $hSeq[$hSeq.Count - 1] } else { $null }
    $vForbLast = if ($anchorItem -and $anchorItem.Orient -eq 'V') { $anchorItem } else { $null }
    $vSeq = Build-PoolSeq $vPool $lastH $vForbLast $MaxAttempts
    if ($null -eq $vSeq) { continue }

    $cand = New-Object 'System.Collections.Generic.List[PSObject]'
    foreach ($x in $hSeq) { $cand.Add($x) }
    foreach ($x in $vSeq) { $cand.Add($x) }
    if ($anchorItem) { $cand.Add($anchorItem) }
    $finalSeq = $cand
    break
}

if (-not $finalSeq -or $finalSeq.Count -ne $items.Count) {
    throw "No se pudo resolver una secuencia sin conflictos para las $($items.Count) hojas."
}

$mixedCount = 0
for ($k = 0; $k -lt [math]::Floor($finalSeq.Count / 2); $k++) {
    if ($finalSeq[$k * 2].Orient -ne $finalSeq[$k * 2 + 1].Orient) { $mixedCount++ }
}
if ($mixedCount -gt 0) {
    Write-Warning "Atencion: ambos bloques (H y V) son impares; existe $mixedCount folio mixto en la transicion H/V."
}

$pdfOut = Join-Path $WorkDir $OutPdfName
Write-LosslessJpegPdf -PageItems $finalSeq.ToArray() -OutPdfPath $pdfOut -SourceDpi 200.0

$seqCsv = Join-Path $WorkDir ("SECUENCIA_PDF_{0}P.csv" -f $finalSeq.Count)
$txtOut = Join-Path $WorkDir 'INDICE_PAGINAS_PDF_DOBLE_CARA.txt'

$seqRows = New-Object 'System.Collections.Generic.List[PSObject]'
$txtLines = New-Object 'System.Collections.Generic.List[string]'
$totFolios = [math]::Ceiling($finalSeq.Count / 2.0)

$txtLines.Add("INDICE DE IMPRESION DOBLE CARA A3 - $($finalSeq.Count) PAGINAS ($totFolios FOLIOS) | 0 CONFLICTOS CARA/DORSO")
$txtLines.Add(("{0,-12} | {1,-58} | {2}" -f "FOLIO", "CARA A (IMPAR)", "CARA B (PAR)"))
$txtLines.Add(("-" * 130))

for ($k = 0; $k -lt $totFolios; $k++) {
    $pA = $k * 2 + 1
    $itA = $finalSeq[$k * 2]
    $seqRows.Add([PSCustomObject]@{
        PageNum = $pA; FolioNum = $k + 1; Side = 'A'; Orient = $itA.Orient
        MapNum = $itA.MapNum; Mapa = $itA.Mapa; Opcion = $itA.Opcion; Etiqueta = $itA.Etiqueta
        FileName = $itA.FileName; SourceFile = $itA.SourceFile
    })
    $strA = "P{0:D3} [{1}] {2} ({3})" -f $pA, $itA.Etiqueta, $itA.Mapa, $itA.FileName

    $strB = "(CARA TRASERA EN BLANCO - TOTAL IMPAR)"
    if (($k * 2 + 1) -lt $finalSeq.Count) {
        $pB = $k * 2 + 2
        $itB = $finalSeq[$k * 2 + 1]
        $seqRows.Add([PSCustomObject]@{
            PageNum = $pB; FolioNum = $k + 1; Side = 'B'; Orient = $itB.Orient
            MapNum = $itB.MapNum; Mapa = $itB.Mapa; Opcion = $itB.Opcion; Etiqueta = $itB.Etiqueta
            FileName = $itB.FileName; SourceFile = $itB.SourceFile
        })
        $strB = "P{0:D3} [{1}] {2} ({3})" -f $pB, $itB.Etiqueta, $itB.Mapa, $itB.FileName
    }
    $txtLines.Add(("{0,-12} | {1,-58} | {2}" -f ("F{0:D2}/{1:D2} ({2})" -f ($k + 1), $totFolios, $itA.Orient), $strA, $strB))
}

$seqRows | Export-Csv -Path $seqCsv -NoTypeInformation -Encoding UTF8
[System.IO.File]::WriteAllLines($txtOut, $txtLines.ToArray(), [System.Text.Encoding]::UTF8)

$pdfInfo = Get-PdfQuickStats -PdfPath $pdfOut
Write-Host "PDF duplex generado: $($pdfInfo.Name) ($($pdfInfo.SizeMB) MB, $($pdfInfo.PageCount) pags, 0 conflictos, folios mixtos=$mixedCount)"
Write-Host "Secuencia guardada: $seqCsv"
