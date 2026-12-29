(defpackage #:ailh-dsl
  (:use #:cl)
  (:import-from #:ailh-platform
                #:make-lock
                #:with-lock
                #:platform-universal-time)
  (:import-from #:ailh-kernel
                #:harness-error
                #:compare-versions)
  (:import-from #:ailh-definition-registry
                #:+definition-default-version+
                #:valid-definition-id-p
                #:valid-definition-version-p
                #:definition-transition-allowed-p
                #:definition-descriptor
                #:definition-descriptor-p
                #:definition-descriptor-id
                #:definition-descriptor-kind
                #:definition-descriptor-version
                #:definition-descriptor-schema
                #:definition-descriptor-source
                #:definition-descriptor-owner
                #:definition-descriptor-status
                #:definition-descriptor-lifecycle
                #:definition-descriptor-metadata
                #:definition-descriptor-content
                #:definition-descriptor-content-hash
                #:definition-descriptor-data
                #:definition-descriptor-from-data
                #:definition-descriptor-with-status
                #:definition-descriptor-of
                #:make-definition-descriptor
                #:definition-registry
                #:make-definition-registry
                #:definition-registry-register
                #:definition-registry-find
                #:definition-registry-list
                #:definition-registry-ids
                #:definition-registry-versions
                #:definition-registry-unregister
                #:definition-registry-set-status
                #:definition-registry-count
                #:definition-registry-dump
                #:duplicate-definition
                #:unknown-definition
                #:invalid-definition-transition)
  (:import-from #:ailh-persistence
                #:persistence-digest
                #:make-definition-snapshot
                #:definition-snapshot
                #:snapshot-id
                #:snapshot-definition-id
                #:snapshot-definition-version
                #:snapshot-content-hash
                #:snapshot-normalized-content
                #:snapshot-dependencies
                #:snapshot-data
                #:definition-snapshot-store
                #:create-definition-snapshot
                #:load-definition-snapshot
                #:find-definition-snapshot
                #:verify-definition-snapshot)
  (:import-from #:ailh-agent-runtime
                #:make-agent-definition)
  (:import-from #:ailh-ir
                #:make-tool-definition)
  (:import-from #:ailh-workflow
                #:make-workflow-definition)
  (:import-from #:ailh-security
                #:make-security-policy
                #:security-request
                #:security-request-action
                #:security-request-resource
                #:security-request-tool-id
                #:security-request-permission
                #:security-request-context
                #:security-request-metadata)
  (:import-from #:ailh-execution-core
                #:make-execution-profile)
  (:import-from #:ailh-memory
                #:make-memory-scope)
  (:documentation "RFC-0014 Lisp-native DSL: declarative definition macros, macro expansion and validation, immutable definitions and snapshots, unified versioned registry helpers, dependency resolution, activation/rollback/audit, and REPL introspection.

The module is an L3 authoring layer: capability modules never import it, macros
expand to public CLOS/registry APIs, and policy/execution definitions never
grant authorization or bypass RFC-0023/RFC-0012 boundaries.")
  (:export
   ;; Conditions
   #:dsl-error
   #:dsl-error-reason
   #:dsl-error-form
   #:dsl-syntax-error
   #:dsl-expansion-error
   #:dsl-validation-error
   #:dsl-compilation-error
   #:dsl-registration-error
   #:definition-not-found
   #:definition-not-found-kind
   #:definition-not-found-id
   #:definition-not-found-version
   #:definition-version-conflict
   #:definition-version-conflict-kind
   #:definition-version-conflict-id
   #:definition-version-conflict-version
   #:definition-dependency-missing
   #:definition-dependency-missing-kind
   #:definition-dependency-missing-id
   #:definition-dependency-missing-reason
   #:definition-dependency-cycle
   #:definition-dependency-cycle-cycle
   #:definition-incompatible
   #:definition-incompatible-kind
   #:definition-incompatible-id
   #:definition-incompatible-reason
   #:definition-activation-error
   #:definition-rollback-error
   ;; Restarts
   #:retry-expansion
   #:retry-compilation
   #:abort-definition
   #:restore-previous-version
   #:defer-activation
   ;; Definition model
   #:+definition-kinds+
   #:+dsl-macro-names+
   #:definition-kind-p
   #:definition
   #:definition-p
   #:agent-definition
   #:tool-definition
   #:workflow-definition
   #:policy-definition
   #:plugin-definition
   #:memory-definition
   #:execution-profile-definition
   #:model-definition
   #:team-definition
   #:runtime-definition
   #:definition-id
   #:definition-name
   #:definition-kind
   #:definition-version
   #:definition-status
   #:definition-schema
   #:definition-owner
   #:definition-source
   #:definition-form
   #:definition-metadata
   #:definition-content
   #:definition-dependencies
   #:definition-lifecycle
   #:definition-content-hash
   #:definition-created-at
   #:definition-updated-at
   #:definition-validation
   #:make-definition
   #:definition-from-descriptor
   #:definition-to-descriptor
   #:agent-definition-model
   #:agent-definition-tools
   #:agent-definition-memory
   #:agent-definition-policy
   #:agent-definition-workflow
   #:agent-definition-limits
   #:agent-definition-extends
   #:tool-definition-input-schema
   #:tool-definition-output-schema
   #:tool-definition-capabilities
   #:tool-definition-execution-profile
   #:tool-definition-timeout
   #:tool-definition-idempotency
   #:workflow-definition-steps
   #:workflow-definition-dependencies
   #:workflow-definition-limits
   #:workflow-definition-failure-policy
   #:policy-definition-rules
   #:policy-definition-default-decision
   #:memory-definition-kind
   #:memory-definition-config
   #:execution-profile-definition-isolation-level
   #:execution-profile-definition-spec
   #:model-definition-provider
   #:model-definition-model
   #:team-definition-agents
   #:team-definition-coordinator
   #:team-definition-workflow
   #:team-definition-coordination-strategy
   #:runtime-definition-configuration
   #:runtime-definition-bundles
   #:runtime-definition-plugins
   ;; Validation and dependency resolution
   #:validate-definition
   #:compile-definition
   #:validate-definition-form
   #:definition-dependency-graph
   #:resolve-definition-dependencies
   #:validate-definition-dependencies
   #:definition-reference
   ;; Registry and activation
   #:dsl-registry
   #:dsl-registry-p
   #:make-dsl-registry
   #:dsl-registry-snapshot-store
   #:register-definition
   #:unregister-definition
   #:find-definition
   #:find-definition-version
   #:list-definitions
   #:definition-versions
   #:activate-definition
   #:deactivate-definition
   #:rollback-definition
   #:definition-audit-log
   #:definition-audit-entry
   ;; Snapshots
   #:snapshot-definition
   #:definition-snapshot-for
   #:store-definition-snapshot
   #:verify-definition-snapshot-for
   #:definition-snapshot-summary
   ;; Domain adaptation and policy integration
   #:definition-domain-object
   #:policy-definition-security-policy
   #:policy-definition-evaluate
   #:execution-profile-definition-to-domain
   ;; Expansion and REPL introspection
   #:definition-expansion
   #:definition-expansion-p
   #:definition-expansion-form
   #:definition-expansion-expanded
   #:definition-expansion-kind
   #:definition-expansion-valid-p
   #:definition-expansion-definition
   #:definition-expansion-condition
   #:macroexpand-definition
   #:show-definition-expansion
   #:explain-definition-error
   #:inspect-definition
   #:describe-definition
   #:show-definition-source
   ;; Declarative macros
   #:define-definition
   #:define-agent
   #:define-tool
   #:define-workflow
   #:define-policy
   #:define-plugin
   #:define-memory-scope
   #:define-memory-policy
   #:define-memory-processor
   #:define-memory-retrieval
   #:define-memory-consolidation
   #:define-execution-profile
   #:define-model
   #:define-team
   #:define-runtime-profile))
