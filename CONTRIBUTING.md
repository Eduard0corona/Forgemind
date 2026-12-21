# Flujo de trabajo de ForgeMind

1. Abrir una rama por funcionalidad a partir de main. Conservar el identificador de tarea en el PR.
2. Desarrollar con TDD. Registrar el fallo esperado antes de implementar, el resultado posterior y la regresión después de refactorizar.
3. Verificar que todos los trabajos de ForgeMind CI pasen para el último commit del PR. Si cambia el código, repetir la comprobación.
4. Solicitar revisión independiente de la implementación. Revisar el diff, la spec y las pruebas en un contexto separado. Documentar quién revisó y qué commit evaluó.
5. Corregir los hallazgos bloqueantes, añadir pruebas de regresión y confirmar su resolución antes de fusionar.
6. Esperar autorización explícita del propietario para fusionar cada PR. Confirmar el commit autorizado y detenerse si cambió. No activar auto-merge.

La CI automatiza la compilación y las pruebas. La revisión y la autorización se comprueban manualmente mientras no haya protección de rama configurada.

El workflow Claude Code Review revisa cada PR hacia main que no esté en borrador: al abrirlo o reabrirlo, al marcarlo como listo y en cada push posterior. Sigue el diseño de ChecadorDigital y TienditApp, y de ChecadorDigital toma el check en rojo para los borradores:

- Usa Sonnet por defecto. La etiqueta `review-profundo` cambia a Opus: al ponerla, la revisión corre de nuevo, y mientras siga puesta cada push se revisa con Opus. El resumen indica qué modelo revisó. Volver a ejecutar un run anterior conserva el modelo con el que se lanzó; para cambiarlo, poner la etiqueta o hacer push. Las demás etiquetas no revisan nada: el check repite el último veredicto del mismo commit, o queda en rojo si el PR está en borrador.
- Un revisor por área del diff: dominio y aplicación; infraestructura, API, Worker y base de datos; pruebas; interfaz web (`factory-web`); documentación y lo demás.
- Los hallazgos llegan como comentarios en línea, más un comentario de resumen.
- El check `claude-review` queda en rojo si hay hallazgos BLOCKER, si la revisión quedó incompleta o si el PR sigue en borrador.

Esta revisión cuenta como la revisión independiente del paso 4: corre en un contexto separado, revisa el diff contra la spec y las pruebas, y queda registrada en el PR con el commit evaluado en el comentario de resumen. La compilación y las pruebas siguen a cargo de la CI (paso 3). Si el resumen dice que Claude no corrió (por ejemplo, en un PR que modifica este workflow) o que la revisión quedó incompleta, se necesita otra revisión independiente: una persona o un agente en un contexto aparte, que reciba solo el PR, el repositorio y la spec, y documente el commit que evaluó.

Requiere el secreto `CLAUDE_CODE_OAUTH_TOKEN` y la app de Claude para GitHub instalada en el repositorio. Un PR que modifica el propio workflow no se revisa automáticamente, porque la action solo corre cuando el workflow coincide con el de main.
