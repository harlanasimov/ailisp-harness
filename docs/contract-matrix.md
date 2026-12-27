# Generated Contract and Event Matrix

This document is generated from the canonical service contract source
catalog (`src/boot/service-contract-catalog*.lisp`), the built-in core
plugin catalog, and registered `ailh-event-catalog` descriptors.
The generated machine-readable inventory is `docs/service-contracts.sexp`.
Regenerate with `./scripts/contract-matrix.sh --write`; verify with `--check`.

## 1. Summary

| Metric | Value |
| --- | ---: |
| Inventory contracts | 56 |
| Core-catalog contract entries | 51 |
| Protected contracts | 21 |
| Event descriptors | 47 |
| Key events | 30 |
| Schema-bearing descriptors | 30 |
| Generated issues | 0 |

## 2. Service contract matrix

| Service ID | Version | Status | Kind | Protected | Provider plugins | Required | Optional | Owner / interface | Events | Consumers |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `:prompt-registry` | `1.0` | `:active` | `:core-service` | no | `:core/prompt-registry` | — | — | `ailh-context` / `ailh-context` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-context-bridge`, `ailh-integrations`, `ailh-services` |
| `:workspace-instructions` | `1.0` | `:active` | `:core-service` | no | `:core/workspace-instructions` | — | — | `ailh-context` / `ailh-context` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:context-budgets` | `1.0` | `:active` | `:core-service` | no | `:core/context-budgets` | — | — | `ailh-context` / `ailh-context` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-context-bridge`, `ailh-services` |
| `:context-compaction` | `1.0` | `:active` | `:core-service` | no | `:core/context-compaction` | — | — | `ailh-context` / `ailh-context` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-context-bridge`, `ailh-services` |
| `:context-spill` | `1.0` | `:active` | `:core-service` | no | `:core/context-compaction` | — | — | `ailh-context` / `ailh-context` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-context-bridge`, `ailh-services` |
| `:content-store` | `1.0` | `:active` | `:core-service` | no | `:core/content-store` | `:content-store-backend` | — | `ailh-content` / `ailh-content` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-builtins`, `ailh-context`, `ailh-context-bridge`, `ailh-services` |
| `:content-store-backend` | `1.0` | `:active` | `:core-service` | no | `:provider/content-memory`, `:provider/content-file` | — | — | `ailh-content` / `ailh-content` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:attachment-store` | `1.0` | `:active` | `:core-service` | no | `:core/attachment-store` | `:attachment-store-backend` | — | `ailh-content` / `ailh-content` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-builtins`, `ailh-context`, `ailh-services` |
| `:attachment-store-backend` | `1.0` | `:active` | `:core-service` | no | `:provider/attachment-memory`, `:provider/attachment-file` | — | — | `ailh-content` / `ailh-content` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:security-manager` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | — | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-execution-core`, `ailh-orchestration`, `ailh-services`, `ailh-tools`, `ailh-workflow` |
| `:security-policy` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | — | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-execution-core`, `ailh-orchestration`, `ailh-services`, `ailh-tools`, `ailh-workflow` |
| `:approval-service` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | `:security-manager` | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-execution-core`, `ailh-tools` |
| `:capability-service` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | `:security-manager` | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-execution-core`, `ailh-services`, `ailh-tools` |
| `:audit-service` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | `:security-manager` | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-execution-core`, `ailh-services`, `ailh-tools` |
| `:security-pipeline` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | `:security-manager` | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-execution-core`, `ailh-tools`, `ailh-workflow` |
| `:execution-service` | `1.0` | `:active` | `:core-service` | yes | `:core/execution-service` | `:security-manager`, `:security-pipeline`, `:execution-usage-ledger` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-builtins`, `ailh-orchestration`, `ailh-services`, `ailh-tools` |
| `:execution` | `1.0` | `:active` | `:core-service` | yes | `:core/execution` | `:execution-service`, `:security-manager` | `:execution-backend-local-process`, `:execution-backend-terminal`, `:execution-backend-browser`, `:execution-backend-computer`, `:execution-backend-worktree`, `:browser-adapter`, `:computer-use-adapter` | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-builtins`, `ailh-tools` |
| `:execution-usage-ledger` | `1.0` | `:active` | `:core-service` | yes | `:core/execution-usage-ledger` | — | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-local-process` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-local-process` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-terminal` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-terminal` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-browser` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-browser` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-computer` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-computer` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-worktree` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-worktree` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:browser-adapter` | `1.0` | `:active` | `:core-service` | yes | `:provider/browser-adapter` | — | — | `ailh-execution-adapters` / `ailh-execution-adapters` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:computer-use-adapter` | `1.0` | `:active` | `:core-service` | yes | `:provider/computer-use-adapter` | — | — | `ailh-execution-adapters` / `ailh-execution-adapters` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:tool-registry` | `1.0` | `:active` | `:core-service` | no | `:core/tool-registry` | — | — | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent`, `ailh-builtins`, `ailh-control`, `ailh-execution-adapters`, `ailh-integrations`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills` |
| `:tool-executor` | `1.0` | `:active` | `:core-service` | no | `:core/tool-executor` | `:tool-registry`, `:security-manager`, `:security-pipeline`, `:execution-service` | `:tool-approval-provider`, `:question-provider` | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent`, `ailh-builtins`, `ailh-control`, `ailh-integrations`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills` |
| `:tool-approval-provider` | `1.0` | `:active` | `:core-service` | no | `:provider/tool-approval-provider` | — | — | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:question-provider` | `1.0` | `:active` | `:core-service` | no | `:provider/question-provider` | — | — | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:builtin-tools` | `1.0` | `:active` | `:core-service` | no | `:core/builtin-tools` | `:tool-registry`, `:tool-executor`, `:content-store`, `:attachment-store` | `:execution` | `ailh-builtins` / `ailh-builtins` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:mcp-manager` | `1.0` | `:active` | `:core-service` | no | `:core/mcp` | `:tool-registry`, `:tool-executor` | `:prompt-registry` | `ailh-integrations` / `ailh-integrations` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:lsp-manager` | `1.0` | `:active` | `:core-service` | no | `:core/lsp` | `:tool-registry`, `:tool-executor` | — | `ailh-integrations` / `ailh-integrations` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:model-gateway` | `1.0` | `:active` | `:core-service` | no | `:core/model-gateway` | — | `:provider-registry` | `ailh-llm` / `ailh-llm` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent`, `ailh-agent-codec`, `ailh-agent-lifecycle`, `ailh-content`, `ailh-context`, `ailh-context-bridge`, `ailh-control`, `ailh-orchestration`, `ailh-services`, `ailh-session`, `ailh-skills`, `ailh-workflow` |
| `:provider-registry` | `1.0` | `:active` | `:core-service` | no | `:core/model-gateway` | — | — | `ailh-llm` / `ailh-llm` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-llm-providers`, `ailh-orchestration`, `ailh-services` |
| `:credential-provider` | `1.0` | `:active` | `:core-service` | no | `:core/credential-provider` | — | — | `ailh-llm-providers` / `ailh-llm-providers` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:agent-registry` | `1.0` | `:active` | `:core-service` | no | `:core/agent-registry` | — | — | `ailh-agent-lifecycle` / `ailh-agent-lifecycle` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:agent-loop` | `1.0` | `:active` | `:core-service` | no | `:core/agent-loop` | — | — | `ailh-agent` / `ailh-agent` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent-lifecycle`, `ailh-orchestration`, `ailh-services` |
| `:agent-manager` | `1.0` | `:active` | `:core-service` | no | `:core/agent-manager` | `:agent-registry`, `:agent-loop`, `:model-gateway`, `:tool-registry`, `:tool-executor` | `:persistence-service` | `ailh-agent-lifecycle` / `ailh-agent-lifecycle` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:context-controller` | `1.0` | `:active` | `:core-service` | no | `:core/context` | `:context-budgets`, `:context-compaction`, `:context-spill`, `:content-store` | — | `ailh-agent-protocol` / `ailh-agent-protocol` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent`, `ailh-services` |
| `:session-persistence` | `1.0` | `:active` | `:core-service` | yes | `:core/session` | `:session-backend-provider` | `:persistence-service` | `ailh-session` / `ailh-session` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-control`, `ailh-observability`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills`, `ailh-workflow` |
| `:session-backend` | `1.0` | `:active` | `:core-service` | yes | `:core/session` | `:session-backend-provider` | — | `ailh-session` / `ailh-session` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-control`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services` |
| `:session-backend-provider` | `1.0` | `:active` | `:core-service` | yes | `:provider/session-memory`, `:provider/session-file` | — | — | `ailh-session` / `ailh-session` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:persistence-service` | `1.0` | `:active` | `:core-service` | yes | `:core/persistence` | `:persistence-backend-provider` | — | `ailh-persistence` / `ailh-persistence` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent-lifecycle`, `ailh-application`, `ailh-orchestration`, `ailh-session`, `ailh-workflow` |
| `:persistence-backend-provider` | `1.0` | `:active` | `:core-service` | yes | `:provider/persistence-memory`, `:provider/persistence-file` | — | — | `ailh-persistence` / `ailh-persistence` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:observability-hooks` | `1.0` | `:active` | `:core-service` | no | `:core/observability` | — | `:session-persistence` | `ailh-observability` / `ailh-observability` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application` |
| `:skill-registry` | `1.0` | `:active` | `:core-service` | no | `:core/skills` | — | — | `ailh-skills` / `ailh-skills` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-orchestration-runtime`, `ailh-services`, `ailh-workflow` |
| `:skill-catalog` | `1.0` | `:active` | `:core-service` | no | `:core/skills` | — | — | `ailh-skills` / `ailh-skills` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-orchestration-runtime` |
| `:workflow-registry` | `1.0` | `:active` | `:core-service` | no | `:core/workflow` | — | — | `ailh-workflow` / `ailh-workflow` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-orchestration-runtime`, `ailh-services` |
| `:orchestration-scheduler` | `1.0` | `:active` | `:core-service` | no | `:core/orchestration-scheduler` | — | — | `ailh-orchestration` / `ailh-orchestration` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:subagent-manager` | `1.0` | `:active` | `:core-service` | no | `:core/subagent-manager` | `:agent-loop` | `:session-persistence` | `ailh-orchestration` / `ailh-orchestration` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-orchestration-runtime`, `ailh-services` |
| `:orchestration-runtime` | `1.0` | `:active` | `:core-service` | no | `:core/orchestration` | `:tool-registry`, `:tool-executor`, `:skill-registry`, `:skill-catalog`, `:workflow-registry`, `:subagent-manager` | `:session-persistence` | `ailh-orchestration-runtime-protocol` / `ailh-orchestration-runtime-protocol` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-control`, `ailh-services` |
| `:host/control-plane` | `1.0` | `:active` | `:host-service` | no | — | — | — | `ailh-services` / `ailh-control` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:host/session-backend` | `1.0` | `:active` | `:host-service` | no | — | — | — | `ailh-services` / `ailh-session` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:host/runtime` | `1.0` | `:active` | `:host-service` | no | — | — | — | `ailh-services` / `ailh-services` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:host/control-host-factory` | `1.0` | `:active` | `:host-service` | no | — | `:host/control-plane`, `:host/session-backend`, `:host/runtime` | — | `ailh-services` / `ailh-control` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:hello/greeting` | `1.0` | `:active` | `:reference-service` | no | `:hello` | — | — | `ailh-plugin-hello` / `ailh-plugin-hello` | `:hello/greet`, `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |

## 3. Service contract diagnostics

Runtime core-catalog diagnostics: `ok` (0 issues).

- none

## 4. Event contract and invariant test matrix

Dispatch modes declared: `:cascade`, `:emit`.

| Event | Version | Category | Owner | Key | Dispatch mode | Payload schema | Codec | Invariants |
| --- | ---: | --- | --- | --- | --- | --- | --- | --- |
| `:approval` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:artifact` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:assistant-attempt-end` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:assistant-attempt-start` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:assistant-stream` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:closer` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:compaction` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:extension` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:instruction` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:interruption` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:kernel/service-available` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:kernel/service-rebound` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:kernel/service-unavailable` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:message` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:permission` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:plugin/activated` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/activation-blocked` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/deactivating` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/degraded` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/discovered` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/failed` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/health-changed` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/initialized` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/recovered` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/registered` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/replaced` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/resolved` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/started` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/stopped` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/unloaded` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/unregistered` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/upgraded` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:plugin/waiting` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:retry` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:sandbox` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:security/approval` | 1 | `:kernel-event` | `:security` | yes | `:cascade` | yes | — | schema + dispatch mode + payload |
| `:security/policy` | 1 | `:kernel-event` | `:security` | yes | `:cascade` | yes | — | schema + dispatch mode + payload |
| `:step-end` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:step-start` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:tool-call` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:tool-guard` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:tool-intent` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:tool-result` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:tool-schema-snapshot` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:tool/question` | 1 | `:kernel-event` | `:tools` | yes | `:cascade` | yes | — | schema + dispatch mode + payload |
| `:turn-end` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:turn-start` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |

