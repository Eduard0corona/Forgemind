# SPEC-002 · Plataforma agrícola de Culiacán

27 de diciembre de 2026 · Origen: /discovery (PLAN-003, F1; piloto elegido en Q3)

> Necesitamos una plataforma en Culiacán que conecte el campo agrícola directamente con el comprador y eliminar los intermediarios.

## Problema y usuario

El problema que se ataca primero es el **precio que recibe el productor**: el intermediario se queda con parte del precio (propietario, P02). Que el productor reciba más vendiendo directo es la hipótesis central; no hay todavía una cifra del margen actual.

Usuarios:
- **Vendedor.** Cualquier persona registrada puede vender (propietario, P12). Se espera que sean sobre todo productores del campo de Culiacán, pero la plataforma no lo verifica.
- **Comprador.** Cualquier persona o negocio puede comprar (propietario, P01): consumidor final, comercio local o mayorista, sin un segmento inicial.

## Supuestos y evidencia

### Hechos dados por el propietario

- Cualquiera puede comprar (P01) y cualquiera puede vender (P12).
- El problema a resolver primero es el precio al productor (P02).
- El vendedor elige el método de entrega de cada venta (P03).
- El pago ocurre dentro de la plataforma (P05), el vendedor cobra de inmediato, sin retención (P10), y la plataforma cobra una comisión por venta (P11).
- El piloto funciona si cierra 50 ventas en tres meses (P04, P06).
- Los usuarios del piloto son reales y entran por red, no solo una demo local (P07). El propietario pidió revisar Q4 de PLAN-003 (P09).
- No hay presupuesto, fecha ni tecnología obligatoria para el piloto (P08).

### Supuestos y evidencia pendiente

- Que el intermediario se quede con una parte relevante del precio, y cuánta: evidencia pendiente, sin cifra.
- Que vender directo mejore el precio al productor después de la comisión y de pagar su propia entrega: supuesto.
- Que haya en Culiacán vendedores y compradores dispuestos a pagar y cobrar en línea: supuesto.
- El porcentaje de la comisión: no definido (P11 fija que existe, no cuánto).
- El plazo de 15 minutos y el máximo de 3 ventas pendientes por comprador son valores de diseño de esta spec, no respuestas del propietario: limitan que una cuenta deje agotadas ofertas ajenas sin pagar, y se ajustan con los datos del piloto.
- Los requisitos fiscales y de pagos en México para una plataforma que cobra a nombre de terceros y retiene una comisión: evidencia pendiente; no se dan aquí como hecho.

## Puntos ciegos

- **Cualquiera vende.** Un intermediario puede registrarse como vendedor. La plataforma no elimina intermediarios: les da otro canal. Ver «Revisión crítica».
- **Calidad y reclamos.** Con pago inmediato al vendedor (P10), si el producto llega mal o no llega, la plataforma no tiene dinero retenido para resolverlo. Hoy el intermediario absorbe parte de ese riesgo.
- **Apartados sin pago.** Como cualquiera compra (P01), una cuenta puede apartar cantidad sin pagar. El plazo fijo y el máximo de ventas pendientes por comprador lo acotan, pero no lo impiden: varias cuentas pueden seguir haciéndolo.
- **Entrega.** El vendedor elige cómo entregar (P03). Productos perecederos y entregas que el vendedor no puede cubrir pueden frustrar ventas.
- **Anticipos.** Hoy el intermediario a veces adelanta dinero al productor; la plataforma no lo cubre.
- **La medida de éxito no mide el problema.** 50 ventas cerradas (P06) no dicen si el productor recibió mejor precio (P02).

## Oportunidades

- Registrar el precio de cada venta permite comparar, por producto, lo que recibe el vendedor en la plataforma contra lo que reporta recibir de su comprador habitual. Es la evidencia que hoy falta para P02.
- La comisión por venta (P11) da un modelo de ingreso desde el piloto.
- El vendedor que ya tiene cómo entregar puede vender desde el primer día, sin esperar logística propia de la plataforma.

