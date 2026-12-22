(in-package #:lisp-harness.protocols)

;;; Protocol-specific JSON-RPC condition mapping over the shared codec.

(defun %control-code->json-rpc-code (code)
  (case code
    (:invalid-request +json-rpc-invalid-params-code+)
    (:unknown-method +json-rpc-method-not-found-code+)
    (:not-found +json-rpc-not-found-code+)
    (:unauthorized +json-rpc-auth-required-code+)
    (otherwise +json-rpc-server-error-code+)))

(defun condition->json-rpc-error (condition &optional id)
  "Convert CONDITION into a JSON-RPC error response object for ID."
  (cond
    ((typep condition 'json-rpc-error)
     (if (eq (json-rpc-error-data condition) nil)
         (make-json-rpc-error id
                              (json-rpc-error-code condition)
                              (json-rpc-error-message condition))
         (make-json-rpc-error id
                              (json-rpc-error-code condition)
                              (json-rpc-error-message condition)
                              :data (json-rpc-error-data condition))))
    ((typep condition 'protocol-control-error)
     (make-json-rpc-error
      id
      (%control-code->json-rpc-code (protocol-control-error-code condition))
      (protocol-control-error-message condition)
      :data (list :control-code
                  (string-downcase
                   (symbol-name (protocol-control-error-code condition)))
                  :details (protocol-control-error-details condition))))
    (t
     (make-json-rpc-error
      id
      +json-rpc-internal-error-code+
      "Internal protocol error."
      :data (list :condition-type (prin1-to-string (type-of condition)))))))
