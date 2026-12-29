(in-package #:ailh-dsl)

;;; Unified registry operations, lifecycle, atomic activation, and audit trail

(defun %append-audit (registry action &key kind id version status reason actor)
  (let ((entry (list :action action
                     :kind kind
                     :id id
                     :version version
                     :status status
                     :reason reason
                     :actor actor
                     :timestamp (platform-universal-time))))
    (setf (%dsl-registry-audit registry)
          (append (%dsl-registry-audit registry) (list entry)))
    entry))

(defun definition-audit-log (registry)
  "Return a copy of REGISTRY's definition operation audit trail."
  (check-type registry dsl-registry)
  (with-lock ((%dsl-registry-lock registry))
    (copy-tree (%dsl-registry-audit registry))))

(defun definition-audit-entry (registry &key action kind id)
  "Return the most recent audit entry matching the supplied filters, or NIL."
  (check-type registry dsl-registry)
  (let ((entries (definition-audit-log registry)))
    (find-if (lambda (entry)
               (and (or (null action) (eq action (getf entry :action)))
                    (or (null kind) (eq kind (getf entry :kind)))
                    (or (null id) (%id-equal-p id (getf entry :id)))))
             (reverse entries))))

(defun %structural-validation-report (definition)
  (handler-case
      (let* ((spec (list :id (definition-id definition)
                         :kind (definition-kind definition)
                         :name (definition-name definition)
                         :version (definition-version definition)
                         :metadata (definition-metadata definition)
                         :dependencies (definition-dependencies definition)))
             (content (definition-content definition)))
        (%validate-definition-spec spec spec)
        (%ensure-safe-data content "Definition content" :form spec)
        (when (not (%proper-plist-p content))
          (error 'dsl-validation-error
                 :form spec
                 :reason "Definition content must be a property list."))
        (list :valid-p t :errors nil))
    (dsl-error (condition)
      (list :valid-p nil
            :errors (list (list :kind :structure
                                :reason (princ-to-string condition)))))))

(defun validate-definition (registry definition)
  "Validate DEFINITION's structure and dependencies against REGISTRY.

Returns a report plist with :VALID-P, :ERRORS, :STRUCTURE, and
:DEPENDENCIES. Missing or cyclic dependencies are reported, not signaled."
  (check-type registry dsl-registry)
  (let* ((effective (cond
                      ((definition-p definition) definition)
                      ((definition-descriptor-p definition)
                       (definition-from-descriptor definition))
                      (t (error 'dsl-validation-error
                                :reason (format nil "Expected a definition or descriptor, got ~S."
                                                definition)))))
         (structure (%structural-validation-report effective))
         (dependency-report (validate-definition-dependencies registry effective))
         (errors (append (getf structure :errors)
                         (getf dependency-report :errors))))
    (list :valid-p (null errors)
          :definition-id (definition-id effective)
          :definition-kind (definition-kind effective)
          :structure structure
          :dependencies dependency-report
          :errors errors)))

(defun %advance-definition-status (descriptor target)
  (let* ((current (definition-descriptor-status descriptor))
         (path
           (cond
             ((eq current target) nil)
             ((eq current :draft)
              (case target
                (:expanded '(:expanded))
                (:validated '(:expanded :validated))
                (:compiled '(:expanded :validated :compiled))
                (:registered '(:expanded :validated :compiled :registered))
                (:active '(:expanded :validated :compiled :registered :active))
                (otherwise nil)))
             ((eq current :expanded)
              (case target
                (:validated '(:validated))
                (:compiled '(:validated :compiled))
                (:registered '(:validated :compiled :registered))
                (:active '(:validated :compiled :registered :active))
                (otherwise nil)))
             ((eq current :validated)
              (case target
                (:compiled '(:compiled))
                (:registered '(:compiled :registered))
                (:active '(:compiled :registered :active))
                (otherwise nil)))
             ((eq current :compiled)
              (case target
                (:registered '(:registered))
                (:active '(:registered :active))
                (otherwise nil)))
             ((eq current :registered)
              (case target
                (:active '(:active))
                (otherwise nil)))
             ((eq current :disabled)
              (case target
                (:active '(:active))
                (otherwise nil)))
             ((eq current :active)
              (case target
                (:disabled '(:disabled))
                (otherwise nil)))
             (t nil))))
    (unless (or (eq current target) path)
      (error 'definition-activation-error
             :kind (definition-descriptor-kind descriptor)
             :id (definition-descriptor-id descriptor)
             :version (definition-descriptor-version descriptor)
             :reason (format nil "Status transition ~S -> ~S is not allowed."
                             current target)))
    (dolist (next path descriptor)
      (unless (definition-transition-allowed-p
               (definition-descriptor-status descriptor) next)
        (error 'definition-activation-error
               :kind (definition-descriptor-kind descriptor)
               :id (definition-descriptor-id descriptor)
               :version (definition-descriptor-version descriptor)
               :reason (format nil "Status transition ~S -> ~S is not allowed."
                               (definition-descriptor-status descriptor) next)))
      (setf descriptor (definition-descriptor-with-status descriptor next)))))

(defun %register-effective-definition (registry definition actor)
  (let* ((descriptor (definition-descriptor-of definition))
         (kind (definition-descriptor-kind descriptor))
         (id (definition-descriptor-id descriptor))
         (version (definition-descriptor-version descriptor))
         (existing (%lookup-definition-descriptor registry kind id :version version)))
    (when existing
      (if (string= (definition-descriptor-content-hash existing)
                   (definition-descriptor-content-hash descriptor))
          (return-from %register-effective-definition existing)
          (error 'definition-version-conflict
                 :kind kind :id id :version version)))
    (let ((prepared
            (handler-case
                (%advance-definition-status descriptor :registered)
              (definition-activation-error (condition)
                (error 'dsl-registration-error
                       :reason (princ-to-string condition))))))
      (let ((registered
              (handler-case
                  (definition-registry-register
                   (%dsl-registry-descriptors registry) prepared)
                (duplicate-definition ()
                  (error 'definition-version-conflict
                         :kind kind :id id :version version))
                (dsl-error (condition) (error condition))
                (error (condition)
                  (error 'dsl-registration-error
                         :reason (princ-to-string condition))))))
        (%append-audit registry :register
                       :kind kind :id id :version version
                       :status (definition-descriptor-status registered)
                       :reason nil :actor actor)
        registered))))

(defun register-definition (registry definition &key actor)
  "Register DEFINITION in REGISTRY without activating it.

Identical content for the same kind/id/version is idempotent. Different
content for an existing version signals DEFINITION-VERSION-CONFLICT. The
ABORT-DEFINITION restart is available to handlers."
  (check-type registry dsl-registry)
  (restart-case
      (let ((effective (cond
                         ((definition-p definition) definition)
                         ((definition-descriptor-p definition)
                          (definition-from-descriptor definition))
                         (t (error 'dsl-registration-error
                                   :reason (format nil "Expected a definition, got ~S."
                                                   definition))))))
        (with-lock ((%dsl-registry-lock registry))
          (let ((descriptor (%register-effective-definition registry effective actor)))
            (definition-from-descriptor descriptor))))
    (abort-definition ()
      :report "Abort registration and return NIL."
      nil)))

(defun find-definition-version (registry id version &key kind)
  "Return the definition ID at VERSION, or NIL when not registered."
  (check-type registry dsl-registry)
  (let ((descriptor (%lookup-definition-descriptor registry (or kind :definition)
                                                   id :version version)))
    (and descriptor (definition-from-descriptor descriptor))))

(defun find-definition (registry id &key kind version)
  "Return the active (or latest) registered definition for ID, or NIL."
  (check-type registry dsl-registry)
  (if version
      (find-definition-version registry id version :kind kind)
      (let ((descriptor (%lookup-definition-descriptor registry (or kind :definition) id)))
        (and descriptor (definition-from-descriptor descriptor)))))

(defun list-definitions (registry &key kind status)
  "Return registered definitions in registration order, optionally filtered."
  (check-type registry dsl-registry)
  (let ((definitions
          (mapcar #'definition-from-descriptor
                  (definition-registry-list (%dsl-registry-descriptors registry)))))
    (remove-if-not (lambda (definition)
                     (and (or (null kind)
                              (%descriptor-matches-kind-p kind (definition-kind definition)))
                          (or (null status)
                              (eq status (definition-status definition)))))
                   definitions)))

(defun definition-versions (registry id &key kind)
  "Return registered versions for ID in registration order."
  (check-type registry dsl-registry)
  (let ((versions '()))
    (dolist (definition (list-definitions registry :kind kind))
      (when (%id-equal-p id (definition-id definition))
        (unless (member (definition-version definition) versions :test #'string=)
          (setf versions (append versions (list (definition-version definition)))))))
    versions))

(defun unregister-definition (registry id &key kind version actor)
  "Unregister matching definition version(s) and return removed definitions."
  (check-type registry dsl-registry)
  (with-lock ((%dsl-registry-lock registry))
    (let* ((lookup-kind (or kind :definition))
           (descriptors (%matching-descriptors registry lookup-kind id :version version))
           (removed '()))
      (dolist (descriptor descriptors)
        (let ((actual-kind (definition-descriptor-kind descriptor))
              (actual-id (definition-descriptor-id descriptor))
              (actual-version (definition-descriptor-version descriptor)))
          (let ((gone (definition-registry-unregister
                       (%dsl-registry-descriptors registry)
                       actual-kind actual-id :version actual-version)))
            (setf removed (append removed gone))
            (remhash (list actual-kind actual-id) (%dsl-registry-active registry))
            (remhash (list actual-kind actual-id actual-version)
                     (%dsl-registry-snapshots registry))
            (%append-audit registry :unregister
                           :kind actual-kind :id actual-id :version actual-version
                           :status :retired :reason nil :actor actor))))
      (mapcar #'definition-from-descriptor removed))))

(defun compile-definition (registry definition)
  "Compile and validate DEFINITION's declarative structure against REGISTRY.

The RETRY-COMPILATION and ABORT-DEFINITION restarts are available to handlers."
  (check-type registry dsl-registry)
  (loop
    (restart-case
        (return
          (let* ((effective (if (definition-p definition)
                                definition
                                (definition-from-descriptor definition)))
                 (report (validate-definition registry effective)))
            (unless (getf report :valid-p)
              (error 'dsl-compilation-error
                     :reason (format nil "Definition ~S/~S failed validation: ~S"
                                     (definition-kind effective)
                                     (definition-id effective)
                                     (getf report :errors))))
            (list :compiled-p t
                  :definition-id (definition-id effective)
                  :definition-kind (definition-kind effective)
                  :version (definition-version effective)
                  :content-hash (definition-content-hash effective)
                  :dependencies (getf (getf report :dependencies) :dependencies)
                  :report report)))
      (retry-compilation ()
        :report "Retry compiling the definition."
        nil)
      (abort-definition ()
        :report "Abort definition compilation and return NIL."
        (return nil)))))

(defun %activation-dependency-error (definition report)
  (let* ((structure-errors (getf (getf report :structure) :errors))
         (first-structure-error (first structure-errors))
         (dependency-errors (getf (getf report :dependencies) :errors))
         (dependency-error (first dependency-errors)))
    (when first-structure-error
      (error 'definition-activation-error
             :kind (definition-kind definition)
             :id (definition-id definition)
             :version (definition-version definition)
             :reason (or (getf first-structure-error :reason)
                         "definition validation failed")))
    (when dependency-error
      (case (getf dependency-error :kind)
        (:missing
         (error 'definition-dependency-missing
                :kind (getf dependency-error :dependency-kind)
                :id (getf dependency-error :dependency-id)))
        (:cycle
         (error 'definition-dependency-cycle
                :cycle (getf dependency-error :cycle)))
        (:incompatible
         (error 'definition-incompatible
                :kind (getf dependency-error :dependency-kind)
                :id (getf dependency-error :dependency-id)
                :reason (getf dependency-error :reason)))
        (otherwise
         (error 'definition-activation-error
                :kind (definition-kind definition)
                :id (definition-id definition)
                :version (definition-version definition)
                :reason (or (getf dependency-error :reason)
                            "definition dependency validation failed")))))))

(defun %resolve-activation-target (registry definition-or-id kind version actor)
  (cond
    ((definition-p definition-or-id)
     (let* ((existing (%lookup-definition-descriptor
                       registry (definition-kind definition-or-id)
                       (definition-id definition-or-id)
                       :version (definition-version definition-or-id))))
       (if existing
           (progn
             (unless (string= (definition-descriptor-content-hash existing)
                              (definition-content-hash definition-or-id))
               (error 'definition-version-conflict
                      :kind (definition-kind definition-or-id)
                      :id (definition-id definition-or-id)
                      :version (definition-version definition-or-id)))
             (definition-from-descriptor existing))
           (register-definition registry definition-or-id :actor actor))))
    ((definition-descriptor-p definition-or-id)
     (%resolve-activation-target registry
                                 (definition-from-descriptor definition-or-id)
                                 kind version actor))
    (t
     (let ((descriptor (%lookup-definition-descriptor
                        registry (or kind :definition) definition-or-id
                        :version version)))
       (unless descriptor
         (error 'definition-not-found :kind kind :id definition-or-id :version version))
       (definition-from-descriptor descriptor)))))

(defun %activate-under-lock (registry definition snapshot actor action)
  (let* ((kind (definition-kind definition))
         (id (definition-id definition))
         (version (definition-version definition))
         (descriptor (%lookup-definition-descriptor registry kind id :version version)))
    (unless descriptor
      (error 'definition-not-found :kind kind :id id :version version))
    (when (eq :active (definition-descriptor-status descriptor))
      (return-from %activate-under-lock (definition-from-descriptor descriptor)))
    (let* ((active-key (list kind id))
           (previous-version (gethash active-key (%dsl-registry-active registry)))
           (previous-descriptor
             (and previous-version
                  (string/= previous-version version)
                  (%lookup-definition-descriptor registry kind id :version previous-version))))
      (unless (definition-transition-allowed-p
               (definition-descriptor-status descriptor) :active)
        (error 'definition-activation-error
               :kind kind :id id :version version
               :reason (format nil "Definition status ~S cannot transition to :ACTIVE."
                               (definition-descriptor-status descriptor))))
      (when (and previous-descriptor
                 (not (definition-transition-allowed-p
                       (definition-descriptor-status previous-descriptor) :disabled)))
        (error 'definition-activation-error
               :kind kind :id id :version version
               :reason (format nil "Active version ~A cannot be disabled during switch."
                               previous-version)))
      (when previous-descriptor
        (definition-registry-set-status
         (%dsl-registry-descriptors registry) previous-descriptor :disabled))
      (let ((activated (definition-registry-set-status
                        (%dsl-registry-descriptors registry) descriptor :active)))
        (setf (gethash active-key (%dsl-registry-active registry)) version)
        (setf (gethash (list kind id version) (%dsl-registry-snapshots registry))
              snapshot)
        (%append-audit registry action
                       :kind kind :id id :version version
                       :status :active
                       :reason (when previous-version
                                 (format nil "previous-version=~A" previous-version))
                       :actor actor)
        (definition-from-descriptor activated)))))

(defun activate-definition (registry definition-or-id &key kind version context actor)
  "Validate, snapshot, and atomically activate a definition.

FAILURE NEVER CHANGES the currently active version. CONTEXT is accepted for
caller correlation; authorization and runtime activation remain owned by
RFC-0023/RFC-0007/RFC-0003 services. Handlers may invoke ABORT-DEFINITION,
DEFER-ACTIVATION, or RESTORE-PREVIOUS-VERSION restarts."
  (declare (ignore context))
  (check-type registry dsl-registry)
  (restart-case
      (let* ((definition (%resolve-activation-target registry definition-or-id
                                                     kind version actor))
             (report (validate-definition registry definition)))
        (when (or (not (getf report :valid-p))
                  (getf (getf report :dependencies) :errors))
          (%activation-dependency-error definition report))
        (let ((snapshot (snapshot-definition definition)))
          (with-lock ((%dsl-registry-lock registry))
            (when (dsl-registry-snapshot-store registry)
              (setf snapshot (create-definition-snapshot
                              (dsl-registry-snapshot-store registry) snapshot)))
            (%activate-under-lock registry definition snapshot actor :activate))))
    (abort-definition ()
      :report "Abort activation and leave the active definition unchanged."
      nil)
    (defer-activation ()
      :report "Defer activation and leave the active definition unchanged."
      nil)
    (restore-previous-version ()
      :report "Leave the previous active version in place and return it."
      (let* ((id (if (definition-p definition-or-id)
                     (definition-id definition-or-id)
                     definition-or-id))
             (lookup-kind (or kind
                              (and (definition-p definition-or-id)
                                   (definition-kind definition-or-id)))))
        (find-definition registry id :kind lookup-kind)))))

(defun deactivate-definition (registry id &key kind version actor)
  "Disable the active definition for ID and return the updated definition."
  (check-type registry dsl-registry)
  (with-lock ((%dsl-registry-lock registry))
    (let* ((definition (%resolve-registry-definition registry kind id version))
           (kind (definition-kind definition))
           (actual-id (definition-id definition))
           (actual-version (definition-version definition))
           (descriptor (%lookup-definition-descriptor
                        registry kind actual-id :version actual-version)))
      (unless (eq :active (definition-descriptor-status descriptor))
        (return-from deactivate-definition definition))
      (let ((updated (definition-registry-set-status
                      (%dsl-registry-descriptors registry) descriptor :disabled)))
        (remhash (list kind actual-id) (%dsl-registry-active registry))
        (%append-audit registry :deactivate
                       :kind kind :id actual-id :version actual-version
                       :status :disabled :reason nil :actor actor)
        (definition-from-descriptor updated)))))

(defun rollback-definition (registry id target-version &key kind actor)
  "Rollback active ID to TARGET-VERSION and return the re-activated definition.

The target must be a registered, non-deprecated version; validation is
fail-closed and the current active version is only disabled after all checks
and snapshot creation succeed. Handlers may invoke ABORT-DEFINITION or
RESTORE-PREVIOUS-VERSION restarts."
  (check-type registry dsl-registry)
  (restart-case
      (with-lock ((%dsl-registry-lock registry))
        (let* ((target (%resolve-registry-definition registry kind id target-version))
               (actual-kind (definition-kind target))
               (actual-id (definition-id target)))
          (unless (string= target-version (definition-version target))
            (error 'definition-rollback-error
                   :kind actual-kind :id actual-id :version target-version
                   :reason "Resolved definition does not match the rollback target version."))
          (let ((report (validate-definition registry target)))
            (when (or (not (getf report :valid-p))
                      (getf (getf report :dependencies) :errors))
              (handler-case
                  (%activation-dependency-error target report)
                (dsl-error (condition)
                  (error 'definition-rollback-error
                         :kind actual-kind :id actual-id :version target-version
                         :reason (princ-to-string condition))))))
          (let ((snapshot (snapshot-definition target)))
            (when (dsl-registry-snapshot-store registry)
              (setf snapshot (create-definition-snapshot
                              (dsl-registry-snapshot-store registry) snapshot)))
            (let* ((active-key (list actual-kind actual-id))
                   (current-version (gethash active-key (%dsl-registry-active registry))))
              (when (and current-version (string= current-version target-version))
                (return-from rollback-definition target))
              (%activate-under-lock registry target snapshot actor :rollback)))))
    (abort-definition ()
      :report "Abort rollback and leave the active definition unchanged."
      nil)
    (restore-previous-version ()
      :report "Leave the previous active version in place and return it."
      (find-definition registry id :kind kind))))
