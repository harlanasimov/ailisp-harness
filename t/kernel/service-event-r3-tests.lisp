(in-package #:ailh-tests)

(in-suite :ailh-service-event)

(defclass r4-probe-plugin (plugin)
  ((on-activate :initarg :on-activate
                :initform nil
                :accessor r4-probe-on-activate)
   (on-deactivate :initarg :on-deactivate
                  :initform nil
                  :accessor r4-probe-on-deactivate)
   (listener-calls :initform 0
                   :accessor r4-probe-listener-calls)))

(defun make-r4-probe-plugin (id service-id event-type)
  (make-instance 'r4-probe-plugin
                 :id id
                 :version "1.0.0"
                 :on-activate
                 (lambda (plugin context)
                   (declare (ignore context))
                   (plugin-provide-service service-id
                                           :value :ready
                                           :contract-version "1.0")
                   (plugin-listen-event
                    event-type
                    (lambda (event-context)
                      (declare (ignore event-context))
                      (incf (r4-probe-listener-calls plugin))
                      :handled)))))

(defmethod plugin-activate ((plugin r4-probe-plugin) context)
  (let ((callback (r4-probe-on-activate plugin)))
    (when callback
      (funcall callback plugin context)))
  plugin)

(defmethod plugin-deactivate ((plugin r4-probe-plugin) context)
  (let ((callback (r4-probe-on-deactivate plugin)))
    (when callback
      (funcall callback plugin context)))
  plugin)

;;; R3 — Service Registry lifecycle, replacement and Event System semantics

(test r3-service-lifecycle-states-and-transitions
  (let ((registry (make-service-registry)))
    (let* ((effect (service-registry-register
                    registry :life
                    :value 7
                    :auto-activate nil))
           (definition (service-registry-find registry :life)))
      (is (eq :registered (service-registry-state registry :life)))
      (is (eq :registered (service-definition-state definition)))
      (is (not (service-registry-available-p registry :life)))
      (is (not (service-available-p registry :life)))
      (is (not (service-definition-available-p definition)))
      (is (equal '(:registered)
                 (service-definition-state-history definition)))
      (handler-case
          (progn
            (service-registry-resolve registry :life)
            (fail "Expected SERVICE-UNAVAILABLE before initialization."))
        (service-unavailable (condition)
          (is (eq :life (service-unavailable-service-id condition)))
          (is (eq :registered (service-unavailable-state condition)))))
      (handler-case
          (progn
            (service-registry-activate registry :life)
            (fail "Expected invalid INITIALIZED-less activation."))
        (invalid-service-state-transition (condition)
          (is (eq :life
                  (invalid-service-state-transition-service-id condition)))
          (is (eq :registered
                  (invalid-service-state-transition-from-state condition)))
          (is (eq :available
                  (invalid-service-state-transition-to-state condition)))
          (is (eq 'service-registry-activate
                  (invalid-service-state-transition-operation condition)))))
      (is (eq definition (service-registry-initialize registry :life)))
      (is (eq :initialized (service-registry-state registry :life)))
      (is (equal '(:registered :initialized)
                 (service-definition-state-history definition)))
      (signals service-unavailable
        (service-registry-resolve registry :life))
      (is (eq definition (service-registry-activate registry :life)))
      (is (eq :available (service-registry-state registry :life)))
      (is (service-registry-available-p registry :life))
      (is (= 7 (service-registry-resolve registry :life)))
      (signals invalid-service-state-transition
        (service-registry-initialize registry :life))
      (is (eq definition (service-registry-deactivate registry :life)))
      (is (eq :unavailable (service-registry-state registry :life)))
      (is (not (service-registry-available-p registry :life)))
      (handler-case
          (progn
            (service-registry-resolve registry :life)
            (fail "Expected SERVICE-UNAVAILABLE after deactivation."))
        (service-unavailable (condition)
          (is (eq :life (service-unavailable-service-id condition)))
          (is (eq :unavailable (service-unavailable-state condition)))))
      (signals invalid-service-state-transition
        (service-registry-deactivate registry :life))
      (is (service-registry-unregister registry :life))
      (is (null (service-registry-find registry :life)))
      (is (eq :unregistered (service-definition-state definition)))
      (is (equal '(:registered :initialized :available :unavailable :unregistered)
                 (service-definition-state-history definition)))
      (is (not (service-definition-available-p definition)))
      (scope-resource-dispose effect)
      (is (scope-resource-disposed-p effect)))
    (signals unknown-service
      (service-registry-state registry :life))))

(test r3-service-failed-state-and-invalid-transitions
  (let ((registry (make-service-registry)))
    (let* ((effect (service-registry-register
                    registry :needs-missing
                    :value 1
                    :dependencies '(:missing)
                    :auto-activate nil))
           (definition (service-registry-find registry :needs-missing)))
      (handler-case
          (progn
            (service-registry-initialize registry :needs-missing)
            (fail "Expected MISSING-SERVICE-DEPENDENCY."))
        (missing-service-dependency (condition)
          (is (eq :needs-missing
                  (missing-service-dependency-service-id condition)))
          (is (eq :missing
                  (missing-service-dependency-dependency condition)))))
      (is (eq :failed (service-registry-state registry :needs-missing)))
      (is (typep (service-definition-failure-condition definition)
                 'missing-service-dependency))
      (is (equal '(:registered :failed)
                 (service-definition-state-history definition)))
      (handler-case
          (progn
            (service-registry-resolve registry :needs-missing)
            (fail "Expected FAILED service to be unresolvable."))
        (service-unavailable (condition)
          (is (eq :failed (service-unavailable-state condition)))))
      (signals invalid-service-state-transition
        (service-registry-initialize registry :needs-missing))
      (is (service-registry-unregister registry :needs-missing))
      (is (eq :unregistered (service-definition-state definition)))
      (is (equal '(:registered :failed :unregistered)
                 (service-definition-state-history definition)))
      (scope-resource-dispose effect))
    (let* ((effect (service-registry-register registry :active :value 1))
           (failure (make-condition 'simple-error :format-control "boom"))
           (definition (service-registry-find registry :active)))
      (is (eq :available (service-registry-state registry :active)))
      (is (eq definition (service-registry-fail registry :active failure)))
      (is (eq :failed (service-registry-state registry :active)))
      (is (eq failure (service-definition-failure-condition definition)))
      (signals invalid-service-state-transition
        (service-registry-activate registry :active))
      (signals service-unavailable
        (service-registry-resolve registry :active))
      (is (service-registry-unregister registry :active))
      (is (eq :unregistered (service-definition-state definition)))
      (scope-resource-dispose effect))))

(test r3-service-definition-fields-and-optional-dependencies
  (let* ((registry (make-service-registry))
         (base-effect (service-registry-register
                       registry :base
                       :value 10
                       :version "1.4"
                       :owner :plugin-base))
         (opt-effect (service-registry-register
                      registry :opt
                      :value 20
                      :version "1.0"
                      :owner :plugin-opt
                      :auto-activate nil))
         (consumer-effect (service-registry-register
                           registry :consumer
                           :auto-activate nil
                           :scope :transient
                           :version "2.0"
                           :contract 'consumer-contract
                           :interface 'consumer-interface
                           :implementation 'consumer-implementation
                           :owner :plugin-consumer
                           :configuration '(:timeout 5)
                           :metadata '(:tag :demo)
                           :required-dependencies
                           '((:id :base
                              :contract-version "1.2"
                              :min-version "1.1"))
                           :optional-dependencies
                           '((:id :opt :max-version "2.0"))
                           :factory (lambda (dependencies context)
                                      (declare (ignore context))
                                      (list (getf dependencies :base)
                                            (getf dependencies :opt))))))
    (declare (ignore base-effect opt-effect consumer-effect))
    (let ((definition (service-registry-find registry :consumer)))
      (is (equal '(:base)
                 (service-definition-required-dependencies definition)))
      (is (equal '(:opt)
                 (service-definition-optional-dependencies definition)))
      (is (equal '((:id :base
                    :contract-version "1.2"
                    :min-version "1.1"))
                 (service-definition-required-dependency-declarations
                  definition)))
      (is (equal '((:id :opt :max-version "2.0"))
                 (service-definition-optional-dependency-declarations
                  definition)))
      (is (= 2 (length (service-definition-dependency-declarations
                        definition))))
      (is (eq 'consumer-contract (service-definition-contract definition)))
      (is (eq 'consumer-interface (service-definition-interface definition)))
      (is (eq 'consumer-implementation
              (service-definition-implementation definition)))
      (is (string= "2.0" (service-definition-version definition)))
      (is (string= "2.0"
                   (service-definition-contract-version definition)))
      (is (eq :plugin-consumer (service-definition-owner definition)))
      (is (equal '(:timeout 5)
                 (service-definition-configuration definition)))
      (is (equal '(:tag :demo)
                 (service-definition-metadata definition)))
      (is (eq :registered (service-definition-state definition))))
    (service-registry-initialize registry :consumer)
    (service-registry-activate registry :consumer)
    (is (equal '(10 nil)
               (service-registry-resolve registry :consumer)))
    (service-registry-initialize registry :opt)
    (service-registry-activate registry :opt)
    (is (equal '(10 20)
               (service-registry-resolve registry :consumer)))
    (service-registry-deactivate registry :opt)
    (is (equal '(10 nil)
               (service-registry-resolve registry :consumer)))))

(test r3-service-dependency-validation-constraints-and-cycles
  (let ((registry (make-service-registry)))
    (service-registry-register registry :provider :value 1 :version "1.5")
    (let ((effect (service-registry-register
                   registry :consumer
                   :value 2
                   :auto-activate nil
                   :required-dependencies
                   '((:id :provider :min-version "2.0")))))
      (let ((definition (service-registry-find registry :consumer)))
        (handler-case
            (progn
              (service-registry-initialize registry :consumer)
              (fail "Expected SERVICE-COMPATIBILITY-ERROR."))
          (service-compatibility-error (condition)
            (is (eq :consumer
                    (service-compatibility-error-service-id condition)))
            (is (eq :provider
                    (service-compatibility-error-dependency condition)))
            (is (string= ">=2.0"
                         (service-compatibility-error-required-version
                          condition)))
            (is (string= "1.5"
                         (service-compatibility-error-actual-version condition)))
            (is (stringp
                 (service-compatibility-error-reason condition)))))
        (is (eq :failed (service-definition-state definition)))
        (is (typep (service-definition-failure-condition definition)
                   'service-compatibility-error))
        (scope-resource-dispose effect))))
  (let ((registry (make-service-registry)))
    (service-registry-register registry :opt :value 1 :version "1.5")
    (let ((effect (service-registry-register
                   registry :consumer
                   :value 2
                   :auto-activate nil
                   :optional-dependencies
                   '((:id :opt :max-version "1.0")))))
      (handler-case
          (progn
            (service-registry-initialize registry :consumer)
            (fail "Expected optional constraint failure."))
        (service-compatibility-error (condition)
          (is (eq :opt (service-compatibility-error-dependency condition)))))
      (scope-resource-dispose effect)))
  (let ((registry (make-service-registry)))
    (service-registry-register registry :provider
                               :value 1
                               :version "1.0"
                               :auto-activate nil)
    (service-registry-register registry :consumer
                               :value 2
                               :auto-activate nil
                               :required-dependencies '(:provider))
    (service-registry-initialize registry :consumer)
    (is (eq :initialized (service-registry-state registry :consumer)))
    (handler-case
        (progn
          (service-registry-activate registry :consumer)
          (fail "Expected unavailable required dependency rejection."))
      (service-unavailable (condition)
        (is (eq :provider (service-unavailable-service-id condition)))
        (is (eq :registered (service-unavailable-state condition)))))
    (is (eq :failed (service-registry-state registry :consumer))))
  (let ((registry (make-service-registry)))
    (let ((a-effect (service-registry-register
                     registry :cycle-a
                     :value 1
                     :auto-activate nil
                     :dependencies '(:cycle-b)))
          (b-effect (service-registry-register
                     registry :cycle-b
                     :value 2
                     :auto-activate nil
                     :dependencies '(:cycle-a))))
      (handler-case
          (progn
            (service-registry-initialize registry :cycle-a)
            (fail "Expected SERVICE-DEPENDENCY-CYCLE."))
        (service-dependency-cycle (condition)
          (is (equal '(:cycle-a :cycle-b :cycle-a)
                     (service-dependency-cycle-service-ids condition)))))
      (is (eq :failed (service-registry-state registry :cycle-a)))
      (scope-resource-dispose a-effect)
      (scope-resource-dispose b-effect)))
  (let ((registry (make-service-registry)))
    (signals invalid-service-definition
      (service-registry-register registry :x :value 1
                                 :dependencies '(:dup :dup)))
    (signals invalid-service-definition
      (service-registry-register registry :x :value 1
                                 :required-dependencies '(:same)
                                 :optional-dependencies '(:same)))
    (signals invalid-service-definition
      (service-registry-register registry :x :value 1
                                 :dependencies
                                 '((:id :a
                                    :min-version "2.0"
                                    :max-version "1.0"))))
    (signals invalid-service-definition
      (service-registry-register registry :x :value 1
                                 :dependencies
                                 '((:id :a :min-version "bad"))))
    (signals invalid-service-definition
      (service-registry-register registry :x :value 1 :metadata 42))
    (signals invalid-service-definition
      (service-registry-register registry :x :value 1
                                 :configuration '(:a)))))

(test r3-service-replacement-consumer-impact-and-fail-safe
  (let* ((registry (make-service-registry))
         (base-effect (service-registry-register
                       registry :base
                       :value 1
                       :version "1.0"
                       :owner :owner-a
                       :metadata '(:m 1)))
         (required-effect (service-registry-register
                           registry :required-consumer
                           :required-dependencies '(:base)
                           :owner :plugin-required
                           :factory (lambda (dependencies context)
                                      (declare (ignore context))
                                      (list :required
                                            (getf dependencies :base)))))
         (optional-effect (service-registry-register
                           registry :optional-consumer
                           :value 20
                           :optional-dependencies '(:base)
                           :owner :plugin-optional))
         (strict-effect (service-registry-register
                         registry :strict-consumer
                         :value 30
                         :required-dependencies
                         '((:id :base :max-version "1.0"))
                         :owner :plugin-strict)))
    (declare (ignore base-effect required-effect optional-effect strict-effect))
    (is (equal '(:required 1)
               (service-registry-resolve registry :required-consumer)))
    (let ((impact (service-registry-consumer-impact
                   registry :base :proposed-contract-version "1.1")))
      (is (eq :base (getf impact :service-id)))
      (is (string= "1.0" (getf impact :current-contract-version)))
      (is (string= "1.1" (getf impact :proposed-contract-version)))
      (is (= 3 (getf impact :consumer-count)))
      (is (not (getf impact :compatible-p)))
      (let ((incompatible (getf impact :incompatible-consumers)))
        (is (= 1 (length incompatible)))
        (is (eq :strict-consumer (getf (first incompatible) :service-id)))
        (is (eq :plugin-strict (getf (first incompatible) :owner)))
        (is (getf (first incompatible) :required-p))
        (is (getf (first incompatible) :active-p))
        (is (not (getf (first incompatible) :compatible-p)))))
    (handler-case
        (progn
          (service-registry-replace registry :base
                                    :value 99
                                    :version "1.1")
          (fail "Expected incompatible consumer rejection."))
      (service-replacement-incompatible (condition)
        (is (eq :base (service-replacement-incompatible-service-id condition)))
        (is (string= "1.0"
                     (service-replacement-incompatible-current-contract-version
                      condition)))
        (is (string= "1.1"
                     (service-replacement-incompatible-proposed-contract-version
                      condition)))
        (is (= 1 (length
                  (service-replacement-incompatible-incompatible-consumers
                   condition))))
        (is (stringp
             (service-replacement-incompatible-reason condition)))))
    (is (= 1 (service-registry-resolve registry :base)))
    (is (string= "1.0"
                 (service-definition-version
                  (service-registry-find registry :base))))
    (is (eq :owner-a (service-definition-owner
                      (service-registry-find registry :base))))
    (signals invalid-service-definition
      (service-registry-replace registry :base))
    (signals missing-service-dependency
      (service-registry-replace registry :base
                                :value 9
                                :dependencies '(:missing)))
    (is (= 1 (service-registry-resolve registry :base)))
    (let ((replacement
            (service-registry-replace registry :base
                                      :value 2
                                      :version "1.1"
                                      :allow-incompatible t)))
      (is (typep replacement 'service-definition))
      (is (eq :available (service-registry-state registry :base)))
      (is (string= "1.1" (service-definition-version replacement)))
      (is (eq :owner-a (service-definition-owner replacement)))
      (is (equal '(:m 1) (service-definition-metadata replacement)))
      (is (= 2 (service-registry-resolve registry :base)))
      (is (equal '(:required 2)
                 (service-registry-resolve registry :required-consumer))))
    (signals service-compatibility-error
      (service-registry-resolve registry :strict-consumer))
    (service-registry-unregister registry :strict-consumer)
    (is (= 2 (service-registry-resolve registry :base))))
  (let ((registry (make-service-registry)))
    (let ((effect (service-registry-register
                   registry :svc
                   :value 1
                   :version "1.0"
                   :owner :owner-b)))
      (declare (ignore effect))
      (handler-case
          (progn
            (service-registry-replace registry :svc
                                      :value 2
                                      :version "2.0")
            (fail "Expected incompatible version rejection."))
        (service-replacement-incompatible (condition)
          (is (eq :svc
                  (service-replacement-incompatible-service-id condition)))
          (is (null
               (service-replacement-incompatible-incompatible-consumers
                condition)))))
      (is (= 1 (service-registry-resolve registry :svc)))
      (is (eq :available (service-registry-state registry :svc)))
      (is (service-registry-replace registry :svc
                                    :value 2
                                    :version "2.0"
                                    :allow-incompatible t))
      (is (= 2 (service-registry-resolve registry :svc)))
      (is (service-registry-replace registry :svc :value 3
                                    :version "2.0"))
      (is (= 3 (service-registry-resolve registry :svc)))
      (is (eq :owner-b (service-definition-owner
                        (service-registry-find registry :svc)))))))

(test r3-service-authorization-governance-hooks
  (let* ((requests '())
         (registry (make-service-registry
                    :authorize (lambda (request)
                                 (push request requests)
                                 t))))
    (let ((effect (service-registry-register
                   registry :allowed
                   :value 1
                   :owner :owner)))
      (is (= 1 (service-registry-resolve registry :allowed)))
      (is (eq :register
              (getf (find :register requests
                          :key (lambda (entry)
                                 (getf entry :operation)))
                    :operation)))
      (is (eq :resolve
              (getf (find :resolve requests
                          :key (lambda (entry)
                                 (getf entry :operation)))
                    :operation)))
      (scope-resource-dispose effect)))
  (let ((registry (make-service-registry :authorize (lambda (request)
                                                     (declare (ignore request))
                                                     nil))))
    (handler-case
        (progn
          (service-registry-register registry :denied :value 1)
          (fail "Expected SERVICE-AUTHORIZATION-DENIED."))
      (service-authorization-denied (condition)
        (is (eq :denied
                (service-authorization-denied-service-id condition)))
        (is (eq :register
                (service-authorization-denied-operation condition)))
        (is (stringp (service-authorization-denied-reason condition)))))
    (is (null (service-registry-find registry :denied))))
  (let* ((allow-resolve-p t)
         (registry (make-service-registry
                    :authorize (lambda (request)
                                 (case (getf request :operation)
                                   (:resolve allow-resolve-p)
                                   (:replace nil)
                                   (t t))))))
    (let ((effect (service-registry-register registry :svc :value 1)))
      (declare (ignore effect))
      (setf allow-resolve-p nil)
      (handler-case
          (progn
            (service-registry-resolve registry :svc)
            (fail "Expected resolve denial."))
        (service-authorization-denied (condition)
          (is (eq :resolve
                  (service-authorization-denied-operation condition)))))
      (handler-case
          (progn
            (service-registry-replace registry :svc :value 2)
            (fail "Expected replace denial."))
        (service-authorization-denied (condition)
          (is (eq :replace
                  (service-authorization-denied-operation condition)))))
      (is (= 1 (service-definition-value
                (service-registry-find registry :svc)))))))

(test r3-runtime-event-structure-and-validation
  (let* ((event (make-runtime-event
                 :demo/event
                 :data '(:message "hi")
                 :source :plugin-a
                 :version 2
                 :id "evt-1"
                 :correlation-id "corr-1"
                 :causation-id "cause-1"
                 :timestamp 123.5)))
    (is (string= "evt-1" (runtime-event-id event)))
    (is (eq :demo/event (runtime-event-type event)))
    (is (= 2 (runtime-event-version event)))
    (is (eq :plugin-a (runtime-event-source event)))
    (is (= 123.5 (runtime-event-timestamp event)))
    (is (string= "corr-1" (runtime-event-correlation-id event)))
    (is (string= "cause-1" (runtime-event-causation-id event)))
    (is (equal '(:message "hi") (runtime-event-payload event)))
    (is (equal '(:message "hi") (runtime-event-data event)))
    (let ((payload (runtime-event-payload event)))
      (setf (getf payload :message) "changed")
      (is (equal '(:message "hi") (runtime-event-payload event))))
    (let ((default (make-runtime-event :demo/default)))
      (is (not (null (runtime-event-id default))))
      (is (realp (runtime-event-timestamp default)))
      (is (= 1 (runtime-event-version default)))
      (is (null (runtime-event-payload default)))))
  (signals invalid-event (make-runtime-event nil))
  (signals invalid-event (make-runtime-event "demo"))
  (signals invalid-event (make-runtime-event :demo :version 0))
  (signals invalid-event (make-runtime-event :demo :version 1.5))
  (signals invalid-event (make-runtime-event :demo :data '(:a)))
  (signals invalid-event (make-runtime-event :demo :data 42))
  (signals invalid-event (make-runtime-event :demo :id 42))
  (signals invalid-event (make-runtime-event :demo :id ""))
  (signals invalid-event (make-runtime-event :demo :source 42))
  (signals invalid-event (make-runtime-event :demo :correlation-id 42))
  (signals invalid-event (make-runtime-event :demo :causation-id 42))
  (signals invalid-event (make-runtime-event :demo :timestamp "now")))

(test r3-event-type-contract-validation-and-dispatch-policies
  (let* ((contracts (make-event-contract-registry
                     :inherit-default-contracts nil
                     :isolated t))
         (catalog (ailh-event-catalog:make-event-catalog
                   :contract-registry contracts))
         (bus (make-event-bus :contract-registry contracts))
         (seen '()))
    (ailh-event-catalog:register-event-type
     catalog
     :type :r3/contracted
     :version 1
     :dispatch-mode :emit
     :payload-schema
     '(:plist :allow-unknown-p t
       :fields ((:message :string :required-p t))))
    (ailh-event-catalog:register-event-type
     catalog
     :type :r3/async-contracted
     :version 1
     :dispatch-mode :async
     :payload-schema
     '(:plist :allow-unknown-p t
       :fields ((:message :string :required-p t))))
    (event-bus-register bus :r3/contracted
                        (lambda (context)
                          (declare (ignore context))
                          (push :contracted seen)
                          :ok))
    (let ((context
            (dispatch-event bus
                            (make-runtime-event :r3/contracted
                                                :data '(:message "ok"))
                            :mode :emit)))
      (is (equal '(:ok) (event-context-results context)))
      (is (equal '(:contracted) seen)))
    (signals event-contract-violation
      (dispatch-event bus
                      (make-runtime-event :r3/contracted
                                          :data '(:message "ok"))
                      :mode :cascade))
    (signals invalid-event-payload
      (dispatch-event bus
                      (make-runtime-event :r3/contracted
                                          :data '(:message 42))
                      :mode :emit))
    (is (equal '(:contracted) seen))
    (let ((context
            (dispatch-event bus
                            (make-runtime-event :r3/async-contracted
                                                :data '(:message "async"))
                            :mode :async)))
      (is (event-context-async-p context))
      (is (eq context (event-context-wait context))))))

(test r3-event-filters-priorities-and-scoped-cleanup
  (let* ((contracts (make-event-contract-registry
                     :inherit-default-contracts nil
                     :isolated t))
         (bus (make-event-bus :contract-registry contracts))
         (scope (make-scope :name :event-scope))
         (log '())
         (low-effect (event-bus-register
                      bus :demo/filter
                      (lambda (context)
                        (declare (ignore context))
                        (push :low log)
                        :low)
                      :priority 1
                      :filter '(:kind :important)))
         (high-effect (event-bus-register
                       bus :demo/filter
                       (lambda (context)
                         (declare (ignore context))
                         (push :high log)
                         :high)
                       :priority 5
                       :filter (lambda (event)
                                 (equal (getf (runtime-event-data event)
                                              :kind)
                                        :important))))
         (other-effect (event-bus-register
                        bus :demo/filter
                        (lambda (context)
                          (declare (ignore context))
                          (push :other log)
                          :other)
                        :priority 10
                        :filter '(:kind :other)))
         (scoped-effect (event-bus-register
                         bus :demo/filter
                         (lambda (context)
                           (declare (ignore context))
                           (push :scoped log)
                           :scoped)
                         :priority 3
                         :scope scope)))
    (declare (ignore high-effect scoped-effect))
    (unwind-protect
         (progn
           (is (= 4 (event-bus-listener-count bus)))
           (is (equal '(10 5 1)
                      (mapcar #'event-listener-priority
                              (event-bus-listeners bus :type :demo/filter))))
           (is (equal '(10 5 3 1)
                      (mapcar #'event-listener-priority
                              (event-bus-listeners bus
                                                   :type :demo/filter
                                                   :scope scope))))
           (let* ((event (make-runtime-event
                          :demo/filter
                          :data '(:kind :important)))
                  (eligible (event-bus-listeners
                             bus :type :demo/filter :event event)))
             (is (= 2 (length eligible)))
             (is (equal '(5 1)
                        (mapcar #'event-listener-priority eligible)))
             (is (functionp (event-listener-filter (first eligible))))
             (is (equal '(:kind :important)
                        (event-listener-filter (second eligible))))
             (let ((context (dispatch-event bus event :mode :emit)))
               (is (equal '(:low :high) log))
               (is (equal '(:high :low) (event-context-results context)))
               (is (null (event-context-errors context)))))
           (setf log nil)
           (let ((context
                   (dispatch-event
                    bus
                    (make-runtime-event :demo/filter
                                        :data '(:kind :important))
                    :mode :emit
                    :scope scope)))
             (is (equal '(:low :scoped :high) log))
             (is (equal '(:high :scoped :low)
                        (event-context-results context))))
           (is (scope-resource-dispose low-effect))
           (is (= 3 (event-bus-listener-count bus)))
           (is (event-bus-unregister bus other-effect))
           (is (= 2 (event-bus-listener-count bus)))
           (scope-dispose scope)
           (is (= 1 (event-bus-listener-count bus))))
      (when (not (scope-disposed-p scope))
        (scope-dispose scope))
      (when (not (scope-resource-disposed-p low-effect))
        (scope-resource-dispose low-effect))
      (when (not (scope-resource-disposed-p other-effect))
        (scope-resource-dispose other-effect))))
  (let ((bus (make-event-bus
              :contract-registry
              (make-event-contract-registry
               :inherit-default-contracts nil :isolated t))))
    (signals invalid-event-handler
      (event-bus-register bus :demo/filter #'identity :filter 42))
    (signals invalid-event-handler
      (event-bus-register bus :demo/filter #'identity :priority 1.5))
    (signals invalid-event-handler
      (event-bus-register bus :demo/filter #'identity :once-p :yes))
    (signals invalid-event
      (event-bus-register bus nil #'identity))
    (let ((effect (event-bus-register bus :demo/filter #'identity :once-p t)))
      (dispatch-event bus (make-runtime-event :demo/filter) :mode :emit)
      (is (= 0 (event-bus-listener-count bus)))
      (is (scope-resource-disposed-p effect)))
    (let* ((effect (event-bus-register bus :demo/filter #'identity))
           (listener (first (event-bus-listeners bus :type :demo/filter))))
      (is (event-bus-unregister bus listener))
      (is (= 0 (event-bus-listener-count bus)))
      (is (scope-resource-disposed-p effect))
      (is (null (unsubscribe-event bus effect))))
    (let* ((effect (event-bus-register bus :demo/filter #'identity))
           (listener (first (event-bus-listeners bus :type :demo/filter))))
      (is (unsubscribe-event bus listener))
      (is (scope-resource-disposed-p effect)))))

(test r3-event-sync-async-dispatch-failure-isolation
  (let* ((contracts (make-event-contract-registry
                     :inherit-default-contracts nil
                     :isolated t))
         (bus (make-event-bus :contract-registry contracts))
         (sink (make-recording-diagnostics))
         (diagnostics-context (make-context :diagnostics-sink sink))
         (gate nil)
         (finished '())
         (low (event-bus-register
               bus :demo/async
               (lambda (context)
                 (declare (ignore context))
                 (loop repeat 2000 until gate do (sleep 0.001))
                 (push :low finished)
                 :low)
               :priority 1))
         (high (event-bus-register
                bus :demo/async
                (lambda (context)
                  (declare (ignore context))
                  (error "async boom"))
                :priority 10)))
    (declare (ignore low high))
    (unwind-protect
         (let ((context
                 (dispatch-event bus
                                 (make-runtime-event :demo/async
                                                     :data '(:x 1))
                                 :mode :async
                                 :diagnostics-context diagnostics-context)))
           (is (event-context-async-p context))
           (is (event-context-pending-p context))
           (is (not (member :low finished)))
           (setf gate t)
           (is (eq context (event-context-wait context)))
           (is (not (event-context-pending-p context)))
           (is (member :low finished))
           (is (equal '(nil :low) (event-context-results context)))
           (let ((errors (event-context-errors context)))
             (is (= 1 (length errors)))
             (is (typep (getf (first errors) :listener) 'event-listener))
             (is (typep (getf (first errors) :condition) 'simple-error)))
           (let ((entries (recording-diagnostics-entries sink)))
             (is (some (lambda (entry)
                         (eq :warn (getf entry :level)))
                       entries)))
           (event-context-wait context)
           (is (equal '(nil :low) (event-context-results context)))
           (is (= 1 (length (event-context-errors context)))))
      (setf gate t)))
  (let* ((contracts (make-event-contract-registry
                     :inherit-default-contracts nil
                     :isolated t))
         (bus (make-event-bus :contract-registry contracts)))
    (event-bus-register bus :demo/sync
                        (lambda (context)
                          (declare (ignore context))
                          (error "sync boom")))
    (event-bus-register bus :demo/sync
                        (lambda (context)
                          (declare (ignore context))
                          :ok))
    (let ((context (dispatch-event bus
                                   (make-runtime-event :demo/sync)
                                   :mode :emit)))
      (is (equal '(nil :ok) (event-context-results context)))
      (is (= 1 (length (event-context-errors context))))
      (is (not (event-context-stopped-p context))))))

(test r3-event-authorization-governance-hooks
  (let* ((requests '())
         (bus (make-event-bus
               :contract-registry
               (make-event-contract-registry
                :inherit-default-contracts nil :isolated t)
               :authorize (lambda (request)
                            (push request requests)
                            t)))
         (effect (event-bus-register bus :auth/demo #'identity)))
    (is (find :subscribe requests
              :key (lambda (entry) (getf entry :operation))))
    (let ((event (make-runtime-event :auth/demo :data '(:x 1))))
      (dispatch-event bus event :mode :emit)
      (let ((publish (find :publish requests
                           :key (lambda (entry)
                                  (getf entry :operation)))))
        (is (not (null publish)))
        (is (eq event (getf publish :event)))
        (is (eq :auth/demo (getf publish :event-type)))))
    (scope-resource-dispose effect))
  (let ((bus (make-event-bus
              :contract-registry
              (make-event-contract-registry
               :inherit-default-contracts nil :isolated t)
              :authorize (lambda (request)
                           (not (eq :subscribe
                                    (getf request :operation)))))))
    (handler-case
        (progn
          (event-bus-register bus :auth/demo #'identity :owner :plugin)
          (fail "Expected subscribe denial."))
      (event-authorization-denied (condition)
        (is (eq :auth/demo
                (event-authorization-denied-event-type condition)))
        (is (eq :subscribe
                (event-authorization-denied-operation condition)))
        (is (stringp
             (event-authorization-denied-reason condition)))))
    (is (= 0 (event-bus-listener-count bus))))
  (let ((bus (make-event-bus
              :contract-registry
              (make-event-contract-registry
               :inherit-default-contracts nil :isolated t)
              :authorize (lambda (request)
                           (not (eq :publish
                                    (getf request :operation)))))))
    (handler-case
        (progn
          (dispatch-event bus
                          (make-runtime-event :auth/demo :data '(:x 1))
                          :mode :emit)
          (fail "Expected publish denial."))
      (event-authorization-denied (condition)
        (is (eq :auth/demo
                (event-authorization-denied-event-type condition)))
        (is (eq :publish
                (event-authorization-denied-operation condition)))))))

(test r3-kernel-event-publish-metadata
  (let* ((kernel (make-kernel))
         (bus (kernel-event-bus kernel))
         (seen '()))
    (event-bus-register
     bus :r3/kernel-event
     (lambda (context)
       (push (event-context-event context) seen)))
    (let ((context
            (kernel-publish-event
             kernel :r3/kernel-event
             :data '(:value 1)
             :source :publisher
             :event-id "kernel-event-1"
             :version 3
             :correlation-id "corr"
             :causation-id "cause"
             :timestamp 42.0)))
      (is (typep context 'event-context))
      (is (= 1 (length seen)))
      (let ((event (first seen)))
        (is (string= "kernel-event-1" (runtime-event-id event)))
        (is (eq :r3/kernel-event (runtime-event-type event)))
        (is (= 3 (runtime-event-version event)))
        (is (eq :publisher (runtime-event-source event)))
        (is (= 42.0 (runtime-event-timestamp event)))
        (is (string= "corr" (runtime-event-correlation-id event)))
        (is (string= "cause" (runtime-event-causation-id event)))
        (is (equal '(:value 1) (runtime-event-payload event))))
      (is (eq kernel (runtime-event-kernel (first seen)))))))


(test r3-event-async-listeners-use-managed-fibers-context-and-scope
  (with-platform ((make-fake-platform))
    (let* ((kernel-context (make-context :trace-id "event-trace"
                                         :correlation-id "event-corr"))
           (kernel (make-kernel :context kernel-context))
           (contracts (make-event-contract-registry
                       :inherit-default-contracts nil :isolated t))
           (bus (make-event-bus :contract-registry contracts))
           (scope (scope-child (kernel-root-scope kernel) :name :event-scope))
           (seen '()))
      (unwind-protect
           (progn
             (event-bus-register
              bus :demo/managed
              (lambda (context)
                (let* ((execution-context
                         (event-context-execution-context context))
                       (fiber (current-fiber)))
                  (push (list :fiber fiber
                              :context execution-context
                              :trace-id (context-trace-id execution-context)
                              :scope (context-active-scope execution-context))
                        seen)
                  :ok))
              :scope scope)
             (let ((context
                     (dispatch-event
                      bus
                      (make-runtime-event :demo/managed :data '(:x 1))
                      :mode :parallel
                      :scope scope
                      :kernel kernel)))
               (is (equal '(:ok) (event-context-results context)))
               (is (null (event-context-errors context)))
               (let ((entry (first seen)))
                 (is (not (null (getf entry :fiber))))
                 (is (typep (getf entry :context) 'context))
                 (is (string= "event-trace" (getf entry :trace-id)))
                 (is (scope-ancestor-p scope (getf entry :scope)))
                 (is (eq (kernel-fiber-supervisor kernel)
                         (fiber-supervisor (getf entry :fiber))))))
             (is (null (fiber-supervisor-fibers
                        (kernel-fiber-supervisor kernel)))))
        (ignore-errors
          (when (not (scope-disposed-p scope))
            (scope-dispose scope)))
        (ignore-errors
          (when (member (kernel-state kernel) '(:created :running))
            (kernel-stop kernel)))))))

(test r3-event-async-cancel-and-wait-timeout-are-bounded
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((contracts (make-event-contract-registry
                           :inherit-default-contracts nil :isolated t))
               (bus (make-event-bus :contract-registry contracts))
               (started nil)
               (finished nil)
               (attempts 0))
          (event-bus-register
           bus :demo/cancel
           (lambda (context)
             (setf started t)
             (loop while
                     (and (not (context-cancelled-p
                                (event-context-execution-context context)))
                          (< (incf attempts) 200))
                   do (sleep 0.005))
             (setf finished t)
             :stopped))
          (let ((context (dispatch-event
                          bus
                          (make-runtime-event :demo/cancel)
                          :mode :async)))
            (loop repeat 100 until started do (sleep 0.005))
            (is-true started)
            (is (event-context-pending-p context))
            (is (eq context (event-context-cancel context "cancel event")))
            (is (eq context (event-context-wait context :timeout 1)))
            (is (not (event-context-pending-p context)))
            (is-true finished)
            (is (some (lambda (entry)
                        (typep (getf entry :condition) 'fiber-cancelled))
                      (event-context-errors context))))
          (setf started nil
                finished nil
                attempts 0)
          (let ((context (dispatch-event
                          bus
                          (make-runtime-event :demo/cancel)
                          :mode :async)))
            (loop repeat 100 until started do (sleep 0.005))
            (is-true started)
            (let ((returned (event-context-wait context :timeout 0.01)))
              (is (eq context returned))
              (is (not (event-context-pending-p context)))
              (is (some (lambda (entry)
                          (typep (getf entry :condition) 'platform-timeout))
                        (event-context-errors context))))
            (loop repeat 100 until finished do (sleep 0.005))
            (is-true finished)))))))

(test r3-event-async-authorization-rechecked-at-worker-boundary
  (with-platform ((make-fake-platform))
    (let* ((contracts (make-event-contract-registry
                       :inherit-default-contracts nil :isolated t))
           (subscribe-calls 0)
           (bus (make-event-bus
                 :contract-registry contracts
                 :authorize
                 (lambda (request)
                   (if (eq :subscribe (getf request :operation))
                       (progn
                         (incf subscribe-calls)
                         (<= subscribe-calls 1))
                       t))))
           (handler-called nil))
      (event-bus-register
       bus :auth/async
       (lambda (context)
         (declare (ignore context))
         (setf handler-called t)
         :ok))
      (let ((context
              (dispatch-event
               bus
               (make-runtime-event :auth/async :data nil)
               :mode :parallel)))
        (is (not handler-called))
        (is (= 2 subscribe-calls))
        (is (some (lambda (entry)
                    (typep (getf entry :condition)
                           'event-authorization-denied))
                  (event-context-errors context)))))))

;;; K8 — Event handler timeout, bus synchronization, and unregister impact

(test r4-event-listener-timeout-enforcement
  (let* ((contracts (make-event-contract-registry
                     :inherit-default-contracts nil
                     :isolated t))
         (bus (make-event-bus :contract-registry contracts)))
    (signals invalid-event-handler
      (event-bus-register bus :demo/timeout #'identity :timeout -1))
    (let* ((called nil)
           (zero-effect
             (event-bus-register
              bus :demo/timeout-zero
              (lambda (context)
                (declare (ignore context))
                (setf called t)
                :unexpected)
              :timeout 0)))
      (declare (ignore zero-effect))
      (let ((context (dispatch-event bus
                                     (make-runtime-event :demo/timeout-zero)
                                     :mode :emit)))
        (is (not called))
        (is (= 1 (length (event-context-errors context))))
        (let ((condition
                (getf (first (event-context-errors context)) :condition)))
          (is (typep condition 'event-handler-timeout))
          (is (eq :demo/timeout-zero
                  (event-handler-timeout-event-type condition)))
          (is (zerop (event-handler-timeout-timeout-seconds condition))))))
    (let* ((slow-effect
             (event-bus-register
              bus :demo/timeout-slow
              (lambda (context)
                (declare (ignore context))
                (sleep 0.5)
                :late)
              :timeout 0.02))
           (listener (first (event-bus-listeners bus
                                                 :type :demo/timeout-slow))))
      (declare (ignore slow-effect))
      (is (= 0.02 (event-listener-timeout listener)))
      (let ((context (dispatch-event bus
                                     (make-runtime-event :demo/timeout-slow)
                                     :mode :emit)))
        (is (= 1 (length (event-context-errors context))))
        (let ((condition
                (getf (first (event-context-errors context)) :condition)))
          (is (typep condition 'event-handler-timeout))
          (is (eq listener (event-handler-timeout-listener condition)))
          (is (= 0.02 (event-handler-timeout-timeout-seconds condition))))))
    (let* ((ok-effect
             (event-bus-register
              bus :demo/timeout-fast
              (lambda (context)
                (declare (ignore context))
                :fast)
              :timeout 1)))
      (declare (ignore ok-effect))
      (let ((context (dispatch-event bus
                                     (make-runtime-event :demo/timeout-fast)
                                     :mode :emit)))
        (is (null (event-context-errors context)))
        (is (equal '(:fast) (event-context-results context)))))))

(test r4-event-bus-concurrent-register-and-dispatch
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((contracts (make-event-contract-registry
                           :inherit-default-contracts nil
                           :isolated t))
               (bus (make-event-bus :contract-registry contracts))
               (lock (make-lock :name "r4-bus-count"))
               (call-count 0)
               (error-count 0)
               (threads '()))
          (unwind-protect
               (progn
                 (loop repeat 2
                       do (push
                           (spawn-thread
                            (lambda ()
                              (loop repeat 5
                                    do (event-bus-register
                                        bus :demo/concurrent
                                        (lambda (context)
                                          (declare (ignore context))
                                          (with-lock (lock)
                                            (incf call-count))
                                          :ok)))))
                           threads))
                 (mapc #'join-thread threads)
                 (setf threads nil)
                 (is (= 10 (event-bus-listener-count bus)))
                 (loop repeat 2
                       do (push
                           (spawn-thread
                            (lambda ()
                              (loop repeat 5
                                    do (let ((context
                                               (dispatch-event
                                                bus
                                                (make-runtime-event :demo/concurrent)
                                                :mode :emit)))
                                         (when (event-context-errors context)
                                           (with-lock (lock)
                                             (incf error-count)))))))
                           threads))
                 (mapc #'join-thread threads)
                 (setf threads nil)
                 (is (zerop error-count))
                 (is (= 100 call-count)))
            (dolist (thread threads)
              (ignore-errors (join-thread thread)))
            (dolist (listener (event-bus-listeners bus))
              (ignore-errors (event-bus-unregister bus listener)))))))))

(test r4-service-unregister-dependents-impact-report
  (let ((registry (make-service-registry)))
    (service-registry-register registry :base :value 1)
    (service-registry-register
     registry :required-consumer
     :value :required-consumer
     :auto-activate nil
     :required-dependencies '(:base))
    (service-registry-register
     registry :optional-consumer
     :value :optional-consumer
     :auto-activate nil
     :optional-dependencies '(:base))
    (let ((condition nil))
      (handler-case
          (service-registry-unregister registry :base :check-dependents t)
        (service-has-dependents (signaled) (setf condition signaled)))
      (is (typep condition 'service-has-dependents))
      (is (eq :base (service-has-dependents-service-id condition)))
      (is (= 2 (length (service-has-dependents-dependents condition)))))
    (is (not (null (service-registry-find registry :base))))
    (multiple-value-bind (removed impact)
        (service-registry-unregister registry :base
                                     :check-dependents t :force t)
      (is (eq t removed))
      (is (eq :base (getf impact :service-id)))
      (is (= 2 (getf impact :consumer-count)))
      (is (= 2 (length (getf impact :consumers)))))
    (is (null (service-registry-find registry :base))))
  (let ((registry (make-service-registry)))
    (service-registry-register registry :base :value 1)
    (service-registry-register
     registry :consumer
     :value :consumer
     :auto-activate nil
     :required-dependencies '(:base))
    (multiple-value-bind (removed impact)
        (service-registry-unregister registry :base)
      (is (eq t removed))
      (is (= 1 (getf impact :consumer-count))))
    (multiple-value-bind (removed impact)
        (service-registry-unregister registry :missing)
      (is (null removed))
      (is (null impact)))))

(test r4-plugin-deactivation-blocks-service-resolution-and-event-dispatch
  (let* ((kernel (make-kernel))
         (manager (kernel-plugin-manager kernel))
         (registry (kernel-service-registry kernel))
         (service-id :r4/window-service)
         (event-type :r4/window-event)
         (plugin (make-r4-probe-plugin :r4-window service-id event-type)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (eq :ready (service-registry-resolve registry service-id)))
    (kernel-dispatch-event kernel event-type :data '(:probe 1))
    (is (= 1 (r4-probe-listener-calls plugin)))
    (let ((resolution-error nil)
          (calls-during nil))
      (setf (r4-probe-on-deactivate plugin)
            (lambda (probe-plugin context)
              (declare (ignore context))
              (handler-case
                  (service-registry-resolve registry service-id)
                (service-unavailable (condition)
                  (setf resolution-error condition)))
              (kernel-dispatch-event kernel event-type :data '(:probe 2))
              (setf calls-during (r4-probe-listener-calls probe-plugin))))
      (is (eq plugin (plugin-manager-deactivate manager :r4-window
                                                :timeout 2)))
      (is (typep resolution-error 'service-unavailable))
      (is (eq :unavailable (service-unavailable-state resolution-error)))
      (is (= 1 calls-during))
      (is (not (service-registry-available-p registry service-id)))
      (is (null (service-registry-find registry service-id)))
      (is (= 0 (length (kernel-event-listeners kernel :type event-type))))
      (ignore-errors (kernel-stop kernel)))))

(test r4-plugin-deactivation-failure-restores-service-and-subscription-access
  (let* ((kernel (make-kernel))
         (manager (kernel-plugin-manager kernel))
         (registry (kernel-service-registry kernel))
         (service-id :r4/rollback-service)
         (event-type :r4/rollback-event)
         (plugin (make-r4-probe-plugin :r4-rollback service-id event-type)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (let ((resolution-error nil))
      (setf (r4-probe-on-deactivate plugin)
            (lambda (probe-plugin context)
              (declare (ignore probe-plugin context))
              (handler-case
                  (service-registry-resolve registry service-id)
                (service-unavailable (condition)
                  (setf resolution-error condition)))
              (error "Synthetic deactivation failure.")))
      (signals error
        (plugin-manager-deactivate manager :r4-rollback :timeout 2))
      (is (eq :activated (plugin-state plugin)))
      (is (typep resolution-error 'service-unavailable))
      (is (eq :ready (service-registry-resolve registry service-id)))
      (kernel-dispatch-event kernel event-type :data '(:probe t))
      (is (= 1 (r4-probe-listener-calls plugin))))
    (ignore-errors (kernel-stop kernel))))

(test r4-plugin-deactivation-cancels-active-async-event-handlers
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((kernel (make-kernel))
               (manager (kernel-plugin-manager kernel))
               (started nil)
               (finished nil)
               (handler-fiber nil)
               (plugin
                 (make-instance 'r4-probe-plugin
                                :id :r4-async
                                :version "1.0.0"
                                :on-activate
                                (lambda (plugin context)
                                  (declare (ignore plugin context))
                                  (plugin-listen-event
                                   :r4/async-handler
                                   (lambda (event-context)
                                     (setf started t
                                           handler-fiber (current-fiber))
                                     (loop repeat 1000
                                           until (context-cancelled-p
                                                  (event-context-execution-context
                                                   event-context))
                                           do (sleep 0.005))
                                     (setf finished t)
                                     :done))))))
          (unwind-protect
               (progn
                 (kernel-register-plugin kernel plugin)
                 (kernel-start kernel)
                 (let ((context
                         (kernel-dispatch-event kernel :r4/async-handler
                                                :mode :async)))
                   (loop repeat 200 until started do (sleep 0.005))
                   (is-true started)
                   (is (not (null handler-fiber)))
                   (is (fiber-running-p handler-fiber))
                   (is (eq plugin (plugin-manager-deactivate
                                   manager :r4-async :timeout 2)))
                   (is (fiber-completed-p handler-fiber))
                   (is (not (fiber-running-p handler-fiber)))
                   (is-true finished)
                   (event-context-wait context :timeout 1)))
            (ignore-errors
              (when (member (kernel-state kernel) '(:created :running))
                (kernel-stop kernel)))))))))
