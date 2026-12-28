(in-package #:ailh-llm-providers)

;;; Anthropic Messages provider adapter

(defun anthropic-default-model-capabilities ()
  "Return a fresh advisory capability catalog for common Anthropic models."
  (list
   (make-model-capability :model "claude-sonnet-4-20250514"
                          :context-window 200000
                          :max-output-tokens 64000
                          :supports-streaming-p t
                          :supports-tools-p t
                          :supports-reasoning-p t
                          :supports-images-p t
                          :supports-files-p t
                          :supports-audio-p nil
                          :supports-video-p nil
                          :supports-documents-p t
                          :metadata (list :source :advisory :provider :anthropic))
   (make-model-capability :model "claude-opus-4-20250514"
                          :context-window 200000
                          :max-output-tokens 32000
                          :supports-streaming-p t
                          :supports-tools-p t
                          :supports-reasoning-p t
                          :supports-images-p t
                          :supports-files-p t
                          :supports-audio-p nil
                          :supports-video-p nil
                          :supports-documents-p t
                          :metadata (list :source :advisory :provider :anthropic))
   (make-model-capability :model "claude-3-5-sonnet-latest"
                          :context-window 200000
                          :max-output-tokens 8192
                          :supports-streaming-p t
                          :supports-tools-p t
                          :supports-reasoning-p nil
                          :supports-images-p t
                          :supports-files-p t
                          :supports-audio-p nil
                          :supports-video-p nil
                          :supports-documents-p t
                          :metadata (list :source :advisory :provider :anthropic))
   (make-model-capability :model "claude-3-5-haiku-latest"
                          :context-window 200000
                          :max-output-tokens 8192
                          :supports-streaming-p t
                          :supports-tools-p t
                          :supports-reasoning-p nil
                          :supports-images-p t
                          :supports-files-p t
                          :supports-audio-p nil
                          :supports-video-p nil
                          :supports-documents-p t
                          :metadata (list :source :advisory :provider :anthropic))))

(defclass anthropic-provider (anthropic-messages-provider) ()
  (:documentation "Anthropic Messages HTTP/SSE provider adapter."))

(defmethod %provider-kind ((provider anthropic-provider))
  (declare (ignore provider))
  :anthropic)

(defun make-anthropic-provider (&key
                                  (id :anthropic)
                                  (base-url "https://api.anthropic.com/v1")
                                  (endpoint "/messages")
                                  (model "claude-sonnet-4-20250514")
                                  (credential-reference
                                   (make-environment-credential-reference
                                    :variable "ANTHROPIC_API_KEY"))
                                  (credential-provider (make-environment-credential-provider))
                                  (transport (make-curl-http-transport))
                                  (timeout 60)
                                  (idle-timeout 30)
                                  headers
                                  attribution-headers
                                  (model-capabilities
                                   (anthropic-default-model-capabilities))
                                  diagnostics
                                  (auth-header-name "x-api-key")
                                  (auth-prefix "")
                                  (default-max-tokens 4096)
                                  (api-version "2023-06-01"))
  "Create an Anthropic Messages provider adapter.

Only credential references (not raw secrets) are accepted. The default
environment reference is ANTHROPIC_API_KEY."
  (make-instance 'anthropic-provider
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
