# RFC-0000: Common Lisp Engineering Standard

| Field | Value |
| --- | --- |
| RFC | 0000 |
| Title | Common Lisp Engineering Standard |
| Status | Accepted |
| Implementation | Refactored |
| Category | Engineering Standards |
| Version | 1.0.0 |
| Depends On | None |
| Related RFCs | None |
| Target Runtime | Common Lisp / SBCL |
| Document | `COMMON-LISP-ENGINEERING-STANDARD.md` |
| Project | Lisp Harness |
| Build System | ASDF |
| Last Updated | 2026-12-23 |

---

## Abstract

This document defines the engineering standards, coding conventions, project organization, naming conventions, package architecture, build system, testing methodology, documentation requirements, and code review rules for the Lisp Harness project.

The purpose is to establish a consistent, maintainable, modular, portable, and production-ready Common Lisp development environment.

All Lisp Harness core modules, official extensions, infrastructure components, and first-party development tools MUST follow this specification unless an approved exception is documented.

This RFC serves as the foundational engineering standard for all subsequent Lisp Harness RFCs.

## 1. Status and Normative Language

### 1.1 Status

This RFC establishes mandatory engineering conventions for Lisp Harness.

Future RFCs MUST comply with this document. If a subsequent RFC requires a deviation, it MUST explicitly identify the affected section and provide a justification.

### 1.2 Normative Terminology

The following keywords indicate requirement levels:

| Keyword | Meaning |
|---|---|
| MUST | Absolute requirement |
| MUST NOT | Absolute prohibition |
| REQUIRED | Mandatory requirement |
| SHOULD | Recommended practice |
| SHOULD NOT | Discouraged practice |
| MAY | Optional practice |

These terms are to be interpreted as normative requirements rather than suggestions.

### 1.3 Scope

This RFC covers:

1. Common Lisp implementation standards.
2. Repository and directory structure.
3. Source file naming.
4. ASDF System naming and organization.
5. Package naming and organization.
6. Symbol naming conventions.
7. Code formatting and style.
8. CLOS and object-oriented design.
9. Macro and DSL development.
10. Conditions and Restart handling.
11. Dependency management.
12. Testing and quality assurance.
13. Documentation.
14. CI/CD and release management.
15. Code review and compliance.

---

## 2. Engineering Principles

Lisp Harness MUST follow these engineering principles.

### 2.1 Explicitness

Dependencies, interfaces, public APIs, module boundaries, and execution contexts SHOULD be explicit.

Implicit global dependencies and hidden coupling SHOULD be avoided.

### 2.2 Modularity

The system MUST be organized into logically independent modules.

Each module SHOULD have:

- A clearly defined responsibility.
- A well-defined public API.
- Explicit dependencies.
- Independent tests.
- Minimal coupling with other modules.

In AILisp Harness, ASDF systems and Common Lisp packages are the
implementation substrate. Replaceable product capabilities are composed at
runtime as built-in core plugins or extension plugins through the bootstrap
host and service-driven plugin tree (RFC-0008). Package boundaries do not
replace versioned service contracts, and ASDF loading does not manage plugin
lifecycle.

### 2.3 Separation of Concerns

The following concerns MUST remain logically separated:

- Domain logic.
- Runtime infrastructure.
- Application services.
- External integrations.
- Persistence.
- Configuration.
- Observability.
- Security and policy enforcement.

### 2.4 Portability

The project SHOULD prioritize ANSI Common Lisp compatibility.

Implementation-specific functionality MUST be isolated behind clearly defined adapters or compatibility layers.

### 2.5 Reproducibility

Builds and releases SHOULD be reproducible.

Dependency versions, source revisions, compiler versions, and build configurations MUST be recorded for production releases.

### 2.6 Interactive Development

REPL-driven development is a first-class engineering practice.

Developers SHOULD use interactive compilation, incremental loading, inspection, debugging, and runtime experimentation.

Interactive development MUST NOT replace automated testing and reproducible builds.

### 2.7 Simplicity

The project SHOULD prefer straightforward Common Lisp solutions over unnecessary abstractions.

