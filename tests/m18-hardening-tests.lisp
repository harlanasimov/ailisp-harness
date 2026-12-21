(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.hardening)

;;; Helpers

(defun m18-repo-root ()
  (asdf:system-source-directory "lisp-harness"))

(defun m18-fixture-path ()
  (merge-pathnames "tests/fixtures/m18-session.sexp" (m18-repo-root)))

(defun m18-file-bytes (pathname)
  (with-open-file (stream pathname :direction :input
                                   :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (file-length stream)
                             :element-type '(unsigned-byte 8))))
      (subseq bytes 0 (read-sequence bytes stream)))))

(defun m18-fixture-request ()
  (make-completion-request
   :model "fixture-model"
   :messages (list (make-user-message "fixture prompt"))))

(defun m18-cli-run (arguments &key input profile)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (lisp-harness.cli:run-cli arguments
                                         :input (or input (make-string-input-stream ""))
                                         :output output
                                         :error-output error-output
                                         :profile profile)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun m18-write-profile (pathname plist)
  (with-open-file (stream pathname :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*package* (find-package '#:keyword)))
        (prin1 plist stream)
        (terpri stream))))
  pathname)

(defun m18-seed-file-session (session-directory session-id fixture)
  (let* ((backend (make-file-session-backend :directory session-directory))
         (handle (open-session-handle
                  backend session-id
                  :mode :write
                  :metadata (session-fixture-metadata fixture))))
    (unwind-protect
         (progn
           (session-handle-append-events
            handle
            (mapcar (lambda (event)
                      (decode-session-event (encode-session-event event)))
                    (session-log-events (session-fixture-log fixture))))
           (session-handle-flush handle))
      (session-handle-close handle)))
  session-directory)

(defclass <m18-mock-transport> (<http-transport>)
  ((requests :initform nil :accessor m18-transport-requests)
   (status :initarg :status :initform 200 :accessor m18-transport-status)
   (body :initarg :body :initform "{}" :accessor m18-transport-body)
   (fail-p :initarg :fail-p :initform nil :accessor m18-transport-fail-p)))

(defmethod http-transport-send ((transport <m18-mock-transport>) request)
  (push request (m18-transport-requests transport))
  (when (m18-transport-fail-p transport)
    (error 'http-transport-error
           :kind :connection
           :url (http-request-url request)
           :message "synthetic OTLP transport failure"))
  (make-instance '<http-response>
                 :status (m18-transport-status transport)
                 :headers '(("Content-Type" . "application/json"))
                 :body (m18-transport-body transport)
                 :url (http-request-url request)))

;;; Recorded-session fixture record/replay/refresh suite

