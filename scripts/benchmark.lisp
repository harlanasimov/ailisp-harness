;;; Deterministic synthetic performance benchmark for Lisp Harness.
(require :asdf)
(let* ((root (uiop:pathname-parent-directory-pathname (uiop:pathname-directory-pathname *load-truename*))))
  (asdf:load-asd (merge-pathnames "lisp-harness.asd" root))
  (asdf:load-system "lisp-harness/agent")
  (asdf:load-system "lisp-harness/session"))

(defpackage #:lisp-harness-benchmark
  (:use #:cl #:lisp-harness.agent #:lisp-harness.session #:lisp-harness.llm
        #:lisp-harness.tools))

(in-package #:lisp-harness-benchmark)

(defun argv-integers ()
  (handler-case
      (let ((values '()))
        (dolist (arg sb-ext:*posix-argv*)
          (when (every #'digit-char-p arg)
            (push (parse-integer arg) values)))
        (nreverse values))
    (error () '())))

(defparameter *turns* (let ((args (argv-integers)))
                        (or (first args) 40)))
(defparameter *iterations* (let ((args (argv-integers)))
                            (or (second args) 2)))

(defun ms-since (start)
  (/ (* 1000.0d0 (- (get-internal-real-time) start))
     internal-time-units-per-second))

(defun canonical-string (value)
  (with-standard-io-syntax
    (let ((*print-readably* t)
          (*print-pretty* nil)
          (*print-circle* nil)
          (*package* (find-package '#:keyword)))
      (prin1-to-string value))))

(defun fnv1a-64 (string)
  (let ((hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for char across string
          do (setf hash (logand mask (logxor hash (char-code char)))
                   hash (logand mask (* hash prime))))
    (format nil "~16,'0X" hash)))

(defun build-synthetic-log (turns)
  (let ((log (make-session-log)))
    (loop for turn from 1 to turns
          for call-id = (format nil "c-~D" turn)
          for text = (format nil "synthetic turn ~D prompt" turn)
          for call = (make-tool-call :id call-id :name :benchmark-echo
                                     :arguments (list :text text))
          for usage = (make-token-usage :prompt-tokens 16
                                        :completion-tokens (+ 4 (mod turn 7)))
          for response = (make-completion-response
                          :message (make-assistant-message "")
                          :model "benchmark-model"
                          :finish-reason :tool-calls
                          :usage usage)
          for request = (make-completion-request
                         :model "benchmark-model"
                         :messages (list (make-user-message text)))
          do (session-log-append log (make-turn-start-event :turn turn))
             (session-log-append log (make-message-event
                                      :message (make-user-message text)
                                      :delivery :normal :turn turn))
             (session-log-append log (make-step-start-event
                                      :turn turn :step 1 :kind :model
                                      :request request))
             (session-log-append log (make-assistant-attempt-start-event
                                      :turn turn :step 1 :attempt 1))
             (session-log-append log (make-assistant-attempt-end-event
                                      :turn turn :step 1 :attempt 1
                                      :status :ok :response response))
             (session-log-append log (make-message-event
                                      :message (make-assistant-message
                                                "" :tool-calls (list call))
                                      :delivery :normal :turn turn :step 1))
             (session-log-append log (make-step-end-event
                                      :turn turn :step 1 :kind :model :status :ok))
             (session-log-append log (make-step-start-event
                                      :turn turn :step 2 :kind :tool))
             (session-log-append log (make-tool-call-event
                                      :turn turn :step 2 :tool-call call))
             (session-log-append log (make-tool-intent-event
                                      :turn turn :step 2 :tool-call-id call-id
                                      :tool-id :benchmark-echo
                                      :arguments (list :text text)))
             (session-log-append log (make-tool-result-event
                                      :turn turn :step 2 :tool-call-id call-id
                                      :tool-name :benchmark-echo
                                      :observation (format nil "echo:~A" text)
                                      :status :ok :outcome :completed))
             (session-log-append log (make-step-end-event
                                      :turn turn :step 2 :kind :tool :status :ok))
             (session-log-append log (make-turn-end-event
                                      :turn turn :status :ok :stop-reason :completed)))
    log))

(defun projection-digest (log)
  (fnv1a-64
   (canonical-string
    (list :length (session-log-length log)
          :tool-usage (session-log-tool-usage log)
          :token-usage (session-log-token-usage log)
          :compaction-count (getf (session-log-compaction-state log) :compaction-count)
          :search-count (length (session-log-search log "synthetic turn"))))))

(defun run-benchmark ()
  (let* ((log (build-synthetic-log *turns*))
         (events (session-log-length log))
         (digest (projection-digest log))
         (projection-start (get-internal-real-time))
         (projection-count 0))
    (loop repeat *iterations*
          do (let ((projection (project-session-log log)))
               (incf projection-count (getf projection :message-count))))
    (let* ((projection-ms (ms-since projection-start))
           (tool-start (get-internal-real-time)))
      (loop repeat *iterations* do (session-log-tool-usage log))
      (let* ((tool-ms (ms-since tool-start))
             (token-start (get-internal-real-time)))
        (loop repeat *iterations* do (session-log-token-usage log))
        (let* ((token-ms (ms-since token-start))
               (search-start (get-internal-real-time))
               (matches (loop repeat *iterations*
                              sum (length (session-log-search log "synthetic turn")))))
          (let* ((search-ms (ms-since search-start))
                 (fixture-start (get-internal-real-time))
                 (fixture (make-session-fixture :id "benchmark-log" :log log))
                 (encoded (encode-session-fixture fixture))
                 (encoded-bytes (length (with-standard-io-syntax
                                          (prin1-to-string encoded)))))
            (loop repeat *iterations* do (decode-session-fixture encoded))
            (let ((fixture-ms (ms-since fixture-start)))
              (unless (string= digest (projection-digest (build-synthetic-log *turns*)))
                (format *error-output*
                        "Deterministic benchmark digest mismatch for ~D turns.~%" *turns*)
                (uiop:quit 1))
              (list :benchmark :lisp-harness
                    :version lisp-harness.kernel:+lisp-harness-version+
                    :turns *turns*
                    :events events
                    :iterations *iterations*
                    :projection-iterations projection-count
                    :search-matches matches
                    :fixture-encoded-bytes encoded-bytes
                    :digest digest
                    :timings-ms (list :projection projection-ms
                                      :tool-usage tool-ms
                                      :token-usage token-ms
                                      :search search-ms
                                      :fixture fixture-ms)))))))))


(format t "~S~%" (run-benchmark))
(finish-output)
