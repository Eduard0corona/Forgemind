#!/bin/bash
# uso: run.sh <escenario> <reintentos> [formato]
set -u
sc=$1; rt=$2; fmt=${3:-stream-json}; lab=$(cd "$(dirname "$0")" && pwd)
out="$lab/out/$sc-r$rt"; rm -rf "$out"; mkdir -p "$out/home" "$out/cfg" "$out/work"
port=$((20000 + RANDOM % 20000)); pport=$((port+1))
node "$lab/mock.js" $port $pport $sc "$out/server.jsonl" & srv=$!
sleep 0.5
echo "Eres un asistente de prueba. Responde OK." > "$out/sys.txt"
cd "${WORKDIR:-$out/work}"
start=$(date +%s%3N)
echo "Responde OK." | env -i PATH=/opt/node22/bin:/usr/bin:/bin HOME="$out/home" \
  CLAUDE_CONFIG_DIR="$out/cfg" CLAUDE_CODE_OAUTH_TOKEN="sk-ant-oat01-FICTICIO-LAB-0000000000000000000000000000" \
  ANTHROPIC_BASE_URL="http://127.0.0.1:$port" HTTPS_PROXY="http://127.0.0.1:$pport" HTTP_PROXY="http://127.0.0.1:$pport" \
  NO_PROXY="127.0.0.1,localhost" CLAUDE_CODE_MAX_RETRIES=$rt DISABLE_AUTOUPDATER=1 ${EXTRA_ENV:-} \
  timeout 180 claude -p --verbose --output-format $fmt --tools "" --strict-mcp-config --max-turns 1 \
  --no-session-persistence --model claude-sonnet-5-6 --system-prompt-file "$out/sys.txt" ${EXTRA_ARGS:-} > "$out/cli.out" 2> "$out/cli.err"
echo "exit=$? ms=$(( $(date +%s%3N) - start ))" > "$out/exit.txt"
kill $srv 2>/dev/null; wait $srv 2>/dev/null
msgs=$(grep -c '"path":"/v1/messages' "$out/server.jsonl" 2>/dev/null; true)
retries=$(grep -c '"subtype":"api_retry"' "$out/cli.out" 2>/dev/null; true)
ext=$(grep -c '"kind":"proxy' "$out/server.jsonl" 2>/dev/null; true)
echo "$sc r=$rt $(cat $out/exit.txt) messages_requests=$msgs api_retry_events=$retries external_attempts=$ext"
