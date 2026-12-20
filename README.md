# ForgeMind · A02

API .NET 10 de descubrimiento, solo para pruebas locales. El trabajo se guarda en QUEUED. El Worker llega en A03. Ver [reglas de contribución](CONTRIBUTING.md).

## Ejecución en PowerShell

Desde la raíz de la solución, usar una consola local. El token de demostración solo se mantiene en la sesión. No pegarlo en GitHub.

    dotnet test ForgeMind.slnx -m:1
    $env:LocalUsers__demo = [guid]::NewGuid().ToString("N")
    dotnet run --project src/ForgeMind.Api -- --urls http://127.0.0.1:5168

Abrir la segunda consola desde la primera con `Start-Process powershell` después de definir el token y antes de ejecutar dotnet run. La segunda heredará la variable y podrá ejecutar `./demo.ps1`. Si la política del equipo impide scripts, realizar las llamadas con un cliente HTTP local y Authorization Bearer.

Cada clave de configuración LocalUsers identifica un propietario estable. Usar valores distintos de al menos 32 caracteres aleatorios. No reutilizar el nombre de un propietario para otra persona. La API rechaza credenciales ausentes o ambiguas con 401 y devuelve 404 para recursos de otro propietario. La autenticación local no es adecuada para un despliegue público. No exponer por proxy.

## Datos de prueba

SQLite crea ForgeMind-A02.db sin modificar el archivo de A01. Para SQL Server aplicar infra/initial.sql en una base nueva y definir Storage=SqlServer y ConnectionStrings__Factory fuera del repositorio. No hay migración de datos desde A01. Conservar cualquier base anterior por separado.

La clave de idempotencia se reserva por proyecto y solicitud de análisis. Las revisiones pertenecen a un solo proyecto y los proyectos a un solo propietario. Una repetición idéntica recupera la ejecución. Otra revisión o cambio de TeamEnabled devuelve 409. La entrada de la cola fija los datos de esa revisión, cero herramientas y dos intentos como máximo. Verificar el consumo efectivo en A03.

La CI ejecuta las mismas pruebas en SQLite y SQL Server LocalDB. FORGEMIND_TEST_LOCALDB=1 selecciona una base de prueba temporal con nombre aleatorio por prueba, creada desde el modelo de EF Core y eliminada al terminar. No usa la conexión de la aplicación.
