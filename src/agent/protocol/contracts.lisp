(in-package #:ailh-agent-protocol)

;;; RFC-0007 Run Manager service contract

(defgeneric run-manager-create-run (manager request &optional context)
  (:documentation "Create and register a canonical Run for REQUEST in MANAGER.

REQUEST is a plist referencing an agent id/version and execution inputs."))

(defgeneric run-manager-get-run (manager run-id &optional context)
  (:documentation "Return the Run identified by RUN-ID or signal RUN-NOT-FOUND."))

(defgeneric run-manager-list-runs (manager &key states agent-id session-id
                                            task-id limit context)
  (:documentation "Return Runs matching the supplied filters in creation order."))

(defgeneric run-manager-queue-run (manager run-id &optional context)
  (:documentation "Transition a :CREATED Run to :QUEUED."))

(defgeneric run-manager-start-run (manager run-id &optional context)
  (:documentation "Start a :QUEUED Run, resolving services and invoking the Agent Loop."))

(defgeneric run-manager-suspend-run (manager run-id &key reason context)
  (:documentation "Suspend a :RUNNING Run into :WAITING with an explicit reason."))

(defgeneric run-manager-resume-run (manager run-id &optional context)
  (:documentation "Resume a :WAITING Run to :RUNNING."))

(defgeneric run-manager-cancel-run (manager run-id &key reason context)
  (:documentation "Idempotently request cancellation of a Run and propagate it."))

(defgeneric run-manager-finalize-run (manager run-id outcome result &key reason context)
  (:documentation "Finalize a Run with terminal OUTCOME and immutable RESULT."))

(defgeneric run-manager-run-status (manager run-id &optional context)
  (:documentation "Return the current canonical Run status."))

(defgeneric run-manager-run-result (manager run-id &optional context)
  (:documentation "Return the immutable terminal Run result or NIL for an active Run."))

(defgeneric run-manager-await-run (manager run-id &key timeout context)
  (:documentation "Wait for RUN-ID to reach a terminal state, returning its result."))

(defgeneric run-manager-health (manager &optional context)
  (:documentation "Return Run Manager health (:HEALTHY or :DEGRADED)."))

(defgeneric run-manager-shutdown (manager &key timeout context)
  (:documentation "Cancel active Runs, release resources, and shut MANAGER down."))

;;; RFC-0009 Agent Registry and Context Controller contracts

(defgeneric get-agent-definition (registry agent-id &key version context)
  (:documentation "Return the immutable Agent definition for AGENT-ID/VERSION.

Signals AGENT-DEFINITION-NOT-FOUND when no matching definition is registered."))

(defgeneric register-agent-definition-version (registry definition &optional context)
  (:documentation "Register DEFINITION as a new immutable agent definition version.

Signals AGENT-DEFINITION-VALIDATION-ERROR or AGENT-DEFINITION-VERSION-CONFLICT
on invalid or conflicting definitions."))

(defgeneric validate-agent-definition (registry definition &optional context)
  (:documentation "Validate DEFINITION against REGISTRY without registering it.

Returns DEFINITION when valid; otherwise signals a typed agent-definition condition."))

(defgeneric prepare-run-context (controller run request context)
  (:documentation "Assemble a deterministic immutable Context Snapshot for RUN/REQUEST.

Returns a CONTEXT-SNAPSHOT or a prepared request value understood by the Agent Loop."))

(defgeneric compact-run-context (controller run &key reason budget context)
  (:documentation "Compact RUN context according to REASON/BUDGET and return a
compaction/snapshot result plist."))

(defmethod prepare-run-context ((controller context-controller) run request context)
  (declare (ignore controller run context))
  request)

(defmethod compact-run-context ((controller context-controller) run
                                &key reason budget context)
  (declare (ignore controller run reason budget context))
  nil)

;;; RFC-0009 Handoff transfer value model and contract

(defparameter +handoff-states+
  '(:created :validated :accepted :running :waiting :completed :failed
    :rejected :cancelled)
  "Explicit RFC-0009 handoff transfer states.")

(defparameter +handoff-terminal-states+
  '(:completed :failed :rejected :cancelled)
  "Terminal handoff transfer states.")

(defparameter +handoff-state-transitions+
  '((:created :validated :rejected :cancelled)
    (:validated :accepted :rejected :cancelled)
    (:accepted :running :cancelled :failed)
    (:running :waiting :completed :failed :cancelled)
    (:waiting :running :completed :failed :cancelled))
  "Allowed RFC-0009 handoff state transitions.")

(defun handoff-state-p (state)
  (and (member state +handoff-states+ :test #'eq) t))

(defun handoff-terminal-state-p (state)
  (and (member state +handoff-terminal-states+ :test #'eq) t))

(defun handoff-transition-allowed-p (from to)
  (and (not (handoff-terminal-state-p from))
       (member to (cdr (assoc from +handoff-state-transitions+ :test #'eq)) :test #'eq)
       t))

(defclass handoff-transfer ()
  ((id :initarg :id :initform nil :reader handoff-transfer-id)
   (type :initarg :type :initform :delegate :reader handoff-transfer-type)
   (parent-run-id :initarg :parent-run-id :initform nil
                  :reader handoff-transfer-parent-run-id)
   (child-run-id :initarg :child-run-id :initform nil
                 :accessor handoff-transfer-child-run-id)
   (task-id :initarg :task-id :initform nil :reader handoff-transfer-task-id)
   (definition-id :initarg :definition-id :initform nil
                  :reader handoff-transfer-definition-id)
   (definition-version :initarg :definition-version :initform nil
                       :reader handoff-transfer-definition-version)
   (messages :initarg :messages :initform nil :reader handoff-transfer-messages)
   (task-description :initarg :task-description :initform nil
                     :reader handoff-transfer-task-description)
   (artifact-references :initarg :artifact-references :initform nil
                        :reader handoff-transfer-artifact-references)
   (memory-references :initarg :memory-references :initform nil
                      :reader handoff-transfer-memory-references)
   (allowed-capabilities :initarg :allowed-capabilities :initform nil
                         :reader handoff-transfer-allowed-capabilities)
   (trust-boundary :initarg :trust-boundary :initform nil
                   :reader handoff-transfer-trust-boundary)
   (budget :initarg :budget :initform nil :reader handoff-transfer-budget)
   (deadline :initarg :deadline :initform nil :reader handoff-transfer-deadline)
   (depth :initarg :depth :initform 0 :reader handoff-transfer-depth)
   (state :initarg :state :initform :created :reader handoff-transfer-state)
   (state-history :initarg :state-history :initform (list :created)
                  :reader handoff-transfer-state-history)
   (metadata :initarg :metadata :initform nil :reader handoff-transfer-metadata))
  (:documentation "Explicit RFC-0009 handoff/delegation transfer object."))

(defun make-handoff-transfer (&key id (type :delegate) parent-run-id child-run-id
                                 task-id definition-id definition-version messages
                                 task-description artifact-references
                                 memory-references allowed-capabilities
                                 trust-boundary budget deadline (depth 0)
                                 metadata)
  "Create a validated HANDOFF-TRANSFER in the initial :CREATED state."
  (unless (member type '(:delegate :handoff :parallel :consult) :test #'eq)
    (error 'invalid-handoff
           :handoff-id id
           :parent-run-id parent-run-id
           :reason (format nil "Unknown handoff type ~S." type)))
  (unless (and (integerp depth) (not (minusp depth)))
    (error 'invalid-handoff
           :handoff-id id
           :parent-run-id parent-run-id
           :reason (format nil "Handoff depth must be a non-negative integer, got ~S."
                           depth)))
  (make-instance 'handoff-transfer
                 :id (or id (format nil "handoff-~A" (gensym "H-")))
                 :type type :parent-run-id parent-run-id :child-run-id child-run-id
                 :task-id task-id :definition-id definition-id
                 :definition-version definition-version
                 :messages messages :task-description task-description
                 :artifact-references artifact-references
                 :memory-references memory-references
                 :allowed-capabilities allowed-capabilities
                 :trust-boundary trust-boundary :budget budget
                 :deadline deadline :depth depth :metadata metadata))

(defun transition-handoff-state (transfer new-state &key reason)
  "Validate and apply a HANDOFF-TRANSFER state transition."
  (let ((old-state (handoff-transfer-state transfer)))
    (unless (handoff-transition-allowed-p old-state new-state)
      (error 'invalid-handoff
             :handoff-id (handoff-transfer-id transfer)
             :parent-run-id (handoff-transfer-parent-run-id transfer)
             :child-run-id (handoff-transfer-child-run-id transfer)
             :reason (or reason
                         (format nil "Invalid handoff transition ~S -> ~S."
                                 old-state new-state))))
    (setf (slot-value transfer 'state) new-state
          (slot-value transfer 'state-history)
          (append (handoff-transfer-state-history transfer) (list new-state)))
    transfer))

(defun handoff-transfer-data (transfer)
  "Return TRANSFER as a serializable plist."
  (list :id (handoff-transfer-id transfer)
        :type (handoff-transfer-type transfer)
        :parent-run-id (handoff-transfer-parent-run-id transfer)
        :child-run-id (handoff-transfer-child-run-id transfer)
        :task-id (handoff-transfer-task-id transfer)
        :definition-id (handoff-transfer-definition-id transfer)
        :definition-version (handoff-transfer-definition-version transfer)
        :messages (handoff-transfer-messages transfer)
        :task-description (handoff-transfer-task-description transfer)
        :artifact-references (handoff-transfer-artifact-references transfer)
        :memory-references (handoff-transfer-memory-references transfer)
        :allowed-capabilities (handoff-transfer-allowed-capabilities transfer)
        :trust-boundary (handoff-transfer-trust-boundary transfer)
        :budget (handoff-transfer-budget transfer)
        :deadline (handoff-transfer-deadline transfer)
        :depth (handoff-transfer-depth transfer)
        :state (handoff-transfer-state transfer)
        :state-history (handoff-transfer-state-history transfer)
        :metadata (handoff-transfer-metadata transfer)))
