# SIMULATED · DRAFT

Revisión bdb9785d-3045-41a8-b75e-8982fafa0902

## Problema y usuario

Idea declarada por el usuario

    Pedidos
    Registrar pedidos

Respuestas del usuario

    Piloto con ventas

El perfil del usuario está pendiente de confirmar.

## Supuestos y evidencia

Supuesto por validar · el primer cliente podría ser quien realiza la tarea manualmente.

Decisión vigente sobre la nube

    Azure

Simulación basada solo en los datos declarados. Sin investigación externa.

## Puntos ciegos

Sin indicador de éxito, el piloto podría terminar sin una conclusión.

Faltan datos para comparar el costo mínimo con el presupuesto mensual.

Falta medir cuánto trabajo manual genera corregir una captura incompleta.

## Oportunidades

Registrar los motivos de rechazo en el piloto y priorizar la corrección que más retrabajo evite.

## Viabilidad

VALIDATE_FIRST

Resolver la información faltante o el conflicto antes de planificar.

## MVP y exclusiones

Piloto propuesto de una sola tarea. Dejar integraciones y automatización masiva fuera del piloto.

## Roadmap

1. Resolver restricciones y registrar la línea base.
2. Tras la aprobación, ejecutar el piloto.
3. Comparar resultados y decidir si se amplía.

## Preguntas abiertas

¿Quién ejecutará la tarea en el primer piloto?

¿Qué tarea concreta debe terminar esa persona?

¿Qué resultado medible justificaría continuar?

## SPEC-001

Historia propuesta para revisión

    Como [usuario pendiente] quiero [tarea pendiente] para evaluar [indicador pendiente].

Con datos completos, registrar el resultado de la tarea. Ante datos faltantes, pedir corrección. Depende de habilitar un caso de prueba autorizado.

## Criterios de aceptación

- AC-001 Dado un caso completo Cuando el usuario termina la tarea Entonces queda un resultado asociado al caso.
- AC-002 Dado un caso incompleto Cuando intenta terminar la tarea Entonces se indican los campos pendientes sin registrar un éxito.

## Revisión crítica

Alternativa más simple · ensayar primero con una plantilla manual. Si logra el mismo resultado con menor esfuerzo, aplazar el desarrollo.

### Producto

Validar el beneficio con el primer usuario antes de ampliar.

### Arquitectura

Aislar el flujo sin añadir servicios hasta medir su necesidad.

### QA

Repetir un caso válido y uno incompleto. Verificar que el segundo no infle la métrica.

