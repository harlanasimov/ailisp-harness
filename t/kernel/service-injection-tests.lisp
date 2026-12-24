(in-package #:ailh-tests)

(in-suite :ailh-kernel)

(defun %service-injection-write-manifest (content)
  (let ((path (merge-pathnames
               (format nil "ailisp-harness-service-injection-~A.sexp" (gensym))
               (uiop:temporary-directory))))
    (with-open-file (stream path
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (write-string content stream))
    path))

(defun %service-injection-load-manifest (content)
  (let ((path (%service-injection-write-manifest content)))
    (unwind-protect
         (load-plugin-descriptor path)
      (when (probe-file path)
        (delete-file path)))))

(defun %service-injection-signals-manifest (content reason-fragment)
  (handler-case
      (progn
        (%service-injection-load-manifest content)
        (fail "Expected INVALID-PLUGIN-DESCRIPTOR for ~S." content))
    (invalid-plugin-descriptor (condition)
      (is (search reason-fragment
                  (invalid-plugin-descriptor-reason condition))))))

(test plugin-service-injections-normalize-and-preserve-depends-on
  (let* ((plugin (make-recording-plugin
                  :injector
                  :depends-on '(:provider)
                  :required-service-injections
                  '(:prompt-registry
                    (:id :security-manager :contract-version "1.2"))
                  :optional-service-injections
                  '((:id :diagnostics)))))
    (is (equal '((:id :prompt-registry :contract-version "1.0")
                 (:id :security-manager :contract-version "1.2"))
               (plugin-required-service-injections plugin)))
    (is (equal '((:id :diagnostics :contract-version "1.0"))
               (plugin-optional-service-injections plugin)))
    (is (equal '(:provider) (plugin-depends-on plugin)))
    (let ((plain (make-recording-plugin :plain)))
      (is (null (plugin-required-service-injections plain)))
      (is (null (plugin-optional-service-injections plain))))))

(test plugin-service-injections-reject-duplicates-and-conflicts
  (flet ((bad-required (value reason)
           (handler-case
               (progn
                 (make-recording-plugin
                  :invalid :required-service-injections value)
                 (fail "Expected INVALID-PLUGIN-CONFIGURATION for ~S." value))
             (invalid-plugin-configuration (condition)
               (is (search reason
                           (invalid-plugin-configuration-reason condition)))))))
    (bad-required '(:prompt-registry :prompt-registry)
                  "Duplicate service injection")
    (bad-required '((:id :prompt-registry :contract-version "1.0")
                    (:id :prompt-registry :contract-version "2.0"))
                  "Duplicate service injection")
    (bad-required '((:id :prompt-registry :id :other))
                  "Duplicate key")
    (bad-required '((:id :prompt-registry :bogus t))
                  "Unknown key")
    (bad-required '((:id "not-a-symbol"))
                  ":ID must be a non-nil symbol")
    (bad-required '((:id :prompt-registry :contract-version "1.x"))
                  "dotted numeric string")
    (bad-required 42
                  "must be a list"))
  (handler-case
      (progn
        (make-recording-plugin
         :conflict
         :required-service-injections '(:prompt-registry)
         :optional-service-injections '(:prompt-registry))
        (fail "Expected required/optional conflict."))
    (invalid-plugin-configuration (condition)
      (is (search "both required and optional"
                  (invalid-plugin-configuration-reason condition)))))
  (handler-case
      (progn
        (make-instance 'recording-plugin
                       :id :self-provider
                       :service-contracts '((:id :self/service :version "1.0"))
                       :required-service-injections '(:self/service))
        (fail "Expected self-provided service injection conflict."))
    (invalid-plugin-configuration (condition)
      (is (search "cannot also be injected"
                  (invalid-plugin-configuration-reason condition))))))

(test plugin-service-injections-introspection-and-resolution
  (let* ((plugin (make-recording-plugin
                  :injector
                  :required-service-injections
                  '((:id :security-manager :contract-version "1.0"))
                  :optional-service-injections '(:diagnostics)))
         (info (make-plugin-info plugin))
         (kernel (make-kernel))
         (plan (kernel-resolve-plugin kernel plugin)))
    (is (equal (plugin-required-service-injections plugin)
               (plugin-info-required-service-injections info)))
    (is (equal (plugin-optional-service-injections plugin)
               (plugin-info-optional-service-injections info)))
    (is (equal (plugin-required-service-injections plugin)
               (getf plan :required-service-injections)))
    (is (equal (plugin-optional-service-injections plugin)
               (getf plan :optional-service-injections)))
    (let ((text (with-output-to-string (stream)
                  (describe-plugin plugin stream))))
      (is (search "SECURITY-MANAGER" (string-upcase text)))
      (is (search "DIAGNOSTICS" (string-upcase text))))))

(test plugin-descriptor-manifest-service-injections-and-backward-compatibility
  (let ((descriptor
          (%service-injection-load-manifest
           "(:id :injector :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :version \"1.0.0\" :manifest-version 1 :depends-on (:core) :required-service-injections (:prompt-registry (:id :security-manager :contract-version \"1.5\")) :optional-service-injections ((:id :diagnostics)) :service-contracts ((:id :demo/service :version \"1.0\")))")))
    (is (equal '((:id :prompt-registry :contract-version "1.0")
                 (:id :security-manager :contract-version "1.5"))
               (plugin-descriptor-required-service-injections descriptor)))
    (is (equal '((:id :diagnostics :contract-version "1.0"))
               (plugin-descriptor-optional-service-injections descriptor)))
    (is (equal '(:core) (plugin-descriptor-depends-on descriptor)))
    (let ((compatibility (plugin-descriptor-compatibility-report descriptor)))
      (is (getf compatibility :ok))
      (is (equal (plugin-descriptor-required-service-injections descriptor)
                 (getf compatibility :required-service-injections)))
      (is (equal (plugin-descriptor-optional-service-injections descriptor)
                 (getf compatibility :optional-service-injections)))))
  ;; Existing manifests without service injections remain loadable and keep
  ;; depends-on behavior unchanged.
  (let ((legacy
          (%service-injection-load-manifest
           "(:id :legacy :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :manifest-version 1 :depends-on (:core))")))
    (is (null (plugin-descriptor-required-service-injections legacy)))
    (is (null (plugin-descriptor-optional-service-injections legacy)))
    (is (equal '(:core) (plugin-descriptor-depends-on legacy)))))

(test plugin-descriptor-service-injections-validation
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :required-service-injections (:a :a))"
   "Duplicate service injection")
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :required-service-injections (:a) :optional-service-injections (:a))"
   "both required and optional")
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :service-contracts ((:id :own :version \"1.0\")) :required-service-injections (:own))"
   "cannot also be injected")
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :required-service-injections ((:id :a :contract-version \"bad\")))"
   "dotted numeric string")
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :required-service-injections ((:id :a :unknown t)))"
   "Unknown key")
  (signals invalid-plugin-descriptor
    (make-plugin-descriptor
     :id :x :system "s" :factory "f"
     :required-service-injections '(:svc)
     :optional-service-injections '(:svc))))

(test management-plugin-install-system-preserves-service-injections
  (m24-with-temp-dir (directory)
    (let* ((store (make-plugin-store :directory directory))
           (descriptor
             (plugin-install-system
              store
              :id :svc-plugin
              :system "ailh-plugin-hello"
              :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
              :description "Service injection test"
              :required-service-injections
              '((:id :prompt-registry :contract-version "1.0"))
              :optional-service-injections '(:diagnostics))))
      (is (eq :svc-plugin (plugin-descriptor-id descriptor)))
      (is (equal '((:id :prompt-registry :contract-version "1.0"))
                 (plugin-descriptor-required-service-injections descriptor)))
      (is (equal '((:id :diagnostics :contract-version "1.0"))
                 (plugin-descriptor-optional-service-injections descriptor))))))

;;; AP1-02: service-driven activation

(defclass service-activation-test-plugin (plugin)
  ((events :initarg :events :initform nil :reader service-activation-plugin-events)
   (provided-services :initarg :provided-services :initform nil
                      :reader service-activation-plugin-provided-services)
   (fail-on :initarg :fail-on :initform nil :reader service-activation-plugin-fail-on)
   (published-key :initarg :published-key :initform nil
                  :reader service-activation-plugin-published-key)
   (start-attempts :initform 0 :accessor service-activation-plugin-start-attempts)
   (stop-attempts :initform 0 :accessor service-activation-plugin-stop-attempts)
   (effect-disposed-p :initform nil
                      :accessor service-activation-plugin-effect-disposed-p)))

(defun make-service-activation-plugin
    (id &key depends-on required-service-injections optional-service-injections
                provided-services service-contracts events fail-on published-key)
  (make-instance 'service-activation-test-plugin
                 :id id
                 :version "0.2.0"
                 :depends-on depends-on
                 :required-service-injections required-service-injections
                 :optional-service-injections optional-service-injections
                 :service-contracts
                 (or service-contracts
                     (loop for service in provided-services
                           collect (list :id (getf service :id)
                                         :version (getf service :contract-version
                                                        "1.0"))))
                 :provided-services provided-services
                 :events events
                 :fail-on fail-on
                 :published-key published-key))

(defun %service-activation-record (plugin event)
  (let ((events (service-activation-plugin-events plugin)))
    (when events
      (vector-push-extend (cons (plugin-id plugin) event) events))))

(defmethod plugin-initialize ((plugin service-activation-test-plugin) context)
  (declare (ignore context))
  (%service-activation-record plugin :initialize)
  (when (eq (service-activation-plugin-fail-on plugin) :initialize)
    (error "Synthetic initialize failure for ~S." (plugin-id plugin)))
  plugin)

(defmethod plugin-start ((plugin service-activation-test-plugin) context)
  (incf (service-activation-plugin-start-attempts plugin))
  (setf (service-activation-plugin-effect-disposed-p plugin) nil)
  (plugin-register-effect
   (lambda ()
     (setf (service-activation-plugin-effect-disposed-p plugin) t))
   :description "service activation test effect")
  (let ((published-key (service-activation-plugin-published-key plugin)))
    (when published-key
      (context-set context published-key :started)
      (plugin-register-effect
       (lambda () (context-remove context published-key))
       :description "remove service activation test context key")))
  (dolist (service (service-activation-plugin-provided-services plugin))
    (plugin-provide-service (getf service :id)
                            :value (getf service :value)
                            :contract-version (getf service :contract-version "1.0")))
  (%service-activation-record plugin :start)
  (when (eq (service-activation-plugin-fail-on plugin) :start)
    (error "Synthetic start failure for ~S." (plugin-id plugin)))
  plugin)

(defmethod plugin-stop ((plugin service-activation-test-plugin) context)
  (incf (service-activation-plugin-stop-attempts plugin))
  (%service-activation-record plugin :stop)
  (when (service-activation-plugin-published-key plugin)
    (context-remove context (service-activation-plugin-published-key plugin)))
  (when (eq (service-activation-plugin-fail-on plugin) :stop)
    (error "Synthetic stop failure for ~S." (plugin-id plugin)))
  plugin)

(test service-driven-activation-orders-provider-before-consumer
  (let* ((events (make-event-log))
         (available-events '())
         (unavailable-events '())
         (kernel (make-kernel))
         (provider (make-service-activation-plugin
                    :provider
                    :events events
                    :provided-services '((:id :demo/service :value :demo))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :events events
                    :required-service-injections '(:demo/service))))
    (event-registry-register
     (kernel-event-registry kernel) :kernel/service-available
     (lambda (event-context)
       (push (runtime-event-data (event-context-event event-context))
             available-events)))
    (event-registry-register
     (kernel-event-registry kernel) :kernel/service-unavailable
     (lambda (event-context)
       (push (runtime-event-data (event-context-event event-context))
             unavailable-events)))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (is (eq kernel (kernel-start kernel)))
    (is (eq :started (plugin-status provider)))
    (is (eq :started (plugin-status consumer)))
    (is (eq :demo (service-registry-resolve
                   (kernel-service-registry kernel) :demo/service)))
    (is (equal '(:provider :consumer)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (is (equal '((:provider . :initialize)
                 (:provider . :start)
                 (:consumer . :initialize)
                 (:consumer . :start))
               (coerce events 'list)))
    (is (some (lambda (data)
                (and (eq :demo/service (getf data :service-id))
                     (string= "1.0" (getf data :contract-version))
                     (eq :provider (getf data :owner))))
              available-events))
    (kernel-stop kernel)
    (is (eq :stopped (plugin-status provider)))
    (is (eq :stopped (plugin-status consumer)))
    (is (some (lambda (data)
                (and (eq :demo/service (getf data :service-id))
                     (string= "1.0" (getf data :contract-version))))
              unavailable-events))
    (is (null (service-registry-find
               (kernel-service-registry kernel) :demo/service)))))

(test service-waiting-and-degraded-states-recover-on-availability
  (let* ((events (make-event-log))
         (observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (required (make-service-activation-plugin
                    :required
                    :events events
                    :required-service-injections '(:late/service)))
         (optional (make-service-activation-plugin
                    :optional
                    :events events
                    :optional-service-injections '(:optional/service))))
    (kernel-register-plugin kernel required)
    (kernel-register-plugin kernel optional)
    (kernel-start kernel)
    (is (kernel-running-p kernel))
    (is (eq :waiting (plugin-status required)))
    (is (eq :degraded (plugin-status optional)))
    (is (zerop (service-activation-plugin-start-attempts required)))
    (is (= 1 (service-activation-plugin-start-attempts optional)))
    (is (equal '(:optional)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (is (equal '((:optional . :initialize) (:optional . :start))
               (coerce events 'list)))
    (let* ((waiting-event
             (find :waiting (recording-observer-events observer)
                   :key #'lifecycle-event-type))
           (degraded-event
             (find :degraded (recording-observer-events observer)
                   :key #'lifecycle-event-type)))
      (is (not (null waiting-event)))
      (is (equal '(:required) (list (lifecycle-event-plugin-id waiting-event))))
      (is (member :late/service
                  (mapcar (lambda (entry) (getf entry :id))
                          (getf (lifecycle-event-data waiting-event)
                                :missing-required-services))))
      (is (not (null degraded-event)))
      (is (eq :optional (lifecycle-event-plugin-id degraded-event)))
      (is (member :optional/service
                  (mapcar (lambda (entry) (getf entry :id))
                          (getf (lifecycle-event-data degraded-event)
                                :missing-optional-services)))))
    (let ((late-provider
            (make-service-activation-plugin
             :late-provider
             :provided-services '((:id :late/service :value :late))))
          (optional-provider
            (make-service-activation-plugin
             :optional-provider
             :provided-services '((:id :optional/service :value :optional)))))
      (kernel-register-plugin kernel late-provider)
      (kernel-register-plugin kernel optional-provider)
      (is (eq late-provider (kernel-start-plugin kernel :late-provider)))
      (is (eq :started (plugin-status late-provider)))
      (is (eq :started (plugin-status required)))
      (is (equal '(:optional :late-provider :required)
                 (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
      (is (equal '((:required . :initialize) (:required . :start))
                 (coerce (subseq events 2) 'list)))
      (kernel-start-plugin kernel :optional-provider)
      (is (eq :started (plugin-status optional)))
      (is (not (null (find :recovered (recording-observer-events observer)
                           :key #'lifecycle-event-type)))))))

(test service-removal-stops-required-consumers-and-restarts-them
  (let* ((kernel (make-kernel))
         (provider (make-service-activation-plugin
                    :provider
                    :provided-services '((:id :removable/service :value :value))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:removable/service)
                    :published-key :consumer/published)))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (kernel-start kernel)
    (is (eq :started (plugin-status consumer)))
    (is (not (service-activation-plugin-effect-disposed-p consumer)))
    (is (eq :started (context-get (kernel-context kernel) :consumer/published)))
    (is (eq provider (kernel-stop-plugin kernel :provider)))
    (is (eq :stopped (plugin-status provider)))
    (is (eq :waiting (plugin-status consumer)))
    (is (service-activation-plugin-effect-disposed-p consumer))
    (is (not (context-has-p (kernel-context kernel) :consumer/published)))
    (is (null (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (is (eq provider (kernel-start-plugin kernel :provider)))
    (is (eq :started (plugin-status provider)))
    (is (eq :started (plugin-status consumer)))
    (is (not (service-activation-plugin-effect-disposed-p consumer)))
    (is (eq :started (context-get (kernel-context kernel) :consumer/published)))
    (is (not (null (service-registry-unregister
                    (kernel-service-registry kernel) :removable/service))))
    (is (eq :waiting (plugin-status consumer)))
    (is (eq :started (plugin-status provider)))
    (is (service-activation-plugin-effect-disposed-p consumer))
    (is (not (context-has-p (kernel-context kernel) :consumer/published)))))

(test optional-service-removal-degrades-without-stopping
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (provider (make-service-activation-plugin
                    :optional-provider
                    :provided-services '((:id :optional/service :value :optional))))
         (consumer (make-service-activation-plugin
                    :optional-consumer
                    :optional-service-injections '(:optional/service))))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (is (eq :started (plugin-status consumer)))
    (kernel-stop-plugin kernel :optional-provider)
    (is (eq :stopped (plugin-status provider)))
    (is (eq :degraded (plugin-status consumer)))
    (is (= 0 (service-activation-plugin-stop-attempts consumer)))
    (is (not (null (kernel-find-plugin kernel :optional-consumer))))
    (is (equal '(:optional-consumer)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (kernel-start-plugin kernel :optional-provider)
    (is (eq :started (plugin-status consumer)))
    (is (not (null (find :recovered (recording-observer-events observer)
                         :key #'lifecycle-event-type))))))

(test service-conflict-and-cycle-detection-fails-closed
  (let* ((events (make-event-log))
         (kernel (make-kernel))
         (first (make-service-activation-plugin
                 :first
                 :events events
                 :provided-services '((:id :dup/service :value :first))))
         (second (make-service-activation-plugin
                  :second
                  :events events
                  :provided-services '((:id :dup/service :value :second)))))
    (kernel-register-plugin kernel first)
    (kernel-register-plugin kernel second)
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected PLUGIN-SERVICE-CONFLICT."))
      (plugin-service-conflict (condition)
        (is (eq :dup/service (plugin-service-conflict-service-id condition)))
        (is (equal '(:first :second)
                   (plugin-service-conflict-provider-ids condition)))
        (is (stringp (plugin-service-conflict-reason condition)))))
    (is (eq :created (kernel-state kernel)))
    (is (eq :registered (plugin-status first)))
    (is (eq :registered (plugin-status second)))
    (is (null (coerce events 'list))))

  (let* ((events (make-event-log))
         (kernel (make-kernel))
         (alpha (make-service-activation-plugin
                 :alpha
                 :events events
                 :required-service-injections '(:svc/beta)
                 :provided-services '((:id :svc/alpha :value :alpha))))
         (beta (make-service-activation-plugin
                :beta
                :events events
                :required-service-injections '(:svc/alpha)
                :provided-services '((:id :svc/beta :value :beta)))))
    (kernel-register-plugin kernel alpha)
    (kernel-register-plugin kernel beta)
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected PLUGIN-SERVICE-CYCLE."))
      (plugin-service-cycle (condition)
        (let ((plugin-ids (plugin-service-cycle-plugin-ids condition))
              (service-ids (plugin-service-cycle-service-ids condition)))
          (is (member :alpha plugin-ids))
          (is (member :beta plugin-ids))
          (is (member :svc/alpha service-ids))
          (is (member :svc/beta service-ids)))))
    (is (eq :created (kernel-state kernel)))
    (is (eq :registered (plugin-status alpha)))
    (is (eq :registered (plugin-status beta)))
    (is (null (coerce events 'list))))

  (let* ((kernel (make-kernel))
         (seed (make-service-activation-plugin :seed)))
    (kernel-register-plugin kernel seed)
    (kernel-start kernel)
    (let ((alpha (make-service-activation-plugin
                  :alpha
                  :required-service-injections '(:svc/beta)
                  :provided-services '((:id :svc/alpha :value :alpha))))
          (beta (make-service-activation-plugin
                 :beta
                 :required-service-injections '(:svc/alpha)
                 :provided-services '((:id :svc/beta :value :beta)))))
      (kernel-register-plugin kernel alpha)
      (kernel-register-plugin kernel beta)
      (signals plugin-service-cycle
        (kernel-start-plugin kernel :alpha))
      (is (eq :registered (plugin-status alpha)))
      (is (eq :registered (plugin-status beta))))))

(test service-contract-version-compatibility-controls-activation
  (let* ((kernel (make-kernel))
         (provider (make-service-activation-plugin
                    :versioned-provider
                    :provided-services
                    '((:id :versioned/service :contract-version "1.2"
                       :value :versioned))))
         (compatible (make-service-activation-plugin
                      :compatible
                      :required-service-injections
                      '((:id :versioned/service :contract-version "1.0"))))
         (too-new (make-service-activation-plugin
                   :too-new
                   :required-service-injections
                   '((:id :versioned/service :contract-version "1.3"))))
         (wrong-major (make-service-activation-plugin
                       :wrong-major
                       :required-service-injections
                       '((:id :versioned/service :contract-version "2.0")))))
    (kernel-register-plugin kernel compatible)
    (kernel-register-plugin kernel too-new)
    (kernel-register-plugin kernel wrong-major)
    (kernel-register-plugin kernel provider)
    (kernel-start kernel)
    (is (eq :started (plugin-status compatible)))
    (is (eq :waiting (plugin-status too-new)))
    (is (eq :waiting (plugin-status wrong-major)))
    (is (eq :started (plugin-status provider)))))

(test service-start-failure-rolls-back-and-does-not-leak-effects
  (let* ((kernel (make-kernel))
         (provider (make-service-activation-plugin
                    :provider
                    :provided-services '((:id :provider/service :value :provider))
                    :published-key :provider/published))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:provider/service)
                    :provided-services '((:id :consumer/service :value :consumer))
                    :published-key :consumer/published
                    :fail-on :start)))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (signals error (kernel-start kernel))
    (is (eq :stopped (kernel-state kernel)))
    (is (eq :stopped (plugin-status provider)))
    (is (eq :failed (plugin-status consumer)))
    (is (service-activation-plugin-effect-disposed-p provider))
    (is (service-activation-plugin-effect-disposed-p consumer))
    (is (not (context-has-p (kernel-context kernel) :provider/published)))
    (is (not (context-has-p (kernel-context kernel) :consumer/published)))
    (is (null (service-registry-find
               (kernel-service-registry kernel) :provider/service)))
    (is (null (service-registry-find
               (kernel-service-registry kernel) :consumer/service)))
    (is (null (kernel-snapshot-start-order (make-kernel-snapshot kernel))))))

(test provider-stop-failure-restores-service-consumers
  (let* ((kernel (make-kernel))
         (provider (make-service-activation-plugin
                    :provider
                    :provided-services '((:id :restore/service :value :restore))
                    :published-key :provider/published
                    :fail-on :stop))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:restore/service)
                    :published-key :consumer/published)))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (signals error (kernel-stop-plugin kernel :provider))
    (is (kernel-running-p kernel))
    (is (eq :started (plugin-status provider)))
    (is (eq :started (plugin-status consumer)))
    (is (not (service-activation-plugin-effect-disposed-p consumer)))
    (is (eq :started (context-get (kernel-context kernel) :provider/published)))
    (is (eq :started (context-get (kernel-context kernel) :consumer/published)))
    (is (eq :restore (service-registry-resolve
                      (kernel-service-registry kernel) :restore/service)))
    (is (equal '(:provider :consumer)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))))

(test unloading-service-provider-moves-consumer-to-waiting
  (let* ((kernel (make-kernel))
         (provider (make-service-activation-plugin
                    :provider
                    :provided-services '((:id :unload/service :value :unload))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:unload/service)
                    :published-key :consumer/published)))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (is (eq provider (kernel-unload-plugin kernel :provider)))
    (is (eq :unregistered (plugin-status provider)))
    (is (null (kernel-find-plugin kernel :provider)))
    (is (eq :waiting (plugin-status consumer)))
    (is (service-activation-plugin-effect-disposed-p consumer))
    (is (not (context-has-p (kernel-context kernel) :consumer/published)))
    (is (null (service-registry-find
               (kernel-service-registry kernel) :unload/service)))
    (is (null (kernel-snapshot-start-order (make-kernel-snapshot kernel))))))
