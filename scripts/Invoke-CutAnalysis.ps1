#Requires -Version 5.1
<#
.SYNOPSIS
Paso 1 — Genera láminas comparativas A/B/C (-Mode Preview) y cortes finales A3 a 200 DPI con ajustes finos (-Mode GenerateFinal).
#>
param(
    [Parameter(Mandatory = $true)][string]$ConfigPath,
    [string]$OutputDir = '',
    [ValidateSet('Preview', 'GenerateFinal')]
    [string]$Mode = 'Preview',
    [int]$JpegQuality = 94
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common-A3MapLib.ps1')

if (-not ('A3CutEngine' -as [type])) {
$cs = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;

public class A3CircleSpec {
    public double Cx, Cy, R;
}

public class A3SliceRect {
    public string Label;
    public string Orient; // "H" or "V"
    public double X0, Y0, X1, Y1;
    public int SheetNum;
    public int TotalSheets;
    public bool ExpandToA3;
    public bool HasCircle;
    public double CircleCx, CircleCy, CircleR;
    public string AdjNote = "Sin ajuste";
}

public static class A3CutEngine {
    public const double A3H_W_IN = 3307.0 / 200.0; // 16.535 casillas
    public const double A3H_H_IN = 2339.0 / 200.0; // 11.695 casillas
    public const double A3V_W_IN = 2339.0 / 200.0; // 11.695 casillas
    public const double A3V_H_IN = 3307.0 / 200.0; // 16.535 casillas

    static Color OptionColor(string opt) {
        if (opt == "A") return Color.FromArgb(29, 78, 216);
        if (opt == "B") return Color.FromArgb(21, 128, 61);
        return Color.FromArgb(194, 65, 12);
    }

    static bool HasContent(Bitmap bmp, int step, double x0, double y0, double x1, double y1, string marginKind) {
        int ix0 = Math.Max(0, (int)Math.Floor(x0));
        int iy0 = Math.Max(0, (int)Math.Floor(y0));
        int ix1 = Math.Min(bmp.Width - 1, (int)Math.Ceiling(x1));
        int iy1 = Math.Min(bmp.Height - 1, (int)Math.Ceiling(y1));
        if (ix1 <= ix0 || iy1 <= iy0) return false;
        long total = 0, active = 0;
        for (int y = iy0; y <= iy1; y += step) {
            for (int x = ix0; x <= ix1; x += step) {
                total++;
                Color p = bmp.GetPixel(x, y);
                bool empty = false;
                if (marginKind == "Blanco") empty = (p.R >= 242 && p.G >= 242 && p.B >= 242);
                else if (marginKind == "Negro") empty = (p.R <= 20 && p.G <= 20 && p.B <= 20);
                else empty = false;
                if (!empty) active++;
            }
        }
        return total > 0 && ((double)active / total) >= 0.035;
    }

    public static List<A3SliceRect> BuildGridSlices(
        Bitmap bmp, string marginKind, double bx0, double by0, double bx1, double by1,
        double pxPerSq, string orient, string mode, string align, bool dropEmpty)
    {
        var list = new List<A3SliceRect>();
        double wSq = (orient == "H") ? A3H_W_IN : A3V_W_IN;
        double hSq = (orient == "H") ? A3H_H_IN : A3V_H_IN;
        double tileW = wSq * pxPerSq;
        double tileH = hSq * pxPerSq;
        double bw = Math.Max(1.0, bx1 - bx0);
        double bh = Math.Max(1.0, by1 - by0);

        int cols = Math.Max(1, (int)Math.Ceiling(bw / tileW));
        int rows = Math.Max(1, (int)Math.Ceiling(bh / tileH));

        double startX = (align == "Center") ? (bx0 + (bw - cols * tileW) * 0.5) : bx0;
        double startY = (align == "Center") ? (by0 + (bh - rows * tileH) * 0.5) : by0;

        string prefix = (orient == "H") ? "H" : ((mode == "StaggeredCols") ? "C" : "V");
        if (mode == "StaggeredRows") prefix = "C";

        int idx = 1;
        if (mode == "StaggeredCols") {
            for (int c = 0; c < cols; c++) {
                double cx0 = startX + c * tileW;
                double cx1 = cx0 + tileW;
                // Centrar verticalmente solo donde hay contenido en esta columna
                double minCy = double.MaxValue, maxCy = double.MinValue;
                int s = Math.Max(2, (int)(pxPerSq / 10));
                for (int y = (int)Math.Max(0, by0); y < (int)Math.Min(bmp.Height, by1); y += s) {
                    for (int x = (int)Math.Max(0, cx0); x < (int)Math.Min(bmp.Width, cx1); x += s) {
                        Color p = bmp.GetPixel(x, y);
                        bool emp = (marginKind == "Blanco") ? (p.R >= 242 && p.G >= 242 && p.B >= 242) : (marginKind == "Negro" && p.R <= 20 && p.G <= 20 && p.B <= 20);
                        if (!emp) { if (y < minCy) minCy = y; if (y > maxCy) maxCy = y; }
                    }
                }
                if (minCy > maxCy) { minCy = by0; maxCy = by1; }
                int cRows = Math.Max(1, (int)Math.Ceiling((maxCy - minCy) / tileH));
                double sy = minCy + ((maxCy - minCy) - cRows * tileH) * 0.5;
                for (int r = 0; r < cRows; r++) {
                    double ry0 = sy + r * tileH, ry1 = ry0 + tileH;
                    if (!dropEmpty || marginKind == "Ilustrado/Mixto" || HasContent(bmp, Math.Max(3, (int)(pxPerSq / 8)), cx0, ry0, cx1, ry1, marginKind)) {
                        list.Add(new A3SliceRect { Label = prefix + idx, Orient = orient, X0 = cx0, Y0 = ry0, X1 = cx1, Y1 = ry1 });
                        idx++;
                    }
                }
            }
        } else if (mode == "StaggeredRows") {
            for (int r = 0; r < rows; r++) {
                double ry0 = startY + r * tileH;
                double ry1 = ry0 + tileH;
                double minRx = double.MaxValue, maxRx = double.MinValue;
                int s = Math.Max(2, (int)(pxPerSq / 10));
                for (int y = (int)Math.Max(0, ry0); y < (int)Math.Min(bmp.Height, ry1); y += s) {
                    for (int x = (int)Math.Max(0, bx0); x < (int)Math.Min(bmp.Width, bx1); x += s) {
                        Color p = bmp.GetPixel(x, y);
                        bool emp = (marginKind == "Blanco") ? (p.R >= 242 && p.G >= 242 && p.B >= 242) : (marginKind == "Negro" && p.R <= 20 && p.G <= 20 && p.B <= 20);
                        if (!emp) { if (x < minRx) minRx = x; if (x > maxRx) maxRx = x; }
                    }
                }
                if (minRx > maxRx) { minRx = bx0; maxRx = bx1; }
                int rCols = Math.Max(1, (int)Math.Ceiling((maxRx - minRx) / tileW));
                double sx = minRx + ((maxRx - minRx) - rCols * tileW) * 0.5;
                for (int c = 0; c < rCols; c++) {
                    double cx0 = sx + c * tileW, cx1 = cx0 + tileW;
                    if (!dropEmpty || marginKind == "Ilustrado/Mixto" || HasContent(bmp, Math.Max(3, (int)(pxPerSq / 8)), cx0, ry0, cx1, ry1, marginKind)) {
                        list.Add(new A3SliceRect { Label = prefix + idx, Orient = orient, X0 = cx0, Y0 = ry0, X1 = cx1, Y1 = ry1 });
                        idx++;
                    }
                }
            }
        } else {
            for (int r = 0; r < rows; r++) {
                for (int c = 0; c < cols; c++) {
                    double cx0 = startX + c * tileW, cy0 = startY + r * tileH;
                    double cx1 = cx0 + tileW, cy1 = cy0 + tileH;
                    if (!dropEmpty || marginKind == "Ilustrado/Mixto" || HasContent(bmp, Math.Max(3, (int)(pxPerSq / 8)), cx0, cy0, cx1, cy1, marginKind)) {
                        list.Add(new A3SliceRect { Label = prefix + idx, Orient = orient, X0 = cx0, Y0 = cy0, X1 = cx1, Y1 = cy1 });
                        idx++;
                    }
                }
            }
        }
        return list;
    }

    public static void RenderComparisonSheet(
        string srcPath, string outPath, int mapNum, string mapName, string scaleNote,
        List<A3SliceRect> optA, string descA,
        List<A3SliceRect> optB, string descB,
        List<A3SliceRect> optC, string descC)
    {
        const int W = 2339, H = 3307; // A3 Portrait comparativo
        using (var src = new Bitmap(srcPath))
        using (var bmp = new Bitmap(W, H, PixelFormat.Format24bppRgb)) {
            bmp.SetResolution(96f, 96f);
            using (var g = Graphics.FromImage(bmp)) {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                g.Clear(Color.FromArgb(241, 245, 249));

                using (var brTop = new SolidBrush(Color.FromArgb(15, 23, 42))) g.FillRectangle(brTop, 0, 0, W, 150);
                using (var fTitle = new Font("Segoe UI", 26f, FontStyle.Bold))
                using (var fSub = new Font("Segoe UI", 14f, FontStyle.Regular))
                using (var brW = new SolidBrush(Color.White))
                using (var brSub = new SolidBrush(Color.FromArgb(148, 163, 184))) {
                    g.DrawString(string.Format("#{0:D2} {1} — ANALISIS DE CORTES A3 (1:1 · 200 DPI)", mapNum, mapName), fTitle, brW, 38, 22);
                    g.DrawString(string.Format("Original: {0}x{1} px | Escala: {2} | Elige Opcion A, B o C (y ajustes finos en casillas si procede)", src.Width, src.Height, scaleNote), fSub, brSub, 38, 92);
                }

                var opts = new Tuple<string, string, List<A3SliceRect>>[] {
                    Tuple.Create("A", descA, optA),
                    Tuple.Create("B", descB, optB),
                    Tuple.Create("C", descC, optC)
                };

                int panelY = 175, panelH = 1020, gapY = 24;
                for (int i = 0; i < 3; i++) {
                    var op = opts[i];
                    int py = panelY + i * (panelH + gapY);
                    using (var cardBr = new SolidBrush(Color.White)) g.FillRectangle(cardBr, 36, py, W - 72, panelH);
                    using (var cardPen = new Pen(OptionColor(op.Item1), 3f)) g.DrawRectangle(cardPen, 36, py, W - 72, panelH);
                    using (var hdrBr = new SolidBrush(OptionColor(op.Item1))) g.FillRectangle(hdrBr, 36, py, W - 72, 62);
                    using (var fh = new Font("Segoe UI", 17f, FontStyle.Bold))
                    using (var brW = new SolidBrush(Color.White)) {
                        g.DrawString(string.Format("OPCION {0} ({1} hojas A3): {2}", op.Item1, op.Item3.Count, op.Item2), fh, brW, 56, py + 12);
                    }

                    double boxW = W - 120, boxH = panelH - 100;
                    double sc = Math.Min(boxW / src.Width, boxH / src.Height);
                    float dw = (float)(src.Width * sc), dh = (float)(src.Height * sc);
                    float dx = (float)(36 + (W - 72 - dw) * 0.5), dy = (float)(py + 76 + (panelH - 92 - dh) * 0.5);
                    g.DrawImage(src, new RectangleF(dx, dy, dw, dh));

                    using (var pOut = new Pen(Color.White, 3.5f))
                    using (var pCol = new Pen(OptionColor(op.Item1), 2.2f))
                    using (var fl = new Font("Segoe UI", 12f, FontStyle.Bold))
                    using (var brBg = new SolidBrush(Color.FromArgb(200, 15, 23, 42)))
                    using (var brGold = new SolidBrush(Color.FromArgb(253, 224, 71)))
                    using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) {
                        foreach (var sl in op.Item3) {
                            float rx = dx + (float)(sl.X0 * sc);
                            float ry = dy + (float)(sl.Y0 * sc);
                            float rw = (float)((sl.X1 - sl.X0) * sc);
                            float rh = (float)((sl.Y1 - sl.Y0) * sc);
                            g.DrawRectangle(pOut, rx, ry, rw, rh);
                            g.DrawRectangle(pCol, rx, ry, rw, rh);
                            var lbRect = new RectangleF(rx + rw * 0.5f - 42, ry + rh * 0.5f - 16, 84, 32);
                            g.FillRectangle(brBg, lbRect);
                            g.DrawString(string.Format("{0} ({1})", sl.Label, sl.Orient), fl, brGold, lbRect, sf);
                        }
                    }
                }
            }
            ImageCodecInfo jc = null;
            foreach (var c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") { jc = c; break; }
            using (var ep = new EncoderParameters(1)) {
                ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 90L);
                bmp.SetResolution(200f, 200f);
                bmp.Save(outPath, jc, ep);
            }
        }
    }

    public static double[] RenderA3Slice(string srcPath, string outPath, A3SliceRect sl, double pxPerSq, long quality) {
        int outW = (sl.Orient == "H") ? 3307 : 2339;
        int outH = (sl.Orient == "H") ? 2339 : 3307;
        double scaleToA3 = (pxPerSq > 0.0) ? (200.0 / pxPerSq) : Math.Min(outW / Math.Max(1.0, sl.X1 - sl.X0), outH / Math.Max(1.0, sl.Y1 - sl.Y0));

        double sx0 = sl.X0, sy0 = sl.Y0, sx1 = sl.X1, sy1 = sl.Y1;
        if (sl.ExpandToA3 && pxPerSq > 0.0) {
            sx1 = sx0 + (outW / scaleToA3);
            sy1 = sy0 + (outH / scaleToA3);
        }

        double interX0 = Math.Max(0.0, sx0);
        double interY0 = Math.Max(0.0, sy0);
        double interX1 = 0, interY1 = 0;

        using (var src = new Bitmap(srcPath)) {
            interX1 = Math.Min(src.Width, sx1);
            interY1 = Math.Min(src.Height, sy1);

            using (var bmp = new Bitmap(outW, outH, PixelFormat.Format24bppRgb)) {
                bmp.SetResolution(200f, 200f);
                int cw = 0, ch = 0;
                using (var g = Graphics.FromImage(bmp)) {
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.Clear(Color.White);

                    if (interX1 > interX0 && interY1 > interY0) {
                        double destW = (interX1 - interX0) * scaleToA3;
                        double destH = (interY1 - interY0) * scaleToA3;
                        double destX = (outW - (sx1 - sx0) * scaleToA3) * 0.5 + (interX0 - sx0) * scaleToA3;
                        double destY = (outH - (sy1 - sy0) * scaleToA3) * 0.5 + (interY0 - sy0) * scaleToA3;

                        if (sl.HasCircle) {
                            using (var gp = new GraphicsPath()) {
                                float cx = (float)(destX + (sl.CircleCx - interX0) * scaleToA3);
                                float cy = (float)(destY + (sl.CircleCy - interY0) * scaleToA3);
                                float cr = (float)(sl.CircleR * scaleToA3);
                                gp.AddEllipse(cx - cr, cy - cr, cr * 2f, cr * 2f);
                                g.SetClip(gp);
                            }
                        }

                        var srcR = new RectangleF((float)interX0, (float)interY0, (float)(interX1 - interX0), (float)(interY1 - interY0));
                        var dstR = new RectangleF((float)destX, (float)destY, (float)destW, (float)destH);
                        g.DrawImage(src, dstR, srcR, GraphicsUnit.Pixel);
                        cw = (int)Math.Round(destW);
                        ch = (int)Math.Round(destH);
                    }
                }
                double whitePct = Math.Round(100.0 * Math.Max(0.0, (double)(outW * outH - cw * ch)) / (outW * outH), 1);
                ImageCodecInfo jc = null;
                foreach (var c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") { jc = c; break; }
                using (var ep = new EncoderParameters(1)) {
                    ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, quality);
                    bmp.Save(outPath, jc, ep);
                }
                return new double[] { cw, ch, whitePct, interX0, interY0, interX1, interY1 };
            }
        }
    }
}
'@
Add-Type -TypeDefinition $cs -ReferencedAssemblies System.Drawing
}

