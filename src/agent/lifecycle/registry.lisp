(in-package #:ailh-agent-lifecycle)

(defparameter +agent-instance-states+
  '(:created :initializing :ready :running :waiting :pausing :paused
    :stopping :stopped :failed :disposed))

(defparameter +agent-instance-transitions+
  '((:created :initializing)
    (:initializing :ready)
    (:initializing :failed)
    (:ready :running)
    (:ready :pausing)
    (:running :waiting)
    (:running :pausing)
    (:running :stopping)
    (:running :failed)
    (:waiting :running)
    (:waiting :pausing)
    (:waiting :stopping)
    (:waiting :failed)
    (:pausing :paused)
    (:pausing :running)
    (:pausing :stopping)
    (:paused :running)
    (:paused :stopping)
    (:stopping :stopped)
    (:stopping :failed)
    (:created :disposed)
    (:ready :disposed)
    (:paused :disposed)
    (:stopped :disposed)
    (:failed :disposed)))

(defparameter +agent-run-statuses+
  '(:queued :running :paused :recovering :completed :failed :cancelled))

(defparameter +agent-run-transitions+
  '((:queued :running)
    (:queued :paused)
    (:queued :cancelled)
    (:running :paused)
    (:running :completed)
    (:running :failed)
    (:running :cancelled)
    (:paused :running)
    (:paused :cancelled)
    (:paused :failed)
    (:recovering :paused)
    (:recovering :running)
    (:recovering :failed)))

