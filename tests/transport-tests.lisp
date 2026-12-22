(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.transport)

(defun %transport-system-deps (name)
  (mapcar (lambda (dependency)
            (if (stringp dependency)
                dependency
                (princ-to-string dependency)))
          (asdf:system-depends-on (asdf:find-system name))))

(test shared-json-rpc-codec-and-client-surface
  (let* ((request (lisp-harness.transport:make-json-rpc-request
                   "req-1" "ping" (list :some-key 1) t))
         (decoded (json-decode
                   (lisp-harness.transport:json-rpc-encode-line request)))
         (parsed (lisp-harness.transport:parse-json-rpc-message decoded)))
    (is (eq :request (lisp-harness.transport:json-rpc-message-kind parsed)))
    (is (string= "req-1" (lisp-harness.transport:json-rpc-message-id parsed)))
    (is (string= "ping" (lisp-harness.transport:json-rpc-message-method parsed)))
    (is (eq 1 (json-object-get
               (lisp-harness.transport:json-rpc-message-params parsed)
               "some_key"))))
  (let* ((input (make-string-input-stream
                 (concatenate 'string
                              (lisp-harness.transport:json-rpc-encode-line
                               (lisp-harness.transport:make-json-rpc-notification
                                "session/update" (list :ok t) t))
                              (string #\Newline)
                              (lisp-harness.transport:json-rpc-encode-line
                               (lisp-harness.transport:make-json-rpc-result
                                "client-1" (list :value 2)))
                              (string #\Newline))))
         (output (make-string-output-stream))
         (client (lisp-harness.transport:make-json-rpc-client
                 :input input :output output))
         (response (lisp-harness.transport:json-rpc-client-call
                    client "ping" (list :ok t) t)))
    (is (= 1 (length (lisp-harness.transport:json-rpc-client-notifications
                      client))))
    (is (eq 2 (json-object-get response "value")))
    (is (search "\"method\":\"ping\"" (get-output-stream-string output)))))

(test shared-transport-process-framing-bounds-and-cancellation
  (let ((process (lisp-harness.transport:start-transport-process
                  :command "/bin/cat"
                  :arguments '()
                  :working-directory (uiop:getcwd))))
    (unwind-protect
         (progn
           (lisp-harness.transport:transport-write-line process "hello")
           (is (string= "hello"
                        (lisp-harness.transport:transport-read-line process)))
           (lisp-harness.transport:transport-write-content-length-message
            process "{\"ok\":true}")
           (is (string= "{\"ok\":true}"
                        (lisp-harness.transport:transport-read-content-length-message
                         process)))
           (signals lisp-harness.transport:transport-cancelled
             (lisp-harness.transport:transport-read-line
              process
              :cancellation-token (lambda () t)
              :cancel-condition 'lisp-harness.transport:transport-cancelled)))
      (lisp-harness.transport:transport-process-close process)))
  (signals lisp-harness.transport:transport-invalid-config
    (lisp-harness.transport:start-transport-process
     :command "relative/cat"
     :working-directory (uiop:getcwd))))

(test shared-transport-http-validation-and-dependency-boundaries
  (signals lisp-harness.transport:http-configuration-error
    (lisp-harness.transport:make-http-request :url "not-a-url"))
  (signals invalid-provider-config
    (lisp-harness.llm.providers:make-http-request :url "not-a-url"))
  (let ((json-deps (%transport-system-deps "lisp-harness-json"))
        (transport-deps (%transport-system-deps "lisp-harness-transport"))
        (provider-deps (%transport-system-deps "lisp-harness-providers"))
        (protocol-deps (%transport-system-deps "lisp-harness-protocols"))
        (observability-deps (%transport-system-deps "lisp-harness-observability")))
    (is (member "lisp-harness" json-deps :test #'string=))
    (is (not (member "lisp-harness-providers" json-deps :test #'string=)))
    (is (not (member "lisp-harness-llm" json-deps :test #'string=)))
    (is (not (member "lisp-harness-tools" json-deps :test #'string=)))
    (is (member "lisp-harness" transport-deps :test #'string=))
    (is (member "lisp-harness-json" transport-deps :test #'string=))
    (is (not (member "lisp-harness-providers" transport-deps :test #'string=)))
    (is (not (member "lisp-harness-integrations" transport-deps :test #'string=)))
    (is (member "lisp-harness-transport" provider-deps :test #'string=))
    (is (not (member "lisp-harness-tools" provider-deps :test #'string=)))
    (is (member "lisp-harness-transport" protocol-deps :test #'string=))
    (is (not (member "lisp-harness-providers" protocol-deps :test #'string=)))
    (is (member "lisp-harness-transport" observability-deps :test #'string=))
    (is (not (member "lisp-harness-providers" observability-deps :test #'string=)))))
