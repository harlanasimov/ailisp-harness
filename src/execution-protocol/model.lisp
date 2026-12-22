(in-package #:lisp-harness.execution-protocol)

(defun %execution-invalid-request (reason)
  (error 'invalid-execution-request :reason reason))

(defun %execution-invalid-backend (reason)
  (error 'invalid-execution-backend :reason reason))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %valid-id-p (value)
  (or (keywordp value)
      (and (symbolp value) value)
      (and (stringp value) (plusp (length value)))))

(defclass <execution-request> ()
  ((id :initarg :id
       :initform nil
       :reader execution-request-id)
   (operation :initarg :operation
              :reader execution-request-operation)
   (backend-id :initarg :backend-id
               :initform nil
               :reader execution-request-backend-id)
   (profile :initarg :profile
            :initform nil
            :reader execution-request-profile)
   (parameters :initarg :parameters
               :initform nil
               :reader execution-request-parameters)
   (context :initarg :context
            :initform nil
            :reader execution-request-context)
   (tool-id :initarg :tool-id
            :initform nil
            :reader execution-request-tool-id)
   (tool-call-id :initarg :tool-call-id
                 :initform nil
                 :reader execution-request-tool-call-id)
   (principal :initarg :principal
              :initform nil
              :reader execution-request-principal)
   (capability-token :initarg :capability-token
                     :initform nil
                     :reader execution-request-capability-token)
   (timeout :initarg :timeout
            :initform nil
            :reader execution-request-timeout)
   (resource-limits :initarg :resource-limits
                    :initform nil
                    :reader execution-request-resource-limits)
   (cancellation-token :initarg :cancellation-token
                       :initform nil
                       :reader execution-request-cancellation-token)
   (metadata :initarg :metadata
             :initform nil
             :reader execution-request-metadata)
   (security-decision :initarg :security-decision
                      :initform nil
                      :accessor execution-request-security-decision))
  (:documentation "Request passed to an <EXECUTION-BACKEND>.

Every backend execution must carry an allowed <POLICY-DECISION>; requests built
directly by callers remain inert until evaluated by a security manager or
execution service."))

(defmethod initialize-instance :after ((request <execution-request>) &key)
  (unless (or (execution-request-id request)
              (setf (slot-value request 'id) (gensym "EXECUTION-REQUEST-")))
    (%execution-invalid-request "Execution request id could not be generated."))
  (unless (and (execution-request-operation request)
               (symbolp (execution-request-operation request)))
    (%execution-invalid-request "Execution request operation must be a non-nil symbol."))
  (let ((backend-id (execution-request-backend-id request)))
    (unless (or (null backend-id) (%valid-id-p backend-id))
      (%execution-invalid-request "Execution request backend-id must be NIL or a valid identifier.")))
  (let ((profile (execution-request-profile request)))
    (unless (or (null profile) (typep profile '<execution-profile>))
      (%execution-invalid-request "Execution request profile must be NIL or an <EXECUTION-PROFILE>.")))
  (unless (or (null (execution-request-parameters request))
              (%proper-plist-p (execution-request-parameters request)))
    (%execution-invalid-request "Execution request parameters must be NIL or a property list."))
  (let ((token (execution-request-capability-token request)))
    (unless (or (null token)
                (typep token '<capability>)
                (and (symbolp token) token)
                (%non-empty-string-p token))
      (%execution-invalid-request
       "Execution request capability-token must be NIL, a <CAPABILITY>, or a capability id.")))
  (let ((tool-id (execution-request-tool-id request)))
    (unless (or (null tool-id) (and (symbolp tool-id) tool-id))
      (%execution-invalid-request "Execution request tool-id must be NIL or a non-nil symbol.")))
  (let ((timeout (execution-request-timeout request)))
    (unless (or (null timeout)
                (and (realp timeout) (plusp timeout)))
      (%execution-invalid-request "Execution request timeout must be NIL or a positive real.")))
  (let ((limits (execution-request-resource-limits request)))
    (unless (or (null limits) (%proper-plist-p limits))
      (%execution-invalid-request "Execution request resource-limits must be NIL or a property list."))
    (loop for (key value) on limits by #'cddr
          do (unless (keywordp key)
               (%execution-invalid-request "Execution request resource-limit keys must be keywords."))
             (unless (and (realp value) (not (minusp value)))
               (%execution-invalid-request
                (format nil "Execution request resource-limit ~S must be a non-negative real, got ~S."
                        key value)))))
  (unless (or (null (execution-request-metadata request))
              (%proper-plist-p (execution-request-metadata request)))
    (%execution-invalid-request "Execution request metadata must be NIL or a property list."))
  (let ((decision (execution-request-security-decision request)))
    (unless (or (null decision) (typep decision '<policy-decision>))
      (%execution-invalid-request
       "Execution request security-decision must be NIL or a <POLICY-DECISION>."))))

(defun make-execution-request (&key id operation backend-id profile parameters context
                                    tool-id tool-call-id principal capability-token timeout
                                    resource-limits cancellation-token metadata
                                    security-decision)
  "Create a validated <EXECUTION-REQUEST>."
  (make-instance '<execution-request>
                 :id id
                 :operation operation
                 :backend-id backend-id
                 :profile profile
                 :parameters parameters
                 :context context
                 :tool-id tool-id
                 :tool-call-id tool-call-id
                 :principal principal
                 :capability-token capability-token
                 :timeout timeout
                 :resource-limits resource-limits
                 :cancellation-token cancellation-token
                 :metadata metadata
                 :security-decision security-decision))

(defun copy-execution-request (request &key profile metadata security-decision
                                                  resource-limits)
  "Return a copy of REQUEST, optionally replacing PROFILE, METADATA, decision, or limits."
  (check-type request <execution-request>)
  (make-execution-request
   :id (execution-request-id request)
   :operation (execution-request-operation request)
   :backend-id (execution-request-backend-id request)
   :profile (or profile (execution-request-profile request))
   :parameters (copy-tree (execution-request-parameters request))
   :context (execution-request-context request)
   :tool-id (execution-request-tool-id request)
   :tool-call-id (execution-request-tool-call-id request)
   :principal (execution-request-principal request)
   :capability-token (execution-request-capability-token request)
   :timeout (execution-request-timeout request)
   :resource-limits (if resource-limits
                        (copy-tree resource-limits)
                        (copy-tree (execution-request-resource-limits request)))
   :cancellation-token (execution-request-cancellation-token request)
   :metadata (if metadata
                 (copy-tree metadata)
                 (copy-tree (execution-request-metadata request)))
   :security-decision (or security-decision
                          (execution-request-security-decision request))))

(defun execution-request-data (request)
  "Return a safe plist representation of REQUEST."
  (check-type request <execution-request>)
  (list :id (execution-request-id request)
        :operation (execution-request-operation request)
        :backend-id (execution-request-backend-id request)
        :profile (let ((profile (execution-request-profile request)))
                   (and profile (execution-profile-id profile)))
        :parameters (copy-tree (execution-request-parameters request))
        :tool-id (execution-request-tool-id request)
        :tool-call-id (execution-request-tool-call-id request)
        :principal (let ((principal (execution-request-principal request)))
                     (and principal (security-principal-id principal)))
        :capability-token (let ((token (execution-request-capability-token request)))
                            (if (typep token '<capability>)
                                (capability-id token)
                                token))
        :timeout (execution-request-timeout request)
        :resource-limits (copy-tree (execution-request-resource-limits request))
        :metadata (copy-tree (execution-request-metadata request))
        :security-decision (let ((decision (execution-request-security-decision request)))
                             (and decision (policy-decision-data decision)))))

(defclass <execution-result> ()
  ((execution-id :initarg :execution-id
                 :initform nil
                 :reader execution-result-execution-id)
   (backend-id :initarg :backend-id
               :initform nil
               :reader execution-result-backend-id)
   (status :initarg :status
           :initform :completed
           :reader execution-result-status)
   (exit-code :initarg :exit-code
              :initform nil
              :reader execution-result-exit-code)
   (stdout :initarg :stdout
           :initform ""
           :reader execution-result-stdout)
   (stderr :initarg :stderr
           :initform ""
           :reader execution-result-stderr)
   (stdout-truncated-p :initarg :stdout-truncated-p
                       :initform nil
                       :reader execution-result-stdout-truncated-p)
   (stderr-truncated-p :initarg :stderr-truncated-p
                       :initform nil
                       :reader execution-result-stderr-truncated-p)
   (value :initarg :value
          :initform nil
          :reader execution-result-value)
   (condition :initarg :condition
              :initform nil
              :reader execution-result-condition)
   (started-at :initarg :started-at
               :initform nil
               :reader execution-result-started-at)
   (completed-at :initarg :completed-at
                 :initform nil
                 :reader execution-result-completed-at)
   (duration :initarg :duration
             :initform nil
             :reader execution-result-duration)
   (resource-usage :initarg :resource-usage
                   :initform nil
                   :reader execution-result-resource-usage)
   (metadata :initarg :metadata
             :initform nil
             :reader execution-result-metadata))
  (:documentation "Result returned by execution backends.

STATUS is one of :COMPLETED, :FAILED, :CANCELLED, :TIMED-OUT, :REJECTED,
:INDETERMINATE, or :RUNNING."))

(defmethod initialize-instance :after ((result <execution-result>) &key)
  (unless (member (execution-result-status result)
                  '(:completed :failed :cancelled :timed-out :rejected
                    :indeterminate :running)
                  :test #'eq)
    (%execution-invalid-request
     (format nil "Execution result status is invalid: ~S." (execution-result-status result))))
  (let ((exit-code (execution-result-exit-code result)))
    (unless (or (null exit-code) (integerp exit-code))
      (%execution-invalid-request "Execution result exit-code must be NIL or an integer.")))
  (dolist (accessor (list #'execution-result-stdout #'execution-result-stderr))
    (let ((value (funcall accessor result)))
      (unless (or (null value) (stringp value))
        (%execution-invalid-request "Execution result output streams must be NIL or strings."))))
  (dolist (accessor (list #'execution-result-stdout-truncated-p
                          #'execution-result-stderr-truncated-p))
    (unless (member (funcall accessor result) '(t nil) :test #'eq)
      (%execution-invalid-request "Execution result truncation flags must be T or NIL.")))
  (let ((started (execution-result-started-at result))
        (completed (execution-result-completed-at result))
        (duration (execution-result-duration result)))
    (unless (or (null started) (realp started))
      (%execution-invalid-request "Execution result started-at must be NIL or a real."))
    (unless (or (null completed) (realp completed))
      (%execution-invalid-request "Execution result completed-at must be NIL or a real."))
    (unless (or (null duration) (and (realp duration) (not (minusp duration))))
      (%execution-invalid-request "Execution result duration must be NIL or a non-negative real.")))
  (unless (or (null (execution-result-metadata result))
              (%proper-plist-p (execution-result-metadata result)))
    (%execution-invalid-request "Execution result metadata must be NIL or a property list."))
  (let ((usage (execution-result-resource-usage result)))
    (unless (or (null usage) (%proper-plist-p usage))
      (%execution-invalid-request "Execution result resource-usage must be NIL or a property list."))
    (loop for (key value) on usage by #'cddr
          do (unless (keywordp key)
               (%execution-invalid-request "Execution result resource-usage keys must be keywords."))
             (unless (and (realp value) (not (minusp value)))
               (%execution-invalid-request
                (format nil "Execution result resource-usage ~S must be a non-negative real, got ~S."
                        key value))))))

(defun make-execution-result (&key execution-id backend-id (status :completed) exit-code
                                   (stdout "") (stderr "") stdout-truncated-p
                                   stderr-truncated-p value condition started-at
                                   completed-at duration resource-usage metadata)
  "Create a validated <EXECUTION-RESULT>."
  (make-instance '<execution-result>
                 :execution-id execution-id
                 :backend-id backend-id
                 :status status
                 :exit-code exit-code
                 :stdout stdout
                 :stderr stderr
                 :stdout-truncated-p (and stdout-truncated-p t)
                 :stderr-truncated-p (and stderr-truncated-p t)
                 :value value
                 :condition condition
                 :started-at started-at
                 :completed-at completed-at
                 :duration duration
                 :resource-usage resource-usage
                 :metadata metadata))

(defun coerce-execution-result (value request &key backend-id)
  "Coerce backend handler VALUE into an <EXECUTION-RESULT>."
  (cond
    ((typep value '<execution-result>) value)
    ((and (listp value)
          (handler-case (progn (length value) t)
            (type-error () nil))
          (or (getf value :status) (getf value :exit-code)
              (getf value :stdout) (getf value :stderr)
              (getf value :value)))
     (make-execution-result
      :execution-id (or (getf value :execution-id)
                        (and request (execution-request-id request)))
      :backend-id (or (getf value :backend-id) backend-id)
      :status (or (getf value :status) :completed)
      :exit-code (getf value :exit-code)
      :stdout (or (getf value :stdout) "")
      :stderr (or (getf value :stderr) "")
      :stdout-truncated-p (getf value :stdout-truncated-p)
      :stderr-truncated-p (getf value :stderr-truncated-p)
      :value (getf value :value)
      :condition (getf value :condition)
      :started-at (getf value :started-at)
      :completed-at (getf value :completed-at)
      :duration (getf value :duration)
      :resource-usage (getf value :resource-usage)
      :metadata (getf value :metadata)))
    (t
     (make-execution-result
      :execution-id (and request (execution-request-id request))
      :backend-id backend-id
      :status :completed
      :value value))))

(defun copy-execution-result (result &key metadata resource-usage
                                              started-at completed-at duration)
  "Return a copy of RESULT, optionally replacing metadata, usage, or timing."
  (check-type result <execution-result>)
  (make-execution-result
   :execution-id (execution-result-execution-id result)
   :backend-id (execution-result-backend-id result)
   :status (execution-result-status result)
   :exit-code (execution-result-exit-code result)
   :stdout (execution-result-stdout result)
   :stderr (execution-result-stderr result)
   :stdout-truncated-p (execution-result-stdout-truncated-p result)
   :stderr-truncated-p (execution-result-stderr-truncated-p result)
   :value (execution-result-value result)
   :condition (execution-result-condition result)
   :started-at (or started-at (execution-result-started-at result))
   :completed-at (or completed-at (execution-result-completed-at result))
   :duration (or duration (execution-result-duration result))
   :resource-usage (if resource-usage
                       (copy-tree resource-usage)
                       (execution-result-resource-usage result))
   :metadata (if metadata (copy-tree metadata) (execution-result-metadata result))))

(defun execution-result-success-p (result)
  "Return true when RESULT completed successfully with no nonzero exit code."
  (check-type result <execution-result>)
  (and (eq (execution-result-status result) :completed)
       (let ((exit-code (execution-result-exit-code result)))
         (or (null exit-code) (zerop exit-code)))))

(defun execution-result-data (result)
  "Return a safe plist representation of RESULT."
  (check-type result <execution-result>)
  (list :execution-id (execution-result-execution-id result)
        :backend-id (execution-result-backend-id result)
        :status (execution-result-status result)
        :exit-code (execution-result-exit-code result)
        :stdout (execution-result-stdout result)
        :stderr (execution-result-stderr result)
        :stdout-truncated-p (execution-result-stdout-truncated-p result)
        :stderr-truncated-p (execution-result-stderr-truncated-p result)
        :value (execution-result-value result)
        :condition (execution-result-condition result)
        :started-at (execution-result-started-at result)
        :completed-at (execution-result-completed-at result)
        :duration (execution-result-duration result)
        :resource-usage (copy-tree (execution-result-resource-usage result))
        :metadata (copy-tree (execution-result-metadata result))))