if (-not (Test-Path -LiteralPath $ConfigPath)) { throw "No existe ConfigPath: $ConfigPath" }
$cfg = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
$srcDir = $cfg.sourceDir
if (-not $OutputDir) { $OutputDir = $cfg.outputDir }
if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null }

function Get-SlicesForOption($mapCfg, [string]$optKey) {
    $srcPath = Join-Path $srcDir $mapCfg.sourceFile
    $img = [System.Drawing.Bitmap]::new($srcPath)
    try {
        $w = $img.Width; $h = $img.Height
        $mType = Get-OptionalProp $mapCfg 'mapType' 'Standard'
        $sType = Get-OptionalProp $mapCfg 'scaleType' '1:1'
        $pxSq = [double](Get-OptionalProp $mapCfg 'pxPerSquare' 200.0)

        if ($sType -eq 'Hex' -or $mType -eq 'HexFitA3') {
            $fitOr = Get-OptionalProp $mapCfg 'fitOrient' 'V'
            $sl = New-Object A3SliceRect
            $sl.Label = "FitA3$fitOr"; $sl.Orient = $fitOr; $sl.X0 = 0; $sl.Y0 = 0; $sl.X1 = $w; $sl.Y1 = $h
            return ,@(,$sl)
        }

        if ($mType -eq 'MultiLevel' -and (Get-OptionalProp $mapCfg 'zones' $null)) {
            $list = New-Object 'System.Collections.Generic.List[A3SliceRect]'
            foreach ($z in $mapCfg.zones) {
                $sl = New-Object A3SliceRect
                $sl.Label = $z.label; $sl.Orient = $z.orient
                $zW = $z.x1 - $z.x0; $zH = $z.y1 - $z.y0
                $tW = if ($z.orient -eq 'H') { [A3CutEngine]::A3H_W_IN * $pxSq } else { [A3CutEngine]::A3V_W_IN * $pxSq }
                $tH = if ($z.orient -eq 'H') { [A3CutEngine]::A3H_H_IN * $pxSq } else { [A3CutEngine]::A3V_H_IN * $pxSq }
                $sl.X0 = $z.x0 + ($zW - $tW) * 0.5; $sl.Y0 = $z.y0 + ($zH - $tH) * 0.5
                $sl.X1 = $sl.X0 + $tW; $sl.Y1 = $sl.Y0 + $tH
                $cObj = Get-OptionalProp $z 'circle' $null
                if ($cObj) {
                    $sl.HasCircle = $true; $sl.CircleCx = $cObj.cx; $sl.CircleCy = $cObj.cy; $sl.CircleR = $cObj.r
                }
                $list.Add($sl)
            }
            return ,$list.ToArray()
        }

        $cb = Get-OptionalProp $mapCfg 'contentBox' $null
        $bx0 = if ($cb) { [double]$cb.x0 } else { 0.0 }
        $by0 = if ($cb) { [double]$cb.y0 } else { 0.0 }
        $bx1 = if ($cb) { [double]$cb.x1 } else { [double]$w }
        $by1 = if ($cb) { [double]$cb.y1 } else { [double]$h }
        $sInfo = Get-OptionalProp $mapCfg 'sourceInfo' $null
        $mKind = if ($sInfo) { Get-OptionalProp $sInfo 'marginKind' 'Ilustrado/Mixto' } else { 'Ilustrado/Mixto' }

        $strats = Get-OptionalProp $mapCfg 'strategies' $null
        $st = if ($strats) { Get-OptionalProp $strats $optKey $null } else { $null }
        $sMode = if ($st) { Get-OptionalProp $st 'mode' 'Grid' } else { 'Grid' }
        $sOr   = if ($st) { Get-OptionalProp $st 'orient' 'H' } else { 'H' }
        $sAl   = if ($st) { Get-OptionalProp $st 'align' 'Origin' } else { 'Origin' }
        $sDrop = if ($st) { [bool](Get-OptionalProp $st 'dropEmpty' $true) } else { $true }

        $res = [A3CutEngine]::BuildGridSlices($img, $mKind, $bx0, $by0, $bx1, $by1, $pxSq, $sOr, $sMode, $sAl, $sDrop)
        return ,$res.ToArray()
    } finally { $img.Dispose() }
}

