# Core Plugin Template (AP3-02)

This document is the reusable template for built-in AILisp Harness core
plugins. It codifies the structure introduced by the AP3-02 pilot plugins and
the boundaries enforced by the kernel, bootstrap host, service contract guard,
and tests.

Related documents:

- [All-Plugin Architecture Roadmap](all-plugin-architecture-roadmap.md)
- [All-Plugin Service Contract Inventory](service-contract-inventory.md) and
  [`service-contracts.sexp`](service-contracts.sexp)
- [Configuration](configuration.md) and [Architecture](architecture.md)
- [Architecture decisions](architecture-decisions.md), ADR-0164

## 1. Pilot implementations

| Capability | System / package | Plugin class / factory | Core descriptor | Bundle(s) | Services | Context keys | Config spec keys |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Observability | `ailh-observability` | `observability-plugin` / `make-observability-core-plugin` | `:core/observability` | `:core-observability` | `:observability-hooks` | `:ailh-observability/service` | `:service-name`, `:provenance-enabled`, `:cost-enabled`, `:otlp-endpoint` |
| Skills | `ailh-skills` | internal `skills-plugin` / internal `make-skills-core-plugin` (preserves the 56-export budget) | `:core/skills` | `:core-skills` | `:skill-registry` | `:ailh-orchestration/skill-registry` | `:skill-directories`, `:layer-name`, `:priority` |
| Model gateway | `ailh-llm` | `model-gateway-core-plugin` / `make-model-gateway-core-plugin` | `:core/model-gateway` | `:core-base`, `:core-model`, `:core-providers` | `:model-gateway`, `:provider-registry` | `:ailh-llm/model-gateway`, `:ailh-llm/provider-registry` (plus legacy runtime `:model-gateway` bridge) | `:name`, `:max-prompt-tokens`, `:max-total-tokens`, `:default-timeout`, `:request-validation`, `:budget-middleware`, `:telemetry-middleware` |
| Provider | `ailh-llm-providers` | `deepseek-provider-plugin` / `make-deepseek-provider-plugin`; `openai-compatible-provider-plugin` / `make-openai-compatible-provider-plugin` | `:provider/deepseek`, `:provider/openai-compatible` | `:core-providers` | registers in `:provider-registry` (required injection) | — | `:provider-id`, `:base-url`, `:endpoint`, `:model`, `:timeout`, `:idle-timeout`, `:credential-env`, `:default-max-tokens`, `:replace-provider`, plus API-specific keys |

`:core-base` deliberately keeps its original ten rows. Pilot plugins are opt-in
through `:core-observability`, `:core-skills`, or `:core-providers`, or explicit
profile `:plugins` rows, and can be disabled (`:disabled t`) or replaced
(`:replace t`) using normal profile/patch rules.

## 2. Implementation checklist

1. **Domain package and system ownership.** Put the plugin class and factory in
   the domain system that owns the service contract. Import the kernel's public
   lifecycle symbols (`plugin`, `plugin-id`, `plugin-config-spec`,
   `plugin-initialize`, `plugin-start`, `plugin-stop`, `plugin-dispose`,
   `plugin-health`, `plugin-provide-service`, `plugin-register-effect`,
   `make-config-spec`, context accessors, and diagnostics). Missing imports
   silently create package-local generics that the kernel never calls.
2. **Shared config specs.** Implement `plugin-config-spec` with
   `make-config-spec` for every user-configurable key, using explicit defaults
   and strict types. Factories accept matching `&key` parameters and pass
   supplied values as plugin `:config`; validation happens through the kernel
   config protocol. Never accept raw secrets: provider/credential plugins use
   environment variable names or credential-provider references only.
3. **Descriptor and bundle.** Add a compiled-in manifest in
   `src/boot/core-catalog.lisp` with `:system`, `:factory`,
   `:service-contracts`, `:depends-on`, and required/optional service
   injections where applicable. Register the plugin in an appropriate core
   bundle. Keep existing default bundle rows unchanged unless a versioned
   migration is intended.
