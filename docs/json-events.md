# Headless NDJSON Events

This document summarizes the headless NDJSON event envelope, fields, schema, and compatibility rules.

`ailisp-harness run --json` outputs one JSON object per line. The format must remain `schema`-, `version`-, and delta-compatible. Adding new event types or fields must not break existing consumers.
