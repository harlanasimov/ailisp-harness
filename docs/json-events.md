# Headless NDJSON events (Chinese overview)

This article is the Chinese entrance of [json-events.md](json-events.md). event envelope, field,
The schema and compatibility rules are subject to the English document.

`ailisp-harness run --json` Outputs one JSON object per line. The format should remain
`schema`, `version` and delta compatible. Adding new event types or fields should not disrupt existing consumers.