## 5. Key event payload schemas and dispatch invariants

### `:approval`

- version: 1
- owner/category: :agent / :session-event
- dispatch mode: — (codec event)
- codec: encode/decode
- payload schema: (PLIST TAG APPROVAL ALLOW-UNKNOWN-P T FIELDS ((TOOL-CALL-ID STRING REQUIRED-P T) (TOOL-ID SYMBOL REQUIRED-P T) (PHASE KEYWORD REQUIRED-P T) (APPROVED-P BOOLEAN REQUIRED-P T) (REASON (OR STRING NULL) REQUIRED-P T) (ARGUMENTS LIST REQUIRED-P T)))

### `:kernel/service-available`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((SERVICE-ID KEYWORD REQUIRED-P T) (CONTRACT-VERSION (OR STRING NULL) REQUIRED-P T) (OWNER (OR KEYWORD NULL) REQUIRED-P T) (STATE (OR KEYWORD NULL) REQUIRED-P NIL)))

### `:kernel/service-rebound`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((SERVICE-ID KEYWORD REQUIRED-P T) (CONTRACT-VERSION (OR STRING NULL) REQUIRED-P T) (PREVIOUS-PROVIDER KEYWORD REQUIRED-P T) (PROVIDER KEYWORD REQUIRED-P T) (CONSUMER-IDS LIST REQUIRED-P T)))

