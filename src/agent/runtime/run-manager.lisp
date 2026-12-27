(in-package #:ailh-agent-runtime)

;;; RFC-0007 canonical Run Manager

(defclass run-manager ()
  ((registry :initarg :registry :initform nil
             :reader run-manager-registry)
   (agent-loop :initarg :agent-loop :initform nil
               :reader run-manager-agent-loop)
   (base-context :initarg :context :initform nil
                 :reader run-manager-context)
   (event-kernel :initarg :event-kernel :initform nil
                 :reader run-manager-event-kernel)
   (state-repository :initarg :state-repository
                     :initform nil
                     :reader run-manager-state-repository)
   (event-store :initarg :event-store :initform nil
                :reader run-manager-event-store)
   (persistence-service :initarg :persistence-service :initform nil
                        :reader run-manager-persistence-service)
   (runtime-id :initarg :runtime-id :initform "run-manager"
               :reader run-manager-runtime-id)
   (max-concurrent-runs :initarg :max-concurrent-runs :initform nil
                        :reader run-manager-max-concurrent-runs)
   (runs :initform (make-hash-table :test #'equal)
         :reader %run-manager-runs)
   (run-order :initform '()
              :accessor %run-manager-run-order)
   (shutdown-p :initform nil
               :accessor %run-manager-shutdown-p)
   (lock :initform (make-lock :name "run-manager")
         :reader %run-manager-lock))
  (:documentation "RFC-0007 Run Manager owning canonical Run creation, lookup,
state transitions, cancellation/timeout, and finalization."))

(defun %run-manager-live-value-p (value)
  (and value (not (eq value :shutdown))))

(defun make-run-manager (&key registry agent-loop context event-kernel
                           persistence-service state-repository event-store
                           (runtime-id "run-manager") max-concurrent-runs)
  "Create a validated RUN-MANAGER.

Injected colloborators are used directly; otherwise :AGENT-REGISTRY,
:AGENT-LOOP, and optional persistence collaborators resolve through the
Context-bound Service Registry."
  (when (and registry (not (typep registry 'agent-registry)))
    (error 'agent-definition-invalid
           :reason (format nil "Run manager registry must be an AGENT-REGISTRY, got ~S."
                           registry)))
  (when (and agent-loop (not (typep agent-loop 'agent-loop)))
    (error 'run-manager-unavailable
           :reason (format nil "Run manager loop must be an AGENT-LOOP, got ~S."
                           agent-loop)))
  (when (and persistence-service
             (not (typep persistence-service
                         'ailh-persistence:persistence-service)))
    (error 'run-manager-unavailable
           :reason "Run manager persistence service must be NIL or a PERSISTENCE-SERVICE."))
  (when (and max-concurrent-runs
             (not (and (integerp max-concurrent-runs)
                       (plusp max-concurrent-runs))))
    (error 'run-manager-unavailable
           :reason "Run manager concurrency limit must be NIL or a positive integer."))
  (let* ((effective-repository
           (or state-repository
               (and persistence-service
                    (ailh-persistence:persistence-service-state-repository
                     persistence-service))
               (make-memory-state-repository)))
         (effective-event-store
           (or event-store
               (and persistence-service
                    (ailh-persistence:persistence-service-event-store
                     persistence-service)))))
    (when (and effective-repository (not (typep effective-repository 'state-repository)))
      (error 'run-manager-unavailable
             :reason "Run manager state repository must satisfy STATE-REPOSITORY."))
    (when (and effective-event-store (not (typep effective-event-store 'event-store)))
      (error 'run-manager-unavailable
             :reason "Run manager event store must be NIL or satisfy EVENT-STORE."))
    (make-instance 'run-manager
                   :registry registry
                   :agent-loop agent-loop
                   :context context
                   :event-kernel event-kernel
                   :state-repository effective-repository
                   :event-store effective-event-store
                   :persistence-service persistence-service
                   :runtime-id runtime-id
                   :max-concurrent-runs max-concurrent-runs)))

(defun %run-manager-resolve-service (manager service-id context)
  (let* ((context (or context (run-manager-context manager)))
         (kernel (or (and context (context-kernel context))
                     (run-manager-event-kernel manager)
                     (current-kernel)))
         (service-registry (and kernel (kernel-service-registry kernel))))
    (when service-registry
      (handler-case
          (service-registry-resolve service-registry service-id
                                    :context context)
        (error () nil)))))

(defun %run-manager-registry (manager context)
  (or (run-manager-registry manager)
      (%run-manager-resolve-service manager :agent-registry context)
      (error 'run-manager-unavailable
             :reason "Run Manager could not resolve the :AGENT-REGISTRY service.")))

(defun %run-manager-loop (manager context)
  (or (run-manager-agent-loop manager)
      (%run-manager-resolve-service manager :agent-loop context)
      (error 'run-manager-unavailable
             :reason "Run Manager could not resolve the :AGENT-LOOP service.")))

(defun %run-manager-record-id (run-id)
  (format nil "run:~A" run-id))

(defun %run-manager-run-data (run)
  (list :id (run-id run)
        :agent-id (run-agent-id run)
        :definition-id (run-definition-id run)
        :definition-version (run-definition-version run)
        :definition-snapshot (run-definition-snapshot run)
        :state (run-state run)
        :state-history (run-state-history run)
        :version (run-version run)
        :context-id (and (run-context run)
                         (handler-case (context-id (run-context run))
                           (error () nil)))
        :scope-id (and (run-scope run)
                       (handler-case (scope-id (run-scope run))
                         (error () nil)))
        :limits (run-limits-data (run-limits run))
        :counters (run-counters-data (run-counters run))
        :wait-reason (run-wait-reason run)
        :requested-outcome (run-requested-outcome run)
        :result (run-result-data (run-result run))
        :failure (run-failure run)
        :request (run-request run)
        :metadata (run-metadata run)
        :parent-run-id (run-parent-run-id run)
        :child-run-ids (run-child-run-ids run)
        :session-id (run-session-id run)
        :task-id (run-task-id run)
        :created-at (run-created-at run)
        :started-at (run-started-at run)
        :ended-at (run-ended-at run)
        :runtime-id (run-runtime-id run)))

(defun %run-manager-persist (manager run)
  (let ((repository (run-manager-state-repository manager)))
    (when repository
      (handler-case
          (persist-state repository
                         (make-persistent-record
                          :id (%run-manager-record-id (run-id run))
                          :kind :run
                          :payload (%runtime-copy-data (%run-manager-run-data run))))
        (error () nil)))))

(defun %run-manager-append-event (manager run event-type payload)
  (let ((store (run-manager-event-store manager)))
    (when store
      (handler-case
          (append-event store
                        (make-persistent-event
                         :aggregate-type :run
                         :aggregate-id (run-id run)
                         :event-type event-type
                         :payload (%runtime-copy-data payload)))
        (error () nil)))))

(defun %run-manager-emit (manager run event-type payload context)
  (let* ((context (or context (run-manager-context manager)
                      (run-context run)))
         (kernel (or (and context (context-kernel context))
                     (run-manager-event-kernel manager)
                     (current-kernel))))
    (%run-manager-append-event manager run event-type payload)
    (when kernel
      (handler-case
          (kernel-emit-event kernel event-type
                             :data payload
                             :source :run-manager
                             :correlation-id (run-id run)
                             :causation-id (or (run-parent-run-id run)
                                               (run-id run)))
        (error () nil)))))

(defun %run-manager-find-run (manager run-id)
  (with-lock ((%run-manager-lock manager))
    (gethash run-id (%run-manager-runs manager))))

(defun %run-manager-require-run (manager run-id)
  (or (%run-manager-find-run manager run-id)
      (error 'run-not-found
             :run-id run-id
             :reason (format nil "No Run with id ~S is registered." run-id))))

(defun %run-manager-register-run (manager run)
  (with-lock ((%run-manager-lock manager))
    (setf (gethash (run-id run) (%run-manager-runs manager)) run)
    (setf (%run-manager-run-order manager)
          (append (%run-manager-run-order manager) (list (run-id run)))))
  run)

(defun %run-manager-active-p (run)
  (member (run-state run)
          '(:created :queued :starting :running :waiting :finalizing)
          :test #'eq))

(defun %run-manager-active-runs (manager)
  (with-lock ((%run-manager-lock manager))
    (loop for id in (%run-manager-run-order manager)
          for run = (gethash id (%run-manager-runs manager))
          when (and run (%run-manager-active-p run))
            collect run)))

(defun %run-manager-concurrency-active-p (run)
  (member (run-state run) '(:starting :running :waiting) :test #'eq))

(defun %run-manager-concurrency-active-count (manager)
  (with-lock ((%run-manager-lock manager))
    (loop for id in (%run-manager-run-order manager)
          for run = (gethash id (%run-manager-runs manager))
          when (and run (%run-manager-concurrency-active-p run))
            count run)))

(defun %ensure-run-transition (run new-state &key reason)
  (transition-run-state run new-state :reason reason))

(defun %run-limits-from-policy (policy)
  (let ((data (cond
                ((null policy) nil)
                ((typep policy 'run-limits) (run-limits-data policy))
                ((listp policy)
                 (let ((copy (copy-list policy)))
                   (when (getf copy :max-tool-calls)
                     (setf (getf copy :max-tool-invocations)
                           (getf copy :max-tool-calls)))
                   copy))
                (t nil))))
    (when data
      (let ((result nil))
        (dolist (key '(:max-steps :max-model-invocations :max-tool-invocations
                       :max-tokens :max-cost :max-output-bytes :max-child-runs
                       :timeout :deadline :policy))
          (when (getf data key)
            (setf (getf result key) (getf data key))))
        result))))

(defun %effective-run-limits (definition request)
  (let* ((execution-policy (agent-definition-execution-policy definition))
         (model-policy (agent-definition-model-policy definition))
         (profile-policy (getf request :profile-limits))
         (policy-limits (or (getf request :policy-limits)
                            (getf request :limits)))
         (merged (merge-run-limits
                  (%run-limits-from-policy execution-policy)
                  (%run-limits-from-policy model-policy)
                  (%run-limits-from-policy profile-policy)
                  (%run-limits-from-policy policy-limits)
                  (when (getf request :timeout)
                    (list :timeout (getf request :timeout))))))
    merged))

(defun %allocate-run-resources (manager run-id request context)
  (let* ((base-context (or context
                           (getf request :context)
                           (run-manager-context manager)))
         (base-token (and base-context
                          (ailh-kernel:context-cancellation-token base-context)))
         (token (or (getf request :cancellation-token)
                    (make-cancellation-token :parent base-token)))
         (run-context (if base-context
                          (make-context :parent base-context
                                        :cancellation-token token
                                        :runtime-id (run-manager-runtime-id manager))
                          (make-context :cancellation-token token
                                        :runtime-id (run-manager-runtime-id manager))))
         (scope (make-scope :name (format nil "run-~A" run-id)
                            :context run-context
                            :dispose-context-p t)))
    (setf (ailh-kernel:scope-cancellation-token scope) token)
    (values run-context scope token)))

(defmethod run-manager-create-run ((manager run-manager) request &optional context)
  (unless (listp request)
    (error 'run-error
           :reason "Run creation request must be a property list."))
  (let* ((registry (%run-manager-registry manager context))
         (agent-id (or (getf request :agent-id)
                       (getf request :definition-id)))
         (version (or (getf request :version)
                      (getf request :definition-version)))
         (definition (get-agent-definition registry agent-id
                                           :version version :context context))
         (definition (progn (validate-agent-definition registry definition context)
                            definition))
         (run-id (or (getf request :id)
                     (format nil "run-~A" (gensym "R-"))))
         (limits (%effective-run-limits definition request))
         (metadata (copy-list (getf request :metadata)))
         (parent-run-id (getf request :parent-run-id))
         (child-run-ids (copy-list (getf request :child-run-ids))))
    (multiple-value-bind (run-context scope token)
        (%allocate-run-resources manager run-id request context)
      (declare (ignore token))
      (let ((run (make-run
                  :id run-id
                  :agent-id agent-id
                  :definition-id (agent-definition-id definition)
                  :definition-version (agent-definition-version definition)
                  :definition-snapshot (agent-definition-data definition)
                  :context run-context
                  :scope scope
                  :cancellation-token
                  (ailh-kernel:context-cancellation-token run-context)
                  :limits limits
                  :counters (make-run-counters)
                  :request (copy-list request)
                  :metadata metadata
                  :parent-run-id parent-run-id
                  :child-run-ids child-run-ids
                  :session-id (getf request :session-id)
                  :task-id (getf request :task-id)
                  :created-at (platform-now)
                  :runtime-id (run-manager-runtime-id manager))))
        (when parent-run-id
          (let ((parent (%run-manager-find-run manager parent-run-id)))
            (when parent
              (setf (run-child-run-ids parent)
                    (append (run-child-run-ids parent) (list run-id)))
              (run-counters-increment (run-counters parent) :child-runs))))
        (%run-manager-register-run manager run)
        (%run-manager-persist manager run)
        (%run-manager-emit manager run :run/created
                           (list :run-id run-id
                                 :agent-id agent-id
                                 :definition-id (run-definition-id run)
                                 :definition-version (run-definition-version run)
                                 :limits (run-limits-data limits)
                                 :state (run-state run)
                                 :context-id (ailh-kernel:context-id run-context)
                                 :scope-id (ailh-kernel:scope-id scope)
                                 :session-id (run-session-id run)
                                 :task-id (run-task-id run)
                                 :parent-run-id parent-run-id)
                           context)
        run))))

(defmethod run-manager-get-run ((manager run-manager) run-id &optional context)
  (declare (ignore context))
  (%run-manager-require-run manager run-id))

(defmethod run-manager-list-runs ((manager run-manager)
                                  &key states agent-id session-id task-id
                                    limit context)
  (declare (ignore context))
  (let* ((state-list (cond
                       ((null states) nil)
                       ((listp states) states)
                       (t (list states))))
         (runs (with-lock ((%run-manager-lock manager))
                 (loop for id in (%run-manager-run-order manager)
                       for run = (gethash id (%run-manager-runs manager))
                       when run collect run))))
    (labels ((matches (run)
               (and (or (null state-list)
                        (member (run-state run) state-list :test #'eq))
                    (or (null agent-id) (equal agent-id (run-agent-id run)))
                    (or (null session-id) (equal session-id (run-session-id run)))
                    (or (null task-id) (equal task-id (run-task-id run))))))
      (let ((filtered (remove-if-not #'matches runs)))
        (if (and limit (integerp limit) (>= limit 0))
            (subseq filtered 0 (min limit (length filtered)))
            filtered)))))

(defmethod run-manager-queue-run ((manager run-manager) run-id &optional context)
  (let ((run (%run-manager-require-run manager run-id)))
    (when (eq (run-state run) :queued)
      (return-from run-manager-queue-run run))
    (unless (eq (run-state run) :created)
      (error 'invalid-run-transition
             :run-id run-id :from (run-state run) :to :queued
             :reason "Run must be :CREATED to queue."))
    (%ensure-run-transition run :queued :reason "queued")
    (%run-manager-persist manager run)
    (%run-manager-emit manager run :run/queued
                       (list :run-id run-id
                             :queue-position
                             (position run-id (%run-manager-run-order manager)
                                       :test #'equal))
                       context)
    run))

(defun %run-deadline-exceeded-p (run)
  (let* ((limits (run-limits run))
         (timeout (and limits (run-limits-timeout limits)))
         (deadline (and limits (run-limits-deadline limits)))
         (started (or (run-started-at run) (run-created-at run)))
         (now (platform-now)))
    (or (and timeout started (>= (- now started) timeout))
        (and deadline (>= now deadline)))))

(defun %run-manager-check-limits (manager run)
  (declare (ignore manager))
  (let* ((counters (run-counters run))
         (limits (run-limits run)))
    (flet ((check (limit-key counter-value requested-p)
             (let ((max-value (and limits
                                   (ecase limit-key
                                     (:max-steps (run-limits-max-steps limits))
                                     (:max-model-invocations
                                      (run-limits-max-model-invocations limits))
                                     (:max-tool-invocations
                                      (run-limits-max-tool-invocations limits))
                                     (:max-tokens (run-limits-max-tokens limits))
                                     (:max-cost (run-limits-max-cost limits))
                                     (:max-output-bytes
                                      (run-limits-max-output-bytes limits))))))
               (when (and max-value (>= counter-value max-value) requested-p)
                 (error 'run-limit-exceeded
                        :run-id (run-id run)
                        :limit limit-key
                        :used counter-value
                        :requested (+ counter-value 1)
                        :reason (format nil "Run ~A limit ~S exceeded." (run-id run)
                                        limit-key))))))
      (check :max-steps (run-counters-steps counters) t)
      (check :max-model-invocations (run-counters-model-invocations counters) nil)
      (check :max-tool-invocations (run-counters-tool-invocations counters) nil)
      (check :max-tokens (run-counters-tokens counters) nil)
      (check :max-cost (run-counters-cost counters) nil)
      (check :max-output-bytes (run-counters-output-bytes counters) nil))))

(defun %run-manager-step-id (sequence)
  (format nil "step-~D" sequence))

(defun %run-loop-result-outcome (result)
  (cond
    ((null result) :completed)
    ((keywordp result) result)
    ((and (listp result) (getf result :outcome))
     (getf result :outcome))
    (t :completed)))

(defun %run-loop-result-wait-reason (result)
  (cond
    ((and (listp result) (getf result :wait-reason))
     (getf result :wait-reason))
    ((and (listp result) (getf result :reason))
     (getf result :reason))
    (t :waiting)))

(defun %run-manager-finalize (manager run outcome result &key reason error loop context)
  "Finalize RUN atomically under Run Manager authority and return a RUN-RESULT."
  (let ((existing (run-result run)))
    (when (run-terminal-state-p (run-state run))
      (if (and existing (eq outcome (run-result-outcome existing)))
          (return-from %run-manager-finalize existing)
          (error 'run-already-finalized
                 :run-id (run-id run)
                 :existing-outcome (run-state run)
                 :requested-outcome outcome
                 :reason (or reason "duplicate finalization with mismatched outcome"))))
    (unless (run-terminal-state-p outcome)
      (error 'run-error
             :run-id (run-id run)
             :reason (format nil "Finalization requires a terminal outcome, got ~S."
                             outcome)))
    (setf (run-requested-outcome run) outcome)
    (let ((current (run-state run)))
      (unless (eq current :finalizing)
        (if (run-transition-allowed-p current :finalizing)
            (progn
              (%ensure-run-transition run :finalizing
                                      :reason (or reason "finalizing"))
              (%run-manager-emit manager run :run/finalizing
                                 (list :run-id (run-id run)
                                       :requested-outcome outcome)
                                 context))
            (if (run-transition-allowed-p current outcome)
                (%ensure-run-transition run outcome :reason reason)
                (error 'invalid-run-transition
                       :run-id (run-id run) :from current :to outcome
                       :reason (or reason "finalization transition is not allowed"))))))
    (unwind-protect
         (progn
           ;; Propagate cancellation to child Runs before releasing resources.
           (dolist (child-id (copy-list (run-child-run-ids run)))
             (handler-case
                 (run-manager-cancel-run manager child-id
                                         :reason (or reason "parent run finalized")
                                         :context context)
               (error () nil)))
           ;; Run Scope owns context/resources and cancellation propagation.
           (let ((scope (run-scope run)))
             (when (and scope (not (scope-disposed-p scope)))
               (when (member outcome '(:cancelled :timed-out :failed))
                 (handler-case (scope-cancel scope (or reason "Run terminated"))
                   (error () nil)))
               (handler-case
                   (scope-dispose scope :signal-errors nil)
                 (error () nil))))
           (let ((run-result
                   (make-run-result
                    :run-id (run-id run)
                    :outcome outcome
                    :value (if (and (listp result) (getf result :value))
                               (getf result :value)
                               result)
                    :reason reason
                    :error (or error (and (listp result) (getf result :error)))
                    :metadata (list :agent-id (run-agent-id run)
                                    :definition-id (run-definition-id run)
                                    :definition-version (run-definition-version run)
                                    :counters (run-counters-data (run-counters run))
                                    :state-history (run-state-history run)
                                    :session-id (run-session-id run)
                                    :task-id (run-task-id run))
                    :created-at (platform-now))))
             (setf (run-result run) run-result
                   (run-failure run) (or error
                                                (and (listp result)
                                                     (getf result :error)))
                   (run-ended-at run) (platform-now)
                   (run-requested-outcome run) outcome)
             (when (eq outcome :failed)
               (unless (getf result :reason)
                 (setf (run-wait-reason run) nil)))
             (unless (eq (run-state run) outcome)
               (if (run-transition-allowed-p (run-state run) outcome)
                   (%ensure-run-transition run outcome :reason reason)
                   ;; Some terminal states may already be reached directly.
                   (setf (run-state run) outcome
                         (run-state-history run)
                         (append (run-state-history run) (list outcome))
                         (run-version run)
                         (1+ (run-version run)))))
             (let ((event-type (ecase outcome
                                 (:completed :run/completed)
                                 (:failed :run/failed)
                                 (:cancelled :run/cancelled)
                                 (:timed-out :run/timed-out))))
               (%run-manager-persist manager run)
               (%run-manager-emit
                manager run event-type
                (append (list :run-id (run-id run)
                              :state outcome
                              :outcome outcome
                              :agent-id (run-agent-id run)
                              :definition-id (run-definition-id run)
                              :definition-version (run-definition-version run)
                              :reason reason
                              :result-reference (run-id run)
                              :deadline (and (run-limits run)
                                             (run-limits-deadline (run-limits run)))
                              :error-code (and error :run-loop-error)
                              :error-class (and error (type-of error)))
                        (when (listp result)
                          (list :result (getf result :value))))
                context))
             run-result))
      (when loop
        (handler-case
            (agent-loop-finalize loop run outcome result)
          (error () nil)))
      (setf (run-loop-state run) nil)
      ;; Ensure terminal run is not considered active and cleanup failures cannot
      ;; reopen terminal state.
      (setf (run-state run) outcome))))

(defun %run-manager-execute-loop (manager run loop context)
  (let ((sequence (length (run-steps run))))
    (loop
      (when (%run-manager-shutdown-p manager)
        (return-from %run-manager-execute-loop
          (%run-manager-finalize manager run :cancelled nil
                                 :reason "Run Manager shut down" :loop loop
                                 :context context)))
      (when (cancellation-token-cancelled-p (run-cancellation-token run))
        (return-from %run-manager-execute-loop
          (%run-manager-finalize manager run :cancelled nil
                                 :reason (or (cancellation-token-reason
                                              (run-cancellation-token run))
                                             "cancelled")
                                 :loop loop :context context)))
      (when (%run-deadline-exceeded-p run)
        (let ((result (%run-manager-finalize manager run :timed-out nil
                                             :reason "Run deadline exceeded"
                                             :loop loop :context context)))
          (declare (ignore result))
          (error 'run-timed-out
                 :run-id (run-id run)
                 :deadline (and (run-limits run)
                                (run-limits-deadline (run-limits run)))
                 :reason "Run deadline exceeded")))
      (handler-case
          (%run-manager-check-limits manager run)
        (run-limit-exceeded (condition)
          (%run-manager-finalize manager run :failed
                                 (list :outcome :failed
                                       :reason :limit-exceeded
                                       :error condition)
                                 :reason (format nil "~A" condition)
                                 :error condition :loop loop :context context)
          (error condition)))
      (let* ((step-id (%run-manager-step-id sequence))
             (started-at (platform-now)))
        (%run-manager-emit manager run :run/step-started
                           (list :run-id (run-id run)
                                 :step-id step-id
                                 :kind :loop-step
                                 :sequence sequence)
                           context)
        (let* ((result (handler-case (agent-loop-step loop run)
                         (error (condition)
                           (%run-manager-finalize
                            manager run :failed
                            (list :outcome :failed :error condition
                                  :reason (format nil "~A" condition))
                            :reason (format nil "Agent Loop failed: ~A" condition)
                            :error condition :loop loop :context context)
                           (error 'run-loop-error
                                  :run-id (run-id run)
                                  :reason (format nil "Agent Loop failed: ~A" condition)
                                  :cause condition))))
               (decision (handler-case (agent-loop-continue-p loop run step-id result)
                           (error (condition)
                             (error 'run-loop-error
                                    :run-id (run-id run)
                                    :reason (format nil "Agent Loop continuation failed: ~A" condition)
                                    :cause condition))))
               (outcome (if (or (eq decision t) (eq decision :continue))
                            :continue
                            (or decision (%run-loop-result-outcome result)))))
          (run-counters-increment (run-counters run) :steps)
          (setf (run-steps run)
                (append (run-steps run)
                        (list (make-instance 'run-step-record
                                             :step-id step-id :sequence sequence
                                             :kind :loop-step :status :completed
                                             :started-at started-at
                                             :completed-at (platform-now)
                                             :usage (and (listp result)
                                                         (getf result :usage))))))
          (setf sequence (1+ sequence))
          (when (and (listp result) (getf result :usage))
            (let ((usage (getf result :usage)))
              (when (getf usage :tokens)
                (run-counters-increment (run-counters run) :tokens
                                        (getf usage :tokens)))
              (when (getf usage :model-invocations)
                (run-counters-increment (run-counters run) :model-invocations
                                        (getf usage :model-invocations)))
              (when (getf usage :tool-invocations)
                (run-counters-increment (run-counters run) :tool-invocations
                                        (getf usage :tool-invocations)))))
          (%run-manager-emit manager run :run/step-completed
                             (list :run-id (run-id run)
                                   :step-id step-id
                                   :status :completed
                                   :usage (and (listp result)
                                               (getf result :usage)))
                             context)
          (case outcome
            (:continue nil)
            (:waiting
             (let ((reason (%run-loop-result-wait-reason result)))
               (%ensure-run-transition run :waiting :reason reason)
               (%run-manager-persist manager run)
               (%run-manager-emit manager run :run/waiting
                                  (list :run-id (run-id run)
                                        :wait-reason reason)
                                  context)
               (return-from %run-manager-execute-loop run)))
            (:handoff
             (let ((reason :handoff))
               (%ensure-run-transition run :waiting :reason reason)
               (%run-manager-persist manager run)
               (%run-manager-emit manager run :run/waiting
                                  (list :run-id (run-id run)
                                        :wait-reason reason)
                                  context)
               (return-from %run-manager-execute-loop run)))
            (:completed
             (return-from %run-manager-execute-loop
               (%run-manager-finalize manager run :completed result
                                      :reason "completed" :loop loop
                                      :context context)))
            (:failed
             (return-from %run-manager-execute-loop
               (%run-manager-finalize manager run :failed result
                                      :reason (or (and (listp result)
                                                       (princ-to-string
                                                        (getf result :reason)))
                                                  "failed")
                                      :error (and (listp result)
                                                  (getf result :error))
                                      :loop loop :context context)))
            (:cancelled
             (return-from %run-manager-execute-loop
               (%run-manager-finalize manager run :cancelled result
                                      :reason "cancelled" :loop loop
                                      :context context)))
            (:timed-out
             (return-from %run-manager-execute-loop
               (%run-manager-finalize manager run :timed-out result
                                      :reason "timed out" :loop loop
                                      :context context)))
            (otherwise
             (error 'run-loop-error
                    :run-id (run-id run)
                    :reason (format nil "Unknown Agent Loop continuation decision ~S."
                                    decision)))))))))

(defmethod run-manager-start-run ((manager run-manager) run-id &optional context)
  (let* ((run (%run-manager-require-run manager run-id))
         (state (run-state run)))
    (unless (eq state :queued)
      (error 'invalid-run-transition
             :run-id run-id :from state :to :running
             :reason "Run must be :QUEUED before starting."))
    (let ((max-concurrent (run-manager-max-concurrent-runs manager)))
      (when (and max-concurrent
                 (>= (%run-manager-concurrency-active-count manager)
                     max-concurrent))
        (let ((condition (make-condition 'run-limit-exceeded
                                         :run-id run-id
                                         :limit :max-concurrent-runs
                                         :used (%run-manager-concurrency-active-count manager)
                                         :requested (1+ max-concurrent)
                                         :reason "Run concurrency limit exceeded.")))
          (%run-manager-finalize manager run :failed
                                 (list :outcome :failed
                                       :reason :limit-exceeded
                                       :error condition)
                                 :reason "Run concurrency limit exceeded."
                                 :error condition :context context)
          (error condition))))
    (let ((loop (%run-manager-loop manager context)))
      (%ensure-run-transition run :starting :reason "starting")
      (setf (run-started-at run) (platform-now))
      (%run-manager-persist manager run)
      (let ((context-id (and (run-context run)
                             (ailh-kernel:context-id (run-context run))))
            (scope-id (and (run-scope run)
                           (ailh-kernel:scope-id (run-scope run)))))
        (%run-manager-emit manager run :run/started
                           (list :run-id run-id
                                 :context-id context-id
                                 :scope-id scope-id
                                 :agent-id (run-agent-id run)
                                 :loop-type (type-of loop))
                           context))
      (handler-case
          (progn
            (setf (run-loop-state run) (agent-loop-initialize loop run))
            (%ensure-run-transition run :running :reason "running")
            (%run-manager-persist manager run)
            (%run-manager-execute-loop manager run loop context))
        (run-loop-error (condition)
          (unless (run-terminal-state-p (run-state run))
            (%run-manager-finalize manager run :failed
                                   (list :outcome :failed :error condition)
                                   :reason (format nil "~A" condition)
                                   :error condition :loop loop :context context))
          (error condition))
        (run-timed-out (condition)
          (error condition))
        (run-limit-exceeded (condition)
          (error condition))
        (error (condition)
          (if (run-terminal-state-p (run-state run))
              (error condition)
              (progn
                (%run-manager-finalize manager run :failed
                                       (list :outcome :failed :error condition
                                             :reason (format nil "~A" condition))
                                       :reason (format nil "~A" condition)
                                       :error condition :loop loop :context context)
                (error 'run-loop-error
                       :run-id run-id
                       :reason (format nil "Run execution failed: ~A" condition)
                       :cause condition)))))
      run)))

(defmethod run-manager-suspend-run ((manager run-manager) run-id
                                    &key reason context)
  (let ((run (%run-manager-require-run manager run-id)))
    (unless (eq (run-state run) :running)
      (error 'invalid-run-transition
             :run-id run-id :from (run-state run) :to :waiting
             :reason "Only a :RUNNING Run can be suspended."))
    (let ((effective-reason (or reason :operator-suspended)))
      (%ensure-run-transition run :waiting :reason effective-reason)
      (%run-manager-persist manager run)
      (%run-manager-emit manager run :run/waiting
                         (list :run-id run-id
                               :wait-reason effective-reason)
                         context)
      run)))

(defmethod run-manager-resume-run ((manager run-manager) run-id &optional context)
  (let ((run (%run-manager-require-run manager run-id)))
    (unless (eq (run-state run) :waiting)
      (error 'invalid-run-transition
             :run-id run-id :from (run-state run) :to :running
             :reason "Only a :WAITING Run can be resumed."))
    (let ((previous-wait-reason (run-wait-reason run)))
      (%ensure-run-transition run :running :reason "resumed")
      (%run-manager-persist manager run)
      (%run-manager-emit manager run :run/resumed
                         (list :run-id run-id
                               :previous-wait-reason previous-wait-reason)
                         context)
      (let ((loop (handler-case (%run-manager-loop manager context)
                    (error () nil))))
        (if loop
            (handler-case
                (%run-manager-execute-loop manager run loop context)
              (run-timed-out (condition) (error condition))
              (run-limit-exceeded (condition) (error condition))
              (error (condition)
                (if (run-terminal-state-p (run-state run))
                    (error condition)
                    (progn
                      (%run-manager-finalize
                       manager run :failed
                       (list :outcome :failed :error condition
                             :reason (format nil "~A" condition))
                       :reason (format nil "~A" condition)
                       :error condition :loop loop :context context)
                      (error 'run-loop-error
                             :run-id run-id
                             :reason (format nil "Run resume failed: ~A" condition)
                             :cause condition)))))
            run)))))

(defmethod run-manager-cancel-run ((manager run-manager) run-id
                                   &key reason context)
  (let ((run (%run-manager-require-run manager run-id)))
    (when (run-terminal-state-p (run-state run))
      (return-from run-manager-cancel-run run))
    (let* ((reason-text (or reason "Run cancelled"))
           (reason-string (if (stringp reason-text)
                              reason-text
                              (princ-to-string reason-text)))
           (token (run-cancellation-token run)))
      (when token
        (handler-case (cancel-cancellation-token token reason-string)
          (error () nil)))
      (let ((scope (run-scope run)))
        (when (and scope (not (scope-disposed-p scope)))
          (handler-case (scope-cancel scope reason-string)
            (error () nil))))
      ;; Propagate cancellation to child Runs.
      (dolist (child-id (copy-list (run-child-run-ids run)))
        (handler-case
            (run-manager-cancel-run manager child-id
                                    :reason reason-string :context context)
          (error () nil)))
      (let ((loop (or (and (typep (run-loop-state run) 'agent-loop)
                           (run-loop-state run))
                      (handler-case (%run-manager-loop manager context)
                        (error () nil)))))
        (when loop
          (handler-case
              (agent-loop-cancel loop run (make-condition 'run-cancelled
                                                          :run-id run-id
                                                          :reason reason-string))
            (error () nil))))
      (let ((state (run-state run)))
        (cond
          ((member state '(:created :queued))
           (%run-manager-finalize manager run :cancelled nil
                                  :reason reason-string :context context)
           (%run-manager-require-run manager run-id))
          ((eq state :finalizing)
           (%run-manager-finalize manager run :cancelled nil
                                  :reason reason-string :context context)
           (%run-manager-require-run manager run-id))
          ((run-transition-allowed-p state :finalizing)
           (%run-manager-finalize manager run :cancelled nil
                                  :reason reason-string :context context)
           (%run-manager-require-run manager run-id))
          (t
           (%run-manager-finalize manager run :cancelled nil
                                  :reason reason-string :context context)
           (%run-manager-require-run manager run-id)))))))

(defmethod run-manager-finalize-run ((manager run-manager) run-id outcome result
                                     &key reason context)
  (let* ((run (%run-manager-require-run manager run-id))
         (loop (handler-case (%run-manager-loop manager context)
                 (error () nil))))
    (if (run-terminal-state-p (run-state run))
        (let ((existing (run-result run)))
          (if (and existing (eq outcome (run-result-outcome existing)))
              existing
              (error 'run-already-finalized
                     :run-id run-id
                     :existing-outcome (run-state run)
                     :requested-outcome outcome
                     :reason "Run already finalized with different outcome.")))
        (%run-manager-finalize manager run outcome result
                               :reason reason :loop loop :context context))))

(defmethod run-manager-run-status ((manager run-manager) run-id &optional context)
  (declare (ignore context))
  (run-state (%run-manager-require-run manager run-id)))

(defmethod run-manager-run-result ((manager run-manager) run-id &optional context)
  (declare (ignore context))
  (run-result (%run-manager-require-run manager run-id)))

(defmethod run-manager-await-run ((manager run-manager) run-id
                                  &key timeout context)
  (declare (ignore context))
  (let* ((run (%run-manager-require-run manager run-id))
         (deadline (and timeout (+ (platform-now) timeout))))
    (loop
      (when (run-terminal-state-p (run-state run))
        (return-from run-manager-await-run (run-result run)))
      (when (and deadline (>= (platform-now) deadline))
        (error 'run-timed-out
               :run-id run-id
               :deadline deadline
               :reason "Timed out waiting for Run termination."))
      (platform-sleep 0.01))))

(defmethod run-manager-health ((manager run-manager) &optional context)
  (declare (ignore context))
  (if (or (%run-manager-shutdown-p manager)
          (null (or (run-manager-registry manager)
                    (%run-manager-resolve-service manager :agent-registry nil))))
      :degraded
      :healthy))

(defmethod run-manager-shutdown ((manager run-manager) &key timeout context)
  (declare (ignore timeout))
  (setf (%run-manager-shutdown-p manager) t)
  (dolist (run (%run-manager-active-runs manager))
    (handler-case
        (run-manager-cancel-run manager (run-id run)
                                :reason "Run Manager shutdown" :context context)
      (error () nil)))
  manager)
