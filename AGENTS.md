# Lisp Harness — Coding Agent Development Rules

## Project

Build a new Lisp-native AI Agent Harness from scratch using Common Lisp and SBCL.

The system should provide:

- Plugin-based runtime architecture
- LLM provider abstraction
- Agent execution loop
- Tool calling and execution
- Session persistence and replay
- Skills and workflow support
- Subagent orchestration
- Runtime introspection and dynamic extension
- Emacs-native development and control interface

The goal is a production-oriented Common Lisp Agent Runtime, not a thin wrapper around an LLM API.

## Language

- Common Lisp is the primary implementation language.
- SBCL is the primary target implementation.
- Use ASDF for project and system management.
- Use CLOS and Generic Functions for extensible interfaces.
- Use standard Common Lisp wherever practical.
- Avoid Python and Node.js as core runtime dependencies.
- External programs may be used as isolated tools when justified.

## Architecture

- Keep the Kernel small.
- Implement capabilities as plugins.
- Separate interfaces from implementations.
- Separate Agent logic from LLM providers.
- Separate Tool definitions from Tool execution.
- Separate Session state from Agent state.
- Avoid unnecessary coupling between modules.
- Prefer explicit dependency injection over global mutable state.
- Use Generic Functions as stable extension points.
- Do not build a monolithic application.

## Development Process

- Implement one bounded feature per task.
- Inspect existing code before making changes.
- Do not rewrite unrelated modules.
- Every feature must include tests.
- Every task must pass ASDF compilation and automated tests.
- Never claim tests passed without executing them.
- Report compiler warnings, failures, and unresolved TODOs.
- Update architecture documentation when interfaces change.
- Keep README.md and README.zh.md in sync whenever user-facing CLI, profile,
  script, workflow, or documentation behavior changes.
- Run `./scripts/check-docs.sh` after changing README.md or README.zh.md.
- Do not introduce new dependencies without justification.

## Coding Style

- Use explicit package definitions.
- Avoid accidental symbol exports.
- Prefer descriptive function and class names.
- Use meaningful error conditions.
- Keep functions small and testable.
- Avoid hidden side effects.
- Document public interfaces.
- Use readable Lisp code rather than excessive abstraction.

## Security

- Never hardcode API credentials.
- Validate external input.
- Do not execute arbitrary LLM-generated code in the main Lisp process.
- Use explicit Tool permissions.
- Require approval for high-risk actions.
- Enforce filesystem and process execution boundaries.
- Treat external model output as untrusted data.

## Completion Criteria

A task is complete only when:

1. Implementation is finished.
2. Code compiles.
3. Automated tests pass.
4. Documentation is updated if required.
5. Git diff has been reviewed.
6. Limitations and known issues are reported.

## Final Report

For each task, report:

- What was implemented
- Files changed
- Architecture decisions
- Tests executed
- Test results
- Known limitations
- Suggested next task