### `:kernel/service-unavailable`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((SERVICE-ID KEYWORD REQUIRED-P T) (CONTRACT-VERSION (OR STRING NULL) REQUIRED-P T) (OWNER (OR KEYWORD NULL) REQUIRED-P T) (STATE (OR KEYWORD NULL) REQUIRED-P NIL)))

### `:permission`

- version: 1
- owner/category: :agent / :session-event
- dispatch mode: — (codec event)
- codec: encode/decode
- payload schema: (PLIST TAG PERMISSION ALLOW-UNKNOWN-P T FIELDS ((TOOL-CALL-ID STRING REQUIRED-P T) (TOOL-ID SYMBOL REQUIRED-P T) (ARGUMENTS LIST REQUIRED-P T) (PERMISSION-SUMMARY LIST REQUIRED-P T) (OUTCOME (ENUM ALLOWED DENIED NIL) REQUIRED-P T)))

### `:plugin/activated`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/activation-blocked`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/deactivating`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/degraded`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/discovered`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/failed`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/health-changed`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/initialized`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/recovered`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/registered`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/replaced`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/resolved`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/started`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/stopped`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/unloaded`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/unregistered`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/upgraded`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:plugin/waiting`

- version: 1
- owner/category: :kernel / :kernel-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((PLUGIN-ID KEYWORD REQUIRED-P T) (PLUGIN-VERSION (OR STRING NULL) REQUIRED-P T) (STATE KEYWORD REQUIRED-P T) (FROM-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (TO-STATE (OR KEYWORD NULL) REQUIRED-P NIL) (OPERATION (OR SYMBOL NULL) REQUIRED-P NIL) (CONDITION ANY REQUIRED-P NIL) (REASON ANY REQUIRED-P NIL) (DATA ANY REQUIRED-P NIL)))

