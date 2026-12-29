# Generated Contract and Event Matrix

This document is generated from the canonical service contract source
catalog (`src/boot/service-contract-catalog*.lisp`), the built-in core
plugin catalog, and registered `ailh-event-catalog` descriptors.
The generated machine-readable inventory is `docs/service-contracts.sexp`.
Regenerate with `./scripts/contract-matrix.sh --write`; verify with `--check`.

## 1. Summary

| Metric | Value |
| --- | ---: |
| Inventory contracts | 69 |
| Core-catalog contract entries | 64 |
| Protected contracts | 28 |
| Event descriptors | 184 |
| Key events | 83 |
| Schema-bearing descriptors | 167 |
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
| `:security-manager` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | — | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:authorization/requested`, `:authorization/allowed`, `:authorization/denied`, `:authorization/approval-required`, `:authorization/indeterminate`, `:capability/issued`, `:capability/validated`, `:capability/denied`, `:capability/revoked`, `:policy/created`, `:policy/updated`, `:policy/published`, `:policy/revoked` | `ailh-execution-core`, `ailh-orchestration`, `ailh-services`, `ailh-tools`, `ailh-workflow` |
| `:security-policy` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | — | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:policy/created`, `:policy/updated`, `:policy/published`, `:policy/revoked` | `ailh-execution-core`, `ailh-orchestration`, `ailh-services`, `ailh-tools`, `ailh-workflow` |
| `:approval-service` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | `:security-manager` | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-execution-core`, `ailh-tools` |
| `:capability-service` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | `:security-manager` | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:capability/issued`, `:capability/validated`, `:capability/denied`, `:capability/revoked` | `ailh-execution-core`, `ailh-services`, `ailh-tools` |
| `:audit-service` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | `:security-manager` | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-execution-core`, `ailh-services`, `ailh-tools` |
| `:security-pipeline` | `1.0` | `:active` | `:core-service` | yes | `:core/security-manager` | `:security-manager` | — | `ailh-security` / `ailh-security` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:authorization/requested`, `:authorization/allowed`, `:authorization/denied`, `:authorization/approval-required`, `:authorization/indeterminate`, `:capability/validated`, `:capability/denied` | `ailh-execution-core`, `ailh-tools`, `ailh-workflow` |
| `:identity-service` | `1.0` | `:active` | `:core-service` | yes | `:core/identity` | — | `:security-manager`, `:security-pipeline`, `:persistence-service` | `ailh-identity` / `ailh-identity` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:identity/registered`, `:identity/verified`, `:identity/activated`, `:identity/suspended`, `:identity/revoked`, `:identity/credential-rotated`, `:identity/credential-revoked`, `:principal/created`, `:principal/updated`, `:principal/disabled` | — |
| `:tenant-service` | `1.0` | `:active` | `:core-service` | yes | `:core/identity` | — | `:security-manager`, `:persistence-service` | `ailh-identity` / `ailh-identity` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:tenant/created`, `:tenant/updated`, `:tenant/suspended`, `:tenant/revoked`, `:tenant/membership-created`, `:tenant/membership-revoked` | — |
| `:delegation-service` | `1.0` | `:active` | `:core-service` | yes | `:core/identity` | — | `:security-manager`, `:capability-service`, `:persistence-service` | `ailh-identity` / `ailh-identity` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:delegation/created`, `:delegation/accepted`, `:delegation/rejected`, `:delegation/revoked` | — |
| `:trust-service` | `1.0` | `:active` | `:core-service` | yes | `:core/identity` | — | `:security-manager`, `:persistence-service` | `ailh-identity` / `ailh-identity` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:trust/evaluated`, `:trust/updated`, `:trust/revoked` | — |
| `:federation-service` | `1.0` | `:active` | `:core-service` | yes | `:core/identity` | — | `:identity-service`, `:trust-service`, `:persistence-service` | `ailh-identity` / `ailh-identity` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:federation/created`, `:federation/verified`, `:federation/revoked` | — |
| `:execution-service` | `1.0` | `:active` | `:core-service` | yes | `:core/execution-service` | `:security-manager`, `:security-pipeline`, `:execution-usage-ledger` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-builtins`, `ailh-orchestration`, `ailh-services`, `ailh-tools` |
| `:execution-backend-registry` | `1.0` | `:active` | `:core-service` | yes | `:core/execution-service` | — | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution` | `1.0` | `:active` | `:core-service` | yes | `:core/execution` | `:execution-service`, `:security-manager` | `:execution-backend-local-process`, `:execution-backend-terminal`, `:execution-backend-browser`, `:execution-backend-computer`, `:execution-backend-worktree`, `:browser-adapter`, `:computer-use-adapter` | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-builtins`, `ailh-tools` |
| `:execution-usage-ledger` | `1.0` | `:active` | `:core-service` | yes | `:core/execution-usage-ledger` | — | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-local-process` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-local-process` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:example/service` | `1.0` | `:active` | `:core-service` | no | `:core/example` | — | — | `ailh-example` / `ailh-example` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-terminal` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-terminal` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-browser` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-browser` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-computer` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-computer` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:execution-backend-worktree` | `1.0` | `:active` | `:core-service` | yes | `:provider/execution-worktree` | `:execution-service` | — | `ailh-execution-core` / `ailh-execution-core` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:browser-adapter` | `1.0` | `:active` | `:core-service` | yes | `:provider/browser-adapter` | — | — | `ailh-execution-adapters` / `ailh-execution-adapters` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:computer-use-adapter` | `1.0` | `:active` | `:core-service` | yes | `:provider/computer-use-adapter` | — | — | `ailh-execution-adapters` / `ailh-execution-adapters` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:tool-registry` | `1.0` | `:active` | `:core-service` | no | `:core/tool-registry` | — | — | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent-runtime`, `ailh-builtins`, `ailh-control`, `ailh-integrations`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills` |
| `:tool-provider-registry` | `1.0` | `:active` | `:core-service` | no | `:core/tool-registry` | — | — | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-skills` |
| `:tool-executor` | `1.0` | `:active` | `:core-service` | no | `:core/tool-executor` | `:tool-registry`, `:security-manager`, `:security-pipeline`, `:execution-service` | `:tool-approval-provider`, `:question-provider` | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent-runtime`, `ailh-builtins`, `ailh-control`, `ailh-integrations`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills` |
| `:tool-approval-provider` | `1.0` | `:active` | `:core-service` | no | `:provider/tool-approval-provider` | — | — | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:question-provider` | `1.0` | `:active` | `:core-service` | no | `:provider/question-provider` | — | — | `ailh-tools` / `ailh-tools` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:builtin-tools` | `1.0` | `:active` | `:core-service` | no | `:core/builtin-tools` | `:tool-registry`, `:tool-executor`, `:content-store`, `:attachment-store` | `:execution` | `ailh-builtins` / `ailh-builtins` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:mcp-manager` | `1.0` | `:active` | `:core-service` | no | `:core/mcp` | `:tool-registry`, `:tool-executor` | `:prompt-registry` | `ailh-integrations` / `ailh-integrations` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:lsp-manager` | `1.0` | `:active` | `:core-service` | no | `:core/lsp` | `:tool-registry`, `:tool-executor` | — | `ailh-integrations` / `ailh-integrations` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-services` |
| `:model-gateway` | `1.0` | `:active` | `:core-service` | yes | `:core/model-gateway` | — | `:provider-registry` | `ailh-llm` / `ailh-llm` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:model/request-started`, `:model/request-completed`, `:model/request-failed`, `:model/stream-started`, `:model/stream-completed`, `:model/stream-cancelled` | `ailh-agent-codec`, `ailh-agent-runtime`, `ailh-content`, `ailh-context`, `ailh-context-bridge`, `ailh-control`, `ailh-orchestration`, `ailh-services`, `ailh-session`, `ailh-skills`, `ailh-workflow` |
| `:provider-registry` | `1.0` | `:active` | `:core-service` | no | `:core/model-gateway` | — | — | `ailh-llm` / `ailh-llm` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-llm-providers`, `ailh-orchestration`, `ailh-services` |
| `:credential-provider` | `1.0` | `:active` | `:core-service` | no | `:core/credential-provider` | — | — | `ailh-llm-providers` / `ailh-llm-providers` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:agent-registry` | `1.0` | `:active` | `:core-service` | no | `:core/agent-registry` | — | — | `ailh-agent-runtime` / `ailh-agent-runtime` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent-runtime`, `ailh-services` |
| `:agent-loop` | `1.0` | `:active` | `:core-service` | no | `:core/agent-loop` | — | — | `ailh-agent-runtime` / `ailh-agent-runtime` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent-runtime`, `ailh-orchestration`, `ailh-services` |
| `:run-manager` | `1.0` | `:active` | `:core-service` | no | `:core/run-manager` | `:agent-registry`, `:agent-loop` | `:persistence-service` | `ailh-agent-protocol` / `ailh-agent-protocol` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:run/created`, `:run/queued`, `:run/started`, `:run/step-started`, `:run/step-completed`, `:run/waiting`, `:run/resumed`, `:run/finalizing`, `:run/cancelled`, `:run/completed`, `:run/failed`, `:run/timed-out` | `ailh-services` |
| `:workspace-service` | `1.0` | `:active` | `:core-service` | no | `:core/workspace` | — | — | `ailh-workspace` / `ailh-workspace` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:workspace/created`, `:workspace/activated`, `:workspace/suspended`, `:workspace/archived`, `:workspace/deleted` | — |
| `:task-service` | `1.0` | `:active` | `:core-service` | no | `:core/task` | — | — | `ailh-task` / `ailh-task` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:task/created`, `:task/ready`, `:task/started`, `:task/completed`, `:task/failed`, `:task/cancelled`, `:task/blocked` | — |
| `:artifact-service` | `1.0` | `:active` | `:core-service` | no | `:core/content-store` | — | `:content-store` | `ailh-content` / `ailh-content` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:artifact/created`, `:artifact/available`, `:artifact/superseded`, `:artifact/archived`, `:artifact/deleted` | — |
| `:memory-service` | `1.0` | `:active` | `:core-service` | no | `:core/memory` | — | `:security-manager`, `:persistence-service` | `ailh-memory` / `ailh-memory` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:memory/created`, `:memory/validated`, `:memory/persisted`, `:memory/indexing-started`, `:memory/indexing-completed`, `:memory/indexing-failed`, `:memory/activated`, `:memory/updated`, `:memory/superseded`, `:memory/expired`, `:memory/deleted`, `:memory/accessed`, `:memory/search-executed`, `:memory/consolidation-started`, `:memory/consolidation-completed`, `:memory/fact-extracted`, `:memory/conflict-detected`, `:memory/summary-created`, `:memory/provider-state`, `:episode/created`, `:entity/created`, `:entity/updated`, `:entity/deleted`, `:relation/created`, `:relation/deleted` | — |
| `:context-controller` | `1.0` | `:active` | `:core-service` | no | `:core/context` | `:context-budgets`, `:context-compaction`, `:context-spill`, `:content-store` | — | `ailh-agent-protocol` / `ailh-agent-protocol` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent-runtime`, `ailh-services` |
| `:session-persistence` | `1.0` | `:active` | `:core-service` | yes | `:core/session` | `:session-backend-provider` | `:persistence-service` | `ailh-session` / `ailh-session` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-control`, `ailh-observability`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills`, `ailh-workflow` |
| `:session-backend` | `1.0` | `:active` | `:core-service` | yes | `:core/session` | `:session-backend-provider` | — | `ailh-session` / `ailh-session` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application`, `ailh-control`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services` |
| `:session-backend-provider` | `1.0` | `:active` | `:core-service` | yes | `:provider/session-memory`, `:provider/session-file` | — | — | `ailh-session` / `ailh-session` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:persistence-service` | `1.0` | `:active` | `:core-service` | yes | `:core/persistence` | `:persistence-backend-provider` | — | `ailh-persistence` / `ailh-persistence` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-agent-runtime`, `ailh-orchestration`, `ailh-session`, `ailh-workflow` |
| `:persistence-backend-provider` | `1.0` | `:active` | `:core-service` | yes | `:provider/persistence-memory`, `:provider/persistence-file`, `:provider/persistence-postgres`, `:provider/persistence-sqlite` | — | — | `ailh-persistence` / `ailh-persistence` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | — |
| `:observability-hooks` | `1.0` | `:active` | `:core-service` | no | `:core/observability` | — | `:session-persistence` | `ailh-observability` / `ailh-observability` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-application` |
| `:skill-registry` | `1.0` | `:active` | `:core-service` | no | `:core/skills` | — | — | `ailh-skills` / `ailh-skills` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-orchestration-runtime`, `ailh-services`, `ailh-workflow` |
| `:skill-catalog` | `1.0` | `:active` | `:core-service` | no | `:core/skills` | — | — | `ailh-skills` / `ailh-skills` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-orchestration-runtime` |
| `:workflow-registry` | `1.0` | `:active` | `:core-service` | no | `:core/workflow` | — | — | `ailh-workflow` / `ailh-workflow` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound` | `ailh-orchestration-runtime`, `ailh-services` |
| `:workflow-service` | `1.0` | `:active` | `:core-service` | no | `:core/workflow` | — | `:task-service`, `:security-manager`, `:security-pipeline`, `:skill-registry` | `ailh-workflow` / `ailh-workflow` | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`, `:workflow/created`, `:workflow/ready`, `:workflow/started`, `:workflow/waiting`, `:workflow/paused`, `:workflow/resumed`, `:workflow/step-scheduled`, `:workflow/step-started`, `:workflow/step-completed`, `:workflow/step-failed`, `:workflow/step-retry-wait`, `:workflow/step-indeterminate`, `:workflow/completed`, `:workflow/failed`, `:workflow/cancelled`, `:workflow/compensating`, `:workflow/compensated`, `:workflow/manual-intervention-required`, `:workflow/timer-fired`, `:workflow/signal-received`, `:workflow/approval-requested`, `:workflow/approval-decided`, `:workflow/plan-revised`, `:workflow/compensation-started`, `:workflow/compensation-completed`, `:workflow/recovery-started`, `:workflow/recovery-completed`, `:workflow/checkpoint-created`, `:workflow/activity-dispatched` | `ailh-orchestration-runtime`, `ailh-services` |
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
| `:agent/definition-registered` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:agent/definition-version-registered` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:agent/handoff-accepted` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:agent/handoff-completed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:agent/handoff-failed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:agent/handoff-requested` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:approval` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:artifact` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:artifact/archived` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:artifact/available` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:artifact/created` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:artifact/deleted` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:artifact/superseded` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:assistant-attempt-end` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:assistant-attempt-start` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:assistant-stream` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:authorization/allowed` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:authorization/approval-required` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:authorization/denied` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:authorization/indeterminate` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:authorization/requested` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:capability-bundle/activated` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:capability-bundle/created` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:capability/denied` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:capability/issued` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:capability/revoked` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:capability/selection-completed` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:capability/validated` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:closer` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:compaction` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:context/assembled` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:context/compacted` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:context/snapshot-created` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:context/source-failed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:execution/authorized` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:execution/cancelled` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:execution/completed` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:execution/failed` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:execution/indeterminate` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:execution/requested` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:execution/started` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:execution/timed-out` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:execution/waiting` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:extension` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:instruction` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:interruption` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:isolation/contained` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:isolation/prepared` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:isolation/violation` | 1 | `:execution-event` | `:execution` | no | `:emit` | yes | — | payload schema |
| `:kernel/service-available` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:kernel/service-rebound` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:kernel/service-unavailable` | 1 | `:kernel-event` | `:kernel` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:message` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:model/request-completed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:model/request-failed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:model/request-started` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:model/stream-cancelled` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:model/stream-completed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:model/stream-started` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:package/activated` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:package/discovered` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:package/downloaded` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:package/installed` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:package/revoked` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:package/uninstalled` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:package/updated` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:package/verified` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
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
| `:policy/created` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:policy/published` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:policy/revoked` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:policy/updated` | 1 | `:security-event` | `:security` | no | `:emit` | yes | — | payload schema |
| `:retry` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:run/cancelled` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/completed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/created` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/failed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/finalizing` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/queued` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/resumed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/started` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/step-completed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/step-started` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/timed-out` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:run/waiting` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:sandbox` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:security/approval` | 1 | `:kernel-event` | `:security` | yes | `:cascade` | yes | — | schema + dispatch mode + payload |
| `:security/policy` | 1 | `:kernel-event` | `:security` | yes | `:cascade` | yes | — | schema + dispatch mode + payload |
| `:session/activated` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:session/closed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:session/created` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:session/idle` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:skill/activated` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/context-built` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/deactivated` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/deprecated` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/discovery-completed` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/loaded` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/package-activated` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/package-installed` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/package-removed` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/package-revoked` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/package-updated` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/registered` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/rejected` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/revoked` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:skill/selected` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:step-end` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:step-start` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:task/blocked` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:task/cancelled` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:task/completed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:task/created` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:task/failed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:task/ready` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:task/started` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:tool-call` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:tool-guard` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:tool-intent` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:tool-result` | 1 | `:session-event` | `:agent` | yes | — | yes | encode/decode | schema + dispatch mode + payload |
| `:tool-schema-snapshot` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:tool/approval-required` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:tool/completed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:tool/discovery-completed` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:tool/failed` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:tool/provider-bound` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:tool/provider-registered` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:tool/provider-unbound` | 1 | `:skill-tool-package-event` | `:skills` | no | `:emit` | yes | — | payload schema |
| `:tool/question` | 1 | `:kernel-event` | `:tools` | yes | `:cascade` | yes | — | schema + dispatch mode + payload |
| `:tool/started` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:turn-end` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:turn-start` | 1 | `:session-event` | `:agent` | no | — | — | encode/decode | descriptor presence |
| `:workflow/activity-dispatched` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/approval-decided` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/approval-requested` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/cancelled` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/checkpoint-created` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/compensated` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/compensating` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/compensation-completed` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/compensation-started` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/completed` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/created` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/failed` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/manual-intervention-required` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/paused` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/plan-revised` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/ready` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/recovery-completed` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/recovery-started` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/resumed` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/signal-received` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/started` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/step-completed` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/step-failed` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/step-indeterminate` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/step-retry-wait` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/step-scheduled` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/step-started` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/timer-fired` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workflow/waiting` | 1 | `:workflow-event` | `:workflow` | no | `:emit` | yes | — | payload schema |
| `:workspace/activated` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:workspace/archived` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:workspace/created` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:workspace/deleted` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |
| `:workspace/suspended` | 1 | `:runtime-event` | `:agent-runtime` | yes | `:emit` | yes | — | schema + dispatch mode + payload |

