(in-package #:ailh-boot)

(defun %bootstrap-report-code (code)
  (if (keywordp code)
      (string-downcase (symbol-name code))
      code))

(define-condition bootstrap-error (harness-error)
  ((reason :initarg :reason :reader bootstrap-error-reason)
   (code :initarg :code :initform nil :reader bootstrap-error-code)
   (issues :initarg :issues :initform nil :reader bootstrap-error-issues))
  (:report (lambda (condition stream)
             (when (bootstrap-error-code condition)
               (format stream "[~A] "
                       (%bootstrap-report-code
                        (bootstrap-error-code condition))))
             (format stream "~A" (bootstrap-error-reason condition))))
  (:documentation "Base condition for bootstrap profile and host errors."))

(define-condition invalid-bootstrap-profile (bootstrap-error)
  ((layer :initarg :layer :initform nil
          :reader invalid-bootstrap-profile-layer)
   (key :initarg :key :initform nil
        :reader invalid-bootstrap-profile-key)
   (source :initarg :source :initform nil
           :reader invalid-bootstrap-profile-source))
  (:documentation "Signaled for malformed, unsafe, or inconsistent bootstrap profile layers."))

(define-condition bootstrap-state-error (bootstrap-error)
  ((operation :initarg :operation :initform nil
              :reader bootstrap-state-error-operation)
   (state :initarg :state :initform nil
          :reader bootstrap-state-error-state))
  (:report (lambda (condition stream)
             (format stream "Cannot perform ~S on bootstrap host in state ~S: ~A"
                     (bootstrap-state-error-operation condition)
                     (bootstrap-state-error-state condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when a bootstrap host operation is invalid for its current state."))

(define-condition bootstrap-mode-error (bootstrap-error)
  ((mode :initarg :mode :initform nil
         :reader bootstrap-mode-error-mode))
  (:report (lambda (condition stream)
             (format stream "Bootstrap host mode ~S: ~A"
                     (bootstrap-mode-error-mode condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled for invalid or unregistered bootstrap host modes."))

(define-condition bootstrap-service-error (bootstrap-error)
  ((service-id :initarg :service-id :initform nil
               :reader bootstrap-service-error-service-id)
   (required-contract-version :initarg :required-contract-version :initform nil
                              :reader bootstrap-service-error-required-contract-version)
   (available-contract-version :initarg :available-contract-version :initform nil
                               :reader bootstrap-service-error-available-contract-version)
   (mode :initarg :mode :initform nil
         :reader bootstrap-service-error-mode))
  (:report (lambda (condition stream)
             (format stream "Bootstrap host service~@[ ~S~]~@[ for mode ~S~]: ~A"
                     (bootstrap-service-error-service-id condition)
                     (bootstrap-service-error-mode condition)
                     (bootstrap-error-reason condition))
             (when (bootstrap-error-code condition)
               (format stream " [~A]"
                       (%bootstrap-report-code
                        (bootstrap-error-code condition))))
             (when (or (bootstrap-service-error-required-contract-version condition)
                       (bootstrap-service-error-available-contract-version condition))
               (format stream " (required contract ~A, available ~A)"
                       (bootstrap-service-error-required-contract-version condition)
                       (bootstrap-service-error-available-contract-version condition)))))
  (:documentation "Signaled when a bootstrap host service is missing, incompatible, or cannot be resolved."))

(define-condition core-plugin-catalog-error (bootstrap-error)
  ((plugin-id :initarg :plugin-id :initform nil
              :reader core-plugin-catalog-error-plugin-id)
   (bundle-id :initarg :bundle-id :initform nil
              :reader core-plugin-catalog-error-bundle-id))
  (:documentation "Base condition for built-in core plugin catalog and bundle errors."))

(define-condition invalid-core-plugin-catalog (core-plugin-catalog-error)
  ()
  (:documentation "Signaled for malformed, duplicate, or conflicting built-in core plugin catalog entries."))

(define-condition core-plugin-bundle-error (core-plugin-catalog-error)
  ()
  (:report (lambda (condition stream)
             (format stream "Bootstrap core plugin bundle error~@[ [~A]~]~@[ (bundle ~S)~]~@[ (plugin ~S)~]: ~A"
                     (%bootstrap-report-code (bootstrap-error-code condition))
                     (core-plugin-catalog-error-bundle-id condition)
                     (core-plugin-catalog-error-plugin-id condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when a core plugin bundle selection or assembly cannot be completed."))

(define-condition bootstrap-plugin-tree-error (bootstrap-error)
  ((row-id :initarg :row-id :initform nil
           :reader bootstrap-plugin-tree-error-row-id)
   (plugin-id :initarg :plugin-id :initform nil
              :reader bootstrap-plugin-tree-error-plugin-id))
  (:report (lambda (condition stream)
             (format stream "Bootstrap plugin tree error~@[ for row ~S~]~@[ (plugin ~S)~]: ~A"
                     (bootstrap-plugin-tree-error-row-id condition)
                     (bootstrap-plugin-tree-error-plugin-id condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when effective plugin row activation cannot resolve or load a plugin."))

(define-condition bootstrap-protected-service-error (bootstrap-error)
  ((row-id :initarg :row-id :initform nil
           :reader bootstrap-protected-service-error-row-id)
   (plugin-id :initarg :plugin-id :initform nil
              :reader bootstrap-protected-service-error-plugin-id)
   (service-id :initarg :service-id :initform nil
               :reader bootstrap-protected-service-error-service-id)
   (category :initarg :category :initform nil
             :reader bootstrap-protected-service-error-category)
   (required-permission :initarg :required-permission :initform nil
                        :reader bootstrap-protected-service-error-required-permission)
   (trusted-p :initarg :trusted-p :initform nil
              :reader bootstrap-protected-service-error-trusted-p))
  (:report (lambda (condition stream)
             (format stream "Bootstrap protected service error~@[ for row ~S~]~@[ (plugin ~S)~]: ~A"
                     (bootstrap-protected-service-error-row-id condition)
                     (bootstrap-protected-service-error-plugin-id condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when an external or unauthorized plugin attempts to provide or replace a protected service."))

(define-condition bootstrap-fail-fast-error (bootstrap-error)
  ((stage :initarg :stage :initform nil
          :reader bootstrap-fail-fast-error-stage)
   (plugin-id :initarg :plugin-id :initform nil
              :reader bootstrap-fail-fast-error-plugin-id)
   (service-id :initarg :service-id :initform nil
               :reader bootstrap-fail-fast-error-service-id)
   (bundle-id :initarg :bundle-id :initform nil
              :reader bootstrap-fail-fast-error-bundle-id)
   (row-id :initarg :row-id :initform nil
           :reader bootstrap-fail-fast-error-row-id)
   (dependency :initarg :dependency :initform nil
               :reader bootstrap-fail-fast-error-dependency)
   (required-contract-version :initarg :required-contract-version :initform nil
                              :reader bootstrap-fail-fast-error-required-contract-version)
   (available-contract-version :initarg :available-contract-version :initform nil
                               :reader bootstrap-fail-fast-error-available-contract-version))
  (:report (lambda (condition stream)
             (format stream "Bootstrap fail-fast~@[ [~A]~]~@[ at ~S~]: ~A"
                     (%bootstrap-report-code (bootstrap-error-code condition))
                     (bootstrap-fail-fast-error-stage condition)
                     (bootstrap-error-reason condition))
             (dolist (issue (bootstrap-error-issues condition))
               (format stream "~%  - [~A] ~A"
                       (%bootstrap-report-code (getf issue :code))
                       (or (getf issue :message) "")))))
  (:documentation "Signaled when bootstrap diagnostics detect a fatal boot/startup problem and fail closed."))

(defun bootstrap-fail-fast-error-code (condition)
  "Return the primary diagnostic code for fail-fast CONDITION."
  (check-type condition bootstrap-fail-fast-error)
  (bootstrap-error-code condition))

(defun bootstrap-fail-fast-error-issues (condition)
  "Return the copied diagnostic issues for fail-fast CONDITION."
  (check-type condition bootstrap-fail-fast-error)
  (copy-tree (bootstrap-error-issues condition)))

(define-condition bundle-error (bootstrap-error)
  ((bundle-id :initarg :bundle-id :initform nil
              :reader bundle-error-bundle-id)
   (dependency :initarg :dependency :initform nil
               :reader bundle-error-dependency))
  (:report (lambda (condition stream)
             (format stream "Bundle error~@[ ~S~]~@[ (dependency ~S)~]: ~A"
                     (bundle-error-bundle-id condition)
                     (bundle-error-dependency condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Base condition for bundle definition, resolution, and version errors."))

(define-condition invalid-bundle (bundle-error)
  ()
  (:documentation "Signaled for malformed or unsafe bundle definitions."))

(define-condition duplicate-bundle (bundle-error)
  ()
  (:documentation "Signaled when registering a bundle id that already exists."))

(define-condition unknown-bundle (bundle-error)
  ()
  (:documentation "Signaled when resolving a bundle id that is not registered."))

(define-condition bundle-version-incompatible (bundle-error)
  ((required-version :initarg :required-version :initform nil
                     :reader bundle-version-incompatible-required-version)
   (actual-version :initarg :actual-version :initform nil
                   :reader bundle-version-incompatible-actual-version))
  (:documentation "Signaled when a bundle version does not satisfy a dependency constraint."))

(define-condition bundle-dependency-cycle (bundle-error)
  ((cycle :initarg :cycle :initform nil
          :reader bundle-dependency-cycle-cycle))
  (:report (lambda (condition stream)
             (format stream "Bundle dependency cycle detected: ~{~S~^ -> ~}."
                     (bundle-dependency-cycle-cycle condition))))
  (:documentation "Signaled when bundle references form a dependency cycle."))

(define-condition composition-error (bootstrap-error)
  ((profile-id :initarg :profile-id :initform nil
               :reader composition-error-profile-id)
   (composition-id :initarg :composition-id :initform nil
                   :reader composition-error-composition-id)
   (plugin-id :initarg :plugin-id :initform nil
              :reader composition-error-plugin-id)
   (bundle-id :initarg :bundle-id :initform nil
              :reader composition-error-bundle-id))
  (:report (lambda (condition stream)
             (format stream "Composition error~@[ (profile ~S)~]~@[ (plugin ~S)~]~@[ (bundle ~S)~]: ~A"
                     (composition-error-profile-id condition)
                     (composition-error-plugin-id condition)
                     (composition-error-bundle-id condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Base condition for profile, composition plan, lock manifest, and switch errors."))

(define-condition invalid-composition (composition-error)
  ()
  (:documentation "Signaled when a composition definition is malformed or invalid."))

(define-condition duplicate-profile (composition-error)
  ()
  (:documentation "Signaled when registering a profile id that already exists."))

(define-condition unknown-profile (composition-error)
  ()
  (:documentation "Signaled when resolving a profile id that is not registered."))

(define-condition profile-dependency-cycle (composition-error)
  ((cycle :initarg :cycle :initform nil
          :reader profile-dependency-cycle-cycle))
  (:report (lambda (condition stream)
             (format stream "Profile inheritance cycle detected: ~{~S~^ -> ~}."
                     (profile-dependency-cycle-cycle condition))))
  (:documentation "Signaled when profile :EXTENDS references form a cycle."))

(define-condition composition-conflict (composition-error)
  ((conflicts :initarg :conflicts :initform nil
              :reader composition-conflict-conflicts))
  (:report (lambda (condition stream)
             (format stream "Composition conflict~@[ (profile ~S)~]: ~A~@[ ~S~]"
                     (composition-error-profile-id condition)
                     (bootstrap-error-reason condition)
                     (composition-conflict-conflicts condition))))
  (:documentation "Signaled when plugins, bundles, rows, or services conflict in a composition."))

(define-condition composition-dependency-cycle (composition-error)
  ((plugin-ids :initarg :plugin-ids :initform nil
               :reader composition-dependency-cycle-plugin-ids))
  (:report (lambda (condition stream)
             (format stream "Composition dependency cycle: ~{~S~^ -> ~}."
                     (composition-dependency-cycle-plugin-ids condition))))
  (:documentation "Signaled when plugin dependency declarations form a cycle."))

(define-condition composition-missing-plugin (composition-error)
  ()
  (:documentation "Signaled when a selected plugin cannot be found in configured catalogs."))

(define-condition composition-missing-dependency (composition-error)
  ((dependency :initarg :dependency :initform nil
               :reader composition-missing-dependency-dependency))
  (:documentation "Signaled when a selected plugin requires a missing plugin dependency."))

(define-condition composition-version-incompatible (composition-error)
  ((required-version :initarg :required-version :initform nil
                     :reader composition-version-incompatible-required-version)
   (actual-version :initarg :actual-version :initform nil
                   :reader composition-version-incompatible-actual-version))
  (:documentation "Signaled when a plugin or bundle version violates a composition constraint."))

(define-condition composition-lock-manifest-error (composition-error)
  ((source :initarg :source :initform nil
           :reader composition-lock-manifest-error-source))
  (:documentation "Signaled when a composition lock manifest cannot be read or validated."))

(define-condition composition-governance-violation (composition-error)
  ((policy :initarg :policy :initform nil
           :reader composition-governance-violation-policy)
   (details :initarg :details :initform nil
            :reader composition-governance-violation-details))
  (:report (lambda (condition stream)
             (format stream "Composition governance violation~@[ (policy ~S)~]~@[ (plugin ~S)~]: ~A"
                     (composition-governance-violation-policy condition)
                     (composition-error-plugin-id condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when composition violates governance or environment policy."))

(define-condition composition-approval-denied (composition-governance-violation)
  ()
  (:documentation "Signaled when runtime activation approval denies a composition plan."))

(define-condition profile-switch-error (composition-error)
  ((cause :initarg :cause :initform nil
          :reader profile-switch-error-cause)
   (rollback-errors :initarg :rollback-errors :initform nil
                    :reader profile-switch-error-rollback-errors)
   (from-profile :initarg :from-profile :initform nil
                 :reader profile-switch-error-from-profile)
   (to-profile :initarg :to-profile :initform nil
               :reader profile-switch-error-to-profile))
  (:documentation "Signaled when applying a profile switch fails after validation."))

(define-condition profile-switch-protected-execution (profile-switch-error)
  ((plugin-ids :initarg :plugin-ids :initform nil
               :reader profile-switch-protected-execution-plugin-ids)
   (executions :initarg :executions :initform nil
               :reader profile-switch-protected-execution-executions))
  (:report (lambda (condition stream)
             (format stream "Profile switch would terminate active executions for plugin(s) ~{~S~^, ~}."
                     (profile-switch-protected-execution-plugin-ids condition))))
  (:documentation "Signaled when a profile switch would terminate active executions of removed plugins."))

(define-condition profile-switch-rollback-error (profile-switch-error)
  ()
  (:documentation "Signaled when a failed profile switch could not fully restore the previous composition."))
