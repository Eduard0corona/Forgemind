# Software Factory · Plan técnico de la entrega A

**SPEC-001 v0.2 aprobada por el propietario el 20 de diciembre de 2026.** Registro de aprobación posterior a la emisión del borrador. Se conserva intacto [[SPEC-001-v0.2]] como línea base. La aprobación aplica a esa versión. Este plan propone su implementación. Las nuevas especificaciones generadas por la aplicación nacen en DRAFT.

**Objetivo de la demostración.** Registrar una idea, cerrar el navegador, regresar a ver el resultado simulado, responder una pregunta, comparar dos revisiones y descargar cualquiera de ellas para Obsidian.

## 1. Alcance y decisiones de diseño

A cubre 21 criterios. B repite A con un proveedor autorizado y agrega AC-010, AC-019 y AC-022 sobre cuota, consumo y resultado incierto. C agrega AC-014 y AC-026 sobre sincronización y conflictos de Git. No se necesitan credenciales de modelos ni recursos nuevos en Azure para probar A.

Propuesta técnica para A · React con TypeScript, ASP.NET Core 10, EF Core, SQL Server y proceso Worker .NET. Un monolito modular con API y Worker desplegables por separado. La tabla de ejecuciones actúa como cola durable para evitar que un fallo entre guardar la idea y publicar un mensaje deje solicitudes huérfanas. El destino previsto es Azure. La infraestructura se estima antes de provisionar.

| Proyecto | Responsabilidad |
|---|---|
| Factory.Domain | Reglas de revisión, estados e invariantes. Sin dependencias de infraestructura. |
| Factory.Application | Casos de uso y contratos IAnalysisProvider, IExecutionStore e IProjectContext. |
| Factory.Infrastructure | Persistencia SQL, migraciones, reclamación de trabajos y proveedor simulado determinista. |
| Factory.Api | Usuario autenticado, acceso por proyecto, validación HTTP y lectura del historial. |
| Factory.Worker | Tomar trabajo, recuperar el último paso durable, validar y completar. |
| factory-web | Captura, progreso, historial, conflictos, importación y exportación. |
| tests | xUnit para dominio, contratos e integración SQL. Playwright para el recorrido web. |

## 2. Persistencia e invariantes

| Tabla | Datos y restricciones principales |
|---|---|
| Projects | Id, OwnerId, Name. Identidad obtenida de la sesión. |
| Ideas | Id, ProjectId, CurrentRevisionId, RowVersion. Control de concurrencia por versión base. |
| IdeaRevisions | Id, IdeaId, Number, ParentId, Name, Body, Constraints, Decisions, Answers, CreatedUtc. Único por idea y número. Inmutable. |
| Executions | Id, OwnerId, ProjectId, IdeaId, RevisionId, IdempotencyKey, RequestSnapshot, TemplateVersion, Provider, TeamEnabled, Status, Reason, LeaseUntilUtc, LeaseToken. Clave única por propietario, proyecto, operación y clave de idempotencia. Incluir Operation en el índice y la tabla. |
| Attempts | ExecutionId, Number, Stage, Response, ValidationErrors y fecha. Único por ejecución y número. |
| Artifacts | Id, RevisionId, ExecutionId opcional, Markdown, Origin, DeclaredProvider, Verdict, Approval, CreatedUtc. Índice único filtrado para ExecutionId no nulo. |

Usar claves foráneas que garanticen pertenencia de idea, revisión y ejecución al mismo proyecto. Para contenido importado guardar la revisión explícita, origen IMPORTED y motor declarado sin comprobar. Para simulación mostrar SIMULATED de forma visible en pantalla y exportación.

El servidor fija versión de plantilla y contexto al aceptar una petición nueva. Una repetición compara los campos normalizados enviados por el cliente, incluyendo revisión, idea, motor y equipo. No resolver de nuevo la plantilla para identificar un duplicado. Si dos transacciones compiten, la perdedora relee la fila ganadora y compara el contenido. Autorizar antes de devolver el ID.

