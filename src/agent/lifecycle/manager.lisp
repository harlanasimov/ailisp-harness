(in-package #:ailh-agent-lifecycle)

(defclass agent-manager ()
  ((registry :initarg :registry :initform nil :reader agent-manager-registry)
   (agent-loop :initarg :agent-loop :initform nil
               :reader agent-manager-agent-loop)
   (tool-registry :initarg :tool-registry :initform nil
                  :reader agent-manager-tool-registry)
   (tool-executor :initarg :tool-executor :initform nil
                  :reader agent-manager-tool-executor)
   (checkpoint-store :initarg :checkpoint-store
                     :reader agent-manager-checkpoint-store)
   (definition-store :initarg :definition-store
                     :reader agent-manager-definition-store)
   (state-repository :initarg :state-repository
                     :reader agent-manager-state-repository)
   (event-store :initarg :event-store :initform nil
                :reader agent-manager-event-store)
   (scheduler :initarg :scheduler :reader agent-manager-scheduler)
   (middleware :initarg :middleware :initform nil
               :accessor agent-manager-middleware)
   (agent-builder :initarg :agent-builder :initform nil
                  :reader agent-manager-agent-builder)
   (runtime-id :initarg :runtime-id :initform "agent-lifecycle"
               :reader agent-manager-runtime-id)
   (definition-snapshots :initform (make-hash-table :test #'equal)
                         :reader %manager-definition-snapshots)
   (lock :initform (make-lock :name "agent-manager")
         :reader %agent-manager-lock))
  (:documentation "Coordinates immutable agent definitions, instances, runs, middleware, scheduling, and persistence."))

(defun make-agent-manager (&key
                             registry
                             agent-loop
                             tool-registry
                             tool-executor
                             checkpoint-store
                             definition-store
                             state-repository
                             event-store
                             (scheduler (make-synchronous-agent-scheduler))
                             middleware
                             agent-builder
                             (runtime-id "agent-lifecycle")
                             persistence-service)
  "Create an AGENT-MANAGER.

AGENT-LOOP is required and must be an AGENT-LOOP. Stores default to the
in-memory persistence implementations. When PERSISTENCE-SERVICE is supplied
its stores are used unless a store argument is explicitly provided."
  (when (and persistence-service
             (not (typep persistence-service
                         'ailh-persistence:persistence-service)))
    (error 'invalid-agent-definition
           :reason "Persistence service must be NIL or a PERSISTENCE-SERVICE."))
  (unless (typep agent-loop 'agent-loop)
    (error 'invalid-agent-definition
           :reason (format nil "Agent manager requires an AGENT-LOOP, got ~S."
                           agent-loop)))
  (let* ((effective-checkpoint
           (or checkpoint-store
               (and persistence-service
                    (persistence-service-checkpoint-store persistence-service))
               (make-memory-checkpoint-store)))
         (effective-definition
           (or definition-store
               (and persistence-service
                    (persistence-service-definition-store persistence-service))
               (make-memory-definition-snapshot-store)))
         (effective-repository
           (or state-repository
               (and persistence-service
                    (and (ailh-persistence:find-state-repository
                          persistence-service :default)
                         (persistence-service-state-repository persistence-service)))
               (make-memory-state-repository)))
         (effective-event-store
           (or event-store
               (and persistence-service
                    (persistence-service-event-store persistence-service)))))
    (when (and registry (not (typep registry 'agent-registry)))
      (error 'invalid-agent-definition
             :reason "Agent registry must be NIL or an AGENT-REGISTRY."))
    (unless (typep effective-checkpoint 'checkpoint-store)
      (error 'invalid-agent-definition
             :reason "Checkpoint store must satisfy CHECKPOINT-STORE."))
    (unless (typep effective-definition 'definition-snapshot-store)
      (error 'invalid-agent-definition
             :reason "Definition store must satisfy DEFINITION-SNAPSHOT-STORE."))
    (unless (typep effective-repository 'state-repository)
      (error 'invalid-agent-definition
             :reason "State repository must satisfy STATE-REPOSITORY."))
    (unless (or (null effective-event-store)
                (typep effective-event-store 'event-store))
      (error 'invalid-agent-definition
             :reason "Event store must be NIL or satisfy EVENT-STORE."))
    (unless (typep scheduler 'agent-scheduler)
      (error 'invalid-agent-definition
             :reason "Scheduler must satisfy AGENT-SCHEDULER."))
    (when (and agent-builder (not (functionp agent-builder)))
      (error 'invalid-agent-definition
             :reason "Agent builder must be NIL or a function."))
    (make-instance 'agent-manager
                   :registry (or registry (make-agent-registry))
                   :agent-loop agent-loop
                   :tool-registry tool-registry
                   :tool-executor tool-executor
                   :checkpoint-store effective-checkpoint
                   :definition-store effective-definition
                   :state-repository effective-repository
                   :event-store effective-event-store
                   :scheduler scheduler
                   :middleware (sort-agent-middleware middleware)
                   :agent-builder agent-builder
                   :runtime-id runtime-id)))

(defun %record-id (kind id)
  (format nil "~A:~A" (string-downcase (symbol-name kind)) id))

(defun %persist-entity (manager kind id payload)
  (persist-state (agent-manager-state-repository manager)
                 (make-persistent-record
                  :id (%record-id kind id)
                  :kind kind
                  :payload (%copy-data payload))))

(defun %load-persisted-entity (manager kind id)
  (let ((record (repository-get (agent-manager-state-repository manager)
                                (%record-id kind id))))
    (and record (persistent-record-payload record))))

(defun %manager-append-event (manager aggregate-type aggregate-id event-type payload)
  (let ((store (agent-manager-event-store manager)))
    (when store
      (handler-case
          (append-event store
                        (make-persistent-event
                         :aggregate-type aggregate-type
                         :aggregate-id aggregate-id
                         :event-type event-type
                         :payload (%copy-data payload)))
        (error () nil)))))

(defun %manager-definition-snapshot-id (manager definition)
  (or (gethash (list (agent-definition-id definition)
                     (agent-definition-version definition))
               (%manager-definition-snapshots manager))
      (agent-definition-snapshot-id definition)))

(defun agent-definition-snapshot-for (manager definition)
  "Return the definition snapshot id for DEFINITION, creating it when needed."
  (check-type manager agent-manager)
  (let* ((key (list (agent-definition-id definition)
                    (agent-definition-version definition)))
         (existing (gethash key (%manager-definition-snapshots manager))))
    (or existing
        (let* ((snapshot
                 (create-definition-snapshot-for-value
                  (agent-manager-definition-store manager)
                  definition
                  :id (agent-definition-snapshot-id definition)
                  :definition-id (%id-string (agent-definition-id definition))
                  :definition-version (agent-definition-version definition)
                  :source-reference "agent-definition")))
          (setf (gethash key (%manager-definition-snapshots manager))
                (snapshot-id snapshot))
          (snapshot-id snapshot)))))

(defun register-managed-agent-definition (manager definition &key replace)
  "Register DEFINITION in MANAGER, persist a definition snapshot, and return it."
  (check-type manager agent-manager)
  (check-type definition agent-definition)
  (with-lock ((%agent-manager-lock manager))
    (let* ((registry (agent-manager-registry manager))
           (existing (find-agent-definition
                      registry (agent-definition-id definition)
                      :version (agent-definition-version definition))))
      (when (and existing (not replace))
        (if (string= (agent-definition-content-hash existing)
                     (agent-definition-content-hash definition))
            (progn
              (agent-definition-snapshot-for manager definition)
              (return-from register-managed-agent-definition existing))
            (error 'agent-definition-conflict
                   :id (agent-definition-id definition)
                   :version (agent-definition-version definition))))
      (when existing
        (unregister-agent-definition registry
                                     (agent-definition-id definition)
                                     :version (agent-definition-version definition)))
      (register-agent-definition registry definition)
      (let ((snapshot-id (agent-definition-snapshot-for manager definition)))
        (%persist-entity manager :agent-definition
                         (format nil "~A:~A"
                                 (agent-definition-id definition)
                                 (agent-definition-version definition))
                         (list :definition (agent-definition-data definition)
                               :snapshot-id snapshot-id))
        (%manager-append-event manager :agent-definition
                               (%id-string (agent-definition-id definition))
                               :agent-definition-registered
                               (list :definition-id (agent-definition-id definition)
                                     :version (agent-definition-version definition)
                                     :snapshot-id snapshot-id))
        definition))))

(defun find-managed-agent-definition (manager id &key version)
  "Find a definition in MANAGER, restoring it from persistence when needed."
  (check-type manager agent-manager)
  (or (find-agent-definition (agent-manager-registry manager) id :version version)
      ;; Fall back to persisted definition records.
      (let ((records (repository-list (agent-manager-state-repository manager)
                                      :filters (list :kind :agent-definition))))
        (dolist (record records)
          (let* ((payload (persistent-record-payload record))
                 (data (getf payload :definition)))
            (when (and data
                       (equal (getf data :id) id)
                       (or (null version)
                           (string= version (getf data :version))))
              (return-from find-managed-agent-definition
                (register-managed-agent-definition
                 manager (agent-definition-from-data data))))))
        nil)))

(defun list-managed-agent-definitions (manager)
  "Return definitions registered in MANAGER."
  (check-type manager agent-manager)
  (list-agent-definitions (agent-manager-registry manager)))

(defun restore-agent-definition (manager snapshot-id)
  "Restore and register an agent definition from definition snapshot SNAPSHOT-ID."
  (check-type manager agent-manager)
  (let* ((snapshot (load-definition-snapshot
                    (agent-manager-definition-store manager) snapshot-id))
         (definition (decode-definition-snapshot-content snapshot)))
    (register-managed-agent-definition manager definition :replace t)
    definition))

(defun create-agent-instance (manager definition-or-id &key id session-id
                                                             runtime-context scope parent-id
                                                             metadata)
  "Create and register an agent instance for DEFINITION-OR-ID in MANAGER."
  (check-type manager agent-manager)
  (let* ((definition
           (cond
             ((typep definition-or-id 'agent-definition)
              (or (find-agent-definition
                   (agent-manager-registry manager)
                   (agent-definition-id definition-or-id)
                   :version (agent-definition-version definition-or-id))
                  (register-managed-agent-definition manager definition-or-id)))
             ((%valid-id-p definition-or-id)
              (or (find-managed-agent-definition manager definition-or-id)
                  (error 'unknown-agent-definition :id definition-or-id)))
             (t
              (error 'invalid-agent-definition
                     :reason "Agent instance requires a definition or definition id."))))
         (instance-id (or id (format nil "agent-~A" (gensym "I-"))))
         (instance (make-agent-instance
                    :id instance-id
                    :definition definition
                    :state :created
                    :session-id session-id
                    :runtime-context runtime-context
                    :parent-id parent-id
                    :metadata metadata)))
    (ensure-agent-instance-scope instance :parent-scope scope)
    (register-agent-instance (agent-manager-registry manager) instance)
    (%persist-entity manager :agent-instance instance-id
                     (agent-instance-data instance))
    (%manager-append-event manager :agent-instance instance-id
                           :agent-instance-created
                           (list :instance-id instance-id
                                 :definition-id (agent-definition-id definition)
                                 :definition-version (agent-definition-version definition)))
    instance))

(defun initialize-agent-instance (manager instance)
  "Run the instance lifecycle CREATED -> INITIALIZING -> READY."
  (check-type manager agent-manager)
  (check-type instance agent-instance)
  (when (eq (agent-instance-state instance) :created)
    (transition-agent instance :initializing :reason "initialize")
    (transition-agent instance :ready :reason "ready"))
  (%persist-entity manager :agent-instance (agent-instance-id instance)
                   (agent-instance-data instance))
  instance)

(defun dispose-agent-instance (manager instance-or-id &key reason)
  "Dispose an idle or stopped agent instance and release its scoped context.

Transitions the instance to :DISPOSED, disposes its owned child scope/context,
and persists the updated state. Idempotent for already-disposed instances.
Running instances must be stopped or failed first. Persistent session history
and checkpoints are retained."
  (check-type manager agent-manager)
  (let* ((instance
           (cond
             ((typep instance-or-id 'agent-instance) instance-or-id)
             ((%valid-id-p instance-or-id)
              (or (find-agent-instance (agent-manager-registry manager)
                                       instance-or-id)
                  (error 'unknown-agent-instance :id instance-or-id)))
             (t (error 'unknown-agent-instance :id instance-or-id))))
         (state (agent-instance-state instance)))
    (when (eq state :disposed)
      (return-from dispose-agent-instance instance))
    (unless (member state '(:created :ready :paused :stopped :failed) :test #'eq)
      (error 'invalid-agent-state-transition
             :agent-id (agent-instance-id instance)
             :from state :to :disposed))
    (transition-agent instance :disposed :reason (or reason "disposed"))
    (let ((scope (agent-instance-scope instance)))
      (when (and scope (not (scope-disposed-p scope)))
        (handler-case
            (scope-dispose scope :signal-errors nil)
          (error () nil))))
    (%persist-entity manager :agent-instance (agent-instance-id instance)
                     (agent-instance-data instance))
    (%manager-append-event manager :agent-instance
                           (agent-instance-id instance)
                           :agent-instance-disposed
                           (list :instance-id (agent-instance-id instance)
                                 :reason reason))
    instance))

(defun create-agent-run (manager instance-or-id &key run-id session-id
                                                   max-turns metadata)
  "Create a queued AGENT-RUN for an instance in MANAGER."
  (check-type manager agent-manager)
  (let* ((instance
           (cond
             ((typep instance-or-id 'agent-instance) instance-or-id)
             ((%valid-id-p instance-or-id)
              (or (find-agent-instance (agent-manager-registry manager) instance-or-id)
                  (let* ((data (%load-persisted-entity manager :agent-instance
                                                       instance-or-id))
                         (definition (and data
                                          (find-managed-agent-definition
                                           manager (getf data :definition-id)
                                           :version (getf data :definition-version)))))
                    (if (and data definition)
                        (let ((recovered (agent-instance-from-data definition data)))
                          (register-agent-instance (agent-manager-registry manager)
                                                   recovered)
                          recovered)
                        (error 'unknown-agent-instance :id instance-or-id)))))
             (t
              (error 'unknown-agent-instance :id instance-or-id)))))
    (unless (eq (agent-instance-state instance) :ready)
      (when (eq (agent-instance-state instance) :created)
        (initialize-agent-instance manager instance)))
    (unless (eq (agent-instance-state instance) :ready)
      (error 'invalid-agent-state-transition
             :agent-id (agent-instance-id instance)
             :from (agent-instance-state instance)
             :to :running))
    (let* ((definition (agent-instance-definition instance))
           (snapshot-id (agent-definition-snapshot-for manager definition))
           (default-turns (or (getf (agent-definition-model-policy definition)
                                    :max-turns)
                              8))
           (effective-turns (or max-turns default-turns))
           (effective-session (or session-id (agent-instance-session-id instance)
                                  (format nil "session-~A" (gensym "S-"))))
           (run (make-agent-run
                 :id (or run-id (format nil "run-~A" (gensym "R-")))
                 :agent-id (agent-instance-id instance)
                 :definition-id (agent-definition-id definition)
                 :definition-version (agent-definition-version definition)
                 :definition-snapshot-id snapshot-id
                 :session-id effective-session
                 :status :queued
                 :next-turn 1
                 :remaining-turns effective-turns
                 :metadata metadata)))
      (register-agent-run (agent-manager-registry manager) run)
      (setf (agent-instance-current-run-id instance) (agent-run-id run))
      (%persist-entity manager :agent-instance (agent-instance-id instance)
                       (agent-instance-data instance))
      (%persist-entity manager :agent-run (agent-run-id run)
                       (agent-run-data run))
      (%manager-append-event manager :agent-run (agent-run-id run)
                             :run-queued
                             (list :run-id (agent-run-id run)
                                   :agent-id (agent-run-agent-id run)
                                   :status :queued
                                   :session-id effective-session))
      run)))

(defun %persist-agent-run (manager run)
  (%persist-entity manager :agent-run (agent-run-id run) (agent-run-data run)))

(defun checkpoint-agent-run (manager run &key reason payload)
  "Create a persistence checkpoint for RUN and record it on the run."
  (check-type manager agent-manager)
  (check-type run agent-run)
  (let* ((effective-payload
           (or payload
               (list :run-id (agent-run-id run)
                     :agent-id (agent-run-agent-id run)
                     :definition-id (agent-run-definition-id run)
                     :definition-version (agent-run-definition-version run)
                     :status (agent-run-status run)
                     :next-turn (agent-run-next-turn run)
                     :remaining-turns (agent-run-remaining-turns run))))
         (checkpoint
           (create-checkpoint
            (agent-manager-checkpoint-store manager)
            (list :run-id (agent-run-id run)
                  :definition-snapshot-id (agent-run-definition-snapshot-id run)
                  :event-position (or (getf effective-payload :event-position) 0)
                  :aggregate-version (or (getf effective-payload :aggregate-version) 1)
                  :payload effective-payload)
            :reason reason)))
    (setf (agent-run-checkpoint-id run) (checkpoint-id checkpoint))
    (%persist-agent-run manager run)
    (%manager-append-event manager :agent-run (agent-run-id run)
                           :run-checkpoint
                           (list :run-id (agent-run-id run)
                                 :checkpoint-id (checkpoint-id checkpoint)
                                 :reason reason))
    checkpoint))

(defun %valid-checkpoint-for-run-p (manager checkpoint)
  (handler-case
      (progn
        (validate-checkpoint (agent-manager-checkpoint-store manager) checkpoint)
        (let* ((snapshot-id (checkpoint-definition-snapshot-id checkpoint))
               (definition-store (agent-manager-definition-store manager)))
          (when snapshot-id
            (let ((snapshot (load-definition-snapshot definition-store snapshot-id)))
              (verify-definition-snapshot definition-store snapshot))))
        t)
    (error () nil)))

(defun %select-checkpoint-for-run (manager run-id &key checkpoint-id)
  (let ((store (agent-manager-checkpoint-store manager)))
    (if checkpoint-id
        (handler-case
            (let ((checkpoint (load-checkpoint store checkpoint-id)))
              (and (%valid-checkpoint-for-run-p manager checkpoint) checkpoint))
          (error () nil))
        (let ((items (sort (copy-list (checkpoint-store-list store :run-id run-id))
                           #'> :key #'checkpoint-sequence-no)))
          (find-if (lambda (checkpoint) (%valid-checkpoint-for-run-p manager checkpoint))
                   items)))))

(defun %ensure-run-definition-and-instance (manager run)
  (let* ((definition-id (agent-run-definition-id run))
         (version (agent-run-definition-version run))
         (snapshot-id (agent-run-definition-snapshot-id run))
         (definition
           (or (find-agent-definition (agent-manager-registry manager)
                                      definition-id :version version)
               (handler-case
                   (when snapshot-id
                     (restore-agent-definition manager snapshot-id))
                 (error () nil))
               (find-managed-agent-definition manager definition-id :version version))))
    (unless definition
      (error 'agent-lifecycle-recovery-error
             :reason (format nil "Could not restore definition ~S ~A for run ~S."
                             definition-id version (agent-run-id run))))
    (let* ((instance-id (agent-run-agent-id run))
           (instance (find-agent-instance (agent-manager-registry manager) instance-id)))
      (unless instance
        (let ((data (%load-persisted-entity manager :agent-instance instance-id)))
          (setf instance
                (if data
                    (agent-instance-from-data definition data)
                    (make-agent-instance
                     :id instance-id :definition definition :state :paused
                     :session-id (agent-run-session-id run)
                     :current-run-id (agent-run-id run))))
          (register-agent-instance (agent-manager-registry manager) instance)))
      (values definition instance))))

(defun recover-managed-agent-run (manager run-id &key checkpoint-id)
  "Recover RUN-ID from persistence/checkpoint state and return a recovery plist."
  (check-type manager agent-manager)
  (let ((run (find-agent-run (agent-manager-registry manager) run-id)))
    (unless run
      (let ((data (%load-persisted-entity manager :agent-run run-id)))
        (unless data
          (error 'unknown-agent-run :id run-id))
        (setf run (agent-run-from-data data))
        (register-agent-run (agent-manager-registry manager) run)))
    (multiple-value-bind (definition instance)
        (%ensure-run-definition-and-instance manager run)
      (if (member (agent-run-status run) '(:completed :failed :cancelled) :test #'eq)
          (progn
            (%persist-agent-run manager run)
            (list :run run :checkpoint nil :payload nil
                  :definition definition :instance instance
                  :restored-p nil :status (agent-run-status run)))
          (let ((checkpoint (%select-checkpoint-for-run manager run-id
                                                        :checkpoint-id checkpoint-id)))
            (if (null checkpoint)
                (progn
                  (%persist-agent-run manager run)
                  (list :run run :checkpoint nil :payload nil
                        :definition definition :instance instance
                        :restored-p nil :status :no-checkpoint))
                (let ((payload (checkpoint-payload checkpoint)))
                  (setf (agent-run-checkpoint-id run) (checkpoint-id checkpoint))
                  (when (getf payload :next-turn)
                    (setf (agent-run-next-turn run) (getf payload :next-turn)))
                  (when (getf payload :remaining-turns)
                    (setf (agent-run-remaining-turns run)
                          (getf payload :remaining-turns)))
                  (unless (eq (agent-run-status run) :paused)
                    (handler-case
                        (transition-agent-run run :paused :reason "recovered")
                      (error ()
                        (setf (agent-run-status run) :paused
                              (agent-run-phase run) :paused))))
                  (case (agent-instance-state instance)
                    ((:running :waiting)
                     (transition-agent instance :pausing :reason "recovered")
                     (transition-agent instance :paused :reason "recovered"))
                    ((:ready :created)
                     (unless (eq (agent-instance-state instance) :ready)
                       (initialize-agent-instance manager instance))
                     (transition-agent instance :pausing :reason "recovered")
                     (transition-agent instance :paused :reason "recovered")))
                  (%persist-agent-run manager run)
                  (%persist-entity manager :agent-instance
                                   (agent-instance-id instance)
                                   (agent-instance-data instance))
                  (%manager-append-event manager :agent-run run-id :run-recovered
                                         (list :run-id run-id
                                               :checkpoint-id (checkpoint-id checkpoint)
                                               :restored-p t))
                  (list :run run :checkpoint checkpoint :payload payload
                        :definition definition :instance instance
                        :restored-p t :status :paused))))))))

(defun agent-manager-report (manager)
  "Return a deterministic status report for MANAGER."
  (check-type manager agent-manager)
  (let ((registry (agent-manager-registry manager)))
    (list :runtime-id (agent-manager-runtime-id manager)
          :definitions (mapcar (lambda (definition)
                                 (list :id (agent-definition-id definition)
                                       :version (agent-definition-version definition)
                                       :content-hash
                                       (agent-definition-content-hash definition)))
                               (list-agent-definitions registry))
          :instances (mapcar (lambda (instance)
                               (list :id (agent-instance-id instance)
                                     :state (agent-instance-state instance)
                                     :definition-id (agent-instance-definition-id instance)
                                     :definition-version
                                     (agent-instance-definition-version instance)))
                             (list-agent-instances registry))
          :runs (mapcar (lambda (run)
                          (list :id (agent-run-id run)
                                :status (agent-run-status run)
                                :checkpoint-id (agent-run-checkpoint-id run)
                                :next-turn (agent-run-next-turn run)))
                        (list-agent-runs registry))
          :middleware (mapcar #'agent-middleware-name
                              (agent-manager-middleware manager)))))
