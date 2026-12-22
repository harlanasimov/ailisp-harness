# AILisp Harness User Guide

[English](user-guide.md) | [中文](user-guide.zh.md)

This guide provides a concise English entry point for developers and users.
The complete Chinese user guide is
[user-guide.zh.md](user-guide.zh.md). Detailed architecture and protocol
reference is in [Architecture](architecture.md).

## Requirements

- SBCL 2.6.11 and ASDF 3.3.1 in the reference environment.
- Quicklisp and FiveAM for tests.
- Git and `curl`.
- Emacs is optional.

## CLI

The repository wrapper is:

```sh
./scripts/ailisp-harness [options] COMMAND ...
```

Common commands:

```sh
./scripts/ailisp-harness help
./scripts/ailisp-harness version
./scripts/ailisp-harness --profile profile.sexp run "Hello"
./scripts/ailisp-harness --profile profile.sexp chat --session chat-1
./scripts/ailisp-harness --profile profile.sexp sessions list
```

Use `--help` or the command-specific help for the current option list.

## Profiles

Profiles are validated S-expressions. Credentials are environment references,
not raw secrets:

```lisp
(:id "local"
 :session-directory "/tmp/ailisp-harness-sessions/"
 :providers
 ((:kind :deepseek
   :id :deepseek
   :model "deepseek-chat"
   :credential-env "DEEPSEEK_API_KEY"))
 :provider-id :deepseek
 :model "deepseek-chat"
 :system-prompt "You are a concise assistant."
 :max-turns 8)
```

Profile/configuration details are in [Configuration](configuration.md).

## Sessions

The primary durable workflow is:

```sh
./scripts/ailisp-harness --profile profile.sexp sessions create demo
./scripts/ailisp-harness --profile profile.sexp sessions projection demo \
  --with-messages --with-trace
./scripts/ailisp-harness --profile profile.sexp sessions export demo \
  --format markdown --output demo.md
./scripts/ailisp-harness --profile profile.sexp sessions fork demo demo-fork
./scripts/ailisp-harness --profile profile.sexp sessions replay demo
```

## Tools and approvals

Permission and approval modes include read-only, workspace-write, and
danger-full-access policy profiles. High-risk tools require policy/approval
checks and fail closed in non-interactive contexts.

Example:

```sh
./scripts/ailisp-harness --profile profile.sexp \
  --permission-mode workspace-write --approval-policy ask \
  run "Inspect the workspace and summarize risks."
```

## Control and protocol interfaces

Available interfaces include:

- headless CLI and TUI/REPL;
- stdio and loopback TCP control services;
- ACP and SDK JSON-RPC stdio adapters;
- a single-user loopback remote control client;
- the Emacs interface.

See [Acceptance](acceptance.md), [Error Codes](error-codes.md),
[JSON Events](json-events.md), and [Observability](observability.md) for
protocol and operations details.

## Executable

Build a platform-specific executable:

```sh
./scripts/build-executable.sh /tmp/ailisp-harness
/tmp/ailisp-harness version
```

The executable is unsigned and platform-specific.

## Limitations

- Concrete provider HTTP/SSE transport is external `curl`-based.
- OS sandboxing for arbitrary processes is platform-dependent and fail-closed.
- Remote/container transport and OS-enforced quotas have partial or deferred
  implementations.
- Live acceptance requires opt-in gates and configured credentials.
- Runtime details and known limits may differ by milestone; use
  [Architecture](architecture.md) and [Release Notes](release-notes.md).

The complete Chinese guide is [user-guide.zh.md](user-guide.zh.md).
