#!/usr/bin/env bash
# Veredicto de la revisión automática (PLAN-003 §5, condición 2, y §6, cambio 3). Lo ejecuta el job claude-review de
# .github/workflows/claude-code-review.yml, que lo lee desde la rama base y no desde la cabeza del PR: un PR no puede
# cambiar cómo se juzga su propia revisión.
#
# Entrada (variables de entorno):
#   RESULTS_DIR   carpeta con un <área>.json por área (lo que guarda cada job review)
#   REVIEW_AREAS  ids de las áreas de la configuración, separados por espacios
#   HEAD_SHA      commit revisado, para el registro del resumen
#   BODY_FILE     dónde escribir el cuerpo del comentario de resumen
# Salida: el cuerpo en BODY_FILE y el código de salida del check. Sale con 1 con algún BLOCKER o MAJOR, con la
# revisión incompleta (un área falló, faltó su resultado o dejó archivos sin revisar) o con un área en la que Claude
# no corrió; con 0 solo cuando la revisión cubrió todo el diff sin BLOCKER ni MAJOR.
set -euo pipefail

marker='<!-- claude-code-review -->'
read -ra areas <<<"${REVIEW_AREAS:-}"
# Sin áreas configuradas (el job config falló o no corrió) no hubo revisión: nunca cuenta como «sin cambios».
if [ "${#areas[@]}" -eq 0 ]; then
  printf '%s\n%s\n\n%s\n' "$marker" "**Revisión no realizada**: no hay áreas de revisión (el job \`config\` falló o no corrió)." \
    "Commit evaluado: \`${HEAD_SHA:-}\`" > "$BODY_FILE"
  echo "::error::No hay áreas de revisión: el job config falló o no corrió, así que el PR no se revisó"
  exit 1
fi
# Solo cuentan los resultados de las áreas de la configuración. Un resultado de otra área no se suma: hace fallar la
# revisión, porque no se sabe de dónde salió.
extra=()
for file in "$RESULTS_DIR"/*.json; do
  [ -e "$file" ] || continue
  area=$(basename "$file" .json)
  [[ " ${areas[*]} " == *" $area "* ]] || extra+=("$area")
done
# Un área sin resultado, con un archivo que no es JSON o cuyo campo area no coincide con su nombre cuenta como fallida.
RESULT=$(for area in "${areas[@]}"; do
  file="$RESULTS_DIR/$area.json"
  if [ -f "$file" ] && jq -e --arg area "$area" 'type == "object" and .area == $area' "$file" > /dev/null 2>&1; then
    cat "$file"
  else
    jq -n --arg area "$area" '{area: $area, title: $area, status: "failed"}'
  fi
done | jq -s '.')

# Un resultado «reviewed» que no cumple el esquema, o un estado que no se conoce, cuenta como área fallida: el
# veredicto falla cerrado. Lo que quede en skipped hace incompleta el área, diga lo que diga la bandera. Un área
# fallida hace incompleta toda la revisión.
RESULT=$(jq '
  def count: type == "number" and . >= 0 and . == floor;
  def valid: (.blocker | count) and (.major | count) and (.minor | count)
    and (.incomplete | type == "boolean") and (.skipped | type == "array") and (.summary | type == "string");
  map(if (.status == "reviewed" and (valid | not))
         or ((.status | IN("reviewed", "empty", "not-run", "failed")) | not)
      then {area, title: (.title // .area), status: "failed"} else . end)
  | map(if .status == "reviewed" then
        .incomplete = ((.skipped // [] | length) > 0 or .incomplete)
      else . end)
  | {
      areas: .,
      blocker: (map(select(.status == "reviewed") | .blocker) | add // 0),
      major: (map(select(.status == "reviewed") | .major) | add // 0),
      minor: (map(select(.status == "reviewed") | .minor) | add // 0),
      incomplete: any(.[]; .status == "failed" or (.status == "reviewed" and .incomplete)),
      not_run: any(.[]; .status == "not-run")
    }' <<<"$RESULT")

jq -r --arg m "$marker" --arg sha "${HEAD_SHA:-}" '
  "\($m)\n**BLOCKER** \(.blocker) · **MAJOR** \(.major) · **MINOR** \(.minor)\n\nCommit evaluado: `\($sha)`"
  + (if .incomplete then
      "\n\n**Revisión incompleta**: los conteos cubren solo lo revisado. Sin revisar:\n"
      + ([.areas[] | select(.status == "failed") | "- \(.title): su revisión falló (ver el job `review (\(.area))`)"]
         + [.areas[] | select(.status == "reviewed") | (.skipped // [])[] | "- \(.)"]
         | join("\n"))
    else "" end)
  + (if .not_run then
      "\n\nClaude no corrió en: "
      + ([.areas[] | select(.status == "not-run") | .title] | join(", "))
      + ". La action solo corre cuando el workflow del PR es idéntico al de `main`: un PR que lo cambia queda sin revisión automática y necesita una revisión independiente (CONTRIBUTING.md, paso 4)."
    else "" end)
  + ([.areas[] | select(.status == "reviewed") | "\n\n### \(.title)\n\n\(.summary)"] | join(""))
  + (if all(.areas[]; .status == "empty") then "\n\nEl PR no tiene cambios que revisar." else "" end)
  + (if any(.areas[]; .status == "empty") and any(.areas[]; .status != "empty") then
      "\n\nSin cambios en: " + ([.areas[] | select(.status == "empty") | .title] | join(", ")) + "."
    else "" end)' <<<"$RESULT" > "$BODY_FILE"
if [ "${#extra[@]}" -gt 0 ]; then
  printf '\n\n**Revisión no confiable**: hay un resultado ajeno a la configuración (%s).\n' "${extra[*]}" >> "$BODY_FILE"
fi

status=0
if [ "${#extra[@]}" -gt 0 ]; then
  echo "::error::Hay un resultado ajeno a la configuración de la revisión: ${extra[*]}"
  status=1
fi
if jq -e '.blocker > 0' <<<"$RESULT" > /dev/null; then
  echo "::error::La revisión de Claude reportó hallazgos BLOCKER"
  status=1
fi
if jq -e '.major > 0' <<<"$RESULT" > /dev/null; then
  echo "::error::La revisión de Claude reportó hallazgos MAJOR"
  status=1
fi
if jq -e '.incomplete' <<<"$RESULT" > /dev/null; then
  echo "::error::La revisión de Claude quedó incompleta: parte del diff no se revisó (ver el comentario de resumen)"
  status=1
fi
if jq -e '.not_run' <<<"$RESULT" > /dev/null; then
  echo "::error::Claude no corrió en al menos un área: el PR necesita una revisión independiente"
  status=1
fi
exit "$status"
