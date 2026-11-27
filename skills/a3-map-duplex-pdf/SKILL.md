---
name: a3-map-duplex-pdf
description: >-
  Usa esta skill en el Paso 3 cuando las hojas A3 finales estén listas para ordenarlas en folios puros horizontales/verticales sin conflictos cara/dorso ni páginas consecutivas del mismo mapa y generar el PDF A3 de impresión sin recompresión a 200 DPI.
---

# Paso 3 — PDF Dúplex A3 1:1 Sin Conflictos

Secuencia todas las hojas activas en un único PDF listo para imprenta evitando que dos caras de un mismo mapa coincidan en un folio físico o en páginas contiguas.

## Garantías de salida
1. **0 conflictos cara/dorso** ni páginas consecutivas del mismo mapa (incluyendo hojas Multi-Mapa con múltiples mapas fuente).
2. **Separación pura de orientación:** Bloque Horizontal (`H+H`) seguido de Bloque Vertical (`V+V`), avisando si ambos bloques impares generan un único folio mixto en la transición.
3. **Flujo JPEG `/DCTDecode` sin recompresión** a `200 DPI` exactos (`MediaBox` `1190.52×841.68` o `841.68×1190.52` pt).
4. Genera `SECUENCIA_PDF_<N>P.csv` e `INDICE_PAGINAS_PDF_DOBLE_CARA.txt`.

## Procedimiento

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Build-DuplexA3Pdf.ps1" `
  -WorkDir "<carpeta_salida>" `
  -OutPdfName "MAPAS_A3_DOBLE_CARA.pdf" `
  -AnchorLastFileName "<opcional_hoja_final.jpg>"
```

## Verificación
- Confirma `0` conflictos cara/dorso, `0` consecutivos y comprueba el PDF resultante con [Test-A3PrintBundle.ps1](../../scripts/Test-A3PrintBundle.ps1).
- Indica siempre al usuario imprimir a **A3, escala 100 % / Tamaño real (sin Ajustar a página)** y en dos bloques (`H` borde largo / `V` borde largo o giro automático).
