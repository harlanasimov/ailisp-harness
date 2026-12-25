(in-package #:ailh-tools)

;;; Optional tool approval and question provider plugins

(defparameter +tool-approval-provider-service-contract-version+ "1.0"
  "Contract version for the optional :TOOL-APPROVAL-PROVIDER service.")

(defparameter +question-provider-service-contract-version+ "1.0"
  "Contract version for the optional :QUESTION-PROVIDER service.")

(defclass fail-closed-question-provider (question-hook)
  ()
  (:documentation "Question hook that fails closed with TOOL-QUESTION-ERROR."))

(defmethod request-user-question ((provider fail-closed-question-provider) request)
  (declare (ignore provider))
  (error 'tool-question-error
         :tool-id (let ((tool-call (question-request-tool-call request)))
                    (and tool-call (tool-call-name tool-call)))
         :reason "No user question provider is configured."))

(defun make-fail-closed-question-provider ()
  "Create a fail-closed QUESTION-HOOK provider."
  (make-instance 'fail-closed-question-provider))

(defun %context-provider-resolution (context service-id type description)
  "Return PROVIDER and SCOPED-P for SERVICE-ID resolved through CONTEXT."
  (when context
    (check-type context context)
    (let* ((registry (context-service-registry context))
           (definition (and registry
                            (service-registry-find registry service-id))))
      (when definition
        (let* ((parent (and registry (service-registry-parent registry)))
               (parent-definition
                 (and parent (service-registry-find parent service-id)))
               (scoped-p (and parent
                              (not (eq definition parent-definition))))
               (provider (context-resolve-service context service-id)))
          (unless (typep provider type)
            (error 'invalid-tool-pipeline
                   :reason (format nil "Service ~S must provide a ~A, got ~S."
                                   service-id description provider)))
          (values provider scoped-p))))))

(defun context-tool-approval-provider (context)
  "Return the optional :TOOL-APPROVAL-PROVIDER approval hook for CONTEXT, or NIL."
  (multiple-value-bind (provider scoped-p)
      (%context-provider-resolution context :tool-approval-provider
                                    'approval-hook "APPROVAL-HOOK")
    (declare (ignore scoped-p))
    provider))

(defun context-question-provider (context)
  "Return the optional :QUESTION-PROVIDER question hook for CONTEXT, or NIL."
  (multiple-value-bind (provider scoped-p)
      (%context-provider-resolution context :question-provider
                                    'question-hook "QUESTION-HOOK")
    (declare (ignore scoped-p))
    provider))

;;; Provider plugins

(defclass tool-hook-provider-plugin (plugin)
  ((service-contract-id :initarg :service-contract-id
                        :reader tool-hook-provider-plugin-service-contract-id)
   (contract-version :initarg :contract-version
                     :reader tool-hook-provider-plugin-contract-version)
   (provider :initarg :provider :initform nil
             :accessor tool-hook-provider-plugin-provider)
   (active-p :initform nil
             :accessor tool-hook-provider-plugin-active-p))
  (:documentation "Base plugin publishing one optional tool interaction provider hook.

Subclasses publish a fail-closed default PROVIDER or an explicitly supplied
hook under their provider service contract. Scoped context overrides may
publish their own provider values without mutating shared tool executors."))

(defgeneric %tool-hook-provider-plugin-default-provider (plugin)
  (:documentation "Build the default fail-closed provider for PLUGIN."))

(defgeneric %tool-hook-provider-plugin-validate-provider (plugin provider)
  (:documentation "Validate PROVIDER for PLUGIN or signal INVALID-TOOL-PIPELINE."))

(defmethod plugin-initialize ((plugin tool-hook-provider-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin tool-hook-provider-plugin) context)
  (let* ((contract-id (tool-hook-provider-plugin-service-contract-id plugin))
         (provider (or (tool-hook-provider-plugin-provider plugin)
                       (%tool-hook-provider-plugin-default-provider plugin))))
    (%tool-hook-provider-plugin-validate-provider plugin provider)
    (setf (tool-hook-provider-plugin-provider plugin) provider)
    (plugin-provide-service contract-id
                            :value provider
                            :scope :singleton
                            :contract-version
                            (tool-hook-provider-plugin-contract-version plugin))
    (setf (tool-hook-provider-plugin-active-p plugin) t)
    (diagnostics-emit context :info
                      (format nil "Tool provider plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id contract-id
                                  :provider-type (type-of provider)))
    plugin))

(defmethod plugin-stop ((plugin tool-hook-provider-plugin) context)
  (when (tool-hook-provider-plugin-active-p plugin)
    (diagnostics-emit context :info
                      (format nil "Tool provider plugin ~S stopped."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id
                                  (tool-hook-provider-plugin-service-contract-id
                                   plugin)))
    (setf (tool-hook-provider-plugin-active-p plugin) nil))
  plugin)

(defmethod plugin-dispose ((plugin tool-hook-provider-plugin) context)
  (declare (ignore context))
  (setf (tool-hook-provider-plugin-active-p plugin) nil
        (tool-hook-provider-plugin-provider plugin) nil)
  plugin)

(defmethod plugin-health ((plugin tool-hook-provider-plugin) context)
  (let ((provider (tool-hook-provider-plugin-provider plugin)))
    (if (and (tool-hook-provider-plugin-active-p plugin)
             provider
             (handler-case
                 (eq (context-resolve-service
                      context
                      (tool-hook-provider-plugin-service-contract-id plugin))
                     provider)
               (error () nil)))
        :healthy
        :degraded)))

(defclass tool-approval-provider-plugin (tool-hook-provider-plugin)
  ()
  (:documentation "Optional tool approval provider plugin."))

(defclass question-provider-plugin (tool-hook-provider-plugin)
  ()
  (:documentation "Optional question provider plugin."))

(defmethod %tool-hook-provider-plugin-default-provider
    ((plugin tool-approval-provider-plugin))
  (declare (ignore plugin))
  (make-instance 'deny-all-approver))

(defmethod %tool-hook-provider-plugin-default-provider
    ((plugin question-provider-plugin))
  (declare (ignore plugin))
  (make-fail-closed-question-provider))

(defmethod %tool-hook-provider-plugin-validate-provider
    ((plugin tool-approval-provider-plugin) provider)
  (declare (ignore plugin))
  (unless (typep provider 'approval-hook)
    (error 'invalid-tool-pipeline
           :reason (format nil "Tool approval provider must be an APPROVAL-HOOK, got ~S."
                           provider)))
  provider)

(defmethod %tool-hook-provider-plugin-validate-provider
    ((plugin question-provider-plugin) provider)
  (declare (ignore plugin))
  (unless (typep provider 'question-hook)
    (error 'invalid-tool-pipeline
           :reason (format nil "Question provider must be a QUESTION-HOOK, got ~S."
                           provider)))
  provider)

(defun %make-tool-hook-provider-plugin
    (class id name contract-id contract-version version provider)
  (make-instance class
                 :id id
                 :name name
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :service-contract-id contract-id
                 :contract-version contract-version
                 :provider provider
                 :service-contracts
                 (list (list :id contract-id :version contract-version))))

(defun make-tool-approval-provider-plugin
    (&key (id :provider/tool-approval-provider)
          (version +ailisp-harness-version+)
          provider)
  "Create the optional tool approval provider plugin.

PROVIDER may be NIL (fail-closed deny-all default), an APPROVAL-HOOK, or a
function designator normalized to an APPROVAL-HOOK."
  (%make-tool-hook-provider-plugin
   'tool-approval-provider-plugin
   id "Tool approval provider plugin"
   :tool-approval-provider
   +tool-approval-provider-service-contract-version+
   version
   (or (%normalize-approval-hook provider)
       (make-instance 'deny-all-approver))))

(defun make-question-provider-plugin
    (&key (id :provider/question-provider)
          (version +ailisp-harness-version+)
          provider)
  "Create the optional question provider plugin.

PROVIDER may be NIL (fail-closed question-unavailable default), a QUESTION-HOOK,
or a function designator normalized to a QUESTION-HOOK."
  (%make-tool-hook-provider-plugin
   'question-provider-plugin
   id "Question provider plugin"
   :question-provider
   +question-provider-service-contract-version+
   version
   (if provider
       (%normalize-question-hook provider)
       (make-fail-closed-question-provider))))
