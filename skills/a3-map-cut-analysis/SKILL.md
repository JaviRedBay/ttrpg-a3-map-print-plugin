---
name: a3-map-cut-analysis
description: >-
  Usa esta skill cuando el usuario pida analizar estrategias de corte A3 (A/B/C), generar láminas comparativas portrait para revisar cortes, desfasar filas o columnas sin restricción de alineación, aplicar ajustes finos de casillas o generar las hojas A3 finales a 200 DPI.
---

# Paso 1 — Análisis de Cortes A3, Láminas Portrait y Ajustes Finos

Evalúa y visualiza opciones de corte optimizadas antes de producir el lote definitivo de hojas A3 (`3307×2339` / `2339×3307` px a `200 DPI`). Consulta [cut-strategies.md](./references/cut-strategies.md) para las reglas de desfase, centrado y eliminación de hojas muertas.

## Procedimiento

1. **Generar láminas comparativas A / B / C (formato portrait A3):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-CutAnalysis.ps1" `
     -ConfigPath "<carpeta_salida>\project-config.json" -Mode Preview
   ```
2. **Inspeccionar visualmente y presentar al usuario:**
   - Revisa `INFORME_ANALISIS_CORTES.md` y las láminas clave en `_ANALISIS_CORTES/` mediante `read_file`.
   - Explica al usuario el recuento de hojas (`A`, `B`, `C`), espacio vacío y posibles optimizaciones detectadas (p. ej. evitar una hoja que solo contenga brújula o roca sólida desplazando una fila o columna).
3. **Recibir selección y aplicar ajustes finos (Paso 1B):**
   - Traduce las instrucciones del usuario en `project-config.json`:
     - `selectedOption`: `"A"`, `"B"` o `"C"`.
     - `adjustments.shiftAllGridX / shiftAllGridY`: desplazamiento global en casillas (`±1` casilla).
     - `adjustments.shiftSlices`: desplazamientos por fila, columna o etiqueta concreta (`dxGrid`, `dyGrid`).
     - `adjustments.expandLabels`: etiquetas parciales que el usuario pida expandir hasta el tamaño A3 completo (`expandToA3`).
     - `adjustments.dropLabels`: hojas muertas descartadas.
4. **Generar hojas finales A3 (`200 DPI`, `24bpp RGB`) y `MANIFEST_HOJAS_A3.csv`:**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-CutAnalysis.ps1" `
     -ConfigPath "<carpeta_salida>\project-config.json" -Mode GenerateFinal
   ```

## Verificación
- Todas las hojas en las subcarpetas de mapa cumplen `3307×2339` o `2339×3307 px`, `200 DPI`, `Format24bppRgb`.
- `MANIFEST_HOJAS_A3.csv` coincide exactamente con las hojas activas en disco.
