(in-package #:ailh-persistence)

;;; Recovery policy

(defparameter +recovery-decisions+
  '(:resume :replay :reconcile :retry :cancel :manual :abort))

(defun %default-policy-settings ()
  (list
   :agent-run
   (list :on-crash :checkpoint-resume
         :on-unknown-outcome :reconcile
         :on-incompatible-definition :manual)
   :task
   (list :on-crash :requeue-if-unstarted
         :on-running :reconcile
         :on-max-retries :manual)
   :workflow
   (list :on-crash :resume-from-checkpoint
         :on-unknown-step :reconcile)
   :approval
   (list :on-pending :manual)
   :external-execution
   (list :on-unknown-outcome :indeterminate
         :on-timeout :query-backend
         :on-unavailable-backend :manual)))

(defclass recovery-policy ()
  ((settings :initarg :settings :reader %recovery-policy-settings))
  (:documentation "Conservative recovery policy mapping crash/unknown-outcome states to recovery actions."))

(defun %merge-policy-section (defaults override)
  (let ((result (copy-list defaults)))
    (loop for (key value) on override by #'cddr
          do (setf (getf result key) value))
    result))

(defun make-recovery-policy (&key
                               agent-run
                               task
                               workflow
                               approval
                               external-execution
                               settings)
  "Create a RECOVERY-POLICY, optionally overriding section plists."
  (let* ((base (or settings (%default-policy-settings)))
         (merged
           (list :agent-run (if agent-run
                                (%merge-policy-section
                                 (getf base :agent-run) agent-run)
                                (copy-list (getf base :agent-run)))
                 :task (if task
                           (%merge-policy-section (getf base :task) task)
                           (copy-list (getf base :task)))
                 :workflow (if workflow
                               (%merge-policy-section
                                (getf base :workflow) workflow)
                               (copy-list (getf base :workflow)))
                 :approval (if approval
                               (%merge-policy-section
                                (getf base :approval) approval)
                               (copy-list (getf base :approval)))
                 :external-execution
                 (if external-execution
                     (%merge-policy-section
                      (getf base :external-execution) external-execution)
                     (copy-list (getf base :external-execution))))))
    (make-instance 'recovery-policy :settings merged)))

(defun default-recovery-policy ()
  "Return a fresh default conservative recovery policy."
  (make-recovery-policy))

(defun recovery-policy-value (policy section key &optional default)
  "Return KEY from SECTION of POLICY, or DEFAULT."
  (check-type policy recovery-policy)
  (let ((section-data (getf (%recovery-policy-settings policy) section)))
    (if section-data (getf section-data key default) default)))

;;; Candidates and results

(defclass recovery-candidate ()
  ((kind :initarg :kind :reader recovery-candidate-kind)
   (id :initarg :id :reader recovery-candidate-id)
   (session-id :initarg :session-id :initform nil :reader recovery-candidate-session-id)
   (status :initarg :status :initform :incomplete :accessor recovery-candidate-status)
   (decision :initarg :decision :initform nil :accessor recovery-candidate-decision)
   (reason :initarg :reason :initform nil :accessor recovery-candidate-reason)
   (checkpoint-id :initarg :checkpoint-id :initform nil
                  :accessor recovery-candidate-checkpoint-id)
   (event-position :initarg :event-position :initform nil
                   :reader recovery-candidate-event-position)
   (metadata :initarg :metadata :initform nil
             :accessor recovery-candidate-metadata)
   (data :initarg :data :initform nil :accessor recovery-candidate-data))
  (:documentation "One unfinished unit of work discovered by recovery scanning."))

(defmethod initialize-instance :after ((candidate recovery-candidate) &key)
  (unless (member (recovery-candidate-kind candidate)
                  '(:agent-run :task :workflow :approval) :test #'eq)
    (%persistent-error 'recovery-error
                       (format nil "Invalid recovery candidate kind ~S."
                               (recovery-candidate-kind candidate))))
  (unless (%valid-id-p (recovery-candidate-id candidate))
    (%persistent-error 'recovery-error
                       "Recovery candidate id must be a non-empty id."))
  (when (recovery-candidate-session-id candidate)
    (unless (%valid-id-p (recovery-candidate-session-id candidate))
      (%persistent-error 'recovery-error
                         "Recovery candidate session-id must be NIL or a valid id.")))
  (when (recovery-candidate-decision candidate)
    (unless (member (recovery-candidate-decision candidate)
                    +recovery-decisions+ :test #'eq)
      (%persistent-error 'recovery-error
                         (format nil "Invalid recovery decision ~S."
                                 (recovery-candidate-decision candidate)))))
  (unless (or (null (recovery-candidate-metadata candidate))
              (%proper-plist-p (recovery-candidate-metadata candidate)))
    (%persistent-error 'recovery-error
                       "Recovery candidate metadata must be NIL or a property list."))
  (setf (slot-value candidate 'metadata)
        (copy-tree (recovery-candidate-metadata candidate))
        (slot-value candidate 'data)
        (copy-tree (recovery-candidate-data candidate))))

(defun make-recovery-candidate (&key kind id session-id (status :incomplete)
                                     decision reason checkpoint-id event-position
                                     metadata data)
  "Create a validated RECOVERY-CANDIDATE."
  (make-instance 'recovery-candidate
                 :kind kind :id id :session-id session-id :status status
                 :decision decision :reason reason
                 :checkpoint-id checkpoint-id :event-position event-position
                 :metadata metadata :data data))

(defclass recovery-result ()
  ((kind :initarg :kind :reader recovery-result-kind)
   (id :initarg :id :reader recovery-result-id)
   (session-id :initarg :session-id :initform nil :reader recovery-result-session-id)
   (decision :initarg :decision :reader recovery-result-decision)
   (status :initarg :status :reader recovery-result-status)
   (reason :initarg :reason :initform nil :reader recovery-result-reason)
   (checkpoint-id :initarg :checkpoint-id :initform nil
                  :reader recovery-result-checkpoint-id)
   (metadata :initarg :metadata :initform nil
             :accessor recovery-result-metadata)
   (data :initarg :data :initform nil :accessor recovery-result-data))
  (:documentation "Result of recovering or classifying one recovery candidate."))

(defmethod initialize-instance :after ((result recovery-result) &key)
  (unless (member (recovery-result-kind result)
                  '(:agent-run :task :workflow :approval :external-execution)
                  :test #'eq)
    (%persistent-error 'recovery-error
                       (format nil "Invalid recovery result kind ~S."
                               (recovery-result-kind result))))
  (unless (member (recovery-result-status result)
                  '(:recovered :validated :ready-to-retry :ready-to-replay
                    :requires-reconciliation :manual :blocked :not-found)
                  :test #'eq)
    (%persistent-error 'recovery-error
                       (format nil "Invalid recovery result status ~S."
                               (recovery-result-status result))))
  (setf (slot-value result 'metadata)
        (copy-tree (recovery-result-metadata result))
        (slot-value result 'data)
        (copy-tree (recovery-result-data result))))

(defun make-recovery-result (&key kind id session-id decision status reason
                                   checkpoint-id metadata data)
  "Create a validated RECOVERY-RESULT."
  (make-instance 'recovery-result
                 :kind kind :id id :session-id session-id :decision decision
                 :status status :reason reason :checkpoint-id checkpoint-id
                 :metadata metadata :data data))

;;; Recovery manager

(defclass recovery-manager ()
  ((runtime-id :initarg :runtime-id :reader recovery-manager-runtime-id)
   (owner :initarg :owner :initarg :owner :reader %recovery-manager-owner)
   (session-backend :initarg :session-backend :initform nil
                    :reader recovery-manager-session-backend)
   (event-store :initarg :event-store :initform nil
                :reader recovery-manager-event-store)
   (state-repository :initarg :state-repository :initform nil
                     :reader recovery-manager-state-repository)
   (checkpoint-store :initarg :checkpoint-store :initform nil
                     :reader recovery-manager-checkpoint-store)
   (definition-store :initarg :definition-store :initform nil
                     :reader recovery-manager-definition-store)
   (reconciliation-service :initarg :reconciliation-service :initform nil
                           :reader recovery-manager-reconciliation-service)
   (runtime-lease-store :initarg :runtime-lease-store :initform nil
                        :reader recovery-manager-runtime-lease-store)
   (recovery-policy :initarg :recovery-policy
                    :initform (make-recovery-policy)
                    :reader recovery-manager-recovery-policy)
   (lease-seconds :initarg :lease-seconds :initform 30
                  :reader %recovery-manager-lease-seconds)
   (runtime-epoch :initform nil :accessor %recovery-runtime-epoch)
   (lease :initform nil :accessor %recovery-lease)
   (state :initform :created :accessor %recovery-state)
   (attempts :initform '() :accessor %recovery-attempts)
   (last-report :initform nil :accessor %recovery-last-report)
   (lock :initform (%thread-lock "recovery-manager")
         :reader %recovery-lock))
  (:documentation "Startup recovery coordinator: scans work, validates candidates/checkpoints, reconciles uncertain effects, and records attempts."))

(defun make-recovery-manager (&key
                                (runtime-id (format nil "runtime-~A" (gensym "R-")))
                                owner
                                session-backend
                                event-store
                                state-repository
                                checkpoint-store
                                definition-store
                                reconciliation-service
                                runtime-lease-store
                                (recovery-policy (make-recovery-policy))
                                (lease-seconds 30))
  "Create a RECOVERY-MANAGER for startup recovery and lease ownership."
  (unless (or (null session-backend) (persistence-session-backend-p session-backend))
    (%invalid-config "Recovery session-backend must be NIL or a SESSION-BACKEND."))
  (unless (or (null event-store) (typep event-store 'event-store))
    (%invalid-config "Recovery event-store must be NIL or an EVENT-STORE."))
  (unless (or (null state-repository) (typep state-repository 'state-repository))
    (%invalid-config "Recovery state-repository must be NIL or a STATE-REPOSITORY."))
  (unless (or (null checkpoint-store) (typep checkpoint-store 'checkpoint-store))
    (%invalid-config "Recovery checkpoint-store must be NIL or a CHECKPOINT-STORE."))
  (unless (or (null definition-store)
              (typep definition-store 'definition-snapshot-store))
    (%invalid-config "Recovery definition-store must be NIL or a DEFINITION-SNAPSHOT-STORE."))
  (unless (or (null reconciliation-service)
              (typep reconciliation-service 'reconciliation-service))
    (%invalid-config "Recovery reconciliation-service must be NIL or a RECONCILIATION-SERVICE."))
  (unless (or (null runtime-lease-store)
              (typep runtime-lease-store 'runtime-lease-store))
    (%invalid-config "Recovery runtime-lease-store must be NIL or a RUNTIME-LEASE-STORE."))
  (check-type recovery-policy recovery-policy)
  (unless (and (realp lease-seconds) (plusp lease-seconds))
    (%invalid-config "Recovery lease-seconds must be positive."))
  (make-instance 'recovery-manager
                 :runtime-id runtime-id
                 :owner (or owner runtime-id)
                 :session-backend session-backend
                 :event-store event-store
                 :state-repository state-repository
                 :checkpoint-store checkpoint-store
                 :definition-store definition-store
                 :reconciliation-service reconciliation-service
                 :runtime-lease-store runtime-lease-store
                 :recovery-policy recovery-policy
                 :lease-seconds lease-seconds))

(defun recovery-runtime-epoch (manager)
  "Return MANAGER's acquired runtime lease epoch, or NIL."
  (check-type manager recovery-manager)
  (%recovery-runtime-epoch manager))

(defun recovery-lease (manager)
  "Return MANAGER's current runtime lease, or NIL."
  (check-type manager recovery-manager)
  (%recovery-lease manager))

(defun recovery-attempts (manager)
  "Return MANAGER's recorded recovery attempts in chronological order."
  (check-type manager recovery-manager)
  (copy-list (%recovery-attempts manager)))

(defun recovery-last-report (manager)
  "Return MANAGER's most recent recovery cycle report, or NIL."
  (check-type manager recovery-manager)
  (%recovery-last-report manager))

(defun initialize-recovery-manager (manager &key now lease-seconds)
  "Acquire a new runtime epoch lease and enter the recovery-ready state."
  (check-type manager recovery-manager)
  (let* ((now (or now (persistence-now)))
         (seconds (or lease-seconds (%recovery-manager-lease-seconds manager)))
         (store (recovery-manager-runtime-lease-store manager))
         (lease (when store
                  (acquire-runtime-lease store
                                         (recovery-manager-runtime-id manager)
                                         :owner (%recovery-manager-owner manager)
                                         :lease-seconds seconds
                                         :now now))))
    (with-lock ((%recovery-lock manager))
      (setf (%recovery-lease manager) lease
            (%recovery-runtime-epoch manager) (and lease (runtime-lease-epoch lease))
            (%recovery-state manager) :ready))
    manager))

(defun %ensure-active-lease (manager &key now)
  (let ((store (recovery-manager-runtime-lease-store manager))
        (lease (%recovery-lease manager)))
    (when store
      (let ((now (or now (persistence-now))))
        (unless (and lease
                     (runtime-lease-valid-p store
                                            (recovery-manager-runtime-id manager)
                                            (runtime-lease-epoch lease)
                                            :now now))
          (error 'runtime-lease-lost
                 :runtime-id (recovery-manager-runtime-id manager)
                 :reason "Recovery manager does not hold an active runtime lease.")))))
  manager)

;;; Recovery status

(defun recovery-status (manager)
  "Return a deterministic status plist for MANAGER."
  (check-type manager recovery-manager)
  (let ((store (recovery-manager-runtime-lease-store manager))
        (lease (%recovery-lease manager)))
    (list :state (%recovery-state manager)
          :runtime-id (recovery-manager-runtime-id manager)
          :runtime-epoch (recovery-runtime-epoch manager)
          :lease lease
          :lease-valid-p (if (and store lease)
                             (runtime-lease-valid-p
                              store
                              (recovery-manager-runtime-id manager)
                              (runtime-lease-epoch lease))
                             nil)
          :attempt-count (length (%recovery-attempts manager))
          :attempts (copy-list (%recovery-attempts manager))
          :last-report (%recovery-last-report manager))))