4. **Service publication and effects.** In `plugin-start`, publish services via
   `plugin-provide-service` with explicit contract versions. Use
   `plugin-register-effect` for context bindings, provider registrations, and
   other resources so scope disposal and rollback are deterministic; restore
   prior values where compatibility keys may already exist. Close gateways or
   other owned resources in `plugin-stop`/`plugin-dispose`.
5. **Health and diagnostics.** Implement `plugin-health` to verify the live
   resources and context/service bindings (`:healthy` otherwise `:degraded`).
   Emit structured start/stop diagnostics with plugin/service/provider
   identity, never credentials or raw provider payloads.
6. **Service contracts and boundaries.** Update
   [`docs/service-contracts.sexp`](service-contracts.sexp) and
   [Service Contract Inventory](service-contract-inventory.md) when activating
   or changing a contract. Consumers must depend on interface systems only and
   must not import concrete implementation systems; run
   `./scripts/check-all-plugin-boundaries.sh`.
7. **Tests.** Add focused tests in `t/plugins/` (and register them in
   `ailh-tests.asd`/`t/suite.lisp`) covering config validation, service
   publication, context bindings, health/diagnostics, shutdown cleanup, profile
   disable/replace, and rollback. Existing bootstrap, M24, provider, and
   architecture suites must stay green.

## 3. Minimal skeleton

```lisp
(in-package #:ailh-example)

(defclass example-plugin (plugin)
  ((service :initform nil :accessor example-plugin-service))
  (:documentation "Built-in example core plugin."))

(defmethod plugin-config-spec ((plugin example-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :enabled :type '(member t nil) :default t)))

(defun make-example-core-plugin (&key (id :core/example)
                                     (version +ailisp-harness-version+)
                                     (enabled nil enabled-supplied-p))
  (make-instance 'example-plugin
                 :id id
                 :name "Example core plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts '((:id :example-service :version "1.0"))
                 :config (when enabled-supplied-p (list :enabled enabled))))

(defmethod plugin-initialize ((plugin example-plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-start ((plugin example-plugin) context)
  (let ((service (make-example-service :enabled (plugin-config-value plugin :enabled))))
    (setf (example-plugin-service plugin) service)
    (plugin-provide-service :example-service :value service :contract-version "1.0")
    (plugin-register-effect
     (lambda () (context-remove context :ailh-example/service))
     :description "remove example service context binding")
    (context-set context :ailh-example/service service)
    (diagnostics-emit context :info
                      (format nil "Example plugin ~S started." (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :example-service)))
  plugin)

(defmethod plugin-stop ((plugin example-plugin) context)
  (declare (ignore context))
  (setf (example-plugin-service plugin) nil)
  plugin)

(defmethod plugin-dispose ((plugin example-plugin) context)
  (declare (ignore context))
  (setf (example-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin example-plugin) context)
  (if (and (example-plugin-service plugin)
           (context-has-p context :ailh-example/service))
      :healthy
      :degraded))
```

The descriptor/factory pairing then goes into the core catalog and an opt-in
bundle; profile rows pass `:config` initargs and can disable or replace the
row without editing consumers.

## 4. Compatibility rules

- Preserve existing service IDs, contract versions, context keys, runtime
  capability IDs, and error/diagnostic fields; add compatibility bridges rather
  than reverse dependencies.
- `:core-base` remains the default bundle with its original ten rows; new pilot
  bundles are additive and opt-in.
- External replacement of a built-in row requires `:replace t`; protected
  contracts additionally require manifest permissions and explicit profile
  `:trusted-plugins` authorization (ADR-0161).
- Plugin stop/shutdown/rollback must remove or restore context bindings,
  services, provider registry entries, runtime capability bridges, and owned
  resources.
- Runtime agents resolve scoped `:tool`, `:prompt`, `:skill`, and `:provider`
  contributions through `make-runtime :scope` / `runtime-create-agent :scope`;
  plugin contributions should target the kernel root scope for global
  visibility or an agent scope for isolated overrides, and stop/restart
  updates are expected to propagate without manual context injection.