## 5. Key event payload schemas and dispatch invariants

### `:agent/definition-registered`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:agent/definition-version-registered`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:agent/handoff-accepted`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:agent/handoff-completed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:agent/handoff-failed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:agent/handoff-requested`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:approval`

- version: 1
- owner/category: :agent / :session-event
- dispatch mode: — (codec event)
- codec: encode/decode
- payload schema: (PLIST TAG APPROVAL ALLOW-UNKNOWN-P T FIELDS ((TOOL-CALL-ID STRING REQUIRED-P T) (TOOL-ID SYMBOL REQUIRED-P T) (PHASE KEYWORD REQUIRED-P T) (APPROVED-P BOOLEAN REQUIRED-P T) (REASON (OR STRING NULL) REQUIRED-P T) (ARGUMENTS LIST REQUIRED-P T)))

### `:artifact/archived`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:artifact/available`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:artifact/created`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:artifact/deleted`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:artifact/superseded`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:context/assembled`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:context/compacted`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:context/snapshot-created`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:context/source-failed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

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

### `:model/request-completed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((REQUEST-ID STRING REQUIRED-P T) (OPERATION (ENUM COMPLETE STREAM) REQUIRED-P T) (STATUS (ENUM STARTED COMPLETED FAILED CANCELLED) REQUIRED-P T) (PROVIDER-ID (OR SYMBOL NULL) REQUIRED-P NIL) (MODEL (OR STRING NULL) REQUIRED-P NIL) (FINISH-REASON (OR KEYWORD STRING NULL) REQUIRED-P NIL) (ATTEMPT-COUNT INTEGER REQUIRED-P NIL) (RETRY-COUNT INTEGER REQUIRED-P NIL) (FALLBACK-COUNT INTEGER REQUIRED-P NIL) (USAGE (OR NULL PLIST) REQUIRED-P NIL) (USAGE-SOURCE (OR KEYWORD STRING NULL) REQUIRED-P NIL) (COST (OR NULL PLIST) REQUIRED-P NIL) ...))

