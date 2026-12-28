# PLAN-900 · Plan válido de ejemplo

28 de diciembre de 2026 · Origen: fixture de tests/plans/plans.Tests.ps1

## Origen y alcance

Spec: `docs/specs/SPEC-900-ejemplo.md`
Repositorio: ejemplo/proyecto

Plan mínimo que cumple el contrato. Cada fixture inválido es una copia con un solo cambio.

## Decisiones

### D01 Una sola decisión

Texto de la decisión.

Alternativas: ninguna que valga la pena para un ejemplo.

## Arquitectura

Una API y una web.

## Riesgos

| ID | Riesgo | Mitigación |
|---|---|---|
| R01 | Un riesgo de ejemplo | Una mitigación de ejemplo |

## Tareas

| ID | Título | Criterios | Depende de | Terminada cuando | Issue |
|---|---|---|---|---|---|
| T01 | Base del repositorio | Habilitadora | — | La CI corre en verde | [#1](https://github.com/ejemplo/proyecto/issues/1) |
| T02 | Registro | AC-001 | T01 | Pruebas de API en verde | [#2](https://github.com/ejemplo/proyecto/issues/2) |
| T03 | Ofertas | AC-002, AC-003 | T01, T02 | Pruebas de API en verde | [#3](https://github.com/ejemplo/proyecto/issues/3) |
| T03 | Ofertas otra vez | Habilitadora | — | Pruebas en verde | [#4](https://github.com/ejemplo/proyecto/issues/4) |

## Trazabilidad

| Criterio | Tareas |
|---|---|
| AC-001 | T02 |
| AC-002 | T03 |
| AC-003 | T03 |

## Revisión crítica

- Es un ejemplo; no hay nada que criticar.
