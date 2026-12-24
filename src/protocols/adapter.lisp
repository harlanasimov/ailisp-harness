(in-package #:ailh-protocols)

;;; In-process adapter over the M16 control host/protocol

(defun control-method-keyword (method)
  "Normalize a protocol method name into a control protocol keyword."
  (cond
    ((keywordp method) method)
    ((stringp method)
     (unless (plusp (length method))
       (error 'json-rpc-invalid-params
              :message "Control method must be a non-empty string."))
     (intern (string-upcase (substitute #\- #\_ method)) :keyword))
    ((symbolp method)
     (intern (string-upcase (substitute #\- #\_ (symbol-name method))) :keyword))
    (t
     (error 'json-rpc-invalid-params
            :message (format nil "Invalid control method ~S." method)))))

(defvar *default-bootstrap-service* nil
  "Optional default application service installed for Emacs/SLY bootstrap-host calls.")

(defun protocol-install-bootstrap-host (bootstrap-host)
  "Install BOOTSTRAP-HOST as the default Emacs/SLY protocol bridge host.

The host is resolved through its :HOST/CONTROL-HOST-FACTORY service into a
stable application service, so subsequent PROTOCOL-CONTROL-DEFAULT-CALL calls
share the host control state. Returns BOOTSTRAP-HOST."
  (setf *default-bootstrap-service*
        (ensure-application-service bootstrap-host))
  bootstrap-host)

(defun protocol-clear-bootstrap-host ()
  "Clear any installed default bootstrap-host protocol bridge and return NIL."
  (setf *default-bootstrap-service* nil)
  nil)

(defun protocol-control-default-call (method &optional params &rest options)
  "Call METHOD through the installed bootstrap-host or default control host.

Returns the raw control response envelope so external clients (Emacs/SLY) can
check :OK/:ERROR uniformly. The :BOOTSTRAP-HOST option overrides the installed
default and resolves a fresh host-backed application service."
  (let* ((bootstrap-host (getf options :bootstrap-host))
         (keyword (control-method-keyword method))
         (service (or (and bootstrap-host
                           (ensure-application-service bootstrap-host))
                      *default-bootstrap-service*)))
    (if service
        (application-service-request service keyword :params (or params '()))
        (application-service-default-control-call keyword (or params '())))))

(defclass control-adapter ()
  ((service :initarg :service :reader control-adapter-service)
   (host :initarg :host :reader control-adapter-host)
   (token :initarg :token :reader control-adapter-token)
   (provider-id :initarg :provider-id :initform nil :reader control-adapter-provider-id)
   (model :initarg :model :initform nil :reader control-adapter-model)
   (system-prompt :initarg :system-prompt :initform nil :reader control-adapter-system-prompt)
   (max-turns :initarg :max-turns :initform 24 :reader control-adapter-max-turns))
  (:documentation "Adapter that authenticates and translates protocol calls over a CONTROL-HOST."))

(defun make-control-adapter (&key host service bootstrap-host token
                                   provider-id model system-prompt (max-turns 24))
  "Create a CONTROL-ADAPTER for HOST, SERVICE, or BOOTSTRAP-HOST with optional defaults."
  (when (> (count-if #'identity (list host service bootstrap-host)) 1)
    (error 'protocol-adapter-error
           :reason "Specify only one of :HOST, :SERVICE, or :BOOTSTRAP-HOST."))
  (let ((effective-service
          (or service
              (and host (ensure-application-service host))
              (and bootstrap-host (ensure-application-service bootstrap-host)))))
    (unless effective-service
      (error 'protocol-adapter-error
             :reason "Control adapter requires :HOST, :SERVICE, or :BOOTSTRAP-HOST."))
    (let ((effective-host (application-service-host effective-service)))
      (when (and token (not (stringp token)))
        (error 'protocol-adapter-error
               :reason "Control adapter token must be NIL or a string."))
      (when (and provider-id (not (symbolp provider-id)))
        (error 'protocol-adapter-error
               :reason "Control adapter provider id must be NIL or a symbol."))
      (when (and model (not (and (stringp model) (plusp (length model)))))
        (error 'protocol-adapter-error
               :reason "Control adapter model must be NIL or a non-empty string."))
      (when (and system-prompt (not (stringp system-prompt)))
        (error 'protocol-adapter-error
               :reason "Control adapter system prompt must be NIL or a string."))
      (unless (and (integerp max-turns) (plusp max-turns))
        (error 'protocol-adapter-error
               :reason "Control adapter max-turns must be a positive integer."))
      (make-instance 'control-adapter
                     :service effective-service
                     :host effective-host
                     :token (or token (application-service-auth-token effective-service))
                     :provider-id provider-id
                     :model model
                     :system-prompt system-prompt
                     :max-turns max-turns))))

(defun control-adapter-current-cursor (adapter)
  "Return ADAPTER's control event cursor through the application service facade."
  (check-type adapter control-adapter)
  (application-service-current-cursor (control-adapter-service adapter)))

(defun control-adapter-follow (adapter &key after limit)
  "Follow control events through the application service facade."
  (check-type adapter control-adapter)
  (application-service-follow (control-adapter-service adapter)
                              :after after :limit limit))

(defun control-adapter-request (adapter method &optional params)
  "Call control METHOD on ADAPTER's host and return the raw response envelope."
  (check-type adapter control-adapter)
  (application-service-request (control-adapter-service adapter)
                               (control-method-keyword method)
                               :params (or params '())
                               :token (control-adapter-token adapter)))

(defun control-adapter-result (adapter method &optional params)
  "Call control METHOD and return its result, or signal PROTOCOL-CONTROL-ERROR."
  (check-type adapter control-adapter)
  (let* ((keyword (control-method-keyword method))
         (response (control-adapter-request adapter keyword (or params '()))))
    (if (getf response :ok)
        (getf response :result)
        (let ((error (getf response :error)))
          (error 'protocol-control-error
                 :method keyword
                 :control-code (or (getf error :code) :failed)
                 :control-message (or (getf error :message) "Control request failed.")
                 :details (getf error :details))))))

(defun control-adapter-capabilities (adapter)
  "Return the control host's capability result."
  (check-type adapter control-adapter)
  (control-adapter-result adapter :capabilities))

(defun control-adapter-methods (adapter)
  "Return the control method keyword list exposed by ADAPTER."
  (getf (control-adapter-capabilities adapter) :methods))