### `:model/request-failed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((REQUEST-ID STRING REQUIRED-P T) (OPERATION (ENUM COMPLETE STREAM) REQUIRED-P T) (STATUS (ENUM STARTED COMPLETED FAILED CANCELLED) REQUIRED-P T) (PROVIDER-ID (OR SYMBOL NULL) REQUIRED-P NIL) (MODEL (OR STRING NULL) REQUIRED-P NIL) (FINISH-REASON (OR KEYWORD STRING NULL) REQUIRED-P NIL) (ATTEMPT-COUNT INTEGER REQUIRED-P NIL) (RETRY-COUNT INTEGER REQUIRED-P NIL) (FALLBACK-COUNT INTEGER REQUIRED-P NIL) (USAGE (OR NULL PLIST) REQUIRED-P NIL) (USAGE-SOURCE (OR KEYWORD STRING NULL) REQUIRED-P NIL) (COST (OR NULL PLIST) REQUIRED-P NIL) ...))

### `:model/request-started`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((REQUEST-ID STRING REQUIRED-P T) (OPERATION (ENUM COMPLETE STREAM) REQUIRED-P T) (STATUS (ENUM STARTED COMPLETED FAILED CANCELLED) REQUIRED-P T) (PROVIDER-ID (OR SYMBOL NULL) REQUIRED-P NIL) (MODEL (OR STRING NULL) REQUIRED-P NIL) (FINISH-REASON (OR KEYWORD STRING NULL) REQUIRED-P NIL) (ATTEMPT-COUNT INTEGER REQUIRED-P NIL) (RETRY-COUNT INTEGER REQUIRED-P NIL) (FALLBACK-COUNT INTEGER REQUIRED-P NIL) (USAGE (OR NULL PLIST) REQUIRED-P NIL) (USAGE-SOURCE (OR KEYWORD STRING NULL) REQUIRED-P NIL) (COST (OR NULL PLIST) REQUIRED-P NIL) ...))

