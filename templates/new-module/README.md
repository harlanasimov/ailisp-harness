# New-Module Template (R6-04)

Copy this directory when adding a production module. It is a minimal,
self-contained example (`ailh-template-example`) that demonstrates the
required responsibility boundaries without adding runtime dependencies beyond
`ailh-kernel` for the shared `harness-error` condition.

## Required structure

```text
src/<module>/
  package.lisp          # one explicit package, reviewed public exports
  protocol.lisp         # public classes/conditions/generics (extension surface)
  model.lisp            # immutable domain records and accessors
  conditions.lisp       # structured module conditions with :report/:reason
  validation.lisp       # fail-closed validation and constructors
  runtime.lisp          # explicit injected composition/registry
  adapters.lisp         # concrete adapters implementing the protocol
t/<module>/<module>-tests.lisp
docs/<module>.md
```

The template keeps the same repository-shaped fixture under
`templates/new-module/`:

- `ailh-template-example.asd` — serial ASDF components in dependency order.
- `src/template-example/package.lisp` — package and reviewed export surface.
- `src/template-example/protocol.lisp` — `template-adapter` and execution
  generic.
- `src/template-example/model.lisp` — `template-item` record and accessors.
- `src/template-example/conditions.lisp` — `template-error` and
  `invalid-template-item`.
- `src/template-example/validation.lisp` — fail-closed validation and
  `make-template-item`.
- `src/template-example/runtime.lisp` — `template-runtime` explicit adapter
  registry/execution.
- `src/template-example/adapters.lisp` — `function-template-adapter` concrete
  adapter.
- `t/template-example/template-example-tests.lisp` — focused FiveAM tests to
  copy into `t/<module>/`.
- `docs/template-example.md` — module documentation to copy into `docs/`.

## Checklist before merging

1. Place files under the target directory in the
   [architecture ownership matrix](../../docs/architecture.md), register them
   in the owning `.asd` in dependency order, and add the package to the layer
   map in `t/architecture/package-graph-tests.lisp`.
2. Put tests under `t/<module>/`, register them in `ailh-tests.asd` and
   `t/suite.lisp`, and update the allowed test directory list in
   `t/architecture/compliance-tests.lisp`.
3. Document the module in `docs/architecture.md`, `docs/developer-guide.md`,
   and `docs/package-dependencies.md`, and record cross-domain contracts in
   `docs/contract-inventory.md` and `docs/architecture-decisions.md`.
4. Follow the full checklist in
   [Developer Guide](../../docs/developer-guide.md#43-new-module-checklist-and-contract-registration-points).
5. Keep `package.lisp` as the only boundary, use `#:` uninterned symbols,
   declare explicit dependencies, and never add a hidden global registry or
   policy evaluation inside an adapter.
6. Run focused module tests and the architecture/compliance suites, then
   `./scripts/check.sh`.
