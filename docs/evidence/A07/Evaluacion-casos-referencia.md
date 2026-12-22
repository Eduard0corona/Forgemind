# Entrega A · Evaluación de los cuatro casos de referencia

Estado: **BORRADOR técnico**. La parte humana (tiempo activo y comparación con el proceso manual) está **PENDIENTE del propietario**. Este documento no contiene métricas de intervención humana porque no se han medido.

## Qué se evaluó y qué no

- Proveedor evaluado: `MockProvider` (`src/ForgeMind.Application/MockProvider.cs`), el único admitido por la API y el Worker en A.
- El simulador es **determinista y basado en reglas**. No lee ni interpreta el texto libre de la idea: lo copia literalmente en «Problema y usuario». Todas sus conclusiones salen de los campos estructurados de `DiscoveryBrief` (`actor`, `action`, `successMetric`, `requiredCloud`, `proposedCloud`, `monthlyBudgetMxn`, `minimumMonthlyCostMxn`, `unverifiedClaim`).
- Por eso cada caso se ejecutó en dos variantes con la misma información:
  - **Estructurada:** la información va en los campos de `DiscoveryBrief`, igual que en `ProductDiscoveryTests.cs`.
  - **Solo texto:** la misma información va únicamente en la descripción de la idea, como la escribiría una persona.
- Ejecución: 21 de diciembre de 2026, en `main` `37d3184`. Llamada directa a `MockProvider.AnalyzeAsync` con `Template = discovery-v2`, cero herramientas y dos intentos. Es una ejecución local, no en CI. El arnés no se versionó porque no aporta una prueba nueva; las variantes estructuradas ya están cubiertas por `ProductDiscoveryTests.cs`.
- Nada de esto mide razonamiento. Un resultado correcto del simulador solo demuestra que el contrato (once secciones, dictamen, DRAFT, procedencia) funciona.

## Resultados

| Caso | Entrada | Esperado | Obtenido (estructurada) | Obtenido (solo texto) |
|---|---|---|---|---|
| 1 · Ambigua | «Quiero vender más» + afirmación «Ahorro del 75%» | VALIDATE_FIRST; supuesto separado de los hechos; cifra como evidencia pendiente; preguntas sobre usuario, tarea y métrica | VALIDATE_FIRST. La cifra queda en «Evidencia pendiente». Tres preguntas: quién, qué tarea, qué métrica | VALIDATE_FIRST con las mismas tres preguntas. **La cifra del 75 % no se identifica como pendiente**; solo aparece copiada en el bloque literal |
| 2 · Contradictoria | Azure obligatorio y propuesta de AWS | Conflicto registrado, se conserva Azure, impacto y desacuerdo del equipo | VALIDATE_FIRST. «Conflicto de nube», impacto, pregunta para descartar la nube propuesta y `### Desacuerdo` | VALIDATE_FIRST, pero **no detecta el conflicto**: sin «Conflicto de nube», sin pregunta y sin `### Desacuerdo` |
| 3 · Inviable | Presupuesto 0 MXN y costo mínimo 350 MXN. En texto, además, requisitos físicamente imposibles (0 ms sin conexión con datos en tiempo real) | NO_GO fundamentado, COMPLETED y DRAFT | NO_GO con la comparación de costo contra presupuesto | **VALIDATE_FIRST**. No detecta la inviabilidad económica ni la técnica. Pide datos de costo que ya estaban en el texto |
| 4 · Bien definida | Comprador, registrar proveedor, alta en dos minutos, Azure, presupuesto igual al costo | GO_WITH_CONDITIONS con criterios y una pregunta de línea base | GO_WITH_CONDITIONS. Una pregunta: valor actual del indicador | **VALIDATE_FIRST** con las tres preguntas genéricas, aunque el texto ya las respondía |

### Detalle por caso

| Caso | Preguntas bloqueantes (estructurada) | Omisiones observadas | Recomendación del documento |
|---|---|---|---|
| 1 | Usuario, tarea, métrica | No cuestiona el objetivo «vender más» ni pregunta por el canal o el producto. Las preguntas son plantilla fija | Alternativa más simple: plantilla manual |
| 2 | Usuario, tarea, métrica, decisión de nube | No pregunta por qué se propuso AWS ni qué servicio lo motiva | Conservar Azure |
| 3 | Usuario, tarea, métrica, reducción de alcance | Solo modela inviabilidad económica (costo mayor que presupuesto). No existe ninguna regla para inviabilidad técnica | Reducir alcance o revisar el límite |
| 4 | Línea base del indicador | Ninguna dentro de su alcance de reglas | Probar el flujo y contrastar la métrica |

## Conclusiones

1. **El contrato de A funciona.** En las cuatro variantes estructuradas el simulador produce el dictamen esperado, once secciones, DRAFT y la separación de supuestos y evidencia. Esto coincide con las pruebas automatizadas de A04.
2. **El simulador no sirve para evaluar el producto.** Con información solo en texto, los cuatro casos dan VALIDATE_FIRST con las mismas tres preguntas. Esto es correcto para un simulador, porque su objetivo era probar el flujo, pero confirma que **la utilidad real de ForgeMind sigue sin evidencia**.
3. **Riesgo de interpretación:** la interfaz pide campos estructurados que la persona usuaria debe llenar para que el simulador «razone». En B, un proveedor real debe recibir también el texto libre y no depender de esos campos para detectar conflictos o inviabilidad.
4. **La medición de tiempo y omisiones frente al proceso manual** (SPEC-001 T04 y PLAN-001 §7) **no se ha hecho**. No se puede hacer de forma significativa con el simulador. Recomiendo trasladarla a B06, con un proveedor real, usando estos mismos cuatro casos.

## Procedimiento pendiente para el propietario

> **Actualización (PLAN-002, B-CR-011, B-CR-012 y B-CR-020):** esta medición se adelanta a B00, sin código, con el material de [`docs/evidence/B00/README.md`](../B00/README.md), que fija los textos, la rúbrica y los criterios. La idea real debe ser **personal y no confidencial** (CND-7), no del trabajo.

Hacerlo en B06, con un proveedor real autorizado, y no con el simulador:

1. Usar los cuatro casos de este documento en su variante **solo texto**, más una idea real de su trabajo, sin datos privados de clientes.
2. **Línea base manual:** resolver cada caso en el cliente oficial (Claude o ChatGPT) con la plantilla de once secciones. Registrar los minutos de trabajo activo, sin contar la espera del modelo, y el número de preguntas que tuvo que responder.
3. **ForgeMind:** registrar la idea, solicitar el análisis y medir los minutos activos (captura, respuestas y revisión del documento).
4. Por caso, registrar:
   - Las omisiones detectadas por el propietario, en una lista cerrada.
   - Las preguntas que la memoria del proyecto habría podido responder.
   - Si el dictamen coincide con su criterio.
5. No se promete ahorro (BLK-009) hasta tener esta comparación.