## 3. Contratos HTTP propuestos

| Operación | Resultado |
|---|---|
| POST /api/projects | 201 con projectId |
| POST /api/projects/{projectId}/ideas | 201 con ideaId y revisionId inicial. 400 si nombre o descripción quedan vacíos. |
| POST /api/ideas/{ideaId}/analyses | Cabecera Idempotency-Key UUID. Cuerpo con revisionId, provider y teamEnabled. 202 con executionId y Location al confirmar la transacción. 409 por reutilización incompatible. |
| GET /api/executions/{id} | 200 con estado, motivo, revisión y artifactId si está disponible. |
| POST /api/ideas/{ideaId}/revisions | baseRevisionId, contenido actualizado y respuestas. 201 con nueva revisión o 409 con revisión vigente. |
| GET /api/projects/{projectId}/ideas | Recuperar historial al iniciar sesión, sin depender de datos locales. |
| GET /api/ideas/{ideaId}/revisions | Revisiones y referencias a ejecuciones y documentos. |
| POST /api/ideas/{ideaId}/imports | revisionId, markdown y declaredProvider. Guardar como importación sin atribuir ejecución real. |
| GET /api/artifacts/{id} | Descargar Markdown de la revisión autorizada. |

Sin sesión devolver 401. Ante recurso fuera del proyecto autorizado devolver 404. El cliente conserva la misma clave al reintentar la misma solicitud. Dos pestañas con claves distintas representan solicitudes distintas.

## 4. Ejecución y recuperación

1. Confirmar QUEUED antes de responder. El cierre del navegador no cancela el trabajo.
2. El Worker reclama una fila atómicamente, con vencimiento y token de propiedad. Solo el titular vigente puede guardar avances. Un segundo Worker recupera trabajos vencidos desde la última etapa persistida.
3. En RUNNING invocar exclusivamente al simulador. Guardar su respuesta y transición a VALIDATING en una transacción. Si ya existe respuesta, reanudar validación.
4. Verificar los once títulos exactos de la spec aprobada, orden, unicidad, contenido y criterios. Ignorar títulos dentro de bloques de código. Permitir una sola corrección mediante RETRY_PENDING. Tras un segundo fallo registrar FAILED con errores concretos.
5. Confirmar artefacto y COMPLETED en la misma transacción. NO_GO es un posible dictamen válido. Conservar DRAFT. La revisión de calidad semántica sigue siendo humana.
6. En B, separar reintento seguro de resultado externo incierto. No trasladar a un proveedor real la política de repetir el simulador tras una interrupción.

## 5. Tareas en orden de ejecución

| ID | Depende de | Resultado verificable |
|---|---|---|
| A01 | — | Solución mínima, esquema inicial, API y registro durable. Prueba inicial de 400 y luego 202 con simulador detenido. |
| A02 | A01 | Restricciones SQL, pruebas concurrentes, acceso por propietario y política de herramientas fija. |
| A03 | A02 | Worker, proveedor simulado, recuperación de concesiones vencidas y persistencia atómica del resultado. |
| A04 | A03 | Cuatro casos de referencia y variación del equipo. Contrastar idea ambigua, conflictiva, inviable y bien definida. |
| A05 | A03 | Validador Markdown y corrección limitada. Compatible con la plantilla de once secciones de SPEC-001. |
| A06 | A02, A03 | Interfaz de captura, seguimiento, respuestas, historial inmutable y edición concurrente. |
| A07 | A04, A05, A06 | Importación, exportación, prueba completa tras cerrar el navegador y revisión independiente del cambio. |

## 6. Matriz de pruebas propuestas

Todas están pendientes de ejecución. Los escenarios de contenido prueban el contrato con ejemplos controlados. Su éxito no demuestra la calidad de un modelo real.

