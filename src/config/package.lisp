(defpackage #:lisp-harness.config
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error)
  (:documentation "Declarative configuration schema registry, validation, normalization, and effective dumps.")
  (:export
   ;; Conditions
   #:config-error
   #:config-error-reason
   #:invalid-config-domain
   #:invalid-config-domain-name
   #:invalid-config-field
   #:invalid-config-field-domain
   #:invalid-config-field-key
   #:invalid-configuration
   #:invalid-configuration-domain
   #:invalid-configuration-key
   #:invalid-configuration-value
   #:invalid-configuration-reason
   ;; Schema objects
   #:<config-field>
   #:config-field-key
   #:config-field-type
   #:config-field-type-label
   #:config-field-default
   #:config-field-default-supplied-p
   #:config-field-description
   #:config-field-required-p
   #:config-field-secret-p
   #:config-field-secret-reference-p
   #:config-field-control-p
   #:config-field-choices
   #:config-field-minimum
   #:config-field-maximum
   #:config-field-minimum-exclusive-p
   #:config-field-maximum-exclusive-p
   #:config-field-element-type
   #:config-field-child-domain
   #:config-field-item-domain
   #:config-field-normalizer
   #:config-field-allow-nil-p
   #:<config-domain>
   #:config-domain-name
   #:config-domain-description
   #:config-domain-extends
   #:config-domain-fields
   #:config-domain-field
   #:config-domain-keys
   #:config-schema-domain-keys
   #:config-schema-domain-plists
   #:<config-schema-registry>
   #:make-config-schema-registry
   #:register-config-domain
   #:config-schema-domain
   #:config-schema-domains
   #:config-schema-domain-names
   ;; Schema dumps
   #:config-schema-dump
   #:config-domain-dump
   #:config-field-dump
   #:config-field-schema-plist
   #:config-domain-schema-plists
   #:config-default-value
   #:config-effective-values
   #:default-config-schema-registry
   #:config-schema-version
   ;; Validation and normalization
   #:validate-config-keys
   #:validate-config-plist
   #:normalize-config-plist
   #:config-normalize-value
   #:config-normalize-keyword
   #:config-normalize-domain-list
   #:config-normalize-http-url
   #:config-normalize-env-var-name
   #:config-normalize-safe-relative-directory
   #:config-normalize-path-or-path-list))
