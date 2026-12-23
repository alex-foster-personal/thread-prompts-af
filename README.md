# thread-prompts-af

A bash and jq script that prints the prompts you typed across a chosen set of Claude Code sessions as one JSON document. It is for people who want to check a project or its written requirements against what they actually asked for.

Started Wed 25 Nov 2026 as a private tool. This public copy was cleaned up and published, with a fresh history, on Wed 23 Dec 2026.

![Two noisy coding agent logs become a short list of what the person asked for, in time order, and a missing thread is named.](docs/demo.svg)

## Requirements

- bash and jq 1.6 or newer
- Claude Code transcripts (`.jsonl` files) on the machine where you run it

Tested on Linux, and tried on macOS with a newer bash from Homebrew. It is written to work with the bash that macOS ships, but has not been run with it.

## Install

```bash
git clone https://github.com/alex-foster-personal/thread-prompts-af.git
cd thread-prompts-af
```

There is nothing to build.

## Use

Try it on the made-up example:

```bash
THREAD_TRANSCRIPT_DIRS=examples/transcripts ./thread_user_prompts.sh examples/threads.json
```

The example lists one session that exists and one that does not, so it exits 3. The output begins:

```json
{
  "name": "recipe-box",
  "prompts": [
    {
      "ssid": "",
      "cc_session_id": "00000000-0000-4000-8000-000000000001",
      "title": "Search page",
      "ts": "2026-01-05T10:00:00Z",
      "text": "Add a search box to the recipe list.",
      "kind": "user"
    },
```

For your own project, find the session ids (each is a transcript file name without `.jsonl`):

```bash
ls ~/.claude/projects/*/*.jsonl
```

Write a `threads.json`:

```json
{"name": "my-project",
 "threads": [{"cc_session_id": "<session id>", "title": "First build"},
             {"cc_session_id": "<another session id>", "title": "Follow-up"}]}
```

Then run it:

```bash
./thread_user_prompts.sh threads.json > my-project.prompts.json
jq -r '.prompts[] | select(.kind == "user") | "\(.ts)  \(.text)"' my-project.prompts.json
```

`name` and `threads` are required. In each thread, `cc_session_id` finds the transcript; `title` and `ssid` (any label of your own) are optional and copied onto each prompt.

The output holds your prompts verbatim, including anything sensitive you typed. Check it before sharing it.

| Setting | Meaning |
|:--|:--|
| `CLAUDE_CONFIG_DIR` | Claude Code's config directory, default `~/.claude` |
| `THREAD_TRANSCRIPT_DIRS` | Extra directories to search, colon-separated, for example copies from another machine |

Exit codes: 0 every transcript found, 3 some missing (listed in `missing`), 2 bad input or an unreadable transcript.

## How it works

For each thread it looks for `<cc_session_id>.jsonl` under `projects/*/` in the config directory, then in the extra directories. A jq filter keeps three kinds of entry, and the results are sorted by time:

| `kind` | What it is |
|:--|:--|
| `user` | What you typed, including messages queued while Claude was working and slash commands as `/name args` |
| `session` | A `<cross-session-message>` or `<agent-message>` sent by another session |
| `answer` | Your answer to an AskUserQuestion card |

It drops tool results, system reminders, notification and event blocks, interruption markers, compaction summaries, and meta and subagent lines. Lines that are not a JSON object are skipped and counted in `unreadable_lines`.

The script makes no network requests and writes only temporary files, which it deletes on exit.

## Test

```bash
./tests/test.sh
```

## Uninstall

Delete the cloned folder.

## Known gaps

- The Claude Code transcript format is not a stable public interface. A new version can change it, and prompts may then be missed or mislabelled.
- AskUserQuestion answers are recognised only when the recorded result starts with "The user answered". Other wordings are dropped without a warning.
- Text you typed inside tags the filter strips, such as `<system-reminder>`, is removed too.
- A prompt you typed that begins like an app notice, for example `Caveat:` or `This session is being continued from a previous conversation`, is dropped.
- A prompt that is only an image produces no entry.
- You list the sessions yourself; nothing discovers which sessions belong to a project.

## Licence

Apache-2.0, see [LICENSE](LICENSE). Copyright 2026 Alex Foster.
