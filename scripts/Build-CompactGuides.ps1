#Requires -Version 5.1
<#
.SYNOPSIS
Pasos 4 y 5 — Genera Índice Visual Rápido A3 y Guía Visual de Montaje con Miniaturas desde SECUENCIA_PDF (sin alterar el PDF dúplex).
#>
param(
    [Parameter(Mandatory = $true)][string]$SourceDir,
    [Parameter(Mandatory = $true)][string]$WorkDir,
    [string]$OutDir = '',
    [string]$SequenceCsv = '',
    [string]$ManifestCsv = '',
    [string]$MultiMapPiecesCsv = '',
    [string]$ProjectConfigPath = '',
    [string]$ProjectTitle = 'MAPAS TTRPG A3',
    [ValidateSet('Auto', 'SingleFolio', 'Split')]
    [string]$LayoutMode = 'Auto',
    [string]$IndexPdfName = 'GUIA_VISUAL_RAPIDA_A3_HORIZONTAL.pdf',
    [string]$MontagePdfName = 'GUIA_MONTAJE_A3_HORIZONTAL.pdf',
    [string]$SingleFolioPdfName = 'GUIA_COMPACTA_1_FOLIO_A3.pdf',
    [switch]$KeepTemp
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common-A3MapLib.ps1')

if (-not $OutDir) { $OutDir = $WorkDir }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Force -Path $OutDir | Out-Null }

if (-not $SequenceCsv) {
    $c = @(Get-ChildItem -LiteralPath $WorkDir -Filter 'SECUENCIA_PDF*.csv' -File | Select-Object -First 1)
    if ($c.Count -gt 0) { $SequenceCsv = $c[0].FullName }
}
if (-not $SequenceCsv -or -not (Test-Path -LiteralPath $SequenceCsv)) { throw "No se encontro SECUENCIA_PDF*.csv en $WorkDir" }

if (-not $ManifestCsv) {
    foreach ($cand in @('MANIFEST_HOJAS_A3.csv', 'MANIFEST_HOJAS_A3_FINAL.csv')) {
        $p = Join-Path $WorkDir $cand
        if (Test-Path -LiteralPath $p) { $ManifestCsv = $p; break }
    }
}
if (-not $ManifestCsv -or -not (Test-Path -LiteralPath $ManifestCsv)) { throw "No se encontro MANIFEST CSV en $WorkDir" }

if (-not $MultiMapPiecesCsv) {
    $mmp = Join-Path $WorkDir 'MULTIMAP_PIECES.csv'
    if (Test-Path -LiteralPath $mmp) { $MultiMapPiecesCsv = $mmp }
}

$seqRows = @(Import-Csv -LiteralPath $SequenceCsv | Sort-Object { [int]$_.PageNum })
$manRows = @(Import-Csv -LiteralPath $ManifestCsv)
$mmPieceRows = if ($MultiMapPiecesCsv -and (Test-Path -LiteralPath $MultiMapPiecesCsv)) { @(Import-Csv -LiteralPath $MultiMapPiecesCsv) } else { @() }

$extrasByMap = @{}
if ($ProjectConfigPath -and (Test-Path -LiteralPath $ProjectConfigPath)) {
    $pcfg = Get-Content -LiteralPath $ProjectConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($mc in (Get-OptionalProp $pcfg 'maps' @())) {
        $extrasByMap[[int]$mc.mapNum] = $mc
    }
}

$pageByFile = @{}
$foliosMap  = @{}
foreach ($q in $seqRows) {
    $fNum = [int]$q.FolioNum
    $rec = [PSCustomObject]@{
        PageNum  = [int]$q.PageNum
        FolioNum = $fNum
        Side     = $q.Side
        Orient   = $q.Orient
        MapNum   = [int]$q.MapNum
        Mapa     = $q.Mapa
        Opcion   = $q.Opcion
        Etiqueta = $q.Etiqueta
        FileName = $q.FileName
        SourceFile = $q.SourceFile
    }
    $pageByFile[$q.FileName] = $rec
    if (-not $foliosMap.ContainsKey($fNum)) {
        $foliosMap[$fNum] = [PSCustomObject]@{ Folio = $fNum; Orient = $q.Orient; A = $null; B = $null }
    }
    if ($q.Side -eq 'A') { $foliosMap[$fNum].A = $rec } else { $foliosMap[$fNum].B = $rec }
}

# Agrupar piezas por mapa real (excluyendo hojas virtuales MM de MapNum 24/99 y sumando MULTIMAP_PIECES.csv)
$manByMap = @{}
$mmManifestRows = @()
foreach ($r in $manRows) {
    if ($r.Opcion -eq 'MM') { $mmManifestRows += $r; continue }
    $mn = [int]$r.MapNum
    if (-not $manByMap.ContainsKey($mn)) { $manByMap[$mn] = New-Object 'System.Collections.Generic.List[PSObject]' }
    $manByMap[$mn].Add($r)
}

$mmByMap = @{}
foreach ($mp in $mmPieceRows) {
    $mn = [int]$mp.MapNum
    if (-not $mmByMap.ContainsKey($mn)) { $mmByMap[$mn] = New-Object 'System.Collections.Generic.List[PSObject]' }
    $mmByMap[$mn].Add($mp)
}