if ($Mode -eq 'Preview') {
    $prevDir = Join-Path $OutputDir '_ANALISIS_CORTES'
    New-Item -ItemType Directory -Force -Path $prevDir | Out-Null
    $md = New-Object 'System.Collections.Generic.List[string]'
    $md.Add("# Análisis Comparativo de Cortes A3 (1:1 · 200 DPI)")
    $md.Add("")
    $md.Add("| # | Mapa | Op. A | Op. B | Op. C | Sugerida |")
    $md.Add("|---:|---|---:|---:|---:|:---:|")

    foreach ($m in $cfg.maps) {
        $srcPath = Join-Path $srcDir $m.sourceFile
        $opA = @(Get-SlicesForOption $m 'A')
        $opB = @(Get-SlicesForOption $m 'B')
        $opC = @(Get-SlicesForOption $m 'C')
        $st = Get-OptionalProp $m 'strategies' $null
        $dA = if ($st -and (Get-OptionalProp $st 'A' $null)) { $st.A.description } else { 'Estandar' }
        $dB = if ($st -and (Get-OptionalProp $st 'B' $null)) { $st.B.description } else { 'Alternativa' }
        $dC = if ($st -and (Get-OptionalProp $st 'C' $null)) { $st.C.description } else { 'Desfasada + centrada' }

        $outImg = Join-Path $prevDir ("{0:D2}_{1}_CORTES.jpg" -f [int]$m.mapNum, ($m.mapFolder -replace '^\d+_',''))
        $aList = New-Object 'System.Collections.Generic.List[A3SliceRect]'; foreach ($x in $opA) { $aList.Add($x) }
        $bList = New-Object 'System.Collections.Generic.List[A3SliceRect]'; foreach ($x in $opB) { $bList.Add($x) }
        $cList = New-Object 'System.Collections.Generic.List[A3SliceRect]'; foreach ($x in $opC) { $cList.Add($x) }

        [A3CutEngine]::RenderComparisonSheet($srcPath, $outImg, [int]$m.mapNum, $m.displayName, (Get-OptionalProp $m 'scaleNote' ''), $aList, $dA, $bList, $dB, $cList, $dC)
        $md.Add("| $($m.mapNum) | $($m.displayName) | $($opA.Count) | $($opB.Count) | $($opC.Count) | $($m.selectedOption) |")
    }
    [System.IO.File]::WriteAllLines((Join-Path $OutputDir 'INFORME_ANALISIS_CORTES.md'), $md.ToArray(), [System.Text.Encoding]::UTF8)
    Write-Host "Laminas comparativas A/B/C generadas en: $prevDir"
    return
}