### `:model/stream-cancelled`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((REQUEST-ID STRING REQUIRED-P T) (OPERATION (ENUM COMPLETE STREAM) REQUIRED-P T) (STATUS (ENUM STARTED COMPLETED FAILED CANCELLED) REQUIRED-P T) (PROVIDER-ID (OR SYMBOL NULL) REQUIRED-P NIL) (MODEL (OR STRING NULL) REQUIRED-P NIL) (FINISH-REASON (OR KEYWORD STRING NULL) REQUIRED-P NIL) (ATTEMPT-COUNT INTEGER REQUIRED-P NIL) (RETRY-COUNT INTEGER REQUIRED-P NIL) (FALLBACK-COUNT INTEGER REQUIRED-P NIL) (USAGE (OR NULL PLIST) REQUIRED-P NIL) (USAGE-SOURCE (OR KEYWORD STRING NULL) REQUIRED-P NIL) (COST (OR NULL PLIST) REQUIRED-P NIL) ...))

### `:model/stream-completed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((REQUEST-ID STRING REQUIRED-P T) (OPERATION (ENUM COMPLETE STREAM) REQUIRED-P T) (STATUS (ENUM STARTED COMPLETED FAILED CANCELLED) REQUIRED-P T) (PROVIDER-ID (OR SYMBOL NULL) REQUIRED-P NIL) (MODEL (OR STRING NULL) REQUIRED-P NIL) (FINISH-REASON (OR KEYWORD STRING NULL) REQUIRED-P NIL) (ATTEMPT-COUNT INTEGER REQUIRED-P NIL) (RETRY-COUNT INTEGER REQUIRED-P NIL) (FALLBACK-COUNT INTEGER REQUIRED-P NIL) (USAGE (OR NULL PLIST) REQUIRED-P NIL) (USAGE-SOURCE (OR KEYWORD STRING NULL) REQUIRED-P NIL) (COST (OR NULL PLIST) REQUIRED-P NIL) ...))

