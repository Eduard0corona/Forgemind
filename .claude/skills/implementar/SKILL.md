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
   git -C /ruta/al/clon worktree add --no-track ../repo-tNN -b tNN-tema-corto origin/main
   ```

## TDD

1. **Prueba que falla primero.** Una prueba por cada criterio del issue y por cada parte de «Terminada cuando», con el ID del criterio en el nombre (por ejemplo, `AC004_desglose_con_comision`). Córrela y guarda la salida del fallo.

   Una tarea `Habilitadora` no tiene criterios: sus pruebas llevan el ID de la tarea (`T01_…`) y prueban lo que deja listo según las decisiones del plan que cita el issue. Por ejemplo, que la solución tiene las capas de la decisión de arquitectura y que cada capa depende solo de las de adentro. No crea nada que pida otra tarea, como paquetes o tablas.
2. **Código mínimo** para que pase, sin adelantar tareas de otros issues.
3. **Suite completa** del proyecto en verde, no solo las pruebas nuevas.

Las restricciones del plan siguen valiendo: sin Docker en pruebas ni en la CI, sin secretos en el repositorio y sin despliegue.

## PR

1. **Commit y push** de la rama, siempre nombrándola. El mensaje dice la tarea y termina con `Refs #N`:
   ```bash
   git push -u origin tNN-tema-corto
   ```
   Nunca `git push` a secas ni a `main`: en un proyecto nuevo todavía no hay hook ni ruleset que lo frene.
2. **PR en borrador** con `gh api` (la fábrica no usa `gh pr`). Si el proyecto tiene `.github/pull_request_template.md`, el cuerpo sigue sus encabezados. Si no, usa «Alcance», «Evidencia TDD» y «Antes del merge». En los dos casos lleva:
   - `Closes #N`;
   - los criterios cubiertos y el nombre de su prueba;
   - la evidencia TDD: la salida del fallo inicial y la de la suite en verde.

   Escribe el cuerpo en un archivo y pásalo con `-F body=@archivo`:
   ```bash
   gh api repos/OWNER/REPO/pulls -f title="TNN · Título" -f head=tNN-tema-corto -f base=main -F draft=true -F body=@/ruta/al/cuerpo.md --jq '.number'
   ```
3. **Esperar la CI** del último commit. **Mientras el PR está en borrador,** «la CI» son todos los checks salvo el de la revisión automática (`claude-review` y sus áreas `review (…)`): en borrador ese check sale en rojo a propósito, porque la revisión no corre hasta que el PR está listo (PLAN-003 §6, cambio 1). No cuenta como fallo ni gasta intentos. Esta excepción termina al marcar el PR como listo (paso 4). Si otro check queda en rojo, lee el log del job, encuentra la causa, corrígela con su prueba y vuelve a empujar. Después de tres intentos sin verde, se detiene y reporta qué falla y por qué.
4. **Listo para revisión** cuando la CI esté en verde. La API REST de GitHub no tiene un endpoint para esto: se usa la mutación de GraphQL con el `node_id` del PR.
   ```bash
   id=$(gh api repos/OWNER/REPO/pulls/N --jq .node_id)
   gh api graphql -f query='mutation($id: ID!) { markPullRequestReadyForReview(input: {pullRequestId: $id}) { pullRequest { isDraft } } }' -f id="$id"
   ```
   En una sesión de Claude Code en la nube, donde GraphQL está bloqueado, se usa el endpoint que da su proxy: `gh api -X POST repos/OWNER/REPO/pulls/N/ccr/ready_for_review`.
5. **Hallazgos de la revisión automática,** si el proyecto la tiene:
   - BLOCKER o MAJOR: se corrigen con su prueba, se responde en el hilo con el commit y se resuelve el hilo;
   - MINOR: se corrige si es pequeño y está dentro de la tarea; si no, se responde en el hilo por qué queda para después y se enlaza el issue que lo sigue.

   Cada push de corrección es una ronda. **Tope de tres rondas** de corrección con BLOCKER o MAJOR, contadas desde el primer resultado de la revisión. El contador vive en el PR (un comentario con el head, los hallazgos y la ronda), así que no se reinicia al relanzar la sesión, al cambiar de agente ni con otro push de la misma corrección. Ese comentario y los reportes en el PR llevan el cuerpo en un archivo (`-F body=@archivo`), porque suelen nombrar rutas protegidas. Las rondas que solo traen MINOR también tienen tope: después de tres seguidas, los MINOR que queden se responden en el hilo con el issue que los sigue y no se corrigen en este PR. Los intentos de la CI del paso 3 siguen con su propio tope: si una corrección rompe la CI, cuenta en los dos. Si después de la tercera ronda sigue habiendo BLOCKER o MAJOR, o antes si un hallazgo se repite sin avance o falta un permiso, se detiene y reporta el estado exacto en el PR: el SHA del head, los hallazgos abiertos, las pruebas y lo que falta, **sin pedir el merge**.

