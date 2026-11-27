#Requires -Version 5.1
<#
.SYNOPSIS
Paso 6 — Audita luminosidad y riesgo de empastado en cartulina mate 200 g, y permite aclarar copias de trabajo sin tocar originales.
#>
param(
    [Parameter(Mandatory = $true)][string]$InputDir,
    [switch]$Recurse,
    [string]$CsvOut = '',
    [string]$MarkdownOut = '',
    [switch]$ApplyLift,
    [string]$LiftOutputDir = '',
    [double]$Gamma = 1.18,
    [double]$ShadowLift = 16.0,
    [switch]$RiskOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common-A3MapLib.ps1')

if (-not ('A3DarknessAnalyzer' -as [type])) {
$cs = @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public class A3LumaResult {
    public double MeanLuma;
    public double NonWhiteMean;
    public double PctNearWhite;
    public double PctLt35;
    public double PctLt55;
    public double PctLt80;
    public int P10, P25, P50, P75;
    public string RiskLevel;
}

public static class A3DarknessAnalyzer {
    public static A3LumaResult Analyze(string path) {
        using (var src = Image.FromFile(path))
        using (var bmp = new Bitmap(src.Width, src.Height, PixelFormat.Format24bppRgb)) {
            bmp.SetResolution(src.HorizontalResolution, src.VerticalResolution);
            using (var g = Graphics.FromImage(bmp)) {
                g.DrawImage(src, new Rectangle(0, 0, src.Width, src.Height), new Rectangle(0, 0, src.Width, src.Height), GraphicsUnit.Pixel);
            }
            int w = bmp.Width, h = bmp.Height;
            int step = Math.Max(1, Math.Max(w, h) / 600);
            var bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
            long[] histNW = new long[256];
            long tot = 0, nw = 0, wht = 0, b35 = 0, b55 = 0, b80 = 0;
            double sumAll = 0, sumNW = 0;
            try {
                int stride = bd.Stride;
                byte[] row = new byte[stride];
                for (int y = 0; y < h; y += step) {
                    Marshal.Copy(IntPtr.Add(bd.Scan0, y * stride), row, 0, stride);
                    for (int x = 0; x < w; x += step) {
                        int idx = x * 3;
                        int b = row[idx], gr = row[idx + 1], r = row[idx + 2];
                        int l = (int)Math.Round(0.299 * r + 0.587 * gr + 0.114 * b);
                        if (l < 0) l = 0; if (l > 255) l = 255;
                        tot++; sumAll += l;
                        if (r >= 245 && gr >= 245 && b >= 245) {
                            wht++;
                        } else {
                            nw++; sumNW += l; histNW[l]++;
                            if (l < 35) b35++;
                            if (l < 55) b55++;
                            if (l < 80) b80++;
                        }
                    }
                }
            } finally {
                bmp.UnlockBits(bd);
            }
            var res = new A3LumaResult();
            res.MeanLuma = sumAll / Math.Max(1, tot);
            res.NonWhiteMean = nw > 0 ? sumNW / nw : 255.0;
            res.PctNearWhite = 100.0 * wht / Math.Max(1, tot);
            res.PctLt35 = nw > 0 ? 100.0 * b35 / nw : 0.0;
            res.PctLt55 = nw > 0 ? 100.0 * b55 / nw : 0.0;
            res.PctLt80 = nw > 0 ? 100.0 * b80 / nw : 0.0;
            Func<double, int> pct = (p) => {
                if (nw == 0) return 255;
                long target = (long)(nw * p);
                long acc = 0;
                for (int i = 0; i < 256; i++) { acc += histNW[i]; if (acc >= target) return i; }
                return 255;
            };
            res.P10 = pct(0.10); res.P25 = pct(0.25); res.P50 = pct(0.50); res.P75 = pct(0.75);
            if (res.NonWhiteMean < 70.0 || res.PctLt55 > 40.0) res.RiskLevel = "ALTO_RIESGO";
            else if (res.NonWhiteMean < 105.0 || res.PctLt55 > 20.0) res.RiskLevel = "REVISAR";
            else res.RiskLevel = "OPTIMO";
            return res;
        }
    }

    public static void ApplyShadowLift(string srcPath, string dstPath, double gamma, double shadowLift, long quality) {
        byte[] lut = new byte[256];
        double invG = 1.0 / Math.Max(0.2, gamma);
        for (int i = 0; i < 256; i++) {
            double norm = i / 255.0;
            // Preserva blancos (norm -> 1 => lift -> 0) y levanta suavemente zonas oscuras
            double lifted = 255.0 * Math.Pow(norm, invG) + shadowLift * Math.Pow(1.0 - norm, 2.0);
            int val = (int)Math.Round(lifted);
            if (val < 0) val = 0; if (val > 255) val = 255;
            lut[i] = (byte)val;
        }
        using (var src = Image.FromFile(srcPath))
        using (var bmp = new Bitmap(src.Width, src.Height, PixelFormat.Format24bppRgb)) {
            bmp.SetResolution(src.HorizontalResolution, src.VerticalResolution);
            using (var g = Graphics.FromImage(bmp)) {
                g.DrawImage(src, new Rectangle(0, 0, src.Width, src.Height), new Rectangle(0, 0, src.Width, src.Height), GraphicsUnit.Pixel);
            }
            var bd = bmp.LockBits(new Rectangle(0, 0, bmp.Width, bmp.Height), ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
            try {
                int bytes = Math.Abs(bd.Stride) * bmp.Height;
                byte[] buf = new byte[bytes];
                Marshal.Copy(bd.Scan0, buf, 0, bytes);
                for (int y = 0; y < bmp.Height; y++) {
                    int rowOff = y * bd.Stride;
                    for (int x = 0; x < bmp.Width; x++) {
                        int i = rowOff + x * 3;
                        byte b = buf[i], gr = buf[i + 1], r = buf[i + 2];
                        if (r >= 248 && gr >= 248 && b >= 248) continue; // Deja intacto el fondo blanco puro
                        buf[i] = lut[b];
                        buf[i + 1] = lut[gr];
                        buf[i + 2] = lut[r];
                    }
                }
                Marshal.Copy(buf, 0, bd.Scan0, bytes);
            } finally {
                bmp.UnlockBits(bd);
            }
            ImageCodecInfo jc = null;
            foreach (var c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") { jc = c; break; }
            using (var ep = new EncoderParameters(1)) {
                ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, quality);
                bmp.Save(dstPath, jc, ep);
            }
        }
    }
}
'@
Add-Type -TypeDefinition $cs -ReferencedAssemblies System.Drawing
}

if (-not (Test-Path -LiteralPath $InputDir)) { throw "No existe InputDir: $InputDir" }

if ($ApplyLift) {
    if (-not $LiftOutputDir) { throw "Cuando se usa -ApplyLift es obligatorio indicar -LiftOutputDir distinto a -InputDir." }
    $srcFull = [System.IO.Path]::GetFullPath($InputDir).TrimEnd('\')
    $dstFull = [System.IO.Path]::GetFullPath($LiftOutputDir).TrimEnd('\')
    if ($srcFull.Equals($dstFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "PROTECCION DE ORIGINALES: -LiftOutputDir no puede ser igual a -InputDir."
    }
    if (-not (Test-Path -LiteralPath $LiftOutputDir)) {
        New-Item -ItemType Directory -Force -Path $LiftOutputDir | Out-Null
    }
}

$files = @(Get-ChildItem -LiteralPath $InputDir -File -Recurse:$Recurse |
    Where-Object { $_.Extension -match '^\.(jpg|jpeg|png)$' -and $_.FullName -notmatch '_VERIFICACION_|_HOJAS_REEMPLAZADAS_BACKUP|_ANALISIS_CORTES' } |
    Sort-Object FullName)

if ($files.Count -eq 0) { throw "No se encontraron imagenes en $InputDir" }

$results = New-Object 'System.Collections.Generic.List[PSObject]'
foreach ($f in $files) {
    $st = [A3DarknessAnalyzer]::Analyze($f.FullName)
    $rel = $f.FullName.Substring([System.IO.Path]::GetFullPath($InputDir).TrimEnd('\').Length).TrimStart('\')
    $liftedNote = '-'

    if ($ApplyLift -and ((-not $RiskOnly) -or $st.RiskLevel -ne 'OPTIMO')) {
        $outSub = Join-Path $LiftOutputDir ([System.IO.Path]::ChangeExtension($rel, '.jpg'))
        $outParent = Split-Path -Path $outSub -Parent
        if (-not (Test-Path -LiteralPath $outParent)) { New-Item -ItemType Directory -Force -Path $outParent | Out-Null }
        [A3DarknessAnalyzer]::ApplyShadowLift($f.FullName, $outSub, $Gamma, $ShadowLift, 94L)
        $after = [A3DarknessAnalyzer]::Analyze($outSub)
        $liftedNote = ("{0} -> {1} ({2})" -f [math]::Round($st.NonWhiteMean, 1), [math]::Round($after.NonWhiteMean, 1), $after.RiskLevel)
    }

    $results.Add([PSCustomObject]@{
        Archivo       = $rel
        Riesgo200g    = $st.RiskLevel
        MediaUtil     = [math]::Round($st.NonWhiteMean, 1)
        P10           = $st.P10
        P25           = $st.P25
        P50           = $st.P50
        PctLt35       = [math]::Round($st.PctLt35, 1)
        PctLt55       = [math]::Round($st.PctLt55, 1)
        PctLt80       = [math]::Round($st.PctLt80, 1)
        PctBlanco     = [math]::Round($st.PctNearWhite, 1)
        AclaradoCopia = $liftedNote
    })
}

$sorted = @($results | Sort-Object MediaUtil)
$sorted | Format-Table -AutoSize

$alto = @($sorted | Where-Object { $_.Riesgo200g -eq 'ALTO_RIESGO' }).Count
$rev  = @($sorted | Where-Object { $_.Riesgo200g -eq 'REVISAR' }).Count
$opt  = @($sorted | Where-Object { $_.Riesgo200g -eq 'OPTIMO' }).Count
$avgLuma = [math]::Round((($sorted | Measure-Object MediaUtil -Average).Average), 1)
$avgLt55 = [math]::Round((($sorted | Measure-Object PctLt55 -Average).Average), 1)

Write-Host "RESUMEN OSCURIDAD (Cartulina mate 200g): Total=$($sorted.Count) | OPTIMO=$opt | REVISAR=$rev | ALTO_RIESGO=$alto | MediaUtilGlobal=$avgLuma | Media%<55=$avgLt55%"
Write-Host "Hojas/Mapas mas oscuros recomendados para prueba de imprenta:"
$sorted | Select-Object -First 3 | ForEach-Object {
    Write-Host ("  - {0} | {1} | Media={2} | %<55={3}%" -f $_.Archivo, $_.Riesgo200g, $_.MediaUtil, $_.PctLt55)
}

if ($CsvOut) {
    $cp = Split-Path -Path $CsvOut -Parent
    if ($cp -and -not (Test-Path -LiteralPath $cp)) { New-Item -ItemType Directory -Force -Path $cp | Out-Null }
    $sorted | Export-Csv -Path $CsvOut -NoTypeInformation -Encoding UTF8
}

if ($MarkdownOut) {
    $mp = Split-Path -Path $MarkdownOut -Parent
    if ($mp -and -not (Test-Path -LiteralPath $mp)) { New-Item -ItemType Directory -Force -Path $mp | Out-Null }
    $md = New-Object 'System.Collections.Generic.List[string]'
    $md.Add("# Auditoría de Oscuridad para Cartulina Mate 200 g")
    $md.Add("")
    $md.Add("- **Carpeta analizada:** ``$InputDir``")
    $md.Add("- **Total analizado:** $($sorted.Count) | **Óptimo:** $opt | **Revisar:** $rev | **Alto riesgo:** $alto")
    $md.Add("- **Media útil global:** ``$avgLuma / 255`` | **Media < 55:** ``$avgLt55 %``")
    $md.Add("")
    $md.Add("| Archivo | Riesgo 200g | Media útil | P25 | % < 35 | % < 55 | % < 80 | Aclarado |")
    $md.Add("|---|---|---:|---:|---:|---:|---:|---|")
    foreach ($r in $sorted) {
        $md.Add("| $($r.Archivo) | $($r.Riesgo200g) | $($r.MediaUtil) | $($r.P25) | $($r.PctLt35)% | $($r.PctLt55)% | $($r.PctLt80)% | $($r.AclaradoCopia) |")
    }
    [System.IO.File]::WriteAllLines($MarkdownOut, $md.ToArray(), [System.Text.Encoding]::UTF8)
}