if (-not ('A3GuideThumbs' -as [type])) {
$thumbCs = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;

namespace A3GuideThumbs {
    public class PieceSpec {
        public string Label;
        public int FolioNum;
        public string Side;
        public int PageNum;
        public bool IsMM;
        public string MMTag;
        public double X0, Y0, X1, Y1;
    }

    public static class Renderer {
        static void SaveJpg(Bitmap bmp, string path, long q) {
            bmp.SetResolution(96f, 96f);
            ImageCodecInfo jc = null;
            foreach (var c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") { jc = c; break; }
            using (var ep = new EncoderParameters(1)) {
                ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, q);
                bmp.Save(path, jc, ep);
            }
        }

        static void FillRoundRect(Graphics g, Brush br, RectangleF r, float rad) {
            float rSafe = Math.Min(rad, Math.Min(r.Width, r.Height) * 0.45f);
            if (rSafe < 1f) { g.FillRectangle(br, r); return; }
            using (var gp = new GraphicsPath()) {
                float d = rSafe * 2f;
                gp.AddArc(r.X, r.Y, d, d, 180, 90);
                gp.AddArc(r.Right - d, r.Y, d, d, 270, 90);
                gp.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
                gp.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
                gp.CloseFigure();
                g.FillPath(br, gp);
            }
        }

        static void DrawRoundRect(Graphics g, Pen pen, RectangleF r, float rad) {
            float rSafe = Math.Min(rad, Math.Min(r.Width, r.Height) * 0.45f);
            if (rSafe < 1f) { g.DrawRectangle(pen, r.X, r.Y, r.Width, r.Height); return; }
            using (var gp = new GraphicsPath()) {
                float d = rSafe * 2f;
                gp.AddArc(r.X, r.Y, d, d, 180, 90);
                gp.AddArc(r.Right - d, r.Y, d, d, 270, 90);
                gp.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
                gp.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
                gp.CloseFigure();
                g.DrawPath(pen, gp);
            }
        }

        public static double[] RenderMapThumbnail(string srcPath, string outPath, List<PieceSpec> pieces, List<double[]> circles, int maxDim) {
            using (var src = new Bitmap(srcPath)) {
                double minX = double.MaxValue, minY = double.MaxValue;
                double maxX = double.MinValue, maxY = double.MinValue;
                foreach (var p in pieces) {
                    if (p.X1 <= p.X0 || p.Y1 <= p.Y0) continue;
                    minX = Math.Min(minX, p.X0); minY = Math.Min(minY, p.Y0);
                    maxX = Math.Max(maxX, p.X1); maxY = Math.Max(maxY, p.Y1);
                }
                if (circles != null) {
                    foreach (var c in circles) {
                        minX = Math.Min(minX, c[0] - c[2]); minY = Math.Min(minY, c[1] - c[2]);
                        maxX = Math.Max(maxX, c[0] + c[2]); maxY = Math.Max(maxY, c[1] + c[2]);
                    }
                }
                if (maxX <= minX || maxY <= minY) { minX = 0; minY = 0; maxX = src.Width; maxY = src.Height; }
                double pad = Math.Max(maxX - minX, maxY - minY) * 0.014;
                minX = Math.Max(0.0, minX - pad); minY = Math.Max(0.0, minY - pad);
                maxX = Math.Min(src.Width, maxX + pad); maxY = Math.Min(src.Height, maxY + pad);

                double cw = maxX - minX, ch = maxY - minY;
                double scale = Math.Min((double)maxDim / cw, (double)maxDim / ch);
                int outW = Math.Max(200, (int)Math.Round(cw * scale));
                int outH = Math.Max(200, (int)Math.Round(ch * scale));

                using (var bmp = new Bitmap(outW, outH, PixelFormat.Format24bppRgb)) {
                    bmp.SetResolution(96f, 96f);
                    using (var g = Graphics.FromImage(bmp)) {
                        g.SmoothingMode = SmoothingMode.AntiAlias;
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                        g.Clear(Color.White);
                        g.DrawImage(src, new RectangleF(0f, 0f, outW, outH), new RectangleF((float)minX, (float)minY, (float)cw, (float)ch), GraphicsUnit.Pixel);

                        float sx = (float)(outW / cw), sy = (float)(outH / ch);
                        if (circles != null && circles.Count > 0) {
                            using (var pOut = new Pen(Color.FromArgb(200, 15, 23, 42), 5f))
                            using (var pIn = new Pen(Color.FromArgb(245, 56, 189, 248), 2.5f)) {
                                pIn.DashStyle = DashStyle.Dash;
                                foreach (var c in circles) {
                                    float rx = (float)((c[0] - c[2] - minX) * sx), ry = (float)((c[1] - c[2] - minY) * sy), rd = (float)(c[2] * 2.0 * sx);
                                    g.DrawEllipse(pOut, rx, ry, rd, rd);
                                    g.DrawEllipse(pIn, rx, ry, rd, rd);
                                }
                            }
                        }

                        foreach (var p in pieces) {
                            if (p.X1 <= p.X0 || p.Y1 <= p.Y0) continue;
                            float rx = (float)((p.X0 - minX) * sx), ry = (float)((p.Y0 - minY) * sy);
                            float rw = (float)((p.X1 - p.X0) * sx), rh = (float)((p.Y1 - p.Y0) * sy);
                            if (p.IsMM) {
                                using (var mmF = new SolidBrush(Color.FromArgb(40, 245, 158, 11))) g.FillRectangle(mmF, rx, ry, rw, rh);
                                using (var pBg = new Pen(Color.FromArgb(210, 15, 23, 42), 4.5f)) g.DrawRectangle(pBg, rx + 1f, ry + 1f, Math.Max(2f, rw - 2f), Math.Max(2f, rh - 2f));
                                using (var pMm = new Pen(Color.FromArgb(250, 251, 191, 36), 3.0f)) { pMm.DashStyle = DashStyle.Dash; g.DrawRectangle(pMm, rx + 1f, ry + 1f, Math.Max(2f, rw - 2f), Math.Max(2f, rh - 2f)); }
                            } else {
                                using (var pOut = new Pen(Color.FromArgb(200, 255, 255, 255), 3.4f)) g.DrawRectangle(pOut, rx, ry, rw, rh);
                                using (var pIn = new Pen(Color.FromArgb(245, 2, 132, 199), 2.0f)) g.DrawRectangle(pIn, rx, ry, rw, rh);
                            }
                        }

                        using (var sfC = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                        using (var brGold = new SolidBrush(Color.FromArgb(253, 224, 71)))
                        using (var brAmber = new SolidBrush(Color.FromArgb(254, 240, 138)))
                        using (var brWhite = new SolidBrush(Color.FromArgb(248, 250, 252))) {
                            foreach (var p in pieces) {
                                if (p.X1 <= p.X0 || p.Y1 <= p.Y0) continue;
                                float rx = (float)((p.X0 - minX) * sx), ry = (float)((p.Y0 - minY) * sy);
                                float rw = (float)((p.X1 - p.X0) * sx), rh = (float)((p.Y1 - p.Y0) * sy);
                                string folioStr = string.Format("F{0:D2}{1}", p.FolioNum, p.Side);
                                bool oneLine = (rh < rw * 0.34f) || (rh < 52f);
                                bool threeLine = (!oneLine) && (rw < rh * 0.62f) && (rw < 155f);
                                string l1, l2 = null, l3 = null;
                                if (oneLine) {
                                    l1 = p.IsMM ? string.Format("{0} (P{1}) · {2} [{3}]", folioStr, p.PageNum, p.Label, p.MMTag) : string.Format("{0} (P{1}) · {2}", folioStr, p.PageNum, p.Label);
                                } else if (threeLine) {
                                    l1 = folioStr; l2 = string.Format("(P{0})", p.PageNum);
                                    l3 = p.IsMM ? string.Format("{0}·{1}", p.Label, p.MMTag.Replace("MM-0", "MM")) : p.Label;
                                } else {
                                    l1 = string.Format("{0} (P{1})", folioStr, p.PageNum);
                                    l2 = p.IsMM ? string.Format("{0} [{1}]", p.Label, p.MMTag) : p.Label;
                                }

                                float maxBW = rw * 0.90f, maxBH = rh * 0.86f, chosenPt = 9f, bw = 40f, bh = 20f;
                                for (float pt = 28f; pt >= 8.5f; pt -= 1.0f) {
                                    using (var f1 = new Font("Segoe UI", pt, FontStyle.Bold))
                                    using (var f2 = new Font("Segoe UI", Math.Max(7.5f, pt * 0.84f), FontStyle.Bold)) {
                                        var sz1 = g.MeasureString(l1, f1);
                                        float wReq = sz1.Width, hTot = sz1.Height;
                                        if (l2 != null) { var sz2 = g.MeasureString(l2, f2); wReq = Math.Max(wReq, sz2.Width); hTot += sz2.Height * 0.92f; }
                                        if (l3 != null) { var sz3 = g.MeasureString(l3, f2); wReq = Math.Max(wReq, sz3.Width); hTot += sz3.Height * 0.92f; }
                                        float px = Math.Max(10f, pt * 0.75f), py = Math.Max(6f, pt * 0.45f);
                                        if ((wReq + px) <= maxBW && (hTot + py) <= maxBH) { chosenPt = pt; bw = wReq + px; bh = hTot + py; break; }
                                        if (pt <= 9.5f) { chosenPt = pt; bw = Math.Min(rw * 0.95f, wReq + 8f); bh = Math.Min(rh * 0.92f, hTot + 4f); }
                                    }
                                }
                                float cx = rx + rw * 0.5f, cy = ry + rh * 0.5f;
                                var box = new RectangleF(cx - bw * 0.5f, cy - bh * 0.5f, bw, bh);
                                using (var bgBr = new SolidBrush(p.IsMM ? Color.FromArgb(228, 88, 28, 135) : Color.FromArgb(215, 15, 23, 42))) FillRoundRect(g, bgBr, box, 7f);
                                using (var bdPen = new Pen(p.IsMM ? Color.FromArgb(245, 251, 191, 36) : Color.FromArgb(165, 56, 189, 248), 1.6f)) DrawRoundRect(g, bdPen, box, 7f);
                                using (var f1 = new Font("Segoe UI", chosenPt, FontStyle.Bold))
                                using (var f2 = new Font("Segoe UI", Math.Max(7.5f, chosenPt * 0.84f), FontStyle.Bold)) {
                                    if (oneLine) g.DrawString(l1, f1, p.IsMM ? brAmber : brGold, box, sfC);
                                    else if (threeLine) {
                                        float sy3 = box.Height / 3.0f;
                                        g.DrawString(l1, f1, p.IsMM ? brAmber : brGold, new RectangleF(box.X, box.Y + 1f, box.Width, sy3), sfC);
                                        g.DrawString(l2, f2, brGold, new RectangleF(box.X, box.Y + sy3, box.Width, sy3), sfC);
                                        g.DrawString(l3, f2, brWhite, new RectangleF(box.X, box.Y + sy3 * 2f - 1f, box.Width, sy3), sfC);
                                    } else {
                                        g.DrawString(l1, f1, p.IsMM ? brAmber : brGold, new RectangleF(box.X, box.Y + 2f, box.Width, box.Height * 0.54f), sfC);
                                        g.DrawString(l2, f2, brWhite, new RectangleF(box.X, box.Y + box.Height * 0.50f, box.Width, box.Height * 0.48f), sfC);
                                    }
                                }
                            }
                        }
                    }
                    SaveJpg(bmp, outPath, 90L);
                }
                return new double[] { Math.Round(cw / Math.Max(1.0, ch), 2) };
            }
        }

        public static void RenderMultiMapThumb(string srcPath, string outPath, bool verticalCut, double cutCoordPx,
            int pageNum, int folioNum, string side, string mmTag, string partATitle, string partBTitle)
        {
            using (var src = new Bitmap(srcPath)) {
                int outW = 920;
                int outH = (int)Math.Round(920.0 * src.Height / src.Width);
                using (var bmp = new Bitmap(outW, outH, PixelFormat.Format24bppRgb)) {
                    bmp.SetResolution(96f, 96f);
                    using (var g = Graphics.FromImage(bmp)) {
                        g.SmoothingMode = SmoothingMode.AntiAlias;
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                        g.DrawImage(src, 0, 0, outW, outH);
                        float cx = verticalCut ? (float)(outW * (cutCoordPx / src.Width)) : outW * 0.5f;
                        float cy = verticalCut ? outH * 0.5f : (float)(outH * (cutCoordPx / src.Height));
                        using (var pW = new Pen(Color.White, 5.5f))
                        using (var pR = new Pen(Color.Red, 3.2f)) {
                            pR.DashStyle = DashStyle.Dash;
                            if (verticalCut) { g.DrawLine(pW, cx, 0, cx, outH); g.DrawLine(pR, cx, 0, cx, outH); }
                            else { g.DrawLine(pW, 0, cy, outW, cy); g.DrawLine(pR, 0, cy, outW, cy); }
                        }
                        using (var fB = new Font("Segoe UI", 22f, FontStyle.Bold))
                        using (var fS = new Font("Segoe UI", 18f, FontStyle.Bold))
                        using (var brBg = new SolidBrush(Color.FromArgb(222, 15, 23, 42)))
                        using (var brPurp = new SolidBrush(Color.FromArgb(232, 88, 28, 135)))
                        using (var brGold = new SolidBrush(Color.FromArgb(253, 224, 71)))
                        using (var brW = new SolidBrush(Color.White))
                        using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) {
                            var topBadge = new RectangleF(14f, 12f, 355f, 48f);
                            FillRoundRect(g, brPurp, topBadge, 7f);
                            g.DrawString(string.Format("{0} · F{1:D2}{2} (P{3})", mmTag, folioNum, side, pageNum), fB, brGold, topBadge, sf);
                            RectangleF rA = verticalCut ? new RectangleF(14f, outH - 62f, cx - 28f, 48f) : new RectangleF(18f, cy - 60f, outW - 36f, 48f);
                            RectangleF rB = verticalCut ? new RectangleF(cx + 12f, outH - 62f, outW - cx - 24f, 48f) : new RectangleF(18f, cy + 12f, outW - 36f, 48f);
                            FillRoundRect(g, brBg, rA, 7f); FillRoundRect(g, brBg, rB, 7f);
                            g.DrawString(partATitle, fS, brW, rA, sf); g.DrawString(partBTitle, fS, brW, rB, sf);
                        }
                    }
                    SaveJpg(bmp, outPath, 90L);
                }
            }
        }
    }
}
'@
Add-Type -TypeDefinition $thumbCs -ReferencedAssemblies System.Drawing
}

