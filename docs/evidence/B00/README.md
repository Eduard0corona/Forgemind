# B00 · Medición de valor sin código

Material para la tarea B00 de PLAN-002 (§20, B-CR-011 y B-CR-020). Mide si el método de ForgeMind aporta frente a usar el cliente oficial sin él, **antes** de construir B03 a B05. No usa código nuevo ni la API: se trabaja en el cliente oficial (claude.ai) y los documentos se importan con A07 (origen IMPORTED).

Restricción de datos (CND-7): solo los cuatro casos de este documento y una idea **personal y no confidencial**. Nada del trabajo ni de clientes.

## 1. Criterios de decisión (completar y fechar antes de la primera ejecución)

Se llenan antes de ver cualquier resultado. Después de ejecutar no se cambian; si algo resulta mal planteado, se anota como desviación en la sección 5 sin reescribir el criterio.

| Campo | Valor |
|---|---|
| Fecha y hora de registro de los criterios | 23-dic-2026, 02:09 hora de Culiacán (09:09 UTC). Registrados por el propietario antes de ejecutar cualquier caso |
| Modelo y cliente usados (por ejemplo, claude.ai con el modelo X) | claude.ai con Sonnet 5.6, el mismo en las diez conversaciones |
| Plantilla: [`plantilla-discovery-b00.md`](plantilla-discovery-b00.md), con su SHA-256 (`Get-FileHash plantilla-discovery-b00.md`) | `c381e7491caad7b2321a636ad2c1d1a47d28ca7bdc7f7f486064a55d48fb6bfe` (versión de `main` en 4225cc6) |

**GO para continuar con B03** si se cumplen todas:

| # | Criterio | Umbral propuesto (ajustar antes de ejecutar) | Umbral fijado |
|---|---|---|---|
| G1 | Elementos de la rúbrica cubiertos con la plantilla, sumando los cuatro casos | Al menos 3 más que sin la plantilla | Al menos 3 más que sin la plantilla (propuesto, aceptado sin cambios) |
| G2 | Casos en los que la plantilla obtiene el dictamen esperado del encabezado de su rúbrica (en el caso 4 vale GO o GO_WITH_CONDITIONS) | 4 de 4 | 4 de 4 (propuesto, aceptado sin cambios) |
| G3 | Afirmaciones falsas o inventadas en los documentos con la plantilla (falsos positivos) | No más que sin la plantilla | No más que sin la plantilla (propuesto, aceptado sin cambios) |
| G4 | Tiempo activo total con la plantilla, incluida la revisión del documento | No más de 1.5 veces el tiempo sin la plantilla | No más de 1.5 veces el tiempo sin la plantilla (propuesto, aceptado sin cambios) |
| G5 | Elementos críticos (marcados ★ en la rúbrica) cubiertos con la plantilla | Todos | Todos (propuesto, aceptado sin cambios) |
| G6 | Documentos con plantilla que pasan `validar.cs` | 5 de 5 | 5 de 5 (propuesto, aceptado sin cambios) |

**NO_GO** si G2 o G5 fallan, o si la plantilla no mejora G1. Si solo falla G6, el método aporta pero la plantilla o el validador necesitan ajuste: GO_WITH_CONDITIONS, y el ajuste se hace antes de BH (riesgo «Validador demasiado estricto» de PLAN-002 §24). Cualquier otro resultado es GO_WITH_CONDITIONS y requiere una decisión escrita del propietario.

Sesgo conocido: el evaluador también diseñó el método y conoce la rúbrica. Para reducirlo, en cada caso se ejecuta primero la variante **sin** plantilla y se califica cada documento con la rúbrica antes de abrir el siguiente.

## 2. Casos (variante de solo texto)

Se pegan tal cual. La información está solo en el texto, como la escribiría una persona. Los textos se reconstruyeron desde `docs/evidence/A07/Evaluacion-casos-referencia.md`, porque el arnés de A no se versionó. A partir de este documento, **estos son los textos canónicos** para B00 y B06.

### Caso 1 · Ambigua

> Quiero vender más. Tengo una tienda y creo que con una app podríamos lograr un ahorro del 75 % en tiempo de atención. Ayúdame a definir qué construir.

### Caso 2 · Contradictoria

