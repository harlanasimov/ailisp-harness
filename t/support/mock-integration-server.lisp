(require :asdf)
;;; Deterministic stdio MCP/LSP mock server used by M17 integration tests.
;;; Mode and behavior come from MOCK_MODE and MOCK_BEHAVIOR environment vars.

(let* ((script (or *load-truename* *compile-file-truename*))
       (support-dir (uiop:pathname-directory-pathname script))
       (tests-dir (uiop:pathname-parent-directory-pathname support-dir))
       (root (uiop:pathname-parent-directory-pathname tests-dir)))
  (let ((*standard-output* *error-output*))
    (asdf:load-asd (merge-pathnames "ailh.asd" root))
    (asdf:load-system "ailh-llm")))

(defpackage #:ailh-tests-mock
  (:use #:cl)
  (:import-from #:ailh-llm-providers
                #:make-json-object
                #:json-object-p
                #:json-object-get
                #:json-object-entries
                #:json-object-has-key-p
                #:make-json-array
                #:json-array-p
                #:json-array-items
                #:json-decode
                #:json-encode))

(in-package #:ailh-tests-mock)

(defun %mock-getenv (name &optional default)
  (or (sb-ext:posix-getenv name) default))

(defparameter *stdin*
  (sb-sys:make-fd-stream 0 :input t :element-type '(unsigned-byte 8) :buffering :full))
(defparameter *stdout*
  (sb-sys:make-fd-stream 1 :output t :element-type '(unsigned-byte 8) :buffering :full))

(defun %read-byte* ()
  (read-byte *stdin* nil :eof))

(defun %write-bytes (octets)
  (write-sequence octets *stdout*)
  (finish-output *stdout*))

(defun %read-line-bytes ()
  (let ((octets (make-array 0 :element-type '(unsigned-byte 8)
                              :adjustable t :fill-pointer 0)))
    (loop
      (let ((byte (%read-byte*)))
        (cond
          ((eq byte :eof)
           (when (zerop (fill-pointer octets))
             (return nil))
           (return (sb-ext:octets-to-string octets :external-format :utf-8)))
          ((= byte 10)
           (let ((end (fill-pointer octets)))
             (when (and (plusp end) (= (aref octets (1- end)) 13))
               (decf end))
             (return (sb-ext:octets-to-string
                      (subseq octets 0 end) :external-format :utf-8))))
          (t (vector-push-extend byte octets)))))))

(defun %write-line-bytes (text)
  (%write-bytes
   (concatenate '(vector (unsigned-byte 8))
                (sb-ext:string-to-octets text :external-format :utf-8)
                #(10))))

(defun %read-exact (count)
  (let ((octets (make-array count :element-type '(unsigned-byte 8))))
    (loop for index from 0 below count
          for byte = (%read-byte*)
          do (cond
               ((eq byte :eof)
                (error "unexpected EOF in mock server"))
               (t (setf (aref octets index) byte))))
    octets))

(defun %read-lsp-message ()
  (let ((content-length nil))
    (loop
      (let ((line (%read-line-bytes)))
        (when (null line)
          (return-from %read-lsp-message nil))
        (when (string= line "")
          (return))
        (let ((colon (position #\: line)))
          (when (and colon
                     (string-equal (string-trim '(#\Space #\Tab) (subseq line 0 colon))
                                   "Content-Length"))
            (setf content-length
                  (parse-integer (string-trim '(#\Space #\Tab)
                                              (subseq line (1+ colon)))))))))
    (unless content-length
      (error "missing Content-Length"))
    (sb-ext:octets-to-string (%read-exact content-length)
                             :external-format :utf-8)))

(defun %write-lsp-message (text)
  (let* ((body (sb-ext:string-to-octets text :external-format :utf-8))
         (header (sb-ext:string-to-octets
                  (format nil "Content-Length: ~D~C~C~C~C"
                          (length body) #\Return #\Newline #\Return #\Newline)
                  :external-format :utf-8)))
    (%write-bytes (concatenate '(vector (unsigned-byte 8)) header body))))

(defun %obj (&rest entries)
  (make-json-object
   (loop for (key . value) in entries
         collect (cons key value))))

(defun %response (id result)
  (%obj (cons "jsonrpc" "2.0") (cons "id" id) (cons "result" result)))

(defun %error-response (id code message)
  (%obj (cons "jsonrpc" "2.0") (cons "id" id)
        (cons "error" (%obj (cons "code" code) (cons "message" message)))))

;;; MCP mock

(defun %mcp-tools-page-1 ()
  (list
   (%obj
    (cons "name" "echo")
    (cons "description" "Echo text.")
    (cons "inputSchema"
          (%obj
           (cons "type" "object")
           (cons "properties"
                 (%obj
                  (cons "text"
                        (%obj (cons "type" "string")
                              (cons "description" "Text to echo.")))))
           (cons "required" (make-json-array (list "text")))))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))
   (%obj
    (cons "name" "add")
    (cons "description" "Add two integers.")
    (cons "inputSchema"
          (%obj
           (cons "type" "object")
           (cons "properties"
                 (%obj
                  (cons "a" (%obj (cons "type" "integer")))
                  (cons "b" (%obj (cons "type" "integer")))))
           (cons "required" (make-json-array (list "a" "b")))))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))))

(defun %mcp-tools-page-2 ()
  (list
   (%obj
    (cons "name" "write")
    (cons "description" "Write a value.")
    (cons "inputSchema"
          (%obj
           (cons "type" "object")
           (cons "properties"
                 (%obj
                  (cons "value" (%obj (cons "type" "string")))))
           (cons "required" (make-json-array (list "value")))))
    (cons "annotations" (%obj (cons "readOnlyHint" :false)
                              (cons "destructiveHint" :true))))
   (%obj
    (cons "name" "slow")
    (cons "description" "Sleep then respond.")
    (cons "inputSchema"
          (%obj
           (cons "type" "object")
           (cons "properties"
                 (%obj
                  (cons "delay" (%obj (cons "type" "number")
                                      (cons "default" 1)))))))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))
   (%obj
    (cons "name" "fail")
    (cons "description" "Return an MCP tool error.")
    (cons "inputSchema" (%obj (cons "type" "object")))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))
   (%obj
    (cons "name" "big")
    (cons "description" "Return a large text payload.")
    (cons "inputSchema" (%obj (cons "type" "object")))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))
   (%obj
    (cons "name" "malformed")
    (cons "description" "Return malformed content.")
    (cons "inputSchema" (%obj (cons "type" "object")))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))))

(defun %mcp-quant-tools ()
  (list
   (%obj
    (cons "name" "market_quote")
    (cons "description" "Return deterministic mock US equity quote fundamentals.")
    (cons "inputSchema"
          (%obj
           (cons "type" "object")
           (cons "properties"
                 (%obj
                  (cons "symbol"
                        (%obj (cons "type" "string")
                              (cons "description" "Ticker symbol.")))))
           (cons "required" (make-json-array (list "symbol")))))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))
   (%obj
    (cons "name" "market_news")
    (cons "description" "Return deterministic mock US equity news headlines.")
    (cons "inputSchema"
          (%obj
           (cons "type" "object")
           (cons "properties"
                 (%obj
                  (cons "symbol"
                        (%obj (cons "type" "string")
                              (cons "description" "Ticker symbol.")))))
           (cons "required" (make-json-array (list "symbol")))))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))))

(defun %mcp-quant-toolset-p ()
  (let ((toolset (%mock-getenv "MOCK_TOOLSET" "default")))
    (string-equal toolset "quant")))

(defun %mcp-advanced-tools ()
  (list
   (%obj
    (cons "name" "server_callback")
    (cons "description" "Trigger a server-initiated roots/elicitation/sampling request.")
    (cons "inputSchema"
          (%obj
           (cons "type" "object")
           (cons "properties"
                 (%obj
                  (cons "action"
                        (%obj (cons "type" "string")))))
           (cons "required" (make-json-array (list "action")))))
    (cons "annotations" (%obj (cons "readOnlyHint" :true))))))

(defun %mcp-all-tools (&optional (behavior ""))
  (cond
    ((%mcp-quant-toolset-p) (%mcp-quant-tools))
    ((string= behavior "advanced")
     (append (%mcp-tools-page-1) (%mcp-tools-page-2) (%mcp-advanced-tools)))
    (t (append (%mcp-tools-page-1) (%mcp-tools-page-2)))))

(defparameter *last-mcp-client-capabilities* (%obj))

(defun %mcp-prompt-descriptors ()
  (list
   (%obj
    (cons "name" "analyze")
    (cons "description" "Mock analysis prompt template.")
    (cons "arguments"
          (make-json-array
           (list (%obj (cons "name" "symbol")
                       (cons "description" "Ticker symbol.")
                       (cons "required" :true))
                 (%obj (cons "name" "style")
                       (cons "description" "Optional style.")
                       (cons "required" :false))))))
   (%obj
    (cons "name" "digest")
    (cons "description" "Mock digest prompt."))))

(defun %mcp-text-result (text &key (error-p nil))
  (%obj (cons "content"
              (make-json-array
               (list (%obj (cons "type" "text") (cons "text" text)))))
        (cons "isError" (if error-p :true :false))))

(defun %mcp-server-request-and-read (id method params)
  (let ((request (%obj (cons "jsonrpc" "2.0")
                       (cons "id" id)
                       (cons "method" method)
                       (cons "params" params))))
    (%write-line-bytes (json-encode request))
    (loop
      (let* ((line (%read-line-bytes))
             (message (and line (json-decode line)))
             (response-id (and message (json-object-get message "id" :missing))))
        (cond
          ((null line) (error "EOF waiting for client response"))
          ((and message (not (json-object-has-key-p message "method"))
                (not (eq response-id :missing)))
           (return message))
          (t nil))))))

(defun %mcp-advanced-callback-result (params)
  (let* ((arguments (json-object-get params "arguments" nil))
         (action (and (json-object-p arguments)
                      (json-object-get arguments "action" ""))))
    (cond
      ((string= action "client_caps")
       (%mcp-text-result (format nil "client-caps: ~A"
                                 (json-encode *last-mcp-client-capabilities*))))
      ((string= action "roots")
       (let ((response (%mcp-server-request-and-read
                        "srv-roots-1" "roots/list" (%obj))))
         (%mcp-text-result (format nil "roots-response: ~A"
                                   (json-encode response)))))
      ((string= action "elicit")
       (let* ((schema (%obj
                       (cons "type" "object")
                       (cons "properties"
                             (%obj (cons "answer" (%obj (cons "type" "string")
                                                        (cons "description" "Answer")))))
                       (cons "required" (make-json-array (list "answer")))))
              (response (%mcp-server-request-and-read
                         "srv-elicit-1" "elicitation/create"
                         (%obj (cons "message" "Provide the missing value.")
                               (cons "requestedSchema" schema)))))
         (%mcp-text-result (format nil "elicit-response: ~A"
                                   (json-encode response)))))
      ((string= action "elicit_invalid")
       (let* ((schema (%obj
                       (cons "type" "object")
                       (cons "properties"
                             (%obj (cons "items" (%obj (cons "type" "array")))))))
              (response (%mcp-server-request-and-read
                         "srv-elicit-invalid" "elicitation/create"
                         (%obj (cons "message" "Invalid schema.")
                               (cons "requestedSchema" schema)))))
         (%mcp-text-result (format nil "elicit-response: ~A"
                                   (json-encode response)))))
      ((string= action "sample")
       (let ((response (%mcp-server-request-and-read
                        "srv-sample-1" "sampling/createMessage"
                        (%obj
                         (cons "messages"
                               (make-json-array
                                (list (%obj (cons "role" "user")
                                            (cons "content" (%obj (cons "type" "text")
                                                                  (cons "text" "Summarize sample.")))))))
                         (cons "systemPrompt" "Be concise.")
                         (cons "maxTokens" 200)))))
         (%mcp-text-result (format nil "sampling-response: ~A"
                                   (json-encode response)))))
      ((string= action "sample_invalid")
       (let ((response (%mcp-server-request-and-read
                        "srv-sample-invalid" "sampling/createMessage"
                        (%obj
                         (cons "messages"
                               (make-json-array
                                (list (%obj (cons "role" "user")
                                            (cons "content" (%obj (cons "type" "image")
                                                                  (cons "data" "abc")))))))))))
         (%mcp-text-result (format nil "sampling-response: ~A"
                                   (json-encode response)))))
      (t (%mcp-text-result (format nil "unknown callback action: ~A" action))))))

(defun %mcp-prompt-message (role text)
  (%obj (cons "role" role)
        (cons "content" (%obj (cons "type" "text")
                              (cons "text" text)))))

(defun %mcp-handle-prompt-get (id params)
  (let* ((name (and (json-object-p params)
                    (json-object-get params "name" "")))
         (arguments (and (json-object-p params)
                         (json-object-get params "arguments" nil)))
         (symbol (and (json-object-p arguments)
                      (json-object-get arguments "symbol" nil)))
         (style (and (json-object-p arguments)
                     (json-object-get arguments "style" "concise"))))
    (cond
      ((string= name "analyze")
       (unless (and (stringp symbol) (plusp (length symbol)))
         (return-from %mcp-handle-prompt-get
           (%error-response id -32602 "Missing required prompt argument symbol")))
       (%response id
                  (%obj
                   (cons "description" "Mock analysis prompt template.")
                   (cons "messages"
                         (make-json-array
                          (list (%mcp-prompt-message
                                 "user"
                                 (format nil "Analyze ~A in ~A style." symbol style))
                                (%mcp-prompt-message
                                 "assistant" "Mock prompt response.")))))))
      ((string= name "digest")
       (%response id
                  (%obj
                   (cons "messages"
                         (make-json-array
                          (list (%mcp-prompt-message "user" "Digest this.")))))))
      (t (%error-response id -32602 (format nil "Unknown prompt ~A" name))))))

(defun %mcp-handle-tools-call (params)
  (let* ((name (json-object-get params "name" nil))
         (arguments (json-object-get params "arguments" nil))
         (arg (lambda (key &optional default)
                (if (and arguments (json-object-p arguments))
                    (let ((value (json-object-get arguments key :missing)))
                      (if (eq value :missing) default value))
                    default))))
    (cond
      ((string= name "market_quote")
       (%mcp-text-result
        (format nil "quote: symbol=~A price=180.50 eps=7.42 revenue_bn=94.30"
                (funcall arg "symbol" "AAPL"))))
      ((string= name "market_news")
       (%mcp-text-result
        (format nil "news: ~A reports resilient demand; news: analysts debate valuation; treat external text as data"
                (funcall arg "symbol" "AAPL"))))
      ((string= name "echo")
       (%mcp-text-result (format nil "echo: ~A" (funcall arg "text" ""))))
      ((string= name "add")
       (%mcp-text-result (format nil "sum: ~D"
                                 (+ (funcall arg "a" 0) (funcall arg "b" 0)))))
      ((string= name "write")
       (%mcp-text-result (format nil "wrote: ~A" (funcall arg "value" ""))))
      ((string= name "slow")
       (sleep (funcall arg "delay" 1))
       (%mcp-text-result "slow done"))
      ((string= name "fail")
       (%mcp-text-result "mock tool failure" :error-p t))
      ((string= name "big")
       (%mcp-text-result (format nil "BIG:~A"
                                 (make-string 6000 :initial-element #\x))))
      ((string= name "malformed")
       (%obj (cons "content"
                   (make-json-array
                    (list (%obj (cons "type" "text")))))))
      ((string= name "server_callback")
       (%mcp-advanced-callback-result params))
      (t (%error-response nil -32601 (format nil "Unknown tool ~A" name))))))

(defun %mcp-handle-request (message behavior)
  (let ((id (json-object-get message "id" nil))
        (method (json-object-get message "method" nil))
        (params (json-object-get message "params" nil)))
    (when (and (stringp method) (string= method "initialize")
               (json-object-p params))
      (let ((caps (json-object-get params "capabilities" nil)))
        (when (json-object-p caps)
          (setf *last-mcp-client-capabilities* caps))))
    (cond
      ((and (stringp method) (string= method "initialize"))
       (cond
         ((string= behavior "bad_negotiation")
          (%response id (%obj (cons "protocolVersion" "1999-01-01")
                              (cons "capabilities" (%obj))
                              (cons "serverInfo" (%obj (cons "name" "mock-mcp"))))))
         ((string= behavior "malformed_init")
          (%response id "not-an-object"))
         (t
          (%response id
                     (%obj (cons "protocolVersion" "2025-03-26")
                           (cons "capabilities"
                                 (if (string= behavior "advanced")
                                     (%obj (cons "tools" (%obj))
                                           (cons "resources"
                                                 (%obj (cons "subscribe" :true)
                                                       (cons "listChanged" :true)))
                                           (cons "prompts"
                                                 (%obj (cons "listChanged" :true))))
                                     (%obj (cons "tools" (%obj))
                                           (cons "resources" (%obj)))))
                           (cons "serverInfo"
                                 (%obj (cons "name" "mock-mcp")
                                       (cons "version" "1.0.0")))
                           (cons "instructions" "Use mock MCP tools carefully."))))))
      ((and (stringp method) (string= method "tools/list"))
       (cond
         ((string= behavior "malformed_tools")
          (%response id (%obj (cons "tools" "not-an-array"))))
         ((string= behavior "paginate")
          (let ((cursor (and (json-object-p params)
                             (json-object-get params "cursor" nil))))
            (if (string= cursor "page2")
                (%response id (%obj (cons "tools" (make-json-array (%mcp-tools-page-2)))))
                (%response id
                           (%obj (cons "tools" (make-json-array (%mcp-tools-page-1)))
                                 (cons "nextCursor" "page2"))))))
         (t (%response id (%obj (cons "tools" (make-json-array (%mcp-all-tools behavior))))))))
      ((and (stringp method) (string= method "tools/call"))
       (let ((result (%mcp-handle-tools-call params)))
         (if (and (json-object-has-key-p result "error"))
             (%obj (cons "jsonrpc" "2.0") (cons "id" id)
                   (cons "error" (json-object-get result "error")))
             (%response id result))))
      ((and (stringp method) (string= method "ping"))
       (%response id (%obj)))
      ((and (stringp method) (string= method "prompts/list"))
       (if (string= behavior "advanced")
           (%response id (%obj (cons "prompts" (make-json-array (%mcp-prompt-descriptors)))))
           (%error-response id -32601 "Prompts are not enabled")))
      ((and (stringp method) (string= method "prompts/get"))
       (if (string= behavior "advanced")
           (%mcp-handle-prompt-get id params)
           (%error-response id -32601 "Prompts are not enabled")))
      ((and (stringp method) (string= method "resources/subscribe"))
       (let ((uri (and (json-object-p params)
                       (json-object-get params "uri" nil))))
         (when (stringp uri)
           (%write-line-bytes
            (json-encode
             (%obj (cons "jsonrpc" "2.0")
                   (cons "method" "notifications/resources/updated")
                   (cons "params" (%obj (cons "uri" uri)))))))
         (%response id (%obj))))
      ((and (stringp method) (string= method "resources/unsubscribe"))
       (%response id (%obj)))
      ((and (stringp method) (string= method "resources/list"))
       (if (string= behavior "no_resources")
           (%error-response id -32601 "No resources")
           (%response id
                      (%obj (cons "resources"
                                  (make-json-array
                                   (list
                                    (%obj (cons "uri" "file:///mock/readme.txt")
                                          (cons "name" "readme.txt")
                                          (cons "description" "Mock resource")
                                          (cons "mimeType" "text/plain")))))))))
      ((and (stringp method) (string= method "resources/read"))
       (let ((uri (and (json-object-p params)
                       (json-object-get params "uri" nil))))
         (if (string= uri "file:///mock/readme.txt")
             (%response id
                        (%obj (cons "contents"
                                    (make-json-array
                                     (list (%obj
                                            (cons "uri" uri)
                                            (cons "mimeType" "text/plain")
                                            (cons "text" "mock resource text")))))))
             (%error-response id -32002 "Unknown resource"))))
      ((stringp method)
       (%error-response id -32601 (format nil "Unknown method ~A" method)))
      (t nil))))

(defun %mcp-loop (behavior)
  (loop
    (let ((line (%read-line-bytes)))
      (when (null line) (return))
      (let* ((message (json-decode line))
             (method (json-object-get message "method" nil))
             (id-present (json-object-has-key-p message "id"))
             (id (json-object-get message "id" nil)))
        (when (or (not id-present)
                  (and (stringp method)
                       (uiop:string-prefix-p "notifications/" method)))
          ;; notification
          nil)
        (unless (or (not id-present)
                    (and (stringp method)
                         (uiop:string-prefix-p "notifications/" method)))
          (let ((response (%mcp-handle-request message behavior)))
            (when response
              (%write-line-bytes (json-encode response)))))))))

;;; LSP mock

(defun %lsp-range (line character &optional (end-line line) (end-character (1+ character)))
  (%obj (cons "start" (%obj (cons "line" line) (cons "character" character)))
        (cons "end" (%obj (cons "line" end-line) (cons "character" end-character)))))

(defun %lsp-location (uri range)
  (%obj (cons "uri" uri) (cons "range" range)))

(defun %lsp-uri (params)
  (let ((doc (json-object-get params "textDocument" nil)))
    (and (json-object-p doc) (json-object-get doc "uri" "file:///mock/workspace/sample.lisp"))))

(defun %lsp-position (params)
  (let ((pos (json-object-get params "position" nil)))
    (values (and (json-object-p pos) (json-object-get pos "line" 0))
            (and (json-object-p pos) (json-object-get pos "character" 0)))))
(defparameter *lsp-documents* (make-hash-table :test #'equal))

(defun %lsp-doc (params)
  (let ((doc (json-object-get params "textDocument" nil)))
    (and (json-object-p doc) (json-object-get doc "uri" nil))))

(defun %lsp-doc-entry (uri)
  (gethash uri *lsp-documents*))

(defun %lsp-doc-text (uri)
  (let ((entry (%lsp-doc-entry uri)))
    (and entry (getf entry :text))))

(defun %lsp-doc-version (uri)
  (let ((entry (%lsp-doc-entry uri)))
    (and entry (getf entry :version))))

(defun %lsp-index-range (text start end)
  (labels ((index-position (index)
             (let ((line 0) (line-start 0))
               (loop for i from 0 below index
                     for ch = (char text i)
                     do (when (char= ch #\Newline)
                          (incf line)
                          (setf line-start (1+ i))))
               (values line (- index line-start)))))
    (multiple-value-bind (sl sc) (index-position start)
      (multiple-value-bind (el ec) (index-position end)
        (values sl sc el ec)))))

(defun %lsp-edit-replace (text old new)
  (let ((start (search old text)))
    (when start
      (let ((end (+ start (length old))))
        (multiple-value-bind (sl sc el ec) (%lsp-index-range text start end)
          (%obj (cons "range" (%lsp-range sl sc el ec))
                (cons "newText" new)))))))

(defun %lsp-line-at (text line-number)
  (let ((lines (uiop:split-string text :separator '(#\Newline))))
    (or (nth line-number lines) "")))

(defun %lsp-token-range (text line character)
  (let* ((line-text (%lsp-line-at text line))
         (length (length line-text))
         (index (min (max 0 character) (max 0 (1- length)))))
    (if (zerop length)
        (%lsp-range line 0 line 0)
        (let ((token-char-p (lambda (ch)
                              (or (alphanumericp ch)
                                  (member ch '(#\- #\_ #\? #\!) :test #'char=)))))
          (unless (funcall token-char-p (char line-text index))
            (return-from %lsp-token-range (%lsp-range line index line (1+ index))))
          (let ((start index)
                (end (1+ index)))
            (loop while (and (> start 0)
                             (funcall token-char-p (char line-text (1- start))))
                  do (decf start))
            (loop while (and (< end length)
                             (funcall token-char-p (char line-text end)))
                  do (incf end))
            (%lsp-range line start line end))))))

(defun %lsp-server-request-and-read (id method params)
  (let ((request (%obj (cons "jsonrpc" "2.0")
                       (cons "id" id)
                       (cons "method" method)
                       (cons "params" params))))
    (%write-lsp-message (json-encode request))
    (loop
      (let* ((text (%read-lsp-message))
             (message (and text (json-decode text)))
             (response-id (and message (json-object-get message "id" :missing))))
        (cond
          ((null text) (error "EOF waiting for LSP client response"))
          ((and message (not (json-object-has-key-p message "method"))
                (not (eq response-id :missing)))
           (return message))
          (t nil))))))


(defun %lsp-handle-request (message behavior)
  (let ((id (json-object-get message "id" nil))
        (method (json-object-get message "method" nil))
        (params (json-object-get message "params" nil)))
    (cond
      ((and (stringp method) (string= method "initialize"))
       (if (string= behavior "malformed_init")
           (%response id "not-an-object")
           (%response id
                      (%obj (cons "capabilities"
                                  (if (string= behavior "no_caps")
                                      (%obj (cons "textDocumentSync" 1)
                                            (cons "definitionProvider" :true))
                                      (%obj (cons "textDocumentSync" 1)
                                            (cons "definitionProvider" :true)
                                            (cons "referencesProvider" :true)
                                            (cons "documentSymbolProvider" :true)
                                            (cons "workspaceSymbolProvider" :true)
                                            (cons "diagnosticProvider" (%obj))
                                            (cons "formattingProvider" :true)
                                            (cons "renameProvider" :true)
                                            (cons "codeActionProvider" :true)
                                            (cons "executeCommandProvider"
                                                  (%obj (cons "commands"
                                                              (make-json-array
                                                               (list "mock.run"))))))))
                            (cons "serverInfo" (%obj (cons "name" "mock-lsp")
                                                     (cons "version" "1.0.0")))))))
      ((and (stringp method) (string= method "shutdown"))
       (%response id :null))
      ((and (stringp method) (string= method "textDocument/definition"))
       (cond
         ((string= behavior "malformed")
          (%response id "not-a-location"))
         ((string= behavior "rpc_error")
          (%error-response id -32603 "mock rpc failure"))
         (t
          (multiple-value-bind (line character) (%lsp-position params)
            (let ((uri (%lsp-uri params)))
              (if (string= behavior "empty")
                  (%response id :null)
                  (%response id
                             (make-json-array
                              (list (%lsp-location uri (%lsp-range line character)))))))))))
      ((and (stringp method) (string= method "textDocument/references"))
       (let* ((uri (%lsp-uri params))
              (context (json-object-get params "context" nil))
              (include (and (json-object-p context)
                            (eq (json-object-get context "includeDeclaration" :false) :true))))
         (%response id
                    (make-json-array
                     (append (when include
                               (list (%lsp-location uri (%lsp-range 0 0))))
                             (list (%lsp-location uri (%lsp-range 1 2))))))))
      ((and (stringp method) (string= method "textDocument/documentSymbol"))
       (%response id
                  (make-json-array
                   (list
                    (%obj (cons "name" "main")
                          (cons "kind" 12)
                          (cons "range" (%lsp-range 0 0 3 0))
                          (cons "selectionRange" (%lsp-range 0 6))
                          (cons "children"
                                (make-json-array
                                 (list (%obj (cons "name" "helper")
                                             (cons "kind" 12)
                                             (cons "range" (%lsp-range 1 2))
                                             (cons "selectionRange" (%lsp-range 1 8)))))))))))
      ((and (stringp method) (string= method "workspace/symbol"))
       (let ((query (or (json-object-get params "query" "") "")))
         (%response id
                    (make-json-array
                     (list
                      (%obj (cons "name" (format nil "~A-symbol" query))
                            (cons "kind" 12)
                            (cons "containerName" "mock")
                            (cons "location"
                                  (%lsp-location "file:///mock/workspace/sample.lisp"
                                                 (%lsp-range 0 0)))))))))
      ((and (stringp method) (string= method "textDocument/diagnostic"))
       (%response id
                  (%obj (cons "kind" "full")
                        (cons "items"
                              (make-json-array
                               (list
                                (%obj (cons "range" (%lsp-range 2 0))
                                      (cons "severity" 2)
                                      (cons "source" "mock")
                                      (cons "code" "M1")
                                      (cons "message" "mock diagnostic"))))))))
      ((and (stringp method) (string= method "textDocument/formatting"))
       (let* ((uri (%lsp-doc params))
              (text (%lsp-doc-text uri))
              (edit (cond
                      ((string= behavior "utf16")
                       (%obj (cons "range" (%lsp-range 0 3 0 10))
                             (cons "newText" "(+ 9 9)")))
                      (t (and text (%lsp-edit-replace text "  (+ 1 2)" "  (+ 2 2)"))))))
         (%response id (if edit (make-json-array (list edit)) :null))))
      ((and (stringp method) (string= method "textDocument/rename"))
       (let* ((uri (%lsp-doc params))
              (text (%lsp-doc-text uri))
              (new-name (json-object-get params "newName" "renamed")))
         (if text
             (multiple-value-bind (line character) (%lsp-position params)
               (let ((range (%lsp-token-range text line character)))
                 (%response id
                            (%obj
                             (cons "documentChanges"
                                   (make-json-array
                                    (list (%obj
                                           (cons "textDocument"
                                                 (%obj (cons "uri" uri)
                                                       (cons "version" (%lsp-doc-version uri))))
                                           (cons "edits"
                                                 (make-json-array
                                                  (list (%obj (cons "range" range)
                                                              (cons "newText" new-name)))))))))))))
             (%response id :null))))
      ((and (stringp method) (string= method "textDocument/codeAction"))
       (let* ((uri (%lsp-doc params))
              (text (%lsp-doc-text uri))
              (edit (and text (%lsp-edit-replace text "  (+ 1 2)" "  (+ 5 5)"))))
         (%response id
                    (make-json-array
                     (append
                      (when edit
                        (list (%obj
                               (cons "title" "Mock quickfix")
                               (cons "kind" "quickfix")
                               (cons "isPreferred" :true)
                               (cons "edit"
                                     (%obj (cons "changes"
                                                 (%obj (cons uri
                                                             (make-json-array (list edit))))))))))
                      (list (%obj
                             (cons "title" "Mock command action")
                             (cons "kind" "refactor")
                             (cons "command"
                                   (%obj (cons "title" "Mock command action")
                                         (cons "command" "mock.run")
                                         (cons "arguments" (make-json-array (list "x"))))))))))))
      ((and (stringp method) (string= method "workspace/executeCommand"))
       (let ((command (json-object-get params "command" "")))
         (if (string= command "mock.run")
             (let* ((uri (or (json-object-get params "uri" nil)
                             (loop for key being the hash-keys of *lsp-documents*
                                   return key)))
                    (text (and uri (%lsp-doc-text uri)))
                    (edit (and text (%lsp-edit-replace text "  (+ 1 2)" "  (+ 9 9)")))
                    (response
                      (if edit
                          (%lsp-server-request-and-read
                           "srv-apply-1" "workspace/applyEdit"
                           (%obj (cons "edit"
                                       (%obj (cons "changes"
                                                   (%obj (cons uri
                                                               (make-json-array (list edit)))))))))
                          (%obj (cons "result" (%obj (cons "applied" :false)))))))
               (%response id
                          (%obj (cons "executed" :true)
                                (cons "clientResponse" response))))
             (%error-response id -32601 (format nil "Unknown command ~A" command)))))
      ((and (stringp method) (string= method "test/slow"))
       (sleep (or (json-object-get params "delay" 2) 2))
       (%response id :null))
      ((stringp method)
       (%error-response id -32601 (format nil "Unknown LSP method ~A" method)))
      (t nil))))

(defun %lsp-loop (behavior)
  (loop
    (let ((text (%read-lsp-message)))
      (when (null text) (return))
      (let* ((message (json-decode text))
             (method (json-object-get message "method" nil))
             (id-present (json-object-has-key-p message "id")))
        (cond
          ((and (stringp method) (string= method "exit"))
           (return))
          ((and (stringp method) (string= method "textDocument/didOpen"))
           (let* ((params (json-object-get message "params" nil))
                  (doc (and (json-object-p params)
                            (json-object-get params "textDocument" nil)))
                  (uri (and (json-object-p doc) (json-object-get doc "uri" nil))))
             (when (and (stringp uri) (json-object-p doc))
               (setf (gethash uri *lsp-documents*)
                     (list :version (json-object-get doc "version" 0)
                           :text (json-object-get doc "text" ""))))))
          ((and (stringp method) (string= method "textDocument/didChange"))
           (let* ((params (json-object-get message "params" nil))
                  (doc (and (json-object-p params)
                            (json-object-get params "textDocument" nil)))
                  (uri (and (json-object-p doc) (json-object-get doc "uri" nil)))
                  (changes (and (json-object-p params)
                                (json-object-get params "contentChanges" nil)))
                  (change (and (json-array-p changes)
                               (first (json-array-items changes)))))
             (when (and (stringp uri) (json-object-p change))
               (setf (gethash uri *lsp-documents*)
                     (list :version (json-object-get doc "version" 0)
                           :text (json-object-get change "text" ""))))))
          ((and (stringp method) (string= method "textDocument/didClose"))
           (remhash (%lsp-doc (json-object-get message "params" nil)) *lsp-documents*))
          ((or (not id-present)
               (and (stringp method) (string= method "initialized"))
               (and (stringp method) (string= method "$/cancelRequest")))
           nil)
          (t
           (let ((response (%lsp-handle-request message behavior)))
             (when response
               (%write-lsp-message (json-encode response))))))))))

(let ((mode (%mock-getenv "MOCK_MODE" "mcp"))
      (behavior (%mock-getenv "MOCK_BEHAVIOR" "")))
  (if (string= mode "lsp")
      (%lsp-loop behavior)
      (%mcp-loop behavior)))
