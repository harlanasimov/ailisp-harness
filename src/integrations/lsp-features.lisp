(in-package #:ailh-integrations)

(defun %lsp-initialize-params (client)
  (let* ((config (%lsp-client-config client))
         (roots (lsp-server-config-workspace-roots config))
         (root (first roots))
         (capabilities
           (make-json-object
            (list
             (cons "general"
                   (make-json-object
                    (list (cons "positionEncodings"
                                (make-json-array (list "utf-16"))))))
             (cons "workspace"
                   (make-json-object
                    (list (cons "symbol" (make-json-object nil))
                          (cons "applyEdit" :true)
                          (cons "workspaceEdit"
                                (make-json-object
                                 (list (cons "documentChanges" :true))))
                          (cons "workspaceFolders" :true)
                          (cons "configuration" :true))))
             (cons "window"
                   (make-json-object (list (cons "workDoneProgress" :true))))
             (cons "textDocument"
                   (make-json-object
                    (list
                     (cons "synchronization"
                           (make-json-object
                            (list (cons "dynamicRegistration" :false)
                                  (cons "willSave" :false)
                                  (cons "willSaveWaitUntil" :false)
                                  (cons "didSave" :false))))
                     (cons "definition" (make-json-object nil))
                     (cons "references" (make-json-object nil))
                     (cons "documentSymbol"
                           (make-json-object
                            (list (cons "hierarchicalDocumentSymbolSupport" :true))))
                     (cons "diagnostic" (make-json-object nil))
                     (cons "formatting" (make-json-object nil))
                     (cons "rename"
                           (make-json-object (list (cons "prepareSupport" :false))))
                     (cons "codeAction"
                           (make-json-object
                            (list
                             (cons "codeActionLiteralSupport"
                                   (make-json-object
                                    (list
                                     (cons "codeActionKind"
                                           (make-json-object
                                            (list
                                             (cons "valueSet"
                                                   (make-json-array
                                                    (list "" "quickfix" "refactor"
                                                          "refactor.extract" "refactor.inline"
                                                          "refactor.rewrite" "source"
                                                          "source.organizeImports"))))))))))))
                     (cons "publishDiagnostics"
                           (make-json-object
                            (list (cons "relatedInformation" :true)))))))))))
    (make-json-object
     (list
      (cons "processId" :null)
      (cons "clientInfo"
            (make-json-object
             (list (cons "name" "ailisp-harness")
                   (cons "version" +ailisp-harness-version+))))
      (cons "rootUri" (if root (%pathname-to-file-uri root) :null))
      (cons "workspaceFolders"
            (if roots
                (make-json-array
                 (mapcar (lambda (root)
                           (make-json-object
                            (list (cons "uri" (%pathname-to-file-uri root))
                                  (cons "name"
                                        (let ((name (pathname-name root)))
                                          (if name (namestring name) "workspace"))))))
                         roots))
                (make-json-array nil)))
      (cons "capabilities" capabilities)))))

(defun lsp-client-initialize (client)
  "Initialize CLIENT by negotiating LSP capabilities and sending initialized."
  (check-type client lsp-client)
  (%with-lsp-client-lock (client)
    (when (%lsp-client-initialized-p-slot client)
      (return-from lsp-client-initialize client))
    (%with-lsp-errors (client)
      (let ((result (%lsp-request-unlocked
                     client "initialize" (%lsp-initialize-params client))))
        (let ((object (%json-object result "LSP initialize result")))
          (let ((capabilities (json-object-get object "capabilities" nil))
                (server-info (json-object-get object "serverInfo" nil)))
            (when (and capabilities (not (json-object-p capabilities)))
              (%data-error "LSP initialize capabilities must be a JSON object."))
            (when (and server-info (not (json-object-p server-info)))
              (%data-error "LSP initialize serverInfo must be a JSON object."))
            (setf (lsp-client-capabilities client) (%json-to-data capabilities)
                  (lsp-client-server-info client) (%json-to-data server-info))))
        (%lsp-write-message
         client
         (make-json-object
          (list (cons "jsonrpc" "2.0")
                (cons "method" "initialized")
                (cons "params" (make-json-object nil))))
         :deadline (%lsp-current-deadline client nil))
        (setf (%lsp-client-initialized-p-slot client) t))))
  client)

(defun %lsp-ensure-initialized (client)
  (unless (%lsp-client-initialized-p-slot client)
    (lsp-client-initialize client))
  client)

(defun %lsp-check-result-bytes (client text)
  (let ((bytes (length (sb-ext:string-to-octets text :external-format :utf-8))))
    (when (> bytes +integration-max-result-bytes+)
      (error 'lsp-payload-too-large
             :server-id (%lsp-server-id client)
             :reason (format nil "LSP result of ~D bytes exceeds the integration limit ~D."
                             bytes +integration-max-result-bytes+))))
  text)

(defun %lsp-position-json (value context)
  (%json-object value context)
  (let ((line (json-object-get value "line" nil))
        (character (json-object-get value "character" nil)))
    (unless (and (integerp line) (>= line 0))
      (%data-error "~A line must be a nonnegative integer." context))
    (unless (and (integerp character) (>= character 0))
      (%data-error "~A character must be a nonnegative integer." context))
    (make-json-object (list (cons "line" line)
                            (cons "character" character)))))

(defun %lsp-range-json (value context)
  (%json-object value context)
  (let ((start (json-object-get value "start" nil))
        (end (json-object-get value "end" nil)))
    (unless (and start end)
      (%data-error "~A must contain start and end positions." context))
    (make-json-object
     (list (cons "start" (%lsp-position-json start (format nil "~A start" context)))
           (cons "end" (%lsp-position-json end (format nil "~A end" context)))))))

(defun %lsp-location-json (value context)
  (%json-object value context)
  (let ((uri (or (json-object-get value "uri" nil)
                 (json-object-get value "targetUri" nil)))
        (range (or (json-object-get value "range" nil)
                   (json-object-get value "targetRange" nil))))
    (unless (and (stringp uri) (plusp (length uri)))
      (%data-error "~A must contain a non-empty uri or targetUri." context))
    (unless range
      (%data-error "~A must contain a range or targetRange." context))
    (make-json-object (list (cons "uri" uri)
                            (cons "range" (%lsp-range-json range context))))))

(defun %lsp-locations-json (value)
  (cond
    ((or (null value) (eq value :null))
     (make-json-array nil))
    ((json-object-p value)
     (make-json-array (list (%lsp-location-json value "LSP location"))))
    ((json-array-p value)
     (make-json-array
      (loop for item in (json-array-items value)
            for index from 0
            collect (%lsp-location-json item
                                        (format nil "LSP location ~D" index)))))
    (t (%data-error "LSP locations result must be null, an object, or an array."))))

(defun %lsp-document-symbol-json (value depth)
  (when (> depth 32)
    (%data-error "LSP document symbol nesting exceeds 32."))
  (%json-object value "LSP document symbol")
  (let ((name (json-object-get value "name" nil))
        (kind (json-object-get value "kind" nil))
        (range (json-object-get value "range" nil))
        (selection (json-object-get value "selectionRange" nil))
        (detail (json-object-get value "detail" nil))
        (children (json-object-get value "children" nil))
        (location (json-object-get value "location" nil)))
    (unless (stringp name)
      (%data-error "LSP symbol name must be a string."))
    (unless (integerp kind)
      (%data-error "LSP symbol kind must be an integer."))
    (unless range
      (%data-error "LSP symbol must include range."))
    (unless (or selection location)
      (%data-error "LSP symbol must include selectionRange or location."))
    (unless (or (null detail) (stringp detail))
      (%data-error "LSP symbol detail must be a string."))
    (make-json-object
     (append
      (list (cons "name" name)
            (cons "kind" kind)
            (cons "range" (%lsp-range-json range "LSP symbol range")))
      (when detail (list (cons "detail" detail)))
      (when selection
        (list (cons "selectionRange"
                    (%lsp-range-json selection "LSP symbol selectionRange"))))
      (when location
        (list (cons "location" (%lsp-location-json location "LSP symbol location"))))
      (when (json-array-p children)
        (list (cons "children"
                    (make-json-array
                     (loop for child in (json-array-items children)
                           for index from 0
                           collect (%lsp-document-symbol-json
                                    child (1+ depth)))))))))))

(defun %lsp-document-symbols-json (value)
  (cond
    ((or (null value) (eq value :null)) (make-json-array nil))
    ((json-array-p value)
     (make-json-array
      (loop for item in (json-array-items value)
            for index from 0
            collect (%lsp-document-symbol-json item index))))
    (t (%data-error "LSP document symbols result must be an array or null."))))

(defun %lsp-workspace-symbol-json (value index)
  (%json-object value (format nil "LSP workspace symbol ~D" index))
  (let ((name (json-object-get value "name" nil))
        (kind (json-object-get value "kind" nil))
        (location (json-object-get value "location" nil))
        (container (json-object-get value "containerName" nil)))
    (when (and location (not (json-object-p location)))
      (%data-error "LSP workspace symbol location must be an object."))
    (unless (and (stringp name) (integerp kind))
      (%data-error "LSP workspace symbol requires string name and integer kind."))
    (unless (or (null container) (stringp container))
      (%data-error "LSP workspace symbol containerName must be a string."))
    (make-json-object
     (append
      (list (cons "name" name) (cons "kind" kind))
      (when location
        (list (cons "location" (%lsp-location-json location "LSP workspace symbol location"))))
      (when container (list (cons "containerName" container)))))))

(defun %lsp-workspace-symbols-json (value)
  (cond
    ((or (null value) (eq value :null)) (make-json-array nil))
    ((json-array-p value)
     (make-json-array
      (loop for item in (json-array-items value)
            for index from 0
            collect (%lsp-workspace-symbol-json item index))))
    (t (%data-error "LSP workspace symbols result must be an array or null."))))

(defun %lsp-diagnostic-json (value index)
  (%json-object value (format nil "LSP diagnostic ~D" index))
  (let ((range (json-object-get value "range" nil))
        (message (json-object-get value "message" nil))
        (severity (json-object-get value "severity" nil))
        (source (json-object-get value "source" nil))
        (code (json-object-get value "code" nil)))
    (unless range
      (%data-error "LSP diagnostic must include range."))
    (unless (stringp message)
      (%data-error "LSP diagnostic message must be a string."))
    (when (and severity (not (integerp severity)))
      (%data-error "LSP diagnostic severity must be an integer."))
    (when (and source (not (stringp source)))
      (%data-error "LSP diagnostic source must be a string."))
    (when (and code (not (or (stringp code) (integerp code))))
      (%data-error "LSP diagnostic code must be a string or integer."))
    (make-json-object
     (append
      (list (cons "range" (%lsp-range-json range "LSP diagnostic range"))
            (cons "message" message))
      (when severity (list (cons "severity" severity)))
      (when source (list (cons "source" source)))
      (when code (list (cons "code" code)))))))

(defun %lsp-diagnostics-json (value)
  (cond
    ((or (null value) (eq value :null))
     (make-json-object (list (cons "diagnostics" (make-json-array nil)))))
    ((json-object-p value)
     (let ((items (json-object-get value "items" nil))
           (kind (json-object-get value "kind" nil)))
       (unless (json-array-p items)
         (%data-error "LSP diagnostic report must contain an items array."))
       (when (and kind (not (stringp kind)))
         (%data-error "LSP diagnostic report kind must be a string."))
       (make-json-object
        (append
         (when kind (list (cons "kind" kind)))
         (list (cons "diagnostics"
                     (make-json-array
                      (loop for item in (json-array-items items)
                            for index from 0
                            collect (%lsp-diagnostic-json item index)))))))))
    (t (%data-error "LSP diagnostics result must be an object or null."))))

(defun %lsp-text-document-params (path)
  (make-json-object
   (list (cons "textDocument"
               (make-json-object
                (list (cons "uri" (%pathname-to-file-uri path))))))))

(defun %lsp-position-params (path line character)
  (make-json-object
   (list (cons "textDocument"
               (make-json-object
                (list (cons "uri" (%pathname-to-file-uri path)))))
         (cons "position"
               (make-json-object (list (cons "line" line)
                                       (cons "character" character)))))))

(defun %lsp-require-position (line character)
  (unless (and (integerp line) (>= line 0))
    (%data-error "LSP line must be a nonnegative integer, got ~S." line))
  (unless (and (integerp character) (>= character 0))
    (%data-error "LSP character must be a nonnegative integer, got ~S." character)))

(defun lsp-client-definition (client path line character
                                     &key cancellation-token timeout)
  "Return JSON for LSP definitions at PATH LINE CHARACTER."
  (check-type client lsp-client)
  (%lsp-require-position line character)
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((result (%lsp-request-unlocked
                      client "textDocument/definition"
                      (%lsp-position-params path line character)
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json
                    (make-json-object
                     (list (cons "locations" (%lsp-locations-json result)))))))
        (%lsp-check-result-bytes client json)))))

