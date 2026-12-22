(in-package #:ailh-tests)

(in-suite :ailh-transport)

(defun %transport-system-deps (name)
  (mapcar (lambda (dependency)
            (if (stringp dependency)
                dependency
                (princ-to-string dependency)))
          (asdf:system-depends-on (asdf:find-system name))))

(test shared-json-rpc-codec-and-client-surface
  (let* ((request (ailh-transport:make-json-rpc-request
                   "req-1" "ping" (list :some-key 1) t))
         (decoded (json-decode
                   (ailh-transport:json-rpc-encode-line request)))
         (parsed (ailh-transport:parse-json-rpc-message decoded)))
    (is (eq :request (ailh-transport:json-rpc-message-kind parsed)))
    (is (string= "req-1" (ailh-transport:json-rpc-message-id parsed)))
    (is (string= "ping" (ailh-transport:json-rpc-message-method parsed)))
    (is (eq 1 (json-object-get
               (ailh-transport:json-rpc-message-params parsed)
               "some_key"))))
  (let* ((input (make-string-input-stream
                 (concatenate 'string
                              (ailh-transport:json-rpc-encode-line
                               (ailh-transport:make-json-rpc-notification
                                "session/update" (list :ok t) t))
                              (string #\Newline)
                              (ailh-transport:json-rpc-encode-line
                               (ailh-transport:make-json-rpc-result
                                "client-1" (list :value 2)))
                              (string #\Newline))))
         (output (make-string-output-stream))
         (client (ailh-transport:make-json-rpc-client
                 :input input :output output))
         (response (ailh-transport:json-rpc-client-call
                    client "ping" (list :ok t) t)))
    (is (= 1 (length (ailh-transport:json-rpc-client-notifications
                      client))))
    (is (eq 2 (json-object-get response "value")))
    (is (search "\"method\":\"ping\"" (get-output-stream-string output)))))

(test shared-transport-process-framing-bounds-and-cancellation
  (let ((process (ailh-transport:start-transport-process
                  :command "/bin/cat"
                  :arguments '()
                  :working-directory (uiop:getcwd))))
    (unwind-protect
         (progn
           (ailh-transport:transport-write-line process "hello")
           (is (string= "hello"
                        (ailh-transport:transport-read-line process)))
           (ailh-transport:transport-write-content-length-message
            process "{\"ok\":true}")
           (is (string= "{\"ok\":true}"
                        (ailh-transport:transport-read-content-length-message
                         process)))
           (signals ailh-transport:transport-cancelled
             (ailh-transport:transport-read-line
              process
              :cancellation-token (lambda () t)
              :cancel-condition 'ailh-transport:transport-cancelled)))
      (ailh-transport:transport-process-close process)))
  (signals ailh-transport:transport-invalid-config
    (ailh-transport:start-transport-process
     :command "relative/cat"
     :working-directory (uiop:getcwd))))

(test shared-transport-http-validation-and-dependency-boundaries
  (signals ailh-transport:http-configuration-error
    (ailh-transport:make-http-request :url "not-a-url"))
  (signals invalid-provider-config
    (ailh-llm-providers:make-http-request :url "not-a-url"))
  (let ((foundation-deps (%transport-system-deps "ailh-foundation"))
        (llm-deps (%transport-system-deps "ailh-llm"))
        (control-deps (%transport-system-deps "ailh-control"))
        (cli-deps (%transport-system-deps "ailh-cli")))
    (is (member "ailh-kernel" foundation-deps :test #'string=))
    (is (not (member "ailh-llm" foundation-deps :test #'string=)))
    (is (not (member "ailh-tools" foundation-deps :test #'string=)))
    (is (member "ailh-foundation" llm-deps :test #'string=))
    (is (not (member "ailh-tools" llm-deps :test #'string=)))
    (is (member "ailh-agent" control-deps :test #'string=))
    (is (member "ailh-control" cli-deps :test #'string=))))
