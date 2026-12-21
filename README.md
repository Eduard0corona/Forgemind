# ForgeMind · A07

API y Worker de desarrollo local. La simulación verifica la cola y la recuperación. El archivo emitido es SIMULATED y DRAFT. COMPLETED indica que terminó el procesamiento técnico. El simulador v2 aplica reglas explícitas a campos estructurados. A05 valida el contenido Markdown. Ver [reglas de contribución](CONTRIBUTING.md).

## Interfaz local de A07

Iniciar la API y el Worker según las instrucciones de SQLite con una misma base nueva. El script demo.ps1 es opcional. En otra consola, con Node.js 24, ejecutar desde la raíz del repositorio:

    cd factory-web
    npm ci
    npm run build
    npm run dev

Abrir http://127.0.0.1:5173 e introducir el valor de FORGEMIND_DEMO_TOKEN sin el prefijo Bearer. Mantener la API y Vite en loopback. El servidor web local reenvía /api a la API en el puerto 5168.

Crear un proyecto, guardar una idea y seleccionar **Analizar versión guardada**. Abrir el documento para leer las preguntas. Registrar las respuestas y actualizar el contexto estructurado si cambia una decisión. El simulador incorpora respuestas literales y toma el dictamen de los campos estructurados. Guardar una versión nueva y lanzar su análisis. Elegir una versión en el historial para inspeccionar su propio documento.

La versión vigente tiene el mayor número por idea. Una restricción única evita que dos ediciones de la misma base se guarden simultáneamente. Si otra pestaña guarda primero, la API devuelve 409. El borrador en conflicto permanece en memoria hasta cambiar de idea, salir o recargar.

### Importar y descargar para Obsidian

En **Historial**, elige la versión a la que corresponde el documento, incluso si ya existe otra versión más reciente. Usa **Importar Markdown**, elige el motor declarado y pega el texto o selecciona un archivo .md en UTF-8. Revisa el contenido antes de guardar.

La importación crea un borrador IMPORTED independiente. Se conserva el contenido bajo un encabezado con la revisión y la procedencia declarada sin verificar. Se admite texto parcial. La importación no llama a proveedores, no asigna un dictamen y no sustituye los resultados SIMULATED. La vista previa muestra texto literal.

Si se rechaza el archivo, guardar queda bloqueado hasta cargar uno válido o confirmar el regreso al texto. Al conservar el texto se restablece el motor a Desconocido.

La web envía un UUID en `Idempotency-Key` y lo conserva al reintentar el mismo envío dentro del diálogo. Tras una respuesta perdida, reintentar sin modificar nada devuelve el mismo documento (201). En el mismo proyecto, reutilizar la clave con otra revisión, texto o motor devuelve 409. Una clave inválida devuelve 400. Por compatibilidad, las llamadas directas sin clave crean un documento por solicitud. Si cierras el diálogo, recargas la página o envías cambios, revisa primero el historial para evitar duplicados.

Para guardar una nota en Obsidian, selecciona **Descargar Markdown** en el documento deseado y coloca el archivo .md en tu bóveda. El nombre incluye el origen y un identificador único. Solo importa contenido de confianza en aplicaciones externas. La sincronización Git y la aprobación de implementación quedan fuera de esta entrega.

### Prueba web de A07

Con Chrome instalado, desde la raíz del repositorio:

    dotnet build ForgeMind.slnx -c Release
    cd factory-web
    npm ci
    npm test

La prueba inicia servicios temporales en los puertos locales 15168 y 15173. Usa una base SQLite aislada y una clave aleatoria. Verifica AC-012, AC-018, AC-021, AC-023 y AC-024. Para conservar ambas descargas de prueba, definir FORGEMIND_EVIDENCE_DIR con una ruta absoluta antes de ejecutar npm test.

## Demostración con SQLite

Desde la raíz del repositorio en PowerShell, con .NET 10. Cada proceso recibe la misma ruta absoluta de base de datos. La API inicializa el esquema. Los archivos anteriores se conservan por separado.

    dotnet test ForgeMind.slnx -m:1
    $env:Storage = "Sqlite"
    $env:ConnectionStrings__Factory = "Data Source=$(Join-Path $PWD 'ForgeMind-A07.db')"
    $ownerId = "feab5041-07be-4692-958c-a101756d2c2c"
    $env:FORGEMIND_DEMO_TOKEN = [guid]::NewGuid().ToString("N")
    Set-Item -Path "Env:LocalUsers__$ownerId" -Value $env:FORGEMIND_DEMO_TOKEN
    Start-Process powershell
    dotnet run --project src/ForgeMind.Api -- --urls http://127.0.0.1:5168

En la segunda consola, cuando la API esté disponible, ejecutar `./demo.ps1`. Sin Worker se verá QUEUED. Guardar la URL de la ejecución. Desde una tercera consola en la misma carpeta iniciar el Worker sin credenciales de usuario.

    $env:Storage = "Sqlite"
    $env:ConnectionStrings__Factory = "Data Source=$(Join-Path $PWD 'ForgeMind-A07.db')"
    dotnet run --project src/ForgeMind.Worker

