# Reglas Permanentes — TTRPG A3 Map Print Studio

Estas reglas aplican siempre que esté activo el plugin `ttrpg-a3-map-print` al preparar lotes de mapas de rol para impresión A3 a escala real `1:1`.

## 1. Protección absoluta de originales
- La carpeta de mapas fuente del usuario es **ESTRICTAMENTE DE SOLO LECTURA**.
- Nunca muevas, renombres, sobrescribas ni guardes salidas dentro de la carpeta origen.
- Antes y después de ejecutar procesos masivos o de aplicar aclarado de sombras, verifica y reporta que el recuento de archivos de origen sigue intacto.
- Si el usuario aprueba aclarar sombras para cartulina mate de `200 g`, genera siempre copias en una carpeta nueva de trabajo y nunca modifiques los originales.

## 2. Escala física 1:1 a 200 DPI y formato A3
- Escala estándar: `1 casilla = 1 pulgada = 25,4 mm = 200 px` a `200 DPI`.
- Tamaño de lienzo A3 exacto:
  - Horizontal (`H`): `3307 × 2339 px` (`~16,535 × 11,695` casillas a `200 DPI`).
  - Vertical (`V`): `2339 × 3307 px` (`~11,695 × 16,535` casillas a `200 DPI`).
- Todas las hojas finales de impresión deben exportarse en `Format24bppRgb` (`24 bits RGB`), `200 × 200 DPI` y dimensiones exactas A3.
- Preserva siempre los avisos de escala especial en mapas mixtos (p. ej. `10 ft/cas.` exterior y `5 ft/cas.` interior) y mapas regionales hexagonales (ajuste a hoja A3 sin deformar proporción).

## 3. Puertas obligatorias de aprobación humana
No saltes al paso siguiente sin aprobación explícita del usuario en estos hitos:
1. Tras generar las láminas comparativas dinámicas (`Invoke-CutAnalysis.ps1 -Mode Preview`, mostrando de `1` a `4` opciones deduplicadas según los criterios óptimos): esperar a que el usuario elija opción (`A..D`), pida ajustes finos (`±N` casillas, expandir a A3 completo o descartar hojas vacías/brújula) o solicite una **nueva sugerencia de corte** (regenerando con `-MapNums`).
2. Tras proponer el empaquetado Multi-Mapa (`Invoke-MultiMapPack.ps1 -Mode Propose`): esperar confirmación antes de combinar piezas y mover hojas sustituidas a `_HOJAS_REEMPLAZADAS_BACKUP`.
3. Tras detectar mapas o folios con `ALTO_RIESGO` o `REVISAR` en cartulina de `200 g` (`Invoke-DarknessAudit.ps1`): informar métricas y ofrecer aclarado opcional en copia antes de aplicarlo.

## 4. Contrato de datos único e inmutabilidad del PDF dúplex
- Flujo de archivos de control en la carpeta de salida:
  - `project-config.json` -> `MANIFEST_HOJAS_A3.csv` -> `MULTIMAP_PIECES.csv` -> `SECUENCIA_PDF.csv`.
- **Regla crítica:** `SECUENCIA_PDF.csv` es la fuente de verdad de números de página y folio físico. Si el usuario pide modificar, compactar o regenerar el índice rápido o la guía visual de montaje, **nunca** regeneres ni re-aleatorices `MAPAS_A3_DOBLE_CARA.pdf`; lee siempre `SECUENCIA_PDF.csv` y `MANIFEST_HOJAS_A3.csv`.
- **Restricción Multi-Mapa:** nunca combines en la misma hoja física dos piezas procedentes del mismo mapa (`MapNum_A != MapNum_B`), y mantén un margen de corte limpio (`>= 40 px`).
- **Restricción Dúplex:** garantiza `0` conflictos cara/dorso en el mismo folio, `0` páginas consecutivas del mismo mapa y separación limpia de bloques por orientación (`H+H` y `V+V`).

## 5. Pitfalls técnicos de Windows / GDI+ / Chromium Headless y QA
- **PowerShell 5.1:** evita `&&` como separador de comandos en una sola línea; usa `;` con `$ErrorActionPreference = 'Stop'` y comprobación de `$LASTEXITCODE`.
- **Cultura numérica:** al leer o escribir coordenadas decimales en CSV (`SrcX0..SrcY1`, `WhitePct`), usa siempre `[System.Globalization.CultureInfo]::InvariantCulture` y sustituye `,` por `.` antes de parsear.
- **Resolución GDI+ (`System.Drawing`):** fija `bmp.SetResolution(96f, 96f)` antes de dibujar texto en etiquetas/láminas para evitar que las fuentes escalen `200/96`; restaura `bmp.SetResolution(200f, 200f)` al guardar hojas finales A3.
- **HTML -> PDF con Edge/Chrome headless:** usa `@page { size: A3 landscape; margin: 4mm; }`, `.page` con `height`/`max-height` exactos (`288.5mm` para evitar páginas extra en blanco) y `min-height: 0` en contenedores `flex`/`grid`.
- **Verificación obligatoria:** antes de entregar resultados al usuario, ejecuta `scripts/Test-A3PrintBundle.ps1` e inspecciona visualmente (leyendo los archivos de imagen o PDF generados) las láminas clave y todas las páginas de las guías para confirmar cero solapamientos o recortes de texto.