### `:model/stream-started`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((REQUEST-ID STRING REQUIRED-P T) (OPERATION (ENUM COMPLETE STREAM) REQUIRED-P T) (STATUS (ENUM STARTED COMPLETED FAILED CANCELLED) REQUIRED-P T) (PROVIDER-ID (OR SYMBOL NULL) REQUIRED-P NIL) (MODEL (OR STRING NULL) REQUIRED-P NIL) (FINISH-REASON (OR KEYWORD STRING NULL) REQUIRED-P NIL) (ATTEMPT-COUNT INTEGER REQUIRED-P NIL) (RETRY-COUNT INTEGER REQUIRED-P NIL) (FALLBACK-COUNT INTEGER REQUIRED-P NIL) (USAGE (OR NULL PLIST) REQUIRED-P NIL) (USAGE-SOURCE (OR KEYWORD STRING NULL) REQUIRED-P NIL) (COST (OR NULL PLIST) REQUIRED-P NIL) ...))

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

### `:run/cancelled`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/completed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/created`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/failed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/finalizing`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/queued`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/resumed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/started`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/step-completed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/step-started`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/timed-out`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:run/waiting`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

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

### `:session/activated`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:session/closed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:session/created`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:session/idle`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:task/blocked`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:task/cancelled`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:task/completed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:task/created`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:task/failed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:task/ready`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:task/started`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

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

