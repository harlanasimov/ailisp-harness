(in-package #:ailh-tests)

(in-suite :ailh-event-registry)

(defclass m30-versioned-event (session-event)
  ((label :initarg :label :reader m30-event-label)
   (count :initarg :count :initform 0 :reader m30-event-count)
   (normalized :initarg :normalized :initform nil :reader m30-event-normalized)))

(defmethod session-event-type ((event m30-versioned-event))
  (declare (ignore event))
  :m30-versioned)

(defun %m30-versioned-encoder (event)
  (list :m30-versioned
        :label (m30-event-label event)
        :count (m30-event-count event)
        :normalized (m30-event-normalized event)))

(defun %m30-versioned-decoder (form sequence turn step)
  (let ((plist (rest form)))
    (make-instance 'm30-versioned-event
                   :sequence sequence
                   :turn turn
                   :step step
                   :label (getf plist :label)
                   :count (getf plist :count 0)
                   :normalized (getf plist :normalized nil))))

(test event-descriptor-registration-metadata-and-validation
  (let* ((registry (ailh-event-registry:make-event-registry))
         (upcaster-called 0)
         (descriptor
           (register-event-type registry
                                :type :m30-versioned
                                :version 2
                                :class-name 'm30-versioned-event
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
    (is (typep descriptor 'event-descriptor))
    (is (eq :m30-versioned (event-descriptor-type descriptor)))
    (is (= 2 (event-descriptor-version descriptor)))
    (is (eq 'm30-versioned-event (event-descriptor-class-name descriptor)))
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
  (let* ((registry (ailh-event-registry:make-event-registry))
         (upcast-count 0))
    (register-event-type registry
                         :type :m30-versioned
                         :version 2
                         :class-name 'm30-versioned-event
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
    (let ((event (make-instance 'm30-versioned-event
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
        (is (typep decoded 'm30-versioned-event))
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
      (is (typep decoded 'm30-versioned-event))
      (is (string= "old" (m30-event-label decoded)))
      (is (= 3 (m30-event-count decoded)))
      (is (m30-event-normalized decoded)))
    (is (= 1 (length (getf (event-registry-dump registry) :types))))))

(test missing-upcasters-and-unknown-types-are-errors
  (let* ((registry (ailh-event-registry:make-event-registry))
         (decoder (lambda (form sequence turn step)
                    (declare (ignore form))
                    (make-instance 'm30-versioned-event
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
               'm30-versioned-event))
    (signals invalid-event-registry-entry
      (register-event-upcaster registry :m30-broken 2 (lambda (payload) payload)))))

(test handler-priority-fallback-replacement-and-dispatch
  (let* ((registry (ailh-event-registry:make-event-registry))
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
        (is (typep descriptor 'event-descriptor))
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
    (let* ((registry (ailh-event-registry:make-event-registry))
           (projection-seen 0))
      (register-event-handler registry :projection :turn-start
                              (lambda (event state)
                                (declare (ignore event state))
                                (incf projection-seen))
                              :name :tool-usage)
      (with-event-registry (registry)
        (session-log-tool-usage log))
      (is (= 1 projection-seen)))
    (let* ((registry (ailh-event-registry:make-event-registry))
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
    (let ((registry (ailh-event-registry:make-event-registry)))
      (register-event-handler registry :control :hook/pre-step
                              (lambda (host agent-id info)
                                (declare (ignore host agent-id info))
                                :mapped)
                              :name :agent-event)
      (with-event-registry (registry)
        (is (eq :mapped
                (ailh-control::%control-agent-pre-step-hook
                 nil "agent" nil)))))
    (let ((registry (ailh-event-registry:make-event-registry)))
      (register-event-handler registry :ndjson :m30.custom
                              (lambda (event)
                                (declare (ignore event))
                                :custom-envelope)
                              :name :envelope)
      (with-event-registry (registry)
        (is (eq :custom-envelope
                (cli-json-event-envelope
                 (list :type :m30.custom :sequence 1 :data '(:run-id "run")))))))))

(test shared-event-envelope-fields-and-validation
  (let ((envelope (ailh-event-registry:make-event-envelope
                   :id "evt-1"
                   :type :demo.envelope
                   :version 2
                   :payload '(:value 9)
                   :metadata '(:source :test)
                   :correlation-id "corr-1"
                   :causation-id "cause-1"
                   :occurred-at 123.5)))
    (is (typep envelope 'ailh-event-registry:event-envelope))
    (is (string= "evt-1" (ailh-event-registry:event-envelope-id envelope)))
    (is (eq :demo.envelope (ailh-event-registry:event-envelope-type envelope)))
    (is (= 2 (ailh-event-registry:event-envelope-version envelope)))
    (is (equal '(:value 9) (ailh-event-registry:event-envelope-payload envelope)))
    (is (equal '(:source :test)
               (ailh-event-registry:event-envelope-metadata envelope)))
    (is (string= "corr-1"
                 (ailh-event-registry:event-envelope-correlation-id envelope)))
    (is (string= "cause-1"
                 (ailh-event-registry:event-envelope-causation-id envelope)))
    (is (= 123.5 (ailh-event-registry:event-envelope-occurred-at envelope)))
    (is (= 1 (ailh-event-registry:event-envelope-version
              (ailh-event-registry:make-event-envelope :type :demo.envelope)))))
  (signals ailh-event-registry:invalid-event-envelope
    (ailh-event-registry:make-event-envelope :type "not-a-keyword"))
  (signals ailh-event-registry:invalid-event-envelope
    (ailh-event-registry:make-event-envelope :type :demo.envelope :version 0))
  (signals ailh-event-registry:invalid-event-envelope
    (ailh-event-registry:make-event-envelope :type :demo.envelope :metadata '(:odd)))
  (signals ailh-event-registry:invalid-event-envelope
    (ailh-event-registry:make-event-envelope :type :demo.envelope :id ""))
  (signals ailh-event-registry:invalid-event-envelope
    (ailh-event-registry:make-event-envelope :type :demo.envelope :correlation-id 42))
  (signals ailh-event-registry:invalid-event-envelope
    (ailh-event-registry:make-event-envelope :type :demo.envelope :causation-id 42))
  (signals ailh-event-registry:invalid-event-envelope
    (ailh-event-registry:make-event-envelope :type :demo.envelope :occurred-at :not-a-time)))

(test shared-event-envelope-codec-and-upcast-api
  (let* ((registry (ailh-event-registry:make-event-registry))
         (upcast-count 0))
    (register-event-type registry
                         :type :demo.plain
                         :version 2
                         :encoder (lambda (event)
                                    (list :demo.plain
                                          :value (getf event :value)
                                          :normalized nil))
                         :decoder (lambda (form sequence turn step)
                                    (declare (ignore sequence turn step))
                                    (let ((plist (rest form)))
                                      (list :value (getf plist :value)
                                            :normalized (getf plist :normalized nil))))
                         :upcasters
                         (list (cons 1
                                     (lambda (payload)
                                       (incf upcast-count)
                                       (let ((plist (rest payload)))
                                         (list :demo.plain
                                               :value (getf plist :value)
                                               :normalized t))))))
    (let* ((envelope (ailh-event-registry:encode-event-envelope
                      registry :demo.plain '(:value 9)
                      :id "evt-2"
                      :metadata '(:source :test)
                      :correlation-id "corr-2"
                      :occurred-at 42.0))
           (decoded (ailh-event-registry:decode-event-envelope registry envelope)))
      (is (= 2 (ailh-event-registry:event-envelope-version envelope)))
      (is (equal '(:demo.plain :value 9 :normalized nil)
                 (ailh-event-registry:event-envelope-payload envelope)))
      (is (equal '(:value 9 :normalized nil) decoded))
      (is (= 0 upcast-count)))
    (let* ((legacy (ailh-event-registry:make-event-envelope
                    :type :demo.plain
                    :version 1
                    :payload '(:demo.plain :value 5)))
           (decoded (ailh-event-registry:decode-event-envelope registry legacy)))
      (is (= 1 upcast-count))
      (is (equal '(:value 5 :normalized t) decoded)))
    (multiple-value-bind (payload version)
        (ailh-event-registry:upcast-event-payload
         registry :demo.plain '(:demo.plain :value 7) :version 1)
      (is (= 2 version))
      (is (equal '(:demo.plain :value 7 :normalized t) payload))
      (is (= 2 upcast-count)))
    (signals invalid-event-version
      (ailh-event-registry:upcast-event-payload
       registry :demo.plain '(:demo.plain :value 7) :version 0))))

(test duplicate-event-type-and-version-conflict-conditions
  (let ((registry (ailh-event-registry:make-event-registry)))
    (register-event-type registry :type :demo.duplicate :version 2)
    (let ((condition nil))
      (handler-case
          (register-event-type registry :type :demo.duplicate :version 2)
        (ailh-event-registry:duplicate-event-type (caught)
          (setf condition caught)))
      (is (typep condition 'ailh-event-registry:duplicate-event-type))
      (is (= 2 (ailh-event-registry:duplicate-event-type-existing-version condition))))
    (signals ailh-event-registry:event-version-conflict
      (register-event-type registry :type :demo.duplicate :version 1 :replace t))
    (is (= 3 (event-descriptor-version
              (register-event-type registry :type :demo.duplicate :version 3 :replace t))))
    (register-event-upcaster registry :demo.duplicate 2 #'identity)
    (let ((condition nil))
      (handler-case
          (register-event-upcaster registry :demo.duplicate 2 #'identity)
        (ailh-event-registry:duplicate-event-upcaster (caught)
          (setf condition caught)))
      (is (typep condition 'ailh-event-registry:duplicate-event-upcaster))
      (is (= 2 (ailh-event-registry:duplicate-event-upcaster-from-version condition))))
    (let ((condition nil))
      (handler-case
          (register-event-upcaster registry :demo.duplicate 3 #'identity)
        (ailh-event-registry:event-version-conflict (caught)
          (setf condition caught)))
      (is (typep condition 'ailh-event-registry:event-version-conflict))
      (is (= 3 (ailh-event-registry:event-version-conflict-version condition)))
      (is (= 3 (ailh-event-registry:event-version-conflict-current-version condition))))))

(test event-envelope-protocol-has-no-domain-system-dependencies
  (let ((dependencies
          (mapcar (lambda (dependency)
                    (cond
                      ((stringp dependency) dependency)
                      ((typep dependency 'asdf:system)
                       (asdf:component-name dependency))
                      (t (princ-to-string dependency))))
                  (asdf:system-depends-on (asdf:find-system "ailh-foundation")))))
    (dolist (forbidden '("ailh-agent" "ailh-session" "ailh-llm"
                         "ailh-tools" "ailh-orchestration"
                         "ailh-control" "ailh-cli"))
      (is (not (member forbidden dependencies :test #'string=))
          "ailh-foundation must not depend on ~A" forbidden))))

(test event-descriptor-payload-schema-and-dispatch-mode-contract
  (let* ((registry (ailh-event-registry:make-event-registry))
         (schema '(:plist :tag :demo :allow-unknown-p t
                   :fields ((:id :keyword :required-p t)
                            (:count :integer)
                            (:tags (:list-of :string)))))
         (descriptor
           (register-event-type registry
                                :type :m30-key-event
                                :version 1
                                :dispatch-mode :cascade
                                :payload-schema schema
                                :metadata '(:category :kernel-event
                                            :owner :tests
                                            :key-event-p t))))
    (is (eq :cascade (event-descriptor-dispatch-mode descriptor)))
    (is (equal schema (event-descriptor-payload-schema descriptor)))
    (is (event-descriptor-key-event-p descriptor))
    (signals invalid-event-registry-entry
      (register-event-type registry
                           :type :m30-missing-mode
                           :version 1
                           :payload-schema '(:type :plist)
                           :metadata '(:category :kernel-event
                                       :owner :tests
                                       :key-event-p t)))
    (signals invalid-event-registry-entry
      (register-event-type registry
                           :type :m30-missing-schema
                           :version 1
                           :dispatch-mode :emit
                           :metadata '(:category :kernel-event
                                       :owner :tests
                                       :key-event-p t)))
    (signals invalid-event-registry-entry
      (register-event-type registry
                           :type :m30-bad-mode
                           :version 1
                           :dispatch-mode :bogus
                           :payload-schema :any
                           :metadata '(:category :kernel-event
                                       :owner :tests
                                       :key-event-p t)))
    (signals invalid-event-registry-entry
      (register-event-type registry
                           :type :m30-bad-schema
                           :version 1
                           :dispatch-mode :emit
                           :payload-schema '(:plist :fields ((:id :bogus)))))
    (signals event-contract-violation
      (check-event-dispatch-mode registry :m30-key-event :emit))
    (is (eq :cascade
            (check-event-dispatch-mode registry :m30-key-event :cascade)))
    (is (eq :cascade
            (check-event-dispatch-mode registry :m30-key-event :waterfall)))
    (signals unknown-event-type
      (check-event-dispatch-mode registry :m30-unknown :emit))))

(test event-payload-schema-validation-and-codec-enforcement
  (let* ((registry (ailh-event-registry:make-event-registry))
         (schema '(:plist :tag :validated :allow-unknown-p nil
                   :fields ((:id :keyword :required-p t)
                            (:enabled :boolean :required-p t)
                            (:values (:list-of :integer)))))
         (encode-count 0)
         (decode-count 0))
    (register-event-type registry
                         :type :m30-validated
                         :version 1
                         :dispatch-mode :emit
                         :payload-schema schema
                         :encoder (lambda (payload)
                                    (incf encode-count)
                                    payload)
                         :decoder (lambda (payload sequence turn step)
                                    (declare (ignore sequence turn step))
                                    (incf decode-count)
                                    payload)
                         :metadata '(:category :kernel-event
                                     :owner :tests
                                     :key-event-p t))
    (validate-event-payload registry :m30-validated
                            '(:validated :id :demo :enabled t
                              :values (1 2 3)))
    (signals invalid-event-payload
      (validate-event-payload registry :m30-validated
                              '(:validated :id :demo :enabled t
                                :values (1 "bad" 3))))
    (signals invalid-event-payload
      (validate-event-payload registry :m30-validated
                              '(:validated :id :demo :enabled t
                                :values (1 2) :unknown t)))
    (signals invalid-event-payload
      (validate-event-payload registry :m30-validated
                              '(:validated :id :demo)))
    (is (equal '(:validated :id :demo :enabled nil :values ())
               (encode-event-payload
                registry :m30-validated
                '(:validated :id :demo :enabled nil :values ()))))
    (is (= 1 encode-count))
    (signals invalid-event-payload
      (encode-event-payload registry :m30-validated
                            '(:validated :id :demo :enabled :bad
                              :values ())))
    (is (equal '(:validated :id :demo :enabled t :values (1))
               (decode-event-payload
                registry :m30-validated
                '(:validated :id :demo :enabled t :values (1)))))
    (is (= 1 decode-count))
    (signals invalid-event-payload
      (decode-event-payload
       registry :m30-validated
       '(:validated :id :demo :enabled t :values ("bad"))))
    (let ((report (event-registry-contract-report registry)))
      (is (getf report :ok))
      (is (null (getf report :issues)))
      (is (= 1 (getf (getf report :summary) :key-events)))
      (is (equal '(:emit) (getf report :dispatch-modes))))))

(test kernel-dispatch-validates-event-contract-and-honors-scope-ownership
  (let* ((scope (make-scope :name :m31-event-contract-scope))
         (foundation-registry (ailh-event-registry:current-event-registry))
         (kernel-registry (ailh-kernel:make-event-registry))
         (calls 0)
         (schema '(:plist :allow-unknown-p nil
                   :fields ((:id :keyword :required-p t)
                            (:count :integer)))))
    (unwind-protect
         (progn
           (ailh-event-registry:register-event-type
            foundation-registry
            :type :m31/contracted
            :version 1
            :dispatch-mode :cascade
            :payload-schema schema
            :metadata '(:category :kernel-event :owner :tests
                        :key-event-p t)
            :scope scope)
           (ailh-kernel:event-registry-register
            kernel-registry :m31/contracted
            (lambda (context &optional next)
              (declare (ignore context))
              (incf calls)
              (when next (funcall next))))
           (let ((event (make-runtime-event
                         :m31/contracted
                         :data '(:id :demo :count 2))))
             (signals event-contract-violation
               (dispatch-event kernel-registry event :mode :emit))
             (is (zerop calls))
             (signals invalid-event-payload
               (dispatch-event
                kernel-registry
                (make-runtime-event
                 :m31/contracted
                 :data '(:id :demo :count "bad"))
                :mode :cascade))
             (is (zerop calls))
             (dispatch-event kernel-registry event :mode :cascade)
             (dispatch-event kernel-registry event :mode :waterfall)
             (is (= 2 calls)))
           (scope-dispose scope :signal-errors nil)
           (is (null (ailh-event-registry:find-event-descriptor
                      foundation-registry :m31/contracted)))
           (is (null (ailh-kernel:event-registry-find-contract
                      kernel-registry :m31/contracted)))
           (dispatch-event
            kernel-registry
            (make-runtime-event :m31/contracted :data '(:id :demo))
            :mode :cascade)
           (is (= 3 calls)))
      (unless (scope-disposed-p scope)
        (scope-dispose scope :signal-errors nil)))))

(test event-contract-descriptor-owned-by-effect-fiber-and-isolated-registry
  (let ((scope (make-scope :name :m31-event-contract-fiber))
        (kernel-registry (ailh-kernel:make-event-registry))
        (isolated-kernel-registry
          (ailh-kernel:make-event-registry :inherit-default-contracts nil))
        (isolated-registry (ailh-event-registry:make-event-registry)))
    (unwind-protect
         (progn
           (with-effect-fiber (fiber scope :id :m31-contract-owner)
             (ailh-event-registry:register-event-type
              (ailh-event-registry:current-event-registry)
              :type :m31/fiber-contract
              :version 1
              :dispatch-mode :emit
              :payload-schema '(:plist :allow-unknown-p t
                                :fields ((:id :keyword :required-p t)))
              :metadata '(:category :kernel-event :owner :tests
                          :key-event-p t)))
           (is (ailh-event-registry:find-event-descriptor
                (ailh-event-registry:current-event-registry)
                :m31/fiber-contract))
           (is (typep (ailh-kernel:event-registry-find-contract
                       kernel-registry :m31/fiber-contract)
                      'ailh-event-registry:event-descriptor))
           (is (null (ailh-kernel:event-registry-find-contract
                      isolated-kernel-registry :m31/fiber-contract)))
           (scope-dispose scope :signal-errors nil)
           (is (null (ailh-event-registry:find-event-descriptor
                      (ailh-event-registry:current-event-registry)
                      :m31/fiber-contract)))
           (is (null (ailh-kernel:event-registry-find-contract
                      kernel-registry :m31/fiber-contract)))
           (ailh-event-registry:register-event-type
            isolated-registry
            :type :m31/isolated-contract
            :version 1
            :dispatch-mode :emit
            :payload-schema '(:plist :allow-unknown-p t
                              :fields ((:id :keyword :required-p t)))
            :metadata '(:category :kernel-event :owner :tests
                        :key-event-p t))
           (is (ailh-event-registry:find-event-descriptor
                isolated-registry :m31/isolated-contract))
           (is (null (ailh-event-registry:find-event-descriptor
                      (ailh-event-registry:current-event-registry)
                      :m31/isolated-contract))))
      (unless (scope-disposed-p scope)
        (scope-dispose scope :signal-errors nil)))))