(defun lsp-client-references (client path line character &key include-declaration
                                                                 cancellation-token timeout)
  "Return JSON for LSP references at PATH LINE CHARACTER."
  (check-type client lsp-client)
  (%lsp-require-position line character)
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((params
               (make-json-object
                (list (cons "textDocument"
                            (make-json-object
                             (list (cons "uri" (%pathname-to-file-uri path)))))
                      (cons "position"
                            (make-json-object (list (cons "line" line)
                                                    (cons "character" character))))
                      (cons "context"
                            (make-json-object
                             (list (cons "includeDeclaration"
                                         (if include-declaration :true :false))))))))
             (result (%lsp-request-unlocked
                      client "textDocument/references" params
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json
                    (make-json-object
                     (list (cons "locations" (%lsp-locations-json result)))))))
        (%lsp-check-result-bytes client json)))))

(defun lsp-client-document-symbols (client path &key cancellation-token timeout)
  "Return JSON for LSP document symbols in PATH."
  (check-type client lsp-client)
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((result (%lsp-request-unlocked
                      client "textDocument/documentSymbol"
                      (%lsp-text-document-params path)
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json
                    (make-json-object
                     (list (cons "symbols" (%lsp-document-symbols-json result)))))))
        (%lsp-check-result-bytes client json)))))

(defun lsp-client-workspace-symbols (client query &key cancellation-token timeout)
  "Return JSON for LSP workspace symbols matching QUERY."
  (check-type client lsp-client)
  (unless (stringp query)
    (%data-error "LSP workspace symbol query must be a string."))
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((result (%lsp-request-unlocked
                      client "workspace/symbol"
                      (make-json-object (list (cons "query" query)))
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json
                    (make-json-object
                     (list (cons "symbols" (%lsp-workspace-symbols-json result)))))))
        (%lsp-check-result-bytes client json)))))

(defun lsp-client-diagnostics (client path &key cancellation-token timeout)
  "Return JSON for LSP pull diagnostics of PATH."
  (check-type client lsp-client)
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (let* ((result (%lsp-request-unlocked
                      client "textDocument/diagnostic"
                      (%lsp-text-document-params path)
                      :cancellation-token cancellation-token
                      :timeout timeout))
             (json (%encode-json (%lsp-diagnostics-json result))))
        (%lsp-check-result-bytes client json)))))
