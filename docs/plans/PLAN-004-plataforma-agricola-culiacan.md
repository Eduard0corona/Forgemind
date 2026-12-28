# PLAN-004 · Plataforma agrícola de Culiacán, fase 1

28 de diciembre de 2026 · Origen: /plan (PLAN-003, F2)

## Origen y alcance

Spec: `docs/specs/SPEC-002-plataforma-agricola-culiacan.md`
Repositorio: Eduard0corona/agro-culiacan

El plan cubre la **fase 1** del roadmap de SPEC-002: el MVP completo corriendo en local, con el procesador de pagos en modo de prueba y con usuarios de prueba (AC-010). Los trece criterios de la spec tienen tarea.

Queda fuera, porque la spec lo excluye o lo deja por validar:
- abrir a usuarios reales y cobrar dinero real, que depende de cambiar Q4 de PLAN-003 y de confirmar los requisitos fiscales y de pagos (SPEC-002, Viabilidad 1 y 2);
- el adaptador del procesador de pagos real, mientras el propietario no lo elija (D04);
- retención del pago, logística, disputas, verificación de productores, calificaciones, chat, anticipos, app nativa y facturación automática (SPEC-002, Excluye);
- el despliegue, que es F5 y lo hace el propietario.

El stack (.NET 10 y React) y el repositorio propio los fijó el propietario el 28 de diciembre de 2026.

## Decisiones

### D01 API en ASP.NET Core con .NET 10 y web en React

Una solución .NET con cuatro proyectos: `Agro.Domain` (entidades y reglas, sin dependencias), `Agro.Application` (casos de uso y puertos), `Agro.Infrastructure` (EF Core y adaptadores) y `Agro.Api` (endpoints HTTP). La web es una aplicación React con Vite y TypeScript, probada con Vitest y Testing Library.

Alternativas: Blazor, que deja todo en C# pero se aleja de lo que ya prueban la CI y la fábrica en ForgeMind; descartado por decisión del propietario.

### D02 SQLite con EF Core en la fase 1

La base de datos es SQLite, un archivo local. Las pruebas de integración usan SQLite en memoria, así que no necesitan contenedores. El apartado de cantidad es un `UPDATE` condicional (`WHERE disponible >= cantidad`) dentro de una transacción; SQLite serializa las escrituras, así que dos compras simultáneas no pueden apartar más de lo disponible.

Alternativas: PostgreSQL o SQL Server, más cercanos a producción, pero sus pruebas necesitan Docker o un servidor, y las sesiones de la fábrica no tienen Docker (PLAN-003 §7). Se revisa al decidir Q4 y la fase 2 (R03).

### D03 Cuentas con ASP.NET Core Identity y cookie

Registro con nombre, un contacto y contraseña. El contacto es un correo o un teléfono de México a 10 dígitos (SPEC-002, Entidades; AC-001), y sirve también como identificador para iniciar sesión. La sesión es una cookie HTTP-only. La misma cuenta compra y vende (AC-001). La métrica del piloto la ve solo la cuenta con el rol `Propietario`, y esa cuenta no sale del registro. El propietario pone un contacto y una contraseña por configuración en su entorno, nunca en el repositorio, y en cada arranque la API deja el rol exactamente en la cuenta de ese contacto:
- si no hay cuenta con ese contacto, la crea con esa contraseña y con el rol, y la marca como creada por configuración;
- si la cuenta de ese contacto tiene esa marca, le deja o le devuelve el rol, sin crear otra ni cambiar su contraseña;
- si la cuenta de ese contacto salió del registro (por ejemplo, alguien lo registró antes de que se configurara), no le asigna el rol y no arranca, con un error en el log; el propietario decide si cambia el contacto configurado o borra esa cuenta;
- cualquier otra cuenta que tenga el rol lo pierde, así que al cambiar el contacto configurado la cuenta anterior queda como una cuenta normal;
- si falta el contacto o la contraseña, no crea ninguna cuenta y ninguna conserva el rol, tampoco la que se creó en un arranque anterior.

La marca no se pierde con el rol: la cuenta que la API creó vuelve a tener el rol en cuanto la configuración la nombra otra vez, aunque en medio haya faltado un valor o se haya configurado otro contacto. Así, una cuenta del propietario nunca queda bloqueada como si la hubiera registrado otra persona.

Además, el registro rechaza el contacto configurado, con el correo comparado sin distinguir mayúsculas, igual que un contacto que ya tiene cuenta, y ningún endpoint asigna el rol.