En la segunda consola consultar la URL guardada y descargar el borrador al terminar.

    $headers = @{Authorization="Bearer $env:FORGEMIND_DEMO_TOKEN"}
    $executionId = [guid](Read-Host "Identificador de la ejecución")
    $url = "http://127.0.0.1:5168/api/executions/$executionId"
    $state = Invoke-RestMethod -Headers $headers -Uri $url
    if ($state.artifactId) {
        Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri "http://127.0.0.1:5168/api/artifacts/$($state.artifactId)" -OutFile "$($state.artifactId).md"
    }

## Descubrimiento simulado

POST /api/projects/{projectId}/ideas acepta un bloque discovery opcional. El simulador no extrae automáticamente datos del texto ni consulta fuentes. Sin datos estructurados genera preguntas y deja el dictamen en VALIDATE_FIRST.

```json
{
  "name": "Catálogo",
  "idea": "Reducir el tiempo de alta de proveedores",
  "discovery": {
    "actor": "Comprador",
    "action": "registrar un proveedor",
    "successMetric": "Alta en dos minutos",
    "requiredCloud": "Azure",
    "proposedCloud": "AWS",
    "monthlyBudgetMxn": 500,
    "minimumMonthlyCostMxn": 350,
    "unverifiedClaim": "Ahorro del 75%"
  }
}
```

1. Si el costo mínimo mensual declarado supera el presupuesto, el simulador devuelve NO_GO para el alcance actual. Los importes deben ser no negativos.
2. Si faltan actor, tarea o indicador, o las nubes declaradas difieren, devuelve VALIDATE_FIRST. Compara nombres sin distinguir mayúsculas y recorta espacios exteriores. La alternativa nunca sustituye la decisión.
3. En otro caso devuelve GO_WITH_CONDITIONS para ensayar un piloto. Si faltan importes indica que falta evaluar el costo.

Al solicitar el análisis con provider Mock, teamEnabled agrega o quita las perspectivas simuladas sin cambiar las reglas. El ejemplo devuelve VALIDATE_FIRST. GET /api/executions/{id} muestra verdict cuando el borrador está disponible. El dictamen se almacena junto con la respuesta antes de VALIDATING. Ningún dictamen autoriza la implementación ni afecta por sí solo el estado COMPLETED.

## Recuperación

- Cada paso reclama una ejecución con un token exclusivo y vigencia de 60 segundos. Los procesos comparten base y requieren relojes sincronizados. No hay renovación para esta simulación breve.
- Una interrupción antes de guardar la respuesta puede consumir otro intento del simulador. Hay dos intentos como máximo. Nunca usar este mecanismo de repetición para proveedores de pago.
- La respuesta se confirma junto con VALIDATING. Al continuar desde esa etapa no se vuelve a invocar al proveedor. Se validan las once secciones y los criterios antes de publicar.
- El archivo y COMPLETED se confirman en una misma transacción. Un fallo conserva la etapa previa para recuperarla tras vencer el turno.

## Identidad y datos

LocalUsers usa GUID estables y no vacíos en formato D como claves. El GUID del ejemplo identifica al propietario de demostración y no es una credencial. Para cada usuario nuevo generar una vez un GUID distinto y conservarlo. Cambiar el token sin cambiar el GUID conserva el acceso. Los alias de texto como LocalUsers__demo ya no se admiten. Usar tokens distintos de al menos 32 caracteres aleatorios. La API rechaza credenciales ausentes o ambiguas con 401 y devuelve 404 para recursos de otro propietario. La autenticación local no es adecuada para un despliegue público. No exponer por proxy.

## Datos de prueba

SQLite crea ForgeMind-A07.db sin modificar los archivos de A01 a A06. Para SQL Server aplicar infra/initial.sql en una base nueva y definir Storage=SqlServer y ConnectionStrings__Factory fuera del repositorio. Se requiere una base nueva incluso si probaste A07 antes de que se agregaran las columnas ImportProjectId e ImportKey. En ese caso, configura otro nombre de base en la API y el Worker. No ejecutar el script sobre esquemas anteriores. La conversión de nombres a GUID requiere un mapeo explícito y no se ejecuta automáticamente. Conservar cualquier base anterior por separado.

La clave de idempotencia se reserva por propietario, proyecto, operación y clave enviada. Las revisiones pertenecen a un solo proyecto y los proyectos a un solo propietario. Una repetición idéntica recupera la ejecución. Una clave existente con otra revisión, proveedor o TeamEnabled devuelve 409. Para una clave nueva solo se admite Mock. Los campos revisionId, provider y teamEnabled son obligatorios. Un campo omitido o nulo devuelve 400 antes de reservar la clave. La entrada de la cola fija los datos de esa revisión, cero herramientas y dos intentos como máximo. El Worker admite únicamente el simulador local.

La CI ejecuta las mismas pruebas en SQLite y SQL Server LocalDB. FORGEMIND_TEST_LOCALDB=1 selecciona una base de prueba temporal con nombre aleatorio por prueba, creada desde el modelo de EF Core y eliminada al terminar. No usa la conexión de la aplicación.
