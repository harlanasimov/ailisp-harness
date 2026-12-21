# Lisp Harness

A Lisp-native AI Agent Harness built with Common Lisp and SBCL.

The goal is a production-oriented agent runtime with a small plugin-based
kernel, explicit interfaces, and native Lisp extensibility — not a thin wrapper
around an LLM API.

## Status

**M0 — Engineering bootstrap (complete)**

- Minimal plugin kernel: plugin registry, explicit lifecycle, dependency
  ordering, context-based dependency injection.
- Example plugin published as a separate ASDF system.
- FiveAM test suite.
- Architecture, decision, and roadmap documentation.

The Agent Runtime, LLM provider abstraction, tool execution, session
persistence, skills/workflows, subagents, and Emacs integration are planned for
later milestones. See [docs/roadmap.md](docs/roadmap.md).

## Requirements

- [SBCL](https://www.sbcl.org/) (tested with 2.6.11)
- ASDF (bundled with SBCL; tested with 3.3.1)
- [Quicklisp](https://www.quicklisp.org/beta/) for FiveAM (tested with 1.4.3)
- Git

The project is not installed into Quicklisp's local projects; systems are loaded
directly from the repository's `.asd` files as shown below.

## Quick start

Load the core kernel system:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "lisp-harness.asd"))' \
  --eval '(asdf:load-system "lisp-harness")'
```

Run the example plugin interactively:

```lisp
(asdf:load-system "lisp-harness/plugin-example")
(let* ((kernel (lisp-harness.kernel:make-kernel))
       (plugin (lisp-harness.plugin.example:make-example-plugin)))
  (lisp-harness.kernel:kernel-register-plugin kernel plugin)
  (lisp-harness.kernel:kernel-start kernel)
  (context-get (lisp-harness.kernel:kernel-context kernel)
               lisp-harness.plugin.example:+greeting-service-key+))
```

## Running tests

```sh
./scripts/run-tests.sh
```

Or invoke ASDF directly:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "lisp-harness.asd"))' \
  --eval '(asdf:load-asd (truename "lisp-harness-tests.asd"))' \
  --eval '(asdf:test-system "lisp-harness")'
```

## Project layout

```text
lisp-harness/
├── AGENTS.md                       # Development rules for coding agents
├── README.md
├── lisp-harness.asd                # Core kernel + example plugin systems
├── lisp-harness-tests.asd          # FiveAM test system
├── scripts/
│   └── run-tests.sh
├── src/
│   └── kernel/
│       ├── package.lisp            # Public kernel API exports
│       ├── protocol.lisp           # Plugin generic functions
│       ├── conditions.lisp         # Condition hierarchy
│       ├── context.lisp            # Dependency-injection context
│       ├── plugin.lisp             # <plugin> base class
│       └── kernel.lisp             # <kernel> registry and lifecycle
├── plugins/
│   └── example/
│       ├── package.lisp
│       └── example.lisp            # Example plugin (separate ASDF system)
├── tests/
│   ├── package.lisp
│   ├── suite.lisp
│   ├── context-tests.lisp
│   ├── kernel-tests.lisp
│   └── example-plugin-tests.lisp
└── docs/
    ├── architecture.md
    ├── architecture-decisions.md
    └── roadmap.md
```

## Design at a glance

- **Minimal kernel** — `lisp-harness.kernel` knows about plugins, their
  lifecycle, dependency ordering, and a context. It has no knowledge of agents,
  LLMs, tools, or sessions.
- **CLOS + generic functions** — capabilities extend the system by subclassing
  `<plugin>` and specializing `plugin-initialize`, `plugin-start`, and
  `plugin-stop`.
- **Explicit lifecycle** — plugins move through `:new → :registered →
  :initialized → :started → :stopped` (or `:failed`). Invalid transitions signal
  conditions.
- **Context injection** — plugins receive a `<context>` explicitly; services are
  published and looked up by symbol keys. Core modules use no global mutable
  state.
- **Separated systems** — the example plugin and tests are separate ASDF
  systems that depend on the core, demonstrating the intended decoupling.

## Documentation

- [Architecture](docs/architecture.md)
- [Architecture decisions](docs/architecture-decisions.md)
- [Roadmap](docs/roadmap.md)
- [Coding agent rules](AGENTS.md)

## Current limitations

- No Agent Runtime, LLM provider, tool system, memory, sessions, workflows, or
  Emacs interface yet.
- Kernels cannot be restarted or reconfigured after shutdown; create a new
  kernel instance.
- Plugin discovery/loading is manual (instantiate and register); there is no
  manifest format or dynamic unload yet.
- Plugin dependency constraints are limited to existence and acyclic ordering;
  version constraints are not supported.
