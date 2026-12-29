#!/usr/bin/env bash
# Configuración de la revisión automática del proyecto (PLAN-003 §6, cambio 2). Lo ejecuta el job config de
# .github/workflows/claude-code-review.yml, que lo lee, igual que la configuración, desde el SHA de la base del evento.
#
# Entrada (variables de entorno), con el directorio actual en la cabeza del PR (historial completo):
#   CONFIG_FILE  la configuración (.github/claude-review.json de la base)
#   BASE_SHA     el SHA de la base del evento
#   OUTPUT_FILE  donde escribir las salidas del job (en Actions, $GITHUB_OUTPUT)
# Sale con 1, y el check claude-review queda en rojo, si la configuración no es válida o si un archivo del diff no
# cae en ninguna área (PLAN-003 §5, condición 2: todo el diff revisado).
set -euo pipefail

if ! jq -e '
    type == "object"
    and ([.project, .rules, .hunt, .report, .blocker] | all(type == "string" and test("\\S")))
    and (.areas | type == "array" and length > 0)
    and (.areas | all(type == "object" and (.area | type == "string" and test("^[a-z0-9-]+$"))))
    and (.areas | all((.title, .paths, .focus) | type == "string" and test("\\S")))
    and ([.areas[].area] | length == (unique | length))' "$CONFIG_FILE" > /dev/null 2>&1; then
  echo "::error::La configuración de la revisión (.github/claude-review.json de la base) no es válida"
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
