(in-package #:ailh-execution-core)

(defclass execution-backend ()
  ((id :initarg :id
       :reader execution-backend-id)
   (name :initarg :name
         :initform nil
         :reader execution-backend-name)
   (capabilities :initarg :capabilities
                 :initform nil
                 :reader execution-backend-capabilities)
   (status :initarg :status
           :initform :stopped
           :accessor %execution-backend-lifecycle-status)
   (configuration :initarg :configuration
                  :initform nil
                  :reader execution-backend-configuration)
   (initialized-p :initform nil
                  :accessor execution-backend-initialized-p))
  (:documentation "Base class for unified execution backends.

Backends declare capabilities and execute requests only after lifecycle startup
and an allowed security decision are present. RFC-0023/RFC-0024 extension seam:
backends are execution mechanics only and must not evaluate identity,
authorization, trust, or governance policy; future policy logic belongs in
AILH-SECURITY and its owner-domain hooks."))

(defgeneric execution-backend-status (backend &optional execution-id)
  (:documentation "Return BACKEND's lifecycle status when EXECUTION-ID is NIL, or EXECUTION-ID's execution status when supplied."))

(defmethod execution-backend-status ((backend execution-backend) &optional execution-id)
  (if execution-id
      (execution-status backend execution-id)
      (%execution-backend-lifecycle-status backend)))

(defgeneric (setf execution-backend-status) (value backend)
  (:documentation "Set BACKEND's lifecycle status."))

(defmethod (setf execution-backend-status) (value (backend execution-backend))
  (setf (%execution-backend-lifecycle-status backend) value))

(defmethod initialize-instance :after ((backend execution-backend) &key)
  (unless (%valid-id-p (execution-backend-id backend))
    (%execution-invalid-backend "Execution backend id must be a keyword, symbol, or non-empty string."))
  (let ((name (execution-backend-name backend)))
    (unless (or (null name) (stringp name))
      (%execution-invalid-backend "Execution backend name must be NIL or a string.")))
  (unless (or (null (execution-backend-capabilities backend))
              (listp (execution-backend-capabilities backend)))
    (%execution-invalid-backend "Execution backend capabilities must be NIL or a list."))
  (unless (member (execution-backend-status backend)
                  '(:stopped :starting :running :stopping :disposed :unavailable)
                  :test #'eq)
    (%execution-invalid-backend
     (format nil "Execution backend status is invalid: ~S."
             (execution-backend-status backend))))
  (unless (or (null (execution-backend-configuration backend))
              (%proper-plist-p (execution-backend-configuration backend)))
    (%execution-invalid-backend "Execution backend configuration must be NIL or a property list."))
  (unless (member (execution-backend-initialized-p backend) '(t nil) :test #'eq)
    (%execution-invalid-backend "Execution backend initialized flag must be T or NIL.")))

(defgeneric backend-available-p (backend)
  (:documentation "Return true when BACKEND is not permanently unavailable or disposed."))

(defmethod backend-available-p ((backend execution-backend))
  (member (execution-backend-status backend) '(:stopped :starting :running) :test #'eq))

(defun %backend-declared-operations (backend)
  (let ((capabilities (execution-backend-capabilities backend)))
    (cond
      ((null capabilities) nil)
      ((and (listp capabilities) (keywordp (first capabilities))
            (not (null (rest capabilities))))
       (getf capabilities :operations))
      (t capabilities))))

(defgeneric backend-supports-operation-p (backend operation)
  (:documentation "Return true when BACKEND declares support for OPERATION."))

(defmethod backend-supports-operation-p ((backend execution-backend) operation)
  (let ((operations (%backend-declared-operations backend)))
    (or (eq operations :all)
        (and (listp operations) (member operation operations :test #'eq)))))

(defgeneric initialize-backend (backend)
  (:documentation "Initialize BACKEND resources without starting it."))

(defmethod initialize-backend ((backend execution-backend))
  (when (eq (execution-backend-status backend) :disposed)
    (error 'execution-backend-unavailable
           :backend-id (execution-backend-id backend)
           :reason "Backend is disposed."))
  (setf (execution-backend-initialized-p backend) t)
  backend)

(defgeneric start-backend (backend)
  (:documentation "Start BACKEND after initialization."))

(defmethod start-backend ((backend execution-backend))
  (when (eq (execution-backend-status backend) :disposed)
    (error 'execution-backend-unavailable
           :backend-id (execution-backend-id backend)
           :reason "Backend is disposed."))
  (unless (execution-backend-initialized-p backend)
    (initialize-backend backend))
  (setf (execution-backend-status backend) :running)
  backend)

(defgeneric stop-backend (backend)
  (:documentation "Stop BACKEND gracefully."))

(defmethod stop-backend ((backend execution-backend))
  (let ((status (execution-backend-status backend)))
    (cond
      ((eq status :disposed) backend)
      ((member status '(:running :starting) :test #'eq)
       (setf (execution-backend-status backend) :stopping)
       (setf (execution-backend-status backend) :stopped))
      (t (setf (execution-backend-status backend) :stopped)))
    backend))

(defgeneric dispose-backend (backend)
  (:documentation "Stop and permanently dispose BACKEND resources."))

(defmethod dispose-backend ((backend execution-backend))
  (unless (eq (execution-backend-status backend) :disposed)
    (when (member (execution-backend-status backend) '(:running :starting) :test #'eq)
      (stop-backend backend))
    (setf (execution-backend-status backend) :disposed
          (execution-backend-initialized-p backend) nil))
  backend)

(defun ensure-backend-started (backend)
  "Initialize and start BACKEND when needed, returning BACKEND."
  (check-type backend execution-backend)
  (when (eq (execution-backend-status backend) :disposed)
    (error 'execution-backend-unavailable
           :backend-id (execution-backend-id backend)
           :reason "Backend is disposed."))
  (when (eq (execution-backend-status backend) :unavailable)
    (error 'execution-backend-unavailable
           :backend-id (execution-backend-id backend)
           :reason "Backend is marked unavailable."))
  (unless (execution-backend-initialized-p backend)
    (initialize-backend backend))
  (unless (eq (execution-backend-status backend) :running)
    (start-backend backend))
  backend)

(defgeneric backend-health (backend)
  (:documentation "Return a plist describing BACKEND health and status."))

(defmethod backend-health ((backend execution-backend))
  (list :backend-id (execution-backend-id backend)
        :name (execution-backend-name backend)
        :status (execution-backend-status backend)
        :available (backend-available-p backend)
        :initialized-p (execution-backend-initialized-p backend)
        :healthy (and (not (eq (execution-backend-status backend) :disposed))
                      (not (eq (execution-backend-status backend) :unavailable)))
        :operations (%backend-declared-operations backend)))

(defgeneric backend-capability-descriptor (backend)
  (:documentation "Return a declarative capability plist for BACKEND."))

(defmethod backend-capability-descriptor ((backend execution-backend))
  (list :id (execution-backend-id backend)
        :name (execution-backend-name backend)
        :operations (%backend-declared-operations backend)
        :capabilities (copy-tree (execution-backend-capabilities backend))
        :configuration (copy-tree (execution-backend-configuration backend))))

(defgeneric execute (backend request)
  (:documentation "Execute REQUEST on BACKEND.

The :AROUND method enforces that REQUEST carries an allowed security decision,
is permitted by its execution profile, targets an operation the backend
supports, and that the backend is running. Capability declarations never grant
authorization. Backends and execution adapters are not extension points for
RFC-0023 identity/trust or RFC-0024 governance/oversight; they enforce the
validated decision/profile/isolation constraints supplied by the caller."))

(defmethod execute ((backend execution-backend) request)
  (error 'unsupported-execution-operation
         :operation (execution-request-operation request)
         :backend-id (execution-backend-id backend)))

(defgeneric cancel-execution (backend execution-id &key reason)
  (:documentation "Request cancellation of an in-flight execution."))

(defgeneric execution-status (backend execution-id)
  (:documentation "Return current status of an execution."))

(defgeneric terminate-execution (backend execution-id &key reason)
  (:documentation "Forcefully terminate an execution."))

(defgeneric collect-execution-output (backend execution-id &key stream)
  (:documentation "Collect output produced by an execution."))

(defgeneric cleanup-execution (backend execution-id)
  (:documentation "Release resources associated with a completed execution."))

(defmethod cancel-execution ((backend execution-backend) execution-id &key reason)
  (declare (ignore execution-id reason))
  (error 'unsupported-execution-operation
         :operation :cancel-execution
         :backend-id (execution-backend-id backend)
         :reason "Backend does not implement cancel-execution."))

(defmethod execution-status ((backend execution-backend) execution-id)
  (declare (ignore execution-id))
  (error 'unsupported-execution-operation
         :operation :execution-status
         :backend-id (execution-backend-id backend)
         :reason "Backend does not implement execution-status."))

(defmethod terminate-execution ((backend execution-backend) execution-id &key reason)
  (declare (ignore execution-id reason))
  (error 'unsupported-execution-operation
         :operation :terminate-execution
         :backend-id (execution-backend-id backend)
         :reason "Backend does not implement terminate-execution."))

(defmethod collect-execution-output ((backend execution-backend) execution-id &key stream)
  (declare (ignore execution-id stream))
  (error 'unsupported-execution-operation
         :operation :collect-execution-output
         :backend-id (execution-backend-id backend)
         :reason "Backend does not implement collect-execution-output."))

(defmethod cleanup-execution ((backend execution-backend) execution-id)
  (declare (ignore execution-id))
  (error 'unsupported-execution-operation
         :operation :cleanup-execution
         :backend-id (execution-backend-id backend)
         :reason "Backend does not implement cleanup-execution."))

(defmethod execute :around ((backend execution-backend) request)
  (unless (typep request 'execution-request)
    (error 'invalid-execution-request
           :reason "EXECUTE requires an EXECUTION-REQUEST."))
  (let* ((decision (execution-request-security-decision request))
         (operation (execution-request-operation request))
         (profile (execution-request-profile request)))
    (unless decision
      (error 'execution-security-denied
             :reason "Execution request has no security policy decision."
             :decision nil))
    (unless (policy-decision-allowed-p decision)
      (error 'execution-security-denied
             :reason (or (policy-decision-reason decision)
                         "Security policy did not allow execution.")
             :decision decision))
    (unless (execution-profile-allows-operation-p profile operation)
      (error 'execution-profile-denied
             :profile-id (execution-profile-id profile)
             :operation operation
             :reason "Operation is not permitted by execution profile."))
    (unless (backend-supports-operation-p backend operation)
      (error 'unsupported-execution-operation
             :operation operation
             :backend-id (execution-backend-id backend)
             :reason "Backend does not declare this operation."))
    (let ((status (execution-backend-status backend)))
      (unless (eq status :running)
        (error 'execution-backend-unavailable
               :backend-id (execution-backend-id backend)
               :reason (format nil "Backend is not running (status ~S)." status))))
    (unless (backend-available-p backend)
      (error 'execution-backend-unavailable
             :backend-id (execution-backend-id backend)
             :reason "Backend reports itself unavailable."))
    (call-next-method)))

;;; Function-backed backend adapter

(defclass function-execution-backend (execution-backend)
  ((operations :initarg :operations
               :initform :all
               :reader function-execution-backend-operations)
   (handler :initarg :handler
            :reader %function-execution-backend-handler)
   (availability-function :initarg :availability-function
                          :initform nil
                          :reader %function-execution-backend-availability-function)
   (health-function :initarg :health-function
                    :initform nil
                    :reader %function-execution-backend-health-function)
   (lifecycle-functions :initarg :lifecycle-functions
                        :initform nil
                        :reader %function-execution-backend-lifecycle-functions))
  (:documentation "Adapter exposing ordinary functions as an EXECUTION-BACKEND."))

(defmethod initialize-instance :after ((backend function-execution-backend) &key)
  (let ((operations (function-execution-backend-operations backend)))
    (unless (or (eq operations :all)
                (and (listp operations)
                     (every (lambda (operation)
                              (and (symbolp operation) operation))
                            operations)))
      (%execution-invalid-backend
       "Function execution backend operations must be :ALL or a list of non-nil symbols.")))
  (unless (functionp (%function-execution-backend-handler backend))
    (%execution-invalid-backend "Function execution backend requires a function :HANDLER."))
  (dolist (accessor (list #'%function-execution-backend-availability-function
                          #'%function-execution-backend-health-function))
    (let ((value (funcall accessor backend)))
      (unless (or (null value) (functionp value))
        (%execution-invalid-backend
         "Function execution backend hooks must be NIL or functions."))))
  (let ((lifecycle (%function-execution-backend-lifecycle-functions backend)))
    (unless (or (null lifecycle) (%proper-plist-p lifecycle))
      (%execution-invalid-backend
       "Function execution backend lifecycle hooks must be NIL or a property list."))
    (loop for (key value) on lifecycle by #'cddr
          unless (and (member key '(:cancel :status :terminate :collect :cleanup
                                    :initialize :start :stop :dispose)
                              :test #'eq)
                      (or (null value) (functionp value)))
            do (%execution-invalid-backend
                (format nil "Invalid function backend lifecycle hook ~S." key)))))

(defun make-function-execution-backend (&key id name operations handler
                                             availability-function health-function
                                             capabilities configuration
                                             cancel-function status-function
                                             terminate-function collect-function
                                             cleanup-function
                                             (initialize-function nil)
                                             (start-function nil)
                                             (stop-function nil)
                                             (dispose-function nil))
  "Create a function-backed EXECUTION-BACKEND.

HANDLER is called as (LAMBDA (BACKEND REQUEST) ...) and may return an
EXECUTION-RESULT, a result plist, or any value (wrapped as a completed result).
Optional lifecycle functions are called as (LAMBDA (BACKEND) ...)."
  (unless (or (null initialize-function) (functionp initialize-function))
    (%execution-invalid-backend "Initialize function must be NIL or a function."))
  (unless (or (null start-function) (functionp start-function))
    (%execution-invalid-backend "Start function must be NIL or a function."))
  (unless (or (null stop-function) (functionp stop-function))
    (%execution-invalid-backend "Stop function must be NIL or a function."))
  (unless (or (null dispose-function) (functionp dispose-function))
    (%execution-invalid-backend "Dispose function must be NIL or a function."))
  (let ((lifecycle (list :cancel cancel-function
                         :status status-function
                         :terminate terminate-function
                         :collect collect-function
                         :cleanup cleanup-function
                         :initialize initialize-function
                         :start start-function
                         :stop stop-function
                         :dispose dispose-function)))
    (make-instance 'function-execution-backend
                   :id id
                   :name name
                   :operations operations
                   :handler handler
                   :availability-function availability-function
                   :health-function health-function
                   :lifecycle-functions
                   (loop for (key value) on lifecycle by #'cddr
                         when value append (list key value))
                   :capabilities (or capabilities (list :operations operations))
                   :configuration configuration)))

(defmethod backend-supports-operation-p ((backend function-execution-backend) operation)
  (let ((operations (function-execution-backend-operations backend)))
    (and (or (eq operations :all)
             (member operation operations :test #'eq))
         (call-next-method))))

(defmethod backend-available-p ((backend function-execution-backend))
  (and (call-next-method)
       (let ((availability (%function-execution-backend-availability-function backend)))
         (if availability
             (and (funcall availability backend) t)
             t))))

(defun %function-backend-lifecycle (backend key)
  (getf (%function-execution-backend-lifecycle-functions backend) key))

(defmethod initialize-backend ((backend function-execution-backend))
  (when (eq (execution-backend-status backend) :disposed)
    (error 'execution-backend-unavailable
           :backend-id (execution-backend-id backend)
           :reason "Backend is disposed."))
  (let ((hook (%function-backend-lifecycle backend :initialize)))
    (when hook (funcall hook backend)))
  (setf (execution-backend-initialized-p backend) t)
  backend)

(defmethod start-backend ((backend function-execution-backend))
  (when (eq (execution-backend-status backend) :disposed)
    (error 'execution-backend-unavailable
           :backend-id (execution-backend-id backend)
           :reason "Backend is disposed."))
  (unless (execution-backend-initialized-p backend)
    (initialize-backend backend))
  (let ((hook (%function-backend-lifecycle backend :start)))
    (when hook (funcall hook backend)))
  (setf (execution-backend-status backend) :running)
  backend)

(defmethod stop-backend ((backend function-execution-backend))
  (let ((status (execution-backend-status backend)))
    (cond
      ((eq status :disposed) backend)
      ((member status '(:running :starting) :test #'eq)
       (setf (execution-backend-status backend) :stopping)
       (let ((hook (%function-backend-lifecycle backend :stop)))
         (when hook (funcall hook backend)))
       (setf (execution-backend-status backend) :stopped))
      (t
       (let ((hook (%function-backend-lifecycle backend :stop)))
         (when hook (funcall hook backend)))
       (setf (execution-backend-status backend) :stopped)))
    backend))

(defmethod dispose-backend ((backend function-execution-backend))
  (unless (eq (execution-backend-status backend) :disposed)
    (when (member (execution-backend-status backend) '(:running :starting) :test #'eq)
      (stop-backend backend))
    (let ((hook (%function-backend-lifecycle backend :dispose)))
      (when hook (funcall hook backend)))
    (setf (execution-backend-status backend) :disposed
          (execution-backend-initialized-p backend) nil))
  backend)

(defmethod backend-health ((backend function-execution-backend))
  (let ((base (call-next-method))
        (hook (%function-execution-backend-health-function backend)))
    (if hook
        (append base (funcall hook backend))
        base)))

(defmethod execute ((backend function-execution-backend) request)
  (let* ((handler (%function-execution-backend-handler backend))
         (started (platform-monotonic-seconds))
         (value (funcall handler backend request))
         (completed (platform-monotonic-seconds))
         (duration (max 0 (- completed started)))
         (result (coerce-execution-result value request
                                          :backend-id (execution-backend-id backend))))
    (let* ((existing (execution-result-resource-usage result))
           (has-wall-clock-p
             (loop for (key nil) on existing by #'cddr
                   thereis (eq key :wall-clock-time)))
           (usage (if (or (null existing) (not has-wall-clock-p))
                      (append (list :wall-clock-time duration)
                              (copy-tree existing))
                      existing)))
      (copy-execution-result result
                             :started-at (or (execution-result-started-at result)
                                             started)
                             :completed-at (or (execution-result-completed-at result)
                                               completed)
                             :duration (or (execution-result-duration result)
                                           duration)
                             :resource-usage usage))))

(defmethod cancel-execution ((backend function-execution-backend) execution-id &key reason)
  (let ((hook (%function-backend-lifecycle backend :cancel)))
    (if hook
        (funcall hook backend execution-id :reason reason)
        (call-next-method))))

(defmethod execution-status ((backend function-execution-backend) execution-id)
  (let ((hook (%function-backend-lifecycle backend :status)))
    (if hook
        (funcall hook backend execution-id)
        (call-next-method))))

(defmethod terminate-execution ((backend function-execution-backend) execution-id &key reason)
  (let ((hook (%function-backend-lifecycle backend :terminate)))
    (if hook
        (funcall hook backend execution-id :reason reason)
        (call-next-method))))

(defmethod collect-execution-output ((backend function-execution-backend) execution-id &key stream)
  (let ((hook (%function-backend-lifecycle backend :collect)))
    (if hook
        (funcall hook backend execution-id :stream stream)
        (call-next-method))))

(defmethod cleanup-execution ((backend function-execution-backend) execution-id)
  (let ((hook (%function-backend-lifecycle backend :cleanup)))
    (if hook
        (funcall hook backend execution-id)
        (call-next-method))))
