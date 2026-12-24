;;; Health/diagnostics helper for an optional user-configured market-data MCP.
;;; Loads no provider transport and never resolves/prints secrets.

(require :asdf)

(let* ((script (or *load-truename* *compile-file-truename*))
       (scripts-dir (uiop:pathname-directory-pathname script))
       (root (uiop:pathname-parent-directory-pathname scripts-dir)))
  (let ((*standard-output* *error-output*))
    (asdf:load-asd (merge-pathnames "ailh.asd" root))
    (asdf:load-system "ailh-control")
    (asdf:load-system "ailh-management")
    (asdf:load-system "ailh-integrations")
    (asdf:load-system "ailh-llm-providers")
    (asdf:load-system "ailh-tools")))

(defpackage #:ailh-market-mcp-health
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:make-context)
  (:import-from #:ailh-management
                #:compose-profile
                #:profile-composition-effective
                #:profile-composition-base-directory
                #:profile-composition-plugin-tree)
  (:import-from #:ailh-runtime
                #:make-runtime
                #:runtime-config-from-profile-plist
                #:runtime-config-mcp-servers
                #:runtime-diagnostics
                #:runtime-context
                #:runtime-tool-registry
                #:runtime-tool-executor
                #:runtime-close)
  (:import-from #:ailh-integrations
                #:mcp-server-config-id
                #:mcp-tool-id)
  (:import-from #:ailh-json
                #:json-decode
                #:json-object-p
                #:json-object-entries
                #:json-array-p
                #:json-array-items)
  (:import-from #:ailh-ir
                #:make-tool-call)
  (:import-from #:ailh-tools
                #:tool-registry-find
                #:execute-tool-call
                #:make-tool-execution-context))

(in-package #:ailh-market-mcp-health)

(defun %nonempty (value)
  (when (stringp value)
    (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) value)))
      (and (plusp (length trimmed)) trimmed))))

(defun %boolean-text (value)
  (if value "true" "false"))

(defun %status-text (status)
  (if status
      (string-downcase (string status))
      "unknown"))

(defun %join (values &optional (separator ","))
  (with-output-to-string (out)
    (loop for value in values
          for first = t then nil
          do (unless first (write-string separator out))
             (write-string (princ-to-string value) out))))

(defun %one-line (value &key (limit 500))
  (let* ((text (cond
                 ((null value) "")
                 ((stringp value) value)
                 (t (princ-to-string value))))
         (cleaned
           (with-output-to-string (out)
             (loop for char across text
                   do (if (member char '(#\Newline #\Return #\Tab) :test #'char=)
                          (write-char #\Space out)
                          (write-char char out))))))
    (if (> (length cleaned) limit)
        (concatenate 'string (subseq cleaned 0 limit) "...")
        cleaned)))

(defun %json-value-to-tool-argument (value)
  (cond
    ((json-object-p value)
     (loop for (key . item) in (json-object-entries value)
           collect (intern (string-upcase key) :keyword)
           collect (%json-value-to-tool-argument item)))
    ((json-array-p value)
     (mapcar #'%json-value-to-tool-argument (json-array-items value)))
    ((eq value :true) t)
    ((eq value :false) nil)
    ((eq value :null) nil)
    (t value)))

(defun %parse-tool-arguments (text)
  (let* ((decoded (handler-case (json-decode (or (%nonempty text) "{}"))
                    (error (condition)
                      (error "Invalid --arguments JSON: ~A" condition)))))
    (unless (json-object-p decoded)
      (error "--arguments must be a JSON object, got ~S." decoded))
    (%json-value-to-tool-argument decoded)))

(defun %select-entries (entries server-filter)
  (cond
    ((null server-filter) entries)
    (t (remove-if-not
        (lambda (entry)
          (string-equal (princ-to-string (or (getf entry :id) ""))
                        server-filter))
        entries))))

(defun %print-server-report (entry)
  (let* ((id (getf entry :id))
         (status (getf entry :status))
         (ready-p (not (null (getf entry :ready-p))))
         (tools (getf entry :tools))
         (discovered (getf entry :discovered-tools))
         (filtered (getf entry :filtered-tools))
         (protocol-version (getf entry :protocol-version))
         (instructions-present-p (not (null (getf entry :instructions-present-p))))
         (last-error (getf entry :last-error))
         (tool-count (length tools)))
    (format t "MCP_SERVER_ID=~A~%" id)
    (format t "MCP_TRANSPORT=~A~%" (or (getf entry :transport) ""))
    (format t "MCP_LOADING_POLICY=~A~%" (or (getf entry :loading-policy) ""))
    (format t "MCP_STATUS=~A~%" (%status-text status))
    (format t "MCP_READY=~A~%" (%boolean-text ready-p))
    (format t "MCP_PROTOCOL_VERSION=~A~%" (or protocol-version ""))
    (format t "MCP_INSTRUCTIONS_PRESENT=~A~%" (%boolean-text instructions-present-p))
    (format t "MCP_DISCOVERED_TOOLS=~A~%" (%join discovered))
    (format t "MCP_FILTERED_TOOLS=~A~%" (%join filtered))
    (format t "MCP_TOOLS=~A~%" (%join tools))
    (format t "MCP_TOOL_COUNT=~D~%" tool-count)
    (format t "MCP_LAST_ERROR=~A~%" (%one-line last-error))
    (and ready-p (eq status :ready) (plusp tool-count))))

(defun %tool-id-from-name (server-id tool-name)
  (let ((trimmed (%nonempty tool-name)))
    (unless trimmed
      (error "Tool name must be non-empty."))
    (if (and (>= (length trimmed) 5)
             (string-equal "MCP__" trimmed :end2 5))
        (intern (string-upcase trimmed) :keyword)
        (mcp-tool-id server-id trimmed))))

(defun %run-tool-call (runtime server-id tool-name arguments-json)
  (let* ((tool-id (%tool-id-from-name server-id tool-name))
         (registry (runtime-tool-registry runtime))
         (executor (runtime-tool-executor runtime))
         (definition (tool-registry-find registry tool-id)))
    (format t "TOOL_CALL_ID=~A~%" (symbol-name tool-id))
    (unless definition
      (format t "TOOL_CALL_OK=false~%")
      (format t "TOOL_CALL_ERROR=Tool ~A is not registered after allow/deny filtering for server ~A.~%"
              (symbol-name tool-id) server-id)
      (return-from %run-tool-call nil))
    (let ((arguments
            (handler-case (%parse-tool-arguments arguments-json)
              (error (condition)
                (format t "TOOL_CALL_OK=false~%")
                (format t "TOOL_CALL_ERROR=~A~%" (%one-line condition))
                (return-from %run-tool-call nil)))))
      (handler-case
          (let ((result
                  (execute-tool-call
                   executor
                   (make-tool-call :id "market-mcp-health-1"
                                   :name tool-id
                                   :arguments arguments)
                   (make-tool-execution-context
                    :context (runtime-context runtime)
                    :definition definition))))
            (format t "TOOL_CALL_OK=true~%")
            (format t "TOOL_RESULT_LENGTH=~D~%" (length result))
            (format t "TOOL_RESULT_PREVIEW=~A~%" (%one-line result))
            t)
        (error (condition)
          (format t "TOOL_CALL_OK=false~%")
          (format t "TOOL_CALL_ERROR=~A~%" (%one-line condition))
          nil)))))

(defun %plugin-row-mcp-servers (composition)
  "Return active :CORE/MCP plugin-row :SERVERS, or NIL."
  (let* ((tree (profile-composition-plugin-tree composition))
         (row (find-if
               (lambda (candidate)
                 (and (eq :core/mcp (getf candidate :plugin))
                      (getf candidate :active-p)))
               (getf tree :rows))))
    (when row
      (getf (getf row :config) :servers))))

(defun run-health (profile-path server-filter call-tool arguments-json)
  (let* ((composition (compose-profile :profile-path profile-path))
         (effective (profile-composition-effective composition))
         (base (profile-composition-base-directory composition))
         (id (or (getf effective :id) "market-mcp-health"))
         (row-servers (%plugin-row-mcp-servers composition))
         (effective
           (if (and row-servers (null (getf effective :mcp-servers)))
               (append (copy-list effective)
                       (list :mcp-servers (copy-tree row-servers)))
               effective))
         (config (runtime-config-from-profile-plist
                  effective :base-directory base :id id))
         (mcp-configs (runtime-config-mcp-servers config)))
    (unless mcp-configs
      (error "Profile ~A does not configure any :MCP-SERVERS or active :core/mcp plugin row :servers." profile-path))
    (let ((configured-ids (mapcar #'mcp-server-config-id mcp-configs)))
      (when (and server-filter
                 (not (find-if (lambda (id)
                                 (string-equal id server-filter))
                               configured-ids)))
        (error "MCP server ~S is not configured in profile ~A (configured: ~{~A~^, ~})."
               server-filter profile-path configured-ids)))
    (format t "PROFILE=~A~%" profile-path)
    (format t "MCP_CONFIGURED=~D~%" (length mcp-configs))
    (format t "MCP_CONFIGURED_IDS=~{~A~^,~}~%" (mapcar #'mcp-server-config-id mcp-configs))
    (let* ((context (make-context))
           (runtime (make-runtime :context context :config config :start-managers t)))
      (unwind-protect
           (let* ((diagnostics (runtime-diagnostics runtime))
                  (entries (getf diagnostics :mcp))
                  (selected (%select-entries entries server-filter))
                  (healthy (not (null selected))))
             (unless selected
               (error "No MCP server diagnostics are available for profile ~A." profile-path))
             (format t "MCP_SELECTED=~D~%" (length selected))
             (dolist (entry selected)
               (unless (%print-server-report entry)
                 (setf healthy nil)))
             (when (and call-tool (not (eq (length selected) 1)))
               (error "Specify --server ID when multiple MCP servers are configured before using --call-tool."))
             (when call-tool
               (unless (eq (length selected) 1)
                 (error "Specify --server ID for --call-tool."))
               (let ((server-id (princ-to-string (getf (first selected) :id))))
                 (unless (%run-tool-call runtime server-id call-tool arguments-json)
                   (setf healthy nil))))
             (format t "MARKET_MCP_HEALTH_OK=~A~%" (%boolean-text healthy))
             healthy)
        (runtime-close runtime)))))

(defun main (arguments)
  (let* ((profile-path (%nonempty (first arguments)))
         (server-filter (%nonempty (second arguments)))
         (call-tool (%nonempty (third arguments)))
         (arguments-json (or (%nonempty (fourth arguments)) "{}")))
    (unless profile-path
      (error "Usage: market-mcp-health.lisp PROFILE [SERVER] [CALL_TOOL] [ARGUMENTS_JSON]"))
    (if (run-health profile-path server-filter call-tool arguments-json)
        0
        1)))

(let ((arguments (uiop:command-line-arguments)))
  (handler-case
      (let ((exit-code (main arguments)))
        (finish-output)
        (uiop:quit exit-code))
    (error (condition)
      (format *error-output* "ERROR: ~A~%" condition)
      (finish-output *error-output*)
      (uiop:quit 1))))
