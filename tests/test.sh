#!/usr/bin/env bash
# Runs the tool against made-up transcripts in a temporary directory.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tool="$root/thread_user_prompts.sh"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/config/projects/demo" "$work/extra/deep/er"
export CLAUDE_CONFIG_DIR="$work/config"
export THREAD_TRANSCRIPT_DIRS="$work/nowhere:$work/extra"
fails=0

check() {  # label, expected, actual
  if [ "$2" = "$3" ]; then echo "[OK] $1"; else echo "[FAIL] $1: want <$2> got <$3>"; fails=$((fails + 1)); fi
}
q() { jq -r "$1" <<<"$out"; }
run() { set +e; out=$("$tool" "$@" 2>"$work/err"); rc=$?; set -e; }

cat >"$work/config/projects/demo/main.jsonl" <<'JSONL'
{"type":"user","timestamp":"2026-02-01T01:00:00Z","message":{"role":"user","content":"<system-reminder>\nnoise\n</system-reminder>\nplant the tomatoes"}}
{"type":"user","timestamp":"2026-02-01T01:01:00Z","message":{"role":"user","content":[{"type":"tool_result","content":"ok"}]}}
{"type":"user","timestamp":"2026-02-01T01:02:00Z","message":{"role":"user","content":[{"type":"text","text":"<system-reminder>x</system-reminder>"},{"type":"text","text":"water them daily"}]}}
{"type":"user","timestamp":"2026-02-01T01:03:00Z","message":{"role":"user","content":"The session \"Shed\" you started (local_0) finished a turn."}}
{"type":"user","timestamp":"2026-02-01T01:03:10Z","message":{"role":"user","content":"This session is being continued from a previous conversation."}}
{"type":"user","timestamp":"2026-02-01T01:03:20Z","message":{"role":"user","content":"[Request interrupted by user]"}}
{"type":"user","timestamp":"2026-02-01T01:04:00Z","isMeta":true,"message":{"role":"user","content":"meta line"}}
{"type":"user","timestamp":"2026-02-01T01:05:00Z","isSidechain":true,"message":{"role":"user","content":"subagent prompt"}}
{"type":"attachment","timestamp":"2026-02-01T01:06:00Z","attachment":{"type":"queued_command","prompt":"label the pots"}}
{"type":"user","timestamp":"2026-02-01T01:07:00Z","message":{"role":"user","content":"<cross-session-message from=\"local_0\">order seeds</cross-session-message>"}}
{"type":"user","timestamp":"2026-02-01T01:08:00Z","message":{"role":"user","content":"<side-sessions-event>idle</side-sessions-event>"}}
{"type":"user","timestamp":"2026-02-01T01:09:00Z","message":{"role":"user","content":"<task-notification>finished</task-notification>"}}
{"type":"user","timestamp":"2026-02-01T01:10:00Z","message":{"role":"user","content":"<ci-monitor-event>red</ci-monitor-event>"}}
{"type":"user","timestamp":"2026-02-01T01:11:00Z","message":{"role":"user","content":"<command-message>weed is running</command-message>\n<command-name>/weed</command-name>\n<command-args>north bed</command-args>"}}
{"type":"user","timestamp":"2026-02-01T01:12:00Z","message":{"role":"user","content":[{"type":"tool_result","content":"The user answered: \"Which bed?\"=\"the south one\". Read the answers carefully and follow them."}]}}
{"type":"user","timesta
JSONL
echo '{"type":"user","timestamp":"2026-01-01T00:00:00Z","message":{"role":"user","content":"an older ask"}}' \
  >"$work/extra/deep/er/old.jsonl"

cat >"$work/all.json" <<'JSON'
{"name":"garden","threads":[{"cc_session_id":"main","title":"Beds","ssid":"a"},{"cc_session_id":"old"}]}
JSON
run "$work/all.json"
check "exit 0 when every transcript is found" 0 "$rc"
check "typed, queued and slash command prompts, oldest first" \
  "an older ask|plant the tomatoes|water them daily|label the pots|/weed north bed" \
  "$(q '[.prompts[] | select(.kind == "user") | .text] | join("|")')"
check "message from another session is kind session" 1 "$(q '[.prompts[] | select(.kind == "session")] | length')"
check "question card answer is kind answer" 'AskUserQuestion: "Which bed?"="the south one"' \
  "$(q '.prompts[] | select(.kind == "answer") | .text')"
check "nothing else is kept" 7 "$(q '.prompts | length')"
check "thread fields are copied onto prompts" "a/main/Beds" \
  "$(q '.prompts[] | select(.text == "label the pots") | "\(.ssid)/\(.cc_session_id)/\(.title)"')"
check "a half-written line is counted" "main:1" "$(q '.unreadable_lines[] | "\(.cc_session_id):\(.lines)"')"

cat >"$work/gaps.json" <<'JSON'
{"name":"garden","threads":[{"cc_session_id":"gone"},{"title":"no id\twith tab"},{"cc_session_id":"../demo/main"},{"cc_session_id":"*"}]}
JSON
run "$work/gaps.json"
check "exit 3 when a transcript is missing" 3 "$rc"
check "every missing thread is listed" 4 "$(q '.missing | length')"
check "a missing id does not shift the title" "|no id	with tab" "$(q '.missing[1] | "\(.cc_session_id)|\(.title)"')"
check "path and glob ids are not looked up" 0 "$(q '.prompts | length')"

echo 'not json' >"$work/broken.json"
run "$work/broken.json"; check "exit 2 on invalid JSON" 2 "$rc"
echo '{"name":"x","threads":["a"]}' >"$work/broken.json"
run "$work/broken.json"; check "exit 2 on a thread that is not an object" 2 "$rc"
run "$work/absent.json"; check "exit 2 on a missing file" 2 "$rc"
run; check "exit 2 with no arguments" 2 "$rc"
run --help; check "exit 0 for --help" 0 "$rc"

cd "$work"
cp all.json ./-all.json
run -all.json
check "a threads file name starting with a dash is read" 0 "$rc"
mkdir ./-copies; cp extra/deep/er/old.jsonl ./-copies/dashed.jsonl
echo '{"name":"x","threads":[{"cc_session_id":"dashed"}]}' >dashed.json
THREAD_TRANSCRIPT_DIRS=-copies run dashed.json
check "a transcript directory starting with a dash is searched" 1 "$(q '.prompts | length')"
ln -s extra "$work/linked"
echo '{"name":"x","threads":[{"cc_session_id":"old"}]}' >linked.json
THREAD_TRANSCRIPT_DIRS="$work/linked" run linked.json
check "a transcript directory that is a symlink is searched" 1 "$(q '.prompts | length')"

cd "$root"
THREAD_TRANSCRIPT_DIRS=examples/transcripts run examples/threads.json
check "the README example exits 3" 3 "$rc"
check "the README example finds three prompts" 3 "$(q '.prompts | length')"

[ "$fails" -eq 0 ] || { echo "[ERROR] $fails check(s) failed"; exit 1; }
echo "[OK] all tests passed"