$workBuild = Join-Path $WorkDir '_tmp_compact_guides'
$thumbDir  = Join-Path $workBuild 'thumbs'
if (Test-Path -LiteralPath $workBuild) { Remove-Item -LiteralPath $workBuild -Recurse -Force }
New-Item -ItemType Directory -Force -Path $thumbDir | Out-Null

$mapsData = New-Object 'System.Collections.Generic.List[PSObject]'
$totalPieces = 0

foreach ($mn in ($manByMap.Keys | Sort-Object)) {
    $mRows = $manByMap[$mn]
    $first = $mRows[0]
    $tmp = New-Object 'System.Collections.Generic.List[PSObject]'

    foreach ($r in $mRows) {
        $pInfo = $pageByFile[$r.FileName]
        $lbl = if ($r.Etiqueta -match 'FitA3') { 'A3 ' + $r.Orientacion } else { ($r.Etiqueta -replace '\s+', ' ').Trim() }
        $tmp.Add([PSCustomObject]@{
            SortKey = [int]$r.SheetNum; Label = $lbl; PageNum = $pInfo.PageNum; FolioNum = $pInfo.FolioNum; Side = $pInfo.Side
            Orient = $r.Orientacion; SrcX0 = Parse-InvDouble $r.SrcX0; SrcY0 = Parse-InvDouble $r.SrcY0
            SrcX1 = Parse-InvDouble $r.SrcX1; SrcY1 = Parse-InvDouble $r.SrcY1; IsMM = $false; MMTag = ''
        })
    }
    if ($mmByMap.ContainsKey($mn)) {
        foreach ($mp in $mmByMap[$mn]) {
            $pInfo = $pageByFile[$mp.OutputFileName]
            $tmp.Add([PSCustomObject]@{
                SortKey = [int]$mp.SortKey; Label = $mp.Etiqueta; PageNum = $pInfo.PageNum; FolioNum = $pInfo.FolioNum; Side = $pInfo.Side
                Orient = $mp.Orientacion; SrcX0 = Parse-InvDouble $mp.SrcX0; SrcY0 = Parse-InvDouble $mp.SrcY0
                SrcX1 = Parse-InvDouble $mp.SrcX1; SrcY1 = Parse-InvDouble $mp.SrcY1; IsMM = $true; MMTag = $mp.MMTag
            })
        }
    }

    $sorted = @($tmp | Sort-Object SortKey)
    $totalPieces += $sorted.Count
    $folSummary = Format-FolioRange (@($sorted | ForEach-Object { $_.FolioNum }))

    $specList = New-Object 'System.Collections.Generic.List[A3GuideThumbs.PieceSpec]'
    foreach ($p in $sorted) {
        $ps = New-Object A3GuideThumbs.PieceSpec
        $ps.Label = $p.Label; $ps.FolioNum = $p.FolioNum; $ps.Side = $p.Side; $ps.PageNum = $p.PageNum
        $ps.IsMM = $p.IsMM; $ps.MMTag = $p.MMTag; $ps.X0 = $p.SrcX0; $ps.Y0 = $p.SrcY0; $ps.X1 = $p.SrcX1; $ps.Y1 = $p.SrcY1
        $specList.Add($ps)
    }

    $cList = New-Object 'System.Collections.Generic.List[double[]]'
    $specNote = "Op.$($first.Opcion) · $($sorted.Count) pzas"
    if ($extrasByMap.ContainsKey($mn)) {
        $mc = $extrasByMap[$mn]
        $sn = Get-OptionalProp $mc 'scaleNote' ''
        if ($sn -and $sn -notmatch 'PENDIENTE') { $specNote = "Op.$($first.Opcion) · $($sorted.Count) · $sn" }
        foreach ($z in (Get-OptionalProp $mc 'zones' @())) {
            $co = Get-OptionalProp $z 'circle' $null
            if ($co) { $cList.Add([double[]]@([double]$co.cx, [double]$co.cy, [double]$co.r)) }
        }
    }

    $srcImg = Join-Path $SourceDir $first.SourceFile
    $thumbOut = Join-Path $thumbDir ("thumb_{0:D2}.jpg" -f $mn)
    $maxDim = if ($sorted.Count -ge 10) { 1550 } elseif ($sorted.Count -ge 7) { 1250 } else { 1100 }
    $tRes = [A3GuideThumbs.Renderer]::RenderMapThumbnail($srcImg, $thumbOut, $specList, $cList, $maxDim)

    $mapsData.Add([PSCustomObject]@{
        MapNum      = $mn
        MapName     = $first.Mapa
        Opcion      = $first.Opcion
        SpecNote    = $specNote
        Pieces      = $sorted
        FoliosStr   = $folSummary
        ThumbPath   = $thumbOut
        CropAR      = $tRes[0]
        IsTall      = ($tRes[0] -lt 0.95)
    })
}

