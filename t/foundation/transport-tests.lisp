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
    (is (member "ailh-agent-runtime" control-deps :test #'string=))
    (is (member "ailh-services" cli-deps :test #'string=))
    (is (member "ailh-protocols" cli-deps :test #'string=))
    (is (not (member "ailh-control" cli-deps :test #'string=)))))

(test native-socket-adapter-compatibility
  (let ((adapter (ailh-transport:make-native-socket-adapter)))
    (is (keywordp (ailh-transport:socket-adapter-implementation-name adapter)))
    #+sbcl
    (is (eq :sb-bsd-sockets
            (ailh-transport:socket-adapter-implementation-name adapter)))
    (ailh-transport:with-socket-adapter (adapter)
      (let* ((listener (ailh-transport:open-tcp-listener "127.0.0.1" 0))
             (port (ailh-transport:tcp-listener-port listener))
             (client nil)
             (accepted nil)
             (client-stream nil)
             (server-stream nil))
        (unwind-protect
             (progn
               (is (and (integerp port) (plusp port)))
               (setf client (ailh-transport:open-tcp-connection "127.0.0.1" port))
               (is (typep client 'ailh-transport:tcp-connection))
               (is (ailh-transport:tcp-listener-readable-p listener 1))
               (setf accepted (ailh-transport:tcp-listener-accept listener))
               (is (typep accepted 'ailh-transport:tcp-connection))
               (setf client-stream (ailh-transport:tcp-connection-stream
                                    client :buffering :none)
                     server-stream (ailh-transport:tcp-connection-stream
                                    accepted :buffering :none))
               (write-line "ping" client-stream)
               (finish-output client-stream)
               (is (string= "ping" (read-line server-stream)))
               (write-line "pong" server-stream)
               (finish-output server-stream)
               (is (string= "pong" (read-line client-stream))))
          (when client-stream (ignore-errors (close client-stream)))
          (when server-stream (ignore-errors (close server-stream)))
          (when accepted (ignore-errors (ailh-transport:close-tcp-connection accepted)))
          (when client (ignore-errors (ailh-transport:close-tcp-connection client)))
          (ignore-errors (ailh-transport:close-tcp-listener listener)))))))

(test fake-socket-adapter-records-operations-and-injected-streams
  (let* ((adapter (ailh-transport:make-fake-socket-adapter :listener-port 4321))
         (prepared-connection
           (ailh-transport:make-fake-tcp-connection
            :adapter adapter
            :stream (make-two-way-stream
                     (make-string-input-stream (format nil "pong~%"))
                     (make-string-output-stream))))
         (listener nil)
         (accepted nil)
         (connected nil)
         (stream nil))
    (setf (ailh-transport:fake-socket-adapter-override
           adapter :listener-readable-p)
          (lambda (listener timeout)
            (and listener (plusp timeout))))
    (setf (ailh-transport:fake-socket-adapter-override
           adapter :listener-accept)
          (lambda (listener)
            (declare (ignore listener))
            prepared-connection))
    (ailh-transport:with-socket-adapter (adapter)
      (is (eq :fake (ailh-transport:socket-adapter-implementation-name adapter)))
      (setf listener (ailh-transport:open-tcp-listener "127.0.0.1" 0))
      (is (typep listener 'ailh-transport:tcp-listener))
      (is (= 4321 (ailh-transport:tcp-listener-port listener)))
      (is (ailh-transport:tcp-listener-readable-p listener 0.25))
      (setf accepted (ailh-transport:tcp-listener-accept listener))
      (is (eq prepared-connection accepted))
      (setf stream (ailh-transport:tcp-connection-stream
                    accepted :buffering :full))
      (is (string= "pong" (read-line stream)))
      (setf connected (ailh-transport:open-tcp-connection "localhost" 5000))
      (is (typep connected 'ailh-transport:fake-tcp-connection))
      (is (null (ailh-transport:close-tcp-connection accepted)))
      (is (null (ailh-transport:close-tcp-connection connected)))
      (is (null (ailh-transport:close-tcp-listener listener))))
    (let ((calls (ailh-transport:fake-socket-adapter-calls adapter)))
      (is (equal '("127.0.0.1" 0 16)
                 (cdr (assoc :open-listener calls))))
      (is (equal '("localhost" 5000)
                 (cdr (assoc :open-connection calls))))
      (is (find :listener-port calls :key #'car))
      (is (find :listener-readable-p calls :key #'car))
      (is (find :listener-accept calls :key #'car))
      (is (find :connection-stream calls :key #'car))
      (is (find :listener-close calls :key #'car))
      (is (= 2 (count :connection-close calls :key #'car))))
    (ailh-transport:fake-socket-adapter-clear-calls adapter)
    (is (null (ailh-transport:fake-socket-adapter-calls adapter)))
    (setf (ailh-transport:fake-socket-adapter-override
           adapter :listener-accept)
          nil)
    (is (null (ailh-transport:fake-socket-adapter-override
               adapter :listener-accept)))))
