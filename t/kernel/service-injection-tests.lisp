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

;;; service-driven activation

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
                provided-services service-contracts events fail-on published-key
                (version "0.2.0"))
  (make-instance 'service-activation-test-plugin
                 :id id
                 :version version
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

;;; dynamic service replacement/upgrade and diagnostics

(test dynamic-replace-rebinds-service-consumers-and-notifies
  (let* ((kernel (make-kernel))
         (rebound-events '())
         (old-provider (make-service-activation-plugin
                        :provider
                        :provided-services
                        '((:id :replace/service :value :old))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:replace/service)))
         (new-provider (make-service-activation-plugin
                        :provider
                        :provided-services
                        '((:id :replace/service :value :new)))))
    (event-registry-register
     (kernel-event-registry kernel) :kernel/service-rebound
     (lambda (event-context)
       (push (runtime-event-data (event-context-event event-context))
             rebound-events)))
    (kernel-register-plugin kernel old-provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (is (eq :old (service-registry-resolve
                  (kernel-service-registry kernel) :replace/service)))
    (is (eq new-provider (kernel-replace-plugin kernel :provider new-provider)))
    (is (eq :started (plugin-status new-provider)))
    (is (eq :started (plugin-status consumer)))
    (is (= 1 (service-activation-plugin-stop-attempts consumer)))
    (is (= 2 (service-activation-plugin-start-attempts consumer)))
    (is (eq :new (service-registry-resolve
                  (kernel-service-registry kernel) :replace/service)))
    (is (equal '(:provider :consumer)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (let ((data (first rebound-events)))
      (is (eq :replace/service (getf data :service-id)))
      (is (string= "1.0" (getf data :contract-version)))
      (is (eq :provider (getf data :previous-provider)))
      (is (eq :provider (getf data :provider)))
      (is (equal '(:consumer) (getf data :consumer-ids))))
    (let* ((snapshot (make-kernel-snapshot kernel))
           (info (find :consumer (kernel-snapshot-plugins snapshot)
                       :key #'plugin-info-id))
           (provider-info
             (find :replace/service (plugin-info-service-providers info)
                   :key (lambda (entry) (getf entry :service-id)))))
      (is (getf provider-info :available-p))
      (is (eq :provider (getf provider-info :provider-id)))
      (is (null (plugin-info-waiting-reasons info))))
    (let ((transaction (car (last (kernel-transactions kernel)))))
      (is (eq :replace (plugin-transaction-operation transaction)))
      (is (eq :committed (plugin-transaction-status transaction))))))

(test dynamic-replace-fails-explicitly-when-service-not-rebound
  (let* ((kernel (make-kernel))
         (old-provider (make-service-activation-plugin
                        :provider
                        :provided-services
                        '((:id :rebind/service :value :old))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:rebind/service)))
         (broken (make-service-activation-plugin :provider)))
    (kernel-register-plugin kernel old-provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (handler-case
        (progn
          (kernel-replace-plugin kernel :provider broken)
          (fail "Expected PLUGIN-REPLACE-ERROR."))
      (plugin-replace-error (condition)
        (is (eq :replace (plugin-transaction-error-operation condition)))
        (is (eq :provider (plugin-transaction-error-plugin-id condition)))
        (is (null (plugin-transaction-error-rollback-errors condition)))
        (let ((cause (plugin-transaction-error-cause condition)))
          (is (typep cause 'plugin-service-rebind-error))
          (is (equal '(:rebind/service)
                     (plugin-service-rebind-error-service-ids cause)))
          (is (equal '(:consumer)
                     (plugin-service-rebind-error-consumer-ids cause)))
          (is (stringp (plugin-service-rebind-error-reason cause))))))
    (is (eq :failed (plugin-status broken)))
    (is (eq old-provider (kernel-find-plugin kernel :provider)))
    (is (eq :started (plugin-status old-provider)))
    (is (eq :started (plugin-status consumer)))
    (is (= 1 (service-activation-plugin-stop-attempts consumer)))
    (is (= 2 (service-activation-plugin-start-attempts consumer)))
    (is (eq :old (service-registry-resolve
                  (kernel-service-registry kernel) :rebind/service)))
    (is (equal '(:provider :consumer)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (let ((transaction (car (last (kernel-transactions kernel)))))
      (is (eq :rolled-back (plugin-transaction-status transaction)))
      (is (typep (plugin-transaction-condition transaction)
                 'plugin-service-rebind-error)))))

(test dynamic-upgrade-rebinds-or-fails-service-consumers
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (rebound-events '())
         (old-provider (make-service-activation-plugin
                        :provider
                        :version "0.2.0"
                        :provided-services
                        '((:id :upgrade/service :value :old))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:upgrade/service)))
         (new-provider (make-service-activation-plugin
                        :provider
                        :version "0.3.0"
                        :provided-services
                        '((:id :upgrade/service :value :new)))))
    (event-registry-register
     (kernel-event-registry kernel) :kernel/service-rebound
     (lambda (event-context)
       (push (runtime-event-data (event-context-event event-context))
             rebound-events)))
    (kernel-register-plugin kernel old-provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (is (eq new-provider
            (kernel-upgrade-plugin kernel :provider new-provider)))
    (is (eq :started (plugin-status new-provider)))
    (is (eq :started (plugin-status consumer)))
    (is (= 1 (service-activation-plugin-stop-attempts consumer)))
    (is (= 2 (service-activation-plugin-start-attempts consumer)))
    (is (eq :new (service-registry-resolve
                  (kernel-service-registry kernel) :upgrade/service)))
    (is (eq :upgrade/service (getf (first rebound-events) :service-id)))
    (is (not (null (find :upgraded (recording-observer-events observer)
                         :key #'lifecycle-event-type)))))
  (let* ((kernel (make-kernel))
         (old-provider (make-service-activation-plugin
                        :provider
                        :version "0.2.0"
                        :provided-services
                        '((:id :upgrade/service :value :old))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:upgrade/service)))
         (broken (make-service-activation-plugin
                  :provider
                  :version "0.3.0")))
    (kernel-register-plugin kernel old-provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (handler-case
        (progn
          (kernel-upgrade-plugin kernel :provider broken)
          (fail "Expected PLUGIN-REPLACE-ERROR."))
      (plugin-replace-error (condition)
        (is (typep (plugin-transaction-error-cause condition)
                   'plugin-service-rebind-error))))
    (is (eq old-provider (kernel-find-plugin kernel :provider)))
    (is (eq :started (plugin-status old-provider)))
    (is (eq :started (plugin-status consumer)))
    (is (eq :old (service-registry-resolve
                  (kernel-service-registry kernel) :upgrade/service)))))

(test snapshot-and-health-expose-waiting-and-provider-reasons
  (let* ((kernel (make-kernel))
         (required (make-service-activation-plugin
                    :required
                    :required-service-injections
                    '((:id :late/service :contract-version "1.0"))))
         (optional (make-service-activation-plugin
                    :optional
                    :optional-service-injections '(:optional/service)))
         (incompatible-consumer (make-service-activation-plugin
                                 :incompatible-consumer
                                 :required-service-injections
                                 '((:id :incompatible/service
                    :contract-version "1.0"))))
         (incompatible-provider (make-service-activation-plugin
                                 :incompatible-provider
                                 :provided-services
                                 '((:id :incompatible/service
                    :contract-version "2.0"
                    :value :v)))))
    (kernel-register-plugin kernel required)
    (kernel-register-plugin kernel optional)
    (kernel-register-plugin kernel incompatible-consumer)
    (kernel-register-plugin kernel incompatible-provider)
    (kernel-start kernel)
    (is (eq :waiting (plugin-status required)))
    (is (eq :degraded (plugin-status optional)))
    (is (eq :waiting (plugin-status incompatible-consumer)))
    (let* ((snapshot (make-kernel-snapshot kernel))
           (required-info (find :required (kernel-snapshot-plugins snapshot)
                                :key #'plugin-info-id))
           (optional-info (find :optional (kernel-snapshot-plugins snapshot)
                                :key #'plugin-info-id))
           (incompatible-info
             (find :incompatible-consumer (kernel-snapshot-plugins snapshot)
                   :key #'plugin-info-id))
           (missing (first (plugin-info-waiting-reasons required-info)))
           (degraded (first (plugin-info-degraded-reasons optional-info)))
           (incompatible (first (plugin-info-waiting-reasons incompatible-info)))
           (provider-entry
             (find :incompatible/service
                   (plugin-info-service-providers incompatible-info)
                   :key (lambda (entry) (getf entry :service-id)))))
      (is (eq :missing-required-service (getf missing :kind)))
      (is (eq :late/service (getf missing :service-id)))
      (is (eq :provider-missing (getf missing :reason)))
      (is (not (getf missing :available-p)))
      (is (eq :missing-optional-service (getf degraded :kind)))
      (is (eq :optional/service (getf degraded :service-id)))
      (is (eq :provider-missing (getf degraded :reason)))
      (is (eq :missing-required-service (getf incompatible :kind)))
      (is (eq :contract-version-incompatible (getf incompatible :reason)))
      (is (eq :incompatible-provider (getf incompatible :provider-id)))
      (is (string= "2.0" (getf incompatible :contract-version)))
      (is (string= "1.0" (getf incompatible :required-contract-version)))
      (is (getf provider-entry :required-p))
      (is (eq :contract-version-incompatible (getf provider-entry :reason))))
    (let* ((health (kernel-health-check kernel))
           (required-entry
             (find :required (getf health :plugins)
                   :key (lambda (entry) (getf entry :id))))
           (optional-entry
             (find :optional (getf health :plugins)
                   :key (lambda (entry) (getf entry :id))))
           (issues (getf health :issues))
           (required-issue
             (find-if (lambda (issue)
                        (and (eq :required (getf issue :plugin-id))
                             (eq :waiting-for-services (getf issue :issue))))
                      issues))
           (optional-issue
             (find-if (lambda (issue)
                        (and (eq :optional (getf issue :plugin-id))
                             (eq :degraded-services (getf issue :issue))))
                      issues)))
      (is (not (getf health :ok)))
      (is (not (null required-issue)))
      (is (not (null (getf required-issue :waiting-reasons))))
      (is (not (null (getf required-issue :service-providers))))
      (is (not (null optional-issue)))
      (is (not (null (getf optional-issue :degraded-reasons))))
      (is (member :required (getf health :waiting-plugins)))
      (is (member :incompatible-consumer (getf health :waiting-plugins)))
      (is (member :optional (getf health :degraded-plugins)))
      (is (not (member :required (getf health :degraded-plugins))))
      (is (eq :degraded (getf required-entry :health)))
      (is (eq :waiting (getf required-entry :status)))
      (is (not (null (getf required-entry :waiting-reasons))))
      (is (not (null (getf required-entry :service-providers))))
      (is (eq :degraded (getf optional-entry :health)))
      (is (not (null (getf optional-entry :degraded-reasons))))))
  ;; Provider registered but not active.
  (let* ((kernel (make-kernel))
         (provider (make-service-activation-plugin
                    :provider
                    :provided-services '((:id :pending/service :value :pending))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:pending/service))))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (let* ((info (find :consumer
                       (kernel-snapshot-plugins (make-kernel-snapshot kernel))
                       :key #'plugin-info-id))
           (reason (first (plugin-info-waiting-reasons info))))
      (is (eq :provider-not-active (getf reason :reason)))
      (is (eq :provider (getf reason :provider-id)))
      (is (eq :registered (getf reason :provider-status)))))
  ;; Active provider declared a service contract but did not register it.
  (let* ((kernel (make-kernel))
         (provider (make-service-activation-plugin
                    :provider
                    :service-contracts '((:id :ghost/service :version "1.0"))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections '(:ghost/service))))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (let* ((info (find :consumer
                       (kernel-snapshot-plugins (make-kernel-snapshot kernel))
                       :key #'plugin-info-id))
           (reason (first (plugin-info-waiting-reasons info))))
      (is (eq :service-not-registered (getf reason :reason)))
      (is (eq :provider (getf reason :provider-id)))
      (is (eq :started (getf reason :provider-status))))))

(test management-why-and-doctor-explain-waiting-plugin
  (m24-with-temp-dir (directory)
    (let* ((store (make-plugin-store :directory directory))
           (kernel (make-kernel))
           (seed (make-service-activation-plugin :seed))
           (waiting (make-service-activation-plugin
                     :waiting-plugin
                     :required-service-injections '(:missing/service))))
      (plugin-install-system store
                             :id :waiting-plugin
                             :system "ailh-plugin-hello"
                             :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
                             :description "Waiting plugin diagnostic test"
                             :required-service-injections '(:missing/service))
      (kernel-register-plugin kernel seed)
      (kernel-register-plugin kernel waiting)
      (kernel-start kernel)
      (is (eq :waiting (plugin-status waiting)))
      (let* ((why (plugin-why store :waiting-plugin :kernel kernel))
             (issue (find :waiting-for-services (getf why :issues)
                          :key (lambda (entry) (getf entry :issue)))))
        (is (eq :waiting (getf why :status)))
        (is (not (null (getf why :waiting-reasons))))
        (is (not (null (getf why :service-providers))))
        (is (not (null issue)))
        (is (search "MISSING/SERVICE"
                    (string-upcase (getf issue :message))))
        (is (not (null (getf issue :reasons)))))
      (let* ((doctor (plugin-doctor store :kernel kernel))
             (issue (find :waiting-for-services (getf doctor :issues)
                          :key (lambda (entry) (getf entry :issue)))))
        (is (not (getf doctor :ok)))
        (is (not (null issue)))))))

;;; tracked service handles and reactive provider replacement

(defclass service-caching-consumer-plugin (plugin)
  ((service-id :initarg :service-id
               :reader service-caching-consumer-service-id)
   (optional-p :initarg :optional-p
               :initform nil
               :reader service-caching-consumer-optional-p)
   (events :initarg :events
           :initform nil
           :reader service-caching-consumer-events)
   (cached-value :initform nil
                 :accessor service-caching-consumer-cached-value)
   (start-attempts :initform 0
                   :accessor service-caching-consumer-start-attempts)
   (stop-attempts :initform 0
                  :accessor service-caching-consumer-stop-attempts)))

(defun make-service-caching-consumer-plugin (id service-id &key events optional-p)
  "Create a consumer that resolves and caches SERVICE-ID during plugin-start."
  (make-instance 'service-caching-consumer-plugin
                 :id id
                 :version "0.2.0"
                 :required-service-injections
                 (unless optional-p (list service-id))
                 :optional-service-injections
                 (when optional-p (list service-id))
                 :service-id service-id
                 :optional-p optional-p
                 :events events))

(defun %service-caching-consumer-record (plugin event)
  (let ((events (service-caching-consumer-events plugin)))
    (when events
      (vector-push-extend (cons (plugin-id plugin) event) events))))

(defmethod plugin-initialize ((plugin service-caching-consumer-plugin) context)
  (declare (ignore context))
  (%service-caching-consumer-record plugin :initialize)
  plugin)

(defmethod plugin-start ((plugin service-caching-consumer-plugin) context)
  (incf (service-caching-consumer-start-attempts plugin))
  (setf (service-caching-consumer-cached-value plugin)
        (plugin-resolve-service
         (service-caching-consumer-service-id plugin)
         :context context
         :optional (service-caching-consumer-optional-p plugin)))
  (%service-caching-consumer-record plugin :start)
  plugin)

(defmethod plugin-stop ((plugin service-caching-consumer-plugin) context)
  (declare (ignore context))
  (incf (service-caching-consumer-stop-attempts plugin))
  (setf (service-caching-consumer-cached-value plugin) nil)
  (%service-caching-consumer-record plugin :stop)
  plugin)

(test service-handles-track-injections-and-provider-replacement
  (let* ((events (make-event-log))
         (kernel (make-kernel))
         (old-provider (make-service-activation-plugin
                        :provider
                        :events events
                        :provided-services
                        '((:id :handled/service :value :old)
                          (:id :handled/optional :value :old-optional))))
         (consumer (make-service-caching-consumer-plugin
                    :consumer :handled/service :events events))
         (new-provider (make-service-activation-plugin
                        :provider
                        :events events
                        :provided-services
                        '((:id :handled/service :value :new)
                          (:id :handled/optional :value :new-optional)))))
    (kernel-register-plugin kernel old-provider)
    (kernel-register-plugin kernel consumer)
    (let* ((handles (plugin-service-handles kernel :consumer))
           (handle (plugin-service-handle kernel :consumer :handled/service)))
      (is (= 1 (length handles)))
      (is (eq handle (first handles)))
      (is (service-handle-p handle))
      (is (eq :handled/service (service-handle-service-id handle)))
      (is (string= "1.0" (service-handle-contract-version handle)))
      (is (service-handle-required-p handle))
      (is (eq :consumer (service-handle-owner-plugin-id handle)))
      (is (not (service-handle-available-p handle)))
      (is (null (service-handle-provider-id handle))))
    (let ((handle (plugin-service-handle kernel :consumer :handled/service)))
      (kernel-start kernel)
      (is (eq :started (plugin-status consumer)))
      (is (eq :old (service-caching-consumer-cached-value consumer)))
      (is (service-handle-available-p handle))
      (is (eq :provider (service-handle-provider-id handle)))
      (is (eq :old (service-handle-resolve handle)))
      (let* ((report (service-handle-report handle))
             (generation (getf report :generation))
             (resolution-count (getf report :resolution-count))
             (event-count (length events)))
        (is (eq new-provider (kernel-replace-plugin kernel :provider new-provider)))
        (is (eq :started (plugin-status new-provider)))
        (is (eq :started (plugin-status consumer)))
        (is (= 2 (service-caching-consumer-start-attempts consumer)))
        (is (= 1 (service-caching-consumer-stop-attempts consumer)))
        (is (eq :new (service-caching-consumer-cached-value consumer)))
        (is (eq :new (service-handle-resolve handle)))
        (is (eq :provider (service-handle-provider-id handle)))
        (is (> (getf (service-handle-report handle) :generation) generation))
        (is (> (getf (service-handle-report handle) :resolution-count)
               resolution-count))
        (is (equal '((:consumer . :stop)
                     (:provider . :stop)
                     (:provider . :initialize)
                     (:provider . :start)
                     (:consumer . :initialize)
                     (:consumer . :start))
                   (coerce (subseq events event-count) 'list)))))))

(test optional-service-provider-replacement-reinjects-consumer
  (let* ((kernel (make-kernel))
         (old-provider (make-service-activation-plugin
                        :provider
                        :provided-services
                        '((:id :optional/behavior :value :old))))
         (consumer (make-service-caching-consumer-plugin
                    :consumer :optional/behavior :optional-p t))
         (missing-provider (make-service-activation-plugin :provider))
         (restoring-provider (make-service-activation-plugin
                              :provider
                              :provided-services
                              '((:id :optional/behavior :value :restored)))))
    (kernel-register-plugin kernel old-provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (is (eq :started (plugin-status consumer)))
    (is (eq :old (service-caching-consumer-cached-value consumer)))
    (let ((handle (plugin-service-handle kernel :consumer :optional/behavior)))
      (is (not (service-handle-required-p handle)))
      (is (service-handle-available-p handle)))
    (is (eq missing-provider
            (kernel-replace-plugin kernel :provider missing-provider)))
    (is (eq :degraded (plugin-status consumer)))
    (is (null (service-caching-consumer-cached-value consumer)))
    (is (= 2 (service-caching-consumer-start-attempts consumer)))
    (is (eq restoring-provider
            (kernel-replace-plugin kernel :provider restoring-provider)))
    (is (eq :started (plugin-status consumer)))
    (is (eq :restored (service-caching-consumer-cached-value consumer)))
    (is (= 3 (service-caching-consumer-start-attempts consumer)))
    (let ((handle (plugin-service-handle kernel :consumer :optional/behavior)))
      (is (service-handle-available-p handle))
      (is (eq :restored (service-handle-resolve handle))))))