# Miniaturas MultiMapa
$mmCards = New-Object 'System.Collections.Generic.List[PSObject]'
if ($mmPieceRows.Count -gt 0 -and $mmManifestRows.Count -gt 0) {
    foreach ($mmr in $mmManifestRows) {
        $q = $pageByFile[$mmr.FileName]
        $pcs = @($mmPieceRows | Where-Object { $_.OutputFileName -eq $mmr.FileName })
        if ($pcs.Count -lt 2) { continue }
        $isVertCut = ($pcs[0].CutAxis -eq 'X')
        $cutPx = [double]$pcs[0].CutCoordPx
        $tMmOut = Join-Path $thumbDir ("thumb_" + [System.IO.Path]::GetFileNameWithoutExtension($mmr.FileName) + ".jpg")
        $nA = if ($pcs[0].Mapa.Length -gt 18) { $pcs[0].Mapa.Substring(0, 17).Trim() + '.' } else { $pcs[0].Mapa }
        $nB = if ($pcs[1].Mapa.Length -gt 18) { $pcs[1].Mapa.Substring(0, 17).Trim() + '.' } else { $pcs[1].Mapa }
        $tA = "#$($pcs[0].MapNum) ${nA}: $($pcs[0].Etiqueta)"
        $tB = "#$($pcs[1].MapNum) ${nB}: $($pcs[1].Etiqueta)"
        [A3GuideThumbs.Renderer]::RenderMultiMapThumb($mmr.FullPath, $tMmOut, $isVertCut, $cutPx, $q.PageNum, $q.FolioNum, $q.Side, $pcs[0].MMTag, $tA, $tB)
        $mmCards.Add([PSCustomObject]@{
            MMTag = $pcs[0].MMTag; FolioNum = $q.FolioNum; Side = $q.Side; PageNum = $q.PageNum
            CutAxis = $pcs[0].CutAxis; CutCoordPx = $cutPx; ThumbPath = $tMmOut
        })
    }
}

