---
name: a3-map-assembly-guide
description: >-
  Usa esta skill en el Paso 5 cuando el usuario pida generar o compactar la guía visual de montaje con miniaturas recortadas, decidiendo automáticamente si cabe en un solo folio A3 junto al índice o en páginas compactas A3 dedicadas.
---

# Paso 5 — Guía Visual de Montaje Compacta con Miniaturas

Produce diagramas rápidos para montar cada mapa sobre la mesa, siguiendo la densidad de aprovechamiento de `~97 %` (miniaturas recortadas al área útil con bordes de corte, etiquetas auto-ajustadas `F##A (P#)` sobre cada corte y chips ordenados debajo). Consulta [layout-density-rules.md](./references/layout-density-rules.md) para los criterios de paginación.

## Procedimiento

1. **Asegurar contrato sin regenerar el PDF dúplex:**
   - Lee `SECUENCIA_PDF*.csv`, `MANIFEST_HOJAS_A3*.csv`, `MULTIMAP_PIECES.csv` (si hubo Multi-Mapa) y `project-config.json` (opcional, para dibujar máscaras circulares y notas de escala).
2. **Ejecutar generador de guías compactas:**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Build-CompactGuides.ps1" `
     -SourceDir "<carpeta_originales>" `
     -WorkDir "<carpeta_salida>" `
     -ProjectConfigPath "<carpeta_salida>\project-config.json" `
     -ProjectTitle "<TITULO>" `
     -LayoutMode Auto
   ```
   - `Auto` genera **1 único folio A3 (2 caras: Índice + Montaje)** para lotes pequeños (`<= 10` mapas y `<= 48` piezas) o **2 PDFs separados** (`1` pág. Índice + `2+` págs. Montaje compactas) para campañas grandes. Puedes forzar `-LayoutMode SingleFolio` o `-LayoutMode Split`.

## Verificación visual obligatoria
- Lee el PDF de montaje generado con `read_file` página por página y verifica:
  - Cero títulos cortados con `...` en tarjetas estrechas.
  - Etiquetas legibles dentro de tiras estrechas (p. ej. 3 líneas verticales o 1 línea apaisada).
  - Panel Multi-Mapa con líneas rojas discontinuas visibles y coordenadas exactas.
  - Cero páginas en blanco adicionales al final.
