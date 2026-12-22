(in-package #:lisp-harness.transport)

(define-condition transport-error (harness-error)
  ((reason :initarg :reason
           :initform nil
           :reader transport-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (or (transport-error-reason condition)
                                     "Transport error."))))
  (:documentation "Base condition for shared transport, framing, and process failures."))

(define-condition transport-protocol-error (transport-error) ()
  (:documentation "Signaled when framed transport data is malformed or truncated."))

(define-condition transport-timeout (transport-error) ()
  (:documentation "Signaled when a transport operation exceeds its deadline."))

(define-condition transport-cancelled (transport-error) ()
  (:documentation "Signaled when a transport operation is cooperatively cancelled."))

(define-condition transport-payload-too-large (transport-error) ()
  (:documentation "Signaled when a transport frame exceeds configured bounds."))

(define-condition transport-invalid-config (transport-error) ()
  (:documentation "Signaled when transport/process configuration is invalid."))

(define-condition json-rpc-error (harness-error)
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

(define-condition http-configuration-error (transport-error)
  ()
  (:documentation "Signaled when an HTTP request is invalid."))

(define-condition http-transport-unavailable (transport-error)
  ()
  (:documentation "Signaled when no HTTP transport executable is available."))

(define-condition http-transport-error (transport-error)
  ((kind :initarg :kind
         :initform :connection
         :reader http-transport-error-kind)
   (exit-code :initarg :exit-code
              :initform nil
              :reader http-transport-error-exit-code)
   (url :initarg :url
        :initform nil
        :reader http-transport-error-url)
   (message :initarg :message
            :initform "HTTP transport failed."
            :reader http-transport-error-message))
  (:report (lambda (condition stream)
             (format stream "HTTP transport error (~A)~@[ [exit ~D]~]: ~A"
                     (http-transport-error-kind condition)
                     (http-transport-error-exit-code condition)
                     (http-transport-error-message condition))))
  (:documentation "Signaled for HTTP transport failures such as timeouts, cancellation,
connection errors, and partial transfers. Messages must be redacted before
reaching user-visible diagnostics."))
