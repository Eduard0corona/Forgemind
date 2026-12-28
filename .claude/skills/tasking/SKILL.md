---
name: tasking
description: Úsala cuando hay un plan en docs/plans/ con la columna «Issue» vacía y hay que crear un issue de GitHub por tarea, o cuando el propietario escribe /tasking (PLAN-003, F2). Va después de /plan y antes de /implementar.
---

# /tasking · un issue por tarea del plan

Crea en el repositorio del proyecto un issue por cada tarea de la tabla «Tareas» del plan, y escribe el enlace en la columna «Issue». Cada issue tiene que bastar para implementar la tarea sin leer la conversación: copia el texto de los criterios, no solo sus números.

Queda listo cuando `pwsh -NoProfile -File tests/plans/plans.Tests.ps1` pasa completa.

## Pasos

1. **Leer** el plan, su spec (línea `Spec:`) y el repositorio (línea `Repositorio:`).
2. **Ordenar** las tareas de modo que cada una venga después de sus dependencias. Así, cuando se crea un issue, los de sus dependencias ya tienen número.
3. **No duplicar.** Una tarea que ya tiene enlace en la columna «Issue» no se crea otra vez. Si no lo tiene, busca antes en el repositorio un issue cuyo título empiece con `TNN · ` y cuyo cuerpo enlace a este plan, entre los abiertos y los cerrados, página por página hasta una vacía:
   ```bash
   gh api "repos/OWNER/REPO/issues?state=all&per_page=100&page=1" --jq '.[] | select(.pull_request == null) | [.number, .title] | @tsv'
   ```
   Si existe, reutiliza su número. Así, una sesión que se cayó entre crear el issue y escribir el enlace no deja un duplicado al repetirse.
4. **Crear** cada issue con `gh api` (la fábrica no usa `gh issue`). Escribe el cuerpo en un archivo y pásalo con `-F body=@archivo`, porque los guiones y las comillas del texto rompen la línea de comandos:
   ```bash
   gh api repos/OWNER/REPO/issues -f title="T03 · Título de la tarea" -F body=@/ruta/al/cuerpo.md --jq '.number'
   ```
5. **Escribir** cada enlace en la columna «Issue» del plan como `[#N](https://github.com/OWNER/REPO/issues/N)`.
6. **Correr** la suite y entregar el plan en un PR. En la evidencia, la salida de la suite y la lista de issues creados.

**Si el plan cambia después de crear los issues** (una revisión corrige criterios, dependencias o «Terminada cuando»), vuelve a generar el cuerpo de cada tarea afectada y actualiza su issue, para que el issue no se quede con la versión vieja:

```bash
gh api -X PATCH repos/OWNER/REPO/issues/N -F body=@/ruta/al/cuerpo.md --jq '.number'
```

## Cuerpo del issue

En este orden, con estos subtítulos:

```markdown
Origen: [PLAN-NNN](enlace al plan en main), tarea TNN · [SPEC-NNN](enlace a la spec)

## Criterios
- AC-NNN Dado … Cuando … Entonces …   ← texto completo, copiado de la spec
(o «Habilitadora: …» con lo que deja listo)

## Depende de
- #N TNN · Título   (o «Ninguna»)

## Terminada cuando
(la condición de la columna «Terminada cuando», tal cual)

## Notas del plan
(las decisiones D… y riesgos R… del plan que afectan a esta tarea, citados por su ID)
```

Los enlaces al plan y a la spec apuntan a `main` del repositorio de la fábrica, aunque el PR del plan siga abierto: empiezan a funcionar con el merge, y nadie implementa una tarea antes de que el plan esté en `main`.

## Errores comunes

| Error | Corrección |
|---|---|
| Crear los issues en el orden de la tabla y dejar «Depende de» sin número | Crear en orden de dependencias |
| Poner solo «AC-004» en el issue | Copiar el texto completo del criterio desde la spec |
| Repetir `/tasking` y duplicar issues | Saltar las tareas con enlace y buscar el título `TNN · ` en el repositorio antes de crear |
| Corregir el plan y dejar los issues con el texto viejo | Regenerar el cuerpo y actualizar cada issue afectado |
| Pasar el cuerpo con `-f body="…"` | Escribirlo en un archivo y usar `-F body=@archivo` |