Alternativas: verificar el correo o el teléfono con un código, que requiere un proveedor de correo o de SMS con costo y credenciales; en la fase 1 el contacto se valida por formato y la verificación queda para la fase 2. Un proveedor externo de identidad agrega una dependencia y credenciales sin necesidad en la fase 1. Dar el rol a quien registre primero el contacto configurado se descarta: como el contacto no se verifica, otra persona podría registrarlo antes, ver la métrica y dejar al propietario sin poder registrarse.

### D04 Provisional: procesador de pagos detrás de un puerto, con un adaptador falso

`Application` define el puerto `IPaymentProcessor`: crear una sesión de pago con vencimiento, verificar la firma de un aviso del procesador, recibir la confirmación o el rechazo, y pedir un reembolso. La fase 1 usa un adaptador falso que simula el procesador y sus webhooks. La plataforma nunca recibe datos de tarjetas. La comisión es un porcentaje configurable (SPEC-002, Reglas) con valor provisional de 0 % hasta que el propietario lo fije.

Alternativas: integrar ya un procesador real en modo de prueba. Se descarta mientras el propietario no lo elija («Por validar» de SPEC-002); cuando lo elija, su adaptador es una tarea nueva y el falso se queda para las pruebas.

### D05 Tiempo inyectado con TimeProvider

Los vencimientos de 15 minutos (AC-013) y la ventana de tres meses de la métrica (AC-009) usan `TimeProvider` de .NET, así que las pruebas avanzan el reloj sin esperar. Una venta `Pendiente` cuyo vencimiento ya pasó cuenta como vencida en cuanto se consulta: la compra, el conteo de pendientes y la búsqueda la vencen dentro de su misma transacción antes de decidir. Además, un `BackgroundService` vence cada minuto las que nadie consultó, para que la oferta vuelva a la búsqueda sin esperar una compra. Así el plazo es de 15 minutos exactos, no de 15 a 16.

Alternativas: solo el barrido de fondo, que deja una ventana de hasta un minuto en que una venta vencida bloquea la cuarta compra y oculta la oferta (AC-006, AC-013); o solo vencer al consultar, sin barrido, que deja ofertas agotadas hasta que alguien las toque.

## Arquitectura

**Modelo de datos** (SPEC-002, Entidades):
- `Usuario`: la cuenta de Identity, con nombre y fecha de registro.
- `Oferta`: vendedor, producto, cantidad disponible, unidad, precio por unidad, ubicación y método de entrega. El estado no se guarda: está activa si la cantidad disponible es mayor que cero.
- `Venta`: oferta, comprador, cantidad, precio por unidad, total, comisión, monto para el vendedor, referencia de la sesión de pago, vencimiento y estado (`Pendiente`, `Cerrada`, `Fallida`, `Reembolsada`).

**Flujo de compra:**
1. El comprador pide una cotización: total, comisión y monto para el vendedor (AC-004).
2. Al confirmar, en una sola transacción se comprueban sus ventas pendientes (máximo 3), se aparta la cantidad con el `UPDATE` condicional y se crea la venta `Pendiente` con vencimiento a 15 minutos. Después se crea la sesión de pago en el procesador.
3. El procesador avisa por webhook. El webhook verifica primero la firma del aviso con el secreto del procesador (en la fase 1, el del adaptador falso, puesto por configuración); un aviso sin firma válida se rechaza sin cambiar nada. Una confirmación cierra la venta; un rechazo la deja fallida y devuelve la cantidad. Un webhook repetido no cambia nada (idempotencia por referencia de sesión). Cada transición es un `UPDATE` condicional sobre el estado de origen, así que el vencimiento y la confirmación de la misma venta no pueden aplicarse los dos.
4. El proceso de fondo deja fallidas las pendientes vencidas y devuelve su cantidad.
5. Una confirmación que llega para una venta fallida vuelve a apartar la cantidad si está disponible y cierra la venta; si no, pide el reembolso y la deja `Reembolsada` (AC-012).

**API HTTP** (prefijo `/api`): registro, inicio y cierre de sesión; publicar oferta y buscar ofertas por producto; cotizar y comprar; historial de compras y de ventas; métrica del piloto (rol `Propietario`); y el webhook del procesador.

**Web:** páginas de registro e inicio de sesión, publicar, buscar, comprar con desglose, historial y métrica.

## Riesgos

