using Markdig;
using Markdig.Syntax;
using Markdig.Syntax.Inlines;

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

        void CheckContent()
        {
            if (section != null && !content) errors.Add($"EMPTY: {section}");
        }

        MarkdownDocument document;
        try
        {
            document = Markdown.Parse(markdown);
        }
        catch (ArgumentException)
        {
            // Markdig rejects excessive nesting. Use the bounded correction path
            // instead of repeatedly reclaiming the same VALIDATING checkpoint.
            return "MARKDOWN_PARSE_ERROR";
        }
        if (document.Descendants<FencedCodeBlock>().Any(f => f.ClosingFencedCharCount == 0))
            errors.Add("UNCLOSED_FENCE");

        // Only document-level headings and lists define the contract.
        foreach (var block in document)
        {
            if (block is HeadingBlock { Level: 2 } heading)
            {
                CheckContent();
                content = false;
                var title = heading.Inline?.FirstChild is LiteralInline { NextSibling: null } literal
                    ? literal.Content.ToString().Trim() : "";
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
            content |= HasContent(block);
            if (section == "Criterios de aceptación" && block is ListBlock { BulletType: '-' } list)
            {
                foreach (var item in list.OfType<ListItemBlock>())
                {
                    if (item.Count == 0 || item[0] is not ParagraphBlock paragraph ||
                        paragraph.Inline?.FirstChild is not LiteralInline prefix) continue;
                    var text = prefix.Content.ToString();
                    if (!text.StartsWith("AC-", StringComparison.Ordinal)) continue;
                    if (text.Length < 7 || !text[3..6].All(char.IsAsciiDigit) || text[6] != ' ' ||
                        !HasText(paragraph.Inline, 7) || !criteria.Add(text[..6]))
                        errors.Add("INVALID_ID: Criterios de aceptación");
                }
            }
        }
        CheckContent();
        foreach (var title in Titles)
            if (!seen.Contains(title)) errors.Add($"MISSING: {title}");
        if (criteria.Count < 2) errors.Add("INSUFFICIENT_IDS: Criterios de aceptación");
        return errors.Count == 0 ? null : string.Join(" | ", errors);
    }

    static bool HasContent(Block block) => block switch
    {
        CodeBlock code => !string.IsNullOrWhiteSpace(code.Lines.ToString()),
        ParagraphBlock { Inline: { } inline } => HasText(inline),
        ContainerBlock container => container.Any(HasContent),
        _ => false
    };

    static bool HasText(ContainerInline inline, int skipPrefix = 0)
    {
        foreach (var node in inline)
        {
            if (node is LiteralInline literal && !string.IsNullOrWhiteSpace(literal.Content.ToString()[skipPrefix..]))
                return true;
            if (node is CodeInline code && !string.IsNullOrWhiteSpace(code.Content)) return true;
            if (node is AutolinkInline link && !string.IsNullOrWhiteSpace(link.Url)) return true;
            if (node is HtmlEntityInline entity && !string.IsNullOrWhiteSpace(entity.Transcoded.ToString())) return true;
            if (node is ContainerInline child && HasText(child)) return true;
            skipPrefix = 0;
        }
        return false;
    }
}