CLOS, macros, dynamic binding, and metaprogramming SHOULD be used where they provide concrete architectural benefits.

---

## 3. Common Lisp Implementation Standards

### 3.1 Primary Implementation

SBCL is the primary Common Lisp implementation.

Reasons:

- Native compilation.
- Mature runtime.
- Multithreading.
- Strong debugging facilities.
- Production-oriented performance.
- Broad community adoption.

### 3.2 Supported Implementations

The following implementations MAY be supported:

| Implementation | Intended use |
|---|---|
| SBCL | Primary development and production |
| CCL | Compatibility validation |
| ECL | C/C++ integration and embedding |
| ABCL | JVM interoperability |
| LispWorks | Commercial deployment |
| Allegro CL | Commercial deployment |

### 3.3 Portability Requirements

Core business logic SHOULD avoid implementation-specific APIs.

Implementation-specific functionality MUST be isolated within:

- Platform adapters.
- Runtime adapters.
- FFI modules.
- Compatibility modules.

Implementation-specific dependencies MUST be documented.

### 3.4 Compiler Warnings

The project MUST treat unexpected compiler warnings as engineering defects.

New compiler warnings MUST be investigated and resolved before merging.

Intentional warnings MUST have documented justification.

---

## 4. Repository Structure

### 4.1 Standard Repository Layout

All medium and large Lisp Harness modules SHOULD follow this structure:

```text
ailisp-harness-module/
│
├── ailisp-harness-module.asd
│
├── README.md
├── LICENSE
├── CHANGELOG.md
├── CONTRIBUTING.md
├── CODE_OF_CONDUCT.md
├── .gitignore
├── .editorconfig
│
├── src/
│   ├── package.lisp
│   ├── conditions.lisp
│   ├── config.lisp
│   │
│   ├── core/
│   │   ├── package.lisp
│   │   ├── runtime.lisp
│   │   └── lifecycle.lisp
│   │
│   ├── services/
│   │   ├── package.lisp
│   │   └── service.lisp
│   │
│   ├── adapters/
│   │   ├── package.lisp
│   │   └── adapter.lisp
│   │
│   └── utilities/
│       ├── package.lisp
│       └── utilities.lisp
│
├── t/
│   ├── package.lisp
│   ├── core-tests.lisp
│   ├── service-tests.lisp
│   └── final.lisp
│
├── docs/
│   ├── architecture.md
│   ├── development.md
│   └── api.md
│
├── examples/
│   ├── basic.lisp
│   └── advanced.lisp
│
├── scripts/
│   ├── build.lisp
│   └── test.lisp
│
└── resources/
    ├── schemas/
    └── templates/
```

### 4.2 Directory Responsibilities

| Directory | Responsibility |
|---|---|
| `src/` | Production source code |
| `t/` | Automated tests |
| `docs/` | Technical documentation |
| `examples/` | Executable examples |
| `scripts/` | Development and build scripts |
| `resources/` | Static resources and schemas |

### 4.3 Directory Rules

1. Production source code MUST reside in `src/`.
2. Automated tests MUST reside outside production source directories.
3. Examples MUST NOT be loaded automatically as production components.
4. Generated files MUST NOT be committed unless explicitly required.
5. Directory structures MUST reflect logical responsibilities.
6. Excessive directory nesting SHOULD be avoided.
7. Empty directories MUST NOT be created merely for hypothetical future functionality.

### 4.4 Small Projects

Small projects MAY use a simplified structure:

```text
my-project/
├── my-project.asd
├── README.md
├── src/
│   ├── package.lisp
│   └── main.lisp
└── t/
    └── tests.lisp
```

---

## 5. Source File Naming

### 5.1 Naming Convention

All Common Lisp source files MUST use lowercase kebab-case.

File extensions MUST be `.lisp`.

Examples:

```text
package.lisp
conditions.lisp
agent-runtime.lisp
tool-registry.lisp
memory-store.lisp
workflow-engine.lisp
http-client.lisp
database-adapter.lisp
```

The following naming styles MUST NOT be used for new source files:

