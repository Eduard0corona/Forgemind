# ForgeMind · A02

API .NET 10 de descubrimiento, solo para pruebas locales. El trabajo se guarda en QUEUED. El Worker llega en A03. Ver [reglas de contribución](CONTRIBUTING.md).

## Ejecución en PowerShell

Desde la raíz de la solución, usar una consola local. El token de demostración solo se mantiene en la sesión. No pegarlo en GitHub.

    dotnet test ForgeMind.slnx -m:1
    $ownerId = "feab5041-07be-4692-958c-a101756d2c2c"
    $env:FORGEMIND_DEMO_TOKEN = [guid]::NewGuid().ToString("N")
    Set-Item -Path "Env:LocalUsers__$ownerId" -Value $env:FORGEMIND_DEMO_TOKEN
    Start-Process powershell
    dotnet run --project src/ForgeMind.Api -- --urls http://127.0.0.1:5168

La segunda consola hereda el token. Cuando la API esté lista, ejecutar `./demo.ps1` en esa consola. Si la política del equipo impide scripts, realizar las llamadas con un cliente HTTP local y Authorization Bearer.

LocalUsers usa GUID estables y no vacíos en formato D como claves. El GUID del ejemplo identifica al propietario de demostración y no es una credencial. Para cada usuario nuevo generar una vez un GUID distinto y conservarlo. Cambiar el token sin cambiar el GUID conserva el acceso. Los alias de texto como LocalUsers__demo ya no se admiten. Usar tokens distintos de al menos 32 caracteres aleatorios. La API rechaza credenciales ausentes o ambiguas con 401 y devuelve 404 para recursos de otro propietario. La autenticación local no es adecuada para un despliegue público. No exponer por proxy.

## Datos de prueba

SQLite crea ForgeMind-A02-v2.db sin modificar los archivos de A01 ni de A02 anterior. Para SQL Server aplicar infra/initial.sql en una base nueva y definir Storage=SqlServer y ConnectionStrings__Factory fuera del repositorio. Se requiere una base nueva para este prototipo. No ejecutar el script sobre esquemas anteriores. La conversión de nombres a GUID requiere un mapeo explícito y no se ejecuta automáticamente. Conservar cualquier base anterior por separado.

La clave de idempotencia se reserva por propietario, proyecto, operación y clave enviada. Las revisiones pertenecen a un solo proyecto y los proyectos a un solo propietario. Una repetición idéntica recupera la ejecución. Una clave existente con otra revisión, proveedor o TeamEnabled devuelve 409. Para una clave nueva solo se admite Mock. Los campos revisionId, provider y teamEnabled son obligatorios. Un campo omitido o nulo devuelve 400 antes de reservar la clave. La entrada de la cola fija los datos de esa revisión, cero herramientas y dos intentos como máximo. Verificar el consumo efectivo en A03.

La CI ejecuta las mismas pruebas en SQLite y SQL Server LocalDB. FORGEMIND_TEST_LOCALDB=1 selecciona una base de prueba temporal con nombre aleatorio por prueba, creada desde el modelo de EF Core y eliminada al terminar. No usa la conexión de la aplicación.
