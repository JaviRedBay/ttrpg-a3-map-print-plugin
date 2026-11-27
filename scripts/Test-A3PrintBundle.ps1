#Requires -Version 5.1
<#
.SYNOPSIS
Suite QA — Verifica integridad de originales, hojas A3 (200 DPI RGB), secuencia dúplex 0 conflictos y PDFs finales.
#>
param(
    [Parameter(Mandatory = $true)][string]$SourceDir,
    [Parameter(Mandatory = $true)][string]$WorkDir,
    [int]$ExpectedSourceCount = 0,
    [string]$ManifestCsv = '',
    [string]$SequenceCsv = '',
    [string]$DuplexPdf = '',
    [string]$IndexPdf = '',
    [string]$MontagePdf = '',
    [string]$SingleFolioPdf = '',
    [int]$ExpectedIndexPages = 1,
    [int]$ExpectedMontagePages = 0
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common-A3MapLib.ps1')

$failures = New-Object 'System.Collections.Generic.List[string]'

# 1. Integridad de originales
$srcFiles = @(Get-ChildItem -LiteralPath $SourceDir -Recurse -File)
if ($ExpectedSourceCount -gt 0 -and $srcFiles.Count -ne $ExpectedSourceCount) {
    $failures.Add("Recuento de originales distinto al esperado: actual=$($srcFiles.Count), esperado=$ExpectedSourceCount")
}

# 2. Manifest y hojas activas A3
if (-not $ManifestCsv) {
    $cands = @('MANIFEST_HOJAS_A3.csv', 'MANIFEST_HOJAS_A3_FINAL.csv')
    foreach ($c in $cands) {
        $p = Join-Path $WorkDir $c
        if (Test-Path -LiteralPath $p) { $ManifestCsv = $p; break }
    }
}
if ($ManifestCsv -and (Test-Path -LiteralPath $ManifestCsv)) {
    $man = @(Import-Csv -LiteralPath $ManifestCsv)
    $badSheets = 0
    foreach ($r in $man) {
        if (-not (Test-Path -LiteralPath $r.FullPath)) {
            $failures.Add("Falta hoja en disco: $($r.FullPath)")
            $badSheets++
            continue
        }
        $img = [System.Drawing.Image]::FromFile($r.FullPath)
        try {
            $w = [int]$img.Width; $h = [int]$img.Height
            $dx = [int][math]::Round($img.HorizontalResolution)
            $dy = [int][math]::Round($img.VerticalResolution)
            $pf = $img.PixelFormat
        } finally { $img.Dispose() }
        $isA3 = (($w -eq $script:A3_LONG_PX -and $h -eq $script:A3_SHORT_PX) -or ($w -eq $script:A3_SHORT_PX -and $h -eq $script:A3_LONG_PX))
        if (-not $isA3 -or $dx -ne 200 -or $dy -ne 200 -or $pf -ne [System.Drawing.Imaging.PixelFormat]::Format24bppRgb) {
            $failures.Add("Formato invalido en $($r.FileName): ${w}x${h}, ${dx}x${dy} DPI, $pf")
            $badSheets++
        }
    }
    Write-Host "QA Hojas A3: total=$($man.Count) | errores=$badSheets"
} else {
    Write-Warning "No se encontro Manifest CSV en $WorkDir; se omite verificacion de hojas individuales."
}

# 3. Secuencia duplex 0 conflictos
if (-not $SequenceCsv) {
    $seqCand = @(Get-ChildItem -LiteralPath $WorkDir -Filter 'SECUENCIA_PDF*.csv' -File | Select-Object -First 1)
    if ($seqCand.Count -gt 0) { $SequenceCsv = $seqCand[0].FullName }
}
$seqCount = 0
if ($SequenceCsv -and (Test-Path -LiteralPath $SequenceCsv)) {
    $seq = @(Import-Csv -LiteralPath $SequenceCsv | Sort-Object { [int]$_.PageNum })
    $seqCount = $seq.Count
    $consec = 0; $duplex = 0; $mixed = 0
    $tagsAt = {
        param($row)
        $set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($t in ($row.SourceFile -split '\s*\+\s*')) {
            $tr = $t.Trim()
            if ($tr) { [void]$set.Add($tr) }
        }
        return $set
    }
    $shares = {
        param($r1, $r2)
        $s1 = & $tagsAt $r1
        $s2 = & $tagsAt $r2
        foreach ($x in $s1) { if ($s2.Contains($x)) { return $true } }
        return $false
    }
    for ($i = 0; $i -lt ($seq.Count - 1); $i++) {
        if (& $shares $seq[$i] $seq[$i + 1]) { $consec++ }
    }
    for ($k = 0; $k -lt [math]::Floor($seq.Count / 2); $k++) {
        $a = $seq[$k * 2]; $b = $seq[$k * 2 + 1]
        if (& $shares $a $b) { $duplex++ }
        if ($a.Orient -ne $b.Orient) { $mixed++ }
    }
    if ($consec -ne 0) { $failures.Add("Conflictos consecutivos en secuencia PDF: $consec") }
    if ($duplex -ne 0) { $failures.Add("Conflictos cara/dorso en secuencia PDF: $duplex") }
    Write-Host "QA Secuencia Duplex: paginas=$($seq.Count) | confCaraDorso=$duplex | confConsecutivos=$consec | foliosMixtos=$mixed"
}

# 4. Validacion de PDFs
$checkPdf = {
    param([string]$path, [int]$expPages, [string]$label)
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return }
    $st = Get-PdfQuickStats -PdfPath $path
    if (-not $st.ValidHead -or -not $st.ValidEOF) {
        $failures.Add("$label invalido (%PDF/%%EOF): $path")
    }
    if ($expPages -gt 0 -and $st.PageCount -ne $expPages) {
        $failures.Add("$label tiene $($st.PageCount) paginas, se esperaban $expPages")
    }
    Write-Host ("QA PDF {0}: {1} ({2} MB | {3} pags | EOF={4})" -f $label, $st.Name, $st.SizeMB, $st.PageCount, $st.ValidEOF)
}

if (-not $DuplexPdf) {
    $d = Get-ChildItem -LiteralPath $WorkDir -Filter '*DOBLE_CARA*.pdf' -File | Select-Object -First 1
    if ($d) { $DuplexPdf = $d.FullName }
}
& $checkPdf $DuplexPdf $seqCount 'Duplex'

if ($IndexPdf) { & $checkPdf $IndexPdf $ExpectedIndexPages 'IndiceRapido' }
if ($MontagePdf) { & $checkPdf $MontagePdf $ExpectedMontagePages 'GuiaMontaje' }
if ($SingleFolioPdf) { & $checkPdf $SingleFolioPdf 2 'Guia1Folio' }

Write-Host "QA Originales intactos en '$SourceDir': $($srcFiles.Count) archivos."

if ($failures.Count -gt 0) {
    foreach ($fl in $failures) { Write-Error $fl }
    exit 1
}
Write-Host "QA_RESULT: PASS (0 errores)"
