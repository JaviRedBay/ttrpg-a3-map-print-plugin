# Estrategias de Corte A3 y Criterios de Optimización

Principios refinados durante la preparación de campañas reales:

## 1. No restringir alineación entre filas o columnas
- Una fila inferior o superior con menor anchura jugable **no tiene por qué alinear sus juntas verticales** con la fila adyacente si ello obliga a crear una hoja parcial innecesaria o dejar un margen amplio de roca gris.
- Usa `StaggeredRows` (desfase independiente por fila + centrado horizontal del área jugable de esa fila) o `StaggeredCols` (desfase independiente por columna + centrado vertical).

## 2. Centrado frente a borde fijo
- Siempre que un tramo horizontal o vertical quepa en `N` hojas con margen sobrante, **centra** la banda de `N` hojas respecto al contenido jugable de esa zona, salvo que desplazarla hacia un borde permita liberar una sala adicional o evitar cortar una estancia crítica.

## 3. Prohibido generar hojas de relleno muerto
- Nunca imprimas una hoja que contenga únicamente brújula decorativa, piedra gris sólida sin pasillos/salas ni esquinas vacías de agua. Descártalas (`dropEmpty: true` o `dropLabels`) o desplaza la fila/columna adyacente `±1` casilla para absorber esa porción útil.

## 4. Niveles independientes y medallones circulares
- En mapas compuestos de torres o plantas separadas en una sola lámina (`MultiLevel`), centra cada zona en su propia hoja A3 (`H` o `V` según proporción) en lugar de cortar la lámina entera en rejilla ciega.
- Si los niveles son circulares, recorta con máscara circular limpia para eliminar texto decorativo de relleno alrededor del anillo.

## 5. Expansión a A3 completo en bordes útiles
- Si una hoja de borde (`WhitePct` alto) colinda con un pasillo o área que el usuario prefiere no dividir, usa `expandLabels` para extender el recorte desde su línea de inicio hasta cubrir los `3307×2339` o `2339×3307 px` completos a `1:1`.