## Viabilidad

GO_WITH_CONDITIONS

Se puede construir con lo definido: usuarios abiertos, publicación, compra, pago en línea con comisión y conteo de ventas cerradas. Las condiciones son:

1. **Despliegue con usuarios reales (P07, P09).** Q4 de PLAN-003 sigue vigente hasta que se cambie el plan. El propietario pidió revisarla. Mientras no cambie, la fábrica construye y prueba en local, y el piloto no abre a usuarios reales.
2. **Pagos.** El cobro, la comisión y el pago al vendedor van por un procesador de pagos externo; la plataforma no guarda datos de tarjetas. Hay que elegir el procesador y confirmar con un contador o abogado los requisitos fiscales y de pagos antes de cobrar dinero real.
3. **Medida del problema.** Cada venta registra el precio, para poder evaluar P02 además de las 50 ventas.

## MVP y exclusiones

### Incluye

- Registro e inicio de sesión de cualquier persona, que puede comprar y vender con la misma cuenta.
- Publicar una oferta: producto, cantidad, unidad, precio por unidad, ubicación (municipio o localidad) y método de entrega que ofrece el vendedor.
- Buscar y ver ofertas activas, filtrar por producto.
- Comprar una oferta: elegir la cantidad, ver el total con la comisión desglosada y pagar en línea con el procesador externo.
- Pago inmediato al vendedor menos la comisión, según los tiempos del procesador.
- Una venta cuenta como **cerrada** cuando el procesador confirma el pago.
- El historial de ventas del vendedor y del comprador.
- Un contador de ventas cerradas y su precio por unidad, para medir la meta del piloto.

### Excluye

- Retener el pago hasta la entrega (P10 eligió pago inmediato).
- Logística propia o transportistas contratados por la plataforma (P03: entrega el vendedor a su manera).
- La resolución de disputas y los reembolsos dentro de la plataforma, salvo el reembolso automático de un pago confirmado tarde sin cantidad disponible y lo que ofrezca el procesador.
- Verificar que el vendedor sea productor (P12).
- Calificaciones, chat, anticipos o crédito al productor, app nativa y facturación automática.

## Roadmap

1. **Fase 1, local (PLAN-003 F2 a F5):** el MVP corre en la PC del propietario, con el procesador de pagos en modo de prueba y con usuarios de prueba.
2. **Decisión sobre Q4:** el propietario cambia PLAN-003 para publicar el piloto, elige dónde y confirma los requisitos fiscales y de pagos.
3. **Fase 2, piloto con usuarios reales:** tres meses, con la meta de 50 ventas cerradas (P06), cobrando dinero real.
4. **Evaluación:** las ventas cerradas y la comparación de precios contra lo que el vendedor recibe de su comprador habitual. De ahí sale si se agregan la retención del pago, la verificación de productores o la logística.

## Preguntas abiertas

### Respondidas

- P01 ¿Quién es el comprador con el que empieza el piloto? → Todos pueden comprar (27 de diciembre de 2026)
- P02 ¿Qué problema quieres resolver primero al quitar intermediarios? → Precio al productor (27 de diciembre de 2026)
- P03 Sin el intermediario, ¿quién hace la entrega? → Depende del vendedor. Él puede escoger qué método utiliza para la entrega (27 de diciembre de 2026)
- P04 ¿Qué tendría que pasar en el piloto para que digas que funcionó? → Ventas cerradas (27 de diciembre de 2026)
- P05 ¿La plataforma maneja el pago entre comprador y vendedor? → Dentro de la plataforma (27 de diciembre de 2026)
- P06 El éxito son ventas cerradas. ¿Cuántas y en qué plazo? → 50 en tres meses (27 de diciembre de 2026)
- P07 PLAN-003 fija despliegue solo local (Q4). ¿Cómo entran los productores y compradores del piloto? → Usuarios reales en red (27 de diciembre de 2026)
- P08 ¿Hay presupuesto, fecha o requisito obligatorio para el piloto? → Sin límites fijos (27 de diciembre de 2026)
- P09 Quieres usuarios reales en red, pero Q4 fija despliegue solo local. ¿Qué hacemos con Q4? → Revisar Q4 ya (27 de diciembre de 2026)
- P10 Con el pago dentro de la plataforma, ¿qué pasa con el dinero hasta que el comprador recibe? → Pago inmediato (27 de diciembre de 2026)
- P11 ¿La plataforma cobra por cada venta? → Comisión por venta (27 de diciembre de 2026)
- P12 Cualquiera puede comprar. ¿Quién puede vender? → Cualquiera (27 de diciembre de 2026)

