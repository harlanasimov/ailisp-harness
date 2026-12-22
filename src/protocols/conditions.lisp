(in-package #:lisp-harness.protocols)

(define-condition protocol-error (harness-error)
  ((reason :initarg :reason
           :reader protocol-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (protocol-error-reason condition))))
  (:documentation "Base condition for external protocol adapters."))

(define-condition protocol-adapter-error (protocol-error)
  ()
  (:documentation "Signaled when a protocol adapter cannot be constructed or configured."))

(defun protocol-adapter-error-reason (condition)
  "Return CONDITION's adapter failure reason."
  (check-type condition protocol-adapter-error)
  (protocol-error-reason condition))

(define-condition json-rpc-error (protocol-error)
  ((code :initarg :code :initform -32603
         :reader json-rpc-error-code)
   (message :initarg :message :initform "JSON-RPC error."
            :reader json-rpc-error-message)
   (data :initarg :data :initform nil
         :reader json-rpc-error-data))
  (:report (lambda (condition stream)
             (format stream "JSON-RPC error ~D: ~A"
                     (json-rpc-error-code condition)
                     (json-rpc-error-message condition))))
  (:documentation "A JSON-RPC 2.0 protocol or application error."))

(define-condition json-rpc-parse-error (json-rpc-error)
  ()
  (:default-initargs :code -32700 :message "Parse error.")
  (:documentation "Malformed JSON on a JSON-RPC transport."))

(define-condition json-rpc-invalid-request (json-rpc-error)
  ()
  (:default-initargs :code -32600 :message "Invalid Request.")
  (:documentation "Malformed JSON-RPC request or response object."))

(define-condition json-rpc-method-not-found (json-rpc-error)
  ()
  (:default-initargs :code -32601 :message "Method not found.")
  (:documentation "Unsupported JSON-RPC method."))

(define-condition json-rpc-invalid-params (json-rpc-error)
  ()
  (:default-initargs :code -32602 :message "Invalid params.")
  (:documentation "Invalid JSON-RPC parameters."))

(define-condition json-rpc-internal-error (json-rpc-error)
  ()
  (:default-initargs :code -32603 :message "Internal error.")
  (:documentation "Unexpected internal JSON-RPC error."))

(define-condition protocol-control-error (protocol-error)
  ((method :initarg :method
           :reader protocol-control-error-method)
   (control-code :initarg :control-code
                 :reader protocol-control-error-code)
   (control-message :initarg :control-message
                    :reader protocol-control-error-message)
   (details :initarg :details :initform nil
            :reader protocol-control-error-details))
  (:report (lambda (condition stream)
             (format stream "Control method ~A failed (~A): ~A"
                     (protocol-control-error-method condition)
                     (protocol-control-error-code condition)
                     (protocol-control-error-message condition))))
  (:documentation "A control protocol error envelope surfaced by an adapter."))
