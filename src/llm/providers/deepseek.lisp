(in-package #:ailh-llm-providers)

;;; DeepSeek Messages provider adapter

(defclass deepseek-provider (anthropic-messages-provider) ()
  (:documentation "DeepSeek Messages (Anthropic-compatible) HTTP/SSE provider adapter."))

(defmethod %provider-kind ((provider deepseek-provider))
  (declare (ignore provider))
  :deepseek)

(defmethod %provider-models-url ((provider deepseek-provider))
  (let* ((base (string-right-trim "/" (http-provider-base-url provider)))
         (suffix "/anthropic"))
    (if (and (>= (length base) (length suffix))
             (string= suffix base :start2 (- (length base) (length suffix))))
        (concatenate 'string
                     (subseq base 0 (- (length base) (length suffix)))
                     "/models")
        (call-next-method))))

(defmethod %provider-models-headers ((provider deepseek-provider) secret)
  (let ((headers (%provider-http-headers provider secret :accept "application/json")))
    (if (find "Authorization" headers :key #'car :test #'string-equal)
        headers
        (append headers
                (list (cons "Authorization"
                            (concatenate 'string "Bearer " secret)))))))

(defun make-deepseek-provider (&key
                                 (id :deepseek)
                                 (base-url "https://api.deepseek.com/anthropic")
                                 (endpoint "/v1/messages")
                                 (model "deepseek-chat")
                                 (credential-reference
                                  (make-environment-credential-reference
                                   :variable "DEEPSEEK_API_KEY"))
                                 (credential-provider (make-environment-credential-provider))
                                 (transport (make-curl-http-transport))
                                 (timeout 60)
                                 (idle-timeout 30)
                                 headers
                                 attribution-headers
                                 (model-capabilities (deepseek-default-model-capabilities))
                                 diagnostics
                                 (auth-header-name "x-api-key")
                                 (auth-prefix "")
                                 (default-max-tokens 4096)
                                 (api-version "2023-06-01"))
  "Create a DeepSeek Messages provider adapter.

Only credential references (not raw secrets) are accepted. The default
environment reference is DEEPSEEK_API_KEY."
  (make-instance 'deepseek-provider
                 :id id
                 :base-url base-url
                 :endpoint endpoint
                 :model model
                 :credential-reference credential-reference
                 :credential-provider credential-provider
                 :transport transport
                 :timeout timeout
                 :idle-timeout idle-timeout
                 :headers headers
                 :attribution-headers attribution-headers
                 :model-capabilities model-capabilities
                 :diagnostics diagnostics
                 :auth-header-name auth-header-name
                 :auth-prefix auth-prefix
                 :default-max-tokens default-max-tokens
                 :api-version api-version))