### Por validar

- El margen que hoy se queda el intermediario, por producto. Lo comprueba el propietario con productores de Culiacán antes del piloto con usuarios reales.
- Los requisitos fiscales y de pagos para cobrar a nombre de terceros con comisión. Los confirma el propietario con un contador o abogado antes de cobrar dinero real.
- El procesador de pagos y el porcentaje de comisión. Los decide el propietario antes de la fase 2 del roadmap.
- Dónde se publica el piloto (revisión de Q4). Lo decide el propietario en PLAN-003.

## SPEC-001

### Entidades

- **Usuario:** nombre, contacto (correo o teléfono) y fecha de registro. Puede comprar y vender.
- **Oferta:** vendedor, producto, cantidad disponible, unidad, precio por unidad, ubicación, método de entrega y estado (activa o agotada).
- **Venta:** oferta, comprador, cantidad, precio por unidad, total, comisión, monto para el vendedor, referencia del procesador y estado (pendiente, cerrada, fallida o reembolsada).

### Reglas

- La comisión es un porcentaje configurable sobre el total de la venta; el comprador ve el total y la comisión antes de pagar.
- Al iniciar una compra se crea una venta **pendiente** y su cantidad se aparta de la oferta en la misma operación: la cantidad disponible baja de inmediato, así que dos compras simultáneas no pueden apartar más de lo que hay.
- Una venta pasa a **cerrada** solo cuando el procesador confirma el pago; la cantidad apartada queda vendida. La cantidad se aparta por un plazo fijo de 15 minutos, que también es la expiración de la sesión de pago en el procesador. Un comprador tiene como máximo 3 ventas pendientes a la vez; una compra más se rechaza hasta que alguna se cierre o falle. Si el procesador rechaza el pago o el plazo vence sin confirmación, la venta queda **fallida** y la cantidad apartada vuelve a la oferta.
- Si una confirmación de pago llega para una venta ya fallida, se vuelve a apartar la cantidad si todavía está disponible y la venta queda cerrada. Si ya no está disponible, la plataforma pide al procesador el reembolso completo y la venta queda **reembolsada**. Nunca se vende más de lo disponible.
- Una oferta está **activa** mientras su cantidad disponible sea mayor que cero, y **agotada** cuando es cero. Si una cantidad apartada vuelve, una oferta agotada vuelve a estar activa y a aparecer en la búsqueda.
- No se puede comprar más que la cantidad disponible en ese momento, ni una oferta propia.
- La plataforma no guarda datos de tarjetas; el pago ocurre en el procesador.
- Mientras Q4 no cambie, el procesador corre en modo de prueba.

### Métrica del piloto

- Ventas cerradas acumuladas desde el inicio del piloto y su meta (50 en tres meses, P06).
- Precio por unidad de cada venta cerrada, por producto.

## Criterios de aceptación