```text
AgentRuntime.lisp
agent_runtime.lisp
agentRuntime.lisp
AGENT_RUNTIME.lisp
```

### 5.2 File Responsibilities

Each source file SHOULD represent one coherent implementation responsibility.

A source file MAY contain:

- Class definitions.
- Generic function definitions.
- Method implementations.
- Related utility functions.
- Related macros.

A file SHOULD NOT contain unrelated implementations.

### 5.3 Package Definition Files

Each independently maintained Package SHOULD have a corresponding `package.lisp` file.

A module containing multiple tightly related files in the same Package MAY share one Package definition file.

The default convention for Lisp Harness is one Package per Package definition file.

---

## 6. ASDF System Standards

### 6.1 Build System

ASDF MUST be the standard build and system definition mechanism.

Projects MUST NOT rely exclusively on manually ordered `load` operations.

### 6.2 System Naming

ASDF System names MUST use lowercase kebab-case.

Examples:

```text
ailisp-harness
ailisp-harness-core
ailisp-harness-runtime
ailisp-harness-agent
ailisp-harness-memory
ailisp-harness-workflow
ailisp-harness-tools
```

### 6.3 Primary and Secondary Systems

The primary System SHOULD use the repository name.

Secondary Systems MAY use slash-separated names:

```text
ailisp-harness
ailisp-harness/tests
ailisp-harness/examples
```

Independent distributable components SHOULD use separate hyphenated System names:

```text
ailisp-harness-core
ailisp-harness-memory
ailisp-harness-runtime
```

### 6.4 ASDF File Naming

The primary `.asd` file MUST match the primary System name.

Example:

```text
ailisp-harness.asd
```

A project MAY define multiple Systems in one `.asd` file.

### 6.5 System Definition

Example:

```lisp
(asdf:defsystem "ailisp-harness"
  :description "Common Lisp Native Agent Harness"
  :version "0.1.0"
  :license "MIT"

  :depends-on
  ("alexandria"
   "bordeaux-threads"
   "yason")

  :pathname "src/"

  :serial t

  :components
  ((:file "package")
   (:file "conditions")
   (:file "config")

   (:module "core"
    :components
    ((:file "package")
     (:file "runtime")
     (:file "lifecycle")))))
```

### 6.6 Dependency Management

System dependencies MUST be explicitly declared.

Projects MUST NOT rely on undeclared dependencies that happen to be loaded in the current Lisp image.

Circular dependencies between Systems MUST be avoided.

`:serial t` MAY be used for straightforward ordered components.

For more complex projects, explicit dependency declarations SHOULD be preferred.

### 6.7 Package-Inferred-System

ASDF Package-Inferred-System MAY be used for modules with clear Package boundaries and file-level dependencies.

It MUST NOT be adopted merely to eliminate explicit architecture decisions.

The project MUST document which System organization strategy is used.

### 6.8 System Operations

Projects SHOULD provide standard operations:

```lisp
(asdf:load-system "ailisp-harness")

(asdf:compile-system "ailisp-harness")

(asdf:test-system "ailisp-harness")
```

---

## 7. Package Architecture and Naming

### 7.1 Package Naming

All Lisp Harness Packages MUST:

- Use lowercase names.
- Use the project namespace prefix.
- Use kebab-case.
- Have clearly defined responsibilities.
- Avoid generic global names.

Recommended:

```text
ailisp-harness
ailisp-harness-core
ailisp-harness-runtime
ailisp-harness-agent
ailisp-harness-memory
ailisp-harness-workflow
ailisp-harness-tool
```

### 7.2 Package Hierarchy

Package names MAY use dot-separated logical namespaces.

However, Lisp Harness SHOULD prefer hyphenated Package names for consistency and interoperability with community style conventions.

Dots MUST NOT be interpreted as actual nested Package boundaries.

### 7.3 Package Definitions

All production Packages MUST be explicitly declared using `defpackage`.

Example:

```lisp
(defpackage #:ailh-agent-protocol
  (:use #:cl)

  (:import-from #:ailh-platform
                #:monotonic-time)

  (:export
   #:agent-definition
   #:make-agent-definition
   #:agent-definition-id
   #:run-id
   #:run-state))
```