### `:sandbox`

- version: 1
- owner/category: :agent / :session-event
- dispatch mode: — (codec event)
- codec: encode/decode
- payload schema: (PLIST TAG SANDBOX ALLOW-UNKNOWN-P T FIELDS ((TOOL-CALL-ID STRING REQUIRED-P T) (TOOL-ID SYMBOL REQUIRED-P T) (MODE KEYWORD REQUIRED-P T) (BACKEND-NAME (OR SYMBOL STRING NULL) REQUIRED-P T) (ENFORCEMENT LIST REQUIRED-P T) (ALLOWED-P BOOLEAN REQUIRED-P T) (REASON (OR STRING NULL) REQUIRED-P T) (POLICY-SUMMARY LIST REQUIRED-P T) (ARGUMENTS LIST REQUIRED-P T)))

### `:security/approval`

- version: 1
- owner/category: :security / :kernel-event
- dispatch mode: `:cascade`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((CORRELATION-ID (OR STRING KEYWORD NULL) REQUIRED-P T) (REQUEST ANY REQUIRED-P T) (METADATA PLIST REQUIRED-P T) (DECISION ANY REQUIRED-P T)))

### `:security/policy`

- version: 1
- owner/category: :security / :kernel-event
- dispatch mode: `:cascade`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((MANAGER ANY REQUIRED-P T) (REQUEST ANY REQUIRED-P T)))

