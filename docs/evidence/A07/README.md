# Entrega A · Evidencia local de A07

La primera ejecución local del 21 de diciembre de 2026 en `a4a803b` cubrió 72 pruebas .NET en Release y el flujo de Chrome con API, Worker y SQLite. Los documentos sintéticos de esta carpeta corresponden a esa ejecución.

Tras las correcciones CR-016 a CR-020, la [CI de ccf7a23](https://github.com/Eduard0corona/Forgemind/actions/runs/50775425674) registró 75/75 en SQLite, 75/75 en SQL Server LocalDB y éxito en React y Chrome. Codex y [Opus](https://github.com/Eduard0corona/Forgemind/actions/runs/50775425390) revisaron ese commit sin bloqueos ni hallazgos mayores. Las tres observaciones menores motivaron la actualización de esta evidencia, la sincronización de las inserciones concurrentes y la comparación del esquema de Artifacts. El [PR #12](https://github.com/Eduard0corona/Forgemind/pull/12) registra la validación de los cambios posteriores.

## Recuperación y exportaciones

El navegador recibió 202, mostró la ejecución en cola y se cerró por completo. Otro proceso de Chrome inició sesión como el mismo propietario, recuperó la cola y guardó una segunda revisión antes de arrancar el Worker. La respuesta tardía apareció solo en v1. Se descargaron dos archivos UTF-8 y se conservaron sus bytes con nombres descriptivos.

| Documento | Revisión de entrada | Comprobación |
| --- | --- | --- |
| [Pedidos-v1.md](Pedidos-v1.md) | 484e02e3-787a-4467-87fa-b0b7299f4ceb | Once secciones, sin la respuesta posterior |
| [Pedidos-v2.md](Pedidos-v2.md) | bdb9785d-3045-41a8-b75e-8982fafa0902 | Once secciones, incluye la respuesta «Piloto con ventas» |

También se pegó texto con motor declarado Claude Code en v1 y se adjuntó un archivo .md con motor declarado Codex en v2. La prueba comprobó la procedencia sin verificar, la asociación por revisión y la conservación de los enlaces de Obsidian. No se abrió una bóveda real. Los datos son sintéticos.

## Cobertura por criterio

Los nombres se refieren a pruebas en tests/ForgeMind.Tests y al flujo factory-web/tests/history.mjs. La cobertura técnica no reemplaza la evaluación humana de calidad de la propuesta.

| Criterio | Evidencia local | Resultado |
| --- | --- | --- |
| AC-001 | AC001_AcceptAndRecoverWithoutWorker | 202 y consulta recuperable |
| AC-002 | AC002_RejectBlankInput | Datos vacíos rechazados |
| AC-003 | AmbiguousIdeaSeparatesAssumptionsAndUnverifiedFigures | Supuesto separado |
| AC-004 | ApprovedAzureWinsOverIncompatibleProposal | Se conserva Azure |
| AC-005 | TeamSwitchChangesPerspectivesWithoutChangingVerdictOrDecision | Alternativa sin equipo |
| AC-006 | ApprovedAzureWinsOverIncompatibleProposal | Perspectivas y desacuerdo |
| AC-007 | ConcurrentRequestsShareOneQueueEntry | Un único trabajo |
| AC-008 | ChangedPayloadConflictsAndPreservesWinner | 409 al variar la solicitud |
| AC-009 | AC009_InvalidMarkdownGetsOneCorrection | Corrección o fallo definitivo |
| AC-011 | AC011_RestartFromStoredResponseDoesNotRepeatCall | Una sola invocación |
| AC-012 | history.mjs | Documento previo intacto |
| AC-013 | QueuedInputContainsOnlyAuthorizedTextAndFixedPolicy | Contexto aislado |
| AC-015 | UnaffordableMinimumCompletesWithNoGo | NO_GO en borrador |
| AC-016 | AmbiguousIdeaSeparatesAssumptionsAndUnverifiedFigures | Evidencia pendiente |
| AC-017 | QueuedInputContainsOnlyAuthorizedTextAndFixedPolicy | Herramientas y presupuesto fijos |
| AC-018 | history.mjs | Resultado tardío vinculado a v1 |
| AC-020 | AC020_DiscoveryStopsAtDraftWithoutFollowUpWork | Sin herramientas ni trabajos posteriores |
| AC-021 | history.mjs | Reapertura tras 202 y descarga de v1 |
| AC-023 | history.mjs | Conflicto y borrador preservado |
| AC-024 | history.mjs y ArtifactTests.cs | Importación sin ejecución y descarga autorizada |
| AC-025 | MarkdownValidatorTests y MarkdownPublicationTests | Estructura inválida bloqueada |

Para reproducir, seguir el README raíz en una base nueva. Los UUID de las siguientes ejecuciones serán distintos. La evaluación de ahorro de tiempo y omisiones con una idea real sigue pendiente.