### 7.4 Package Usage

`:use` SHOULD primarily be reserved for the Common Lisp standard Package.

Third-party and internal dependencies SHOULD use:

- `:import-from`
- `:shadowing-import-from`
- `:local-nicknames`

Unnecessary Package imports MUST be avoided.

### 7.5 Public API

Public symbols MUST be explicitly exported.

Internal implementation symbols MUST NOT be exported unless required by a documented extension interface.

### 7.6 Internal Symbols

The `%` prefix SHOULD be used to identify internal implementation functions when appropriate.

Example:

```lisp
(defun %validate-agent-config (config)
  ...)
```

The `%` prefix is a naming convention, not a security or access-control mechanism.

### 7.7 Package Nicknames

Global short Package nicknames SHOULD NOT be introduced without a strong reason.

`:local-nicknames` SHOULD be preferred for local shorthand.

### 7.8 Internal Symbol Access

External modules MUST NOT use `::` to access another Package's internal symbols in production code.

Exceptions require documented justification and code review approval.

### 7.9 Package Independence

A Package MUST NOT depend on another Package's private implementation details.

Public interfaces MUST be used for cross-Package communication.

---

## 8. Symbol Naming Conventions

### 8.1 General Rules

All Lisp symbols MUST use lowercase kebab-case in source code.

Examples:

```lisp
make-agent-definition
register-agent-definition
run-manager-create-run
register-tool
execute-workflow
memory-store
run-state
```

### 8.2 Functions

Recommended prefixes:

| Prefix | Purpose |
|---|---|
| `make-` | Construct an object |
| `build-` | Assemble a complex object |
| `create-` | Perform a higher-level creation operation |
| `initialize-` | Initialize |
| `start-` | Start |
| `stop-` | Stop |
| `register-` | Register |
| `unregister-` | Unregister |
| `find-` | Find |
| `get-` | Retrieve |
| `set-` | Set |
| `remove-` | Remove |
| `validate-` | Validate |
| `execute-` | Execute |
| `serialize-` | Serialize |

Function names MUST reflect their actual semantics.

### 8.3 Predicates

Predicate functions MUST use the `-p` suffix.

Examples:

```lisp
(agent-running-p agent)

(valid-config-p config)

(tool-registered-p registry name)
```

### 8.4 Variables

Lexical variables SHOULD use descriptive lowercase names.

Examples:

```lisp
agent
runtime
request
response
memory-store
```

### 8.5 Special Variables

Dynamic variables MUST use surrounding asterisks.

Examples:

```lisp
*current-session*
*current-agent*
*request-context*
```

### 8.6 Constants

Constants SHOULD use surrounding plus signs.

Examples:

```lisp
+default-port+
+max-retry-count+
+default-timeout+
```

### 8.7 Classes

Class names SHOULD use singular nouns.

Examples:

```lisp
agent
tool
workflow
runtime
memory-store
```

### 8.8 Conditions

Condition names SHOULD communicate the error domain.

Examples:

```lisp
agent-error
agent-not-found
tool-execution-error
workflow-timeout
configuration-error
```

### 8.9 Generic Functions

Generic function names SHOULD describe behavior rather than implementation details.

Examples:

```lisp
execute
initialize
shutdown
validate
serialize
```

### 8.10 Macros

Macro names SHOULD follow these conventions:

| Prefix | Usage |
|---|---|
| `define-` | Define declarations or DSL constructs |
| `with-` | Establish a scoped execution context |
| `do-` | Execute iterative operations |
| `when-` | Conditional execution |

Examples:

```lisp
define-agent
define-tool
define-workflow
with-agent-context
with-transaction
```

---

## 9. Code Formatting and Style

### 9.1 Indentation

The standard indentation width MUST be two spaces.

Tabs MUST NOT be used for Lisp source indentation.

### 9.2 Parentheses

Developers SHOULD use editor-aware structural indentation.

Manual alignment MUST NOT reduce readability.

### 9.3 Function Documentation

Public functions MUST have meaningful documentation strings.

Example:

