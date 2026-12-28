(in-package #:ailh-execution-core)

;;; Execution backend registry (separated from the execution service)

(defclass execution-backend-registry ()
  ((backends :initform nil
             :accessor %execution-backend-registry-backends)
   (lock :initform (make-lock :name "execution-backend-registry")
         :reader %execution-backend-registry-lock)
   (metadata :initarg :metadata
             :initform nil
             :reader execution-backend-registry-metadata))
  (:documentation "Scope-aware registry of EXECUTION-BACKEND descriptors keyed by backend id.

Execution Service selects backends from this registry; provider plugins
register backend instances and remove/restore them on stop/rollback. The
registry holds backend declarations only and never evaluates authorization or
governance policy."))

(defmethod initialize-instance :after ((registry execution-backend-registry) &key)
  (unless (or (null (execution-backend-registry-metadata registry))
              (%proper-plist-p (execution-backend-registry-metadata registry)))
    (%execution-invalid-backend
     "Execution backend registry metadata must be NIL or a property list.")))

(defun make-execution-backend-registry (&key backends metadata)
  "Create a validated EXECUTION-BACKEND-REGISTRY."
  (when backends
    (unless (listp backends)
      (%execution-invalid-backend "Execution backend registry backends must be a list."))
    (dolist (backend backends)
      (unless (typep backend 'execution-backend)
        (%execution-invalid-backend
         (format nil "Expected an EXECUTION-BACKEND, got ~S." backend)))))
  (let ((registry (make-instance 'execution-backend-registry :metadata metadata)))
    (dolist (backend backends)
      (execution-backend-registry-register registry backend))
    registry))

(defun execution-backend-registry-register (registry backend &key replace)
  "Register BACKEND in REGISTRY and return BACKEND.

Duplicate backend ids signal INVALID-EXECUTION-BACKEND unless REPLACE is true."
  (check-type registry execution-backend-registry)
  (check-type backend execution-backend)
  (with-lock ((%execution-backend-registry-lock registry))
    (let* ((id (execution-backend-id backend))
           (existing (find id (%execution-backend-registry-backends registry)
                           :key #'execution-backend-id :test #'equal)))
      (when (and existing (not replace))
        (%execution-invalid-backend
         (format nil "Execution backend ~S is already registered." id)))
      (if existing
          (setf (%execution-backend-registry-backends registry)
                (mapcar (lambda (candidate)
                          (if (equal (execution-backend-id candidate) id)
                              backend
                              candidate))
                        (%execution-backend-registry-backends registry)))
          (setf (%execution-backend-registry-backends registry)
                (append (%execution-backend-registry-backends registry)
                        (list backend)))))
    backend))

(defun execution-backend-registry-unregister (registry backend-id)
  "Remove BACKEND-ID from REGISTRY and return true when removed."
  (check-type registry execution-backend-registry)
  (with-lock ((%execution-backend-registry-lock registry))
    (let ((before (length (%execution-backend-registry-backends registry))))
      (setf (%execution-backend-registry-backends registry)
            (remove backend-id (%execution-backend-registry-backends registry)
                    :key #'execution-backend-id :test #'equal))
      (< (length (%execution-backend-registry-backends registry)) before))))

(defun execution-backend-registry-find (registry backend-id)
  "Return BACKEND-ID's backend in REGISTRY, or NIL."
  (check-type registry execution-backend-registry)
  (with-lock ((%execution-backend-registry-lock registry))
    (find backend-id (%execution-backend-registry-backends registry)
          :key #'execution-backend-id :test #'equal)))

(defun execution-backend-registry-backends (registry)
  "Return a snapshot list of backends registered in REGISTRY."
  (check-type registry execution-backend-registry)
  (with-lock ((%execution-backend-registry-lock registry))
    (copy-list (%execution-backend-registry-backends registry))))

(defun execution-backend-registry-health (registry)
  "Return a plist summarizing REGISTRY and its backend health entries."
  (check-type registry execution-backend-registry)
  (let ((entries (mapcar #'backend-health
                         (execution-backend-registry-backends registry))))
    (list :backend-count (length entries)
          :backends entries
          :healthy-p (every (lambda (entry) (not (null (getf entry :healthy))))
                            entries))))

(defun execution-backend-registry-data (registry)
  "Return a safe plist summary of REGISTRY."
  (check-type registry execution-backend-registry)
  (let ((entries (mapcar (lambda (backend)
                           (list :id (execution-backend-id backend)
                                 :name (execution-backend-name backend)
                                 :status (execution-backend-status backend)
                                 :operations
                                 (getf (backend-capability-descriptor backend)
                                       :operations)
                                 :isolation-level
                                 (backend-declared-isolation-level backend)))
                         (execution-backend-registry-backends registry))))
    (list :backends entries
          :backend-count (length entries)
          :metadata (copy-tree (execution-backend-registry-metadata registry)))))

(defgeneric execution-backend-initialize (backend &optional runtime)
  (:documentation "Initialize BACKEND within RUNTIME without starting it."))

(defmethod execution-backend-initialize ((backend execution-backend) &optional runtime)
  (declare (ignore runtime))
  (initialize-backend backend))

(defgeneric execution-backend-start (backend)
  (:documentation "Start BACKEND after initialization."))

(defmethod execution-backend-start ((backend execution-backend))
  (start-backend backend))

(defgeneric execution-backend-stop (backend)
  (:documentation "Stop BACKEND gracefully."))

(defmethod execution-backend-stop ((backend execution-backend))
  (stop-backend backend))

(defgeneric execution-backend-dispose (backend)
  (:documentation "Stop and permanently dispose BACKEND resources."))

(defmethod execution-backend-dispose ((backend execution-backend))
  (dispose-backend backend))

(defgeneric execution-backend-health (backend)
  (:documentation "Return a health/status plist for BACKEND."))

(defmethod execution-backend-health ((backend execution-backend))
  (backend-health backend))

(defgeneric execution-backend-execute (backend request isolation-session)
  (:documentation "Execute REQUEST on BACKEND within ISOLATION-SESSION.

Execution Service is the only authorized caller. The default method attaches
the isolation session to the request and preserves the legacy EXECUTE
contract, which enforces the allowed security decision, profile, operation
support, and running-state checks."))

(defmethod execution-backend-execute ((backend execution-backend) request
                                      isolation-session)
  (execute backend
           (execution-request-with-isolation-session
            request isolation-session)))

(defgeneric execution-backend-cancel (backend execution-id &key reason)
  (:documentation "Request cancellation of an in-flight execution."))

(defmethod execution-backend-cancel ((backend execution-backend) execution-id
                                     &key reason)
  (cancel-execution backend execution-id :reason reason))

(defgeneric execution-backend-terminate (backend execution-id &key reason)
  (:documentation "Forcefully terminate an execution."))

(defmethod execution-backend-terminate ((backend execution-backend) execution-id
                                        &key reason)
  (terminate-execution backend execution-id :reason reason))

(defgeneric execution-backend-collect-output (backend execution-id &key stream)
  (:documentation "Collect bounded output produced by an execution."))

(defmethod execution-backend-collect-output ((backend execution-backend)
                                             execution-id &key stream)
  (collect-execution-output backend execution-id :stream stream))

(defgeneric execution-backend-cleanup (backend execution-id)
  (:documentation "Release resources associated with an execution."))

(defmethod execution-backend-cleanup ((backend execution-backend) execution-id)
  (cleanup-execution backend execution-id))
