(in-package #:ailh-orchestration)

;;; Named subagent providers and provider registry

(defclass subagent-provider ()
  ((id :initarg :id
       :reader subagent-provider-id)
   (fork-p :initarg :fork-p
           :initform nil
           :reader subagent-provider-fork-p))
  (:documentation "Base adapter for named subagent providers (local or external)."))

(defclass local-subagent-provider (subagent-provider)
  ()
  (:documentation "Local in-process subagent provider using the harness agent runtime."))

(defun make-local-subagent-provider (&key (id :local) (fork-p nil))
  "Create a local subagent provider named ID; FORK-P enables session fork history."
  (unless (and id (symbolp id))
    (error 'invalid-subagent-provider
           :reason (format nil "Provider id must be a non-nil symbol, got ~S." id)))
  (make-instance 'local-subagent-provider :id id :fork-p fork-p))

(defgeneric subagent-provider-open-session (provider manager handle)
  (:documentation "Prepare durable child session state for HANDLE; return a write handle or NIL."))

(defgeneric subagent-provider-run (provider manager handle)
  (:documentation "Execute HANDLE's subagent using PROVIDER and return SUBAGENT-RUN-RESULT."))

(defmethod subagent-provider-open-session ((provider subagent-provider) manager handle)
  (declare (ignore provider manager handle))
  nil)

(defmethod subagent-provider-run ((provider subagent-provider) manager handle)
  (declare (ignore manager handle))
  (error 'invalid-subagent-execution
         :reason (format nil "Subagent provider ~S does not implement SUBAGENT-PROVIDER-RUN."
                         (subagent-provider-id provider))))

(defclass subagent-provider-registry ()
  ((providers :initform (make-hash-table :test #'eq))
   (order :initform '()))
  (:documentation "Named registry of subagent providers."))

(defun make-subagent-provider-registry (&key providers)
  "Create a provider registry, optionally registering PROVIDERS in order."
  (check-type providers list)
  (let ((registry (make-instance 'subagent-provider-registry)))
    (dolist (provider providers registry)
      (subagent-provider-register registry provider))))

(defun subagent-provider-register (registry provider)
  "Register PROVIDER by id and return PROVIDER."
  (check-type registry subagent-provider-registry)
  (check-type provider subagent-provider)
  (let ((id (subagent-provider-id provider)))
    (unless (and id (symbolp id))
      (error 'invalid-subagent-provider
             :reason (format nil "Provider id must be a non-nil symbol, got ~S." id)))
    (when (nth-value 1 (gethash id (slot-value registry 'providers)))
      (error 'duplicate-subagent-provider :provider-id id))
    (setf (gethash id (slot-value registry 'providers)) provider)
    (setf (slot-value registry 'order)
          (append (slot-value registry 'order) (list id)))
    provider))

(defun subagent-provider-find (registry provider-id)
  "Return provider PROVIDER-ID, or NIL."
  (check-type registry subagent-provider-registry)
  (gethash provider-id (slot-value registry 'providers)))

(defun subagent-provider-ids (registry)
  "Return registered provider ids in registration order."
  (check-type registry subagent-provider-registry)
  (copy-list (slot-value registry 'order)))
