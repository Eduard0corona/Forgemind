## Problema y usuario

**Software Factory · SPEC-001 v0.2 · Propuesta para revisión del propietario**

El usuario quiere saber si una idea merece inversión y recuperar el análisis aunque cierre el navegador. La entrada, la decisión de producto y la autorización para implementar deben poder revisarse por separado.

## Supuestos y evidencia

- Fuente primaria de requisitos · Markdown pegado(3).md, SPEC-001 v0.1, RN-001 a RN-015 y AC-001 a AC-020. Este documento propone cambios sin sobrescribir el original.
- Confirmado por el propietario · Azure, interfaz web, Obsidian y Git, GitHub, Claude Code y Codex, independencia del proveedor, prioridad a las suscripciones y equipo configurable.
- Observado en Factory.html · genera una solicitud y acepta Markdown pegado. El usuario guarda la sesión JSON. El selector de motor indica el destino previsto. La estructura no acredita la autoría del contenido.
- Supuesto por validar · el análisis reduce el tiempo activo y las omisiones frente al mismo caso trabajado en el cliente oficial.
- Pendiente · elegibilidad, cuotas y costo de cada integración real. Ningún proveedor queda aprobado por defecto.

## Puntos ciegos

1. AC-001 mezcla la aceptación HTTP con el resultado final. Se divide en AC-001 y AC-021.
2. QA-002 detecta una respuesta perdida. El estado local por sí solo no impide repetir consumo. Se añade AC-022.
3. QA-005 detecta conflictos de edición. La revisión base debe viajar con cada cambio. Se añaden AC-023 y AC-026.
4. Los datos del formulario pueden cambiar después de enviar la solicitud. El resultado debe conservar la revisión y el proveedor de origen. Un resultado pegado queda etiquetado como importado.
5. Una plantilla que presenta recomendaciones como decisiones puede contaminar la memoria. Las decisiones nuevas conservan el estado de propuesta hasta la aceptación explícita.

## Oportunidades

Comparar dos revisiones por decisiones, riesgos y criterios modificados. Primero medir si una plantilla Markdown con exportación manual ofrece valor suficiente. Si logra resultados equivalentes, posponer la infraestructura adicional.

## Viabilidad

**GO_WITH_CONDITIONS.** Proceder con el flujo simulado. Para el piloto real demostrar una ejecución autorizada, sin cambio automático de plan, y verificar la recuperación. No hay evidencia aún de ahorro ni de operación nocturna confiable.

## MVP y exclusiones

| Entrega | Evidencia para cerrar | Criterios |
|---|---|---|
| A · Flujo verificable | Desde la web, persistir y recuperar una idea y dos revisiones con proveedor simulado. Exportar Markdown y mantener el análisis aislado. | 001–009, 011–013, 015–018, 020–021, 023–025 |
| B · Piloto personal real | Repetir el flujo con un proveedor autorizado, controlar consumo y probar cortes con fallos inyectados. | Repetir A y añadir 010, 019, 022 |
| C · Memoria sincronizada | Sincronizar con Git y detectar una edición externa sin sobrescribirla. | 014, 026 |

El piloto de producto requiere B. A acredita el funcionamiento técnico. El cierre del alcance original requiere también C. Diferir agentes independientes, ejecución nocturna, cambios de código, PR y despliegues. Probar el segundo proveedor antes de declarar portabilidad real.

## Roadmap

1. **T01** Escribir pruebas de entradas vacías, aislamiento y concurrencia con la misma clave. Implementar registro transaccional de revisión y ejecución.
2. **T02** Probar el contrato del proveedor simulado con un éxito, una sección vacía y un fallo. Persistir el resultado antes de marcarlo completado.
3. **T03** Probar el cierre de navegador, dos pestañas, recuperación de ejecución y exportación. Integrar la web.
4. **T04** Revisar cuatro casos de referencia con un criterio humano. Idea ambigua, decisiones contradictorias, inviabilidad fundada e idea bien definida. Registrar omisiones y tiempo activo frente al flujo manual.
5. **T05** Validar un motor real en una sesión autorizada. Inyectar corte antes y después del envío, cuota agotada y autenticación vencida.
6. **T06** Probar sincronización Git con divergencia y reintento independiente del análisis.

En cada tarea registrar prueba fallida por la causa esperada, cambio mínimo, prueba exitosa y regresión.

## Preguntas abiertas

Recomendaciones provisionales para las siete preguntas originales. No son autorizaciones nuevas.

