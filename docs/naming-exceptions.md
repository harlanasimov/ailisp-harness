# Naming Exceptions

This document records explicit exceptions to [RFC-0000](rfcs/RFC-0000-lisp-engineering-standard.md)
under RFC-0000 section 21.1. Each exception states the affected rule, technical
justification, scope, risks, alternatives considered, and approval record.

## E-0001 — External wire and protocol identifiers as keyword symbols

- **Affected rule:** RFC-0000 §8.1 requires all Lisp symbols to use lowercase
  kebab-case.
- **Technical justification:** Tool ids, JSON schema parameter names,
  telemetry/event attribute keys, LSP/ACP method and tool names, and control
  status tokens are external identifiers consumed by clients, persisted
  sessions, or wire schemas. Their spelling (dots or underscores) is part of an
  interoperability surface and cannot be changed without protocol or migration
  work.
- **Scope:** Keyword symbols that name external helpers, attrs, tool ids, or
  schema keys at integration and observability boundaries. Internal task,
  recovery, and orchestration status keywords are not covered and use
  kebab-case (for example `:in-progress` and `:not-started`).
- **Requirements:**
  - External identifiers are confined to boundary definitions, codecs,
    schemas, and their tests.
  - New internal symbols, status values, and control-flow keywords use lowercase
    kebab-case.
  - Wire identifiers should be replaced by explicit string constants where no
    keyword lookup or Lisp data representation is required.
  - Any new non-kebab keyword requires review and an entry in this document.
- **Risks:** Dotted and underscored keyword names look inconsistent with ordinary
  Lisp symbols; serialization or lookup code may depend on their exact names.
- **Alternative considered:** Rename every wire identifier to kebab-case
  (rejected: breaking compatible JSON schemas, tool ids, and persisted data), or
  convert all boundary keywords to strings (deferred; requires a larger
  compatibility migration).
- **Approval record:** Accepted as part of RFC-0000 Phase 2 naming cleanup on
  2026-12-23.

## E-0002 — Generated CLOS slot accessors without individual docstrings

- **Affected rule:** RFC-0000 §15.3/§9.3 requires meaningful documentation
  strings on public functions and classes.
- **Technical justification:** Accessors generated automatically from `defclass`
  `:reader`, `:writer`, and `:accessor` slot options are defined by slot names
  and class documentation. Requiring individual prose for every generated slot
  reader or writer would add repetitive low-value text without improving
  discoverability of the hand-written public API.
- **Scope:** Automatically generated CLOS slot accessors only. Hand-written
  public functions, classes, conditions, macros, and important generic
  functions have documentation strings.
- **Risks:** Generated accessors do not expose per-slot documentation through
  `(documentation accessor 'function)`; API documentation generators may list
  them without descriptions. Individual slot `:documentation` options can be
  added when a specific slot contract needs prose.
- **Alternative considered:** Add `:documentation` to every slot across all
  classes (rejected for now as bulk low-value churn; can be revisited with
  documentation tooling).
- **Approval record:** Accepted as part of RFC-0000 Phase 2 naming cleanup on
  2026-12-23.

## E-0003 — Internal `%` prefix

- **Affected rule:** RFC-0000 §8.1 requires lowercase kebab-case symbols.
- **Technical justification:** RFC-0000 §7.6 explicitly recommends the `%`
  prefix to identify internal implementation functions. Keeping that prefix
  distinguishes private helpers from exported API without changing package
  visibility.
- **Scope:** Internal `%`-prefixed functions and variables only; exported public
  symbols do not rely on the prefix.
- **Risks:** `%`-prefixed internal symbols are visible in the package when
  inspected, but they are not part of the public API and must not be exported
  except as documented extension hooks.
- **Alternative considered:** Remove `%` prefixes and rely only on unexported
  package symbols (rejected: loses a quick readability signal in source).
- **Approval record:** Accepted as part of RFC-0000 Phase 2 naming cleanup on
  2026-12-23.
