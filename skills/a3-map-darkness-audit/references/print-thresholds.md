# Umbrales Calibrados de Oscuridad para Cartulina Mate 200 g

Calibración empírica obtenida comparando impresiones reales problemáticas en cartulina de `200 g` (*Phandelver VTT* en tonos oscuros) frente a mapas diseñados para imprenta (*Tumba de la Aniquilación*):

| Nivel de Riesgo | Media Útil (`NWMean`, 0–255) | Píxeles muy oscuros (`% < 55`) | Comportamiento en cartulina 200 g | Acción recomendada |
|---|---:|---:|---|---|
| **OPTIMO** | `>= 105` | `<= 20 %` | Suelos claros/pergamino y líneas negras nítidas (ej. *Tumba*: media `139,1`, `%<55 = 9,9%`). | Imprimir tal cual (`100 %`), basta sacar 1 folio de prueba de la hoja más densa. |
| **REVISAR** | `70 – 104` | `20 % – 40 %` | Mazmorras sombrías donde parte de la cuadrícula puede apagarse según el perfil del tóner/tinta. | Sacar prueba física de los top 2–3 folios más oscuros; aplicar lift suave (`Gamma 1.12`, `ShadowLift 10`) si se empasta. |
| **ALTO_RIESGO** | `< 70` | `> 40 %` | Grandes manchas `RGB 0–45` que en cartulina absorbente forman grises/negros planos (ej. *Phandelver*: media `53,0`, `%<55 = 57,6%`). | **Recomendado aplicar levantamiento de sombras** en copia (`Gamma 1.18–1.25`, `ShadowLift 16–24`) antes de cortar/generar PDF. |

> [!NOTE]
> El cálculo excluye píxeles blanco puro/casi blanco (`R,G,B >= 245`) para que los márgenes de recorte no falseen al alza la luminosidad real del dibujo jugable.
