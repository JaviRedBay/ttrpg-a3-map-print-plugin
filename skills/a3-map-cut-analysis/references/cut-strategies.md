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

## 6. Selección dinámica de opciones (1 a 4) y deduplicación
- No fuerces 3 opciones artificiales: si todos los criterios coinciden geométricamente (tolerancia `±3 px`), fusiona y muestra **1 única opción (`A`)**.
- Si existen varias estrategias distintas, rankea por `(menos hojas A3 → menor % blanco medio)` y presenta un máximo de `4` (`A`..`D`): `1` panel completo, `2` o `3` apilados en portrait, o rejilla `2×2` para `4`.

## 7. Iteración con nueva sugerencia de corte
- Una de las respuestas válidas del usuario tras ver el análisis es solicitar una **nueva sugerencia de corte** (p. ej. probar otra orientación, alinear por habitaciones concretas o combinar zonas de otra forma).
- Añade el criterio nuevo al bloque `strategies` de ese mapa en `project-config.json`, regenera únicamente su lámina con `-Mode Preview -MapNums <num>` y vuelve a pedir confirmación antes de pasar a `-Mode GenerateFinal`.