El PR queda terminado cuando, ya listo, **todos** los checks del último commit están en verde, incluido `claude-review`; la revisión cubrió todo el diff (sin «Revisión incompleta»), y no quedan BLOCKER ni MAJOR abiertos. Solo en ese caso se reporta al propietario para que lo fusione. Si la revisión queda incompleta o en rojo, el PR no está terminado: se reporta así al propietario, sin pedir el merge.

## Rutas protegidas

La fábrica **no edita** `.github/workflows/`, `.claude/`, `.githooks/`, `CLAUDE.md`, `.mcp.json`, `CODEOWNERS` ni la configuración de la revisión automática (PLAN-003 §5, condición 4, y §7). En un proyecto de la fábrica, la guarda R4 lo niega, y la identidad de la fábrica no tiene el permiso `workflows`, así que GitHub rechaza el push.

Si la tarea necesita una de esas rutas (por ejemplo, la que crea la CI):
1. Implementa y prueba todo lo demás de la tarea.
2. No escribas el archivo protegido. Pon su contenido completo, propuesto, en el cuerpo del PR, bajo «Para el propietario», con la ruta exacta.
3. Deja el PR en borrador. Su primera línea dice que espera al propietario. El propietario agrega el archivo en su propia sesión (§7).
4. Si la guarda o GitHub bloquean algo, no busques otra vía: repórtalo en el PR y detente.

Cuando el propietario agrega el archivo, el PR no queda terminado: la fábrica retoma desde el paso 3 de «PR» sobre el head nuevo. Actualiza la rama, vuelve a comprobar las dependencias y compara el archivo agregado con el que propuso; luego corre la CI, marca el PR como listo (paso 4) y atiende la revisión del resto del diff (paso 5). Los hallazgos sobre la ruta protegida no los corrige: se los devuelve al propietario en el hilo, con el cuerpo en un archivo (`-F body=@archivo`, como en el paso 2 de «PR»). Así el comando no nombra la ruta protegida, y la guarda (R4) no lo toma por una escritura. Una edición del propietario invalida la CI y la revisión previas: solo cuentan las del head nuevo. Si el archivo agregado es el propio workflow de la revisión y `claude-review` no corre o queda incompleta, hace falta otra revisión independiente completa de ese head (CONTRIBUTING.md, paso 4). Esa revisión cumple el paso 4 de CONTRIBUTING, pero no la condición de terminado: el PR se reporta con el check en rojo y con la revisión independiente, para que el propietario decida el merge con *bypass* (PLAN-003 §6, cambio 3), **sin pedir el merge**.

La CI del PR no puede quedar en verde sin el workflow. Por eso, mientras espera al propietario, la evidencia del PR incluye la suite en verde corrida en local. «Terminada cuando» se cumple solo con la condición de terminado de «PR» sobre el head nuevo, no con el solo agregado del archivo.

## Errores comunes

| Error | Corrección |
|---|---|
| Implementar antes de escribir la prueba | La prueba primero, con la salida de su fallo en el PR |
| Empezar con una dependencia sin fusionar | Comprobar «Depende de» y detenerse si falta algo |
| Marcar el PR como listo con la CI en rojo | Primero la CI en verde en el último commit |
| Contar el rojo de `claude-review` en borrador como fallo de la CI | Ese check espera a que el PR esté listo; se excluye |
| Adelantar trabajo de otro issue | Solo lo que piden los criterios y «Terminada cuando» del issue |
| Fusionar el PR | En F3 fusiona el propietario |
| Seguir corrigiendo la revisión sin fin | Tope de tres rondas con BLOCKER o MAJOR, y de tres rondas seguidas solo con MINOR (los que queden van a un issue); después, reportar el estado exacto sin pedir el merge |
| Dar por buenas la CI o la revisión previas a una edición del propietario | Retomar desde el paso 3 sobre el head nuevo |
| Escribir un workflow o un archivo de `.claude/` | Proponer su contenido en el PR y dejar que lo agregue el propietario |