### `:tool/approval-required`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:tool/completed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:tool/failed`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:tool/question`

- version: 1
- owner/category: :tools / :kernel-event
- dispatch mode: `:cascade`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((TOOL-ID (OR KEYWORD NULL) REQUIRED-P T) (REQUEST ANY REQUIRED-P T) (EXECUTION-CONTEXT ANY)))

### `:tool/started`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:workspace/activated`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:workspace/archived`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:workspace/created`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:workspace/deleted`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

### `:workspace/suspended`

- version: 1
- owner/category: :agent-runtime / :runtime-event
- dispatch mode: `:emit`
- codec: —
- payload schema: (PLIST ALLOW-UNKNOWN-P T FIELDS ((RUN-ID ANY REQUIRED-P NIL) (AGENT-ID ANY REQUIRED-P NIL) (DEFINITION-ID ANY REQUIRED-P NIL) (VERSION ANY REQUIRED-P NIL) (CONTEXT-ID ANY REQUIRED-P NIL) (STEP-ID ANY REQUIRED-P NIL) (HANDOFF-ID ANY REQUIRED-P NIL) (STATE ANY REQUIRED-P NIL) (OUTCOME ANY REQUIRED-P NIL) (STATUS ANY REQUIRED-P NIL) (KIND ANY REQUIRED-P NIL) (SEQUENCE ANY REQUIRED-P NIL) ...))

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
