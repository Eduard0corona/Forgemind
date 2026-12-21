namespace ForgeMind.Application;

public static class MarkdownValidator
{
    static readonly string[] Titles =
    [
        "Problema y usuario", "Supuestos y evidencia", "Puntos ciegos", "Oportunidades",
        "Viabilidad", "MVP y exclusiones", "Roadmap", "Preguntas abiertas", "SPEC-001",
        "Criterios de aceptación", "Revisión crítica"
    ];

    // Only emit known titles and error codes. The reason is exposed through the API.
    public static string? Validate(string? markdown)
    {
        if (string.IsNullOrWhiteSpace(markdown)) return "EMPTY_RESPONSE";
        var errors = new HashSet<string>();
        var seen = new HashSet<string>();
        var criteria = new HashSet<string>();
        int highest = -1;
        string? section = null;
        bool content = false;
        char fence = default;
        int width = 0;

        void CheckContent()
        {
            if (section != null && !content) errors.Add($"EMPTY: {section}");
        }

        using var reader = new StringReader(markdown);
        while (reader.ReadLine() is { } raw)
        {
            var line = raw.TrimStart(' ');
            bool indented = raw.Length - line.Length >= 4 || line.StartsWith('\t');
            if (width > 0)
            {
                if (!indented && line.Length >= width && line.TakeWhile(c => c == fence).Count() >= width
                    && line.TrimStart(fence).Trim().Length == 0) width = 0;
                continue;
            }
            if (string.IsNullOrWhiteSpace(line)) continue;
            if (indented)
            {
                // MockProvider renders user-supplied text as indented literal blocks.
                content = true;
                continue;
            }
            if (line.StartsWith("```") || line.StartsWith("~~~"))
            {
                fence = line[0];
                width = line.TakeWhile(c => c == fence).Count();
                continue;
            }
            if (line == "##" || line.StartsWith("## ") || line.StartsWith("##\t"))
            {
                CheckContent();
                content = false;
                var title = line[2..].Trim();
                int index = Array.IndexOf(Titles, title);
                if (index < 0)
                {
                    errors.Add(title.Length == 0 ? "EMPTY_TITLE" : "EXTRA_TITLE");
                    section = null;
                    continue;
                }
                section = title;
                if (!seen.Add(title)) errors.Add($"DUPLICATE: {title}");
                if (index < highest) errors.Add($"ORDER: {Titles[highest]} / {title}");
                highest = Math.Max(highest, index);
                continue;
            }
            if (line.StartsWith('#') && (line.TrimStart('#') is "" or [' ' or '\t', ..])) continue;
            content = true;
            if (section == "Criterios de aceptación" && line.StartsWith("- AC-", StringComparison.Ordinal))
            {
                if (line.Length < 10 || !line[5..8].All(char.IsAsciiDigit)
                    || line[8] != ' ' || string.IsNullOrWhiteSpace(line[9..]) || !criteria.Add(line[2..8]))
                    errors.Add("INVALID_ID: Criterios de aceptación");
            }
        }
        CheckContent();
        if (width > 0) errors.Add($"UNCLOSED_FENCE: {section}");
        foreach (var title in Titles)
            if (!seen.Contains(title)) errors.Add($"MISSING: {title}");
        if (criteria.Count < 2) errors.Add("INSUFFICIENT_IDS: Criterios de aceptación");
        return errors.Count == 0 ? null : string.Join(" | ", errors);
    }
}