| Criterio | Tarea | Nivel | Prueba y evidencia esperada |
|---|---|---|---|
| AC-001 | A01 | Integración | Retener el simulador y comprobar 202, Location e ID consultable desde una segunda conexión antes de liberar la respuesta. |
| AC-002 | A01 | API | Probar nombre vacío, descripción vacía y espacios. Esperar 400, cero ejecuciones y cero llamadas. |
| AC-003 | A04 | Contrato | Usar una frase ambigua. Verificar que la inferencia de cliente objetivo figure en supuestos y nunca en hechos. |
| AC-004 | A04 | Contrato | Inyectar una recomendación incompatible con Azure. Conservar la decisión y señalar conflicto e impacto. |
| AC-005 | A04 | Contrato | Desactivar equipo y verificar crítica, punto ciego y alternativa más sencilla. |
| AC-006 | A04 | Contrato | Activar equipo y comprobar perspectivas de producto, arquitectura y QA con desacuerdo inducido. |
| AC-007 | A02 | SQL | Lanzar dos POST concurrentes con misma clave y carga. Exigir el mismo ID, una fila y un único trabajo. |
| AC-008 | A02 | SQL | Reutilizar la clave cambiando TeamEnabled. Esperar 409 y lectura sin cambios del original. |
| AC-009 | A05 | Integración | Omitir una sección. Probar corrección exitosa y segundo fallo. Nunca publicar el primer resultado inválido. |
| AC-011 | A03 | Integración | Interrumpir tras guardar respuesta y antes de validar. Reiniciar, validar desde el checkpoint y contar un artefacto y una llamada. |
| AC-012 | A06 | Web | Responder una pregunta, refinar y abrir ambas revisiones. Verificar que el primer documento conserve su contenido. |
| AC-013 | A02 | Integración | Sembrar un marcador privado en A. Desde B inspeccionar la entrada del simulador y denegar referencias cruzadas. |
| AC-015 | A04 | Contrato | Devolver NO_GO fundamentado. Comprobar ejecución completada, documento disponible y aprobación DRAFT. |
| AC-016 | A04 | Contrato | Introducir una cifra sin referencia. Verificar que aparezca como pendiente y no en hechos. |
| AC-017 | A02 | Integración | Enviar texto que intente habilitar herramientas. Comparar permisos y límites efectivos antes y después. |
| AC-018 | A06 | Web | Retrasar respuesta de v1 hasta que exista v2. Mostrar el resultado solo en el historial de v1. |
| AC-020 | A07 | Integración | Completar un análisis y verificar cero comandos de implementación, cambios en repositorios o trabajos de entrega. |
| AC-021 | A07 | Web | Cerrar el navegador después del 202, reabrir con el mismo usuario y descargar el Markdown con sus once secciones y revisión. |
| AC-023 | A06 | Web | Editar en dos pestañas con la misma base. El segundo guardado devuelve 409 y mantiene el texto local recuperable. |
| AC-024 | A07 | Web | Importar un texto declarando Claude Code. Exportar y comprobar origen IMPORTED y motor declarado sin verificar. |
| AC-025 | A05 | Unidad | Probar títulos vacíos, repetidos y desordenados, también dentro de cercas de código. Reportar la sección y bloquear COMPLETED. |

## 7. Cierre de la entrega

Cada tarea comienza con una prueba que falle por el comportamiento faltante. Conservar nombre de prueba, causa del fallo, resultado tras implementar y regresión tras refactorizar. Ejecutar carreras y reinicios contra SQL Server real de pruebas. Añadir una prueba de dos Workers donde el titular vencido intente escribir una respuesta tardía.

Antes de cerrar A, adjuntar resultados para los 21 criterios, dos Markdown exportados, evidencia de recuperación y hallazgos de revisión. Para la evaluación humana comparar tiempo activo, preguntas bloqueantes y omisiones con el proceso manual. La aprobación de la especificación queda registrada independientemente de los resultados futuros de estas pruebas.

