(in-package #:ailh-services)

;;; Runtime configuration and assembly conditions for host composition.

(define-condition runtime-error (harness-error)
  ((reason :initarg :reason :reader runtime-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (runtime-error-reason condition))))
  (:documentation "Base condition for default runtime assembly failures."))

(define-condition invalid-runtime-config (runtime-error)
  ((layer :initarg :layer :initform nil :reader invalid-runtime-config-layer)
   (key :initarg :key :initform nil :reader invalid-runtime-config-key)
   (source :initarg :source :initform nil :reader invalid-runtime-config-source))
  (:documentation "Signaled when a profile runtime configuration is invalid."))

;;; Service-owned conditions and UI error classification.

(define-condition service-error (harness-error)
  ()
  (:documentation "Internal base condition for failures surfaced by the application service boundary."))

(define-condition cli-error (service-error)
  ((reason :initarg :reason :reader cli-error-reason)
   (exit-code :initarg :exit-code :initform 1 :reader cli-error-exit-code))
  (:report (lambda (condition stream)
             (format stream "~A" (cli-error-reason condition))))
  (:documentation "Base condition for CLI/profile failures."))

(define-condition invalid-cli-arguments (cli-error)
  ()
  (:default-initargs :exit-code 2)
  (:documentation "Signaled for malformed CLI arguments."))

(define-condition invalid-headless-profile (cli-error)
  ()
  (:default-initargs :exit-code 4)
  (:documentation "Signaled for invalid headless profile files or plugin/provider setup."))

(define-condition service-unknown-session (service-error)
  ((session-id :initarg :session-id
               :reader service-unknown-session-id))
  (:report (lambda (condition stream)
             (format stream "No stored session with id ~S."
                     (service-unknown-session-id condition))))
  (:documentation "Service-boundary condition for a missing session."))

(define-condition service-control-error (service-error)
  ((reason :initarg :reason
           :reader service-control-error-reason)
   (code :initarg :code
         :initform :failed
         :reader service-control-error-code)
   (details :initarg :details
            :initform nil
            :reader service-control-error-details)
   (cause :initarg :cause
          :initform nil
          :reader service-control-error-cause))
  (:report (lambda (condition stream)
             (format stream "~A" (service-control-error-reason condition))))
  (:documentation "Base service-boundary condition for control protocol failures."))

(define-condition service-control-client-error (service-control-error)
  ()
  (:documentation "Service-boundary condition for control client failures."))

(define-condition service-control-client-transport-error (service-control-client-error)
  ()
  (:default-initargs :code :transport-error)
  (:documentation "Service-boundary condition for control client transport failures."))

(define-condition service-control-remote-error (service-control-client-error)
  ((response :initarg :response
             :reader service-control-remote-error-response))
  (:report (lambda (condition stream)
             (format stream "Remote control error [~A]: ~A"
                     (service-control-error-code condition)
                     (service-control-error-reason condition))))
  (:documentation "Service-boundary condition for remote control host errors."))

(define-condition service-control-resync-required (service-control-error)
  ((cursor :initarg :cursor
           :reader service-control-resync-required-cursor)
   (earliest :initarg :earliest
             :reader service-control-resync-required-earliest))
  (:default-initargs :code :resync-required)
  (:report (lambda (condition stream)
             (format stream "Cursor ~S is older than retained event sequence ~S; request a fresh snapshot."
                     (service-control-resync-required-cursor condition)
                     (service-control-resync-required-earliest condition))))
  (:documentation "Service-boundary condition for expired control event cursors."))

(defun service-error-kind (condition)
  "Classify CONDITION for UI adapters as :NOT-FOUND, :ERROR, or :UNEXPECTED.

Missing-session service and lower-layer conditions map to :NOT-FOUND; other
service harness conditions map to :ERROR; unknown conditions map to :UNEXPECTED."
  (cond
    ((or (typep condition 'service-unknown-session)
         (application-unknown-session-p condition))
     :not-found)
    ((typep condition 'harness-error) :error)
    (t :unexpected)))

(defun %service-control-reason (condition)
  (handler-case (control-protocol-error-reason condition)
    (error () (princ-to-string condition))))

(defun %service-control-code (condition)
  (handler-case (control-protocol-error-code condition)
    (error () :failed)))

(defun %service-control-details (condition)
  (handler-case (control-protocol-error-details condition)
    (error () nil)))

(defun %signal-service-control-error (condition)
  (let ((code (%service-control-code condition))
        (details (%service-control-details condition)))
    (cond
      ((typep condition 'control-resync-required)
       (let ((cursor (control-resync-required-cursor condition))
             (earliest (control-resync-required-earliest condition)))
         (error 'service-control-resync-required
                :code code
                :reason (format nil "Cursor ~S is older than retained event sequence ~S; request a fresh snapshot."
                                cursor earliest)
                :details details
                :cursor cursor
                :earliest earliest
                :cause condition)))
      ((typep condition 'control-remote-error)
       (error 'service-control-remote-error
              :code code
              :reason (%service-control-reason condition)
              :details details
              :response (control-remote-error-response condition)
              :cause condition))
      ((typep condition 'control-client-transport-error)
       (error 'service-control-client-transport-error
              :code code
              :reason (%service-control-reason condition)
              :details details
              :cause condition))
      ((typep condition 'control-client-error)
       (error 'service-control-client-error
              :code code
              :reason (%service-control-reason condition)
              :details details
              :cause condition))
      (t
       (error 'service-control-error
              :code code
              :reason (%service-control-reason condition)
              :details details
              :cause condition)))))

(defmacro %with-service-control-errors (&body body)
  `(handler-case (progn ,@body)
     (control-protocol-error (condition)
       (%signal-service-control-error condition))))

(define-condition invalid-management-profile (service-error)
  ((reason :initarg :reason :reader management-error-reason)
   (layer :initarg :layer :initform nil :reader invalid-management-profile-layer)
   (key :initarg :key :initform nil :reader invalid-management-profile-key)
   (source :initarg :source :initform nil :reader invalid-management-profile-source))
  (:report (lambda (condition stream)
             (format stream "~A" (management-error-reason condition))))
  (:documentation "Signaled for malformed, unsafe, or inconsistent profile definitions."))

(define-condition management-health-error (service-error)
  ((reason :initarg :reason :reader management-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (management-error-reason condition))))
  (:documentation "Signaled when health reporting or reload cannot proceed."))
