(in-package #:lisp-harness.tests)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-bsd-sockets))

(in-suite :lisp-harness.llm.providers)

;;; Test utilities

(defun %condition-of-type (type thunk)
  (handler-case
      (progn
        (funcall thunk)
        nil)
    (condition (condition)
      (if (typep condition type)
          condition
          (error "Unexpected condition of type ~S: ~A" (type-of condition) condition)))))

(defun %json-get (object &rest keys)
  (let ((current object))
    (dolist (key keys current)
      (setf current
            (cond
              ((json-object-p current)
               (if (stringp key) (json-object-get current key) nil))
              ((json-array-p current)
               (if (and (integerp key) (< -1 key (length (json-array-items current))))
                   (nth key (json-array-items current))
                   nil))
              (t nil))))))

(defun %json-first (array)
  (and (json-array-p array)
       (first (json-array-items array))))

(defun %find-header (headers name)
  (http-header-value headers name))

(defun %test-secret ()
  "sk-test-secret-value-12345")

(defun %test-credential-reference ()
  (make-environment-credential-reference :variable "LISP_HARNESS_TEST_KEY"))

(defun %test-credential-provider (&optional (secret (%test-secret)))
  (make-memory-credential-provider
   :credentials (list (cons (%test-credential-reference) secret))))

(defun %test-tool-definition ()
  (make-tool-definition
   :id :echo
   :description "Echo text"
   :parameters (list (make-tool-parameter :name :text
                                          :type :string
                                          :description "Text to echo"
                                          :required-p t)
                     (make-tool-parameter :name :max-count
                                          :type :integer
                                          :description "Maximum count"))))

(defun %test-request (&key (provider-model "test-model") (stream-p nil)
                            messages tools)
  (declare (ignore stream-p))
  (make-completion-request
   :model provider-model
   :messages (or messages
                 (list (make-system-message "be brief")
                       (make-user-message "hello")))
   :tools (or tools (list (%test-tool-definition)))
   :temperature 0.25
   :max-tokens 128))

;;; Mock HTTP/SSE server

(defclass <mock-http-server> ()
  ((listener :initarg :listener :reader %mock-listener)
   (port :initarg :port :reader mock-server-port)
   (handler :initarg :handler :reader %mock-handler)
   (requests :initform nil :accessor %mock-requests)
   (mutex :initform (sb-thread:make-mutex :name "mock-server") :reader %mock-mutex)
   (connections :initform nil :accessor %mock-connections)
   (stopped-p :initform nil :accessor %mock-stopped-p)
   (thread :initform nil :accessor %mock-thread)))

(defun %mock-read-line (stream)
  (let ((line (read-line stream nil nil)))
    (when (and line (plusp (length line))
               (char= (char line (1- (length line))) #\Return))
      (setf line (subseq line 0 (1- (length line)))))
    line))

(defun %mock-read-request (stream)
  (let ((request-line (%mock-read-line stream)))
    (when (or (null request-line) (zerop (length request-line)))
      (return-from %mock-read-request nil))
    (let* ((parts (remove "" (uiop:split-string request-line :separator '(#\Space))
                          :test #'string=))
           (method (first parts))
           (path (second parts))
           (headers '()))
      (loop
        (let ((line (%mock-read-line stream)))
          (when (or (null line) (zerop (length line)))
            (return))
          (let ((colon (position #\: line)))
            (when colon
              (push (cons (string-trim '(#\Space #\Tab) (subseq line 0 colon))
                          (string-trim '(#\Space #\Tab) (subseq line (1+ colon))))
                    headers)))))
      (setf headers (nreverse headers))
      (let* ((length-header (http-header-value headers "content-length"))
             (length (if length-header (parse-integer length-header) 0))
             (body (if (plusp length)
                       (let ((buffer (make-string length))
                             (position 0))
                         (loop while (< position length)
                               for read = (read-sequence buffer stream :start position)
                               do (when (zerop read) (return))
                                  (incf position read))
                         (subseq buffer 0 position))
                       "")))
        (list :method method :path path :headers headers :body body)))))

(defun %mock-serve-connection (server connection)
  (unwind-protect
       (handler-case
           (let ((stream (sb-bsd-sockets:socket-make-stream
                          connection
                          :input t
                          :output t
                          :buffering :full
                          :external-format :utf-8)))
             (unwind-protect
                  (let ((request (%mock-read-request stream)))
                    (when request
                      (sb-thread:with-mutex ((%mock-mutex server))
                        (setf (%mock-requests server)
                              (append (%mock-requests server) (list request))))
                      (funcall (%mock-handler server) request stream)))
               (ignore-errors (finish-output stream))
               (ignore-errors (close stream))))
         (error () nil))
    (sb-thread:with-mutex ((%mock-mutex server))
      (setf (%mock-connections server)
            (remove connection (%mock-connections server))))
    (ignore-errors (sb-bsd-sockets:socket-close connection))))

(defun start-mock-server (handler)
  (let* ((listener (make-instance 'sb-bsd-sockets:inet-socket
                                  :type :stream
                                  :protocol :tcp)))
    (sb-bsd-sockets:socket-bind listener #(127 0 0 1) 0)
    (sb-bsd-sockets:socket-listen listener 16)
    (multiple-value-bind (address port) (sb-bsd-sockets:socket-name listener)
      (declare (ignore address))
      (let ((server (make-instance '<mock-http-server>
                                   :listener listener
                                   :port port
                                   :handler handler)))
        (setf (%mock-thread server)
              (sb-thread:make-thread
               (lambda ()
                 (loop until (%mock-stopped-p server)
                       do (handler-case
                              (when (sb-sys:wait-until-fd-usable
                                     (sb-bsd-sockets:socket-file-descriptor listener)
                                     :input 0.05)
                                (let ((connection (sb-bsd-sockets:socket-accept listener)))
                                  (unless (%mock-stopped-p server)
                                    (sb-thread:with-mutex ((%mock-mutex server))
                                      (setf (%mock-connections server)
                                            (cons connection (%mock-connections server))))
                                    (sb-thread:make-thread
                                     (lambda ()
                                       (%mock-serve-connection server connection))
                                     :name "mock-http-connection"))))
                            (error () nil))))
               :name "mock-http-accept"))
        server))))

(defun stop-mock-server (server)
  (setf (%mock-stopped-p server) t)
  (ignore-errors (sb-bsd-sockets:socket-close (%mock-listener server)))
  (let ((thread (%mock-thread server)))
    (when (and thread (sb-thread:thread-alive-p thread))
      (handler-case
          (sb-ext:with-timeout 1
            (sb-thread:join-thread thread))
        (error () nil))))
  (let ((connections nil))
    (sb-thread:with-mutex ((%mock-mutex server))
      (setf connections (%mock-connections server)
            (%mock-connections server) nil))
    (dolist (connection connections)
      (ignore-errors (sb-bsd-sockets:socket-close connection))))
  server)

(defmacro with-mock-server ((var handler) &body body)
  `(let ((,var (start-mock-server ,handler)))
     (unwind-protect
          (progn ,@body)
       (stop-mock-server ,var))))

(defun mock-server-requests (server)
  (sb-thread:with-mutex ((%mock-mutex server))
    (copy-list (%mock-requests server))))

(defun mock-server-url (server &optional path)
  (format nil "http://127.0.0.1:~D~A" (mock-server-port server) (or path "")))

(defun mock-status-text (status)
  (case status
    (200 "OK")
    (201 "Created")
    (400 "Bad Request")
    (401 "Unauthorized")
    (403 "Forbidden")
    (404 "Not Found")
    (413 "Payload Too Large")
    (429 "Too Many Requests")
    (500 "Internal Server Error")
    (503 "Service Unavailable")
    (otherwise "Status")))

(defun mock-write-response (stream &key (status 200) headers body)
  (format stream "HTTP/1.1 ~D ~A~C~C" status (mock-status-text status) #\Return #\Newline)
  (let ((all-headers (append headers
                             (list (cons "Content-Length"
                                         (format nil "~D" (length (or body ""))))
                                   (cons "Connection" "close")))))
    (dolist (header all-headers)
      (format stream "~A: ~A~C~C" (car header) (cdr header) #\Return #\Newline)))
  (format stream "~C~C" #\Return #\Newline)
  (when body
    (write-string body stream))
  (finish-output stream))

(defun mock-write-sse-headers (stream &key (status 200) headers)
  (format stream "HTTP/1.1 ~D ~A~C~C" status (mock-status-text status) #\Return #\Newline)
  (let ((all-headers (append headers
                             (list (cons "Content-Type" "text/event-stream")
                                   (cons "Cache-Control" "no-cache")
                                   (cons "Connection" "close")))))
    (dolist (header all-headers)
      (format stream "~A: ~A~C~C" (car header) (cdr header) #\Return #\Newline)))
  (format stream "~C~C" #\Return #\Newline)
  (finish-output stream))

(defun mock-sse-event (stream data &key event)
  (when event
    (format stream "event: ~A~C~C" event #\Return #\Newline))
  (dolist (line (uiop:split-string data :separator '(#\Newline)))
    (format stream "data: ~A~C~C" line #\Return #\Newline))
  (format stream "~C~C" #\Return #\Newline)
  (finish-output stream))

(defun mock-sse-comment (stream text)
  (format stream ": ~A~C~C~C~C" text #\Return #\Newline #\Return #\Newline)
  (finish-output stream))

(defun %request-json (request)
  (json-decode (getf request :body)))

(defun %deepseek-provider (&key (url-base nil) server
                                (credential-provider (%test-credential-provider))
                                (transport (make-curl-http-transport))
                                timeout idle-timeout
                                headers attribution-headers
                                diagnostics
                                (auth-header-name "x-api-key")
                                (auth-prefix "")
                                model-capabilities)
  (let ((base-url (or url-base (mock-server-url server))))
    (apply #'make-deepseek-provider
           (append (list :id :deepseek-test
                         :base-url base-url
                         :endpoint "/v1/messages"
                         :model "deepseek-chat"
                         :credential-reference (%test-credential-reference)
                         :credential-provider credential-provider
                         :transport transport
                         :headers headers
                         :attribution-headers attribution-headers
                         :diagnostics diagnostics
                         :auth-header-name auth-header-name
                         :auth-prefix auth-prefix)
                   (when timeout (list :timeout timeout))
                   (when idle-timeout (list :idle-timeout idle-timeout))
                   (when model-capabilities (list :model-capabilities model-capabilities))))))

(defun %openai-provider (&key (url-base nil) server
                             (credential-provider (%test-credential-provider))
                             (transport (make-curl-http-transport))
                             timeout idle-timeout
                             headers attribution-headers
                             diagnostics
                             (include-stream-usage t)
                             model-capabilities)
  (let ((base-url (or url-base (mock-server-url server))))
    (apply #'make-openai-compatible-provider
           (append (list :id :openai-test
                         :base-url base-url
                         :endpoint "/chat/completions"
                         :model "gpt-test"
                         :credential-reference (%test-credential-reference)
                         :credential-provider credential-provider
                         :transport transport
                         :headers headers
                         :attribution-headers attribution-headers
                         :diagnostics diagnostics
                         :include-stream-usage include-stream-usage)
                   (when timeout (list :timeout timeout))
                   (when idle-timeout (list :idle-timeout idle-timeout))
                   (when model-capabilities (list :model-capabilities model-capabilities))))))

;;; JSON tests

(test providers-json-decode-encode-and-errors
  (let* ((decoded (json-decode "{\"a\": [1, 2.5, true, false, null, \"x\\n\\u263A\"], \"b\": {\"c\": -3e2}}"))
         (array (%json-get decoded "a"))
         (obj (%json-get decoded "b")))
    (is (json-object-p decoded))
    (is (json-object-has-key-p decoded "a"))
    (is (not (json-object-has-key-p decoded "missing")))
    (is (null (%json-get decoded "missing")))
    (is (json-array-p array))
    (is (= 6 (length (json-array-items array))))
    (is (= 1 (first (json-array-items array))))
    (is (= 2.5 (second (json-array-items array))))
    (is (eq :true (third (json-array-items array))))
    (is (eq :false (fourth (json-array-items array))))
    (is (eq :null (fifth (json-array-items array))))
    (is (string= (format nil "x~C~C" #\Newline (code-char #x263A))
                 (sixth (json-array-items array))))
    (is (= -300.0d0 (%json-get obj "c")))
    (let ((encoded (json-encode decoded)))
      (is (string= encoded (json-encode (json-decode encoded))))))
  (is (string= "{\"a\":1}" (json-encode (json-decode "{ \"a\" : 1 }"))))
  (is (string= "[1,2,3]" (json-encode (json-decode "[1,2,3]"))))
  (is (string= "\"\\\"\\\\\\n\\u0001\"" (json-encode (format nil "\"\\~C~C" #\Newline (code-char 1)))))
  (signals invalid-json (json-decode "{bad"))
  (signals invalid-json (json-decode "{\"a\":1} trailing"))
  (signals invalid-json (json-decode "[1,]"))
  (signals invalid-json (json-decode "01"))
  (signals invalid-json (json-decode "\"\\uD800\""))
  (signals invalid-json (json-decode "[[[[1]]]]" :max-depth 2))
  (signals json-error (json-encode (list :a 1 2)))
  (let ((condition (%condition-of-type 'invalid-json (lambda () (json-decode "{\"a\":}")))))
    (is (not (null condition)))
    (is (integerp (json-error-position condition)))))

;;; Credential tests

(test providers-credential-references-and-providers
  (let* ((env-ref (make-environment-credential-reference :variable "TEST_CRED_KEY"))
         (named-ref (make-named-credential-reference :name "local-key"))
         (env-provider (make-environment-credential-provider
                        :getenv-function (lambda (name)
                                           (if (string= name "TEST_CRED_KEY")
                                               "env-secret-value"
                                               nil)))))
    (is (eq :environment (getf (credential-reference-description env-ref) :kind)))
    (is (string= "env:TEST_CRED_KEY" (credential-reference-label env-ref)))
    (is (string= "credential:local-key" (credential-reference-label named-ref)))
    (is (string= "env-secret-value" (resolve-credential env-provider env-ref)))
    (is (null (credential-provider-resolve env-provider named-ref)))
    (let ((missing (%condition-of-type 'credential-not-found
                                       (lambda () (resolve-credential env-provider named-ref)))))
      (is (not (null missing)))
      (is (typep missing 'provider-authentication-error))
      (is (string= "credential:local-key" (credential-not-found-reference-label missing)))
      (is (not (search "env-secret" (princ-to-string missing)))))
    (let ((empty-provider (make-environment-credential-provider
                           :getenv-function (lambda (name)
                                              (declare (ignore name))
                                              ""))))
      (signals credential-not-found (resolve-credential empty-provider env-ref)))
    (let ((bad-provider (make-environment-credential-provider
                         :getenv-function (lambda (name)
                                            (declare (ignore name))
                                            42))))
      (signals credential-provider-unavailable
        (resolve-credential bad-provider env-ref)))
    (signals invalid-credential-reference
      (make-environment-credential-reference :variable ""))
    (signals invalid-credential-reference
      (make-environment-credential-reference :variable "BAD VAR"))
    (let ((memory (make-memory-credential-provider
                   :credentials (list (cons env-ref "memory-secret")
                                      (cons "other" "other-secret")))))
      (is (string= "memory-secret" (resolve-credential memory env-ref)))
      (is (string= "other-secret"
                   (resolve-credential memory (make-named-credential-reference :name "other"))))
      (let ((raw-error (%condition-of-type 'invalid-credential-reference
                                          (lambda ()
                                            (resolve-credential memory "raw-secret-value")))))
        (is (not (null raw-error)))
        (is (not (search "raw-secret-value" (princ-to-string raw-error))))))
    (is (string= "Bearer [REDACTED]!" (redact-secret "Bearer abc123!" "abc123")))
    (is (string= "x-[REDACTED]-y" (redact-secrets "x-s1-y" (list nil "s1"))))))

(test providers-credential-context-installation
  (let* ((context (make-context))
         (provider (%test-credential-provider)))
    (is (null (context-credential-provider context)))
    (install-credential-provider context provider)
    (is (eq provider (context-credential-provider context)))
    (is (eq provider (context-get context +credential-provider-context-key+)))))

;;; Configuration and diagnostics tests

(test providers-config-validation-summary-and-selection
  (let* ((memory (%test-credential-provider))
         (recording (make-recording-diagnostics))
         (provider (make-provider-from-config
                    (list :kind :deepseek
                          :id :configured
                          :base-url "http://127.0.0.1:9"
                          :model "deepseek-chat"
                          :credential-env "LISP_HARNESS_TEST_KEY"
                          :app-name "Lisp Harness Tests"
                          :app-url "https://example.invalid/harness"
                          :headers '(("X-Custom" . "value"))
                          :timeout 20
                          :idle-timeout 5)
                    :credential-provider memory
                    :diagnostics recording)))
    (is (typep provider '<deepseek-provider>))
    (is (eq :configured (provider-id provider)))
    (is (string= "http://127.0.0.1:9" (http-provider-base-url provider)))
    (is (string= "deepseek-chat" (http-provider-model provider)))
    (is (string= "LISP_HARNESS_TEST_KEY"
                 (environment-credential-reference-variable
                  (http-provider-credential-reference provider))))
    (is (string= "Lisp Harness Tests"
                 (cdr (assoc "X-Title" (http-provider-attribution-headers provider) :test #'string=))))
    (is (string= "https://example.invalid/harness"
                 (cdr (assoc "HTTP-Referer" (http-provider-attribution-headers provider) :test #'string=))))
    (is (eq recording (http-provider-diagnostics provider)))
    (is (provider-credential-available-p provider))
    (let ((summary (provider-config-summary provider)))
      (is (eq :deepseek (getf summary :kind)))
      (is (eq :configured (getf summary :provider-id)))
      (is (eq :environment (getf (getf summary :credential) :kind)))
      (is (string= "LISP_HARNESS_TEST_KEY" (getf (getf summary :credential) :variable)))
      (is (not (search (%test-secret) (prin1-to-string summary))))
      (is (member "X-Custom" (getf summary :headers) :test #'string=))
      (is (member "X-Title" (getf summary :attribution-headers) :test #'string=))
      (is (member "deepseek-chat" (getf summary :model-capabilities) :test #'string=)))
    (is (provider-diagnostics provider :info "safe diagnostic" :data '(:count 1)))
    (is (= 1 (length (recording-diagnostics-entries recording))))
    (is (not (search (%test-secret)
                     (prin1-to-string (recording-diagnostics-entries recording)))))
    (let* ((context (make-context))
           (context-diagnostics (make-recording-diagnostics))
           (context-memory (make-memory-credential-provider
                            :credentials (list (cons "CONFIG_KEY" "context-secret")))))
      (context-set context +diagnostics-context-key+ context-diagnostics)
      (install-credential-provider context context-memory)
      (let ((installed (install-provider-from-config
                        context
                        (list :kind :openai-compatible
                              :id :installed-openai
                              :base-url "http://127.0.0.1:9"
                              :model "gpt-test"
                              :credential-name "CONFIG_KEY"
                              :include-stream-usage nil))))
        (is (typep installed '<openai-compatible-provider>))
        (is (eq installed (resolve-provider context :installed-openai)))
        (is (eq context-diagnostics (http-provider-diagnostics installed)))
        (is (not (null (context-credential-provider context))))
        (is (provider-credential-available-p installed))
        (is (string= "context-secret"
                     (resolve-credential (http-provider-credential-provider installed)
                                         (http-provider-credential-reference installed))))))
    (signals duplicate-provider
      (let ((context (make-context)))
        (install-provider-from-config context '(:kind :deepseek :id :dup
                                                :credential-env "K"))
        (install-provider-from-config context '(:kind :deepseek :id :dup
                                                :credential-env "K"))))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :unknown)))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :deepseek :unknown-key 1)))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :deepseek :credential-env "A"
                                                :credential-name "B")))
    (let ((raw-condition (%condition-of-type
                          'invalid-credential-reference
                          (lambda ()
                            (make-provider-from-config
                             (list :kind :deepseek
                                   :credential-reference "sk-raw-config-secret"))))))
      (is (not (search "sk-raw-config-secret" (princ-to-string raw-condition)))))
    (let ((raw-env-condition (%condition-of-type
                              'invalid-credential-reference
                              (lambda ()
                                (make-provider-from-config
                                 (list :kind :deepseek
                                       :credential-env "sk-raw-config-secret"))))))
      (is (not (null raw-env-condition))))
    (dolist (bad-header '(("Authorization" . "sentinel-auth-value-1")
                          ("X-Api-Key" . "sentinel-api-key-value-2")
                          ("X-Auth-Token" . "sentinel-auth-token-value-3")
                          ("Cookie" . "sentinel-cookie-value-4")
                          ("X-Custom-Secret" . "sentinel-custom-secret-value-5")))
      (let ((condition (%condition-of-type
                        'invalid-provider-config
                        (lambda ()
                          (make-provider-from-config
                           (list :kind :deepseek
                                 :base-url "http://127.0.0.1:9"
                                 :credential-env "K"
                                 :headers (list bad-header)))))))
        (is (not (null condition)))
        (is (not (search (cdr bad-header) (princ-to-string condition))))))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :deepseek :timeout 1 :idle-timeout 2)))
    (let ((raw-direct (%condition-of-type
                       'invalid-credential-reference
                       (lambda ()
                         (make-deepseek-provider :credential-reference "sk-direct-raw-secret")))))
      (is (not (null raw-direct)))
      (is (not (search "sk-direct-raw-secret" (princ-to-string raw-direct)))))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :deepseek :include-stream-usage t)))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :openai-compatible :api-version "x")))))

(test providers-model-capabilities
  (let ((catalog (deepseek-default-model-capabilities)))
    (is (= 2 (length catalog)))
    (let ((capability (find "deepseek-reasoner" catalog
                            :key #'model-capability-model :test #'string=)))
      (is (not (null capability)))
      (is (model-capability-supports-reasoning-p capability))
      (is (model-capability-supports-tools-p capability))
      (is (= 131072 (model-capability-context-window capability))))
    (let ((provider (make-deepseek-provider
                     :credential-reference (%test-credential-reference)
                     :credential-provider (%test-credential-provider))))
      (is (= 2 (length (provider-model-capabilities provider))))
      (is (not (eq (deepseek-default-model-capabilities)
                   (provider-model-capabilities provider))))
      (is (not (null (provider-model-capability provider "deepseek-chat"))))
      (is (null (provider-model-capability provider "missing"))))
    (signals invalid-provider-config (make-model-capability :model ""))
    (signals invalid-provider-config
      (make-model-capability :model "m" :context-window 0))
    (signals invalid-provider-config
      (make-model-capability :model "m" :supports-tools-p "yes"))
    (signals invalid-provider-config
      (make-http-request :url "http://127.0.0.1:1/has space"))
    (signals invalid-provider-config
      (make-http-request :url "http://127.0.0.1:1/" :headers '(("Bad Header" . "x"))))))

;;; DeepSeek non-stream tests

(test deepseek-messages-non-stream-request-response
  (let* ((response-json
           (json-encode
            (json-decode
             (format nil
                     "{\"id\":\"msg_1\",\"type\":\"message\",\"role\":\"assistant\",\"model\":\"deepseek-chat\",\"content\":[{\"type\":\"thinking\",\"thinking\":\"plan\"},{\"type\":\"text\",\"text\":\"hello\"},{\"type\":\"tool_use\",\"id\":\"call_1\",\"name\":\"echo\",\"input\":{\"text\":\"hi\"}}],\"stop_reason\":\"tool_use\",\"usage\":{\"input_tokens\":10,\"output_tokens\":5}}"))))
         (provider nil))
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response
                          stream
                          :status 200
                          :headers '(("Content-Type" . "application/json")
                                     ("X-Request-Id" . "req-deepseek-1"))
                          :body response-json)))
      (setf provider (%deepseek-provider :server server))
      (let* ((request (%test-request :provider-model "deepseek-chat"))
             (response (provider-complete provider request))
             (recorded (first (mock-server-requests server)))
             (wire (%request-json recorded))
             (tools (%json-get wire "tools"))
             (tool (%json-first tools)))
        (is (string= "POST" (getf recorded :method)))
        (is (string= "/v1/messages" (getf recorded :path)))
        (is (string= (%test-secret)
                     (%find-header (getf recorded :headers) "x-api-key")))
        (is (string= "2023-06-01"
                     (%find-header (getf recorded :headers) "anthropic-version")))
        (is (string= "application/json"
                     (%find-header (getf recorded :headers) "accept")))
        (is (not (null (%find-header (getf recorded :headers) "user-agent"))))
        (is (string= "deepseek-chat" (%json-get wire "model")))
        (is (= 128 (%json-get wire "max_tokens")))
        (is (eq :false (%json-get wire "stream")))
        (is (string= "be brief" (%json-get wire "system")))
        (is (string= "user" (%json-get wire "messages" 0 "role")))
        (is (string= "hello" (%json-get wire "messages" 0 "content")))
        (is (= 0.25 (%json-get wire "temperature")))
        (is (string= "echo" (%json-get tool "name")))
        (is (string= "Echo text" (%json-get tool "description")))
        (is (string= "object" (%json-get tool "input_schema" "type")))
        (is (string= "string" (%json-get tool "input_schema" "properties" "text" "type")))
        (is (string= "text" (%json-get tool "input_schema" "required" 0)))
        (is (string= "integer" (%json-get tool "input_schema" "properties" "max-count" "type")))
        (is (eq :tool-calls (completion-response-finish-reason response)))
        (is (string= "deepseek-chat" (completion-response-model response)))
        (is (= 10 (token-usage-prompt-tokens (completion-response-usage response))))
        (is (= 5 (token-usage-completion-tokens (completion-response-usage response))))
        (is (= 15 (token-usage-total-tokens (completion-response-usage response))))
        (let* ((message (completion-response-message response))
               (blocks (message-content-blocks message)))
          (is (string= "hello" (message-content message)))
          (is (equal '(:reasoning :text :tool-call)
                     (mapcar #'content-block-kind blocks)))
          (is (string= "plan" (reasoning-block-text (first blocks))))
          (is (= 1 (length (message-tool-calls message))))
          (let ((call (first (message-tool-calls message))))
            (is (string= "call_1" (tool-call-id call)))
            (is (eq :echo (tool-call-name call)))
            (is (equal '(:text "hi") (tool-call-arguments call)))))))))

(test deepseek-messages-tool-results-and-history
  (let* ((assistant (make-assistant-message
                     "calling"
                     :tool-calls (list (make-tool-call :id "c1" :name :echo :arguments '(:text "a"))
                                       (make-tool-call :id "c2" :name :echo :arguments '(:text "b")))))
         (messages (list (make-user-message "run")
                         assistant
                         (make-tool-message "one" :tool-call-id "c1" :tool-name :echo)
                         (make-tool-message "two" :tool-call-id "c2" :tool-name :echo)))
         (provider nil))
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response
                          stream :status 200
                          :body "{\"model\":\"deepseek-chat\",\"content\":[{\"type\":\"text\",\"text\":\"ok\"}],\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}")))
      (setf provider (%deepseek-provider :server server))
      (provider-complete provider (%test-request :provider-model "deepseek-chat" :messages messages))
      (let* ((wire (%request-json (first (mock-server-requests server))))
             (wire-messages (%json-get wire "messages")))
        (is (= 3 (length (json-array-items wire-messages))))
        (let* ((assistant-json (second (json-array-items wire-messages)))
               (assistant-content (%json-get assistant-json "content")))
          (is (string= "assistant" (%json-get assistant-json "role")))
          (is (json-array-p assistant-content))
          (is (string= "text" (%json-get assistant-content 0 "type")))
          (is (string= "calling" (%json-get assistant-content 0 "text")))
          (is (string= "tool_use" (%json-get assistant-content 1 "type")))
          (is (string= "c1" (%json-get assistant-content 1 "id")))
          (is (string= "echo" (%json-get assistant-content 1 "name")))
          (is (equal "a" (%json-get assistant-content 1 "input" "text")))
          (is (string= "c2" (%json-get assistant-content 2 "id"))))
        (let* ((tool-user (third (json-array-items wire-messages)))
               (content (%json-get tool-user "content")))
          (is (string= "user" (%json-get tool-user "role")))
          (is (json-array-p content))
          (is (= 2 (length (json-array-items content))))
          (is (string= "tool_result" (%json-get content 0 "type")))
          (is (string= "c1" (%json-get content 0 "tool_use_id")))
          (is (string= "one" (%json-get content 0 "content")))
          (is (string= "c2" (%json-get content 1 "tool_use_id")))
          (is (string= "two" (%json-get content 1 "content"))))))))

(test deepseek-messages-http-errors-redaction-and-retry-after
  (labels ((call-with-response (status headers body)
             (let (provider)
               (with-mock-server (server
                                  (lambda (request stream)
                                    (declare (ignore request))
                                    (mock-write-response stream :status status
                                                                  :headers headers
                                                                  :body body)))
                 (setf provider (%deepseek-provider :server server))
                 (provider-complete provider (%test-request :provider-model "deepseek-chat"))))))
    (let ((condition (handler-case
                         (call-with-response 401 '(("Content-Type" . "application/json")
                                                  ("X-Request-Id" . "req-auth"))
                                           (format nil "{\"error\":{\"type\":\"authentication_error\",\"message\":\"Invalid key ~A\"}}" (%test-secret)))
                       (provider-error (c) c))))
      (is (typep condition 'provider-authentication-error))
      (is (string= "req-auth" (provider-error-request-id condition)))
      (is (not (search (%test-secret) (provider-error-message condition))))
      (is (search "[REDACTED]" (provider-error-message condition))))
    (let ((condition (handler-case
                         (call-with-response 429 '(("Content-Type" . "application/json")
                                                  ("Retry-After" . "7"))
                                           "{\"error\":{\"message\":\"slow down\",\"type\":\"rate_limit_error\"}}")
                       (provider-rate-limit-error (c) c))))
      (is (not (null condition)))
      (is (= 7 (provider-rate-limit-error-retry-after condition))))
    (let ((condition (handler-case
                         (call-with-response 429 '(("Content-Type" . "application/json")
                                                  ("Retry-After" . "Wed, 21 Oct 2015 07:28:00 GMT"))
                                           "{\"error\":{\"message\":\"slow down\"}}")
                       (provider-rate-limit-error (c) c))))
      (is (not (null condition)))
      (is (= 0 (provider-rate-limit-error-retry-after condition))))
    (let ((condition (handler-case
                         (call-with-response 400 '(("Content-Type" . "application/json"))
                                           "{\"error\":{\"type\":\"invalid_request_error\",\"code\":\"context_length_exceeded\",\"message\":\"maximum context length exceeded\"}}")
                       (provider-context-overflow-error (c) c))))
      (is (not (null condition)))
      (is (eq :context-length-exceeded (provider-error-code condition))))
    (let ((condition (handler-case
                         (call-with-response 413 '(("Content-Type" . "application/json"))
                                           "{\"error\":{\"message\":\"request too large\"}}")
                       (provider-context-overflow-error (c) c))))
      (is (not (null condition)))
      (is (eq :context-overflow (provider-error-code condition))))
    (let ((condition (handler-case
                         (call-with-response 503 '(("Content-Type" . "application/json"))
                                           "{\"error\":{\"message\":\"overloaded\"}}")
                       (provider-transient-error (c) c))))
      (is (not (null condition)))
      (is (= 503 (provider-error-status-code condition))))))

(test deepseek-messages-transport-protocol-error
  (let (provider)
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request stream))
                         ;; Closing without response headers triggers protocol failure.
                         nil))
      (setf provider (%deepseek-provider :server server))
      (let ((condition (handler-case
                           (provider-complete provider (%test-request :provider-model "deepseek-chat"))
                         (provider-error (c) c))))
        (is (typep condition 'provider-response-error))
        (is (eq :malformed-response (provider-error-code condition))))))
  (let ((provider (%deepseek-provider
                   :url-base "http://127.0.0.1:9"
                   :transport (make-curl-http-transport :executable "/no/such/curl"))))
    (let ((condition (handler-case
                         (provider-complete provider (%test-request :provider-model "deepseek-chat"))
                       (provider-error (c) c))))
      (is (typep condition 'provider-unexpected-error))
      (is (eq :transport-unavailable (provider-error-code condition))))))

;;; DeepSeek stream tests

(defun %deepseek-stream-handler (events &key (status 200) headers (delay 0))
  (lambda (request stream)
    (declare (ignore request))
    (if (/= status 200)
        (mock-write-response stream :status status :headers headers :body "")
        (progn
          (mock-write-sse-headers stream :status status :headers headers)
          (dolist (event events)
            (when (and delay (plusp delay))
              (sleep delay))
            (cond
              ((stringp event)
               (mock-sse-event stream event))
              ((eq (first event) :comment)
               (mock-sse-comment stream (second event)))
              ((eq (first event) :event)
               (mock-sse-event stream (third event) :event (second event)))
              ((eq (first event) :raw)
               (write-string (second event) stream)
               (finish-output stream))))))))

(test deepseek-stream-blocks-tools-usage-and-v2-adapter
  (let* ((events
           (list
            "{\"type\":\"message_start\",\"message\":{\"id\":\"m1\",\"model\":\"deepseek-chat\",\"usage\":{\"input_tokens\":4,\"output_tokens\":0}}}"
            "{\"type\":\"ping\"}"
            "{\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}"
            "{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hel\"}}"
            "{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"lo\"}}"
            "{\"type\":\"content_block_stop\",\"index\":0}"
            "{\"type\":\"content_block_start\",\"index\":1,\"content_block\":{\"type\":\"thinking\",\"thinking\":\"\"}}"
            "{\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"rea\"}}"
            "{\"type\":\"content_block_stop\",\"index\":1}"
            "{\"type\":\"content_block_start\",\"index\":2,\"content_block\":{\"type\":\"tool_use\",\"id\":\"call_1\",\"name\":\"echo\",\"input\":{}}}"
            "{\"type\":\"content_block_delta\",\"index\":2,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{\\\"text\\\":\\\"h\"}}"
            "{\"type\":\"content_block_delta\",\"index\":2,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"i\\\"}\"}}"
            "{\"type\":\"content_block_stop\",\"index\":2}"
            "{\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"tool_use\"},\"usage\":{\"output_tokens\":7}}"
            "{\"type\":\"message_stop\"}"))
         (provider nil))
    (with-mock-server (server (%deepseek-stream-handler events))
      (setf provider (%deepseek-provider :server server))
      (let* ((request (%test-request :provider-model "deepseek-chat"))
             (stream (provider-stream provider request))
             (accumulator (collect-llm-stream-accumulator stream)))
        (is (assistant-stream-accumulator-terminal-p accumulator))
        (is (eq :tool-calls (assistant-stream-accumulator-finish-reason accumulator)))
        (let ((usage (assistant-stream-accumulator-usage accumulator)))
          (is (not (null usage)))
          (is (= 4 (token-usage-prompt-tokens usage)))
          (is (= 7 (token-usage-completion-tokens usage)))
          (is (= 11 (token-usage-total-tokens usage))))
        (let* ((message (assistant-stream-accumulator-message accumulator))
               (blocks (assistant-stream-accumulator-blocks accumulator)))
          (is (string= "Hello" (message-content message)))
          (is (equal '(:text :reasoning :tool-call)
                     (mapcar #'content-block-kind blocks)))
          (is (string= "rea" (reasoning-block-text (second blocks))))
          (let ((call (first (message-tool-calls message))))
            (is (string= "call_1" (tool-call-id call)))
            (is (eq :echo (tool-call-name call)))
            (is (equal '(:text "hi") (tool-call-arguments call)))))
        (let ((kinds (mapcar #'stream-event-kind
                             (assistant-stream-accumulator-events accumulator))))
          (is (member :block-start kinds))
          (is (member :block-end kinds))
          (is (member :text-delta kinds))
          (is (member :reasoning-delta kinds))
          (is (member :tool-call-delta kinds))
          (is (member :usage kinds))
          (is (eq :stream-finish (car (last kinds)))))
        (is (string= "text/event-stream"
                     (%find-header (getf (first (mock-server-requests server)) :headers)
                                   "accept"))))
      (let* ((request (%test-request :provider-model "deepseek-chat"))
             (stream (provider-stream-v2 provider request))
             (accumulator (collect-llm-stream-accumulator stream)))
        (is (eq :tool-calls (assistant-stream-accumulator-finish-reason accumulator)))
        (is (string= "Hello" (message-content (assistant-stream-accumulator-message accumulator))))))))

(test deepseek-stream-errors-incomplete-and-http
  (labels ((collect-error (events)
             (let (provider)
               (with-mock-server (server (%deepseek-stream-handler events))
                 (setf provider (%deepseek-provider :server server))
                 (handler-case
                     (progn
                       (collect-llm-stream (provider-stream provider
                                                           (%test-request :provider-model "deepseek-chat")))
                       nil)
                   (condition (c) c))))))
    (let ((condition (collect-error
                      (list "{\"type\":\"message_start\",\"message\":{\"id\":\"m\",\"model\":\"deepseek-chat\"}}"
                            "{\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}"
                            "{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"hi\"}}"))))
      (is (typep condition 'provider-transient-error))
      (is (eq :incomplete-stream (provider-error-code condition))))
    (let ((condition (collect-error (list "not-json"))))
      (is (typep condition 'provider-response-error))
      (is (eq :malformed-stream (provider-error-code condition))))
    (let ((condition (collect-error
                      (list "{\"type\":\"message_start\",\"message\":{\"id\":\"m\",\"model\":\"deepseek-chat\"}}"
                            "{\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"tool_use\",\"id\":\"c1\",\"name\":\"echo\",\"input\":{}}}"
                            "{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{bad\"}}"
                            "{\"type\":\"content_block_stop\",\"index\":0}"))))
      (is (typep condition 'provider-response-error))
      (is (eq :malformed-tool-arguments (provider-error-code condition))))
    (let ((condition (collect-error
                      (list "{\"type\":\"message_start\",\"message\":{\"id\":\"m\",\"model\":\"deepseek-chat\"}}"
                            (format nil
                                    "{\"type\":\"error\",\"error\":{\"type\":\"rate_limit_error\",\"message\":\"limit ~A\"}}"
                                    (%test-secret))))))
      (is (typep condition 'provider-rate-limit-error))
      (is (not (search (%test-secret) (provider-error-message condition))))
      (is (search "[REDACTED]" (provider-error-message condition))))
    (let ((condition (collect-error
                      (list "{\"type\":\"message_start\",\"message\":{\"id\":\"m\",\"model\":\"deepseek-chat\"}}"
                            "{\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"weird\"}}"
                            "{\"type\":\"message_stop\"}"))))
      (is (typep condition 'provider-response-error))
      (is (eq :malformed-response (provider-error-code condition))))
    (let (provider)
      (with-mock-server (server
                         (lambda (request stream)
                           (declare (ignore request))
                           (mock-write-response stream :status 429
                                                          :headers '(("Content-Type" . "application/json")
                                                                     ("Retry-After" . "3"))
                                                          :body "{\"error\":{\"message\":\"wait\"}}")))
        (setf provider (%deepseek-provider :server server))
        (let ((condition (handler-case
                             (provider-stream provider (%test-request :provider-model "deepseek-chat"))
                           (provider-rate-limit-error (c) c))))
          (is (not (null condition)))
          (is (= 3 (provider-rate-limit-error-retry-after condition))))))))

(test deepseek-stream-idle-timeout-cancellation-and-total-timeout
  (let (provider)
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-sse-headers stream)
                         (sleep 0.6)))
      (setf provider (%deepseek-provider :server server :timeout 1.0 :idle-timeout 0.15))
      (let ((condition (handler-case
                           (collect-llm-stream (provider-stream provider
                                                               (%test-request :provider-model "deepseek-chat")))
                         (provider-timeout-error (c) c))))
        (is (not (null condition)))
        (is (eq :idle-timeout (provider-error-code condition))))))
  (let (provider)
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-sse-headers stream)
                         (handler-case
                             (loop repeat 40
                                   do (sleep 0.08)
                                      (mock-sse-comment stream "ping"))
                           (error () nil))))
      (setf provider (%deepseek-provider :server server :timeout 0.35 :idle-timeout 0.25))
      (let ((condition (handler-case
                           (collect-llm-stream (provider-stream provider
                                                               (%test-request :provider-model "deepseek-chat")))
                         (provider-timeout-error (c) c))))
        (is (not (null condition)))
        (is (eq :total-timeout (provider-error-code condition))))))
  (let (provider)
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-sse-headers stream)
                         (mock-sse-event stream "{\"type\":\"message_start\",\"message\":{\"id\":\"m\",\"model\":\"deepseek-chat\"}}")
                         (mock-sse-event stream "{\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}")
                         (mock-sse-event stream "{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"first\"}}")
                         (handler-case
                             (loop repeat 100
                                   do (sleep 0.05)
                                      (mock-sse-comment stream "ping"))
                           (error () nil))))
      (setf provider (%deepseek-provider :server server :timeout 5 :idle-timeout 2))
      (let* ((stream (provider-stream provider (%test-request :provider-model "deepseek-chat")))
             (event (llm-stream-next stream)))
        (is (not (null event)))
        (llm-stream-cancel stream)
        (let ((condition (handler-case (llm-stream-next stream)
                           (llm-stream-cancelled (c) c))))
          (is (not (null condition))))
        (llm-stream-close stream)))))

;;; OpenAI-compatible tests

(defun %openai-json-response (&key content reasoning tool-calls finish-reason model usage)
  (json-encode
   (json-decode
    (with-output-to-string (out)
      (format out "{\"id\":\"chatcmpl-1\",\"model\":\"~A\",\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\""
              (or model "gpt-test"))
      (when content
        (format out ",\"content\":~A" (json-encode content)))
      (when reasoning
        (format out ",\"reasoning_content\":~A" (json-encode reasoning)))
      (when tool-calls
        (format out ",\"tool_calls\":[")
        (loop for call in tool-calls
              for first = t then nil
              do (unless first (write-char #\, out))
                 (format out "{\"id\":~A,\"type\":\"function\",\"function\":{\"name\":~A,\"arguments\":~A}}"
                         (json-encode (getf call :id))
                         (json-encode (getf call :name))
                         (json-encode (getf call :arguments))))
        (write-char #\] out))
      (format out "},\"finish_reason\":~A}],\"usage\":{\"prompt_tokens\":~D,\"completion_tokens\":~D,\"total_tokens\":~D}}"
              (json-encode (or finish-reason "stop"))
              (or (getf usage :prompt) 0)
              (or (getf usage :completion) 0)
              (or (getf usage :total) 0))))))

(test openai-compatible-non-stream-request-response-and-history
  (let* ((provider nil)
         (response-json (%openai-json-response
                         :content "Hi"
                         :reasoning "thinking"
                         :tool-calls (list (list :id "call_a" :name "echo"
                                                 :arguments "{\"text\":\"hi\"}"))
                         :finish-reason "tool_calls"
                         :model "gpt-test"
                         :usage '(:prompt 3 :completion 2 :total 5))))
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response stream :status 200
                                                       :headers '(("Content-Type" . "application/json"))
                                                       :body response-json)))
      (setf provider (%openai-provider :server server))
      (let* ((request (%test-request :provider-model "gpt-test"))
             (response (provider-complete provider request))
             (recorded (first (mock-server-requests server)))
             (wire (%request-json recorded))
             (tool (%json-first (%json-get wire "tools"))))
        (is (string= "/chat/completions" (getf recorded :path)))
        (is (string= (format nil "Bearer ~A" (%test-secret))
                     (%find-header (getf recorded :headers) "authorization")))
        (is (string= "gpt-test" (%json-get wire "model")))
        (is (eq :false (%json-get wire "stream")))
        (is (= 0.25 (%json-get wire "temperature")))
        (is (= 128 (%json-get wire "max_tokens")))
        (is (null (%json-get wire "stream_options")))
        (is (string= "system" (%json-get wire "messages" 0 "role")))
        (is (string= "be brief" (%json-get wire "messages" 0 "content")))
        (is (string= "user" (%json-get wire "messages" 1 "role")))
        (is (string= "function" (%json-get tool "type")))
        (is (string= "echo" (%json-get tool "function" "name")))
        (is (string= "object" (%json-get tool "function" "parameters" "type")))
        (is (string= "text" (%json-get tool "function" "parameters" "required" 0)))
        (is (eq :tool-calls (completion-response-finish-reason response)))
        (is (string= "gpt-test" (completion-response-model response)))
        (is (= 3 (token-usage-prompt-tokens (completion-response-usage response))))
        (is (= 2 (token-usage-completion-tokens (completion-response-usage response))))
        (is (= 5 (token-usage-total-tokens (completion-response-usage response))))
        (let* ((message (completion-response-message response))
               (blocks (message-content-blocks message)))
          (is (string= "Hi" (message-content message)))
          (is (equal '(:reasoning :text :tool-call)
                     (mapcar #'content-block-kind blocks)))
          (is (string= "thinking" (reasoning-block-text (first blocks))))
          (let ((call (first (message-tool-calls message))))
            (is (string= "call_a" (tool-call-id call)))
            (is (eq :echo (tool-call-name call)))
            (is (equal '(:text "hi") (tool-call-arguments call))))))))
  (let* ((provider nil)
         (assistant (make-assistant-message
                     "calling"
                     :tool-calls (list (make-tool-call :id "c1" :name :echo
                                                       :arguments '(:text "a" :max-count 2)))))
         (messages (list (make-user-message "run")
                         assistant
                         (make-tool-message "result" :tool-call-id "c1" :tool-name :echo))))
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response stream :status 200
                                                       :body "{\"model\":\"gpt-test\",\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":\"ok\"},\"finish_reason\":\"stop\"}],\"usage\":{\"prompt_tokens\":1,\"completion_tokens\":1,\"total_tokens\":2}}")))
      (setf provider (%openai-provider :server server))
      (provider-complete provider (%test-request :provider-model "gpt-test" :messages messages))
      (let* ((wire (%request-json (first (mock-server-requests server))))
             (wire-messages (%json-get wire "messages"))
             (assistant-json (second (json-array-items wire-messages)))
             (tool-json (third (json-array-items wire-messages))))
        (is (string= "assistant" (%json-get assistant-json "role")))
        (is (string= "calling" (%json-get assistant-json "content")))
        (is (string= "c1" (%json-get assistant-json "tool_calls" 0 "id")))
        (is (string= "echo" (%json-get assistant-json "tool_calls" 0 "function" "name")))
        (let ((args (json-decode (%json-get assistant-json "tool_calls" 0 "function" "arguments"))))
          (is (string= "a" (json-object-get args "text")))
          (is (= 2 (json-object-get args "max-count"))))
        (is (string= "tool" (%json-get tool-json "role")))
        (is (string= "c1" (%json-get tool-json "tool_call_id")))
        (is (string= "result" (%json-get tool-json "content")))))))

(test openai-compatible-errors-and-finish-reasons
  (labels ((call-with-response (status headers body)
             (let (provider)
               (with-mock-server (server
                                  (lambda (request stream)
                                    (declare (ignore request))
                                    (mock-write-response stream :status status
                                                                  :headers headers
                                                                  :body body)))
                 (setf provider (%openai-provider :server server))
                 (provider-complete provider (%test-request :provider-model "gpt-test"))))))
    (let ((condition (handler-case
                         (call-with-response 401 '(("X-Request-Id" . "req-openai-1"))
                                           (format nil "{\"error\":{\"message\":\"bad key ~A\",\"type\":\"authentication_error\",\"code\":\"invalid_api_key\"}}" (%test-secret)))
                       (provider-error (c) c))))
      (is (typep condition 'provider-authentication-error))
      (is (string= "req-openai-1" (provider-error-request-id condition)))
      (is (eq :invalid-api-key (provider-error-code condition)))
      (is (not (search (%test-secret) (provider-error-message condition)))))
    (let ((condition (handler-case
                         (call-with-response 400 '(("Content-Type" . "application/json"))
                                           "{\"error\":{\"message\":\"maximum context length exceeded\",\"type\":\"invalid_request_error\",\"code\":\"context_length_exceeded\"}}")
                       (provider-context-overflow-error (c) c))))
      (is (not (null condition)))
      (is (eq :context-length-exceeded (provider-error-code condition))))
    (let ((condition (handler-case
                         (call-with-response 429 '(("Retry-After" . "4"))
                                           "{\"error\":{\"message\":\"slow down\",\"type\":\"rate_limit_error\"}}")
                       (provider-rate-limit-error (c) c))))
      (is (not (null condition)))
      (is (= 4 (provider-rate-limit-error-retry-after condition))))
    (let ((condition (handler-case
                         (call-with-response 200 '()
                                           "{\"model\":\"gpt-test\",\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":\"ok\"},\"finish_reason\":\"unknown_reason\"}]}")
                       (provider-response-error (c) c))))
      (is (not (null condition)))
      (is (eq :malformed-response (provider-error-code condition))))
    (let ((condition (handler-case
                         (call-with-response 200 '()
                                           "{\"model\":\"gpt-test\",\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"tool_calls\":[{\"id\":\"c1\",\"type\":\"function\",\"function\":{\"name\":\"echo\",\"arguments\":\"{bad\"}}]},\"finish_reason\":\"tool_calls\"}]}")
                       (provider-response-error (c) c))))
      (is (not (null condition)))
      (is (eq :malformed-tool-arguments (provider-error-code condition))))
    (let ((condition (handler-case
                         (progn
                           (call-with-response 200 '()
                                               "{\"model\":\"gpt-test\",\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":\"ok\"},\"finish_reason\":\"length\"}]}")
                           nil)
                       (provider-error (c) c))))
      (is (null condition)))
    (let (provider)
      (with-mock-server (server
                         (lambda (request stream)
                           (declare (ignore request))
                           (mock-write-response stream :status 200
                                                          :body "{\"model\":\"gpt-test\",\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":\"ok\"},\"finish_reason\":\"length\"}]}")))
        (setf provider (%openai-provider :server server))
        (let ((response (provider-complete provider (%test-request :provider-model "gpt-test"))))
          (is (eq :max-tokens (completion-response-finish-reason response))))))))

(defun %openai-sse-handler (chunks &key (status 200) headers)
  (let ((status (or status 200)))
    (lambda (request stream)
      (declare (ignore request))
      (if (/= status 200)
          (mock-write-response stream :status status :headers headers :body "")
          (progn
            (mock-write-sse-headers stream :status status :headers headers)
            (dolist (chunk chunks)
              (if (string= chunk "[DONE]")
                  (mock-sse-event stream "[DONE]")
                  (mock-sse-event stream chunk))))))))

(test openai-compatible-stream-blocks-tools-usage
  (let* ((chunks
           (list
            "{\"model\":\"gpt-test\",\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\",\"reasoning_content\":\"pl\"}}]}"
            "{\"choices\":[{\"index\":0,\"delta\":{\"reasoning_content\":\"an\"}}]}"
            "{\"choices\":[{\"index\":0,\"delta\":{\"content\":\"Hel\"}}]}"
            "{\"choices\":[{\"index\":0,\"delta\":{\"content\":\"lo\"}}]}"
            "{\"choices\":[{\"index\":0,\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"call_1\",\"type\":\"function\",\"function\":{\"name\":\"echo\",\"arguments\":\"{\\\"text\\\":\\\"h\"}}]}}]}"
            "{\"choices\":[{\"index\":0,\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"i\\\"}\"}}]}}]}"
            "{\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"tool_calls\"}]}"
            "{\"choices\":[],\"usage\":{\"prompt_tokens\":6,\"completion_tokens\":4,\"total_tokens\":10}}"
            "[DONE]"))
         (provider nil))
    (with-mock-server (server (%openai-sse-handler chunks))
      (setf provider (%openai-provider :server server))
      (let* ((stream (provider-stream provider (%test-request :provider-model "gpt-test")))
             (accumulator (collect-llm-stream-accumulator stream))
             (recorded (first (mock-server-requests server)))
             (wire (%request-json recorded)))
        (is (string= "/chat/completions" (getf recorded :path)))
        (is (eq :true (%json-get wire "stream")))
        (is (eq :true (%json-get wire "stream_options" "include_usage")))
        (is (assistant-stream-accumulator-terminal-p accumulator))
        (is (eq :tool-calls (assistant-stream-accumulator-finish-reason accumulator)))
        (let ((usage (assistant-stream-accumulator-usage accumulator)))
          (is (= 6 (token-usage-prompt-tokens usage)))
          (is (= 4 (token-usage-completion-tokens usage)))
          (is (= 10 (token-usage-total-tokens usage))))
        (let* ((message (assistant-stream-accumulator-message accumulator))
               (blocks (assistant-stream-accumulator-blocks accumulator)))
          (is (string= "Hello" (message-content message)))
          (is (equal '(:reasoning :text :tool-call)
                     (mapcar #'content-block-kind blocks)))
          (is (string= "plan" (reasoning-block-text (first blocks))))
          (let ((call (first (message-tool-calls message))))
            (is (string= "call_1" (tool-call-id call)))
            (is (eq :echo (tool-call-name call)))
            (is (equal '(:text "hi") (tool-call-arguments call)))))
        (let ((kinds (mapcar #'stream-event-kind
                             (assistant-stream-accumulator-events accumulator))))
          (is (member :block-start kinds))
          (is (member :block-end kinds))
          (is (member :reasoning-delta kinds))
          (is (member :text-delta kinds))
          (is (member :tool-call-delta kinds))
          (is (member :usage kinds))
          (is (eq :stream-finish (car (last kinds))))))))
  (let ((provider nil))
    (with-mock-server (server
                       (%openai-sse-handler
                        (list "{\"model\":\"gpt-test\",\"choices\":[{\"index\":0,\"delta\":{\"content\":\"ok\"},\"finish_reason\":\"stop\"}]}"
                              "[DONE]")))
      (setf provider (%openai-provider :server server :include-stream-usage nil))
      (collect-llm-stream (provider-stream provider (%test-request :provider-model "gpt-test")))
      (is (null (%json-get (%request-json (first (mock-server-requests server))) "stream_options"))))))

(test openai-compatible-stream-errors-incomplete-and-cancel
  (labels ((collect-error (chunks &key status headers)
             (let (provider)
               (with-mock-server (server (%openai-sse-handler chunks :status status :headers headers))
                 (setf provider (%openai-provider :server server))
                 (handler-case
                     (progn
                       (collect-llm-stream (provider-stream provider
                                                           (%test-request :provider-model "gpt-test")))
                       nil)
                   (condition (c) c))))))
    (let ((condition (collect-error
                      (list "{\"model\":\"gpt-test\",\"choices\":[{\"index\":0,\"delta\":{\"content\":\"hi\"}}]}"))))
      (is (typep condition 'provider-transient-error))
      (is (eq :incomplete-stream (provider-error-code condition))))
    (let ((condition (collect-error (list "not-json"))))
      (is (typep condition 'provider-response-error))
      (is (eq :malformed-stream (provider-error-code condition))))
    (let ((condition (collect-error
                      (list "{\"choices\":[{\"index\":0,\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"c1\",\"type\":\"function\",\"function\":{\"name\":\"echo\",\"arguments\":\"{bad\"}}]}}]}"
                            "{\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"tool_calls\"}]}"
                            "[DONE]"))))
      (is (typep condition 'provider-response-error))
      (is (eq :malformed-tool-arguments (provider-error-code condition))))
    (let ((condition (collect-error
                      (list (format nil
                                    "{\"error\":{\"message\":\"bad key ~A\",\"type\":\"authentication_error\",\"code\":\"invalid_api_key\"}}"
                                    (%test-secret))))))
      (is (typep condition 'provider-authentication-error))
      (is (not (search (%test-secret) (provider-error-message condition)))))
    (let ((condition (collect-error nil :status 429 :headers '(("Retry-After" . "2")))))
      (is (typep condition 'provider-rate-limit-error))
      (is (= 2 (provider-rate-limit-error-retry-after condition))))
    (let (provider)
      (with-mock-server (server
                         (lambda (request stream)
                           (declare (ignore request))
                           (mock-write-sse-headers stream)
                           (mock-sse-event stream "{\"choices\":[{\"index\":0,\"delta\":{\"content\":\"first\"}}]}")
                           (handler-case
                               (loop repeat 100
                                     do (sleep 0.05)
                                        (mock-sse-comment stream "ping"))
                             (error () nil))))
        (setf provider (%openai-provider :server server :timeout 5 :idle-timeout 2))
        (let* ((stream (provider-stream provider (%test-request :provider-model "gpt-test")))
               (event (llm-stream-next stream)))
          (is (not (null event)))
          (llm-stream-cancel stream)
          (let ((condition (handler-case (llm-stream-next stream)
                             (llm-stream-cancelled (c) c))))
            (is (not (null condition))))
          (llm-stream-close stream))))))

(test provider-credentials-missing-are-authentication-errors
  (let* ((empty-memory (make-memory-credential-provider :credentials nil))
         (provider (%deepseek-provider :server nil
                                       :url-base "http://127.0.0.1:9"
                                       :credential-provider empty-memory)))
    (is (not (provider-credential-available-p provider)))
    (let ((summary (provider-config-summary provider)))
      (is (eq :environment (getf (getf summary :credential) :kind)))
      (is (not (getf summary :credential-available-p))))
    (let ((condition (handler-case
                         (provider-complete provider (%test-request :provider-model "deepseek-chat"))
                       (credential-not-found (c) c))))
      (is (not (null condition)))
      (is (eq :deepseek-test (provider-error-provider-id condition))))))

;;; Key-gated live E2E tests

(defun %live-e2e-enabled-p (key-env)
  (and (string= (or (uiop:getenv "LISP_HARNESS_LIVE_E2E") "") "1")
       (let ((key (uiop:getenv key-env)))
         (and key (plusp (length key))))))

(test live-deepseek-provider-e2e
  (if (not (%live-e2e-enabled-p "DEEPSEEK_API_KEY"))
      (skip "Live DeepSeek E2E disabled (set LISP_HARNESS_LIVE_E2E=1 and DEEPSEEK_API_KEY).")
      (let* ((provider (make-deepseek-provider))
             (model (or (uiop:getenv "DEEPSEEK_MODEL") "deepseek-chat"))
             (request (make-completion-request
                       :model model
                       :max-tokens 16
                       :messages (list (make-user-message "Reply with the single word: ok"))))
             (response (provider-complete provider request)))
        (is (typep (completion-response-message response) '<message>))
        (is (plusp (length (message-content (completion-response-message response)))))
        (let* ((stream (provider-stream provider request))
               (accumulator (collect-llm-stream-accumulator stream)))
          (is (assistant-stream-accumulator-terminal-p accumulator))
          (is (member (assistant-stream-accumulator-finish-reason accumulator)
                      '(:stop :max-tokens)))))))

(test live-openai-compatible-provider-e2e
  (if (not (%live-e2e-enabled-p "OPENAI_API_KEY"))
      (skip "Live OpenAI-compatible E2E disabled (set LISP_HARNESS_LIVE_E2E=1 and OPENAI_API_KEY).")
      (let* ((model (or (uiop:getenv "OPENAI_MODEL") "gpt-4o-mini"))
             (provider (make-openai-compatible-provider
                        :base-url (or (uiop:getenv "OPENAI_BASE_URL")
                                      "https://api.openai.com/v1")
                        :model model
                        :credential-reference (make-environment-credential-reference
                                               :variable "OPENAI_API_KEY")))
             (request (make-completion-request
                       :model model
                       :max-tokens 16
                       :messages (list (make-user-message "Reply with the single word: ok"))))
             (response (provider-complete provider request)))
        (is (typep (completion-response-message response) '<message>))
        (is (plusp (length (message-content (completion-response-message response))))))))


(test providers-diagnostics-emit-safe-events
  (let* ((recording (make-recording-diagnostics))
         (provider nil))
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response
                          stream :status 200
                          :body "{\"model\":\"deepseek-chat\",\"content\":[{\"type\":\"text\",\"text\":\"ok\"}],\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}")))
      (setf provider (%deepseek-provider :server server :diagnostics recording))
      (provider-complete provider (%test-request :provider-model "deepseek-chat")))
    (let ((entries (recording-diagnostics-entries recording)))
      (is (>= (length entries) 2))
      (is (some (lambda (entry) (eq :debug (getf entry :level))) entries))
      (is (some (lambda (entry) (eq :info (getf entry :level))) entries))
      (is (not (search (%test-secret) (prin1-to-string entries))))
      (is (every (lambda (entry)
                   (let ((data (getf entry :data)))
                     (and (listp data) (member :provider-id data))))
                 entries)))
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response
                          stream :status 400
                          :body (format nil "{\"error\":{\"message\":\"bad ~A\"}}" (%test-secret)))))
      (let ((provider (%deepseek-provider :server server :diagnostics recording)))
        (handler-case (provider-complete provider (%test-request :provider-model "deepseek-chat"))
          (provider-error () nil))))
    (let ((entries (recording-diagnostics-entries recording)))
      (is (some (lambda (entry) (eq :warn (getf entry :level))) entries))
      (is (not (search (%test-secret) (prin1-to-string entries)))))))

(test openai-compatible-stream-multiple-tool-calls
  (let ((provider nil))
    (with-mock-server
        (server
         (%openai-sse-handler
          (list "{\"choices\":[{\"index\":0,\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"c0\",\"type\":\"function\",\"function\":{\"name\":\"echo\",\"arguments\":\"{\\\"text\\\":\\\"a\\\"}\"}},{\"index\":1,\"id\":\"c1\",\"type\":\"function\",\"function\":{\"name\":\"echo\",\"arguments\":\"{\\\"text\\\":\\\"b\\\"}\"}}]}}]}"
                "{\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"tool_calls\"}]}"
                "[DONE]")))
      (setf provider (%openai-provider :server server))
      (let* ((accumulator (collect-llm-stream-accumulator
                           (provider-stream provider (%test-request :provider-model "gpt-test"))))
             (message (assistant-stream-accumulator-message accumulator))
             (calls (message-tool-calls message)))
        (is (= 2 (length calls)))
        (is (string= "c0" (tool-call-id (first calls))))
        (is (string= "c1" (tool-call-id (second calls))))
        (is (equal '(:text "a") (tool-call-arguments (first calls))))
        (is (equal '(:text "b") (tool-call-arguments (second calls))))
        (is (eq :tool-calls (assistant-stream-accumulator-finish-reason accumulator)))))))
