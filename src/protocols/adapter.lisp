(in-package #:lisp-harness.protocols)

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

(defclass <control-adapter> ()
  ((host :initarg :host :reader control-adapter-host)
   (token :initarg :token :reader control-adapter-token)
   (provider-id :initarg :provider-id :initform nil :reader control-adapter-provider-id)
   (model :initarg :model :initform nil :reader control-adapter-model)
   (system-prompt :initarg :system-prompt :initform nil :reader control-adapter-system-prompt)
   (max-turns :initarg :max-turns :initform 8 :reader control-adapter-max-turns))
  (:documentation "Adapter that authenticates and translates protocol calls over a <CONTROL-HOST>."))

(defun make-control-adapter (&key host token provider-id model system-prompt (max-turns 8))
  "Create a <CONTROL-ADAPTER> for HOST with optional agent defaults."
  (check-type host <control-host>)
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
  (make-instance '<control-adapter>
                 :host host
                 :token (or token (control-host-auth-token host))
                 :provider-id provider-id
                 :model model
                 :system-prompt system-prompt
                 :max-turns max-turns))

(defun control-adapter-request (adapter method &optional params)
  "Call control METHOD on ADAPTER's host and return the raw response envelope."
  (check-type adapter <control-adapter>)
  (control-host-request (control-adapter-host adapter)
                        (control-method-keyword method)
                        :params (or params '())
                        :token (control-adapter-token adapter)))

(defun control-adapter-result (adapter method &optional params)
  "Call control METHOD and return its result, or signal PROTOCOL-CONTROL-ERROR."
  (check-type adapter <control-adapter>)
  (let* ((keyword (control-method-keyword method))
         (response (control-host-request (control-adapter-host adapter)
                                         keyword
                                         :params (or params '())
                                         :token (control-adapter-token adapter))))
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
  (check-type adapter <control-adapter>)
  (control-adapter-result adapter :capabilities))

(defun control-adapter-methods (adapter)
  "Return the control method keyword list exposed by ADAPTER."
  (getf (control-adapter-capabilities adapter) :methods))