(defclass agent-registry ()
  ((definitions :initform (make-hash-table :test #'equal)
                :reader %registry-definitions)
   (definition-order :initform '()
                     :accessor %registry-definition-order)
   (definition-index :initform (make-hash-table :test #'equal)
                     :reader %registry-definition-index)
   (instances :initform (make-hash-table :test #'equal)
              :reader %registry-instances)
   (instance-order :initform '()
                   :accessor %registry-instance-order)
   (runs :initform (make-hash-table :test #'equal)
         :reader %registry-runs)
   (run-order :initform '()
              :accessor %registry-run-order)
   (event-kernel :initarg :event-kernel :initform nil
                 :accessor agent-registry-event-kernel)
   (event-context :initarg :event-context :initform nil
                  :accessor agent-registry-event-context)
   (lock :initform (make-lock :name "agent-registry")
         :reader %registry-lock))
  (:documentation "Thread-safe registry of agent definitions, instances, and runs."))

(defun make-agent-registry (&key definitions event-kernel event-context)
  "Create an AGENT-REGISTRY, optionally seeded with DEFINITIONS."
  (let ((registry (make-instance 'agent-registry
                                 :event-kernel event-kernel
                                 :event-context event-context)))
    (dolist (definition definitions registry)
      (register-agent-definition registry definition))
    registry))

(defun %registry-emit-event (registry type data &key correlation-id causation-id)
  (let* ((context (agent-registry-event-context registry))
         (kernel (or (agent-registry-event-kernel registry)
                     (and context (context-kernel context))
                     (current-kernel))))
    (when kernel
      (handler-case
          (kernel-emit-event kernel type
                             :data data
                             :source :agent-registry
                             :correlation-id correlation-id
                             :causation-id causation-id)
        (error () nil)))))

(defun %definition-key (id version)
  (list id version))

(defun %definition-key-by-id (id)
  (list id nil))

(defgeneric register-agent-definition (registry definition)
  (:documentation "Register DEFINITION in REGISTRY and return it."))

(defmethod register-agent-definition ((registry agent-registry) definition)
  (check-type registry agent-registry)
  (check-type definition agent-definition)
  (with-lock ((%registry-lock registry))
    (let* ((id (agent-definition-id definition))
           (version (agent-definition-version definition))
           (key (%definition-key id version))
           (existing (gethash key (%registry-definitions registry))))
      (when existing
        (if (string= (agent-definition-content-hash existing)
                     (agent-definition-content-hash definition))
            (return-from register-agent-definition existing)
            (error 'agent-definition-conflict
                   :id id :version version)))
      (setf (gethash key (%registry-definitions registry)) definition)
      (setf (%registry-definition-order registry)
            (append (%registry-definition-order registry) (list key)))
      (let ((versions (gethash id (%registry-definition-index registry))))
        (unless (member version versions :test #'string=)
          (setf (gethash id (%registry-definition-index registry))
                (append versions (list version)))))
      (unless existing
        (%registry-emit-event registry :agent/definition-registered
                              (list :agent-id id
                                    :definition-id id
                                    :version version
                                    :snapshot-id (agent-definition-snapshot-id definition))
                              :correlation-id (format nil "~A:~A" id version)))
      definition)))

(defgeneric unregister-agent-definition (registry id &key version)
  (:documentation "Remove definition ID (and optionally VERSION) from REGISTRY."))

(defmethod unregister-agent-definition ((registry agent-registry) id &key version)
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (let ((removed '()))
      (dolist (key (copy-list (%registry-definition-order registry)))
        (when (and (equal (first key) id)
                   (or (null version) (string= (second key) version)))
          (remhash key (%registry-definitions registry))
          (setf (%registry-definition-order registry)
                (remove key (%registry-definition-order registry) :test #'equal))
          (push (second key) removed)))
      (when removed
        (let ((versions (remove-if (lambda (item) (member item removed :test #'string=))
                                   (gethash id (%registry-definition-index registry)))))
          (if versions
              (setf (gethash id (%registry-definition-index registry)) versions)
              (remhash id (%registry-definition-index registry)))))
      (nreverse removed))))

(defun %latest-definition-version (versions)
  (when versions
    (reduce (lambda (left right)
              (if (>= (compare-versions left right) 0) left right))
            versions)))

(defgeneric find-agent-definition (registry id &key version)
  (:documentation "Find definition ID (optionally VERSION) in REGISTRY."))

(defmethod find-agent-definition ((registry agent-registry) id &key version)
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (let* ((effective-version
             (or version
                 (%latest-definition-version
                  (gethash id (%registry-definition-index registry))))))
      (when effective-version
        (gethash (%definition-key id effective-version)
                 (%registry-definitions registry))))))

(defun list-agent-definitions (registry &key id context)
  "Return registered definitions in registration order, optionally filtered by ID."
  (declare (ignore context))
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (loop for key in (%registry-definition-order registry)
          for definition = (gethash key (%registry-definitions registry))
          when (and definition (or (null id) (equal id (first key))))
            collect definition)))

(defgeneric discover-agents (registry &key capabilities task-type availability)
  (:documentation "Discover definitions matching capabilities, task type, and availability."))

(defmethod discover-agents ((registry agent-registry)
                            &key capabilities task-type availability)
  (declare (ignore availability))
  (let* ((definitions (list-agent-definitions registry))
         (ids (remove-duplicates
               (mapcar #'agent-definition-id definitions)
               :test #'equal)))
    (remove-if-not
     (lambda (definition)
       (and (or (null capabilities)
                (every (lambda (capability)
                         (member capability
                                 (agent-definition-capabilities definition)
                                 :test #'equal))
                       capabilities))
            (or (null task-type)
                (member task-type
                        (agent-definition-supported-tasks definition)
                        :test #'equal))))
     (loop for id in ids
           for definition = (find-agent-definition registry id)
           when definition collect definition))))

(defclass agent-instance ()
  ((id :initarg :id :reader agent-instance-id)
   (definition :initarg :definition :reader agent-instance-definition)
   (state :initarg :state :initform :created :accessor agent-instance-state)
   (current-run-id :initarg :current-run-id :initform nil
                   :accessor agent-instance-current-run-id)
   (session-id :initarg :session-id :initform nil
               :reader agent-instance-session-id)
   (runtime-context :initarg :runtime-context :initform nil
                    :reader agent-instance-runtime-context)
   (scope :initarg :scope :initform nil
          :accessor %agent-instance-scope)
   (parent-id :initarg :parent-id :initform nil
              :reader agent-instance-parent-id)
   (children :initarg :children :initform nil
             :accessor agent-instance-children)
   (created-at :initarg :created-at :initform nil
               :reader agent-instance-created-at)
   (metadata :initarg :metadata :initform nil
             :accessor agent-instance-metadata)
   (history :initarg :history :initform nil
            :accessor agent-instance-history)
   (lock :initform (make-lock :name "agent-instance")
         :reader %agent-instance-lock))
  (:documentation "Runtime instance of an immutable AGENT-DEFINITION with explicit lifecycle state."))

(defun agent-instance-definition-id (instance)
  "Return the definition id associated with INSTANCE."
  (agent-definition-id (agent-instance-definition instance)))

(defun agent-instance-definition-version (instance)
  "Return the definition version associated with INSTANCE."
  (agent-definition-version (agent-instance-definition instance)))

(defun agent-instance-scope (instance)
  "Return INSTANCE's per-agent child scope, or NIL."
  (check-type instance agent-instance)
  (%agent-instance-scope instance))

(defun ensure-agent-instance-scope (instance &key parent-scope)
  "Ensure INSTANCE owns a child scope and child context and return the scope.

The first call creates a child context under the instance's runtime context
(or a fresh context) and a scope owning that context. Subsequent calls return
the existing live scope. Disposing the scope releases the owned context."
  (check-type instance agent-instance)
  (let ((existing (agent-instance-scope instance)))
    (when (and existing (not (scope-disposed-p existing)))
      (return-from ensure-agent-instance-scope existing)))
  (let* ((base (agent-instance-runtime-context instance))
         (agent-context (if base (context-child base) (make-context)))
         (scope (make-scope :parent parent-scope
                            :name (format nil "agent-~A"
                                          (agent-instance-id instance))
                            :context agent-context
                            :dispose-context-p t)))
    (setf (slot-value instance 'runtime-context) agent-context
          (slot-value instance 'scope) scope)
    scope))

(defun make-agent-instance (&key id definition (state :created) current-run-id
                                 session-id runtime-context scope parent-id children
                                 created-at metadata history)
  "Create a validated AGENT-INSTANCE."
  (check-type definition agent-definition)
  (unless (%valid-id-p id)
    (error 'invalid-agent-definition
           :reason (format nil "Agent instance id must be a non-empty string or symbol, got ~S."
                           id)))
  (unless (member state +agent-instance-states+ :test #'eq)
    (error 'invalid-agent-definition
           :reason (format nil "Invalid agent instance state ~S." state)))
  (when session-id
    (unless (%valid-id-p session-id)
      (error 'invalid-agent-definition
             :reason "Agent instance session id must be NIL or a valid id.")))
  (when parent-id
    (unless (%valid-id-p parent-id)
      (error 'invalid-agent-definition
             :reason "Agent instance parent id must be NIL or a valid id.")))
  (when scope
    (unless (and (typep scope 'scope) (not (scope-disposed-p scope)))
      (error 'invalid-agent-definition
             :reason (format nil "Agent instance scope must be NIL or a live SCOPE, got ~S."
                             scope))))
  (unless (or (null metadata) (%proper-plist-p metadata))
    (error 'invalid-agent-definition
           :reason "Agent instance metadata must be NIL or a property list."))
  (make-instance 'agent-instance
                 :id id :definition definition :state state
                 :current-run-id current-run-id
                 :session-id session-id :runtime-context runtime-context
                 :scope scope
                 :parent-id parent-id :children (copy-list children)
                 :created-at (or created-at (persistence-now))
                 :metadata (%copy-data metadata)
                 :history (copy-list history)))

(defun agent-instance-data (instance)
  "Return a portable plist representation of INSTANCE."
  (check-type instance agent-instance)
  (list :id (agent-instance-id instance)
        :definition-id (agent-instance-definition-id instance)
        :definition-version (agent-instance-definition-version instance)
        :state (agent-instance-state instance)
        :current-run-id (agent-instance-current-run-id instance)
        :session-id (agent-instance-session-id instance)
        :parent-id (agent-instance-parent-id instance)
        :children (copy-list (agent-instance-children instance))
        :created-at (agent-instance-created-at instance)
        :metadata (%copy-data (agent-instance-metadata instance))))

(defun agent-instance-from-data (definition data)
  "Rebuild an AGENT-INSTANCE from portable plist DATA and DEFINITION."
  (unless (%proper-plist-p data)
    (error 'invalid-agent-definition
           :reason "Agent instance data must be a property list."))
  (make-agent-instance
   :id (getf data :id)
   :definition definition
   :state (or (getf data :state) :created)
   :current-run-id (getf data :current-run-id)
   :session-id (getf data :session-id)
   :parent-id (getf data :parent-id)
   :children (getf data :children)
   :created-at (getf data :created-at)
   :metadata (getf data :metadata)))

(defun valid-agent-transition-p (instance old-state new-state)
  "Return T when OLD-STATE -> NEW-STATE is a valid agent lifecycle transition."
  (declare (ignore instance))
  (and (member old-state +agent-instance-states+ :test #'eq)
       (member new-state +agent-instance-states+ :test #'eq)
       (member (list old-state new-state) +agent-instance-transitions+ :test #'equal)))

(defgeneric transition-agent (instance new-state &key reason metadata)
  (:documentation "Transition INSTANCE to NEW-STATE and return INSTANCE."))

(defmethod transition-agent ((instance agent-instance) new-state &key reason metadata)
  (check-type instance agent-instance)
  (with-lock ((%agent-instance-lock instance))
    (let ((old-state (agent-instance-state instance)))
      (unless (valid-agent-transition-p instance old-state new-state)
        (error 'invalid-agent-state-transition
               :agent-id (agent-instance-id instance)
               :from old-state :to new-state))
      (setf (agent-instance-state instance) new-state)
      (setf (agent-instance-history instance)
            (append (agent-instance-history instance)
                    (list (list :from old-state :to new-state
                                :reason reason
                                :at (persistence-now)
                                :metadata (%copy-data metadata)))))
      instance)))

(defun register-agent-instance (registry instance)
  "Register INSTANCE in REGISTRY and return it."
  (check-type registry agent-registry)
  (check-type instance agent-instance)
  (with-lock ((%registry-lock registry))
    (when (nth-value 1 (gethash (agent-instance-id instance)
                                (%registry-instances registry)))
      (error 'invalid-agent-definition
             :reason (format nil "Duplicate agent instance id ~S."
                             (agent-instance-id instance))))
    (setf (gethash (agent-instance-id instance) (%registry-instances registry))
          instance)
    (setf (%registry-instance-order registry)
          (append (%registry-instance-order registry)
                  (list (agent-instance-id instance))))
    instance))

(defun unregister-agent-instance (registry id)
  "Remove agent instance ID from REGISTRY and return it or NIL."
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (let ((instance (gethash id (%registry-instances registry))))
      (when instance
        (remhash id (%registry-instances registry))
        (setf (%registry-instance-order registry)
              (remove id (%registry-instance-order registry) :test #'equal)))
      instance)))

(defun find-agent-instance (registry id)
  "Find agent instance ID in REGISTRY, or NIL."
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (gethash id (%registry-instances registry))))

(defun list-agent-instances (registry &key state)
  "Return agent instances in registration order, optionally filtered by STATE."
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (loop for id in (%registry-instance-order registry)
          for instance = (gethash id (%registry-instances registry))
          when (and instance (or (null state) (eq state (agent-instance-state instance))))
            collect instance)))

(defclass agent-run ()
  ((id :initarg :id :reader agent-run-id)
   (agent-id :initarg :agent-id :reader agent-run-agent-id)
   (definition-id :initarg :definition-id :reader agent-run-definition-id)
   (definition-version :initarg :definition-version
                       :reader agent-run-definition-version)
   (definition-snapshot-id :initarg :definition-snapshot-id :initform nil
                           :reader agent-run-definition-snapshot-id)
   (session-id :initarg :session-id :initform nil :reader agent-run-session-id)
   (status :initarg :status :initform :queued :accessor agent-run-status)
   (phase :initarg :phase :initform :queued :accessor agent-run-phase)
   (next-turn :initarg :next-turn :initform 1 :accessor agent-run-next-turn)
   (remaining-turns :initarg :remaining-turns :initform 8
                    :accessor agent-run-remaining-turns)
   (checkpoint-id :initarg :checkpoint-id :initform nil
                  :accessor agent-run-checkpoint-id)
   (parent-run-id :initarg :parent-run-id :initform nil
                  :reader agent-run-parent-run-id)
   (created-at :initarg :created-at :initform nil :reader agent-run-created-at)
   (started-at :initarg :started-at :initform nil :accessor agent-run-started-at)
   (ended-at :initarg :ended-at :initform nil :accessor agent-run-ended-at)
   (pause-requested-p :initarg :pause-requested-p :initform nil
                      :accessor agent-run-pause-requested-p)
   (pause-reason :initarg :pause-reason :initform nil
                 :accessor agent-run-pause-reason)
   (last-stop-reason :initarg :last-stop-reason :initform nil
                     :accessor agent-run-last-stop-reason)
   (last-error :initarg :last-error :initform nil
               :accessor agent-run-last-error)
   (last-result :initarg :last-result :initform nil
                :accessor agent-run-last-result)
   (metadata :initarg :metadata :initform nil
             :accessor agent-run-metadata)
   (history :initarg :history :initform nil :accessor agent-run-history)
   (lock :initform (make-lock :name "agent-run") :reader %agent-run-lock))
  (:documentation "One durable execution attempt of an AGENT-INSTANCE."))

(defun make-agent-run (&key id agent-id definition-id definition-version
                            definition-snapshot-id session-id (status :queued)
                            (phase :queued) (next-turn 1) (remaining-turns 8)
                            checkpoint-id parent-run-id created-at started-at
                            ended-at pause-requested-p pause-reason
                            last-stop-reason last-error last-result metadata history)
  "Create a validated AGENT-RUN."
  (unless (%valid-id-p id)
    (error 'invalid-agent-definition
           :reason (format nil "Agent run id must be a non-empty string or symbol, got ~S." id)))
  (unless (%valid-id-p agent-id)
    (error 'invalid-agent-definition
           :reason (format nil "Agent run agent id must be a valid id, got ~S." agent-id)))
  (unless (%valid-id-p definition-id)
    (error 'invalid-agent-definition
           :reason "Agent run definition id must be a valid id."))
  (unless (%valid-version-p definition-version)
    (error 'invalid-agent-definition
           :reason "Agent run definition version must be a dotted numeric string."))
  (unless (member status +agent-run-statuses+ :test #'eq)
    (error 'invalid-agent-definition
           :reason (format nil "Invalid agent run status ~S." status)))
  (unless (and (integerp next-turn) (plusp next-turn))
    (error 'invalid-agent-definition
           :reason "Agent run next-turn must be a positive integer."))
  (unless (and (integerp remaining-turns) (>= remaining-turns 0))
    (error 'invalid-agent-definition
           :reason "Agent run remaining-turns must be a non-negative integer."))
  (make-instance 'agent-run
                 :id id :agent-id agent-id
                 :definition-id definition-id :definition-version definition-version
                 :definition-snapshot-id definition-snapshot-id
                 :session-id session-id :status status :phase phase
                 :next-turn next-turn :remaining-turns remaining-turns
                 :checkpoint-id checkpoint-id :parent-run-id parent-run-id
                 :created-at (or created-at (persistence-now))
                 :started-at started-at :ended-at ended-at
                 :pause-requested-p (not (null pause-requested-p))
                 :pause-reason pause-reason :last-stop-reason last-stop-reason
                 :last-error (and last-error (princ-to-string last-error))
                 :last-result last-result
                 :metadata (%copy-data metadata) :history (copy-list history)))

(defun agent-run-data (run)
  "Return a portable plist representation of RUN."
  (check-type run agent-run)
  (list :run-id (agent-run-id run)
        :agent-id (agent-run-agent-id run)
        :definition-id (agent-run-definition-id run)
        :definition-version (agent-run-definition-version run)
        :definition-snapshot-id (agent-run-definition-snapshot-id run)
        :session-id (agent-run-session-id run)
        :status (agent-run-status run)
        :phase (agent-run-phase run)
        :next-turn (agent-run-next-turn run)
        :remaining-turns (agent-run-remaining-turns run)
        :checkpoint-id (agent-run-checkpoint-id run)
        :parent-run-id (agent-run-parent-run-id run)
        :created-at (agent-run-created-at run)
        :started-at (agent-run-started-at run)
        :ended-at (agent-run-ended-at run)
        :pause-requested-p (agent-run-pause-requested-p run)
        :pause-reason (agent-run-pause-reason run)
        :last-stop-reason (agent-run-last-stop-reason run)
        :last-error (agent-run-last-error run)
        :metadata (%copy-data (agent-run-metadata run))))

(defun agent-run-from-data (data)
  "Reconstruct an AGENT-RUN from portable plist DATA."
  (unless (%proper-plist-p data)
    (error 'invalid-agent-definition
           :reason "Agent run data must be a property list."))
  (make-agent-run
   :id (getf data :run-id)
   :agent-id (getf data :agent-id)
   :definition-id (getf data :definition-id)
   :definition-version (getf data :definition-version)
   :definition-snapshot-id (getf data :definition-snapshot-id)
   :session-id (getf data :session-id)
   :status (or (getf data :status) :queued)
   :phase (or (getf data :phase) :queued)
   :next-turn (or (getf data :next-turn) 1)
   :remaining-turns (or (getf data :remaining-turns) 8)
   :checkpoint-id (getf data :checkpoint-id)
   :parent-run-id (getf data :parent-run-id)
   :created-at (getf data :created-at)
   :started-at (getf data :started-at)
   :ended-at (getf data :ended-at)
   :pause-requested-p (getf data :pause-requested-p)
   :pause-reason (getf data :pause-reason)
   :last-stop-reason (getf data :last-stop-reason)
   :last-error (getf data :last-error)
   :metadata (getf data :metadata)))

(defun valid-agent-run-transition-p (old-status new-status)
  "Return T when OLD-STATUS -> NEW-STATUS is a valid agent run transition."
  (member (list old-status new-status) +agent-run-transitions+ :test #'equal))

(defun transition-agent-run (run new-status &key reason)
  "Transition RUN to NEW-STATUS and return RUN."
  (check-type run agent-run)
  (with-lock ((%agent-run-lock run))
    (let ((old (agent-run-status run)))
      (unless (valid-agent-run-transition-p old new-status)
        (error 'invalid-agent-run-transition
               :run-id (agent-run-id run) :from old :to new-status))
      (setf (agent-run-status run) new-status
            (agent-run-phase run) new-status)
      (unless (or (null reason) (null (agent-run-pause-reason run)))
        (setf (agent-run-pause-reason run) reason))
      (setf (agent-run-history run)
            (append (agent-run-history run)
                    (list (list :from old :to new-status
                                :reason reason :at (persistence-now)))))
      run)))

(defun register-agent-run (registry run)
  "Register RUN in REGISTRY and return it."
  (check-type registry agent-registry)
  (check-type run agent-run)
  (with-lock ((%registry-lock registry))
    (when (nth-value 1 (gethash (agent-run-id run) (%registry-runs registry)))
      (error 'invalid-agent-definition
             :reason (format nil "Duplicate agent run id ~S." (agent-run-id run))))
    (setf (gethash (agent-run-id run) (%registry-runs registry)) run)
    (setf (%registry-run-order registry)
          (append (%registry-run-order registry) (list (agent-run-id run))))
    run))

(defun unregister-agent-run (registry run-id)
  "Remove run RUN-ID from REGISTRY and return it or NIL."
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (let ((run (gethash run-id (%registry-runs registry))))
      (when run
        (remhash run-id (%registry-runs registry))
        (setf (%registry-run-order registry)
              (remove run-id (%registry-run-order registry) :test #'equal)))
      run)))

(defun find-agent-run (registry run-id)
  "Find agent run RUN-ID in REGISTRY, or NIL."
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (gethash run-id (%registry-runs registry))))

(defun list-agent-runs (registry &key agent-id status)
  "Return agent runs in registration order with optional filters."
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (loop for id in (%registry-run-order registry)
          for run = (gethash id (%registry-runs registry))
          when (and run
                    (or (null agent-id) (equal agent-id (agent-run-agent-id run)))
                    (or (null status) (eq status (agent-run-status run))))
            collect run)))
