(in-package #:ailh-tests)

(in-suite :ailh-event-catalog)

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
  (let* ((registry (ailh-event-catalog:make-event-catalog))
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
    (is (equal '(:m30-versioned) (event-catalog-types registry)))
    (is (= 1 (event-catalog-descriptor-count registry)))
    (signals invalid-event-catalog-entry
      (register-event-type registry :type :m30-versioned :version 2))
    (signals invalid-event-catalog-entry
      (register-event-type registry :type :bad-version :version 0))
    (signals invalid-event-catalog-entry
      (register-event-type registry :type :bad-encoder :encoder 42))
    (signals invalid-event-catalog-entry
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
  (let* ((registry (ailh-event-catalog:make-event-catalog))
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
    (is (= 1 (length (getf (event-catalog-dump registry) :types))))))

(test missing-upcasters-and-unknown-types-are-errors
  (let* ((registry (ailh-event-catalog:make-event-catalog))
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
    (signals invalid-event-catalog-entry
      (register-event-upcaster registry :m30-broken 2 (lambda (payload) payload)))))

(test handler-priority-fallback-replacement-and-dispatch
  (let* ((registry (ailh-event-catalog:make-event-catalog))
         (seen '()))
    (register-event-handler registry :projection :demo
                            (lambda (value) (push :low seen) (list :low value))
                            :name :low-handler :priority 1)
    (register-event-handler registry :projection :demo
                            (lambda (value) (push :high seen) (list :high value))
                            :name :high-handler :priority 5)
    (let ((handlers (event-catalog-handlers registry :projection :demo)))
      (is (= 2 (length handlers)))
      (is (= 5 (event-handler-priority (first handlers))))
      (is (= 1 (event-handler-priority (second handlers)))))
    (is (equal '(:high 9)
               (call-event-handler registry :projection :demo (list 9))))
    (setf seen nil)
    (is (equal '((:high 9) (:low 9))
               (dispatch-event-handlers registry :projection :demo (list 9))))
    (is (equal '(:high :low) (reverse seen)))
    (signals invalid-event-catalog-entry
      (register-event-handler registry :projection :demo
                              (lambda (value) value)
                              :name :high-handler :replace nil))
    (register-event-handler registry :projection :demo
                            (lambda (value) (list :replaced value))
                            :name :high-handler :priority 10)
    (is (= 2 (event-catalog-handler-count registry :kind :projection :type :demo)))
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
    (signals invalid-event-catalog-entry
      (register-event-handler registry :projection :demo 42))
    (let ((dump (event-catalog-dump registry)))
      (is (equal '(:projection) (getf dump :handler-kinds))))))

(test built-in-mappings-are-registered-handlers
  (let ((registry (current-event-catalog)))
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
    (let* ((registry (ailh-event-catalog:make-event-catalog))
           (projection-seen 0))
      (register-event-handler registry :projection :turn-start
                              (lambda (event state)
                                (declare (ignore event state))
                                (incf projection-seen))
                              :name :tool-usage)
      (with-event-catalog (registry)
        (session-log-tool-usage log))
      (is (= 1 projection-seen)))
    (let* ((registry (ailh-event-catalog:make-event-catalog))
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
      (with-event-catalog (registry)
        (let ((summary (session-telemetry-summary (list turn-end))))
          (is (= 5 (getf summary :turns)))
          (is (= 2 (getf summary :tool-calls)))
          (is (= 0 (getf summary :model-steps))))))
    (let ((registry (ailh-event-catalog:make-event-catalog)))
      (register-event-handler registry :control :hook/pre-step
                              (lambda (host agent-id info)
                                (declare (ignore host agent-id info))
                                :mapped)
                              :name :agent-event)
      (with-event-catalog (registry)
        (is (eq :mapped
                (ailh-control::%control-agent-pre-step-hook
                 nil "agent" nil)))))
    (let ((registry (ailh-event-catalog:make-event-catalog)))
      (register-event-handler registry :ndjson :m30.custom
                              (lambda (event)
                                (declare (ignore event))
                                :custom-envelope)
                              :name :envelope)
      (with-event-catalog (registry)
        (is (eq :custom-envelope
                (cli-json-event-envelope
                 (list :type :m30.custom :sequence 1 :data '(:run-id "run")))))))))

(test shared-event-envelope-fields-and-validation
  (let ((envelope (ailh-event-catalog:make-event-envelope
                   :id "evt-1"
                   :type :demo.envelope
                   :version 2
                   :payload '(:value 9)
                   :metadata '(:source :test)
                   :correlation-id "corr-1"
                   :causation-id "cause-1"
                   :occurred-at 123.5)))
    (is (typep envelope 'ailh-event-catalog:event-envelope))
    (is (string= "evt-1" (ailh-event-catalog:event-envelope-id envelope)))
    (is (eq :demo.envelope (ailh-event-catalog:event-envelope-type envelope)))
    (is (= 2 (ailh-event-catalog:event-envelope-version envelope)))
    (is (equal '(:value 9) (ailh-event-catalog:event-envelope-payload envelope)))
    (is (equal '(:source :test)
               (ailh-event-catalog:event-envelope-metadata envelope)))
    (is (string= "corr-1"
                 (ailh-event-catalog:event-envelope-correlation-id envelope)))
    (is (string= "cause-1"
                 (ailh-event-catalog:event-envelope-causation-id envelope)))
    (is (= 123.5 (ailh-event-catalog:event-envelope-occurred-at envelope)))
    (is (= 1 (ailh-event-catalog:event-envelope-version
              (ailh-event-catalog:make-event-envelope :type :demo.envelope)))))
  (signals ailh-event-catalog:invalid-event-envelope
    (ailh-event-catalog:make-event-envelope :type "not-a-keyword"))
  (signals ailh-event-catalog:invalid-event-envelope
    (ailh-event-catalog:make-event-envelope :type :demo.envelope :version 0))
  (signals ailh-event-catalog:invalid-event-envelope
    (ailh-event-catalog:make-event-envelope :type :demo.envelope :metadata '(:odd)))
  (signals ailh-event-catalog:invalid-event-envelope
    (ailh-event-catalog:make-event-envelope :type :demo.envelope :id ""))
  (signals ailh-event-catalog:invalid-event-envelope
    (ailh-event-catalog:make-event-envelope :type :demo.envelope :correlation-id 42))
  (signals ailh-event-catalog:invalid-event-envelope
    (ailh-event-catalog:make-event-envelope :type :demo.envelope :causation-id 42))
  (signals ailh-event-catalog:invalid-event-envelope
    (ailh-event-catalog:make-event-envelope :type :demo.envelope :occurred-at :not-a-time)))

(test shared-event-envelope-codec-and-upcast-api
  (let* ((registry (ailh-event-catalog:make-event-catalog))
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
    (let* ((envelope (ailh-event-catalog:encode-event-envelope
                      registry :demo.plain '(:value 9)
                      :id "evt-2"
                      :metadata '(:source :test)
                      :correlation-id "corr-2"
                      :occurred-at 42.0))
           (decoded (ailh-event-catalog:decode-event-envelope registry envelope)))
      (is (= 2 (ailh-event-catalog:event-envelope-version envelope)))
      (is (equal '(:demo.plain :value 9 :normalized nil)
                 (ailh-event-catalog:event-envelope-payload envelope)))
      (is (equal '(:value 9 :normalized nil) decoded))
      (is (= 0 upcast-count)))
    (let* ((legacy (ailh-event-catalog:make-event-envelope
                    :type :demo.plain
                    :version 1
                    :payload '(:demo.plain :value 5)))
           (decoded (ailh-event-catalog:decode-event-envelope registry legacy)))
      (is (= 1 upcast-count))
      (is (equal '(:value 5 :normalized t) decoded)))
    (multiple-value-bind (payload version)
        (ailh-event-catalog:upcast-event-payload
         registry :demo.plain '(:demo.plain :value 7) :version 1)
      (is (= 2 version))
      (is (equal '(:demo.plain :value 7 :normalized t) payload))
      (is (= 2 upcast-count)))
    (signals invalid-event-version
      (ailh-event-catalog:upcast-event-payload
       registry :demo.plain '(:demo.plain :value 7) :version 0))))

(test duplicate-event-type-and-version-conflict-conditions
  (let ((registry (ailh-event-catalog:make-event-catalog)))
    (register-event-type registry :type :demo.duplicate :version 2)
    (let ((condition nil))
      (handler-case
          (register-event-type registry :type :demo.duplicate :version 2)
        (ailh-event-catalog:duplicate-event-type (caught)
          (setf condition caught)))
      (is (typep condition 'ailh-event-catalog:duplicate-event-type))
      (is (= 2 (ailh-event-catalog:duplicate-event-type-existing-version condition))))
    (signals ailh-event-catalog:event-version-conflict
      (register-event-type registry :type :demo.duplicate :version 1 :replace t))
    (is (= 3 (event-descriptor-version
              (register-event-type registry :type :demo.duplicate :version 3 :replace t))))
    (register-event-upcaster registry :demo.duplicate 2 #'identity)
    (let ((condition nil))
      (handler-case
          (register-event-upcaster registry :demo.duplicate 2 #'identity)
        (ailh-event-catalog:duplicate-event-upcaster (caught)
          (setf condition caught)))
      (is (typep condition 'ailh-event-catalog:duplicate-event-upcaster))
      (is (= 2 (ailh-event-catalog:duplicate-event-upcaster-from-version condition))))
    (let ((condition nil))
      (handler-case
          (register-event-upcaster registry :demo.duplicate 3 #'identity)
        (ailh-event-catalog:event-version-conflict (caught)
          (setf condition caught)))
      (is (typep condition 'ailh-event-catalog:event-version-conflict))
      (is (= 3 (ailh-event-catalog:event-version-conflict-version condition)))
      (is (= 3 (ailh-event-catalog:event-version-conflict-current-version condition))))))

(test event-envelope-protocol-has-no-domain-system-dependencies
  (let ((dependencies
          (mapcar (lambda (dependency)
                    (cond
                      ((stringp dependency) dependency)
                      ((typep dependency 'asdf:system)
                       (asdf:component-name dependency))
                      (t (princ-to-string dependency))))
                  (asdf:system-depends-on (asdf:find-system "ailh-foundation")))))
    (dolist (forbidden '("ailh-agent-runtime" "ailh-session" "ailh-llm"
                         "ailh-tools" "ailh-orchestration"
                         "ailh-control" "ailh-cli"))
      (is (not (member forbidden dependencies :test #'string=))
          "ailh-foundation must not depend on ~A" forbidden))))

(test event-descriptor-payload-schema-and-dispatch-mode-contract
  (let* ((registry (ailh-event-catalog:make-event-catalog))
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
    (signals invalid-event-catalog-entry
      (register-event-type registry
                           :type :m30-missing-mode
                           :version 1
                           :payload-schema '(:type :plist)
                           :metadata '(:category :kernel-event
                                       :owner :tests
                                       :key-event-p t)))
    (signals invalid-event-catalog-entry
      (register-event-type registry
                           :type :m30-missing-schema
                           :version 1
                           :dispatch-mode :emit
                           :metadata '(:category :kernel-event
                                       :owner :tests
                                       :key-event-p t)))
    (signals invalid-event-catalog-entry
      (register-event-type registry
                           :type :m30-bad-mode
                           :version 1
                           :dispatch-mode :bogus
                           :payload-schema :any
                           :metadata '(:category :kernel-event
                                       :owner :tests
                                       :key-event-p t)))
    (signals invalid-event-catalog-entry
      (register-event-type registry
                           :type :m30-bad-schema
                           :version 1
                           :dispatch-mode :emit
                           :payload-schema '(:plist :fields ((:id :bogus)))))
    (signals invalid-event-catalog-entry
      (register-event-type registry
                           :type :m30-legacy-metadata-contract
                           :version 1
                           :metadata '(:category :kernel-event
                                       :owner :tests
                                       :key-event-p t
                                       :dispatch-mode :emit
                                       :payload-schema (:type :plist))))
    (signals invalid-event-catalog-entry
      (register-event-type registry
                           :type :m30-legacy-metadata-schema
                           :version 1
                           :metadata '(:payload-schema (:type :plist))))))

(test event-payload-schema-validation-and-codec-enforcement
  (let* ((registry (ailh-event-catalog:make-event-catalog))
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
    (let ((report (event-catalog-contract-report registry)))
      (is (getf report :ok))
      (is (null (getf report :issues)))
      (is (= 1 (getf (getf report :summary) :key-events)))
      (is (equal '(:emit) (getf report :dispatch-modes))))))

(test kernel-dispatch-validates-event-contract-and-honors-scope-ownership
  (let* ((scope (make-scope :name :m31-event-contract-scope))
         (foundation-registry (ailh-event-catalog:current-event-catalog))
         (kernel-registry (ailh-kernel:make-event-bus))
         (calls 0)
         (schema '(:plist :allow-unknown-p nil
                   :fields ((:id :keyword :required-p t)
                            (:count :integer)))))
    (unwind-protect
         (progn
           (ailh-event-catalog:register-event-type
            foundation-registry
            :type :m31/contracted
            :version 1
            :dispatch-mode :cascade
            :payload-schema schema
            :metadata '(:category :kernel-event :owner :tests
                        :key-event-p t)
            :scope scope)
           (ailh-kernel:event-bus-register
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
             (signals invalid-event
               (dispatch-event kernel-registry event :mode :waterfall))
             (is (= 1 calls)))
           (scope-dispose scope :signal-errors nil)
           (is (null (ailh-event-catalog:find-event-descriptor
                      foundation-registry :m31/contracted)))
           (is (null (ailh-kernel:find-event-contract
                      (ailh-kernel:event-bus-contract-registry kernel-registry)
                      :m31/contracted)))
           (dispatch-event
            kernel-registry
            (make-runtime-event :m31/contracted :data '(:id :demo))
            :mode :cascade)
           (is (= 2 calls)))
      (unless (scope-disposed-p scope)
        (scope-dispose scope :signal-errors nil)))))

(test event-contract-descriptor-owned-by-effect-fiber-and-isolated-registry
  (let ((scope (make-scope :name :m31-event-contract-fiber))
        (kernel-registry (ailh-kernel:make-event-bus))
        (isolated-kernel-registry
          (ailh-kernel:make-event-bus
           :contract-registry
           (ailh-kernel:make-event-contract-registry
            :inherit-default-contracts nil :isolated t)))
        (isolated-registry (ailh-event-catalog:make-event-catalog)))
    (unwind-protect
         (progn
           (with-resource-owner (fiber scope :id :m31-contract-owner)
             (ailh-event-catalog:register-event-type
              (ailh-event-catalog:current-event-catalog)
              :type :m31/fiber-contract
              :version 1
              :dispatch-mode :emit
              :payload-schema '(:plist :allow-unknown-p t
                                :fields ((:id :keyword :required-p t)))
              :metadata '(:category :kernel-event :owner :tests
                          :key-event-p t)))
           (is (ailh-event-catalog:find-event-descriptor
                (ailh-event-catalog:current-event-catalog)
                :m31/fiber-contract))
           (is (typep (ailh-kernel:find-event-contract
                       (ailh-kernel:event-bus-contract-registry kernel-registry)
                       :m31/fiber-contract)
                      'ailh-event-catalog:event-descriptor))
           (is (null (ailh-kernel:find-event-contract
                      (ailh-kernel:event-bus-contract-registry
                       isolated-kernel-registry)
                      :m31/fiber-contract)))
           (scope-dispose scope :signal-errors nil)
           (is (null (ailh-event-catalog:find-event-descriptor
                      (ailh-event-catalog:current-event-catalog)
                      :m31/fiber-contract)))
           (is (null (ailh-kernel:find-event-contract
                      (ailh-kernel:event-bus-contract-registry kernel-registry)
                      :m31/fiber-contract)))
           (ailh-event-catalog:register-event-type
            isolated-registry
            :type :m31/isolated-contract
            :version 1
            :dispatch-mode :emit
            :payload-schema '(:plist :allow-unknown-p t
                              :fields ((:id :keyword :required-p t)))
            :metadata '(:category :kernel-event :owner :tests
                        :key-event-p t))
           (is (ailh-event-catalog:find-event-descriptor
                isolated-registry :m31/isolated-contract))
           (is (null (ailh-event-catalog:find-event-descriptor
                      (ailh-event-catalog:current-event-catalog)
                      :m31/isolated-contract))))
      (unless (scope-disposed-p scope)
        (scope-dispose scope :signal-errors nil)))))

(test event-contract-registry-isolation-kernel-context-scope-and-codec-reuse
  ;; Host, default kernel, context, and root scope share the host descriptor catalog.
  (let ((kernel (make-kernel)))
    (unwind-protect
         (let ((registry (kernel-event-contract-registry kernel)))
           (is (eq registry (context-event-contract-registry
                             (kernel-context kernel))))
           (is (eq registry (event-bus-contract-registry
                             (kernel-event-bus kernel))))
           (is (eq registry (scope-event-contract-registry
                             (kernel-root-scope kernel))))
           (is (not (null (ailh-event-catalog:find-event-descriptor
                           registry :approval)))))
      (ignore-errors (kernel-stop kernel))))
  ;; Isolated kernel catalog does not inherit host descriptors; local descriptors
  ;; are visible to dispatch, codec payload validation, and session codec registration.
  (let* ((registry (make-event-contract-registry
                    :inherit-default-contracts nil :isolated t))
         (kernel (make-kernel :event-contract-registry registry))
         (bus (kernel-event-bus kernel))
         (calls 0))
    (unwind-protect
         (progn
           (is (null (ailh-event-catalog:find-event-descriptor
                      registry :approval)))
           (is (null (ailh-event-catalog:find-event-descriptor
                      (ailh-event-catalog:current-event-catalog)
                      :m31/kernel-local)))
           (ailh-event-catalog:register-event-type
            registry
            :type :m31/kernel-local
            :version 1
            :dispatch-mode :cascade
            :payload-schema '(:plist :allow-unknown-p nil
                              :fields ((:id :keyword :required-p t)))
            :metadata '(:category :kernel-event :owner :tests
                        :key-event-p t))
           (is (typep (ailh-event-catalog:find-event-descriptor
                       registry :m31/kernel-local)
                      'ailh-event-catalog:event-descriptor))
           (event-bus-register
            bus :m31/kernel-local
            (lambda (context next)
              (declare (ignore context))
              (incf calls)
              (funcall next)))
           (signals event-contract-violation
             (dispatch-event bus
                             (make-runtime-event :m31/kernel-local
                                                 :data '(:id :demo))
                             :mode :emit))
           (signals invalid-event-payload
             (dispatch-event bus
                             (make-runtime-event :m31/kernel-local
                                                 :data '(:id "bad"))
                             :mode :cascade))
           (dispatch-event bus
                           (make-runtime-event :m31/kernel-local
                                               :data '(:id :demo))
                           :mode :cascade)
           (is (= 1 calls))
           (let ((codec-registry (make-event-contract-registry
                                  :inherit-default-contracts nil :isolated t)))
             (ailh-event-catalog:register-event-type
              codec-registry
              :type :m31/codec
              :version 1
              :dispatch-mode :emit
              :encoder (lambda (event) (list :value event))
              :decoder (lambda (payload sequence turn step)
                         (declare (ignore sequence turn step))
                         (getf payload :value))
              :metadata '(:category :kernel-event :owner :tests))
             (is (equal '(:value 42)
                        (ailh-event-catalog:encode-event-payload
                         codec-registry :m31/codec 42)))
             (is (= 42
                    (ailh-event-catalog:decode-event-payload
                     codec-registry :m31/codec '(:value 42))))
             (is (null (ailh-event-catalog:find-event-descriptor
                        codec-registry :approval))))
           (ailh-agent-codec:register-session-event-codecs registry)
           (let ((descriptor (ailh-event-catalog:find-event-descriptor
                              registry :approval)))
             (is (typep descriptor 'ailh-event-catalog:event-descriptor))
             (is (not (null (ailh-event-catalog:event-descriptor-encoder
                             descriptor))))
             (is (not (null (ailh-event-catalog:event-descriptor-decoder
                             descriptor)))))
           (let* ((event (make-message-event
                          :message (make-user-message "catalog echo")
                          :delivery :normal
                          :turn 1))
                  (encoded (encode-session-event event :registry registry))
                  (decoded (decode-session-event encoded :registry registry)))
             (is (eq :message (session-event-type decoded)))
             (is (string= "catalog echo"
                          (message-content
                           (message-event-message decoded))))))
      (ignore-errors (kernel-stop kernel))))
  ;; Context-bound isolated registry is adopted by the kernel; scope overlays
  ;; isolate local descriptors and honor isolated scopes without parent fallback.
  (let* ((context (make-context))
         (registry (make-event-contract-registry
                    :inherit-default-contracts nil :isolated t))
         (kernel (make-kernel :context context
                              :event-contract-registry registry)))
    (unwind-protect
         (progn
           (ailh-event-catalog:register-event-type
            registry
            :type :m31/kernel-inherited
            :version 1
            :dispatch-mode :emit
            :metadata '(:category :kernel-event :owner :tests))
           (let* ((root (kernel-root-scope kernel))
                (child (scope-child root :name :m31-catalog-child))
                (sibling (scope-child root :name :m31-catalog-sibling))
                (isolated (scope-child root :name :m31-catalog-isolated
                                       :isolated t))
                (child-registry (scope-event-contract-registry child))
                (sibling-registry (scope-event-contract-registry sibling))
                (isolated-registry (scope-event-contract-registry isolated))
                (bus (kernel-event-bus kernel)))
           (is (eq registry (context-event-contract-registry context)))
           (is (eq registry (kernel-event-contract-registry kernel)))
           (is (typep child-registry 'event-contract-registry))
           (is (not (eq child-registry registry)))
           (is (not (eq child-registry sibling-registry)))
           (is (not (null (ailh-event-catalog:find-event-descriptor
                           child-registry :m31/kernel-inherited))))
           (is (null (ailh-event-catalog:find-event-descriptor
                      isolated-registry :m31/kernel-inherited)))
           (ailh-event-catalog:register-event-type
            (ailh-event-catalog:current-event-catalog)
            :type :m31/scope-local
            :version 1
            :dispatch-mode :cascade
            :payload-schema '(:plist :allow-unknown-p t
                              :fields ((:id :keyword :required-p t)))
            :scope child)
           (is (not (null (ailh-kernel:find-event-contract
                           child-registry :m31/scope-local))))
           (is (null (ailh-kernel:find-event-contract
                      registry :m31/scope-local)))
           (is (null (ailh-kernel:find-event-contract
                      sibling-registry :m31/scope-local)))
           (is (null (ailh-event-catalog:find-event-descriptor
                      isolated-registry :approval)))
           (let ((calls 0)
                 (event (make-runtime-event :m31/scope-local
                                            :data '(:id :demo))))
             (event-bus-register
              bus :m31/scope-local
              (lambda (dispatch-context &optional next)
                (declare (ignore dispatch-context))
                (incf calls)
                (when next (funcall next))))
             (signals event-contract-violation
               (dispatch-event bus event :mode :emit :scope child))
             (dispatch-event bus event :mode :cascade :scope child)
             (is (= 1 calls))
             (dispatch-event bus event :mode :emit)
             (is (= 2 calls)))
           (scope-dispose child :signal-errors nil)
           (is (null (ailh-kernel:find-event-contract
                      child-registry :m31/scope-local)))))
      (ignore-errors (kernel-stop kernel)))))

(test event-catalog-naming-concepts-are-separated
  (let ((kernel-package (find-package :ailh-kernel))
        (catalog-package (find-package :ailh-event-catalog)))
    (is (not (eq :external
                 (nth-value 1 (find-symbol "EVENT-REGISTRY" kernel-package)))))
    (is (not (eq :external
                 (nth-value 1 (find-symbol "EVENT-REGISTRY" catalog-package)))))
    (is (not (eq :external
                 (nth-value 1 (find-symbol "MAKE-EVENT-REGISTRY" kernel-package)))))
    (is (not (eq :external
                 (nth-value 1 (find-symbol "MAKE-EVENT-REGISTRY" catalog-package)))))
    (is (eq :external
            (nth-value 1 (find-symbol "EVENT-BUS" kernel-package))))
    (is (eq :external
            (nth-value 1 (find-symbol "EVENT-CONTRACT-REGISTRY" kernel-package))))
    (is (eq :external
            (nth-value 1 (find-symbol "EVENT-CATALOG" catalog-package))))))

(defclass event-contract-owner-test-plugin (plugin)
  ((registry :initarg :registry
             :reader event-contract-owner-test-plugin-registry)))

(defmethod plugin-activate ((plugin event-contract-owner-test-plugin) context)
  (declare (ignore context))
  (ailh-event-catalog:register-event-type
   (event-contract-owner-test-plugin-registry plugin)
   :type :m31/plugin-owned
   :version 1
   :dispatch-mode :emit
   :payload-schema '(:plist :allow-unknown-p nil
                     :fields ((:id :keyword :required-p t)))
   :metadata '(:category :kernel-event :owner :tests :key-event-p t))
  plugin)

(test event-contract-registration-is-owned-by-plugin-lifecycle
  (let* ((registry (make-event-contract-registry
                    :inherit-default-contracts nil :isolated t))
         (kernel (make-kernel :event-contract-registry registry))
         (plugin (make-instance 'event-contract-owner-test-plugin
                                :id :test/event-contract-owner
                                :version "0.2.0"
                                :registry registry))
         (bus (kernel-event-bus kernel)))
    (unwind-protect
         (progn
           (kernel-register-plugin kernel plugin)
           (kernel-start kernel)
           (is (eq :activated (plugin-state plugin)))
           (is (typep (find-event-contract registry :m31/plugin-owned)
                      'ailh-event-catalog:event-descriptor))
           (signals invalid-event-payload
             (dispatch-event bus
                             (make-runtime-event :m31/plugin-owned
                                                 :data '(:id "bad"))
                             :mode :emit))
           (kernel-stop-plugin kernel :test/event-contract-owner)
           (is (eq :stopped (plugin-state plugin)))
           (is (null (find-event-contract registry :m31/plugin-owned)))
           (dispatch-event bus
                           (make-runtime-event :m31/plugin-owned
                                               :data '(:id "bad"))
                           :mode :emit))
      (ignore-errors (kernel-stop kernel)))))
