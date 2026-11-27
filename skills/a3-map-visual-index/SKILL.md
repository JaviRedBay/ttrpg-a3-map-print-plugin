---
name: a3-map-visual-index
description: >-
  Usa esta skill en el Paso 4 cuando el usuario pida generar o actualizar el índice visual rápido en A3 Horizontal leyendo SECUENCIA_PDF.csv sin alterar el PDF de mapas a doble cara.
---

# Paso 4 — Índice Visual Rápido A3 (1 Página Vectorial)

Genera una hoja de consulta ultrarrápida A3 Horizontal con la tabla completa folio-a-folio (`F##` → Cara A / Cara B) y la tabla de búsqueda inversa por mapa (`Mapa #` → cada corte con su folio y página exacta).

## Regla de inmutabilidad
- Lee **siempre** `SECUENCIA_PDF*.csv` ya existente; **nunca** vuelvas a ejecutar `Build-DuplexA3Pdf.ps1` si solo se pidió regenerar el índice.

## Procedimiento

Ejecuta el generador en modo `Split` (si deseas el índice suelto en 1 página) o `Auto` junto con la guía de montaje:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Build-CompactGuides.ps1" `
  -SourceDir "<carpeta_originales>" `
  -WorkDir "<carpeta_salida>" `
  -ProjectTitle "<TITULO>" `
  -LayoutMode Split
```

## Verificación
- Abre `GUIA_VISUAL_RAPIDA_A3_HORIZONTAL.pdf` con `read_file` y confirma:
  1. Exactamente **1 página** A3 Horizontal (`~1191×842 pt`).
  2. Todos los folios (`F01..Fnn`), bloque vertical separado visualmente, todos los mapas y notas de escala/imprenta visibles sin cortes ni desbordamiento.
