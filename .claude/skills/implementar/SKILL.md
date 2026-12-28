---
name: implementar
description: Úsala cuando hay un issue de tarea creado por /tasking en el repositorio de un proyecto de la fábrica y hay que llevarlo a un PR en verde, o cuando el propietario escribe /implementar con un issue (PLAN-003, F3). Va después de /tasking.
---

# /implementar · de un issue a un PR en verde

Lleva un issue de tarea a un PR listo para revisión: rama propia, TDD, CI en verde y hallazgos de la revisión atendidos. **No fusiona:** en F3 el merge lo hace el propietario (PLAN-003 §9).

El issue es la fuente: sus criterios, su condición «Terminada cuando» y sus notas del plan. Si el issue y el plan no coinciden, manda el plan que está en `main`, y se avisa en el PR.

## Antes de empezar

1. **Leer** el issue, el plan y la spec que enlaza su línea `Origen:`, y las decisiones y riesgos que cita en «Notas del plan».
2. **Comprobar las dependencias.** Cada issue de «Depende de» tiene que estar cerrado y su PR fusionado en `main`. Si no, se detiene y lo dice: no se implementa sobre trabajo sin fusionar.
3. **Preparar la rama** desde el `main` remoto actualizado, con un nombre `tNN-tema-corto`. Si la sesión trabaja varias tareas, usa un worktree por tarea:
   ```bash
   git -C /ruta/al/clon fetch origin main
   git -C /ruta/al/clon worktree add ../repo-tNN -b tNN-tema-corto origin/main
   ```

## TDD

1. **Prueba que falla primero.** Una prueba por cada criterio del issue y por cada parte de «Terminada cuando», con el ID del criterio en el nombre (por ejemplo, `AC004_desglose_con_comision`). Córrela y guarda la salida del fallo.

   Una tarea `Habilitadora` no tiene criterios: sus pruebas llevan el ID de la tarea (`T01_…`) y prueban lo que deja listo según las decisiones del plan que cita el issue. Por ejemplo, que la solución tiene las capas de la decisión de arquitectura y que cada capa depende solo de las de adentro. No crea nada que pida otra tarea, como paquetes o tablas.
2. **Código mínimo** para que pase, sin adelantar tareas de otros issues.
3. **Suite completa** del proyecto en verde, no solo las pruebas nuevas.

Las restricciones del plan siguen valiendo: sin Docker en pruebas ni en la CI, sin secretos en el repositorio y sin despliegue.

## PR

1. **Commit y push** de la rama. El mensaje dice la tarea y termina con `Refs #N`.
2. **PR en borrador** con `gh api` (la fábrica no usa `gh pr`). Si el proyecto tiene `.github/pull_request_template.md`, el cuerpo sigue sus encabezados. Si no, usa «Alcance», «Evidencia TDD» y «Antes del merge». En los dos casos lleva:
   - `Closes #N`;
   - los criterios cubiertos y el nombre de su prueba;
   - la evidencia TDD: la salida del fallo inicial y la de la suite en verde.

   Escribe el cuerpo en un archivo y pásalo con `-F body=@archivo`:
   ```bash
   gh api repos/OWNER/REPO/pulls -f title="TNN · Título" -f head=tNN-tema-corto -f base=main -F draft=true -F body=@/ruta/al/cuerpo.md --jq '.number'
   ```
3. **Esperar la CI** del último commit. Si queda en rojo, lee el log del job, encuentra la causa, corrígela con su prueba y vuelve a empujar. Después de tres intentos sin verde, se detiene y reporta qué falla y por qué.
4. **Listo para revisión** cuando la CI esté en verde. La API REST de GitHub no tiene un endpoint para esto: se usa la mutación de GraphQL con el `node_id` del PR.
   ```bash
   id=$(gh api repos/OWNER/REPO/pulls/N --jq .node_id)
   gh api graphql -f query='mutation($id: ID!) { markPullRequestReadyForReview(input: {pullRequestId: $id}) { pullRequest { isDraft } } }' -f id="$id"
   ```
   En una sesión de Claude Code en la nube, donde GraphQL está bloqueado, se usa el endpoint que da su proxy: `gh api -X POST repos/OWNER/REPO/pulls/N/ccr/ready_for_review`.
5. **Hallazgos de la revisión automática,** si el proyecto la tiene:
   - BLOCKER o MAJOR: se corrigen con su prueba, se responde en el hilo con el commit y se resuelve el hilo;
   - MINOR: se corrige si es pequeño y está dentro de la tarea; si no, se responde en el hilo por qué queda para después.

El PR queda terminado con la CI en verde, sin BLOCKER ni MAJOR abiertos. Entonces se reporta al propietario para que lo fusione.

## Rutas protegidas

Si la tarea necesita tocar `.github/workflows/`, `.claude/`, `.githooks/`, `CLAUDE.md`, `.mcp.json`, `CODEOWNERS` o la configuración de la revisión automática (por ejemplo, la tarea que crea la CI), el PR lo dice en su primera línea. Un PR así lo fusiona el propietario, aunque el proyecto ya tenga merge automático (PLAN-003 §5, condición 4).

## Errores comunes

| Error | Corrección |
|---|---|
| Implementar antes de escribir la prueba | La prueba primero, con la salida de su fallo en el PR |
| Empezar con una dependencia sin fusionar | Comprobar «Depende de» y detenerse si falta algo |
| Marcar el PR como listo con la CI en rojo | Primero la CI en verde en el último commit |
| Adelantar trabajo de otro issue | Solo lo que piden los criterios y «Terminada cuando» del issue |
| Fusionar el PR | En F3 fusiona el propietario |
