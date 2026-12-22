// Aplica a uno o más documentos las reglas de estructura que exige B03 (B00, B-CR-020):
// - el mismo MarkdownValidator que usa el Worker;
// - la regla de PLAN-002 §11.1: la primera línea no vacía de «## Viabilidad» es exactamente
//   GO, GO_WITH_CONDITIONS, VALIDATE_FIRST o NO_GO. Si no, el código es INVALID_VERDICT.
// La importación de A07 no valida la estructura, así que este paso se hace antes de importar.
// Uso, desde la raíz del repositorio: dotnet run docs/evidence/B00/validar.cs -- caso1-con.md caso2-con.md
// Imprime una línea por archivo: OK o los códigos de error. Sale con 1 si alguno falla.
#:project ../../../src/ForgeMind.Application/ForgeMind.Application.csproj

using System.Text;
using ForgeMind.Application;

if (args.Length == 0) { Console.Error.WriteLine("Indica al menos un archivo Markdown."); return 2; }
string[] verdicts = ["GO", "GO_WITH_CONDITIONS", "VALIDATE_FIRST", "NO_GO"];
var failed = false;
foreach (var path in args)
{
    var markdown = File.ReadAllText(path, Encoding.UTF8);
    var errors = new List<string>();
    if (MarkdownValidator.Validate(markdown) is { } error) errors.Add(error);
    if (!verdicts.Contains(Verdict(markdown))) errors.Add("INVALID_VERDICT");
    Console.WriteLine($"{Path.GetFileName(path)}\t{(errors.Count == 0 ? "OK" : string.Join(" | ", errors))}");
    failed |= errors.Count > 0;
}
return failed ? 1 : 0;

// Primera línea no vacía después de «## Viabilidad», sin recortar formato: «**GO**» no es un dictamen válido.
static string? Verdict(string markdown)
{
    var lines = markdown.ReplaceLineEndings("\n").Split('\n');
    var start = Array.FindIndex(lines, l => l.Trim() == "## Viabilidad");
    if (start < 0) return null;
    return lines.Skip(start + 1).Select(l => l.Trim()).FirstOrDefault(l => l.Length > 0) is { } first &&
        !first.StartsWith('#') ? first : null;
}
