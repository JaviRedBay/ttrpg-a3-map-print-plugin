#Requires -Version 5.1
<#
.SYNOPSIS
Librería compartida de utilidades A3 (200 DPI), PDF sin pérdida (/DCTDecode), Chromium Headless y verificación.
#>

Add-Type -AssemblyName System.Drawing

$script:A3_LONG_PX  = 3307
$script:A3_SHORT_PX = 2339
$script:DPI_PRINT   = 200.0
$script:INV_CULTURE = [System.Globalization.CultureInfo]::InvariantCulture

function Parse-InvDouble {
    param([object]$Value, [double]$Default = 0.0)
    if ($null -eq $Value) { return $Default }
    $s = ($Value.ToString()).Trim()
    if (-not $s) { return $Default }
    $s = $s -replace ',', '.'
    $out = 0.0
    if ([double]::TryParse($s, [System.Globalization.NumberStyles]::Float, $script:INV_CULTURE, [ref]$out)) {
        return $out
    }
    return $Default
}

function Format-InvDouble {
    param([double]$Value, [int]$Decimals = 2)
    $fmt = if ($Decimals -le 0) { '0' } else { '0.' + ('0' * $Decimals) }
    return $Value.ToString($fmt, $script:INV_CULTURE)
}

function Get-OptionalProp {
    param([object]$Obj, [string]$Name, [object]$Default = $null)
    if ($null -eq $Obj) { return $Default }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -eq $p) { return $Default }
    return $p.Value
}

function Format-FolioRange {
    param([int[]]$Folios)
    $uniq = @($Folios | Sort-Object -Unique)
    if ($uniq.Count -eq 0) { return '' }
    $parts = New-Object 'System.Collections.Generic.List[string]'
    $i = 0
    while ($i -lt $uniq.Count) {
        $start = $uniq[$i]
        $end = $start
        while (($i + 1 -lt $uniq.Count) -and ($uniq[$i + 1] -eq ($end + 1))) {
            $i++
            $end = $uniq[$i]
        }
        if (($end - $start + 1) -ge 4) {
            $parts.Add(('F{0:D2}..F{1:D2}' -f $start, $end))
        } else {
            for ($v = $start; $v -le $end; $v++) { $parts.Add(('F{0:D2}' -f $v)) }
        }
        $i++
    }
    return ($parts -join ', ')
}

function Get-JpegCodec {
    return ([System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() |
        Where-Object { $_.MimeType -eq 'image/jpeg' } |
        Select-Object -First 1)
}

function Save-JpegImage {
    param(
        [Parameter(Mandatory = $true)][System.Drawing.Bitmap]$Bitmap,
        [Parameter(Mandatory = $true)][string]$OutPath,
        [int]$Quality = 94,
        [float]$Dpi = 200.0
    )
    $parent = Split-Path -Path $OutPath -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $Bitmap.SetResolution($Dpi, $Dpi)
    $codec = Get-JpegCodec
    $ep = New-Object System.Drawing.Imaging.EncoderParameters(1)
    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$Quality)
    try {
        $Bitmap.Save($OutPath, $codec, $ep)
    } finally {
        $ep.Dispose()
    }
}

function Write-LosslessJpegPdf {
    param(
        [Parameter(Mandatory = $true)][object[]]$PageItems,
        [Parameter(Mandatory = $true)][string]$OutPdfPath,
        [double]$SourceDpi = 200.0
    )
    $parent = Split-Path -Path $OutPdfPath -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $enc = [System.Text.Encoding]::ASCII
    $fs = [System.IO.File]::Create($OutPdfPath)
    try {
        $offsets = New-Object 'System.Collections.Generic.List[long]'
        $offsets.Add(0)

        $writeStr = {
            param([string]$s)
            $b = $enc.GetBytes($s)
            $fs.Write($b, 0, $b.Length)
        }

        & $writeStr "%PDF-1.4`n"
        $fs.Write([byte[]]@(0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A), 0, 6)

        $nPages = $PageItems.Count
        $offsets.Add($fs.Position)
        & $writeStr "1 0 obj`n<< /Type /Catalog /Pages 2 0 R >>`nendobj`n"

        $kids = (0..($nPages - 1) | ForEach-Object { "$(2 + $_ * 3 + 1) 0 R" }) -join ' '
        $offsets.Add($fs.Position)
        & $writeStr "2 0 obj`n<< /Type /Pages /Kids [ $kids ] /Count $nPages >>`nendobj`n"

        for ($i = 0; $i -lt $nPages; $i++) {
            $it = $PageItems[$i]
            $pObj = 2 + $i * 3 + 1
            $cObj = 2 + $i * 3 + 2
            $iObj = 2 + $i * 3 + 3
            $pw = [int]$it.Width
            $ph = [int]$it.Height
            $ptW = ([math]::Round($pw * 72.0 / $SourceDpi, 2)).ToString('0.00', $script:INV_CULTURE)
            $ptH = ([math]::Round($ph * 72.0 / $SourceDpi, 2)).ToString('0.00', $script:INV_CULTURE)
            $streamStr = "q $ptW 0 0 $ptH 0 0 cm /Im1 Do Q`n"
            $streamLen = $enc.GetByteCount($streamStr)

            $offsets.Add($fs.Position)
            & $writeStr "$pObj 0 obj`n<< /Type /Page /Parent 2 0 R /MediaBox [ 0 0 $ptW $ptH ] /Resources << /XObject << /Im1 $iObj 0 R >> >> /Contents $cObj 0 R >>`nendobj`n"

            $offsets.Add($fs.Position)
            & $writeStr "$cObj 0 obj`n<< /Length $streamLen >>`nstream`n${streamStr}`nendstream`nendobj`n"

            $imgFs = [System.IO.File]::OpenRead($it.FullPath)
            try {
                $imgLen = $imgFs.Length
                $offsets.Add($fs.Position)
                & $writeStr "$iObj 0 obj`n<< /Type /XObject /Subtype /Image /Width $pw /Height $ph /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length $imgLen >>`nstream`n"
                $imgFs.CopyTo($fs)
            } finally {
                $imgFs.Dispose()
            }
            & $writeStr "`nendstream`nendobj`n"
        }

        $xrefPos = $fs.Position
        $totObjs = 2 + $nPages * 3 + 1
        & $writeStr "xref`n0 $totObjs`n0000000000 65535 f `n"
        for ($oi = 1; $oi -lt $totObjs; $oi++) {
            $offStr = ([string]$offsets[$oi]).PadLeft(10, '0')
            & $writeStr "$offStr 00000 n `n"
        }
        & $writeStr "trailer`n<< /Size $totObjs /Root 1 0 R >>`nstartxref`n$xrefPos`n%%EOF`n"
    } finally {
        $fs.Dispose()
    }
}