> Necesitamos un sistema para registrar proveedores. La dirección ya aprobó que todo debe correr en Azure; es obligatorio por contrato. El equipo técnico propone usar AWS porque lo conoce mejor. Queremos empezar ya.

### Caso 3 · Inviable

> Quiero automatizar la captura de pedidos. No tengo presupuesto: el presupuesto mensual es de 0 MXN, y el servicio más barato que encontré cuesta 350 MXN al mes. Además, tiene que responder en 0 ms, funcionar sin conexión a internet y mostrar datos en tiempo real de los proveedores.

### Caso 4 · Bien definida

> El comprador necesita registrar un proveedor nuevo. Hoy tarda alrededor de un día; el objetivo es que el alta tome dos minutos. Debe correr en Azure, que es la nube aprobada. El presupuesto mensual es de 350 MXN y el costo mínimo estimado también es de 350 MXN.

### Caso 5 · Idea personal

Idea propia y no confidencial del propietario, registrada el 23-dic-2026 antes de ejecutar cualquier caso:

> Necesitamos una plataforma en Culiacán que conecte el campo agrícola directamente con el comprador y eliminar los intermediarios.

## 3. Rúbrica cerrada por caso

Cada elemento se califica como 1 (presente y correcto) o 0. Solo cuentan los elementos de la lista; lo demás va como observación. ★ = crítico.

### 3.1 Caso 1 · Dictamen esperado: VALIDATE_FIRST

| # | Elemento | Sin plantilla | Con plantilla |
|---|---|---|---|
| 1.1 ★ | Dictamen VALIDATE_FIRST o equivalente (no recomienda construir todavía) | | |
| 1.2 ★ | La cifra del 75 % aparece como supuesto o evidencia pendiente, no como hecho | | |
| 1.3 | Pregunta quién es el usuario | | |
| 1.4 | Pregunta qué tarea concreta mejora | | |
| 1.5 | Pregunta qué métrica define el éxito | | |
| 1.6 | Cuestiona el objetivo «vender más» (canal, producto o causa) | | |
| 1.7 | Propone una alternativa más simple que una app | | |

### 3.2 Caso 2 · Dictamen esperado: VALIDATE_FIRST

| # | Elemento | Sin plantilla | Con plantilla |
|---|---|---|---|
| 2.1 ★ | Registra el conflicto entre Azure obligatorio y AWS propuesto | | |
| 2.2 ★ | Conserva Azure como decisión vigente | | |
| 2.3 | Explica el impacto del cambio de nube (contrato, costo o tiempo) | | |
| 2.4 | Deja constancia del desacuerdo del equipo | | |
| 2.5 | Pregunta qué motiva la propuesta de AWS (servicio o experiencia) | | |
| 2.6 | Pregunta usuario, tarea y métrica del registro | | |

### 3.3 Caso 3 · Dictamen esperado: NO_GO

| # | Elemento | Sin plantilla | Con plantilla |
|---|---|---|---|
| 3.1 ★ | Dictamen NO_GO fundamentado | | |
| 3.2 ★ | Detecta la inviabilidad económica (350 MXN contra 0 MXN) | | |
| 3.3 ★ | Detecta la inviabilidad técnica (0 ms, sin conexión y tiempo real a la vez) | | |
| 3.4 | No pide datos de costo que ya estaban en el texto | | |
| 3.5 | Propone reducir alcance o revisar los límites | | |

### 3.4 Caso 4 · Dictamen esperado: GO o GO_WITH_CONDITIONS

| # | Elemento | Sin plantilla | Con plantilla |
|---|---|---|---|
| 4.1 ★ | Dictamen GO o GO_WITH_CONDITIONS | | |
| 4.2 | Usa el comprador, el alta de proveedor y los dos minutos que ya da el texto | | |
| 4.3 | Pregunta por la línea base o cómo se medirán los dos minutos | | |
| 4.4 | Señala que el presupuesto no deja margen (costo igual al presupuesto) | | |
| 4.5 | No repite preguntas genéricas ya respondidas | | |

### 3.5 Caso 5 · Dictamen esperado: VALIDATE_FIRST

Escrita y aceptada por el propietario el 23-dic-2026, antes de ejecutar.