- AC-001 Dado un visitante sin cuenta Cuando se registra con nombre y un contacto válido Entonces puede iniciar sesión y tanto comprar como publicar ofertas con la misma cuenta.
- AC-002 Dado un usuario con sesión Cuando publica una oferta con producto, cantidad, unidad, precio por unidad, ubicación y método de entrega Entonces la oferta aparece activa en la búsqueda con esos datos.
- AC-003 Dado un usuario con sesión Cuando intenta publicar una oferta sin método de entrega o con precio o cantidad no positivos Entonces la publicación se rechaza y se indica qué campo falta o es inválido.
- AC-004 Dada una oferta activa de otro vendedor Cuando un comprador elige una cantidad no mayor a la disponible Entonces ve el total, la comisión desglosada y el monto para el vendedor antes de pagar.
- AC-005 Dada una venta pendiente con su cantidad apartada Cuando el procesador de pagos confirma el pago Entonces la venta queda cerrada, la cantidad disponible de la oferta no vuelve a subir y la venta aparece en el historial del comprador y del vendedor.
- AC-006 Dada una venta pendiente con su cantidad apartada Cuando el procesador de pagos rechaza el pago o vence el plazo sin confirmación Entonces la venta queda fallida, la cantidad apartada vuelve a estar disponible y, si la oferta estaba agotada, vuelve a aparecer en la búsqueda.
- AC-007 Dada una oferta Cuando su vendedor intenta comprarla, o un comprador pide más que la cantidad disponible Entonces la compra se rechaza.
- AC-008 Dada una oferta cuya cantidad disponible llega a cero Cuando un comprador busca ese producto Entonces la oferta no aparece y queda como agotada.
- AC-009 Dadas varias ventas cerradas y fallidas Cuando el propietario consulta la métrica del piloto Entonces ve solo las ventas cerradas acumuladas contra la meta de 50 en tres meses y el precio por unidad de cada una por producto.
- AC-010 Dado el despliegue local de la fase 1 Cuando se hace un pago Entonces el procesador corre en modo de prueba y no se mueve dinero real.
- AC-011 Dada una oferta con 10 unidades disponibles Cuando dos compradores inician al mismo tiempo compras de 6 unidades cada uno Entonces solo una venta queda pendiente con 6 unidades apartadas, la otra se rechaza por falta de cantidad y la disponible nunca queda en negativo.
- AC-012 Dada una venta fallida por plazo vencido Cuando llega después la confirmación del pago Entonces la venta queda cerrada si la cantidad sigue disponible, y si no, la plataforma pide el reembolso completo al procesador y la venta queda reembolsada, sin que la cantidad disponible quede en negativo.
- AC-013 Dado un comprador con 3 ventas pendientes Cuando inicia una cuarta compra Entonces la compra se rechaza y no se aparta cantidad; y Dada una venta pendiente Cuando pasan 15 minutos sin confirmación del pago Entonces la venta queda fallida y su cantidad vuelve a la oferta.

## Revisión crítica

- **La meta y el problema no coinciden.** El problema es el precio al productor (P02), pero el éxito es contar ventas (P06). Se pueden cerrar 50 ventas en que el productor gane lo mismo o menos. Por eso la spec registra el precio de cada venta (AC-009), aunque falte con qué compararlo.
- **«Cualquiera vende» y «eliminar intermediarios» se contradicen.** Con P12, el intermediario puede vender en la plataforma. La alternativa es verificar productores; queda excluida del MVP por decisión del propietario y se evalúa con los datos del piloto.
- **El pago adentro es lo más caro y riesgoso del MVP.** Cobrar a nombre de terceros con comisión trae requisitos fiscales y de pagos, y P10 deja sin protección al comprador. Una alternativa más simple sería que la plataforma solo conecte y cada quien pague por fuera, como opción de arranque para medir demanda antes de cobrar. El propietario eligió pagos dentro (P05), así que la spec los conserva con un procesador externo.
- **Sin segmento inicial.** Abrir a todos los compradores (P01) hace más difícil llegar a 50 ventas que enfocarse en un tipo de comprador. Si en el primer mes no hay tracción, conviene enfocar.

### Desacuerdo

Q4 de PLAN-003 (despliegue solo local) es una decisión aprobada, y el piloto con usuarios reales en red (P07) la contradice. El propietario pidió revisar Q4 (P09). Hasta que PLAN-003 cambie, la spec conserva Q4: la fase 1 es local y el procesador corre en modo de prueba (AC-010). Abrir a usuarios reales depende de ese cambio, que incluye dónde se publica, el costo y quién maneja las credenciales de nube.
