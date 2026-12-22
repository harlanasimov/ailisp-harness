# Headless NDJSON events (`--json`)

English | [中文概览](json-events.zh.md)

`ailisp-harness run --json` emits one JSON object per line to standard output.
The format is versioned and additive-compatible: new event `type` values and
new `data` fields may appear without changing `schema` or `version`.

## Envelope

```json
{
  "schema": "ailisp-harness.run.event",
  "version": 1,
  "type": "run.finished",
  "sequence": 17,
  "run_id": "run-1",
  "data": { }
}
```

- `schema`: always `"ailisp-harness.run.event"`.
- `version`: `1`.
- `type`: control event type in snake/dot form, e.g. `assistant.delta`,
  `assistant.usage`, `assistant.stream-finished`, `tool.requested`,
  `tool.started`, `tool.finished`, `tool.denied`, `tool.failed`,
  `turn.started`, `turn.finished`, `step.started`, `step.finished`,
  `attachment.ingested`, `agent.compacted`, `orchestration.updated`,
  `run.started`, `run.cancel-requested`, `run.finished`.
- `sequence`: control-host event sequence (integer).
- `run_id`: active run id when known, otherwise `null`.
- `data`: event-specific payload. Keys are snake_case (`tool_id`,
  `final_message`, `prompt_tokens`, ...). Keywords/symbols are lower-case
  strings, `t` is `true`, Lisp `nil` is encoded as `null`, and nested plists
  become objects.

`orchestration.updated` is emitted after an orchestration tool completes and
carries the current session projection under `data.state` (todos, plan_mode,
goal, tasks, jobs, workflow_runs, subagents, skill_catalog).

Streaming chunks are emitted only when streaming is enabled (`--stream`, or a
TTY default). `run.finished` always contains `final_message`, `status`,
`stop_reason`, `turns`, and `usage`. Tool events report `tool_id`, arguments,
status/outcome and a bounded output preview; approval/question events are
addressed non-interactively in `--json` mode (approvals fail closed, questions
receive a placeholder answer) and are still visible as events.

## Errors and exit codes

Errors in JSON mode are emitted as a `cli.error` envelope on stdout (and a
human-readable message on stderr):

```json
{"schema":"ailisp-harness.run.event","version":1,"type":"cli.error","sequence":null,"run_id":null,
 "data":{"code":"usage","message":"run requires a prompt."}}
```

`data.code` is one of `usage`, `config`, `not-found`, `error`, `failed`, and
matches the process exit code: `0` ok, `1` runtime error, `2` usage, `3` not
found, `4` profile/config error.

## Inputs and attachments

- `run -` reads the task prompt from standard input (trimmed, bounded to 1 MiB).
- `--session ID`/`--session-id ID` resumes/creates the durable session.
- Repeatable `--attach FILE` and inline `@path` tokens ingest bounded UTF-8 text
  files from the workspace/additional roots (max 4 files, 64 KiB each, 128 KiB
  total). Each ingested file emits an `attachment.ingested` event and is
  appended to the model prompt as an annotated text block. Binary/NUL/invalid
  UTF-8/oversized/outside-root files are rejected.
- Repeatable `--image FILE`/`--file FILE` ingest M25.2 bounded multimodal
  attachments (PNG/JPEG/GIF/WebP for images; default 8 files, 2 MiB/image,
  1 MiB/file, 4 MiB total) from workspace/additional roots into the runtime
  attachment store and attach image/file user content blocks. Their
  `attachment.ingested` events include `data.kind`, `data.media_type`,
  `data.attachment_id`, and `data.locator` in addition to name/path/bytes/
  source; duplicate paths/content are deduplicated.
- `--compact` compacts the context before the first prompt and emits
  `agent.compacted`.

## Example

```sh
ailisp-harness --profile profile.sexp run --json --stream --session-id s1 \
  --attach notes.txt "Analyze @notes.txt" | jq -c '{type, run_id}'
```
