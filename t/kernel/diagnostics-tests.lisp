(in-package #:ailh-tests)

(in-suite :ailh-diagnostics)

(defclass failing-diagnostics (diagnostics-sink)
  ())

(defmethod diagnostics-write ((sink failing-diagnostics) level message &key data)
  (declare (ignore sink level message data))
  (error "Synthetic diagnostics failure."))

(test recording-diagnostics-captures-entries
  (let* ((context (make-context))
         (sink (make-recording-diagnostics)))
    (is (eq sink (context-set context +diagnostics-context-key+ sink)))
    (is (diagnostics-emit context :info "hello" :data (list :x 1)))
    (is (diagnostics-emit context :warn "careful"))
    (let ((entries (recording-diagnostics-entries sink)))
      (is (= 2 (length entries)))
      (is (equal '(:level :info :message "hello" :data (:x 1))
                 (first entries)))
      (is (equal '(:level :warn :message "careful" :data nil)
                 (second entries))))
    (is (eq sink (recording-diagnostics-clear sink)))
    (is (null (recording-diagnostics-entries sink)))))

(test missing-diagnostics-sink-is-ignored
  (let ((context (make-context)))
    (is (null (diagnostics-emit context :info "no sink")))
    (is (not (context-has-p context +diagnostics-context-key+)))))

(test context-diagnostics-sink-helper
  (let* ((context (make-context))
         (sink (make-recording-diagnostics)))
    (is (null (context-diagnostics-sink context)))
    (context-set context +diagnostics-context-key+ sink)
    (is (eq sink (context-diagnostics-sink context)))))

(test stream-diagnostics-formats-message
  (let ((output
          (with-output-to-string (stream)
            (let ((sink (make-instance 'stream-diagnostics :stream stream)))
              (diagnostics-write sink :warn "careful" :data (list :k 1))))))
    (is (search "WARN" output))
    (is (search "careful" output))
    (is (search ":K" output))))

(test null-diagnostics-discards
  (is (null (diagnostics-write (make-instance 'null-diagnostics)
                               :error "boom"))))

(test failing-diagnostics-sink-is-isolated
  (let ((context (make-context)))
    (context-set context +diagnostics-context-key+
                 (make-instance 'failing-diagnostics))
    (is (null (diagnostics-emit context :error "boom")))))

(test diagnostics-validates-level
  (signals type-error
    (diagnostics-emit (make-context) :bogus "message")))

(test kernel-emits-diagnostics-through-context-sink
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (kernel (make-kernel :context context))
         (plugin (make-recording-plugin :alpha)))
    (context-set context +diagnostics-context-key+ sink)
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (kernel-stop kernel)
    (let ((messages (mapcar (lambda (entry)
                              (string-upcase (getf entry :message)))
                            (recording-diagnostics-entries sink))))
      (is (some (lambda (message) (search "REGISTERED" message)) messages))
      (is (some (lambda (message) (search "STARTED" message)) messages))
      (is (some (lambda (message) (search "KERNEL STARTED" message)) messages))
      (is (some (lambda (message) (search "KERNEL STOPPED" message)) messages)))))

(test kernel-failure-emits-error-diagnostics
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (kernel (make-kernel :context context))
         (plugin (make-recording-plugin :alpha :fail-on :start)))
    (context-set context +diagnostics-context-key+ sink)
    (kernel-register-plugin kernel plugin)
    (signals error (kernel-start kernel))
    (let ((entries (recording-diagnostics-entries sink)))
      (is (some (lambda (entry)
                  (and (eq :error (getf entry :level))
                       (search "FAILED"
                               (string-upcase (getf entry :message)))))
                entries))
      (is (some (lambda (entry)
                  (and (eq :error (getf entry :level))
                       (search "ROLLED BACK"
                               (string-upcase (getf entry :message)))))
                entries)))))
