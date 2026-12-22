// Aplica a uno o más documentos el mismo MarkdownValidator que usa el Worker (B00, B-CR-020).
// La importación de A07 no valida la estructura, así que este paso se hace antes de importar.
// Uso, desde la raíz del repositorio: dotnet run docs/evidence/B00/validar.cs -- caso1-con.md caso2-con.md
// Imprime una línea por archivo: OK o los códigos de error del validador. Sale con 1 si alguno falla.
#:project ../../../src/ForgeMind.Application/ForgeMind.Application.csproj

using System.Text;
using ForgeMind.Application;

if (args.Length == 0) { Console.Error.WriteLine("Indica al menos un archivo Markdown."); return 2; }
var failed = false;
foreach (var path in args)
{
    var error = MarkdownValidator.Validate(File.ReadAllText(path, Encoding.UTF8));
    Console.WriteLine($"{Path.GetFileName(path)}\t{error ?? "OK"}");
    failed |= error != null;
}
return failed ? 1 : 0;
