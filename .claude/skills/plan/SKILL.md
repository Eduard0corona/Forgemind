---
name: plan
description: Úsala cuando hay una spec validada en docs/specs/ y hay que convertirla en un plan técnico con tareas y trazabilidad, o cuando el propietario escribe /plan (PLAN-003, F2). Va después de /discovery y antes de /tasking.
---

# /plan · de una spec a un plan con tareas trazables

Convierte una spec de `docs/specs/` en un plan en `docs/plans/`. El plan es la entrada de `/tasking`, que crea un issue por tarea. **El plan no es una puerta humana** (PLAN-003 §5): no pregunta al propietario. Lo que nadie ha decidido queda como una decisión con su opción provisional y su alternativa, no como una pregunta.

El plan queda listo cuando `pwsh -NoProfile -File tests/plans/plans.Tests.ps1` pasa completa. La columna «Issue» la llena `/tasking`; hasta entonces, la suite falla solo en ese caso.

## Pasos

1. **Leer** la spec completa, PLAN-003 §5 a §7 (restricciones de la fábrica) y los planes que ya hay en `docs/` y `docs/plans/`.
2. **Decidir** la arquitectura con lo que fijan la spec y el propietario (stack, repositorio). Para cada decisión, registra la alternativa descartada y por qué.
3. **Partir en tareas.** Cada tarea cabe en un PR con TDD: un comportamiento o una pieza, no una capa completa del sistema. Ordénalas por dependencias.
4. **Trazar** cada criterio `AC-` de la spec hacia las tareas que lo implementan.
5. **Escribir** el plan con el contrato de abajo, en una rama a partir de `main`, y correr la suite.

## Contrato del plan

**Archivo:** `docs/plans/PLAN-NNN-tema.md`. `NNN` es el siguiente número después del más alto que exista en `docs/`, en `docs/plans/` y en los PRs abiertos (PLAN-001 a PLAN-003 ya existen).

**Encabezado,** antes de la primera sección: `# PLAN-NNN · Nombre` y una línea con la fecha absoluta y «Origen: /plan».

**Siete secciones de nivel 2,** con estos títulos y en este orden:

1. `## Origen y alcance`. Empieza con la línea `` Spec: `docs/specs/SPEC-NNN-tema.md` `` y la línea `Repositorio: owner/repo`. Después: qué cubre el plan (fase de la spec), qué deja fuera y por qué.
2. `## Decisiones`. Una subsección por decisión: `### D01 Título`, el texto de la decisión y una línea `Alternativas: …` con lo descartado y el motivo. Una decisión que depende del propietario lleva «Provisional» en el título y dice qué la cambiaría.
3. `## Arquitectura`. Componentes, modelo de datos y flujos principales, en el nivel que necesitan las tareas. Sin código.
4. `## Riesgos`. Una tabla `| ID | Riesgo | Mitigación |`, con filas `R01`, `R02`…, todas con mitigación.
5. `## Tareas`. Una tabla `| ID | Título | Criterios | Depende de | Terminada cuando | Issue |`:
   - `ID` es `T01`, `T02`…;
   - `Criterios` lista los `AC-NNN` de la spec que la tarea implementa, o la palabra `Habilitadora` si solo prepara el terreno (repositorio, CI);
   - `Depende de` lista IDs de tareas del plan, o `—`. No se permiten ciclos;
   - `Terminada cuando` es una condición verificable por una prueba o por la CI;
   - `Issue` queda en `—` hasta que `/tasking` la llene.
6. `## Trazabilidad`. Una tabla `| Criterio | Tareas |` con una fila por cada `AC-` de la spec. Las tareas de cada fila son exactamente las que citan ese criterio en «Tareas».
7. `## Revisión crítica`. Qué podría estar mal en el plan y qué alternativa más simple existe.

## Restricciones de la fábrica (PLAN-003)

- Las sesiones de la fábrica **no tienen acceso a Docker** (§7, puerta de producción). Ninguna prueba ni paso de la CI de las tareas puede necesitar contenedores. Usa bases de datos embebidas o en memoria para las pruebas.
- El despliegue es local mientras Q4 no cambie, y lo hace el propietario con `/deploy` (F5). Ninguna tarea despliega.
- Las credenciales y los secretos no van en el repositorio ni en los issues. Una tarea que necesite una credencial la recibe por configuración, y el valor lo pone el propietario.
- Lo que la spec marca como «Por validar» o excluido del MVP no se convierte en tarea.

## Errores comunes

| Error | Corrección |
|---|---|
| Poner preguntas al propietario en el plan | Una decisión provisional con su alternativa; el plan avanza solo |
| Tareas por capa («toda la persistencia») | Tareas por comportamiento, cada una con sus criterios y su prueba |
| Un criterio de la spec sin tarea, o una tarea sin criterio | La suite lo detecta; usa `Habilitadora` solo para el repositorio y la CI |
| Pruebas con Testcontainers o `docker compose` | La fábrica no tiene Docker: base embebida o en memoria |
| Llenar la columna «Issue» a mano | La llena `/tasking` con el enlace real |
