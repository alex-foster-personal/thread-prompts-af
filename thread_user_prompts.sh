#!/usr/bin/env bash
# thread_user_prompts.sh -- print your own prompts from a set of Claude Code sessions, as JSON.
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: thread_user_prompts.sh <threads.json>

Prints, as JSON, the prompts found in the Claude Code transcripts the file lists:
  {"name": "my-project",
   "threads": [{"cc_session_id": "<transcript file name without .jsonl>",
                "title": "optional", "ssid": "optional label of your own"}]}

Transcripts are read from $CLAUDE_CONFIG_DIR/projects/*/ (default ~/.claude), then
from each directory in $THREAD_TRANSCRIPT_DIRS (colon-separated, searched recursively).

Exit: 0 every transcript found, 3 some missing (listed in "missing"),
2 bad input or an unreadable transcript.
USAGE
}

fail() { echo "[ERROR] $*" >&2; exit 2; }

#----- the filter: one parsed transcript line in, zero or one prompt object out
read -r -d '' FILTER <<'JQ' || true
def strip: gsub("(?s)<system-reminder>.*?</system-reminder>"; "")
         | gsub("(?s)<side-sessions-event>.*?</side-sessions-event>"; "")
         | gsub("(?s)<task-notification>.*?</task-notification>"; "")
         | gsub("(?s)<ci-monitor-event>.*?</ci-monitor-event>"; "")
         | gsub("(?s)<command-message>.*?</command-message>"; "")
         | gsub("(?s)<command-name>(?<n>.*?)</command-name>"; "\(.n)")
         | gsub("(?s)\\s*<command-args>(?<a>.*?)</command-args>"; " \(.a)")
         | gsub("^\\s+|\\s+$"; "");
def textof: if type == "string" then .
            else [ .[]? | select(.type == "text") | .text ] | join("\n") end;
def classify: if test("^<(cross-session-message|agent-message)") then "session"
              elif test("^The session \"[^\"]*\" you started .* finished a turn") then "app-note"
              elif test("^(Caveat:|<local-command|\\[Request interrupted by user)") then "app-note"
              elif test("^This session is being continued from a previous conversation") then "app-note"
              else "user" end;
select((.isSidechain // false) == false and (.isMeta // false) == false)
| ( if .type == "user" and ((.message.content | type) == "string"
                            or ([.message.content[]? | select(.type == "tool_result")] | length) == 0)
      then {ts: .timestamp, text: (.message.content | textof | strip)}
    elif .attachment.type? == "queued_command"
      then {ts: .timestamp, text: (.attachment.prompt | textof | strip)}
    elif .type == "user" and ([.message.content[]? | select(.type == "tool_result")
                               | .content | textof | select(startswith("The user answered"))] | length) > 0
      then {ts: .timestamp, kind: "answer",
            text: ("AskUserQuestion: " + ([.message.content[] | select(.type == "tool_result") | .content | textof
                    | select(startswith("The user answered"))][0]
                    | sub("^The user answered(:| the questions?:)\\s*"; "")
                    | sub("(?s)\\.?\\s*Read the answers carefully.*$"; "")))}
    else empty end )
| select(.text != "")
| . + {kind: (.kind // (.text | classify))}
| select(.kind != "app-note")
JQ

# Counts non-blank lines that are not a JSON object, such as a line still being written.
BAD_LINES='[inputs | select(test("^\\s*$") | not)
            | select((try (fromjson | type) catch "bad") != "object")] | length'

find_transcript() {
  local id="$1" dir f
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$id".jsonl; do
    [ -f "$f" ] && { echo "$f"; return 0; }
  done
  # One directory per line: this also works with the bash 3.2 that macOS ships.
  while IFS= read -r dir; do
    [ -d "$dir" ] || continue
    [[ "$dir" == /* ]] || dir="./$dir"  # so find never reads it as an option
    f=$(find -H "$dir" -name "$id.jsonl" -print 2>/dev/null | sort | sed -n 1p) || true
    [ -n "$f" ] && { echo "$f"; return 0; }
  done < <(printf '%s\n' "${THREAD_TRANSCRIPT_DIRS:-}" | tr ':' '\n')
  return 1
}

prompts_for() {  # threads.json -> JSON document on stdout, exit code 0/3
  local threads_json="$1" name thread id f bad missing=0
  jq -e -s 'length == 1 and (.[0]
              | type == "object" and (.name | type == "string") and (.threads | type == "array")
                and all(.threads[]; type == "object"))' "$threads_json" >/dev/null 2>&1 \
    || fail "$threads_json needs {\"name\": \"...\", \"threads\": [{...}]}"
  name=$(jq -r .name "$threads_json")
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  : >"$tmp/prompts.jsonl"; : >"$tmp/missing.jsonl"; : >"$tmp/unreadable.jsonl"
  while IFS= read -r thread; do
    id=$(jq -r '.cc_session_id' <<<"$thread")
    # The id becomes a file name, so only plain characters are accepted.
    if ! [[ "$id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
      jq -c '. + {reason: "cc_session_id is empty or not a valid file name"}' <<<"$thread" >>"$tmp/missing.jsonl"
      missing=1; continue
    fi
    if ! f=$(find_transcript "$id"); then
      jq -c '. + {reason: "transcript not found"}' <<<"$thread" >>"$tmp/missing.jsonl"
      missing=1; continue
    fi
    bad=$(jq -Rn "$BAD_LINES" "$f") || fail "cannot read $f"
    [ "$bad" -eq 0 ] || jq -c --argjson n "$bad" '{cc_session_id, lines: $n}' <<<"$thread" >>"$tmp/unreadable.jsonl"
    jq -Rc "fromjson? | objects | $FILTER" "$f" \
      | jq -c --argjson t "$thread" '$t + .' >>"$tmp/prompts.jsonl" || fail "cannot parse $f"
  done < <(jq -c '.threads[] | {ssid: (.ssid // ""), cc_session_id: (.cc_session_id // ""), title: (.title // "")}' "$threads_json")
  jq -n --arg name "$name" --slurpfile p "$tmp/prompts.jsonl" --slurpfile m "$tmp/missing.jsonl" \
    --slurpfile u "$tmp/unreadable.jsonl" \
    '{name: $name, prompts: ($p | sort_by(.ts)), missing: $m, unreadable_lines: $u}'
  [ "$missing" -eq 0 ] || return 3
}

case "${1:-}" in
  -h|--help) usage ;;
  "") usage >&2; exit 2 ;;
  *) [ "$#" -eq 1 ] || fail "expected one threads file, got $# arguments"
     command -v jq >/dev/null || fail "jq 1.6 or newer is required"
     [ -f "$1" ] || fail "no such threads file: $1"
     case "$1" in -*) prompts_for "./$1" ;; *) prompts_for "$1" ;; esac ;;
esac
