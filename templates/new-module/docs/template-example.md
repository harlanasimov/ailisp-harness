# Template Example Module

This document is the module-level documentation template. Copy it to
`docs/<module>.md` and replace the example responsibilities with the new
module's actual contracts.

## Ownership and layer

Describe the owning system, source directory, target layer, and package
boundary. Link the relevant section of `docs/architecture.md` and add the
package to the layer map in `t/architecture/package-graph-tests.lisp`.

## Package and dependency boundaries

List the public package exports and allowed dependencies. New modules must
have one explicit package, keep dependencies one-way and acyclic, and avoid
importing application/UI layers or capability internals.

## Protocol

Document the CLOS classes, conditions, and generic functions that form the
cross-domain extension surface in `protocol.lisp`. Keep implementation details
and concrete adapters out of the protocol.

## Model

Document immutable records, constructors, accessors, and serialization/version
constraints in `model.lisp`. Model objects must not hide mutable global state.

## Conditions and validation

Document structured conditions, `:reason`/`:report` output, fail-closed
validation, and restart boundaries in `conditions.lisp` and `validation.lisp`.
Never use `ignore-errors`; use explicit error policies or restarts.

## Runtime composition

Document explicit dependency injection, composition/registry behavior, and
ownership/lifecycle cleanup in `runtime.lisp`. Runtime code must not be
imported by capability modules.

## Adapters

Document concrete adapter/provider implementations in `adapters.lisp`. Adapters
implement protocol generics, supervise external resources, bound input/output,
honor timeouts/cancellation, and never evaluate authorization or governance
policy.

## Tests

Describe focused offline tests under `t/<module>/` and the matching FiveAM
suite in `t/suite.lisp`. Cover normal paths, validation failures, duplicate or
version conflicts, lifecycle cleanup, and boundary isolation. Register new test
modules in `t/architecture/compliance-tests.lisp`.

## Documentation

Update `docs/architecture.md`, `docs/developer-guide.md`,
`docs/package-dependencies.md`, `docs/contract-inventory.md`,
`docs/architecture-decisions.md`, and user-facing docs when behavior changes.
Follow the checklist in `docs/developer-guide.md` and the template in
`templates/new-module/`.

## Limitations

Record known limitations, deferred work, temporary allowlist exceptions, and
any opt-in live checks. Do not leave stale claims or unverified counts.
