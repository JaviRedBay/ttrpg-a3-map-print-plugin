# Contratos de Datos del Pipeline A3

Todos los pasos se comunican mediante archivos estándar dentro de `WorkDir` (carpeta de salida, nunca la carpeta de originales):

## 1. `project-config.json` y `_ANALISIS_CORTES/preview-options.json`
Generado por `Invoke-MapIntake.ps1` y editado tras la revisión del usuario:
- `sourceDir`: ruta absoluta de originales (solo lectura).
- `outputDir`: carpeta de salida (`WorkDir`).
- `maxOptions`: máximo de opciones distintas por lámina comparativa (`4` por defecto).
- `anchorLastFileName`: nombre de hoja opcional a fijar al final del PDF (ej. mapa regional).
- `maps[]`: arreglo de mapas con `mapNum`, `sourceFile`, `displayName`, `mapFolder`, `mapType` (`Standard` | `MixedScale` | `MultiLevel` | `HexFitA3`), `scaleType` (`1:1` | `Hex`), `pxPerSquare`, `contentBox`, `selectedOption` (`A`..`D`), `strategies` (diccionario flexible de criterios + nuevas sugerencias), `zones`, `adjustments` (`shiftAllGridX/Y`, `shiftSlices`, `expandLabels`, `dropLabels`).
- `_ANALISIS_CORTES/preview-options.json`: registra para cada `mapNum` las `1..4` opciones deduplicadas mostradas en su lámina (`key` → `sourceKey`, `sheets`, `avgWhitePct`, `description`) para que `-Mode GenerateFinal` resuelva exactamente la elegida.

## 2. `MANIFEST_HOJAS_A3.csv`
Fuente maestra de las hojas A3 activas en disco (columnas obligatorias, separador decimal `.` en `InvariantCulture`):
`MapNum, Mapa, SourceFile, MapFolder, Opcion, SheetNum, TotalMapSheets, Etiqueta, Orientacion, WidthPx, HeightPx, ContentW, ContentH, WhitePct, SrcX0, SrcY0, SrcX1, SrcY1, CustomAdjustment, FileName, FullPath`

## 3. `MULTIMAP_PIECES.csv`
Creado por `Invoke-MultiMapPack.ps1 -Mode Apply` para conservar las coordenadas originales `SrcX0..SrcY1` de cada pieza fusionada dentro de una hoja Multi-Mapa (`MapNum=99`, `Opcion=MM` en el manifest):
`MMTag, OutputFileName, CutAxis, CutCoordPx, MapNum, Mapa, SourceFile, Etiqueta, SortKey, Orientacion, Rotate90, Placement, ContentW, ContentH, WhitePct, SrcX0, SrcY0, SrcX1, SrcY1`

## 4. `SECUENCIA_PDF_<N>P.csv`
Fuente de verdad inmutable del orden físico de impresión (`PageNum, FolioNum, Side, Orient, MapNum, Mapa, Opcion, Etiqueta, FileName, SourceFile`). Las guías visuales e índices deben leer siempre este archivo sin volver a ejecutar el solver aleatorio del PDF dúplex.