```lisp
(defun start-agent (agent)
  "Start AGENT and transition it to the running state."
  ...)
```

### 9.4 Source Organization

Source files SHOULD organize declarations in the following order:

1. Package declaration.
2. Constants and special variables.
3. Conditions.
4. Classes and structures.
5. Generic functions.
6. Methods.
7. Public functions.
8. Macros.
9. Internal functions.

The order MAY be adjusted where dependency relationships require it.

### 9.5 Global State

Global mutable state SHOULD be avoided.

State SHOULD be encapsulated in explicit objects and passed through well-defined interfaces.

Dynamic variables MAY be used for scoped execution contexts.

### 9.6 Code Complexity

Functions SHOULD have a single clearly identifiable responsibility.

Deep nesting and unnecessarily complicated control flow SHOULD be avoided.

### 9.7 Comments

Comments SHOULD explain design decisions, non-obvious behavior, and constraints.

Comments MUST NOT merely repeat what the code already expresses.

---

## 10. CLOS and Object-Oriented Design

### 10.1 General Policy

CLOS is the preferred object-oriented mechanism for domain objects and extensible runtime behavior.

### 10.2 DEFCLASS

Classes SHOULD be used where inheritance, polymorphism, encapsulation, or extensibility is required.

Example:

```lisp
(defclass agent-definition ()
  ((id
    :initarg :id
    :reader agent-definition-id)

   (version
    :initarg :version
    :accessor agent-definition-version)))
```

### 10.3 DEFSTRUCT

Structures MAY be used for simple data records and lightweight data containers.

### 10.4 Generic Functions

Generic functions SHOULD be used when behavior needs to vary by object type.

### 10.5 Method Specialization

Method specialization SHOULD be preferred over unnecessary type-dispatch conditionals.

### 10.6 Object Construction

Object construction SHOULD use documented constructors.

Direct manipulation of implementation-specific object internals MUST NOT be used.

### 10.7 Encapsulation

Slots SHOULD expose only the accessors required by the public API.

Internal state SHOULD NOT be unnecessarily exported.

---

## 11. Macro and DSL Development

### 11.1 General Principles

Macros MUST provide clear semantic value.

Macros SHOULD NOT be used where ordinary functions provide an equally clear solution.

### 11.2 Macro Hygiene

Macro implementations MUST avoid accidental variable capture.

Generated symbols SHOULD use `gensym` where necessary.

### 11.3 Macro Documentation

Public macros MUST document:

- Purpose.
- Syntax.
- Parameters.
- Evaluation behavior.
- Scope.
- Side effects.
- Return behavior.

### 11.4 DSL Design

Declarative DSLs SHOULD be designed around explicit syntax and predictable expansion.

Macro expansion SHOULD be testable.

### 11.5 Macro Expansion

Complex public macros SHOULD have tests covering representative expansions and runtime behavior.

---

## 12. Conditions and Restart Handling

### 12.1 Error Handling

The Common Lisp Condition System SHOULD be used for structured error handling.

### 12.2 Condition Definitions

Application errors MUST use meaningful condition types.

Example:

```lisp
(define-condition agent-error (error)
  ((agent-id
    :initarg :agent-id
    :reader agent-error-id)))
```

### 12.3 Error Handling

`handler-case` and `handler-bind` SHOULD be used according to their intended semantics.

### 12.4 Restarts

Restarts SHOULD be provided where recovery or alternative execution is meaningful.

### 12.5 Error Propagation

Errors MUST NOT be silently swallowed.

Every error-handling boundary SHOULD provide sufficient diagnostic context.

### 12.6 Condition Hierarchy

Projects SHOULD establish a consistent condition hierarchy.

Example:

```text
application-error
├── configuration-error
├── runtime-error
├── agent-error
│   ├── agent-not-found
│   └── agent-execution-error
├── tool-error
└── workflow-error
```

---

## 13. Dependency Management

### 13.1 Dependency Tools

ASDF MUST define build dependencies.

Quicklisp MAY be used for library installation and distribution.

ocicl MAY be used for dependency management and reproducible environments.

