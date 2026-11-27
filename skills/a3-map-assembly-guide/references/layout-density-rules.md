# Reglas de Densidad y Paginación Visual (A3 Horizontal `420 × 297 mm`)

Criterios para decidir cuándo combinar Índice + Montaje en un solo folio y cuándo separarlos:

## 1. Modo 1 Folio Único (`SingleFolio` = 2 páginas A3)
Viable **solo** cuando se cumplen todas estas condiciones:
- `TotalMapas <= 10`
- `TotalPiezas <= 48`
- Ningún mapa supera `10` piezas ni tiene tiras estrechas por debajo del `15 %` del ancho/alto del mapa.
- **Distribución:** Página 1 (Anverso) = Índice Rápido de folios y mapas; Página 2 (Reverso) = Miniaturas de montaje de todos los mapas.

## 2. Modo Separado Compacto (`Split`)
Obligatorio en campañas medianas/grandes (`> 10` mapas o `> 48` piezas) para no reducir las piezas pequeñas por debajo del umbral de lectura a simple vista:
- **PDF 1 — Índice Rápido (`1` página A3 Horizontal):** 2 o 3 columnas (`F01..F45`, `F46..F90`, búsqueda por mapa + pie de imprenta/MultiMapa/escalas).
- **PDF 2 — Guía de Montaje (`2+` páginas A3 Horizontal = 1 folio doble cara hasta ~26 mapas):**
  - Agrupa mapas **verticales altos** (`AR < 0,95`) en una fila superior con mayor peso flex (`flex: 1.85`) y los **horizontales** en 2 filas inferiores (`flex: 1.0`) para eliminar huecos blancos.
  - Miniaturas recortadas al bounding box de sus piezas (`+1,4 %` margen) y escaladas hasta `1550 px` en mapas `>= 10` piezas.
  - Etiquetas sobre piezas con modo adaptativo: **2 líneas** por defecto, **1 línea** en tiras bajas (`rh < 0.34*rw` o `rh < 52 px`) y **3 líneas apiladas** en tiras verticales estrechas (`rw < 0.62*rh` y `rw < 155 px`).
