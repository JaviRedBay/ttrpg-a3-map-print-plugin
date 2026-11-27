---
name: a3-map-intake-scale
description: >-
  Usa esta skill en el Paso 0 para escanear una carpeta de mapas originales en modo solo lectura, calibrar la escala real en píxeles por casilla, detectar márgenes muertos y generar el borrador inicial de project-config.json.
---

# Paso 0 — Ingesta, Calibración de Escala y Clasificación

Prepara los metadatos exactos de cada mapa sin alterar la carpeta fuente.

## Procedimiento

1. **Contar originales:** Anota el número exacto de archivos en `SourceDir` para verificar al final que sigue intacto.
2. **Escanear imágenes y márgenes:**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-MapIntake.ps1" `
     -SourceDir "<carpeta_originales>" `
     -OutputDir "<carpeta_salida>" `
     -OutConfigPath "<carpeta_salida>\project-config.json" `
     -ProjectName "<Campaña>" -ProjectTitle "<TITULO CORTO>"
   ```
3. **Calibrar `pxPerSquare` y detectar tipos especiales:**
   - Si algún mapa aparece con `pxPerSquare = 0` (`PENDIENTE_CALIBRAR`), inspecciona la imagen con `read_file` o mide la rejilla dibujada para calcular exactamente `px/casilla` (`200 px` en destino = `1 pulgada = 25,4 mm`).
   - Marca explícitamente en `project-config.json`:
     - **Escala mixta (`MixedScale`):** ej. exterior a `10 ft/cas.` y edificios a `5 ft/cas.`; conserva el aviso en `scaleNote`.
     - **Mapa regional/hexagonal (`HexFitA3`):** `scaleType = "Hex"`, `fitOrient = "V"` o `"H"`, opcionalmente fíjalo como `anchorLastFileName` al final del PDF.
     - **Multi-nivel / medallones (`MultiLevel`):** define `zones[]` independientes (y `circle` si son torres circulares) para no malgastar hojas cortando ilustraciones vacías.

## Verificación
- `project-config.json` válido con todos los mapas, `pxPerSquare > 0` (salvo `Hex`) y recuento de originales sin cambios.