### 13.2 Dependency Selection

Dependencies SHOULD be evaluated according to:

- Maintenance activity.
- License compatibility.
- Implementation compatibility.
- Security history.
- Documentation quality.
- API stability.
- Runtime performance.
- Transitive dependencies.

### 13.3 Dependency Isolation

External libraries SHOULD be accessed through appropriate module interfaces.

Third-party implementation details MUST NOT leak unnecessarily into public APIs.

### 13.4 Version Management

Production builds MUST record dependency versions and source revisions.

Uncontrolled floating dependencies MUST NOT be used for release builds.

### 13.5 Vendoring

Vendoring MAY be used where reproducibility, security, or deployment requirements justify it.

Vendored dependencies MUST retain their license information.

---

## 14. Testing Standards

### 14.1 Test Framework

FiveAM is the preferred default testing framework.

Prove and Parachute MAY be used where appropriate.

### 14.2 Test Directory

The standard test directory is:

```text
t/
```

### 14.3 Test Organization

Tests SHOULD be organized according to logical modules.

Example:

```text
t/
├── package.lisp
├── core-tests.lisp
├── agent-tests.lisp
├── tool-tests.lisp
├── memory-tests.lisp
└── final.lisp
```

### 14.4 ASDF Test System

Every production module MUST provide an ASDF test operation.

Example:

```lisp
(asdf:defsystem "ailisp-harness/tests"
  :depends-on
  ("ailisp-harness"
   "fiveam")

  :pathname "t/"

  :serial t

  :components
  ((:file "package")
   (:file "core-tests")
   (:file "agent-tests")
   (:file "final"))

  :perform
  (asdf:test-op (operation component)
    (declare (ignore operation component))
    (uiop:symbol-call
     :ailisp-harness.tests
     :run-tests)))
```

### 14.5 Test Categories

The project SHOULD support:

| Category | Purpose |
|---|---|
| Unit Tests | Individual functions and classes |
| Component Tests | Module-level behavior |
| Integration Tests | External system integration |
| Regression Tests | Previously discovered defects |
| Property Tests | Invariants and properties |
| Stress Tests | Performance and concurrency |
| Compatibility Tests | Implementation portability |

### 14.6 Coverage Requirements

New public functionality MUST include appropriate tests.

Critical runtime, security, authorization, and persistence functionality MUST have explicit failure-path tests.

Test coverage percentages MAY be used as quality indicators but MUST NOT replace meaningful test design.

### 14.7 Test Isolation

Tests SHOULD be deterministic and independent.

External services SHOULD be mocked or isolated where practical.

Tests MUST NOT depend on execution order unless explicitly designed to test ordering.

---

## 15. Documentation Standards

### 15.1 Required Documentation

Every repository MUST provide:

- `README.md`
- `LICENSE`
- `CHANGELOG.md`

The README MUST explain installation, dependencies, basic usage, and development instructions.

### 15.2 Architecture Documentation

Medium and large modules SHOULD provide:

```text
docs/
├── architecture.md
├── development.md
├── api.md
└── deployment.md
```

### 15.3 API Documentation

Public functions, classes, macros, and important generic functions MUST have documentation strings.

### 15.4 Examples

Examples SHOULD be executable and SHOULD demonstrate supported public APIs.

Examples MUST NOT depend on undocumented internal implementation details.

### 15.5 RFC Documentation

Architectural changes affecting public interfaces, module boundaries, persistence, security, or runtime behavior MUST be documented through the project's RFC process.

---

## 16. Development Environment

### 16.1 Recommended Tools

| Tool | Purpose |
|---|---|
| SBCL | Common Lisp implementation |
| ASDF | Build and system management |
| Quicklisp | Library distribution |
| ocicl | Dependency management option |
| Emacs | Primary development editor |
| SLY / SLIME | Interactive development |
| FiveAM | Testing |
| Git | Version control |
| GitHub Actions | CI/CD |

### 16.2 REPL Workflow

Developers SHOULD use the following workflow:

1. Start the Lisp implementation.
2. Load the relevant System.
3. Modify source code.
4. Compile changed definitions.
5. Inspect runtime behavior.
6. Run relevant tests.
7. Run the complete test suite.
8. Commit changes.