function Esc([string]$s) { return [System.Net.WebUtility]::HtmlEncode($s) }

$maxPiecesInMap = ($mapsData | ForEach-Object { $_.Pieces.Count } | Measure-Object -Maximum).Maximum
$effectiveMode = $LayoutMode
if ($effectiveMode -eq 'Auto') {
    if ($mapsData.Count -le 10 -and $totalPieces -le 48 -and $maxPiecesInMap -le 10) { $effectiveMode = 'SingleFolio' }
    else { $effectiveMode = 'Split' }
}
Write-Host "Build-CompactGuides: $($mapsData.Count) mapas, $totalPieces piezas, $($foliosMap.Count) folios -> LayoutMode=$effectiveMode"

function Render-FolioTableHtml([int[]]$folioIndices) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<table class="ftbl"><thead><tr><th class="cf">FOLIO</th><th class="cs">CARA A (IMPAR / ANVERSO)</th><th class="cs">CARA B (PAR / REVERSO)</th></tr></thead><tbody>')
    $prevOrient = ''
    foreach ($f in $folioIndices) {
        $fr = $foliosMap[$f]
        if ($prevOrient -eq 'H' -and $fr.Orient -eq 'V') {
            [void]$sb.AppendLine("<tr class='orient-sep'><td colspan='3'>&#9660; BLOQUE VERTICAL (V+V) — DESDE F$($f.ToString('D2')) (P$($fr.A.PageNum)) &#9660;</td></tr>")
        }
        $prevOrient = $fr.Orient
        $fCls = if ($fr.Orient -eq 'V') { 'fcell fv' } else { 'fcell' }
        $tdA = if ($fr.A.Opcion -eq 'MM') {
            "<td class='comb-cell'><span class='pg'>P$($fr.A.PageNum.ToString('D3'))</span><span class='badge-comb'>COMB</span><span class='nm'>$(Esc $fr.A.Mapa)</span></td>"
        } else {
            "<td><span class='pg'>P$($fr.A.PageNum.ToString('D3'))</span><span class='nm'>$(Esc $fr.A.Mapa)</span><span class='lbl'>$(Esc $fr.A.Etiqueta)</span></td>"
        }
        $tdB = if ($null -eq $fr.B) {
            "<td><span class='nm'>(EN BLANCO)</span></td>"
        } elseif ($fr.B.Opcion -eq 'MM') {
            "<td class='comb-cell'><span class='pg'>P$($fr.B.PageNum.ToString('D3'))</span><span class='badge-comb'>COMB</span><span class='nm'>$(Esc $fr.B.Mapa)</span></td>"
        } else {
            "<td><span class='pg'>P$($fr.B.PageNum.ToString('D3'))</span><span class='nm'>$(Esc $fr.B.Mapa)</span><span class='lbl'>$(Esc $fr.B.Etiqueta)</span></td>"
        }
        [void]$sb.AppendLine("<tr><td class='$fCls'>F$($f.ToString('D2'))</td>$tdA$tdB</tr>")
    }
    [void]$sb.AppendLine('</tbody></table>')
    return $sb.ToString()
}

function Render-MapsLookupHtml {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<table class="mtbl"><thead><tr><th class="cm">MAPA</th><th class="cu">UBICACIÓN DE HOJAS: CORTE → FOLIO+CARA (PÁG.)</th></tr></thead><tbody>')
    foreach ($md in $mapsData) {
        $mHdr = ("#{0:D2} {1}" -f $md.MapNum, (Esc $md.MapName))
        $chips = New-Object System.Text.StringBuilder
        foreach ($p in $md.Pieces) {
            $lbl = Esc $p.Label; $fc = ("F{0:D2}{1}" -f $p.FolioNum, $p.Side)
            if ($p.IsMM) { [void]$chips.Append("<span class='mp mm'><b>${lbl}:</b> $fc <em>(P$($p.PageNum)·$($p.MMTag))</em></span>") }
            else { [void]$chips.Append("<span class='mp'><b>${lbl}:</b> $fc <em>(P$($p.PageNum))</em></span>") }
        }
        [void]$sb.AppendLine("<tr><td class='mname'>$mHdr<small>$(Esc $md.SpecNote)</small></td><td><div class='mpieces'>$($chips.ToString())</div></td></tr>")
    }
    [void]$sb.AppendLine('</tbody></table>')
    return $sb.ToString()
}

