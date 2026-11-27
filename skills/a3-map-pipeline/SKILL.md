---
name: a3-map-pipeline
description: >-
  Usa esta skill cuando el usuario pida preparar, cortar, auditar, optimizar o imprimir una carpeta completa de mapas TTRPG en formato A3 a escala real 1:1 (200 DPI) de principio a fin, orquestando todas las fases y puntos de aprobación humana.
---

# Orquestador Completo de Impresión A3 (1:1 · 200 DPI)

Coordina de principio a fin el pipeline de preparación de mapas para mesa garantizando escala física exacta (`1 casilla = 25,4 mm = 200 px`), protección estricta de originales, puertas de aprobación humana y coherencia mediante contratos únicos de datos (ver [data-contracts.md](./references/data-contracts.md)).

## Flujo de ejecución

1. **Paso 0 — Ingesta, calibración de escala y tipos especiales** (`a3-map-intake-scale`):
   - Ejecuta [Invoke-MapIntake.ps1](../../scripts/Invoke-MapIntake.ps1) en modo solo lectura sobre la carpeta origen.
   - Confirma `pxPerSquare`, mapas de escala mixta (`10ft/5ft`), mapas hexagonales/regionales (`HexFitA3`) y niveles/medallones independientes (`MultiLevel`).
2. **Paso 6A — Auditoría preventiva de oscuridad (cartulina 200 g)** (`a3-map-darkness-audit`):
   - Ejecuta [Invoke-DarknessAudit.ps1](../../scripts/Invoke-DarknessAudit.ps1) sobre los originales antes de cortar.
   - Si algún mapa aparece en `ALTO_RIESGO` o `REVISAR`, informa al usuario y pregunta si desea generar una **copia de trabajo aclarada** (`-ApplyLift -LiftOutputDir <copia>`) antes de pasar a cortes.
3. **Paso 1 — Análisis comparativo dinámico de cortes (1–4 opciones) y ajustes finos** (`a3-map-cut-analysis`):
   - Ejecuta [Invoke-CutAnalysis.ps1](../../scripts/Invoke-CutAnalysis.ps1) con `-Mode Preview -MaxOptions 4` para deduplicar criterios idénticos, generar láminas adaptativas (`1` a `4` opciones) e `INFORME_ANALISIS_CORTES.md`.
   - **Puerta de aprobación #1:** Espera a que el usuario elija opción (`A..D`), pida ajustes finos (`±N` casillas, expandir a A3 o descartar hojas muertas) o solicite una **nueva sugerencia de corte** (en cuyo caso se regenera solo ese mapa con `-MapNums`).
   - Actualiza `project-config.json` y ejecuta `Invoke-CutAnalysis.ps1 -Mode GenerateFinal` para crear las hojas A3 y `MANIFEST_HOJAS_A3.csv`.
4. **Paso 2 — Empaquetado Multi-Mapa de cortes parciales** (`a3-map-multimap-pack`):
   - Ejecuta [Invoke-MultiMapPack.ps1](../../scripts/Invoke-MultiMapPack.ps1) con `-Mode Propose`.
   - **Puerta de aprobación #2:** Muestra `PROPUESTA_MULTIMAPA.md` y espera aprobación explícita del usuario.
   - Ejecuta `Invoke-MultiMapPack.ps1 -Mode Apply` (genera `Mapas_Combinados_MultiMapa_A3`, respalda sustituidas en `_HOJAS_REEMPLAZADAS_BACKUP` y escribe `MULTIMAP_PIECES.csv`).
5. **Paso 6B — Re-chequeo de oscuridad por hoja A3 final**:
   - Ejecuta `Invoke-DarknessAudit.ps1 -Recurse` sobre la carpeta de trabajo para listar los 3 folios/hojas más densos recomendados como prueba física en la copistería.
6. **Paso 3 — PDF Dúplex A3 1:1 sin conflictos** (`a3-map-duplex-pdf`):
   - Ejecuta [Build-DuplexA3Pdf.ps1](../../scripts/Build-DuplexA3Pdf.ps1) para resolver bloques puros `H+H` y `V+V` con `0` conflictos cara/dorso y generar `MAPAS_A3_DOBLE_CARA.pdf`, `SECUENCIA_PDF_*P.csv` e `INDICE_PAGINAS_PDF_DOBLE_CARA.txt`.
7. **Pasos 4 y 5 — Índice visual rápido y guía visual de montaje** (`a3-map-visual-index`, `a3-map-assembly-guide`):
   - Ejecuta [Build-CompactGuides.ps1](../../scripts/Build-CompactGuides.ps1) leyendo `SECUENCIA_PDF_*P.csv` (**sin regenerar nunca el PDF dúplex**).
8. **QA final obligatorio**:
   - Ejecuta [Test-A3PrintBundle.ps1](../../scripts/Test-A3PrintBundle.ps1) y verifica visualmente con `read_file` todas las páginas de las guías generadas antes de entregar los enlaces `file:///` y las instrucciones de imprenta.