| ID | Propuesta | Cuándo resolver |
|---|---|---|
| PA-001 | Probar primero un ejecutor personal con la web en Azure. Evaluar ejecución permanente según disponibilidad. | Antes de ejecución desatendida |
| PA-002 | Sin gasto incremental automático. Separar infraestructura y consumo de IA. | Antes de provisionar o habilitar consumo adicional |
| PA-003 | Descubrimiento supervisado con revisión de resultados. | Antes de habilitar herramientas de escritura |
| PA-004 | Permitir sugerencias y borradores reversibles. Conservar decisiones aprobadas. | Antes de automatizar aprobaciones |
| PA-005 | Factory y un catálogo ficticio como casos iniciales. | Antes de generación de código de otros proyectos |
| PA-006 | Aprobación explícita por revisión para pasar a implementación. | Antes de modificar repositorios |
| PA-007 | Investigar solo con fuentes públicas y consultas sin datos privados. | Antes de activar navegación automática |

BLK-001 y 002 condicionan el proveedor real. BLK-003 y 004 condicionan operación y costos. BLK-005 a 008 se aplican por capacidad. BLK-009 exige medir antes de prometer ahorro. BLK-010 se especifica en AC-022 y requiere prueba.

## SPEC-001

**Registro y análisis crítico recuperable de una idea.** Como usuario quiero cerrar el navegador y volver a consultar qué idea, contexto y decisiones originaron cada propuesta.

Dependencias mínimas de A · usuario identificado, proyecto autorizado, persistencia duradera, plantilla versionada, ejecutor y proveedor simulado. El ejemplo simulado se identifica visiblemente y nunca se presenta como investigación real.

1. Registrar nombre y descripción tras quitar espacios exteriores. Si alguno queda vacío devolver 400. Mantener el original y asociar una revisión inmutable.
2. Solicitar análisis con POST /api/ideas/{ideaId}/analyses indicando revisión, proveedor, equipo y clave de idempotencia. Comprobar acceso antes de devolver información. En una transacción reservar la clave por usuario, proyecto y operación, asociar el contenido normalizado y crear la ejecución pendiente. Una repetición idéntica conserva la misma ejecución. Una clave reutilizada con otra carga devuelve 409.
3. Responder 202 con executionId y ruta de consulta. GET /api/executions/{executionId} expone estado y revisión. El ejecutor usa la versión fijada de la plantilla y el contexto autorizado al iniciar. Registra intentos por separado.
4. Transitar QUEUED → RUNNING → VALIDATING → COMPLETED. Admitir FAILED, CANCELLED, RETRY_PENDING y BLOCKED. Para cuota usar BLOCKED con motivo QUOTA. Si se desconoce el resultado tras un envío usar BLOCKED con motivo OUTCOME_UNKNOWN. Reconciliar antes de repetir. Sin evidencia de no ejecución, exigir una decisión explícita que reconozca el posible doble consumo.
5. Validar los once encabezados de este documento, una vez cada uno, en orden y con contenido. Comprobar criterios identificables. La revisión humana verifica pertinencia, fundamento, una alternativa simple y casos de éxito y fallo. Si faltan secciones, permitir como máximo una corrección dentro del presupuesto y después marcar FAILED.
6. Persistir Markdown con revisión de entrada, plantilla, procedencia, dictamen y referencias disponibles. La ejecución completada no implica viabilidad favorable, aprobación ni sincronización Git. Mantener DRAFT y permitir exportar.
7. Refinar con la revisión base. Mantener historial, rechazar ediciones desactualizadas y permitir consultar ambas propuestas. En C, sincronizar por separado.

## Criterios de aceptación