| ID | Riesgo | Mitigación |
|---|---|---|
| R01 | El procesador real se comporta distinto del adaptador falso (formatos, reintentos de webhooks, tiempos de vencimiento) | El puerto se diseña con lo común a los procesadores (sesión, webhook, reembolso) y el adaptador falso prueba reintentos y webhooks tardíos (T10); el adaptador real llega con sus propias pruebas de contrato |
| R02 | Carreras entre el webhook, el vencimiento y una compra nueva sobre la misma oferta | Todas las transiciones de la venta y los cambios de cantidad van en transacciones con `UPDATE` condicional sobre el estado de origen; T04, T10 y T11 piden pruebas de concurrencia en «Terminada cuando» |
| R03 | SQLite no sirve para usuarios reales en red | El acceso a datos va solo por EF Core en `Infrastructure`; cambiar de proveedor es una tarea de la fase 2, decidida junto con Q4 |
| R04 | Varias cuentas apartan cantidad sin pagar (SPEC-002, Puntos ciegos) | Los límites de la spec (15 minutos, 3 pendientes) en T04, T09 y T11. Detectar el abuso entre varias cuentas queda fuera de la fase 1: la métrica de AC-009 cuenta solo ventas cerradas, y una vista de ventas fallidas sería una tarea nueva si el piloto lo muestra necesario |
| R05 | La comisión provisional de 0 % oculta errores de cálculo | T03 y T09 piden en «Terminada cuando» pruebas con una comisión distinta de cero |
| R06 | Un aviso falso al webhook cierra una venta sin pago e infla la métrica (AC-005, AC-009) | El webhook verifica la firma del aviso antes de cambiar nada (T08 y T10) |

## Tareas