(test m18-recorded-session-fixture-record-replay-refresh
  (let ((fixture (load-session-fixture (m18-fixture-path))))
    (is (string= "m18-fixture" (session-fixture-id fixture)))
    (is (equal '(:owner :m18 :format 1) (session-fixture-metadata fixture)))
    (is (= 4 (session-log-length (session-fixture-log fixture))))
    (let* ((replay (session-fixture-replay fixture))
           (conversation (session-log-replay-conversation replay))
           (trace (session-log-replay-trace replay))
           (messages (conversation-messages conversation)))
      (is (= 2 (length messages)))
      (is (string= "fixture prompt" (message-content (first messages))))
      (is (string= "fixture answer" (message-content (second messages))))
      (is (listp (agent-trace-steps trace))))
    (let* ((provider (make-fixture-replay-provider fixture :id :fixture))
           (request (m18-fixture-request)))
      (is (= 1 (replay-provider-remaining provider)))
      (let ((response (provider-complete provider request)))
        (is (string= "fixture answer"
                     (message-content (completion-response-message response)))))
      (is (= 0 (replay-provider-remaining provider)))
      (signals recorded-replay-exhausted
        (provider-complete provider request))
      (replay-provider-rewind provider)
      (is (= 1 (replay-provider-remaining provider))))
    (is (equal (encode-session-fixture fixture)
               (encode-session-fixture (decode-session-fixture
                                        (encode-session-fixture fixture)))))
    (signals invalid-session-fixture
      (decode-session-fixture '(:lisp-harness-session-fixture :version 99))))
  (session-with-temp-dir (directory)
    (let* ((source (m18-fixture-path))
           (copy-a (merge-pathnames "fixture-a.sexp" directory))
           (copy-b (merge-pathnames "fixture-b.sexp" directory))
           (fixture (load-session-fixture source)))
      (write-session-fixture copy-a fixture)
      (let ((bytes (m18-file-bytes copy-a)))
        (is (equalp bytes (m18-file-bytes source)))
        (refresh-session-fixture copy-a)
        (is (equalp bytes (m18-file-bytes copy-a)))
        (save-session-fixture copy-b (load-session-fixture copy-a))
        (is (equalp bytes (m18-file-bytes copy-b)))))))

;;; Deterministic mock provider fault matrix

(test m18-mock-provider-fault-matrix-and-replay
  (let* ((request (m18-fixture-request))
         (faults
           (list
            (list :timeout 'provider-timeout-error
                  (list :kind :timeout :message "timeout")
                  t)
            (list :rate-limit 'provider-rate-limit-error
                  (list :kind :rate-limit :message "rate limited" :retry-after 2)
                  t)
            (list :transient 'provider-transient-error
                  (list :kind :transient :message "transient" :status 503)
                  t)
            (list :authentication 'provider-authentication-error
                  (list :kind :authentication :message "bad key" :status 401)
                  nil)
            (list :invalid-request 'provider-invalid-request-error
                  (list :kind :invalid-request :message "bad request" :status 400)
                  nil)
            (list :context-overflow 'provider-context-overflow-error
                  (list :kind :context-overflow :message "too many tokens" :status 413)
                  nil)
            (list :response 'provider-response-error
                  (list :kind :response :message "bad response")
                  nil)
            (list :unexpected 'provider-unexpected-error
                  (list :kind :unexpected :message "unexpected")
                  nil))))
    (dolist (fault faults)
      (destructuring-bind (kind type behavior retryable-p) fault
        (let* ((inner (make-fake-provider :id :fault :responses (list behavior)))
               (recorder (make-recording-provider :inner inner :id :fault))
               (condition (handler-case
                              (progn (provider-complete recorder request) nil)
                            (provider-error (condition) condition))))
          (is (typep condition type))
          (is (eq kind (provider-error-kind condition)))
          (is (eq retryable-p (retryable-error-p condition)))
          (let* ((fixture (recording-provider-fixture recorder))
                 (replay (make-replay-provider :id :fault :fixture fixture))
                 (replayed (handler-case
                               (progn (provider-complete replay request) nil)
                             (provider-error (condition) condition))))
            (is (typep replayed type))
            (is (eq kind (provider-error-kind replayed)))
            (is (string= (provider-error-message condition)
                         (provider-error-message replayed)))
            (is (eq retryable-p (retryable-error-p replayed))))))))
  ;; Mid-stream faults record partial events plus the structured error and replay identically.
  (let* ((request (m18-fixture-request))
         (inner (make-fake-provider
                 :id :stream-fault
                 :stream-responses
                 (list (list :deltas '("par" "tial")
                             :mid-error (list :kind :transient :message "mid stream")
                             :after 1))))
         (recorder (make-recording-provider :inner inner :id :stream-fault))
         (first-condition
           (handler-case
               (progn (collect-llm-stream (provider-stream recorder request)) nil)
             (provider-error (condition) condition))))
    (is (typep first-condition 'provider-transient-error))
    (let* ((fixture (recording-provider-fixture recorder))
           (replay (make-replay-provider :id :stream-fault :fixture fixture))
           (second-condition
             (handler-case
                 (progn (collect-llm-stream (provider-stream replay request)) nil)
               (provider-error (condition) condition))))
      (is (typep second-condition 'provider-transient-error))
      (is (string= "mid stream" (provider-error-message second-condition))))))

;;; Control plane/CLI session projection, search, error codes, diagnostics report

(test m18-control-session-projection-search-error-codes-and-diagnostics
  (let* ((backend (make-memory-session-backend))
         (plane (make-control-plane))
         (kernel (make-kernel))
         (host (progn
                 (control-kernel-register plane :main kernel)
                 (make-control-host :plane plane
                                    :session-backend backend
                                    :auth-token "m18-token")))
         (fixture (load-session-fixture (m18-fixture-path))))
    (let ((handle (open-session-handle
                   backend "m18-fixture"
                   :mode :write
                   :metadata (session-fixture-metadata fixture))))
      (unwind-protect
           (progn
             (session-handle-append-events
              handle
              (mapcar (lambda (event)
                        (decode-session-event (encode-session-event event)))
                      (session-log-events (session-fixture-log fixture))))
             (session-handle-flush handle))
        (session-handle-close handle)))
    (let* ((response (control-host-request
                      host :session/projection
                      :params (list :id "m18-fixture")))
           (projection (control-host-result response)))
      (is (eq t (getf response :ok)))
      (is (string= "m18-fixture" (getf projection :id)))
      (is (= 4 (getf projection :event-count)))
      (is (= 2 (getf projection :message-count)))
      (is (getf projection :tool-usage))
      (is (getf projection :token-usage))
      (is (getf projection :compaction-state))
      (is (null (getf projection :messages)))
      (is (null (getf projection :trace))))
    (let ((projection
            (control-host-result
             (control-host-request
              host :session/projection
              :params (list :id "m18-fixture"
                            :include-messages t
                            :include-trace t)))))
      (is (= 2 (length (getf projection :messages))))
      (is (listp (getf projection :trace))))
    (let* ((matches
             (control-host-result
              (control-host-request
               host :session/search
               :params (list :id "m18-fixture"
                             :text "fixture prompt"
                             :limit 2)))))
      (is (= 1 (length matches)))
      (is (eq :message (getf (first matches) :type)))
      (is (search "fixture prompt" (format nil "~S" (first matches)))))
    (let* ((capabilities (control-host-capabilities host))
           (methods (getf capabilities :methods))
           (features (getf capabilities :features)))
      (is (member :session/projection methods))
      (is (member :session/search methods))
      (is (member :inspect/error-codes methods))
      (is (member :diagnostics/report methods))
      (is (member :session-projections features))
      (is (member :error-codes features)))
    (let ((codes (control-host-result
                  (control-host-request host :inspect/error-codes))))
      (is (listp codes))
      (is (find :invalid-request codes
                :key (lambda (entry) (getf entry :code))))
      (is (find :resync-required codes
                :key (lambda (entry) (getf entry :code))))
      (is (find :rate-limit codes
                :key (lambda (entry) (getf entry :code))))
      (is (eq :control (getf (control-error-code-find :not-found) :family)))
      (is (eq :provider (getf (control-error-code-find :rate-limit) :family)))
      (is (null (control-error-code-find :definitely-missing))))
    (let* ((report (control-host-result
                    (control-host-request host :diagnostics/report)))
           (runtime (getf report :runtime)))
      (is (getf report :ok))
      (is (string= lisp-harness.kernel:+lisp-harness-version+
                   (getf runtime :version)))
      (is (string= lisp-harness.kernel:+lisp-harness-release+
                   (getf runtime :release)))
      (is (= lisp-harness.control:+control-protocol-version+
             (getf runtime :protocol-version)))
      (is (getf report :capabilities))
      (is (getf report :diagnostics))
      (is (find :failed (getf report :error-codes)
                :key (lambda (entry) (getf entry :code)))))))

;;; OTLP/HTTP exporter

(test m18-otlp-exporter-payload-batching-headers-and-errors
  (let* ((fixture (load-session-fixture (m18-fixture-path)))
         (events (session-log-events (session-fixture-log fixture)))
         (transport (make-instance '<m18-mock-transport>))
         (exporter (make-otlp-exporter
                    :endpoint "http://collector.invalid/v1/logs"
                    :headers '(("X-Mock" . "yes"))
                    :transport transport
                    :service-name "lisp-harness-test"
                    :max-records-per-request 2
                    :timestamp-function (lambda (event)
                                         (+ 1000 (session-event-sequence event))))))
    (let ((result (otlp-export-events exporter events :session-id "m18-fixture")))
      (is (= 4 (getf result :exported-records)))
      (is (= 2 (getf result :requests)))
      (is (string= "http://collector.invalid/v1/logs" (getf result :endpoint)))
      (is (= 2 (length (m18-transport-requests transport))))
      (dolist (request (reverse (m18-transport-requests transport)))
        (is (eq :post (http-request-method request)))
        (is (string= "application/json"
                     (http-header-value (http-request-headers request) "Content-Type")))
        (is (string= "yes"
                     (http-header-value (http-request-headers request) "X-Mock"))))
      (let* ((wire (json-decode (http-request-body
                                 (first (reverse (m18-transport-requests transport))))))
             (resource-logs (json-array-items (json-object-get wire "resourceLogs")))
             (resource (json-object-get (first resource-logs) "resource"))
             (scope-logs (json-array-items (json-object-get (first resource-logs) "scopeLogs")))
             (records (json-array-items (json-object-get (first scope-logs) "logRecords"))))
        (is (= 1 (length resource-logs)))
        (is (= 2 (length records)))
        (is (string= "lisp-harness-test"
                     (let ((attr (first (json-array-items
                                         (json-object-get resource "attributes")))))
                       (json-object-get (json-object-get attr "value") "stringValue"))))
        (let ((record (first records)))
          (is (string= "1001" (json-object-get record "timeUnixNano")))
          (is (json-object-get record "attributes")))
        (is (some (lambda (record)
                    (search "fixture prompt"
                            (json-object-get (json-object-get record "body")
                                             "stringValue")))
                  records)))))
  (signals invalid-otlp-config
    (make-otlp-exporter :endpoint "/relative"))
  (signals invalid-otlp-config
    (make-otlp-exporter :endpoint "http://collector.invalid" :headers '((bad))))
  (signals invalid-otlp-config
    (make-otlp-exporter :endpoint "http://collector.invalid"
                        :max-records-per-request 0))
  (let ((fixture (load-session-fixture (m18-fixture-path))))
    (signals otlp-export-error
      (otlp-export-session-log
       (make-otlp-exporter
        :endpoint "http://collector.invalid"
        :transport (make-instance '<m18-mock-transport> :status 500 :body "boom"))
       (session-fixture-log fixture)))
    (signals otlp-export-error
      (otlp-export-session-log
       (make-otlp-exporter
        :endpoint "http://collector.invalid"
        :transport (make-instance '<m18-mock-transport> :fail-p t))
       (session-fixture-log fixture)))))

;;; CLI projection/search/errors/diagnostics/export and version metadata

(test m18-cli-observability-commands-and-version-metadata
  (is (stringp lisp-harness.kernel:+lisp-harness-version+))
  (is (stringp lisp-harness.kernel:+lisp-harness-release+))
  (let ((info (lisp-harness.kernel:lisp-harness-runtime-info)))
    (is (eq :sbcl (getf info :implementation)))
    (is (string= lisp-harness.kernel:+lisp-harness-version+ (getf info :version)))
    (is (string= lisp-harness.kernel:+lisp-harness-release+ (getf info :release))))
  (multiple-value-bind (code output error)
      (m18-cli-run '("version"))
    (is (zerop code))
    (is (string= "" error))
    (is (search lisp-harness.kernel:+lisp-harness-version+ output))
    (is (search lisp-harness.kernel:+lisp-harness-release+ output)))
  (multiple-value-bind (code output error)
      (m18-cli-run '("errors"))
    (is (zerop code))
    (is (string= "" error))
    (is (search "INVALID-REQUEST" output))
    (is (search "RATE-LIMIT" output)))
  (session-with-temp-dir (directory)
    (let* ((session-directory (merge-pathnames "sessions/" directory))
           (profile (merge-pathnames "profile.sexp" directory))
           (profile-args (list "--profile" (namestring profile)))
           (fixture (load-session-fixture (m18-fixture-path))))
      (m18-seed-file-session session-directory "m18-fixture" fixture)
      (m18-write-profile profile
                         (list :id "m18-cli"
                               :session-directory (namestring session-directory)))
      (multiple-value-bind (code output error)
          (m18-cli-run (append '("sessions" "projection" "m18-fixture") profile-args))
        (is (zerop code) "projection failed: ~A" error)
        (is (search "TOOL-USAGE" output))
        (is (search "TOKEN-USAGE" output))
        (is (not (search ":MESSAGES" output))))
      (multiple-value-bind (code output error)
          (m18-cli-run (append '("sessions" "projection" "m18-fixture"
                                 "--with-messages" "--with-trace")
                               profile-args))
        (is (zerop code) "projection detail failed: ~A" error)
        (is (search "fixture prompt" output))
        (is (search ":MESSAGES" output)))
      (multiple-value-bind (code output error)
          (m18-cli-run (append '("sessions" "search" "m18-fixture" "fixture prompt")
                               profile-args))
        (is (zerop code) "search failed: ~A" error)
        (is (search "fixture prompt" output)))
      (multiple-value-bind (code output error)
          (m18-cli-run (append '("diagnostics" "report") profile-args))
        (is (zerop code) "diagnostics report failed: ~A" error)
        (is (search ":RUNTIME" output))
        (is (search ":ERROR-CODES" output))
        (is (search ":OK" output)))
      (with-mock-server (server
                         (lambda (request stream)
                           (declare (ignore request))
                           (mock-write-response
                            stream :status 200
                            :headers '(("Content-Type" . "application/json"))
                            :body "{}")))
        (multiple-value-bind (code output error)
            (m18-cli-run
             (append (list "export" "otlp" "m18-fixture"
                           "--endpoint" (mock-server-url server "/v1/logs")
                           "--header" "X-Cli=ok"
                           "--max-records" "2")
                     profile-args))
          (is (zerop code) "export otlp failed: ~A" error)
          (is (search ":EXPORTED-RECORDS 4" output))
          (is (search ":REQUESTS 2" output))
          (is (= 2 (length (mock-server-requests server))))
          (let ((request (first (mock-server-requests server))))
            (is (string= "ok"
                         (http-header-value (getf request :headers) "X-Cli")))
            (is (search "resourceLogs" (getf request :body)))))))))
