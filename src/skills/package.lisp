(defpackage #:ailh-skills
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+ailisp-harness-version+
                #:plugin-id
                #:context
                #:context-resolve-service
                #:context-install-service
                #:plugin
                #:plugin-config-spec
                #:plugin-initialize
                #:plugin-activate
                #:plugin-stop
                #:plugin-unload
                #:plugin-health
                #:make-config-spec
                #:plugin-config-value
                #:plugin-register-resource
                #:plugin-provide-service
                #:current-resource-owner
                #:make-scope-resource
                #:own-resource-in-current-owner
                #:diagnostics-emit
                #:current-plugin-scope
                #:scope
                #:scope-find
                #:scope-effective-entries
                #:scope-copy-view-entries
                #:scope-register
                #:scope-disposed-p
                #:plugin-contribution-validation-error)
  (:import-from #:ailh-definition-registry
                #:+definition-default-version+
                #:definition-descriptor-of
                #:make-definition-descriptor)
  (:import-from #:ailh-tools
                #:make-tool-executor
                #:tool-registry-register
                #:define-discovery-policy)
  (:import-from #:ailh-platform
                #:platform-universal-time)
  (:import-from #:ailh-content
                #:artifact-id
                #:create-artifact)
  (:import-from #:ailh-persistence
                #:current-persistence-codec-registry
                #:register-persistence-snapshot-codec
                #:register-persistence-event-codec)
  (:import-from #:ailh-security
                #:make-security-request
                #:authorize-security-request
                #:security-decision-result-allowed-p
                #:security-decision-result-denied-p
                #:security-decision-result-approval-required-p
                #:security-decision-result-approval-approved-p)
  (:import-from #:ailh-event-catalog
                #:current-event-catalog
                #:register-event-type)
  (:import-from #:ailh-llm
                #:make-system-message)
  (:import-from #:ailh-agent-runtime
                #:make-instruction-event
                #:instruction-event
                #:instruction-event-source
                #:instruction-event-metadata
                #:session-event-sequence
                #:session-log
                #:session-log-events
                #:session-log-append)
  (:import-from #:ailh-session
                #:session-handle
                #:session-handle-log
                #:session-handle-append-event
                #:session-handle-flush)
  (:import-from #:ailh-ir
                #:make-tool-definition
                #:make-tool-parameter)
  (:documentation "Skill definitions, registries, selection, layered catalogs, lazy loading, and tool binding.")
  (:export
 #:context-skill-catalog #:context-skill-registry #:install-skill-catalog
 #:discover-skill-files #:duplicate-skill #:duplicate-skill-id
 #:inject-skill-catalog #:install-skill-loader #:install-skill-registry #:invalid-skill
 #:invalid-skill-descriptor #:invalid-skill-layer #:invalid-skill-selection #:load-skill-file
 #:load-skill-registry #:make-skill #:make-skill-catalog #:make-skill-layer
 #:make-skill-registry #:render-skill-catalog #:render-skill-prompt
 #:resolve-skill #:select-skill #:select-skills #:skill
 #:skill-catalog #:skill-catalog-find #:skill-catalog-ids #:skill-catalog-layers
 #:skill-catalog-for-scope
 #:skill-catalog-registry #:skill-catalog-reload #:skill-catalog-revision #:skill-catalog-skills
 #:skill-definition #:skill-description #:skill-error #:skill-id #:skill-instructions
 #:skill-keywords #:skill-layer #:skill-layer-directory #:skill-layer-name
 #:skill-layer-priority #:skill-load-error #:skill-loader-tool-definition #:skill-metadata
 #:skill-name #:skill-registry #:skill-registry-attach-scope #:skill-registry-find
 #:skill-registry-ids #:skill-registry-missing #:skill-registry-register #:skill-registry-remove
 #:skill-registry-scope #:skill-registry-skills #:unknown-skill #:unknown-skill-id
 ;; RFC-0022 skill model, lifecycle, and versioning
 #:+skill-statuses+ #:skill-version #:skill-status #:skill-status-reason
 #:skill-category #:skill-categories #:skill-tags #:skill-input-schema
 #:skill-output-schema #:skill-tool-references #:skill-workflow-references
 #:skill-dependencies #:skill-requirements #:skill-constraints
 #:skill-quality-criteria #:skill-failure-handling
 #:skill-security-requirements #:skill-package-id #:skill-package-version
 #:skill-content-hash #:skill-provenance
 #:valid-skill-status-p #:valid-skill-transition-p
 #:transition-skill-status #:register-skill #:unregister-skill #:find-skill
 #:list-skills #:activate-skill #:deactivate-skill #:revoke-skill
 #:skill-registry-versions-for #:skill-registry-all-skills
 ;; RFC-0022 digest and semantic version utilities
 #:sha256-hex #:hmac-sha256-hex #:constant-time-string-equal-p
 #:version-compare #:version-satisfies-p #:version-greater-p
 #:version-greater-or-equal-p #:version-equal-p #:valid-version-string-p
 ;; RFC-0022 skill discovery, selection, and context
 #:+skill-default-instruction-budget+ #:+skill-discovery-modes+
 #:skill-selection-request #:make-skill-selection-request
 #:coerce-skill-selection-request #:skill-selection-request-query
 #:skill-selection-request-required-tools
 #:skill-selection-request-required-workflows
 #:skill-selection-request-capabilities
 #:skill-selection-request-category #:skill-selection-request-tags
 #:skill-selection-request-max-results #:skill-selection-request-mode
 #:skill-selection-request-policy
 #:skill-selection-request-available-tools
 #:skill-selection-request-available-workflows
 #:skill-selection-request-available-capabilities
 #:skill-selection-request-runtime-version
 #:skill-selection-request-allow-non-active-p
 #:skill-selection-request-max-instructions-chars
 #:skill-selection-request-metadata
 #:skill-selection-result #:skill-selection-result-plist
 #:skill-selection-result-skill #:skill-selection-result-skill-id
 #:skill-selection-result-version #:skill-selection-result-score
 #:skill-selection-result-reasons #:skill-selection-result-compatible-p
 #:skill-selection-result-requirements-met-p
 #:skill-selection-result-provenance
 #:skill-selection-result-required-tools
 #:skill-selection-result-missing-tools
 #:skill-selection-result-required-workflows
 #:skill-selection-result-missing-workflows
 #:skill-selection-result-required-capabilities
 #:skill-selection-result-missing-capabilities
 #:skill-selection-result-metadata
 #:skill-discovery-request #:make-skill-discovery-request
 #:coerce-skill-discovery-request
 #:skill-discovery-request-include-inactive-p
 #:skill-discovery-request-include-incompatible-p
 #:skill-discovery-request-discovery-mode
 #:discover-skills #:evaluate-skill-fit #:validate-skill-compatibility
 #:resolve-skill-requirements #:skill-catalog-select #:skill-catalog-load
 #:skill-context #:skill-context-build #:render-skill-context
 #:skill-context-skill-id #:skill-context-version #:skill-context-name
 #:skill-context-instructions #:skill-context-tools #:skill-context-workflows
 #:skill-context-constraints #:skill-context-source #:skill-context-integrity
 #:skill-context-untrusted-p #:skill-context-bounded-p
 #:skill-context-truncated-p #:skill-context-provenance
 #:skill-context-metadata #:skill-context-source-marker
 #:skill-definition-invalid #:skill-definition-invalid-reason
 #:skill-not-found #:skill-not-found-id #:skill-version-conflict
 #:skill-version-conflict-id #:skill-dependency-unresolved
 #:skill-dependency-unresolved-id #:skill-dependency-unresolved-reason
 #:skill-not-active #:skill-not-active-id #:skill-not-active-status
 #:skill-not-active-reason #:skill-incompatible #:skill-incompatible-id
 #:skill-incompatible-reason #:skill-requirements-unmet
 #:skill-requirements-unmet-id #:skill-requirements-unmet-reason
 ;; RFC-0022 capability composition
 #:capability-error #:invalid-capability-bundle
 #:invalid-capability-bundle-reason #:capability-dependency-conflict
 #:capability-dependency-conflict-id #:capability-dependency-conflict-reason
 #:capability-composition-invalid #:capability-composition-invalid-reason
 #:capability-permission-expansion
 #:capability-permission-expansion-id
 #:capability-permission-expansion-reason
 #:capability-requirement #:make-capability-requirement
 #:capability-requirement-id #:capability-requirement-kind
 #:capability-requirement-version-constraint
 #:capability-requirement-required-p #:capability-requirement-permissions
 #:capability-requirement-capabilities #:capability-requirement-metadata
 #:capability-requirement-data #:capability-requirement-from-data
 #:capability-bundle #:make-capability-bundle #:bundle-id #:bundle-name
 #:bundle-version #:bundle-description #:bundle-skills #:bundle-tools
 #:bundle-workflows #:bundle-dependencies #:bundle-capability-requirements
 #:bundle-constraints #:bundle-metadata #:capability-bundle-data
 #:capability-bundle-from-data #:capability-graph #:make-capability-graph
 #:capability-graph-nodes #:capability-graph-edges
 #:capability-graph-add-node #:capability-graph-add-edge
 #:capability-graph-data #:capability-graph-circular-p
 #:capability-graph-node-id #:capability-graph-node-kind
 #:capability-graph-node-version #:capability-graph-node-metadata
 #:capability-graph-edge-from #:capability-graph-edge-to
 #:capability-graph-edge-kind
 #:capability-dependency-lock #:make-capability-dependency-lock
 #:capability-lock-version #:capability-lock-bundle-id
 #:capability-lock-bundle-version #:capability-lock-entries
 #:capability-lock-hash #:capability-lock-created-at
 #:capability-lock-metadata #:capability-dependency-lock-data
 #:capability-dependency-lock-from-data #:capability-composition
 #:make-capability-composition #:capability-composition-id
 #:capability-composition-bundles #:capability-composition-skills
 #:capability-composition-tools #:capability-composition-workflows
 #:capability-composition-requirements #:capability-composition-dependencies
 #:capability-composition-graph #:capability-composition-dependency-lock
 #:capability-composition-constraints #:capability-composition-metadata
 #:compose-capabilities #:validate-capability-composition
 #:resolve-capability-dependencies #:build-capability-bundle
 #:discover-capability-bundles
 ;; RFC-0022 packages, signatures, marketplace, and packager
 #:skill-package-error #:invalid-skill-package #:invalid-skill-package-reason
 #:package-integrity-failed #:package-integrity-failed-id
 #:package-integrity-failed-reason #:package-signature-invalid
 #:package-signature-invalid-id #:package-signature-invalid-reason
 #:package-revoked #:package-revoked-id #:package-revoked-reason
 #:package-dependency-conflict #:package-dependency-conflict-id
 #:package-dependency-conflict-dependency-id
 #:package-dependency-conflict-reason #:package-not-found
 #:package-not-found-id #:package-not-found-version
 #:package-authorization-denied #:package-authorization-denied-id
 #:package-authorization-denied-reason
 #:package-incompatible #:package-incompatible-id
 #:package-incompatible-reason
 #:capability-authorization-denied
 #:capability-authorization-denied-capability
 #:capability-authorization-denied-reason
 #:capability-discovery-failed #:capability-discovery-failed-reason
 #:capability-version-unavailable #:capability-version-unavailable-id
 #:capability-version-unavailable-reason
 #:capability-requirement-unsatisfied
 #:capability-requirement-unsatisfied-id
 #:capability-requirement-unsatisfied-reason
 #:+skill-package-manifest-version+ #:+skill-package-max-files+
 #:+skill-package-max-file-bytes+ #:+skill-package-max-total-bytes+
 #:skill-package-manifest #:make-skill-package-manifest
 #:package-manifest-version #:package-manifest-id #:package-manifest-name
 #:package-manifest-version-string #:package-manifest-description
 #:package-manifest-type #:package-manifest-publisher-id
 #:package-manifest-publisher-name #:package-manifest-license
 #:package-manifest-skills #:package-manifest-tools
 #:package-manifest-workflows #:package-manifest-contents
 #:package-manifest-dependencies #:package-manifest-compatibility
 #:package-manifest-security #:package-manifest-tests
 #:package-manifest-metadata #:package-manifest-data
 #:package-manifest-from-data #:package-manifest-hash
 #:skill-package-signature #:make-skill-package-signature
 #:package-signature-algorithm #:package-signature-key-id
 #:package-signature-value #:package-signature-content-hash
 #:package-signature-manifest-hash #:package-signature-signed-at
 #:package-signature-metadata #:package-signature-data
 #:package-signature-from-data #:package-signing-payload
 #:skill-package #:make-skill-package
 #:skill-package-files #:skill-package-content-hash
 #:skill-package-manifest-hash
 #:skill-package-publisher-id #:skill-package-trust-level
 #:skill-package-revoked-p #:skill-package-revocation-reason
 #:skill-package-artifact-reference #:skill-package-source
 #:skill-package-metadata #:skill-package-file
 #:skill-package-expected-content-hash #:skill-package-integrity-valid-p
 #:verify-skill-package-integrity #:sign-skill-package
 #:skill-package-data #:skill-package-from-data
 #:load-skill-package-directory #:package-dependency-lock
 #:make-package-dependency-lock #:package-dependency-lock-entries
 #:package-dependency-lock-hash #:package-dependency-lock-root-id
 #:package-dependency-lock-root-version
 #:package-dependency-lock-created-at
 #:package-dependency-lock-metadata #:package-dependency-lock-data
 #:package-dependency-lock-from-data
 #:package-manifest-dependency-entries #:package-installation
 #:make-package-installation #:+installation-statuses+
 #:installation-id #:installation-package-id #:installation-version
 #:installation-content-hash #:installation-status
 #:installation-dependency-lock #:installation-installed-at
 #:installation-activated-at #:installation-skills
 #:installation-tools #:installation-artifact-reference
 #:installation-metadata #:package-installation-data
 #:package-installation-from-data
 #:+marketplace-trust-levels+ #:capability-publisher
 #:make-capability-publisher #:publisher-id #:publisher-name
 #:publisher-keys #:publisher-status #:publisher-trust-level
 #:publisher-metadata #:publisher-key-record
 #:marketplace-package-entry #:marketplace-entry-package
 #:marketplace-entry-package-id #:marketplace-entry-version
 #:marketplace-entry-publisher-id #:marketplace-entry-trust-level
 #:marketplace-entry-quality-report #:marketplace-entry-revoked-p
 #:marketplace-entry-revocation-reason #:marketplace-entry-metadata
 #:package-quality-report #:make-package-quality-report
 #:quality-report-package-id #:quality-report-version
 #:quality-report-test-status #:quality-report-review-status
 #:quality-report-score #:quality-report-findings
 #:quality-report-metadata #:marketplace #:make-marketplace
 #:marketplace-name #:marketplace-kind #:marketplace-directory
 #:marketplace-metadata #:register-publisher #:find-publisher
 #:list-publishers #:revoke-publisher #:marketplace-entries
 #:publish-package #:search-marketplace #:find-marketplace-package
 #:discover-package #:download-package #:verify-package-signature
 #:verify-package-integrity #:revoke-package
 #:marketplace-package-revoked-p #:assess-package-security
 #:load-marketplace-directory #:skill-packager #:make-skill-packager
 #:skill-packager-marketplace #:skill-packager-registry
 #:skill-packager-catalog #:skill-packager-tool-registry
 #:skill-packager-tool-provider-registry
 #:skill-packager-security-pipeline #:skill-packager-artifact-service
 #:skill-packager-artifact-owner #:skill-packager-approval-hook
 #:skill-packager-authorization-hook #:skill-packager-event-sink
 #:skill-packager-policy #:skill-packager-metadata
 #:verify-package #:resolve-package-dependencies #:install-package
 #:activate-package #:update-package #:uninstall-package
 #:skill-packager-install #:skill-packager-uninstall #:package-status
 #:list-installations
 ;; RFC-0022 DSL and persistence/event contracts
 #:define-skill #:make-skill-from-form #:define-capability-bundle
 #:make-capability-bundle-from-form #:define-skill-package
 #:make-skill-package-manifest-from-form #:define-discovery-policy
 #:register-skill-persistence-codecs #:register-skill-event-contracts
 #:+skill-event-types+ #:skill-to-data #:skill-from-data))