### 16.3 Editor Independence

The project MUST remain buildable and testable from the command line.

No production build MUST require an interactive editor session.

---

## 17. CI/CD and Build Standards

### 17.1 Continuous Integration

All official repositories MUST implement automated CI.

### 17.2 CI Pipeline

The minimum pipeline SHOULD include:

1. Checkout.
2. Install supported Lisp implementation.
3. Resolve dependencies.
4. Compile production Systems.
5. Check compiler warnings.
6. Run unit tests.
7. Run integration tests where applicable.
8. Produce build artifacts.
9. Publish reports.

### 17.3 Build Reproducibility

Release builds MUST record:

- Git commit.
- Lisp implementation.
- Lisp implementation version.
- ASDF version.
- Dependency versions.
- Build configuration.
- Target platform.

### 17.4 Deployment

Production deployment MAY use:

- SBCL executable images.
- Saved Lisp images.
- Containers.
- ECL embedding.
- Commercial implementation deployment mechanisms.

Deployment artifacts MUST document their runtime requirements.

### 17.5 Generated Artifacts

Compiled FASL files and temporary build artifacts MUST NOT be committed to source repositories unless a documented distribution requirement exists.

---

## 18. Versioning and Release Management

### 18.1 Semantic Versioning

Public Lisp Harness modules SHOULD follow Semantic Versioning:

```text
MAJOR.MINOR.PATCH
```

### 18.2 Version Changes

- MAJOR: Breaking public API changes.
- MINOR: Backward-compatible functionality.
- PATCH: Backward-compatible fixes.

### 18.3 Public API Stability

Exported symbols constitute the public API unless explicitly documented otherwise.

Breaking changes MUST be documented.

### 18.4 Release Notes

Each release MUST provide a changelog entry.

Security fixes and compatibility changes SHOULD be clearly identified.

---

## 19. Security and Reliability

### 19.1 Input Validation

External input MUST be validated at system boundaries.

### 19.2 Resource Management

File handles, database connections, locks, and other resources MUST have clearly defined lifecycles.

### 19.3 Concurrency

Concurrent code MUST document synchronization assumptions.

Shared mutable state MUST be protected appropriately.

### 19.4 Dynamic Variables

Dynamic variables MUST NOT be used as a substitute for explicit authorization or security boundaries.

### 19.5 Error Disclosure

Sensitive information MUST NOT be exposed through error messages or logs.

### 19.6 Dependency Security

Dependencies SHOULD be periodically reviewed for known vulnerabilities and maintenance risks.

---

## 20. Code Review Standards

### 20.1 General Requirements

All changes MUST undergo code review before merging into protected branches.

### 20.2 Review Checklist

Reviewers MUST verify the following:

**Architecture**

- [ ] Responsibilities are clearly defined.
- [ ] Module boundaries are respected.
- [ ] Dependencies are explicit.
- [ ] Circular dependencies are avoided.
- [ ] Public interfaces are documented.

**Naming**

- [ ] File names use kebab-case.
- [ ] System names follow the project convention.
- [ ] Package names follow the project namespace.
- [ ] Public symbols are appropriately named.
- [ ] Dynamic variables and constants follow naming conventions.

**Package**

- [ ] Package definitions use `defpackage`.
- [ ] Public exports are intentional.
- [ ] Internal symbols are not unnecessarily exposed.
- [ ] Cross-Package dependencies are explicit.
- [ ] No unjustified `::` access exists.

**Code Quality**

- [ ] Formatting is consistent.
- [ ] Functions have clear responsibilities.
- [ ] CLOS is used appropriately.
- [ ] Macros avoid accidental variable capture.
- [ ] Conditions are handled correctly.
- [ ] No unexplained compiler warnings exist.

**Testing**

- [ ] New functionality has tests.
- [ ] Failure paths are covered.
- [ ] Existing tests pass.
- [ ] Integration behavior is verified where required.

**Documentation**