| ID | Título | Criterios | Depende de | Terminada cuando | Issue |
|---|---|---|---|---|---|
| T01 | Base del repositorio: solución .NET 10, web React y CI | Habilitadora | — | La CI de GitHub Actions corre `dotnet test` y `npm test` en verde sobre la solución y la web vacías | [#1](https://github.com/Eduard0corona/agro-culiacan/issues/1) |
| T02 | Dominio de la oferta: validación y disponibilidad | AC-003, AC-008 | T01 | Pruebas unitarias en verde: cada campo inválido se rechaza con su nombre y una oferta con cantidad cero queda agotada | [#2](https://github.com/Eduard0corona/agro-culiacan/issues/2) |
| T03 | Dominio de la venta: desglose y transiciones de estado | AC-004, AC-006, AC-012 | T01 | Pruebas unitarias en verde del desglose con comisión distinta de cero y de cada transición, incluida la confirmación tardía con y sin cantidad | [#3](https://github.com/Eduard0corona/agro-culiacan/issues/3) |
| T04 | Persistencia con SQLite: apartado atómico y tope de pendientes | AC-011, AC-013 | T02, T03 | Pruebas de integración en verde: dos compras simultáneas de 6 sobre 10 dejan una pendiente y la otra rechazada sin disponible negativo, y una cuarta pendiente se rechaza sin apartar | [#4](https://github.com/Eduard0corona/agro-culiacan/issues/4) |
| T05 | Registro e inicio de sesión con una sola cuenta | AC-001 | T01 | Pruebas de API en verde: tras registrarse con un correo o con un teléfono de 10 dígitos, la cuenta inicia sesión con ese contacto y puede publicar y comprar; un contacto que no es correo ni teléfono válido se rechaza | [#5](https://github.com/Eduard0corona/agro-culiacan/issues/5) |
| T06 | Publicar ofertas por la API | AC-002, AC-003 | T04, T05 | Pruebas de API en verde: una oferta válida queda activa con sus datos y una inválida se rechaza indicando el campo | [#6](https://github.com/Eduard0corona/agro-culiacan/issues/6) |
| T07 | Buscar ofertas activas por producto | AC-002, AC-008 | T06 | Pruebas de API en verde: la búsqueda filtra por producto y no devuelve ofertas agotadas | [#7](https://github.com/Eduard0corona/agro-culiacan/issues/7) |
| T08 | Puerto del procesador de pagos y adaptador falso en modo de prueba | AC-010 | T01 | Pruebas en verde: el adaptador falso crea sesiones, emite confirmaciones, rechazos y reembolsos firmados, rechaza la verificación de un aviso sin firma o con firma inválida, y la aplicación no acepta una configuración que no sea de prueba | [#8](https://github.com/Eduard0corona/agro-culiacan/issues/8) |
| T09 | Cotizar e iniciar una compra | AC-004, AC-007, AC-011, AC-013 | T04, T07, T08 | Pruebas de API en verde: el desglose es correcto con una comisión distinta de cero, se rechazan la oferta propia, la cantidad mayor a la disponible y la cuarta pendiente (sin contar las vencidas), y una compra válida deja una venta pendiente con su sesión de 15 minutos | [#9](https://github.com/Eduard0corona/agro-culiacan/issues/9) |
| T10 | Webhook del procesador: confirmación, rechazo y confirmación tardía | AC-005, AC-006, AC-012 | T09 | Pruebas de integración en verde: la confirmación cierra la venta, el rechazo devuelve la cantidad, un webhook repetido o sin firma válida no cambia nada, la confirmación tardía cierra o reembolsa según la cantidad, y una confirmación concurrente con el vencimiento de la misma venta nunca deja la cantidad vendida por encima de la disponible | [#10](https://github.com/Eduard0corona/agro-culiacan/issues/10) |
| T11 | Vencimiento de ventas pendientes a los 15 minutos | AC-006, AC-013 | T09 | Pruebas de integración en verde con `TimeProvider` falso y la venta creada a mitad de un ciclo del barrido: a los 15 minutos exactos la venta cuenta como fallida para la búsqueda y para el tope de pendientes, la cantidad vuelve, la oferta agotada reaparece, y el vencimiento concurrente con una confirmación aplica solo una de las dos transiciones | [#11](https://github.com/Eduard0corona/agro-culiacan/issues/11) |
| T12 | Historial de compras y de ventas | AC-005 | T10 | Pruebas de API en verde: una venta cerrada aparece en el historial del comprador y en el del vendedor | [#12](https://github.com/Eduard0corona/agro-culiacan/issues/12) |
| T13 | Métrica del piloto | AC-009 | T10 | Pruebas de API en verde: cuenta solo ventas cerradas contra la meta de 50 en tres meses y da el precio por unidad por producto; la cuenta `Propietario` creada al arrancar con el contacto y la contraseña de la configuración consulta la métrica, y un segundo arranque con la misma configuración no crea otra cuenta ni cambia la que existe; al cambiar el contacto configurado, la cuenta nueva tiene el rol y la anterior lo pierde; si falta el contacto o la contraseña, ninguna cuenta tiene el rol, tampoco la creada en un arranque anterior; en las secuencias «A, sin contraseña, A» y «A, B, A», la cuenta A creada por la API recupera el rol y la API arranca; si al arrancar ya existe una cuenta registrada con ese contacto, la API no le da el rol y no arranca; registrarse con ese contacto (también con el correo en otras mayúsculas) se rechaza y no da el rol; y una cuenta sin el rol `Propietario` recibe 403 | [#13](https://github.com/Eduard0corona/agro-culiacan/issues/13) |
| T14 | Web: registro, publicación y búsqueda | AC-001, AC-002, AC-003, AC-008 | T05, T07 | Pruebas de componentes en verde de cada formulario y de la búsqueda, con la API simulada | [#14](https://github.com/Eduard0corona/agro-culiacan/issues/14) |
| T15 | Web: compra con desglose, historial y métrica | AC-004, AC-005, AC-007, AC-009 | T09, T12, T13, T14 | Pruebas de componentes en verde del desglose antes de pagar, del rechazo visible, del historial y del tablero de la métrica | [#15](https://github.com/Eduard0corona/agro-culiacan/issues/15) |

## Trazabilidad

| Criterio | Tareas |
|---|---|
| AC-001 | T05, T14 |
| AC-002 | T06, T07, T14 |
| AC-003 | T02, T06, T14 |
| AC-004 | T03, T09, T15 |
| AC-005 | T10, T12, T15 |
| AC-006 | T03, T10, T11 |
| AC-007 | T09, T15 |
| AC-008 | T02, T07, T14 |
| AC-009 | T13, T15 |
| AC-010 | T08 |
| AC-011 | T04, T09 |
| AC-012 | T03, T10 |
| AC-013 | T04, T09, T11 |

## Revisión crítica

- **Quince tareas para un piloto que todavía no valida demanda.** La spec ya señala que pagar dentro de la plataforma es lo más caro del MVP (SPEC-002, Revisión crítica). Si el propietario quisiera medir demanda antes, T08 a T11 son las tareas que se podrían posponer, dejando el contacto directo entre comprador y vendedor; el plan sigue la spec tal como está.
- **El adaptador falso puede dar una falsa seguridad.** Todo el flujo de pago se prueba contra una simulación (R01). Hasta tener el procesador real, AC-005, AC-006 y AC-012 están probados solo contra lo que el plan supone que hace un procesador.
- **SQLite fija una decisión que la fase 2 cambiará** (R03). Es la opción que permite probar sin Docker hoy, a cambio de una migración después.
- **La web solo tiene pruebas de componentes.** No hay pruebas de extremo a extremo con navegador en este plan; se pueden agregar cuando exista el despliegue local de F5.
