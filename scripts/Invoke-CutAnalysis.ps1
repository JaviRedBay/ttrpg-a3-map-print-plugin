#Requires -Version 5.1
<#
.SYNOPSIS
Paso 1 — Evalúa criterios de corte A3, deduplica resultados idénticos, genera láminas adaptativas (1 a 4 opciones) y corta las hojas A3 finales (200 DPI).
#>
param(
    [Parameter(Mandatory = $true)][string]$ConfigPath,
    [string]$OutputDir = '',
    [ValidateSet('Preview', 'GenerateFinal')]
    [string]$Mode = 'Preview',
    [int]$MaxOptions = 0,
    [int[]]$MapNums = @(),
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

public class A3OptionCandidate {
    public string Key;         // "A".."D"
    public string SourceKey;   // Clave original en strategies
    public string Description;
    public double AvgWhitePct;
    public string Signature;
    public List<A3SliceRect> Slices = new List<A3SliceRect>();
}

public static class A3CutEngine {
    public const double A3H_W_IN = 3307.0 / 200.0; // 16.535 casillas
    public const double A3H_H_IN = 2339.0 / 200.0; // 11.695 casillas
    public const double A3V_W_IN = 2339.0 / 200.0; // 11.695 casillas
    public const double A3V_H_IN = 3307.0 / 200.0; // 16.535 casillas

    static Color OptionColor(string key) {
        if (key == "A") return Color.FromArgb(29, 78, 216);   // Azul
        if (key == "B") return Color.FromArgb(21, 128, 61);   // Verde
        if (key == "C") return Color.FromArgb(194, 65, 12);   // Naranja
        return Color.FromArgb(126, 34, 206);                  // Morado para D
    }

    static bool IsEmptyPixel(Color p, string marginKind) {
        if (marginKind == "Blanco") return (p.R >= 242 && p.G >= 242 && p.B >= 242);
        if (marginKind == "Negro") return (p.R <= 20 && p.G <= 20 && p.B <= 20);
        return false;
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
                if (!IsEmptyPixel(bmp.GetPixel(x, y), marginKind)) active++;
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

        string prefix = (orient == "H") ? "H" : "V";
        if (mode == "StaggeredRows" || mode == "StaggeredCols") prefix = "C";

        int idx = 1;
        if (mode == "StaggeredCols") {
            for (int c = 0; c < cols; c++) {
                double cx0 = startX + c * tileW, cx1 = cx0 + tileW;
                double minCy = double.MaxValue, maxCy = double.MinValue;
                int s = Math.Max(2, (int)(pxPerSq / 10));
                for (int y = (int)Math.Max(0, by0); y < (int)Math.Min(bmp.Height, by1); y += s) {
                    for (int x = (int)Math.Max(0, cx0); x < (int)Math.Min(bmp.Width, cx1); x += s) {
                        if (!IsEmptyPixel(bmp.GetPixel(x, y), marginKind)) {
                            if (y < minCy) minCy = y;
                            if (y > maxCy) maxCy = y;
                        }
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
                double ry0 = startY + r * tileH, ry1 = ry0 + tileH;
                double minRx = double.MaxValue, maxRx = double.MinValue;
                int s = Math.Max(2, (int)(pxPerSq / 10));
                for (int y = (int)Math.Max(0, ry0); y < (int)Math.Min(bmp.Height, ry1); y += s) {
                    for (int x = (int)Math.Max(0, bx0); x < (int)Math.Min(bmp.Width, bx1); x += s) {
                        if (!IsEmptyPixel(bmp.GetPixel(x, y), marginKind)) {
                            if (x < minRx) minRx = x;
                            if (x > maxRx) maxRx = x;
                        }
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

    public static void RenderDynamicComparisonSheet(
        string srcPath, string outPath, int mapNum, string mapName, string scaleNote,
        List<A3OptionCandidate> options, int maxOptions)
    {
        int n = Math.Max(1, Math.Min(4, options.Count));
        using (var src = new Bitmap(srcPath)) {
            bool mapIsWide = (src.Width >= src.Height);
            bool useLandscape = (n == 1 && mapIsWide) || (n == 4 && mapIsWide);
            int W = useLandscape ? 3307 : 2339;
            int H = useLandscape ? 2339 : 3307;

            using (var bmp = new Bitmap(W, H, PixelFormat.Format24bppRgb)) {
                bmp.SetResolution(96f, 96f);
                using (var g = Graphics.FromImage(bmp)) {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                    g.Clear(Color.FromArgb(241, 245, 249));

                    using (var brTop = new SolidBrush(Color.FromArgb(15, 23, 42))) g.FillRectangle(brTop, 0, 0, W, 146);
                    using (var fTitle = new Font("Segoe UI", 24f, FontStyle.Bold))
                    using (var fSub = new Font("Segoe UI", 13.5f, FontStyle.Regular))
                    using (var brW = new SolidBrush(Color.White))
                    using (var brSub = new SolidBrush(Color.FromArgb(148, 163, 184))) {
                        g.DrawString(string.Format("#{0:D2} {1} — ANALISIS DE CORTES A3 (1:1 · 200 DPI)", mapNum, mapName), fTitle, brW, 36, 20);
                        string optTxt = (n == 1)
                            ? "1 unica opcion optima (todos los criterios convergen)"
                            : string.Format("{0} opciones optimas unicas (max. {1})", n, maxOptions);
                        g.DrawString(string.Format("Original: {0}x{1} px | Escala: {2} | {3} | Elige, ajusta casillas o pide nueva sugerencia",
                            src.Width, src.Height, scaleNote, optTxt), fSub, brSub, 36, 86);
                    }

                    int marginX = 36, topY = 170, botPad = 34, gap = 24;
                    int availW = W - marginX * 2;
                    int availH = H - topY - botPad;
                    int cols = (n == 4) ? 2 : 1;
                    int rows = (n == 4) ? 2 : n;
                    int cellW = (availW - gap * (cols - 1)) / cols;
                    int cellH = (availH - gap * (rows - 1)) / rows;

                    for (int i = 0; i < n; i++) {
                        var op = options[i];
                        int r = (n == 4) ? (i / 2) : i;
                        int c = (n == 4) ? (i % 2) : 0;
                        int px = marginX + c * (cellW + gap);
                        int py = topY + r * (cellH + gap);

                        using (var cardBr = new SolidBrush(Color.White)) g.FillRectangle(cardBr, px, py, cellW, cellH);
                        using (var cardPen = new Pen(OptionColor(op.Key), 3f)) g.DrawRectangle(cardPen, px, py, cellW, cellH);
                        using (var hdrBr = new SolidBrush(OptionColor(op.Key))) g.FillRectangle(hdrBr, px, py, cellW, 56);
                        using (var fh = new Font("Segoe UI", (cols == 2) ? 14.5f : 16.5f, FontStyle.Bold))
                        using (var brW = new SolidBrush(Color.White)) {
                            string hdrStr = string.Format("OPCION {0} ({1} hoja{2} A3 · ~{3:0.0}% blanco): {4}",
                                op.Key, op.Slices.Count, (op.Slices.Count == 1 ? "" : "s"), op.AvgWhitePct, op.Description);
                            g.DrawString(hdrStr, fh, brW, new RectangleF(px + 14, py + 8, cellW - 28, 42));
                        }

                        double uMinX = 0.0, uMinY = 0.0, uMaxX = src.Width, uMaxY = src.Height;
                        foreach (var sl in op.Slices) {
                            if (sl.X0 < uMinX) uMinX = sl.X0;
                            if (sl.Y0 < uMinY) uMinY = sl.Y0;
                            if (sl.X1 > uMaxX) uMaxX = sl.X1;
                            if (sl.Y1 > uMaxY) uMaxY = sl.Y1;
                        }
                        double uW = uMaxX - uMinX, uH = uMaxY - uMinY;
                        double boxW = cellW - 44, boxH = cellH - 80;
                        double sc = Math.Min(boxW / uW, boxH / uH);
                        float ox = px + (float)((cellW - uW * sc) * 0.5) - (float)(uMinX * sc);
                        float oy = py + 66 + (float)((cellH - 76 - uH * sc) * 0.5) - (float)(uMinY * sc);
                        float dw = (float)(src.Width * sc), dh = (float)(src.Height * sc);

                        var prevClip = g.Clip;
                        g.SetClip(new RectangleF(px + 3, py + 58, cellW - 6, cellH - 61));
                        g.DrawImage(src, new RectangleF(ox, oy, dw, dh));

                        using (var pOut = new Pen(Color.White, 3.2f))
                        using (var pCol = new Pen(OptionColor(op.Key), 2.0f))
                        using (var fl = new Font("Segoe UI", (cols == 2) ? 10.5f : 12.0f, FontStyle.Bold))
                        using (var brBg = new SolidBrush(Color.FromArgb(205, 15, 23, 42)))
                        using (var brGold = new SolidBrush(Color.FromArgb(253, 224, 71)))
                        using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) {
                            foreach (var sl in op.Slices) {
                                float rx = ox + (float)(sl.X0 * sc);
                                float ry = oy + (float)(sl.Y0 * sc);
                                float rw = (float)((sl.X1 - sl.X0) * sc);
                                float rh = (float)((sl.Y1 - sl.Y0) * sc);
                                g.DrawRectangle(pOut, rx, ry, rw, rh);
                                g.DrawRectangle(pCol, rx, ry, rw, rh);
                                string txt = string.Format("{0} ({1})", sl.Label, sl.Orient);
                                var sz = g.MeasureString(txt, fl);
                                float lw = Math.Min(Math.Max(40f, rw * 0.9f), sz.Width + 12f);
                                float lh = Math.Min(Math.Max(20f, rh * 0.8f), sz.Height + 6f);
                                var lbRect = new RectangleF(rx + rw * 0.5f - lw * 0.5f, ry + rh * 0.5f - lh * 0.5f, lw, lh);
                                g.FillRectangle(brBg, lbRect);
                                g.DrawString(txt, fl, brGold, lbRect, sf);
                            }
                        }
                        g.Clip = prevClip;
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

        double interX0 = Math.Max(0.0, sx0), interY0 = Math.Max(0.0, sy0);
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

if ($MaxOptions -le 0) {
    $MaxOptions = [int](Get-OptionalProp $cfg 'maxOptions' 4)
}
$MaxOptions = [math]::Max(1, [math]::Min(4, $MaxOptions))

$filterSet = New-Object 'System.Collections.Generic.HashSet[int]'
foreach ($mn in $MapNums) { [void]$filterSet.Add([int]$mn) }

function Get-SlicesForStrategy($mapCfg, $stObj, [System.Drawing.Bitmap]$img) {
    $w = $img.Width; $h = $img.Height
    $mType = Get-OptionalProp $mapCfg 'mapType' 'Standard'
    $sType = Get-OptionalProp $mapCfg 'scaleType' '1:1'
    $pxSq = [double](Get-OptionalProp $mapCfg 'pxPerSquare' 200.0)

    if ($sType -eq 'Hex' -or $mType -eq 'HexFitA3') {
        $fitOr = if ($stObj -and (Get-OptionalProp $stObj 'orient' '')) { $stObj.orient } else { Get-OptionalProp $mapCfg 'fitOrient' 'V' }
        $sl = New-Object A3SliceRect
        $sl.Label = "FitA3$fitOr"; $sl.Orient = $fitOr; $sl.X0 = 0; $sl.Y0 = 0; $sl.X1 = $w; $sl.Y1 = $h
        return @($sl)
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
        return $list.ToArray()
    }

    $cb = Get-OptionalProp $mapCfg 'contentBox' $null
    $bx0 = if ($cb) { [double]$cb.x0 } else { 0.0 }
    $by0 = if ($cb) { [double]$cb.y0 } else { 0.0 }
    $bx1 = if ($cb) { [double]$cb.x1 } else { [double]$w }
    $by1 = if ($cb) { [double]$cb.y1 } else { [double]$h }
    $sInfo = Get-OptionalProp $mapCfg 'sourceInfo' $null
    $mKind = if ($sInfo) { Get-OptionalProp $sInfo 'marginKind' 'Ilustrado/Mixto' } else { 'Ilustrado/Mixto' }

    $sMode = if ($stObj) { Get-OptionalProp $stObj 'mode' 'Grid' } else { 'Grid' }
    $sOr   = if ($stObj) { Get-OptionalProp $stObj 'orient' 'H' } else { 'H' }
    $sAl   = if ($stObj) { Get-OptionalProp $stObj 'align' 'Center' } else { 'Center' }
    $sDrop = if ($stObj) { [bool](Get-OptionalProp $stObj 'dropEmpty' $true) } else { $true }

    $res = [A3CutEngine]::BuildGridSlices($img, $mKind, $bx0, $by0, $bx1, $by1, $pxSq, $sOr, $sMode, $sAl, $sDrop)
    return $res.ToArray()
}

function Get-CandidateMetrics($slices, [int]$imgW, [int]$imgH, [double]$pxSq, [string]$sType) {
    $norm = @($slices | Sort-Object Orient, { [int][math]::Round($_.Y0 / 4.0) }, { [int][math]::Round($_.X0 / 4.0) }, { [int][math]::Round($_.X1 / 4.0) }, { [int][math]::Round($_.Y1 / 4.0) })
    $sigParts = New-Object 'System.Collections.Generic.List[string]'
    $sumWhite = 0.0
    foreach ($sl in $norm) {
        $sigParts.Add(("{0}:{1},{2},{3},{4}" -f $sl.Orient, [int][math]::Round($sl.X0 / 4.0), [int][math]::Round($sl.Y0 / 4.0), [int][math]::Round($sl.X1 / 4.0), [int][math]::Round($sl.Y1 / 4.0)))
        $outW = if ($sl.Orient -eq 'H') { 3307.0 } else { 2339.0 }
        $outH = if ($sl.Orient -eq 'H') { 2339.0 } else { 3307.0 }
        $sc = if ($sType -ne 'Hex' -and $pxSq -gt 0.0) { 200.0 / $pxSq } else { [math]::Min($outW / [math]::Max(1.0, $sl.X1 - $sl.X0), $outH / [math]::Max(1.0, $sl.Y1 - $sl.Y0)) }
        $ix0 = [math]::Max(0.0, $sl.X0); $iy0 = [math]::Max(0.0, $sl.Y0)
        $ix1 = [math]::Min([double]$imgW, $sl.X1); $iy1 = [math]::Min([double]$imgH, $sl.Y1)
        $dw = [math]::Max(0.0, ($ix1 - $ix0) * $sc); $dh = [math]::Max(0.0, ($iy1 - $iy0) * $sc)
        $cov = [math]::Min($outW * $outH, $dw * $dh)
        $sumWhite += (100.0 * [math]::Max(0.0, ($outW * $outH - $cov)) / ($outW * $outH))
    }
    $avgW = if ($norm.Count -gt 0) { [math]::Round($sumWhite / $norm.Count, 1) } else { 100.0 }
    return [PSCustomObject]@{ Signature = ($sigParts -join '|'); AvgWhitePct = $avgW }
}

function Build-UniqueCandidates($mapCfg, [string]$srcPath, [int]$maxOpts) {
    $img = [System.Drawing.Bitmap]::new($srcPath)
    try {
        $pxSq = [double](Get-OptionalProp $mapCfg 'pxPerSquare' 200.0)
        $sType = Get-OptionalProp $mapCfg 'scaleType' '1:1'
        $strats = Get-OptionalProp $mapCfg 'strategies' $null
        $stratProps = if ($strats) { @($strats.PSObject.Properties) } else { @() }
        $keys = if ($stratProps.Count -gt 0) { @($stratProps | ForEach-Object { $_.Name }) } else { @('A') }

        $bySig = @{}
        $sigOrder = New-Object 'System.Collections.Generic.List[string]'
        foreach ($k in $keys) {
            $stObj = if ($strats) { Get-OptionalProp $strats $k $null } else { $null }
            $desc = if ($stObj -and (Get-OptionalProp $stObj 'description' '')) { $stObj.description } else { "Criterio $k" }
            $slices = @(Get-SlicesForStrategy $mapCfg $stObj $img)
            $met = Get-CandidateMetrics $slices $img.Width $img.Height $pxSq $sType

            if (-not $bySig.ContainsKey($met.Signature)) {
                $cand = New-Object A3OptionCandidate
                $cand.SourceKey = $k; $cand.Description = $desc
                $cand.AvgWhitePct = $met.AvgWhitePct; $cand.Signature = $met.Signature
                foreach ($sl in $slices) { $cand.Slices.Add($sl) }
                $bySig[$met.Signature] = [PSCustomObject]@{ Cand = $cand; MergedNames = (New-Object 'System.Collections.Generic.List[string]') }
                [void]$sigOrder.Add($met.Signature)
            }
            $bySig[$met.Signature].MergedNames.Add($desc)
        }

        $ranked = @($sigOrder | ForEach-Object { $bySig[$_] } | Sort-Object { $_.Cand.Slices.Count }, { $_.Cand.AvgWhitePct })
        $takeN = [math]::Min($maxOpts, $ranked.Count)
        $letters = @('A', 'B', 'C', 'D')
        $outList = New-Object 'System.Collections.Generic.List[A3OptionCandidate]'
        for ($i = 0; $i -lt $takeN; $i++) {
            $entry = $ranked[$i]
            $c = $entry.Cand
            $c.Key = $letters[$i]
            if ($ranked.Count -eq 1 -and $keys.Count -gt 1) {
                $c.Description = "Unica opcion optima (todos los criterios convergen: $($c.Description))"
            } elseif ($entry.MergedNames.Count -gt 1) {
                $c.Description = "$($c.Description) [= $($entry.MergedNames.Count) criterios]"
            }
            $outList.Add($c)
        }
        return ,$outList
    } finally { $img.Dispose() }
}

$prevDir = Join-Path $OutputDir '_ANALISIS_CORTES'
$previewJsonPath = Join-Path $prevDir 'preview-options.json'

if ($Mode -eq 'Preview') {
    New-Item -ItemType Directory -Force -Path $prevDir | Out-Null
    $existingMap = @{}
    if ($filterSet.Count -gt 0 -and (Test-Path -LiteralPath $previewJsonPath)) {
        $prevExisting = Get-Content -LiteralPath $previewJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $prevExisting.PSObject.Properties) { $existingMap[$p.Name] = $p.Value }
    }

    $previewRecord = [ordered]@{}
    $md = New-Object 'System.Collections.Generic.List[string]'
    $md.Add("# Análisis Comparativo Dinámico de Cortes A3 (1–$MaxOptions Opciones)")
    $md.Add("")
    $md.Add("| # | Mapa | Opciones únicas | Resumen de opciones deduplicadas | Recomendada |")
    $md.Add("|---:|---|:---:|---|:---:|")

    foreach ($m in $cfg.maps) {
        $mnStr = [string]([int]$m.mapNum)
        $shouldRender = ($filterSet.Count -eq 0) -or $filterSet.Contains([int]$m.mapNum)
        $srcPath = Join-Path $srcDir $m.sourceFile

        if ($shouldRender) {
            $cands = Build-UniqueCandidates $m $srcPath $MaxOptions
            $outImg = Join-Path $prevDir ("{0:D2}_{1}_CORTES.jpg" -f [int]$m.mapNum, ($m.mapFolder -replace '^\d+_',''))
            [A3CutEngine]::RenderDynamicComparisonSheet($srcPath, $outImg, [int]$m.mapNum, $m.displayName, (Get-OptionalProp $m 'scaleNote' ''), $cands, $MaxOptions)

            $optList = New-Object 'System.Collections.Generic.List[object]'
            $sumTokens = New-Object 'System.Collections.Generic.List[string]'
            foreach ($c in $cands) {
                $optList.Add([ordered]@{
                    key         = $c.Key
                    sourceKey   = $c.SourceKey
                    sheets      = $c.Slices.Count
                    avgWhitePct = $c.AvgWhitePct
                    description = $c.Description
                })
                $sumTokens.Add("**$($c.Key)** ($($c.Slices.Count)h, ~$($c.AvgWhitePct)% blanco)")
            }
            $previewRecord[$mnStr] = $optList
            $recKey = $cands[0].Key
            $md.Add("| $($m.mapNum) | $($m.displayName) | $($cands.Count) | $($sumTokens -join ' · ') | **$recKey** |")
        } elseif ($existingMap.ContainsKey($mnStr)) {
            $optList = @($existingMap[$mnStr])
            $previewRecord[$mnStr] = $optList
            $sumTokens = @($optList | ForEach-Object { "**$($_.key)** ($($_.sheets)h, ~$($_.avgWhitePct)% blanco)" })
            $md.Add("| $($m.mapNum) | $($m.displayName) | $($optList.Count) | $($sumTokens -join ' · ') | $($m.selectedOption) |")
        }
    }

    $md.Add("")
    $md.Add("## Opciones de respuesta tras revisar las láminas")
    $md.Add("1. **Elegir opción:** indica la letra (`A`, `B`, `C`, `D`) para cada mapa.")
    $md.Add("2. **Ajuste fino sobre una opción:** indica desplazamientos (`±N` casillas a todo el mapa, fila o columna), expandir una hoja a A3 completo o descartar una hoja muerta.")
    $md.Add("3. **Solicitar una nueva sugerencia de corte:** pide un enfoque alternativo para un mapa concreto (se añadirá a `strategies` y se regenerará su lámina con `-MapNums <n>`).")

    ($previewRecord | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $previewJsonPath -Encoding UTF8
    [System.IO.File]::WriteAllLines((Join-Path $OutputDir 'INFORME_ANALISIS_CORTES.md'), $md.ToArray(), [System.Text.Encoding]::UTF8)
    Write-Host "Laminas comparativas dinamicas (1-$MaxOptions opciones) generadas en: $prevDir"
    return
}

# GenerateFinal Mode
$previewLookup = @{}
if (Test-Path -LiteralPath $previewJsonPath) {
    $pj = Get-Content -LiteralPath $previewJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $pj.PSObject.Properties) { $previewLookup[$p.Name] = @($p.Value) }
}

$manifest = New-Object 'System.Collections.Generic.List[PSObject]'
$verDir = Join-Path $OutputDir '_VERIFICACION_AJUSTES'
New-Item -ItemType Directory -Force -Path $verDir | Out-Null

foreach ($m in $cfg.maps) {
    if ($filterSet.Count -gt 0 -and -not $filterSet.Contains([int]$m.mapNum)) { continue }
    $opt = Get-OptionalProp $m 'selectedOption' 'A'
    $sourceKey = $opt
    $mnStr = [string]([int]$m.mapNum)
    if ($previewLookup.ContainsKey($mnStr)) {
        $matchPrev = @($previewLookup[$mnStr] | Where-Object { $_.key -eq $opt } | Select-Object -First 1)
        if ($matchPrev.Count -gt 0 -and $matchPrev[0].sourceKey) { $sourceKey = $matchPrev[0].sourceKey }
    }

    $srcPath = Join-Path $srcDir $m.sourceFile
    $img = [System.Drawing.Bitmap]::new($srcPath)
    try {
        $strats = Get-OptionalProp $m 'strategies' $null
        $stObj = if ($strats) { Get-OptionalProp $strats $sourceKey $null } else { $null }
        $raw = @(Get-SlicesForStrategy $m $stObj $img)
    } finally { $img.Dispose() }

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