- [ ] Public APIs have documentation strings.
- [ ] Architectural changes are documented.
- [ ] Examples are updated where necessary.
- [ ] Changelog is updated where appropriate.

### 20.3 Merge Requirements

A change MUST NOT be merged when:

- Required tests fail.
- Unresolved compiler errors exist.
- New unexplained compiler warnings exist.
- Security requirements are violated.
- Public API changes are undocumented.
- Required architecture approval is missing.

---

## 21. Exceptions and Governance

### 21.1 Exceptions

Exceptions MAY be granted when technical constraints justify deviations.

Every exception MUST include:

- Affected rule.
- Technical justification.
- Scope.
- Risks.
- Alternative considered.
- Approval record.

### 21.2 Approval

Changes affecting foundational engineering conventions MUST be reviewed by project maintainers.

### 21.3 Amendments

This RFC MAY be amended through a subsequent RFC.

Amendments MUST identify compatibility implications for existing modules.

### 21.4 Precedence

This RFC establishes common engineering requirements.

A more specific RFC MAY introduce stricter requirements for a particular subsystem but MUST NOT silently contradict this document.

---

## 22. Reference Standards and Resources

The following resources serve as references for this RFC.

### Language and Semantics

- ANSI Common Lisp.
- Common Lisp HyperSpec: https://www.lispworks.com/documentation/HyperSpec/Front/

### Engineering Style

- Google Common Lisp Style Guide: https://google.github.io/styleguide/lispguide.html
- Lisp-lang Style Guide: https://lisp-lang.org/style-guide/

### Build and Dependencies

- ASDF Manual: https://asdf.common-lisp.dev/asdf.html
- Quicklisp: https://www.quicklisp.org/
- ocicl: https://github.com/ocicl/ocicl

### Development Tools

- SBCL: https://www.sbcl.org/
- SLY: https://github.com/joaotavora/sly
- SLIME: https://slime.common-lisp.dev/

### Testing

- FiveAM: https://github.com/lispci/fiveam
- Prove: https://github.com/fukamachi/prove
- Parachute: https://github.com/Shinmera/parachute

### Community Resources

- Awesome Common Lisp: https://github.com/CodyReichert/awesome-cl
- Quickdocs: https://quickdocs.org/

---

## 23. Final Engineering Standard

The following table summarizes the mandatory baseline and recommended defaults.

| Area | Standard |
|---|---|
| Language | ANSI Common Lisp |
| Primary implementation | SBCL |
| Build system | ASDF |
| Dependency distribution | Quicklisp / ocicl |
| Source extension | `.lisp` |
| File naming | lowercase kebab-case |
| System naming | lowercase kebab-case |
| Package naming | project-prefixed lowercase names |
| Package declaration | `defpackage` |
| Public API | Explicit exports |
| Internal access | No unjustified `::` |
| Variables | lowercase kebab-case |
| Special variables | `*name*` |
| Constants | `+name+` |
| Predicates | `-p` |
| Classes | Singular nouns |
| Macros | `define-` / `with-` |
| Object model | CLOS |
| Error handling | Conditions and Restarts |
| Source organization | Responsibility-oriented |
| Test directory | `t/` |
| Test framework | FiveAM |
| Documentation | Markdown + docstrings |
| Editor | Emacs + SLY/SLIME |
| CI/CD | Automated |
| Versioning | Semantic Versioning |
| Code review | Required |

### Compliance Statement

All official Lisp Harness components MUST follow RFC-0000.

New modules MUST establish their:

1. Repository structure.
2. ASDF System definitions.
3. Package boundaries.
4. Public API.
5. Dependency declarations.
6. Testing strategy.
7. Documentation.
8. CI configuration.

before being considered production-ready.

**RFC-0000 establishes the foundational engineering contract for the Lisp Harness ecosystem.**

All subsequent RFCs SHOULD reference this standard rather than independently redefining common engineering conventions.

---

**End of RFC-0000**

**Document:** `COMMON-LISP-ENGINEERING-STANDARD.md`  
**Project:** Lisp Harness  
**RFC:** 0000  
**Status:** Accepted — Project Foundation  
**Version:** 1.0.0
