# Flujo de trabajo de ForgeMind

1. Abrir una rama por funcionalidad a partir de main. Conservar el identificador de tarea en el PR.
2. Desarrollar con TDD. Registrar el fallo esperado antes de implementar, el resultado posterior y la regresión después de refactorizar.
3. Verificar que todos los trabajos de ForgeMind CI pasen para el último commit del PR. Si cambia el código, repetir la comprobación.
4. Solicitar revisión independiente de la implementación. Revisar el diff, la spec y las pruebas en un contexto separado. Documentar quién revisó y qué commit evaluó.
5. Corregir los hallazgos bloqueantes, añadir pruebas de regresión y confirmar su resolución antes de fusionar.
6. Esperar autorización explícita del propietario para fusionar cada PR. Confirmar el commit autorizado y detenerse si cambió. No activar auto-merge.

La CI automatiza la compilación y las pruebas. La revisión y la autorización se comprueban manualmente mientras no haya protección de rama configurada.

El workflow Claude Code Review revisa cada PR hacia main cuando se marca como listo y en cada push posterior. Funciona igual que en ChecadorDigital y TienditApp:

- Un revisor por área del diff: dominio y aplicación; infraestructura, API, Worker y base de datos; pruebas; documentación y lo demás.
- Los hallazgos llegan como comentarios en línea, más un comentario de resumen.
- El check `claude-review` queda en rojo si hay hallazgos BLOCKER, si la revisión quedó incompleta o si el PR sigue en borrador.

Complementa la revisión independiente del paso 4, no la sustituye. Requiere el secreto `CLAUDE_CODE_OAUTH_TOKEN` y la app de Claude para GitHub instalada en el repositorio. Un PR que modifica el propio workflow no se revisa automáticamente, porque la action solo corre cuando el workflow coincide con el de main.
