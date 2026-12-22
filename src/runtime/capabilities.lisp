(in-package #:lisp-harness.runtime)

(defparameter +runtime-capability-registry-context-key+
  :lisp-harness.runtime/capability-registry)
(defparameter +runtime-agent-manager-context-key+
  :lisp-harness.runtime/agent-manager)

(defun %capability-contract-version-valid-p (version)
  (and (stringp version)
       (plusp (length version))
       (every (lambda (character)
                (or (digit-char-p character) (char= character #\.)))
              version)))

(defclass <runtime-capability-definition> ()
  ((id :initarg :id :reader runtime-capability-id)
   (contract-version :initarg :contract-version :initform "1.0"
                     :reader runtime-capability-contract-version)
   (factory :initarg :factory :initform nil
            :reader runtime-capability-factory)
   (value :initarg :value :initform nil
          :reader runtime-capability-value)
   (value-supplied-p :initarg :value-supplied-p :initform nil
                     :reader %runtime-capability-value-supplied-p)
   (owner :initarg :owner :initform nil
          :reader runtime-capability-owner)
   (metadata :initarg :metadata :initform nil
             :reader runtime-capability-metadata))
  (:documentation "Registered provider definition for one runtime capability."))

(defclass <runtime-capability-registry> ()
  ((definitions :initform (make-hash-table :test #'eq)
                :reader %runtime-capability-definitions)
   (order :initform '()
          :accessor %runtime-capability-order)
   (lock :initform (make-lock :name "runtime-capability-registry")
         :reader %runtime-capability-lock))
  (:documentation "Thread-safe registry of runtime capability providers."))

(defun make-runtime-capability-registry ()
  "Create an empty <RUNTIME-CAPABILITY-REGISTRY>."
  (make-instance '<runtime-capability-registry>))

(defgeneric runtime-capability-register (registry id &key contract-version
                                                          factory value
                                                          owner metadata replace)
  (:documentation "Register capability provider ID in REGISTRY and return its definition."))

(defmethod runtime-capability-register ((registry <runtime-capability-registry>) id
                                        &key (contract-version "1.0") factory
                                          (value nil value-supplied-p)
                                          owner metadata replace)
  (check-type registry <runtime-capability-registry>)
  (unless (and id (symbolp id))
    (error 'invalid-runtime-config
           :reason (format nil "Capability id must be a non-nil symbol, got ~S." id)))
  (unless (%capability-contract-version-valid-p contract-version)
    (error 'invalid-runtime-config
           :reason (format nil "Capability contract version must be dotted numeric, got ~S."
                           contract-version)))
  (when (and factory value-supplied-p)
    (error 'invalid-runtime-config
           :reason "Capability registration accepts either :FACTORY or :VALUE, not both."))
  (when (and factory (not (functionp factory)))
    (error 'invalid-runtime-config
           :reason (format nil "Capability factory must be a function, got ~S." factory)))
  (when (and (null factory) (not value-supplied-p))
    (error 'invalid-runtime-config
           :reason "Capability registration requires :FACTORY or :VALUE."))
  (unless (or (null metadata)
              (and (listp metadata) (evenp (length metadata))))
    (error 'invalid-runtime-config
           :reason "Capability metadata must be NIL or a property list."))
  (with-lock ((%runtime-capability-lock registry))
    (let ((existing (gethash id (%runtime-capability-definitions registry))))
      (when (and existing (not replace))
        (error 'invalid-runtime-config
               :reason (format nil "Runtime capability ~S is already registered." id)))
      (let ((definition
              (make-instance '<runtime-capability-definition>
                             :id id :contract-version contract-version
                             :factory factory :value value
                             :value-supplied-p value-supplied-p
                             :owner owner :metadata metadata)))
        (setf (gethash id (%runtime-capability-definitions registry)) definition)
        (unless existing
          (setf (%runtime-capability-order registry)
                (append (%runtime-capability-order registry) (list id))))
        definition))))

(defgeneric runtime-capability-unregister (registry id)
  (:documentation "Remove capability ID from REGISTRY and return its definition or NIL."))

(defmethod runtime-capability-unregister ((registry <runtime-capability-registry>) id)
  (check-type registry <runtime-capability-registry>)
  (with-lock ((%runtime-capability-lock registry))
    (let ((definition (gethash id (%runtime-capability-definitions registry))))
      (when definition
        (remhash id (%runtime-capability-definitions registry))
        (setf (%runtime-capability-order registry)
              (remove id (%runtime-capability-order registry) :test #'eq)))
      definition)))

(defgeneric runtime-capability-find (registry id)
  (:documentation "Return the capability definition ID in REGISTRY, or NIL."))

(defmethod runtime-capability-find ((registry <runtime-capability-registry>) id)
  (check-type registry <runtime-capability-registry>)
  (with-lock ((%runtime-capability-lock registry))
    (gethash id (%runtime-capability-definitions registry))))

(defgeneric runtime-capability-ids (registry)
  (:documentation "Return registered capability ids in registration order."))

(defmethod runtime-capability-ids ((registry <runtime-capability-registry>))
  (check-type registry <runtime-capability-registry>)
  (with-lock ((%runtime-capability-lock registry))
    (copy-list (%runtime-capability-order registry))))

(defgeneric runtime-capability-resolve (registry id &key context require-version)
  (:documentation "Resolve capability ID from REGISTRY using CONTEXT.

When REQUIRE-VERSION is supplied the registered contract version must be at
least that version."))

(defmethod runtime-capability-resolve ((registry <runtime-capability-registry>) id
                                       &key context require-version)
  (check-type registry <runtime-capability-registry>)
  (let ((definition (runtime-capability-find registry id)))
    (unless definition
      (error 'invalid-runtime-config
             :reason (format nil "No runtime capability provider registered for ~S." id)))
    (when require-version
      (unless (%capability-contract-version-valid-p require-version)
        (error 'invalid-runtime-config
               :reason (format nil "Required contract version must be dotted numeric, got ~S."
                               require-version)))
      (when (< (compare-versions (runtime-capability-contract-version definition)
                                 require-version)
               0)
        (error 'invalid-runtime-config
               :reason (format nil "Capability ~S contract ~A does not satisfy required ~A."
                               id (runtime-capability-contract-version definition)
                               require-version))))
    (if (%runtime-capability-value-supplied-p definition)
        (runtime-capability-value definition)
        (funcall (runtime-capability-factory definition) context))))

(defun install-runtime-capability-registry (context registry)
  "Install REGISTRY into CONTEXT and return REGISTRY."
  (check-type context <context>)
  (check-type registry <runtime-capability-registry>)
  (context-set context +runtime-capability-registry-context-key+ registry))

(defun context-runtime-capability-registry (context)
  "Return the <RUNTIME-CAPABILITY-REGISTRY> installed in CONTEXT, or NIL."
  (check-type context <context>)
  (let ((registry (context-get context +runtime-capability-registry-context-key+ nil)))
    (and (typep registry '<runtime-capability-registry>) registry)))

(defclass <runtime-capability-plugin> (<plugin>)
  ((capability-id :initarg :capability-id :reader runtime-capability-plugin-id)
   (capability-contract-version :initarg :capability-contract-version
                                :initform "1.0"
                                :reader runtime-capability-plugin-contract-version)
   (capability-factory :initarg :capability-factory
                       :reader runtime-capability-plugin-factory)
   (capability-replace :initarg :capability-replace :initform t
                       :reader runtime-capability-plugin-replace)
   (metadata :initarg :metadata :initform nil
             :reader runtime-capability-plugin-metadata)
   (registered-p :initform nil :accessor %runtime-capability-plugin-registered-p))
  (:documentation "Kernel plugin that registers a runtime capability provider while started."))

(defun make-runtime-capability-plugin (&key id name version capability-id
                                           (contract-version "1.0") factory
                                           (replace t) runtime-min-version
                                           runtime-max-version metadata)
  "Create a plugin that registers CAPABILITY-ID with FACTORY on start."
  (unless (and id (symbolp id))
    (error 'invalid-runtime-config
           :reason "Runtime capability plugin requires a non-nil symbol :ID."))
  (unless (and capability-id (symbolp capability-id))
    (error 'invalid-runtime-config
           :reason "Runtime capability plugin requires a non-nil symbol :CAPABILITY-ID."))
  (unless (functionp factory)
    (error 'invalid-runtime-config
           :reason "Runtime capability plugin requires a function :FACTORY."))
  (make-instance '<runtime-capability-plugin>
                 :id id
                 :name (or name (format nil "Runtime capability ~S" capability-id))
                 :version (or version "0.1.0")
                 :runtime-min-version runtime-min-version
                 :runtime-max-version runtime-max-version
                 :manifest-version 1
                 :config nil
                 :capability-id capability-id
                 :capability-contract-version contract-version
                 :capability-factory factory
                 :capability-replace replace
                 :metadata metadata))

(defmethod plugin-start ((plugin <runtime-capability-plugin>) context)
  (let ((registry (or (context-runtime-capability-registry context)
                      (error 'invalid-runtime-config
                             :reason "Runtime capability plugin requires a capability registry in context."))))
    (runtime-capability-register
     registry
     (runtime-capability-plugin-id plugin)
     :contract-version (runtime-capability-plugin-contract-version plugin)
     :factory (runtime-capability-plugin-factory plugin)
     :owner (plugin-id plugin)
     :replace (runtime-capability-plugin-replace plugin))
    (setf (%runtime-capability-plugin-registered-p plugin) t)
    plugin))

(defmethod plugin-stop ((plugin <runtime-capability-plugin>) context)
  (let ((registry (context-runtime-capability-registry context)))
    (when (and registry (%runtime-capability-plugin-registered-p plugin))
      (runtime-capability-unregister registry (runtime-capability-plugin-id plugin))
      (setf (%runtime-capability-plugin-registered-p plugin) nil)))
  plugin)

(defmethod plugin-health ((plugin <runtime-capability-plugin>) context)
  (let ((registry (context-runtime-capability-registry context)))
    (if (and registry (runtime-capability-find
                       registry (runtime-capability-plugin-id plugin)))
        :healthy
        :unhealthy)))

(defun register-default-runtime-capabilities (registry)
  "Register default runtime capability providers not already present in REGISTRY."
  (flet ((register-default (id factory &key (contract-version "1.0"))
           (unless (runtime-capability-find registry id)
             (runtime-capability-register registry id
                                          :contract-version contract-version
                                          :factory factory
                                          :owner :runtime-core))))
    (register-default
     :prompt-registry
     (lambda (context)
       (declare (ignore context))
       (make-prompt-section-registry)))
    (register-default
     :content-store
     (lambda (context)
       (let ((config (getf context :config)))
         (if (runtime-config-artifact-directory config)
             (make-file-content-store
              :directory (runtime-config-artifact-directory config))
             (make-memory-content-store)))))
    (register-default
     :attachment-store
     (lambda (context)
       (let ((config (getf context :config)))
         (make-attachment-store
          :directory (runtime-config-attachment-directory config)
          :max-files (runtime-config-attachment-max-files config)
          :max-image-bytes (runtime-config-attachment-max-image-bytes config)
          :max-file-bytes (runtime-config-attachment-max-file-bytes config)
          :max-total-bytes (runtime-config-attachment-max-total-bytes config)))))
    (register-default
     :security-manager
     (lambda (context)
       (or (getf context :security-manager)
           (default-security-manager))))
    (register-default
     :execution-service
     (lambda (context)
       (getf context :execution-service)))
    (register-default
     :execution
     (lambda (context)
       (let ((config (getf context :config)))
         (or (getf context :execution)
             (make-advanced-execution
              :workspace-root (runtime-config-workspace-root config)
              :workspace-directory (runtime-config-workspace-directory config)
              :terminal-config (runtime-config-terminal config)
              :run-code-config (runtime-config-run-code config)
              :worktree-config (runtime-config-worktrees config)
              :browser-adapter (getf context :browser-adapter)
              :computer-use-adapter (getf context :computer-use-adapter)
              :execution-service (getf context :execution-service)
              :security-manager (getf context :security-manager))))))
    (register-default
     :tool-registry
     (lambda (context)
       (declare (ignore context))
       (make-tool-registry)))
    (register-default
     :tool-executor
     (lambda (context)
       (let ((config (getf context :config)))
         (make-tool-executor
          :approval-hook (getf context :approval-hook)
          :question-hook (getf context :question-hook)
          :approval-policy (runtime-config-approval-policy config)
          :security-manager (getf context :security-manager)
          :execution-service (getf context :execution-service)
          :sandbox-policy
          (make-sandbox-policy
           :mode (runtime-config-sandbox-mode config)
           :workspace-roots (list (runtime-config-workspace-root config))
           :additional-roots (runtime-config-additional-roots config)
           :allow-network-p (runtime-config-allow-network-p config))))))
    (register-default
     :model-gateway
     (lambda (context)
       (make-model-gateway :name "runtime-model-gateway"
                           :context (getf context :context))))
    (register-default
     :agent-manager
     (lambda (context)
       (let ((config (getf context :config)))
         (make-agent-manager
          :runtime-id (or (getf context :runtime-id)
                          (runtime-config-id config))
          :persistence-service (getf context :persistence-service)))))
    registry))