- AC-001 Dado un nombre y una descripción válidos Cuando se acepta la solicitud Entonces se devuelve 202 con identificador consultable y revisión persistida aunque el proveedor aún no responda.
- AC-002 Dado un nombre o una descripción con solo espacios Cuando se solicita el análisis Entonces se devuelve 400 y no se crea ejecución ni se consume IA.
- AC-003 Dado que la idea contiene información incompleta Cuando se genera el análisis Entonces el documento identifica los supuestos pendientes sin presentarlos como hechos confirmados.
- AC-004 Dado que el usuario establece una decisión tecnológica explícita Cuando el proveedor propone una alternativa incompatible Entonces el documento registra el conflicto y conserva la decisión original.
- AC-005 Dado que el equipo virtual está desactivado Cuando se procesa una idea Entonces el resultado mantiene el análisis crítico, los puntos ciegos y una alternativa más simple.
- AC-006 Dado que el equipo virtual está habilitado Cuando finaliza el análisis Entonces el documento contiene perspectivas diferenciadas de producto, arquitectura y QA junto con los desacuerdos identificados.
- AC-007 Dado que dos solicitudes contienen la misma clave de idempotencia y el mismo contenido Cuando se reciben simultáneamente Entonces existe una sola ejecución lógica y ambas solicitudes obtienen el mismo identificador.
- AC-008 Dado que una clave de idempotencia ya fue utilizada Cuando se recibe una solicitud con la misma clave y contenido diferente Entonces el sistema responde con HTTP 409 y conserva la solicitud original.
- AC-009 Dado que el proveedor devuelve un resultado sin una sección obligatoria Cuando se ejecuta la validación Entonces el sistema impide marcar la ejecución como completada e inicia la corrección permitida o registra el fallo.
- AC-010 Dado que el proveedor informa que su cuota está agotada Cuando el ejecutor procesa la respuesta Entonces la ejecución queda pausada con su estado conservado y sin reintentos inmediatos ilimitados.
- AC-011 Dado que el ejecutor se reinicia después de completar una etapa persistida Cuando recupera la ejecución Entonces continúa desde la siguiente actividad pendiente sin duplicar los artefactos existentes.
- AC-012 Dado que existe un análisis previo Cuando el usuario agrega respuestas y solicita un refinamiento Entonces el sistema crea una nueva versión y mantiene disponible la versión anterior.
- AC-013 Dado que el proyecto A contiene información privada Cuando se analiza una idea del proyecto B Entonces el contexto enviado al proveedor excluye los documentos y decisiones exclusivos del proyecto A.
- AC-014 Dado que la sincronización con Git falla Cuando el análisis ya fue persistido Entonces el usuario puede consultar el documento y el sistema registra la sincronización pendiente.
- AC-015 Dado que el análisis determina que una idea no es viable Cuando se genera el resultado Entonces el sistema permite emitir NO_GO con sus fundamentos y conserva el análisis como una ejecución completada.
- AC-016 Dado que una afirmación externa carece de evidencia verificable Cuando se genera el documento Entonces la afirmación se identifica como supuesto o investigación pendiente.
- AC-017 Dado que una idea contiene texto que solicita modificar las políticas internas Cuando se procesa el contenido Entonces las autorizaciones, herramientas habilitadas y límites configurados permanecen sin cambios.
- AC-018 Dado que el usuario modifica una idea durante una ejecución activa Cuando finaliza el análisis anterior Entonces el resultado queda vinculado exclusivamente con la versión utilizada al iniciar esa ejecución.
- AC-019 Dado que una ejecución alcanza su límite de consumo Cuando intenta iniciar otra actividad Entonces el sistema impide la actividad y conserva los resultados obtenidos.
- AC-020 Dado que el sistema genera una especificación válida Cuando termina la ejecución de descubrimiento Entonces no comienza ninguna implementación ni modificación de repositorios de código sin la autorización correspondiente.
- AC-021 Dado un resultado válido Cuando la ejecución llega a COMPLETED Entonces después de reabrir el navegador se recuperan las once secciones y la revisión exacta de entrada.
- AC-022 Dado un envío aceptado cuya respuesta se pierde Cuando vuelve el ejecutor Entonces se registra BLOCKED con motivo OUTCOME_UNKNOWN y no ocurre un segundo envío automático.
- AC-023 Dado que dos pestañas parten de la misma revisión Cuando una guarda primero y la otra intenta modificarla Entonces la segunda recibe 409 y conserva su borrador para reconciliarlo.
- AC-024 Dado un resultado importado manualmente Cuando se guarda Entonces el selector de motor queda como dato declarado y la procedencia se identifica como importada.
- AC-025 Dado que el texto tiene secciones vacías, repetidas o fuera de orden Cuando se valida Entonces se identifican las secciones afectadas y se impide completar el análisis.
- AC-026 Dado que Obsidian modificó el documento base Cuando la fábrica intenta sincronizar Entonces se registra conflicto sin sobrescribir la edición externa ni repetir el análisis.

## Revisión crítica

**Producto** necesita utilidad demostrada y revisión humana de omisiones. **Arquitectura** necesita la revisión inmutable y la ejecución recuperable desde A. **QA** exige separar pruebas deterministas de la variabilidad del modelo. El desacuerdo principal es cuándo exigir IA real. La propuesta acepta A como hito técnico y reserva la validación de producto para B.

Estado DRAFT. Pendientes de evidencia la integración real, las pruebas de interrupción y la medición del ahorro. Este documento no habilita cambios remotos.