# GenerateFinal Mode
$manifest = New-Object 'System.Collections.Generic.List[PSObject]'
$verDir = Join-Path $OutputDir '_VERIFICACION_AJUSTES'
New-Item -ItemType Directory -Force -Path $verDir | Out-Null

foreach ($m in $cfg.maps) {
    $opt = Get-OptionalProp $m 'selectedOption' 'C'
    $raw = @(Get-SlicesForOption $m $opt)
    $pxSq = [double](Get-OptionalProp $m 'pxPerSquare' 200.0)
    $sType = Get-OptionalProp $m 'scaleType' '1:1'
    $adj = Get-OptionalProp $m 'adjustments' $null

    $dropSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $expandSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $shiftMap = @{}
    $gxAll = 0.0; $gyAll = 0.0
    if ($adj) {
        $gxAll = [double](Get-OptionalProp $adj 'shiftAllGridX' 0.0)
        $gyAll = [double](Get-OptionalProp $adj 'shiftAllGridY' 0.0)
        foreach ($dl in (Get-OptionalProp $adj 'dropLabels' @())) { [void]$dropSet.Add($dl.ToString()) }
        foreach ($el in (Get-OptionalProp $adj 'expandLabels' @())) { [void]$expandSet.Add($el.ToString()) }
        foreach ($sh in (Get-OptionalProp $adj 'shiftSlices' @())) { $shiftMap[$sh.label] = $sh }
    }

    $kept = New-Object 'System.Collections.Generic.List[A3SliceRect]'
    foreach ($sl in $raw) {
        if ($dropSet.Contains($sl.Label)) { continue }
        $notes = New-Object 'System.Collections.Generic.List[string]'
        $dx = $gxAll * $pxSq; $dy = $gyAll * $pxSq
        if ($shiftMap.ContainsKey($sl.Label)) {
            $dx += ([double]$shiftMap[$sl.Label].dxGrid) * $pxSq
            $dy += ([double]$shiftMap[$sl.Label].dyGrid) * $pxSq
        }
        if ($dx -ne 0.0 -or $dy -ne 0.0) {
            $sl.X0 += $dx; $sl.X1 += $dx; $sl.Y0 += $dy; $sl.Y1 += $dy
            $notes.Add(("Desplazado dx={0:0.##}px dy={1:0.##}px" -f $dx, $dy))
        }
        if ($expandSet.Contains($sl.Label)) {
            $sl.ExpandToA3 = $true
            $notes.Add('Expandida a A3 completo')
        }
        if ($notes.Count -gt 0) { $sl.AdjNote = ($notes -join '; ') }
        $kept.Add($sl)
    }

    $mapOutDir = Join-Path $OutputDir $m.mapFolder
    New-Item -ItemType Directory -Force -Path $mapOutDir | Out-Null
    $srcPath = Join-Path $srcDir $m.sourceFile
    $tot = $kept.Count

    for ($i = 0; $i -lt $tot; $i++) {
        $sl = $kept[$i]
        $sl.SheetNum = $i + 1
        $sl.TotalSheets = $tot
        $fName = ("{0}_{1:D2}_de_{2:D2}_{3}_{4}.jpg" -f $m.mapFolder, $sl.SheetNum, $tot, $sl.Orient, ($sl.Label -replace '[^A-Za-z0-9_-]', '_'))
        $outPath = Join-Path $mapOutDir $fName
        $effPxSq = if ($sType -eq 'Hex') { 0.0 } else { $pxSq }
        $mStats = [A3CutEngine]::RenderA3Slice($srcPath, $outPath, $sl, $effPxSq, [long]$JpegQuality)

        $manifest.Add([PSCustomObject]@{
            MapNum           = [int]$m.mapNum
            Mapa             = $m.displayName
            SourceFile       = $m.sourceFile
            MapFolder        = $m.mapFolder
            Opcion           = $opt
            SheetNum         = $sl.SheetNum
            TotalMapSheets   = $tot
            Etiqueta         = $sl.Label
            Orientacion      = $sl.Orient
            WidthPx          = if ($sl.Orient -eq 'H') { $script:A3_LONG_PX } else { $script:A3_SHORT_PX }
            HeightPx         = if ($sl.Orient -eq 'H') { $script:A3_SHORT_PX } else { $script:A3_LONG_PX }
            ContentW         = [int]$mStats[0]
            ContentH         = [int]$mStats[1]
            WhitePct         = Format-InvDouble $mStats[2] 1
            SrcX0            = Format-InvDouble $mStats[3] 4
            SrcY0            = Format-InvDouble $mStats[4] 4
            SrcX1            = Format-InvDouble $mStats[5] 4
            SrcY1            = Format-InvDouble $mStats[6] 4
            CustomAdjustment = $sl.AdjNote
            FileName         = $fName
            FullPath         = $outPath
        })
    }
}

$manifestCsv = Join-Path $OutputDir 'MANIFEST_HOJAS_A3.csv'
$manifest | Export-Csv -Path $manifestCsv -NoTypeInformation -Encoding UTF8
Write-Host "Generadas $($manifest.Count) hojas A3 finales -> $manifestCsv"
