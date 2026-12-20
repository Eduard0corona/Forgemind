# ForgeMind · A01
Primera entrega técnica de SPEC-001 v0.2. Solo API local para una persona. La interfaz React y el ejecutor corresponden a tareas posteriores. Una ejecución en QUEUED es el resultado previsto.

## Inicio con .NET 10
Desde la carpeta de la solución, ejecutar en PowerShell

    dotnet test ForgeMind.slnx -m:1
    dotnet run --project src/ForgeMind.Api -- --urls http://127.0.0.1:5168

En otra terminal, desde la misma carpeta

    ./demo.ps1

Copiar la dirección de Location. Reiniciar la API y consultar esa URL para recuperar la misma ejecución. La configuración local crea ForgeMind.db con SQLite. Usar solo datos de prueba. No publicar en Azure ni exponer por proxy hasta implementar autenticación y aislamiento.

## SQL Server
En una base vacía de pruebas, aplicar infra/initial.sql una sola vez. Configurar las variables Storage=SqlServer y ConnectionStrings__Factory con acceso a esa base mediante el entorno, sin versionar secretos. El script proviene del modelo EF Core. No se validó con un servidor SQL en vivo.

## Evidencia y límites
AC-001 y AC-002 · las cinco pruebas iniciales fallaron con HTTP 404. Después de implementar el flujo pasaron las cinco con SQLite. El test de recuperación destruye el host y abre otro sobre el mismo archivo. La validación no invoca modelos. A02 queda pendiente para carreras entre solicitudes, alcance de clave por proyecto, identidad y permisos. El proveedor Mock es una selección registrada. Todavía no se genera contenido.


## Revisión de A01
Ocho pruebas de integración en SQLite cubren el flujo inicial, la consulta de las URL de creación y dos carreras simultáneas con la misma clave dentro de una revisión. Los reintentos idénticos recuperan la ejecución original. Si cambia TeamEnabled la respuesta es 409. A02 ampliará el alcance de la clave y las pruebas a nivel de proyecto.
