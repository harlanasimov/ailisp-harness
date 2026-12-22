(in-package #:lisp-harness.llm.providers)

(defun make-http-request (&key (method :post) url headers body
                               (timeout 60) (idle-timeout 30)
                               cancellation-token provider-id)
  "Create and validate an <HTTP-REQUEST>, signaling INVALID-PROVIDER-CONFIG on errors."
  (lisp-harness.transport:make-http-request
   :method method
   :url url
   :headers headers
   :body body
   :timeout timeout
   :idle-timeout idle-timeout
   :cancellation-token cancellation-token
   :provider-id provider-id
   :error-condition 'invalid-provider-config))
