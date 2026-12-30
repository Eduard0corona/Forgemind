#!/usr/bin/env bash
# Configuración de la revisión automática del proyecto (PLAN-003 §6, cambio 2). Lo ejecuta el job config de
# .github/workflows/claude-code-review.yml, que lo lee, igual que la configuración, desde el SHA de la base del evento.
#
# Entrada (variables de entorno), con el directorio actual en la cabeza del PR (historial completo):
#   CONFIG_FILE  la configuración (.github/claude-review.json de la base)
#   BASE_SHA     el SHA de la base del evento
#   OUTPUT_FILE  donde escribir las salidas del job (en Actions, $GITHUB_OUTPUT)
# Sale con 1, y el check claude-review queda en rojo, si la configuración no es válida, si el árbol de la cabeza tiene
# una variante de mayúsculas de una ruta protegida o una colisión de mayúsculas (PLAN-003 §5, condición 4), o si un
# archivo del diff no cae en ninguna área (§5, condición 2: todo el diff revisado).
set -euo pipefail

if ! jq -e '
    type == "object"
    and ([.project, .rules, .hunt, .report, .blocker] | all(type == "string" and test("\\S")))
    and (.areas | type == "array" and length > 0)
    and (.areas | all(type == "object" and (.area | type == "string" and test("^[a-z0-9-]+$"))))
    and (.areas | all((.title, .paths, .focus) | type == "string" and test("\\S")))
    and ([.areas[].area] | length == (unique | length))
    and (.protected | type == "array" and length > 0 and length == (unique | length))
    and (.protected | all(type == "string" and test("^/?[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*/?$")
      and (ltrimstr("/") | rtrimstr("/") | split("/") | all(. != "." and . != ".."))))' "$CONFIG_FILE" > /dev/null 2>&1; then
  echo "::error::La configuración de la revisión (.github/claude-review.json de la base) no es válida"
  exit 1
fi

# Rutas protegidas. CODEOWNERS distingue mayúsculas, pero en Windows (NTFS) Claude Code carga .Claude/ o src/claude.md
# como .claude/ y CLAUDE.md. Se revisa todo el árbol de la cabeza, con los nombres reales de git separados por NUL:
# - una variante es una ruta que coincide con un patrón de «protected» sin distinguir mayúsculas, sin los puntos y
#   espacios finales de cada nombre (Windows los ignora) y tomando cada carácter no ASCII como comodín (falla cerrado),
#   pero que no coincide con ningún patrón con la ortografía exacta, que es la que cubre CODEOWNERS;
# - una colisión son dos rutas, o dos carpetas, que en Windows serían la misma.
# Los patrones siguen las reglas de gitignore que usa CODEOWNERS: «/x» y «x/y» se anclan en la raíz; «x» y «x/»
# coinciden en cualquier carpeta; «x/» es una carpeta con todo lo que tiene. Lo que el PR borra ya no está en el árbol.
# Los nombres se imprimen como JSON para que ninguno se lea como un comando de Actions.
tree=$(mktemp)
trap 'rm -f "$tree"' EXIT
if ! git ls-tree -r -z --full-tree --name-only HEAD > "$tree"; then
  echo "::error::No se pudo leer el árbol de la cabeza del PR"
  exit 1
fi
if ! problems=$(jq -rRs --slurpfile cfg "$CONFIG_FILE" '
    def norm: ascii_downcase | sub("[. ]+$"; "");
    def loose_eq($p): (norm | explode) as $a | ($p | ascii_downcase | explode) as $b
      | ($a | length) == ($b | length) and all(range(0; $a | length); $a[.] == $b[.] or $a[.] > 127);
    def seg_eq($s; $p; $loose): if $loose then ($s | loose_eq($p)) else $s == $p end;
    def pattern: { dir: endswith("/"),
      anchored: (startswith("/") or (ltrimstr("/") | rtrimstr("/") | contains("/"))),
      segs: (ltrimstr("/") | rtrimstr("/") | split("/")) };
    def hits($P; $loose): . as $S | ($P.segs | length) as $n
      | any(range(0; if $P.anchored then 1 else ($S | length) end); . as $i
        | (($S | length) - $i) as $rest
        | (if $P.dir then $rest > $n else $rest >= $n end)
          and all(range(0; $n); seg_eq($S[$i + .]; $P.segs[.]; $loose)));
    ($cfg[0].protected | map(pattern)) as $pats
    | split("\u0000") | map(select(length > 0)) as $paths
    | ($paths[] | split("/") as $S
        | select(any($pats[]; . as $P | $S | hits($P; true)) and (any($pats[]; . as $P | $S | hits($P; false)) | not))
        | "Variante de una ruta protegida: \(tojson)"),
      ([$paths[] | split("/") | range(1; length + 1) as $k | .[0:$k] | join("/")] | unique
        | group_by(split("/") | map(norm) | join("/"))[] | select(length > 1)
        | "Colisión de mayúsculas: \(map(tojson) | join(", "))")
  ' "$tree"); then
  echo "::error::No se pudieron revisar las rutas protegidas"
  exit 1
fi
if [ -n "$problems" ]; then
  echo "::error::El árbol del PR tiene variantes de mayúsculas de rutas protegidas o colisiones que CODEOWNERS no cubre:"
  printf '%s\n' "$problems"
  exit 1
fi

# Cobertura: cada archivo que cambia el PR tiene que caer en al menos un área. Sin detección de renombres, el origen
# de un archivo movido aparece como borrado y también tiene que estar cubierto. --ignore-submodules=none evita que un
# .gitmodules del PR (ignore = all) esconda el cambio de un submódulo.
base=$(git merge-base "$BASE_SHA" HEAD)
changed=$(git diff --ignore-submodules=none --no-renames --name-only "$base" HEAD | sort -u)
covered=$(jq -r '.areas[].paths' "$CONFIG_FILE" | while IFS= read -r paths; do
  read -ra spec <<<"$paths"
  git diff --ignore-submodules=none --no-renames --name-only "$base" HEAD -- "${spec[@]}"
done | sort -u)
uncovered=$(comm -23 <(printf '%s\n' "$changed" | sed '/^$/d') <(printf '%s\n' "$covered" | sed '/^$/d'))
if [ -n "$uncovered" ]; then
  echo "::error::Archivos del diff que no caen en ninguna área de la revisión; se quedarían sin revisar:"
  printf '%s\n' "$uncovered"
  exit 1
fi

{
  echo "areas=$(jq -c '.areas' "$CONFIG_FILE")"
  echo "area_ids=$(jq -r '[.areas[].area] | join(" ")' "$CONFIG_FILE")"
  echo "count=$(jq '.areas | length' "$CONFIG_FILE")"
  for key in project rules hunt report blocker; do
    delimiter=$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid)
    echo "$key<<$delimiter"
    jq -r --arg key "$key" '.[$key]' "$CONFIG_FILE"
    echo "$delimiter"
  done
} >> "$OUTPUT_FILE"
jq -r '.areas[] | "- \(.area): \(.paths)"' "$CONFIG_FILE"
