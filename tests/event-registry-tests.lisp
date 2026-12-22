(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.event.registry)

(defclass <m30-versioned-event> (<session-event>)
  ((label :initarg :label :reader m30-event-label)
   (count :initarg :count :initform 0 :reader m30-event-count)
   (normalized :initarg :normalized :initform nil :reader m30-event-normalized)))

(defmethod session-event-type ((event <m30-versioned-event>))
  (declare (ignore event))
  :m30-versioned)

(defun %m30-versioned-encoder (event)
  (list :m30-versioned
        :label (m30-event-label event)
        :count (m30-event-count event)
        :normalized (m30-event-normalized event)))

(defun %m30-versioned-decoder (form sequence turn step)
  (let ((plist (rest form)))
    (make-instance '<m30-versioned-event>
                   :sequence sequence
                   :turn turn
                   :step step
                   :label (getf plist :label)
                   :count (getf plist :count 0)
                   :normalized (getf plist :normalized nil))))

(test event-descriptor-registration-metadata-and-validation
  (let* ((registry (lisp-harness.event.registry:make-event-registry))
         (upcaster-called 0)
         (descriptor
           (register-event-type registry
                                :type :m30-versioned
                                :version 2
                                :class-name '<m30-versioned-event>
                                :encoder #'%m30-versioned-encoder
                                :decoder #'%m30-versioned-decoder
                                :metadata '(:owner :m30 :audience :session)
                                :upcasters
                                (list (cons 1
                                            (lambda (form)
                                              (incf upcaster-called)
                                              (let ((plist (rest form)))
                                                (list :m30-versioned
                                                      :label (getf plist :label)
                                                      :count (getf plist :count 0)
                                                      :normalized t))))))))
    (is (typep descriptor '<event-descriptor>))
    (is (eq :m30-versioned (event-descriptor-type descriptor)))
    (is (= 2 (event-descriptor-version descriptor)))
    (is (eq '<m30-versioned-event> (event-descriptor-class-name descriptor)))
    (is (equal '(:owner :m30 :audience :session)
               (event-descriptor-metadata descriptor)))
    (is (= 1 (length (event-descriptor-upcasters descriptor))))
    (is (eq descriptor (find-event-descriptor registry :m30-versioned)))
    (is (equal '(:m30-versioned) (event-registry-types registry)))
    (is (= 1 (event-registry-descriptor-count registry)))
    (signals invalid-event-registry-entry
      (register-event-type registry :type :m30-versioned :version 2))
    (signals invalid-event-registry-entry
      (register-event-type registry :type :bad-version :version 0))
    (signals invalid-event-registry-entry
      (register-event-type registry :type :bad-encoder :encoder 42))
    (signals invalid-event-registry-entry
      (register-event-type registry :type :bad-upcaster :version 1
                           :upcasters (list (cons 1 (lambda (payload) payload)))))
    (let ((replacement
            (register-event-type registry :type :m30-versioned :version 3
                                 :replace t
                                 :encoder #'%m30-versioned-encoder
                                 :decoder #'%m30-versioned-decoder)))
      (is (= 3 (event-descriptor-version replacement)))
      (is (eq replacement (find-event-descriptor registry :m30-versioned))))))

(test versioned-encode-decode-and-session-log-upcasting
  (let* ((registry (lisp-harness.event.registry:make-event-registry))
         (upcast-count 0))
    (register-event-type registry
                         :type :m30-versioned
                         :version 2
                         :class-name '<m30-versioned-event>
                         :encoder #'%m30-versioned-encoder
                         :decoder #'%m30-versioned-decoder
                         :upcasters
                         (list (cons 1
                                     (lambda (form)
                                       (incf upcast-count)
                                       (let ((plist (rest form)))
                                         (list :m30-versioned
                                               :label (getf plist :label)
                                               :count (getf plist :count 0)
                                               :normalized t))))))
    (let ((event (make-instance '<m30-versioned-event>
                                :sequence 0 :turn 1 :step 1
                                :label "new" :count 7 :normalized nil)))
      (multiple-value-bind (payload version)
          (encode-event-payload registry :m30-versioned event)
        (is (= 2 version))
        (is (equal '(:m30-versioned :label "new" :count 7 :normalized nil) payload)))
      (let* ((encoded (encode-session-event event :registry registry))
             (decoded (decode-session-event encoded :registry registry)))
        (is (eq :m30-versioned (getf (rest encoded) :type)))
        (is (= 2 (getf (rest encoded) :version)))
        (is (typep decoded '<m30-versioned-event>))
        (is (string= "new" (m30-event-label decoded)))
        (is (= 7 (m30-event-count decoded)))
        (is (null (m30-event-normalized decoded)))))
    (let* ((legacy
             (list :session-event
                   :sequence 1
                   :turn 1
                   :step 1
                   :type :m30-versioned
                   :payload (list :m30-versioned :label "old" :count 3)))
           (decoded (decode-session-event legacy :registry registry)))
      (is (= 1 upcast-count))
      (is (typep decoded '<m30-versioned-event>))
      (is (string= "old" (m30-event-label decoded)))
      (is (= 3 (m30-event-count decoded)))
      (is (m30-event-normalized decoded)))
    (is (= 1 (length (getf (event-registry-dump registry) :types))))))

(test missing-upcasters-and-unknown-types-are-errors
  (let* ((registry (lisp-harness.event.registry:make-event-registry))
         (decoder (lambda (form sequence turn step)
                    (declare (ignore form))
                    (make-instance '<m30-versioned-event>
                                   :sequence (or sequence 0)
                                   :turn (or turn 1)
                                   :step (or step 1)
                                   :label "x"))))
    (signals unknown-event-type
      (encode-event-payload registry :missing-event nil))
    (signals unknown-event-type
      (decode-event-payload registry :missing-event '(:missing-event)))
    (register-event-type registry :type :m30-broken :version 3
                         :decoder decoder
                         :encoder (lambda (event) (declare (ignore event)) '(:m30-broken)))
    (signals invalid-event-version
      (decode-event-payload registry :m30-broken '(:m30-broken) :version 1))
    (signals invalid-event-version
      (decode-event-payload registry :m30-broken '(:m30-broken) :version 4))
    (signals invalid-event-version
      (decode-event-payload registry :m30-broken '(:m30-broken) :version 0))
    (register-event-upcaster registry :m30-broken 2 (lambda (payload) payload))
    (is (typep (decode-event-payload registry :m30-broken '(:m30-broken) :version 2)
               '<m30-versioned-event>))
    (signals invalid-event-registry-entry
      (register-event-upcaster registry :m30-broken 2 (lambda (payload) payload)))))

(test handler-priority-fallback-replacement-and-dispatch
  (let* ((registry (lisp-harness.event.registry:make-event-registry))
         (seen '()))
    (register-event-handler registry :projection :demo
                            (lambda (value) (push :low seen) (list :low value))
                            :name :low-handler :priority 1)
    (register-event-handler registry :projection :demo
                            (lambda (value) (push :high seen) (list :high value))
                            :name :high-handler :priority 5)
    (let ((handlers (event-registry-handlers registry :projection :demo)))
      (is (= 2 (length handlers)))
      (is (= 5 (event-handler-priority (first handlers))))
      (is (= 1 (event-handler-priority (second handlers)))))
    (is (equal '(:high 9)
               (call-event-handler registry :projection :demo (list 9))))
    (setf seen nil)
    (is (equal '((:high 9) (:low 9))
               (dispatch-event-handlers registry :projection :demo (list 9))))
    (is (equal '(:high :low) (reverse seen)))
    (signals invalid-event-registry-entry
      (register-event-handler registry :projection :demo
                              (lambda (value) value)
                              :name :high-handler :replace nil))
    (register-event-handler registry :projection :demo
                            (lambda (value) (list :replaced value))
                            :name :high-handler :priority 10)
    (is (= 2 (event-registry-handler-count registry :kind :projection :type :demo)))
    (is (equal '(:replaced 9)
               (call-event-handler registry :projection :demo (list 9))))
    (is (equal :none
               (call-event-handler registry :projection :demo (list 9)
                                   :name :missing :default :none)))
    (register-event-handler registry :projection :default
                            (lambda (value) (list :fallback value))
                            :name :demo)
    (is (equal '(:fallback 3)
               (call-event-handler registry :projection :other (list 3)
                                   :name :demo)))
    (signals invalid-event-registry-entry
      (register-event-handler registry :projection :demo 42))
    (let ((dump (event-registry-dump registry)))
      (is (equal '(:projection) (getf dump :handler-kinds))))))

(test built-in-mappings-are-registered-handlers
  (let ((registry (current-event-registry)))
    (dolist (type '(:message :turn-start :turn-end :step-start :step-end
                    :tool-schema-snapshot :assistant-attempt-start
                    :assistant-attempt-end :assistant-stream :tool-call
                    :permission :approval :tool-intent :tool-result :retry
                    :interruption :closer :tool-guard :sandbox
                    :compaction :artifact :instruction :extension))
      (let ((descriptor (find-event-descriptor registry type)))
        (is (typep descriptor '<event-descriptor>))
        (is (not (null (event-descriptor-encoder descriptor))))
        (is (not (null (event-descriptor-decoder descriptor)))
            )))
    (is (not (null (find-event-handler registry :projection :tool-call
                                       :name :tool-usage))))
    (is (not (null (find-event-handler registry :projection :tool-result
                                       :name :model-messages))))
    (is (not (null (find-event-handler registry :projection :compaction
                                       :name :compaction-state))))
    (is (not (null (find-event-handler registry :telemetry :turn-end
                                       :name :summary))))
    (is (not (null (find-event-handler registry :telemetry :step-end
                                       :name :span-step))))
    (is (not (null (find-event-handler registry :control :hook/pre-step
                                       :name :agent-event))))
    (is (not (null (find-event-handler registry :ndjson :default
                                       :name :envelope))))
    (dolist (type '(:turn-end :step-end :tool-call :tool-result
                    :assistant-attempt-end))
      (is (not (null (find-event-handler registry :telemetry type
                                         :name :summary)))))))

(test consumer-dispatch-through-overridden-registries
  (let ((log (make-session-log))
        (turn-event (make-turn-start-event :turn 1)))
    (session-log-append log turn-event)
    (let* ((registry (lisp-harness.event.registry:make-event-registry))
           (projection-seen 0))
      (register-event-handler registry :projection :turn-start
                              (lambda (event state)
                                (declare (ignore event state))
                                (incf projection-seen))
                              :name :tool-usage)
      (with-event-registry (registry)
        (session-log-tool-usage log))
      (is (= 1 projection-seen)))
    (let* ((registry (lisp-harness.event.registry:make-event-registry))
           (turn-end (make-turn-end-event :turn 1 :status :ok :stop-reason :completed)))
      (register-event-type registry :type :turn-end :version 1
                           :encoder (lambda (event)
                                      (declare (ignore event))
                                      '(:turn-end)))
      (register-event-handler registry :telemetry :turn-end
                              (lambda (event encoded)
                                (declare (ignore event encoded))
                                (list :turns 5 :tool-calls 2))
                              :name :summary)
      (with-event-registry (registry)
        (let ((summary (session-telemetry-summary (list turn-end))))
          (is (= 5 (getf summary :turns)))
          (is (= 2 (getf summary :tool-calls)))
          (is (= 0 (getf summary :model-steps))))))
    (let ((registry (lisp-harness.event.registry:make-event-registry)))
      (register-event-handler registry :control :hook/pre-step
                              (lambda (host agent-id info)
                                (declare (ignore host agent-id info))
                                :mapped)
                              :name :agent-event)
      (with-event-registry (registry)
        (is (eq :mapped
                (lisp-harness.control::%control-agent-pre-step-hook
                 nil "agent" nil)))))
    (let ((registry (lisp-harness.event.registry:make-event-registry)))
      (register-event-handler registry :ndjson :m30.custom
                              (lambda (event)
                                (declare (ignore event))
                                :custom-envelope)
                              :name :envelope)
      (with-event-registry (registry)
        (is (eq :custom-envelope
                (cli-json-event-envelope
                 (list :type :m30.custom :sequence 1 :data '(:run-id "run")))))))))