function Render-CardHtml($md) {
    $tUri = [System.Uri]::new($md.ThumbPath).AbsoluteUri
    $title = ("#{0:D2} {1}" -f $md.MapNum, (Esc $md.MapName))
    $csb = New-Object System.Text.StringBuilder
    if ($md.Pieces.Count -eq 1) {
        $p = $md.Pieces[0]
        [void]$csb.Append("<div class='badge-1sheet'>1 HOJA · F$($p.FolioNum.ToString('D2'))$($p.Side) (P$($p.PageNum))</div>")
    } else {
        [void]$csb.Append("<div class='chips-wrap'>")
        foreach ($p in $md.Pieces) {
            $lbl = Esc $p.Label; $fc = ("F{0:D2}{1}" -f $p.FolioNum, $p.Side)
            if ($p.IsMM) { [void]$csb.Append("<span class='chip comb'><b>${lbl}:</b> $fc <small>(P$($p.PageNum)·$($p.MMTag))</small></span>") }
            else { [void]$csb.Append("<span class='chip'><b>${lbl}:</b> $fc <small>(P$($p.PageNum))</small></span>") }
        }
        [void]$csb.Append("</div>")
    }
    return @"
<div class="map-card">
  <div class="card-header">
    <div class="ch-top"><h3 class="card-title">$title</h3><span class="card-spec">$(Esc $md.SpecNote)</span></div>
    <div class="ch-bottom"><span class="ch-label">Folios:</span><span class="ch-folios">$(Esc $md.FoliosStr)</span></div>
  </div>
  <div class="card-body">
    <div class="thumb-wrap"><img class="montage-thumb" src="$tUri" alt="$title" /></div>
    $($csb.ToString())
  </div>
</div>
"@
}

function Render-MMCardHtml {
    if ($mmCards.Count -eq 0) { return '' }
    $itemsSb = New-Object System.Text.StringBuilder
    $fList = ($mmCards | ForEach-Object { "F$($_.FolioNum.ToString('D2'))$($_.Side) (P$($_.PageNum))" }) -join ' · '
    foreach ($mc in $mmCards) {
        $u = [System.Uri]::new($mc.ThumbPath).AbsoluteUri
        [void]$itemsSb.AppendLine("<div class='mm-item'><div class='mm-img-wrap'><img src='$u' /></div><div class='mm-cap'>$($mc.MMTag) · F$($mc.FolioNum.ToString('D2'))$($mc.Side) (P$($mc.PageNum)) · Corte $($mc.CutAxis)=$([int]$mc.CutCoordPx) px</div></div>")
    }
    return @"
<div class="map-card card-mm">
  <div class="card-header">
    <div class="ch-top"><h3 class="card-title">MultiMapa (Recortar por línea roja)</h3><span class="card-spec">$($mmCards.Count) Hojas A3</span></div>
    <div class="ch-bottom"><span class="ch-label">Folios:</span><span class="ch-folios">$fList</span></div>
  </div>
  <div class="card-body"><div class="mm-stack">$($itemsSb.ToString())</div></div>
</div>
"@
}

