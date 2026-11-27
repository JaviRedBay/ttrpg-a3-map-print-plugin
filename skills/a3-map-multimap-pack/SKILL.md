---
name: a3-map-multimap-pack
description: >-
  Usa esta skill en el Paso 2 cuando existan hojas A3 parciales o con alto porcentaje de blanco y se quiera analizar, proponer o ejecutar combinaciones Multi-Mapa para ahorrar hojas manteniendo un margen limpio de corte.
---

# Paso 2 — Empaquetado Multi-Mapa de Cortes Parciales

Reduce el consumo total de folios A3 combinando dos piezas parciales en una única hoja A3 siempre que pertenezcan a mapas distintos.

## Reglas estrictas
- **Prohibido mezclar piezas del mismo mapa** en la misma hoja física (`MapNum_A != MapNum_B`), para evitar tener que cortar o solapar piezas durante una misma escena.
- Garantizar margen de corte recto mínimo (`>= 40 px`, ideal `>= 60 px`) entre piezas y línea guía gris discontinua discreta en el corte.
- Permitir rotación de `90°` de una pieza si así encaja limpia en A3 `H` o `V` sin recortar contenido.

## Procedimiento

1. **Analizar desperdicio blanco y generar propuesta:**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-MultiMapPack.ps1" `
     -WorkDir "<carpeta_salida>" -Mode Propose -MinWhitePct 25 -MinGapPx 40
   ```
2. **Presentar propuesta al usuario (Puerta de aprobación):**
   - Muestra `PROPUESTA_MULTIMAPA.md` con piezas origen, rotación `0°/90°`, eje de corte (`X`/`Y`) y ahorro total de hojas. Espera aprobación antes de aplicar.
3. **Ejecutar empaquetado Multi-Mapa:**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-MultiMapPack.ps1" `
     -WorkDir "<carpeta_salida>" -Mode Apply
   ```
   - Esto crea `Mapas_Combinados_MultiMapa_A3/`, mueve las hojas simples sustituidas a `_HOJAS_REEMPLAZADAS_BACKUP/`, actualiza `MANIFEST_HOJAS_A3.csv` y exporta `MULTIMAP_PIECES.csv`.

## Verificación
- Comprueba con `read_file` cada imagen en `Mapas_Combinados_MultiMapa_A3/` para confirmar que la línea gris discontinua de corte cae en zona blanca sin tocar dibujo útil.
