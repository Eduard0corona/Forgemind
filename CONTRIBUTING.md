# Flujo de trabajo de ForgeMind

1. Abrir una rama por funcionalidad a partir de main. Conservar el identificador de tarea en el PR.
2. Desarrollar con TDD. Registrar el fallo esperado antes de implementar, el resultado posterior y la regresión después de refactorizar.
3. Verificar que todos los trabajos de ForgeMind CI pasen para el último commit del PR. Si cambia el código, repetir la comprobación.
4. Solicitar revisión independiente de la implementación. Revisar el diff, la spec y las pruebas en un contexto separado. Documentar quién revisó y qué commit evaluó.
5. Corregir los hallazgos bloqueantes, añadir pruebas de regresión y confirmar su resolución antes de fusionar.
6. Esperar autorización explícita del propietario para fusionar cada PR. Confirmar el commit autorizado y detenerse si cambió. No activar auto-merge.

La CI automatiza la compilación y las pruebas. La revisión y la autorización se comprueban manualmente mientras no haya protección de rama configurada.