$baseCss = @'
* { box-sizing: border-box; margin: 0; padding: 0; }
body { font-family: "Segoe UI", -apple-system, BlinkMacSystemFont, Roboto, Arial, sans-serif; background: #fff; color: #0f172a; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
@page { size: A3 landscape; margin: 4mm; }
.page { width: 412mm; height: 288.5mm; max-height: 288.5mm; overflow: hidden !important; page-break-after: always; display: flex; flex-direction: column; gap: 2mm; }
.page:last-child { page-break-after: avoid; }
.banner { display: flex; justify-content: space-between; align-items: center; background: #0f172a; color: #fff; padding: 1.5mm 3.5mm; border-radius: 3px; height: 8mm; flex-shrink: 0; }
.banner-left { font-size: 9pt; font-weight: 800; } .banner-left span { color: #38bdf8; }
.banner-right { display: flex; gap: 4px; font-size: 6.6pt; color: #cbd5e1; align-items: center; }
.pill-k { background: #334155; color: #f8fafc; padding: 1px 5px; border-radius: 2px; font-weight: 700; }
.pill-comb { background: #d97706; color: #fff; padding: 1px 5px; border-radius: 2px; font-weight: 700; }
.cols-3 { display: grid; grid-template-columns: 0.97fr 0.97fr 1.26fr; gap: 2.5mm; flex: 1; min-height: 0; overflow: hidden; }
.cols-2 { display: grid; grid-template-columns: 1fr 1.25fr; gap: 3mm; flex: 1; min-height: 0; overflow: hidden; }
.col-box { display: flex; flex-direction: column; border: 1px solid #94a3b8; border-radius: 3px; overflow: hidden; min-height: 0; background: #fff; }
table { width: 100%; border-collapse: collapse; table-layout: fixed; }
th { background: #1e293b; color: #fff; font-size: 6.5pt; font-weight: 700; padding: 2.5px 4px; text-align: left; }
td { font-size: 6.2pt; padding: 1.4px 3.5px; border-bottom: 1px solid #e2e8f0; vertical-align: middle; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; line-height: 1.24; }
tr:nth-child(even) td { background: #f8fafc; }
.ftbl th.cf { width: 10.5%; text-align: center; } .ftbl th.cs { width: 44.75%; }
.fcell { font-weight: 800; text-align: center; background: #f1f5f9 !important; border-right: 1px solid #cbd5e1; }
.fcell.fv { background: #ecfeff !important; color: #0f766e; }
.ftbl td:nth-child(2) { border-right: 1px solid #cbd5e1; }
.pg { display: inline-block; width: 25px; color: #0284c7; font-weight: 700; font-size: 5.9pt; }
.nm { color: #0f172a; font-weight: 600; }
.lbl { float: right; background: #e2e8f0; color: #334155; font-weight: 700; font-size: 5.6pt; padding: 0 3px; border-radius: 2px; margin-left: 3px; }
td.comb-cell { background: #fffbeb !important; } td.comb-cell .nm { color: #92400e; font-size: 5.9pt; }
.badge-comb { display: inline-block; background: #f59e0b; color: #fff; font-weight: 800; font-size: 5.3pt; padding: 0 3px; border-radius: 2px; margin-right: 3px; }
tr.orient-sep td { background: #0f766e !important; color: #fff; font-weight: 800; font-size: 6.0pt; text-align: center; padding: 1.5px 4px; }
.mtbl th.cm { width: 28%; } .mtbl th.cu { width: 72%; }
.mtbl td { white-space: normal; padding: 2px 4px; line-height: 1.26; }
.mname { font-weight: 800; font-size: 6.3pt; vertical-align: top; border-right: 1px solid #cbd5e1; }
.mname small { display: block; color: #64748b; font-weight: 600; font-size: 5.4pt; }
.mpieces { display: flex; flex-wrap: wrap; gap: 2px; }
.mp { background: #f1f5f9; border: 1px solid #cbd5e1; border-radius: 2px; padding: 0.5px 3px; font-size: 5.7pt; white-space: nowrap; }
.mp b { color: #0284c7; } .mp em { font-style: normal; color: #475569; font-size: 5.3pt; }
.mp.mm { background: #fef3c7; border-color: #f59e0b; color: #78350f; } .mp.mm b { color: #b45309; }
.footer-notes { margin-top: auto; background: #f8fafc; border-top: 1.5px solid #94a3b8; padding: 3px 6px; font-size: 6pt; color: #334155; line-height: 1.32; }
.map-card { background: #fff; border: 1px solid #94a3b8; border-radius: 3px; overflow: hidden !important; display: flex; flex-direction: column; min-height: 0; height: 100%; }
.card-header { display: flex; flex-direction: column; background: #1e293b; color: #fff; padding: 2px 5px; flex-shrink: 0; gap: 1px; }
.ch-top { display: flex; justify-content: space-between; align-items: baseline; gap: 4px; }
.card-title { font-size: 7.4pt; font-weight: 800; color: #fff; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.card-spec { font-size: 5.9pt; color: #cbd5e1; white-space: nowrap; flex-shrink: 0; }
.ch-bottom { display: flex; gap: 3px; font-size: 6.1pt; } .ch-label { color: #94a3b8; }
.ch-folios { color: #fde047; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.card-body { padding: 2.5px 3px; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; flex: 1; min-height: 0; overflow: hidden !important; }
.thumb-wrap { display: flex; align-items: center; justify-content: center; flex: 1; width: 100%; min-height: 0; overflow: hidden !important; }
.montage-thumb { max-height: 100%; max-width: 100%; object-fit: contain; border-radius: 2px; border: 1px solid #64748b; }
.chips-wrap { display: flex; flex-wrap: wrap; gap: 1.5px; justify-content: center; width: 100%; flex-shrink: 0; }
.chip { background: #f1f5f9; border: 1px solid #cbd5e1; border-radius: 2px; padding: 0.5px 3px; font-size: 5.7pt; white-space: nowrap; }
.chip b { color: #0284c7; } .chip small { color: #64748b; font-size: 5.2pt; }
.chip.comb { background: #fffbeb; border-color: #f59e0b; color: #92400e; } .chip.comb b { color: #b45309; }
.badge-1sheet { font-size: 6.2pt; color: #0f766e; font-weight: 800; padding: 1.5px 6px; background: #ccfbf1; border: 1px solid #5eead4; border-radius: 2px; }
.card-mm { border-color: #9333ea; background: #faf5ff; } .card-mm .card-header { background: #581c87; }
.mm-stack { display: flex; flex-direction: column; gap: 3px; width: 100%; height: 100%; flex: 1; min-height: 0; }
.mm-item { display: flex; flex-direction: column; align-items: center; gap: 1.5px; flex: 1; min-height: 0; }
.mm-img-wrap { flex: 1; min-height: 0; width: 100%; display: flex; align-items: center; justify-content: center; }
.mm-img-wrap img { max-height: 100%; max-width: 100%; object-fit: contain; border: 1px solid #9333ea; border-radius: 2px; }
.mm-cap { font-size: 5.6pt; font-weight: 700; color: #581c87; background: #f3e8ff; border: 1px solid #d8b4fe; border-radius: 2px; padding: 0.5px 4px; }
.grid-rows { display: flex; flex-direction: column; gap: 2mm; flex: 1; min-height: 0; overflow: hidden; }
.montage-row { display: grid; gap: 2mm; min-height: 0; }
'@

$allFolios = @($foliosMap.Keys | Sort-Object)
$footerNoteHtml = '<div class="footer-notes"><b>IMPRESIÓN A3 (100% ESCALA REAL):</b> Imprimir a doble cara sin "Ajustar a página" (1 casilla = 25,4 mm). Cada folio lleva mapas distintos cara/dorso (0 conflictos). Los cortes <span style="color:#b45309;font-weight:700;">COMB / MM</span> se separan por la línea discontinua.</div>'

function Build-IndexPageInnerHtml {
    $half = [int][math]::Ceiling($allFolios.Count / 2.0)
    if ($allFolios.Count -le 45) {
        $tblF = Render-FolioTableHtml $allFolios
        $tblM = Render-MapsLookupHtml
        return "<div class='cols-2'><div class='col-box'>$tblF</div><div class='col-box'>$tblM$footerNoteHtml</div></div>"
    }
    $f1 = $allFolios[0..($half - 1)]
    $f2 = $allFolios[$half..($allFolios.Count - 1)]
    return "<div class='cols-3'><div class='col-box'>$(Render-FolioTableHtml $f1)</div><div class='col-box'>$(Render-FolioTableHtml $f2)</div><div class='col-box'>$(Render-MapsLookupHtml)$footerNoteHtml</div></div>"
}

function Build-MontagePagesHtml([int]$totalCardsPerPage = 12) {
    $allItems = New-Object 'System.Collections.Generic.List[PSObject]'
    $tall = @($mapsData | Where-Object { $_.IsTall })
    $norm = @($mapsData | Where-Object { -not $_.IsTall })
    foreach ($x in $tall) { $allItems.Add([PSCustomObject]@{ Kind = 'Map'; Data = $x; IsTall = $true }) }
    foreach ($x in $norm) { $allItems.Add([PSCustomObject]@{ Kind = 'Map'; Data = $x; IsTall = $false }) }
    if ($mmCards.Count -gt 0) { $allItems.Add([PSCustomObject]@{ Kind = 'MM'; Data = $null; IsTall = $false }) }

    # Reparto equilibrado en N paginas (max ~13 elementos por pagina A3)
    $nPages = [int][math]::Max(1, [math]::Ceiling($allItems.Count / [double]$totalCardsPerPage))
    $perPage = [int][math]::Ceiling($allItems.Count / [double]$nPages)
    $sb = New-Object System.Text.StringBuilder

    for ($p = 0; $p -lt $nPages; $p++) {
        $sIdx = $p * $perPage
        $eIdx = [math]::Min($allItems.Count - 1, ($p + 1) * $perPage - 1)
        if ($sIdx -gt $eIdx) { break }
        $slice = @($allItems[$sIdx..$eIdx])
        $tallSlice = @($slice | Where-Object { $_.IsTall })
        $normSlice = @($slice | Where-Object { -not $_.IsTall })

        [void]$sb.AppendLine('<div class="page">')
        [void]$sb.AppendLine("  <div class='banner'><div class='banner-left'>$ProjectTitle — <span>GUÍA VISUAL DE MONTAJE A3 (1:1 · 200 DPI)</span></div><div class='banner-right'><span class='pill-k'>Pág $($p+1) / $nPages</span></div></div>")
        [void]$sb.AppendLine('  <div class="grid-rows">')

        if ($tallSlice.Count -gt 0 -and $tallSlice.Count -le 4 -and $normSlice.Count -gt 0) {
            # Fila superior alta para mapas verticales + 2 filas para horizontales
            $nColsT = $tallSlice.Count
            [void]$sb.AppendLine("    <div class='montage-row' style='grid-template-columns: repeat($nColsT, 1fr); flex: 1.85;'>")
            foreach ($it in $tallSlice) { [void]$sb.AppendLine((Render-CardHtml $it.Data)) }
            [void]$sb.AppendLine("    </div>")
            $halfN = [int][math]::Ceiling($normSlice.Count / 2.0)
            $rA = @($normSlice[0..($halfN - 1)])
            $rB = if ($halfN -lt $normSlice.Count) { @($normSlice[$halfN..($normSlice.Count - 1)]) } else { @() }
            [void]$sb.AppendLine("    <div class='montage-row' style='grid-template-columns: repeat($($rA.Count), 1fr); flex: 1.0;'>")
            foreach ($it in $rA) { [void]$sb.AppendLine($(if ($it.Kind -eq 'MM') { Render-MMCardHtml } else { Render-CardHtml $it.Data })) }
            [void]$sb.AppendLine("    </div>")
            if ($rB.Count -gt 0) {
                [void]$sb.AppendLine("    <div class='montage-row' style='grid-template-columns: repeat($($rB.Count), 1fr); flex: 1.0;'>")
                foreach ($it in $rB) { [void]$sb.AppendLine($(if ($it.Kind -eq 'MM') { Render-MMCardHtml } else { Render-CardHtml $it.Data })) }
                [void]$sb.AppendLine("    </div>")
            }
        } else {
            # Rejilla uniforme en 2 o 3 filas
            $nRows = if ($slice.Count -le 6) { 2 } else { 3 }
            $perRow = [int][math]::Ceiling($slice.Count / [double]$nRows)
            for ($r = 0; $r -lt $nRows; $r++) {
                $rs = $r * $perRow; $re = [math]::Min($slice.Count - 1, ($r + 1) * $perRow - 1)
                if ($rs -gt $re) { break }
                $rowItems = @($slice[$rs..$re])
                [void]$sb.AppendLine("    <div class='montage-row' style='grid-template-columns: repeat($($rowItems.Count), 1fr); flex: 1;'>")
                foreach ($it in $rowItems) { [void]$sb.AppendLine($(if ($it.Kind -eq 'MM') { Render-MMCardHtml } else { Render-CardHtml $it.Data })) }
                [void]$sb.AppendLine("    </div>")
            }
        }
        [void]$sb.AppendLine('  </div></div>')
    }
    return $sb.ToString()
}

if ($effectiveMode -eq 'SingleFolio') {
    $sfHtml = Join-Path $workBuild 'guia_1_folio.html'
    $sfPdf  = Join-Path $OutDir $SingleFolioPdfName
    $body = @"
<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><title>Guía Compacta 1 Folio A3</title><style>$baseCss</style></head><body>
<div class="page">
  <div class="banner"><div class="banner-left">ÍNDICE RÁPIDO A3 ($($allFolios.Count) FOLIOS / $($seqRows.Count) PÁGS.) — <span>$ProjectTitle</span></div><div class="banner-right"><span class="pill-k">CARA A: ÍNDICE</span><span class="pill-comb">COMB = MultiMapa</span></div></div>
  $(Build-IndexPageInnerHtml)
</div>
$(Build-MontagePagesHtml 14)
</body></html>
"@
    [System.IO.File]::WriteAllText($sfHtml, $body, [System.Text.Encoding]::UTF8)
    Convert-HtmlToPdf -HtmlPath $sfHtml -OutPdfPath $sfPdf -TempRoot $workBuild
    $st = Get-PdfQuickStats -PdfPath $sfPdf
    Write-Host "Guia compacta 1 folio generada: $($st.Name) ($($st.PageCount) pags, $($st.SizeKB) KB)"
} else {
    $idxHtml = Join-Path $workBuild 'index_rapido.html'
    $idxPdf  = Join-Path $OutDir $IndexPdfName
    $idxBody = @"
<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><title>Guía Visual Rápida A3</title><style>$baseCss</style></head><body>
<div class="page">
  <div class="banner"><div class="banner-left">GUÍA VISUAL RÁPIDA A3 ($($allFolios.Count) FOLIOS / $($seqRows.Count) PÁGS.) — <span>$ProjectTitle</span></div><div class="banner-right"><span class="pill-k">Cara A = Impar</span><span class="pill-k">Cara B = Par</span><span class="pill-comb">COMB = MultiMapa</span></div></div>
  $(Build-IndexPageInnerHtml)
</div></body></html>
"@
    [System.IO.File]::WriteAllText($idxHtml, $idxBody, [System.Text.Encoding]::UTF8)
    Convert-HtmlToPdf -HtmlPath $idxHtml -OutPdfPath $idxPdf -TempRoot $workBuild
    $st1 = Get-PdfQuickStats -PdfPath $idxPdf

    $mntHtml = Join-Path $workBuild 'guia_montaje.html'
    $mntPdf  = Join-Path $OutDir $MontagePdfName
    $mntBody = "<!DOCTYPE html><html lang='es'><head><meta charset='UTF-8'><title>Guía Visual de Montaje A3</title><style>$baseCss</style></head><body>$(Build-MontagePagesHtml 13)</body></html>"
    [System.IO.File]::WriteAllText($mntHtml, $mntBody, [System.Text.Encoding]::UTF8)
    Convert-HtmlToPdf -HtmlPath $mntHtml -OutPdfPath $mntPdf -TempRoot $workBuild
    $st2 = Get-PdfQuickStats -PdfPath $mntPdf

    Write-Host "Guias separadas generadas: $($st1.Name) ($($st1.PageCount) pag, $($st1.SizeKB) KB) | $($st2.Name) ($($st2.PageCount) pags, $($st2.SizeMB) MB)"
}

if (-not $KeepTemp -and (Test-Path -LiteralPath $workBuild)) {
    Remove-Item -LiteralPath $workBuild -Recurse -Force
}
