---
name: a3-map-cut-analysis
description: >-
  Usa esta skill cuando el usuario pida analizar estrategias de corte A3 optimizadas, generar láminas comparativas visuales con opciones deduplicadas (de 1 a 4 máximo), desfasar filas o columnas sin restricción de alineación, proponer una nueva sugerencia de corte, aplicar ajustes finos de casillas o generar las hojas A3 finales a 200 DPI.
---

# Paso 1 — Análisis Dinámico de Cortes A3 (1–4 Opciones) y Ajustes Finos

Evalúa las estrategias configuradas, **deduplica automáticamente las que producen cortes equivalentes** y genera láminas comparativas adaptativas con **1 a 4 opciones únicas** (`A..D`, o únicamente `A` si todos los criterios convergen). Consulta [cut-strategies.md](./references/cut-strategies.md) para las reglas de desfase, centrado, deduplicación e iteración.

## Procedimiento

1. **Generar láminas comparativas dinámicas (`1` a `4` opciones):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-CutAnalysis.ps1" `
     -ConfigPath "<carpeta_salida>\project-config.json" -Mode Preview -MaxOptions 4
   ```
   - Si todas las estrategias generan exactamente el mismo recorte (p. ej. mapas de 1 hoja, hexagonales o 2×2 triviales), la lámina mostrará **1 única opción (`A`)** a gran tamaño.
   - Si hay varias opciones distintas, se ordenan por optimización (menos hojas → menor desperdicio blanco) mostrando hasta `$MaxOptions` (`4` por defecto).
2. **Inspeccionar visualmente y presentar al usuario:**
   - Revisa `INFORME_ANALISIS_CORTES.md`, `_ANALISIS_CORTES/preview-options.json` y las láminas clave en `_ANALISIS_CORTES/` con `read_file`.
   - Muestra al usuario las **3 vías de respuesta válidas** tras ver cada mapa:
     1. **Elegir opción** (`A`, `B`, `C` o `D` cuando exista).
     2. **Pedir ajustes finos** sobre una opción (`±N` casillas a todo el mapa, fila o columna, expandir a A3 completo o descartar hoja muerta).
     3. **Solicitar una nueva sugerencia de corte** para ese mapa (criterio alternativo distinto a los mostrados).
3. **Bucle iterativo ante nueva sugerencia de corte (opcional):**
   - Si el usuario pide otra sugerencia para un mapa, añade la nueva estrategia en `strategies` dentro de `project-config.json` (como nueva clave o sustituyendo la descartada) y regenera **solo ese mapa** antes de pasar al corte final:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-CutAnalysis.ps1" `
     -ConfigPath "<carpeta_salida>\project-config.json" -Mode Preview -MapNums <N>
   ```
4. **Aplicar selección + ajustes finos (`adjustments`) y generar hojas finales (`200 DPI`, `24bpp RGB`):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-CutAnalysis.ps1" `
     -ConfigPath "<carpeta_salida>\project-config.json" -Mode GenerateFinal
   ```

## Verificación
- `_ANALISIS_CORTES/preview-options.json` mapea sin ambigüedad cada letra (`A..D`) a su `sourceKey` real.
- Todas las hojas generadas en las subcarpetas cumplen `3307×2339` o `2339×3307 px`, `200 DPI`, `Format24bppRgb`, y coinciden con `MANIFEST_HOJAS_A3.csv`.
