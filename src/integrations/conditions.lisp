(in-package #:lisp-harness.integrations)

(define-condition integration-error (harness-error)
  ((reason :initarg :reason
           :reader integration-error-reason))
  (:report (lambda (condition stream)
             (format stream "~A" (integration-error-reason condition))))
  (:documentation "Base condition for external integration failures."))

(define-condition invalid-integration-config (integration-error)
  ()
  (:documentation "Signaled for invalid MCP/LSP configuration."))

(define-condition integration-timeout (integration-error)
  ()
  (:documentation "Base condition for timed out external requests."))

(define-condition integration-cancelled (integration-error)
  ()
  (:documentation "Base condition for cancelled external requests."))

(define-condition integration-payload-too-large (integration-error)
  ()
  (:documentation "Signaled when external input or output exceeds configured bounds."))

(define-condition data-validation-error (integration-error)
  ()
  (:documentation "Internal condition for malformed external JSON/protocol data."))

(define-condition mcp-error (integration-error)
  ((server-id :initarg :server-id
              :initform nil
              :reader mcp-error-server-id))
  (:report (lambda (condition stream)
             (format stream "MCP server ~A: ~A"
                     (or (mcp-error-server-id condition) "?")
                     (integration-error-reason condition))))
  (:documentation "Base condition for MCP client/manager errors."))

(define-condition mcp-unknown-server (mcp-error) ()
  (:documentation "Signaled when an MCP server id is not registered."))

(define-condition duplicate-mcp-server (mcp-error) ()
  (:documentation "Signaled when registering a duplicate MCP server id."))

(define-condition mcp-transport-error (mcp-error) ()
  (:documentation "Signaled for MCP subprocess/HTTP transport failures."))

(define-condition mcp-protocol-error (mcp-error) ()
  (:documentation "Signaled for malformed MCP JSON-RPC/result data."))

(define-condition mcp-negotiation-error (mcp-error) ()
  (:documentation "Signaled when MCP protocol version negotiation fails."))

(define-condition mcp-json-rpc-error (mcp-error)
  ((code :initarg :code
         :reader mcp-json-rpc-error-code)
   (message :initarg :message
            :initform ""
            :reader mcp-json-rpc-error-message)
   (data :initarg :data
         :initform nil
         :reader mcp-json-rpc-error-data))
  (:report (lambda (condition stream)
             (format stream "MCP server ~A JSON-RPC error ~S: ~A"
                     (or (mcp-error-server-id condition) "?")
                     (mcp-json-rpc-error-code condition)
                     (mcp-json-rpc-error-message condition))))
  (:documentation "Signaled when an MCP server returns a JSON-RPC error object."))

(define-condition mcp-tool-error (mcp-error)
  ((tool-name :initarg :tool-name
              :reader mcp-tool-error-tool-name))
  (:report (lambda (condition stream)
             (format stream "MCP tool ~A on server ~A failed: ~A"
                     (mcp-tool-error-tool-name condition)
                     (or (mcp-error-server-id condition) "?")
                     (integration-error-reason condition))))
  (:documentation "Signaled when an MCP tool reports isError true."))

(define-condition mcp-timeout (integration-timeout) ()
  (:documentation "Signaled when an MCP request times out."))

(define-condition mcp-cancelled (integration-cancelled) ()
  (:documentation "Signaled when an MCP request is cancelled."))

(define-condition mcp-payload-too-large (integration-payload-too-large) ()
  (:documentation "Signaled when MCP payloads exceed configured limits."))

(define-condition mcp-authorization-error (mcp-error) ()
  (:documentation "Signaled when MCP remote authorization/token acquisition fails."))

(define-condition mcp-capability-error (mcp-error) ()
  (:documentation "Base condition for disabled or unsupported MCP client capabilities."))

(define-condition mcp-sampling-error (mcp-capability-error) ()
  (:documentation "Signaled when MCP sampling requests are disabled, invalid, or fail."))

(define-condition mcp-elicitation-error (mcp-capability-error) ()
  (:documentation "Signaled when an MCP elicitation request is invalid or fails."))

(define-condition lsp-error (integration-error)
  ((server-id :initarg :server-id
              :initform nil
              :reader lsp-error-server-id))
  (:report (lambda (condition stream)
             (format stream "LSP server ~A: ~A"
                     (or (lsp-error-server-id condition) "?")
                     (integration-error-reason condition))))
  (:documentation "Base condition for LSP client/manager errors."))

(define-condition lsp-unknown-server (lsp-error) ()
  (:documentation "Signaled when an LSP server id is not registered."))

(define-condition duplicate-lsp-server (lsp-error) ()
  (:documentation "Signaled when registering a duplicate LSP server id."))

(define-condition lsp-transport-error (lsp-error) ()
  (:documentation "Signaled for LSP subprocess transport failures."))

(define-condition lsp-protocol-error (lsp-error) ()
  (:documentation "Signaled for malformed LSP JSON-RPC/result data."))

(define-condition lsp-json-rpc-error (lsp-error)
  ((code :initarg :code
         :reader lsp-json-rpc-error-code)
   (message :initarg :message
            :initform ""
            :reader lsp-json-rpc-error-message)
   (data :initarg :data
         :initform nil
         :reader lsp-json-rpc-error-data))
  (:report (lambda (condition stream)
             (format stream "LSP server ~A JSON-RPC error ~S: ~A"
                     (or (lsp-error-server-id condition) "?")
                     (lsp-json-rpc-error-code condition)
                     (lsp-json-rpc-error-message condition))))
  (:documentation "Signaled when an LSP server returns a JSON-RPC error object."))

(define-condition lsp-timeout (integration-timeout) ()
  (:documentation "Signaled when an LSP request times out."))

(define-condition lsp-cancelled (integration-cancelled) ()
  (:documentation "Signaled when an LSP request is cancelled."))

(define-condition lsp-payload-too-large (integration-payload-too-large) ()
  (:documentation "Signaled when LSP payloads exceed configured limits."))

(define-condition lsp-capability-error (lsp-error) ()
  (:documentation "Signaled when a language server does not advertise a required capability."))

(define-condition lsp-edit-error (lsp-error) ()
  (:documentation "Signaled when an LSP workspace/document edit cannot be validated or applied."))
