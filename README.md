# TTRPG A3 Map Print Studio (`ttrpg-a3-map-print-plugin`)

Plugin nativo para **Antigravity** y suite de automatización en **PowerShell + C# (.NET `System.Drawing`) + Chromium Headless** para preparar, auditar, optimizar e imprimir lotes de mapas de rol (*D&D / Pathfinder / TTRPG*) en formato **A3 a escala física real 1:1 (`200 DPI`, 1 casilla = 25,4 mm = 1 pulgada)**.

## ¿Qué incluye este flujo completo?

```mermaid
flowchart LR
    S0["0. Ingesta y escala"] --> S6["6. Auditoria oscuridad 200g"]
    S6 --> S1["1. Cortes optimos (1-4 opc.) + Ajustes"]
    S1 --> S2["2. Empaquetado Multi-Mapa"]
    S2 --> S3["3. PDF Duplex A3 (0 conflictos)"]
    S3 --> S4["4. Indice Visual (1 pag A3)"]
    S3 --> S5["5. Guia de Montaje compacta"]
    S4 & S5 --> QA["QA Test-A3PrintBundle.ps1"]
```

1. **Ingesta, calibración de escala y tipos especiales (`a3-map-intake-scale`):** escanea originales en modo solo lectura, calibra `px/casilla` hacia `200 px/casilla`, detecta bordes muertos y clasifica mapas especiales (escala mixta `10ft/5ft`, hexagonales regionales o multi-nivel).
2. **Análisis dinámico de cortes y ajustes finos (`a3-map-cut-analysis`):** evalúa estrategias configuradas (estándar, vertical, filas/columnas desfasadas sin restricción de alineación, zonas/medallones), **deduplica cortes idénticos** mostrando entre **1 y 4 opciones únicas** (solo `A` si todos convergen), admite solicitar una **nueva sugerencia de corte** iterativa y aplica desplazamientos finos `±N` casillas o expansiones a A3 completo.
3. **Empaquetado Multi-Mapa (`a3-map-multimap-pack`):** detecta retales con espacio blanco aprovechable y combina piezas de **mapas distintos** (0° o rotadas 90°) en un mismo A3 con línea de corte gris, respaldo de hojas sustituidas y trazabilidad exacta en `MULTIMAP_PIECES.csv`.
4. **Auditoría de oscuridad para cartulina mate de 200 g (`a3-map-darkness-audit`):** analiza luminosidad media útil (`NWMean`) y percentiles oscuros (`<35`, `<55`, `<80`) por mapa y por hoja A3, identifica las 3 hojas de prueba ideales para la copistería y ofrece levantamiento suave de sombras sobre copias sin tocar los originales.
5. **PDF dúplex 1:1 sin conflictos (`a3-map-duplex-pdf`):** separa bloques puros Horizontales (`H+H`) y Verticales (`V+V`), resuelve secuencia sin repeticiones cara/dorso ni consecutivas, genera PDF `/DCTDecode` sin recompresión a `200 DPI` y fija `SECUENCIA_PDF.csv`.
6. **Índice visual rápido + Guía visual de montaje compacta (`a3-map-visual-index`, `a3-map-assembly-guide`):** genera automáticamente en **1 folio A3 (2 páginas)** para lotes pequeños o en **2 PDFs separados (1 pág. índice + 2+ págs. montaje)** para campañas grandes, leyendo `SECUENCIA_PDF.csv` sin alterar nunca el PDF de impresión.

## Requisitos en Windows

- **Windows PowerShell 5.1+** (incluido en Windows 10/11) y **.NET Framework `System.Drawing`**.
- **Microsoft Edge** o **Google Chrome** instalado (para convertir los HTML A3 vectoriales de índice y montaje a PDF).
- **Git** (`git --version`) si se va a clonar desde GitHub.

## Estructura del repositorio

- `plugin.json` — Manifiesto oficial del plugin de Antigravity.
- `rules/AGENTS.md` — Reglas permanentes (protección de originales, escala `1:1`, puertas de aprobación, inmutabilidad de secuencia y pitfalls técnicos).
- `skills/` — 8 skills modulares (`a3-map-pipeline` + 7 skills de fase).
- `scripts/` — 8 scripts PowerShell paramétricos sin rutas de campañas incrustadas.
- `schemas/` — Plantillas JSON (`project-config.example.json`, `multimap-plan.example.json`).
- `install-local.ps1` — Script para vincular o copiar el plugin en `%USERPROFILE%\.gemini\config\plugins\`.
- `LICENSE` — Licencia MIT.

## Instalación en Antigravity

Clona el repositorio y ejecuta el instalador local:

```powershell
git clone https://github.com/JaviRedBay/ttrpg-a3-map-print-plugin.git
cd ttrpg-a3-map-print-plugin
powershell -NoProfile -ExecutionPolicy Bypass -File .\install-local.ps1
```

Tras instalarlo, Antigravity cargará automáticamente las reglas y las 8 skills desde la siguiente conversación.

## Licencia

Distribuido bajo la licencia [MIT](LICENSE).
