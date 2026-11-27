---
name: a3-map-darkness-audit
description: >-
  Usa esta skill en el Paso 6 cuando el usuario quiera comprobar si los mapas o hojas A3 tienen zonas demasiado oscuras para imprimir en cartulina mate de 200 g, comparar lotes o aclarar copias de trabajo de forma segura sin tocar originales.
---

# Paso 6 — Auditoría de Oscuridad para Cartulina Mate (200 g)

Detecta de forma objetiva qué mapas u hojas corren riesgo de empastarse en cartulina mate absorbente (`200 g` o similar) y permite elegir hojas de prueba o generar copias aclaradas. Consulta [print-thresholds.md](./references/print-thresholds.md) para la calibración exacta.

## Procedimiento

1. **Auditar carpeta de originales o lote final A3 (solo lectura):**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-DarknessAudit.ps1" `
     -InputDir "<carpeta_a_auditar>" -Recurse `
     -CsvOut "<carpeta_salida>\AUDITORIA_OSCURIDAD.csv" `
     -MarkdownOut "<carpeta_salida>\INFORME_OSCURIDAD_200G.md"
   ```
2. **Interpretar métricas y diagnosticar al usuario:**
   - Explica `MediaUtil` (luminosidad media excluyendo márgenes blancos `RGB >= 245`), `P25` y `% < 55`.
   - Señala si hay mapas en `ALTO_RIESGO` (`MediaUtil < 70` o `%<55 > 40%`), `REVISAR` (`70–104` o `20–40%`) u `OPTIMO` (`>= 105` y `<= 20%`).
   - Indica siempre las **3 hojas más densas/oscuras** para llevar como prueba física rápida a la copistería.
3. **Aclarado opcional (SOLO tras confirmación del usuario):**
   - Nunca sobrescribas los originales. Usa `-ApplyLift` hacia una carpeta nueva (`-LiftOutputDir`):
     ```powershell
     powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Invoke-DarknessAudit.ps1" `
       -InputDir "<carpeta_origen>" -Recurse -ApplyLift `
       -LiftOutputDir "<carpeta_copia_aclarada>" -Gamma 1.18 -ShadowLift 16 -RiskOnly
     ```
   - Inspecciona con `read_file` una copia aclarada frente a su original para verificar que las sombras ganaron detalle sin lavar la cuadrícula ni el papel blanco.