### `:tool-guard`

- version: 1
- owner/category: :agent / :session-event
- dispatch mode: — (codec event)
- codec: encode/decode
- payload schema: (PLIST TAG TOOL-GUARD ALLOW-UNKNOWN-P T FIELDS ((TOOL-CALL-ID STRING REQUIRED-P T) (TOOL-ID SYMBOL REQUIRED-P T) (GUARD (OR SYMBOL STRING) REQUIRED-P T) (ALLOWED-P BOOLEAN REQUIRED-P T) (REASON (OR STRING NULL) REQUIRED-P T) (ARGUMENTS LIST REQUIRED-P T)))

### `:tool-intent`

- version: 1
- owner/category: :agent / :session-event
- dispatch mode: — (codec event)
- codec: encode/decode
- payload schema: (PLIST TAG TOOL-INTENT ALLOW-UNKNOWN-P T FIELDS ((TOOL-CALL-ID STRING REQUIRED-P T) (TOOL-ID SYMBOL REQUIRED-P T) (ARGUMENTS LIST REQUIRED-P T) (SIDE-EFFECT-P BOOLEAN REQUIRED-P T)))

### `:tool-result`

- version: 1
- owner/category: :agent / :session-event
- dispatch mode: — (codec event)
- codec: encode/decode
- payload schema: (PLIST TAG TOOL-RESULT ALLOW-UNKNOWN-P T FIELDS ((TOOL-CALL-ID STRING REQUIRED-P T) (TOOL-NAME SYMBOL REQUIRED-P T) (OBSERVATION STRING REQUIRED-P T) (STATUS KEYWORD REQUIRED-P T) (OUTCOME KEYWORD REQUIRED-P T) (CONDITION ANY REQUIRED-P T)))

### `:tool/question`

- version: 1
- owner/category: :tools / :kernel-event
- dispatch mode: `:cascade`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((TOOL-ID (OR KEYWORD NULL) REQUIRED-P T) (REQUEST ANY REQUIRED-P T) (EXECUTION-CONTEXT ANY)))

## 6. Event descriptor diagnostics

Event contract diagnostics: `ok` (0 issues).

- none

## 7. Verification matrix

| Family | Source | Invariant | Verification |
| --- | --- | --- | --- |
| Service contracts | `docs/service-contracts.sexp` + core catalog | provider/version/protected/required-service parity | `bootstrap-service-contract-diagnostics`, `t/architecture/service-contract-tests.lisp`, `./scripts/check-all-plugin-boundaries.sh` |
| Event descriptors | `ailh-event-catalog` | descriptor presence, codec, schema validation | `event-catalog-contract-report`, `t/foundation/event-catalog-tests.lisp` |
| Key events | `:key-event-p` descriptors | payload schema + owner/category + dispatch mode or codec | `event-descriptor-dispatch-mode`, `validate-event-payload`, `t/architecture/contract-matrix-tests.lisp` |
| Generated docs | `scripts/contract-matrix.lisp` | inventory/export-map/matrix counts | `./scripts/contract-matrix.sh --check` |
