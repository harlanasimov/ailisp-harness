(in-package #:ailh-tests)

(in-suite :ailh-portability)

(test portability-runtime-adapter-binding-and-feature-flags
  (let* ((baseline (current-runtime-adapter))
         (outer (make-fake-runtime-adapter
                 :implementation-name :outer
                 :threading-supported-p t
                 :program-supported-p t
                 :environment '(("AILH_PORTABLE" . "outer"))))
         (inner (make-fake-runtime-adapter
                 :implementation-name :inner
                 :threading-supported-p nil
                 :program-supported-p nil
                 :environment '(("AILH_PORTABLE" . "inner")))))
    (with-runtime-adapter (outer)
      (is (eq :outer (runtime-implementation-name)))
      (is (not (null (runtime-threading-supported-p))))
      (is (not (null (host-program-supported-p))))
      (is (string= "outer" (environment-variable "AILH_PORTABLE")))
      (with-runtime-adapter (inner)
        (is (eq :inner (runtime-implementation-name)))
        (is (null (runtime-threading-supported-p)))
        (is (null (host-program-supported-p)))
        (is (string= "inner" (environment-variable "AILH_PORTABLE")))
        (signals platform-unavailable
          (run-host-program "program" nil :wait t)))
      (is (eq :outer (runtime-implementation-name)))
      (is (string= "outer" (environment-variable "AILH_PORTABLE"))))
    (is (eq baseline (current-runtime-adapter)))))

(test portability-utf8-facade-roundtrips-unicode
  (let ((adapter (make-fake-runtime-adapter
                  :implementation-name :portable-utf8
                  :environment '(("AILH_PORTABLE_UTF8" . "yes")))))
    (with-runtime-adapter (adapter)
      (dolist (sample (list "" "ASCII" "héllo 世界" "🚀🚀" "line\nfeed\ttab"))
        (let* ((octets (utf8-string-to-octets sample))
               (decoded (utf8-octets-to-string octets)))
          (is (= (utf8-octet-length sample) (length octets)))
          (is (string= sample decoded))))
      (is (string= "yes" (environment-variable "AILH_PORTABLE_UTF8")))
      (is (null (environment-variable "AILH_PORTABLE_MISSING"))))))

(test portability-socket-adapter-binding-and-fake-endpoints
  (let* ((outer (ailh-transport:make-fake-socket-adapter
                 :implementation-name :outer
                 :listener-port 7000))
         (inner (ailh-transport:make-fake-socket-adapter
                 :implementation-name :inner
                 :listener-port 7001)))
    (ailh-transport:with-socket-adapter (outer)
      (is (eq :outer (ailh-transport:socket-adapter-implementation-name (ailh-transport:current-socket-adapter))))
      (let ((listener (ailh-transport:open-tcp-listener "127.0.0.1" 0)))
        (unwind-protect
             (progn
               (is (= 7000 (ailh-transport:tcp-listener-port listener)))
               (is (null (ailh-transport:tcp-listener-readable-p listener 0)))
               (let ((connection (ailh-transport:tcp-listener-accept listener)))
                 (unwind-protect
                      (let ((stream (ailh-transport:tcp-connection-stream connection)))
                        (is (streamp stream))
                        (write-string "portable" stream)
                        (finish-output stream))
                   (ailh-transport:close-tcp-connection connection))))
          (ailh-transport:close-tcp-listener listener)))
      (ailh-transport:with-socket-adapter (inner)
        (is (eq :inner (ailh-transport:socket-adapter-implementation-name (ailh-transport:current-socket-adapter))))
        (let ((listener (ailh-transport:open-tcp-listener "127.0.0.1" 0)))
          (unwind-protect
               (is (= 7001 (ailh-transport:tcp-listener-port listener)))
            (ailh-transport:close-tcp-listener listener))))
      (is (eq :outer (ailh-transport:socket-adapter-implementation-name (ailh-transport:current-socket-adapter))))
      (let ((calls (ailh-transport:fake-socket-adapter-calls outer)))
        (is (find :open-listener calls :key #'car))
        (is (find :listener-port calls :key #'car))
        (is (find :listener-readable-p calls :key #'car))
        (is (find :listener-accept calls :key #'car))
        (is (find :connection-stream calls :key #'car))
        (is (find :listener-close calls :key #'car))))))

(test portability-unicode-serialization-and-json
  (let* ((text "héllo 世界 🚀")
         (log (make-session-log)))
    (session-log-append
     log
     (make-message-event :message (make-user-message text) :turn 1 :step 1))
    (let* ((encoded (encode-session-log log))
           (printed (with-output-to-string (stream)
                      (with-standard-io-syntax
                        (let ((*print-readably* t))
                          (prin1 encoded stream)))))
           (decoded (decode-session-log (read-from-string printed))))
      (is (string= text
                   (message-content
                    (message-event-message
                     (first (session-log-events decoded))))))
      (is (equal encoded (encode-session-log decoded))))
    (let* ((json (make-json-object (list (cons "text" text))))
           (decoded (json-decode (json-encode json))))
      (is (string= text (json-object-get decoded "text"))))
    (let ((escaped (json-decode
                    "{\"text\":\"h\\u00e9llo \\u4e16\\u754c\"}")))
      (is (string= "héllo 世界"
                   (json-object-get escaped "text"))))))