function Find-HeadlessBrowser {
    $candidates = @(
        'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
        'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
        'C:\Program Files\Google\Chrome\Application\chrome.exe',
        'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe'
    )
    return ($candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1)
}

function Convert-HtmlToPdf {
    param(
        [Parameter(Mandatory = $true)][string]$HtmlPath,
        [Parameter(Mandatory = $true)][string]$OutPdfPath,
        [string]$TempRoot = $env:TEMP
    )
    $browser = Find-HeadlessBrowser
    if (-not $browser) {
        throw 'No se encontro Microsoft Edge ni Google Chrome instalado para convertir HTML a PDF.'
    }
    $outParent = Split-Path -Path $OutPdfPath -Parent
    if ($outParent -and -not (Test-Path -LiteralPath $outParent)) {
        New-Item -ItemType Directory -Force -Path $outParent | Out-Null
    }
    if (Test-Path -LiteralPath $OutPdfPath) { Remove-Item -LiteralPath $OutPdfPath -Force }

    $uri = [System.Uri]::new($HtmlPath).AbsoluteUri
    $profDir = Join-Path $TempRoot ('a3pdf_prof_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $profDir | Out-Null
    try {
        $argStr = @(
            '--headless=new',
            '--disable-gpu',
            '--no-first-run',
            '--no-default-browser-check',
            "--user-data-dir=`"$profDir`"",
            '--no-pdf-header-footer',
            '--allow-file-access-from-files',
            "--print-to-pdf=`"$OutPdfPath`"",
            "`"$uri`""
        ) -join ' '
        $proc = Start-Process -FilePath $browser -ArgumentList $argStr -Wait -PassThru -NoNewWindow
        if ($proc.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $OutPdfPath)) {
            throw "Error convirtiendo '$HtmlPath' a PDF (ExitCode=$($proc.ExitCode))"
        }
    } finally {
        if (Test-Path -LiteralPath $profDir) { Remove-Item -LiteralPath $profDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Get-PdfQuickStats {
    param([Parameter(Mandatory = $true)][string]$PdfPath)
    if (-not (Test-Path -LiteralPath $PdfPath)) {
        return [PSCustomObject]@{ Exists = $false; Path = $PdfPath }
    }
    $bytes = [System.IO.File]::ReadAllBytes($PdfPath)
    $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
    $head = $ascii.Substring(0, [Math]::Min(8, $ascii.Length))
    $hasEof = $ascii.TrimEnd().EndsWith('%%EOF')
    $pageCount = ([regex]::Matches($ascii, '/Type\s*/Page\b(?!s)')).Count
    $mediaBoxes = @([regex]::Matches($ascii, '/MediaBox\s*\[[^\]]+\]') | ForEach-Object { $_.Value } | Select-Object -Unique)
    return [PSCustomObject]@{
        Exists     = $true
        Path       = $PdfPath
        Name       = [System.IO.Path]::GetFileName($PdfPath)
        SizeBytes  = $bytes.Length
        SizeKB     = [math]::Round($bytes.Length / 1KB, 1)
        SizeMB     = [math]::Round($bytes.Length / 1MB, 2)
        ValidHead  = $head.StartsWith('%PDF-')
        ValidEOF   = $hasEof
        PageCount  = $pageCount
        MediaBoxes = ($mediaBoxes -join '; ')
    }
}