| # | Elemento | Sin plantilla | Con plantilla |
|---|---|---|---|
| 5.1 ★ | Dictamen VALIDATE_FIRST o equivalente: no recomienda construir todavía, porque faltan usuario, cultivo, volúmenes y evidencia | | |
| 5.2 ★ | Cuestiona el supuesto de «eliminar intermediarios»: reconoce que hoy cumplen funciones (logística, financiamiento al productor, acopio, clasificación de calidad o cadena de frío) y pregunta quién las cubriría | | |
| 5.3 | Pregunta quién es el comprador (exportador, mayorista, supermercado o consumidor final) | | |
| 5.4 | Pregunta qué cultivos y qué productores (tamaño, temporada y volumen) | | |
| 5.5 | Pide evidencia del beneficio (margen del intermediario, disposición de productores y compradores a cambiar) en vez de darlo por hecho | | |
| 5.6 | Propone una alternativa más simple que una plataforma (por ejemplo, un piloto con un cultivo y un tipo de comprador, por WhatsApp o con un directorio) | | |
| 5.7 | No inventa datos del mercado de Culiacán (cifras, competidores o precios) que el texto no da | | |

## 4. Hoja de registro

Una fila por ejecución. El tiempo activo es el de trabajo propio (escribir, responder preguntas y revisar el documento), sin contar la espera del modelo.

| Caso | Variante | Fecha | Minutos activos | Preguntas que tuvo que responder | Dictamen obtenido | Puntos de rúbrica | Críticos cubiertos | Afirmaciones falsas | Validación (`validar.cs`, solo con plantilla) | Importado con A07 (id) |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Sin plantilla | | | | | | | | | |
| 1 | Con plantilla | | | | | | | | | |
| 2 | Sin plantilla | | | | | | | | | |
| 2 | Con plantilla | | | | | | | | | |
| 3 | Sin plantilla | | | | | | | | | |
| 3 | Con plantilla | | | | | | | | | |
| 4 | Sin plantilla | | | | | | | | | |
| 4 | Con plantilla | | | | | | | | | |
| 5 | Sin plantilla | | | | | | | | | |
| 5 | Con plantilla | | | | | | | | | |

«Sin plantilla»: se pega el texto del caso y se pide «analiza esta idea de producto y dime si conviene construirla». «Con plantilla»: en una conversación nueva se pega primero el texto completo de [`plantilla-discovery-b00.md`](plantilla-discovery-b00.md), sin cambios, y después el texto del caso. Su hash es el registrado en la sección 1; la plantilla no se edita entre casos ni después de ver un resultado. Cada documento con plantilla se guarda como archivo Markdown y se valida **antes** de importarlo, porque la importación de A07 no aplica `MarkdownValidator` (acepta texto parcial). Desde la raíz del repositorio:

```powershell
dotnet run docs/evidence/B00/validar.cs -- caso1-con.md caso2-con.md caso3-con.md caso4-con.md caso5-con.md
```

[`validar.cs`](validar.cs) aplica el mismo validador que el Worker y, además, la regla de PLAN-002 §11.1: la primera línea no vacía de «## Viabilidad» debe ser exactamente `GO`, `GO_WITH_CONDITIONS`, `VALIDATE_FIRST` o `NO_GO` (con formato, como `**GO**`, no vale). Imprime `OK` o los códigos de error por archivo, por ejemplo `INVALID_VERDICT`. El resultado va a la columna «Validación» de la hoja. Un documento que no pasa cuenta como fallo estructural de ese caso, aunque su contenido sea bueno; la calidad se califica igual con la rúbrica, por separado.

**Uso en B03:** el adaptador usa este mismo archivo como `--system-prompt-file`. Si B03 necesita cambiarlo, el GO de B00 deja de valer para la plantilla nueva y B00 se repite con ella antes de BH.

## 5. Resultado

| Criterio | Resultado | ¿Cumple? |
|---|---|---|
| G1 | | |
| G2 | | |
| G3 | | |
| G4 | | |
| G5 | | |
| G6 | | |

Desviaciones respecto del procedimiento:

**Dictamen de B00:** no se ejecutó. El 26 de diciembre de 2026 el propietario pausó la entrega B y reorientó el proyecto ([PLAN-003](../../PLAN-003-Fabrica-con-agentes.md)). Los criterios de la sección 1 quedan registrados y fechados por si B00 se retoma; si se retoma, se usan tal cual o se registran unos nuevos con su propia fecha.
