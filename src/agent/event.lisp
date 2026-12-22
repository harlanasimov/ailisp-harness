(in-package #:lisp-harness.agent)

(defun %invalid-event (reason)
  (error 'invalid-session-event :reason reason))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %proper-list-value-p (value)
  (and (listp value)
       (handler-case
           (progn (length value) t)
         (type-error () nil))))

(defclass <session-event> ()
  ((sequence :initarg :sequence
             :initform 0
             :accessor session-event-sequence)
   (turn :initarg :turn
         :initform nil
         :reader session-event-turn)
   (step :initarg :step
         :initform nil
         :reader session-event-step)
   (trace-id :initarg :trace-id
             :initform nil
             :accessor session-event-trace-id)
   (span-id :initarg :span-id
            :initform nil
            :accessor session-event-span-id)
   (correlation-id :initarg :correlation-id
                   :initform nil
                   :accessor session-event-correlation-id))
  (:documentation "Base class for immutable, serializable session event records.

SEQUENCE is assigned by a <SESSION-LOG> when the event is appended. TURN and
STEP are optional positive indices; event subclasses that belong to a runtime
step require them."))

(defgeneric session-event-type (event)
  (:documentation "Return the canonical keyword type of EVENT."))

(defmethod initialize-instance :after ((event <session-event>) &key)
  (let ((sequence (session-event-sequence event))
        (turn (session-event-turn event))
        (step (session-event-step event)))
    (unless (and (integerp sequence) (>= sequence 0))
      (%invalid-event (format nil "Event sequence must be a non-negative integer, got ~S."
                              sequence)))
    (unless (or (null turn) (and (integerp turn) (plusp turn)))
      (%invalid-event (format nil "Event turn must be NIL or a positive integer, got ~S."
                              turn)))
    (unless (or (null step) (and (integerp step) (plusp step)))
      (%invalid-event (format nil "Event step must be NIL or a positive integer, got ~S."
                              step)))
    (dolist (entry (list (cons (session-event-trace-id event) "trace id")
                         (cons (session-event-span-id event) "span id")
                         (cons (session-event-correlation-id event)
                               "correlation id")))
      (unless (or (null (car entry)) (%non-empty-string-p (car entry)))
        (%invalid-event (format nil "Event ~A must be NIL or a non-empty string, got ~S."
                                (cdr entry) (car entry)))))))

(defun %require-event-turn-and-step (event name)
  (unless (and (session-event-turn event) (session-event-step event))
    (%invalid-event (format nil "~A requires both :TURN and :STEP." name)))
  event)

(defun %validate-event-condition (condition description)
  (unless (or (null condition) (typep condition 'error))
    (%invalid-event (format nil "~A must be NIL or an error condition, got ~S."
                            description condition)))
  condition)

(defun %validate-event-status (status description &optional (allowed '(:ok :error :cancelled :unknown)))
  (unless (member status allowed :test #'eq)
    (%invalid-event (format nil "~A must be one of ~S, got ~S."
                            description allowed status)))
  status)

;;; Message events

(defclass <message-event> (<session-event>)
  ((message :initarg :message
            :reader message-event-message)
   (delivery :initarg :delivery
             :initform :normal
             :reader message-event-delivery))
  (:documentation "A model-visible message event.

DELIVERY is :NORMAL, :INJECT, :STEER, or :FOLLOWUP and records how a user
message entered the runtime."))

(defmethod session-event-type ((event <message-event>))
  (declare (ignore event))
  :message)

(defmethod initialize-instance :after ((event <message-event>) &key)
  (let ((message (message-event-message event))
        (delivery (message-event-delivery event)))
    (unless (typep message '<message>)
      (%invalid-event (format nil "Message event requires a <MESSAGE>, got ~S." message)))
    (unless (member delivery '(:normal :inject :steer :followup) :test #'eq)
      (%invalid-event (format nil "Invalid message delivery ~S." delivery)))))

(defun make-message-event (&key message (delivery :normal) turn step (sequence 0))
  "Create a <MESSAGE-EVENT>."
  (make-instance '<message-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :message message
                 :delivery delivery))

;;; Turn and step boundaries

(defclass <turn-start-event> (<session-event>)
  ()
  (:documentation "Marks the start of one bounded agent turn."))

(defmethod session-event-type ((event <turn-start-event>))
  (declare (ignore event))
  :turn-start)

(defmethod initialize-instance :after ((event <turn-start-event>) &key)
  (unless (session-event-turn event)
    (%invalid-event "Turn start event requires :TURN.")))

(defun make-turn-start-event (&key turn (sequence 0))
  "Create a <TURN-START-EVENT>."
  (make-instance '<turn-start-event> :sequence sequence :turn turn))

(defclass <turn-end-event> (<session-event>)
  ((status :initarg :status
           :initform :ok
           :reader turn-end-event-status)
   (stop-reason :initarg :stop-reason
                :reader turn-end-event-stop-reason)
   (condition :initarg :condition
              :initform nil
              :reader turn-end-event-condition))
  (:documentation "Marks the end of a turn with status, stop reason, and optional error."))

(defmethod session-event-type ((event <turn-end-event>))
  (declare (ignore event))
  :turn-end)

(defmethod initialize-instance :after ((event <turn-end-event>) &key)
  (unless (session-event-turn event)
    (%invalid-event "Turn end event requires :TURN."))
  (%validate-event-status (turn-end-event-status event) "Turn end status")
  (let ((stop-reason (turn-end-event-stop-reason event)))
    (unless (and stop-reason (symbolp stop-reason))
      (%invalid-event (format nil "Turn stop reason must be a non-nil symbol, got ~S."
                              stop-reason))))
  (%validate-event-condition (turn-end-event-condition event) "Turn end condition"))

(defun make-turn-end-event (&key turn (status :ok) stop-reason condition (sequence 0))
  "Create a <TURN-END-EVENT>."
  (make-instance '<turn-end-event>
                 :sequence sequence
                 :turn turn
                 :status status
                 :stop-reason stop-reason
                 :condition condition))

(defclass <step-start-event> (<session-event>)
  ((kind :initarg :kind
         :reader step-start-event-kind)
   (request :initarg :request
            :initform nil
            :reader step-start-event-request))
  (:documentation "Marks the start of one model or tool step within a turn."))

(defmethod session-event-type ((event <step-start-event>))
  (declare (ignore event))
  :step-start)

(defmethod initialize-instance :after ((event <step-start-event>) &key)
  (%require-event-turn-and-step event "Step start event")
  (unless (member (step-start-event-kind event) '(:model :tool) :test #'eq)
    (%invalid-event (format nil "Step kind must be :MODEL or :TOOL, got ~S."
                            (step-start-event-kind event))))
  (unless (or (null (step-start-event-request event))
              (typep (step-start-event-request event) '<completion-request>))
    (%invalid-event
     (format nil "Step request must be NIL or a <COMPLETION-REQUEST>, got ~S."
             (step-start-event-request event)))))

(defun make-step-start-event (&key turn step kind request (sequence 0))
  "Create a <STEP-START-EVENT>."
  (make-instance '<step-start-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :kind kind
                 :request request))

(defclass <step-end-event> (<session-event>)
  ((kind :initarg :kind
         :reader step-end-event-kind)
   (status :initarg :status
           :initform :ok
           :reader step-end-event-status)
   (condition :initarg :condition
              :initform nil
              :reader step-end-event-condition))
  (:documentation "Marks the end of one model or tool step with its final status."))

(defmethod session-event-type ((event <step-end-event>))
  (declare (ignore event))
  :step-end)

(defmethod initialize-instance :after ((event <step-end-event>) &key)
  (%require-event-turn-and-step event "Step end event")
  (unless (member (step-end-event-kind event) '(:model :tool) :test #'eq)
    (%invalid-event (format nil "Step kind must be :MODEL or :TOOL, got ~S."
                            (step-end-event-kind event))))
  (%validate-event-status (step-end-event-status event) "Step end status")
  (%validate-event-condition (step-end-event-condition event) "Step end condition"))

(defun make-step-end-event (&key turn step kind (status :ok) condition (sequence 0))
  "Create a <STEP-END-EVENT>."
  (make-instance '<step-end-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :kind kind
                 :status status
                 :condition condition))

(defclass <tool-schema-snapshot-event> (<session-event>)
  ((definitions :initarg :definitions
                :initform nil
                :reader tool-schema-snapshot-event-definitions))
  (:documentation "Snapshot of the tool definitions visible to one model step."))

(defmethod session-event-type ((event <tool-schema-snapshot-event>))
  (declare (ignore event))
  :tool-schema-snapshot)

(defmethod initialize-instance :after ((event <tool-schema-snapshot-event>) &key)
  (%require-event-turn-and-step event "Tool schema snapshot event")
  (let ((definitions (tool-schema-snapshot-event-definitions event)))
    (unless (and (%proper-list-value-p definitions)
                 (every (lambda (definition) (typep definition '<tool-definition>))
                        definitions))
      (%invalid-event "Tool schema snapshot definitions must be a list of <TOOL-DEFINITION> instances."))
    (setf (slot-value event 'definitions) (copy-list definitions))))

(defun make-tool-schema-snapshot-event (&key turn step definitions (sequence 0))
  "Create a <TOOL-SCHEMA-SNAPSHOT-EVENT>."
  (make-instance '<tool-schema-snapshot-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :definitions definitions))

;;; Assistant attempts and stream events

(defclass <assistant-attempt-start-event> (<session-event>)
  ((attempt :initarg :attempt
            :reader assistant-attempt-start-event-attempt))
  (:documentation "Marks the start of one assistant provider attempt within a model step."))

(defmethod session-event-type ((event <assistant-attempt-start-event>))
  (declare (ignore event))
  :assistant-attempt-start)

(defmethod initialize-instance :after ((event <assistant-attempt-start-event>) &key)
  (%require-event-turn-and-step event "Assistant attempt start event")
  (unless (and (integerp (assistant-attempt-start-event-attempt event))
               (plusp (assistant-attempt-start-event-attempt event)))
    (%invalid-event (format nil "Assistant attempt must be a positive integer, got ~S."
                            (assistant-attempt-start-event-attempt event)))))

(defun make-assistant-attempt-start-event (&key turn step attempt (sequence 0))
  "Create an <ASSISTANT-ATTEMPT-START-EVENT>."
  (make-instance '<assistant-attempt-start-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :attempt attempt))

(defclass <assistant-attempt-end-event> (<session-event>)
  ((attempt :initarg :attempt
            :reader assistant-attempt-end-event-attempt)
   (status :initarg :status
           :initform :ok
           :reader assistant-attempt-end-event-status)
   (response :initarg :response
             :initform nil
             :reader assistant-attempt-end-event-response)
   (condition :initarg :condition
              :initform nil
              :reader assistant-attempt-end-event-condition))
  (:documentation "Marks the end of one assistant attempt.

Successful attempts carry a <COMPLETION-RESPONSE>; failed or cancelled attempts
carry an error condition and never enter model-visible message history."))

(defmethod session-event-type ((event <assistant-attempt-end-event>))
  (declare (ignore event))
  :assistant-attempt-end)

(defmethod initialize-instance :after ((event <assistant-attempt-end-event>) &key)
  (%require-event-turn-and-step event "Assistant attempt end event")
  (let ((attempt (assistant-attempt-end-event-attempt event))
        (status (assistant-attempt-end-event-status event))
        (response (assistant-attempt-end-event-response event))
        (condition (assistant-attempt-end-event-condition event)))
    (unless (and (integerp attempt) (plusp attempt))
      (%invalid-event (format nil "Assistant attempt must be a positive integer, got ~S."
                              attempt)))
    (%validate-event-status status "Assistant attempt status" '(:ok :error :cancelled))
    (unless (or (null response) (typep response '<completion-response>))
      (%invalid-event (format nil "Assistant attempt response must be NIL or a <COMPLETION-RESPONSE>, got ~S."
                              response)))
    (%validate-event-condition condition "Assistant attempt condition")
    (when (eq status :ok)
      (unless response
        (%invalid-event "Successful assistant attempt requires a response.")))
    (when (eq status :error)
      (unless condition
        (%invalid-event "Failed assistant attempt requires an error condition.")))))

(defun make-assistant-attempt-end-event (&key turn step attempt (status :ok) response
                                              condition (sequence 0))
  "Create an <ASSISTANT-ATTEMPT-END-EVENT>."
  (make-instance '<assistant-attempt-end-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :attempt attempt
                 :status status
                 :response response
                 :condition condition))

(defclass <assistant-stream-event> (<session-event>)
  ((attempt :initarg :attempt
            :reader assistant-stream-event-attempt)
   (stream-event :initarg :stream-event
                 :reader assistant-stream-event-stream-event))
  (:documentation "A stream chunk observed during an assistant attempt."))

(defmethod session-event-type ((event <assistant-stream-event>))
  (declare (ignore event))
  :assistant-stream)

(defmethod initialize-instance :after ((event <assistant-stream-event>) &key)
  (%require-event-turn-and-step event "Assistant stream event")
  (unless (and (integerp (assistant-stream-event-attempt event))
               (plusp (assistant-stream-event-attempt event)))
    (%invalid-event (format nil "Assistant stream attempt must be a positive integer, got ~S."
                            (assistant-stream-event-attempt event))))
  (unless (typep (assistant-stream-event-stream-event event) '<stream-event>)
    (%invalid-event (format nil "Assistant stream event requires a <STREAM-EVENT>, got ~S."
                            (assistant-stream-event-stream-event event)))))

(defun make-assistant-stream-event (&key turn step attempt stream-event (sequence 0))
  "Create an <ASSISTANT-STREAM-EVENT>."
  (make-instance '<assistant-stream-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :attempt attempt
                 :stream-event stream-event))

;;; Tool execution events

(defclass <tool-call-event> (<session-event>)
  ((tool-call :initarg :tool-call
              :reader tool-call-event-tool-call))
  (:documentation "Records a model-requested tool call before execution."))

(defmethod session-event-type ((event <tool-call-event>))
  (declare (ignore event))
  :tool-call)

(defmethod initialize-instance :after ((event <tool-call-event>) &key)
  (%require-event-turn-and-step event "Tool call event")
  (unless (typep (tool-call-event-tool-call event) '<tool-call>)
    (%invalid-event (format nil "Tool call event requires a <TOOL-CALL>, got ~S."
                            (tool-call-event-tool-call event)))))

(defun make-tool-call-event (&key turn step tool-call (sequence 0))
  "Create a <TOOL-CALL-EVENT>."
  (make-instance '<tool-call-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :tool-call tool-call))

(defclass <permission-event> (<session-event>)
  ((tool-call-id :initarg :tool-call-id
                 :reader permission-event-tool-call-id)
   (tool-id :initarg :tool-id
            :reader permission-event-tool-id)
   (arguments :initarg :arguments
              :initform nil
              :reader permission-event-arguments)
   (permission-summary :initarg :permission-summary
                       :initform nil
                       :reader permission-event-permission-summary)
   (outcome :initarg :outcome
            :initform nil
            :reader permission-event-outcome))
  (:documentation "Records the declared permission, normalized arguments, and permission gate outcome for a tool call."))

(defmethod session-event-type ((event <permission-event>))
  (declare (ignore event))
  :permission)

(defmethod initialize-instance :after ((event <permission-event>) &key)
  (%require-event-turn-and-step event "Permission event")
  (unless (%non-empty-string-p (permission-event-tool-call-id event))
    (%invalid-event "Permission event requires a non-empty tool call id."))
  (unless (and (permission-event-tool-id event)
               (symbolp (permission-event-tool-id event)))
    (%invalid-event "Permission event requires a non-nil symbol tool id."))
  (unless (%proper-list-value-p (permission-event-arguments event))
    (%invalid-event "Permission event arguments must be a proper list."))
  (unless (%proper-list-value-p (permission-event-permission-summary event))
    (%invalid-event "Permission summary must be a proper list."))
  (unless (member (permission-event-outcome event)
                  '(nil :allowed :denied) :test #'eq)
    (%invalid-event (format nil "Permission outcome must be NIL, :ALLOWED, or :DENIED, got ~S."
                            (permission-event-outcome event))))
  (setf (slot-value event 'arguments)
        (copy-list (permission-event-arguments event))
        (slot-value event 'permission-summary)
        (copy-list (permission-event-permission-summary event))))

(defun make-permission-event (&key turn step tool-call-id tool-id arguments
                                  permission-summary outcome (sequence 0))
  "Create a <PERMISSION-EVENT>."
  (make-instance '<permission-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :tool-call-id tool-call-id
                 :tool-id tool-id
                 :arguments arguments
                 :permission-summary permission-summary
                 :outcome outcome))

(defclass <approval-event> (<session-event>)
  ((tool-call-id :initarg :tool-call-id
                 :reader approval-event-tool-call-id)
   (tool-id :initarg :tool-id
            :reader approval-event-tool-id)
   (phase :initarg :phase
          :initform :requested
          :reader approval-event-phase)
   (approved-p :initarg :approved-p
               :initform nil
               :reader approval-event-approved-p)
   (reason :initarg :reason
           :initform nil
           :reader approval-event-reason)
   (arguments :initarg :arguments
              :initform nil
              :reader approval-event-arguments))
  (:documentation "Records an approval request or decision before a tool handler runs."))

(defmethod session-event-type ((event <approval-event>))
  (declare (ignore event))
  :approval)

(defmethod initialize-instance :after ((event <approval-event>) &key)
  (%require-event-turn-and-step event "Approval event")
  (unless (%non-empty-string-p (approval-event-tool-call-id event))
    (%invalid-event "Approval event requires a non-empty tool call id."))
  (unless (and (approval-event-tool-id event)
               (symbolp (approval-event-tool-id event)))
    (%invalid-event "Approval event requires a non-nil symbol tool id."))
  (unless (member (approval-event-phase event) '(:requested :decided) :test #'eq)
    (%invalid-event (format nil "Approval phase must be :REQUESTED or :DECIDED, got ~S."
                            (approval-event-phase event))))
  (unless (member (approval-event-approved-p event) '(t nil))
    (%invalid-event "Approval approved-p must be T or NIL."))
  (unless (or (null (approval-event-reason event))
              (stringp (approval-event-reason event)))
    (%invalid-event "Approval reason must be NIL or a string."))
  (unless (%proper-list-value-p (approval-event-arguments event))
    (%invalid-event "Approval event arguments must be a proper list."))
  (setf (slot-value event 'arguments) (copy-list (approval-event-arguments event))))

(defun make-approval-event (&key turn step tool-call-id tool-id (phase :requested)
                                 approved-p reason arguments (sequence 0))
  "Create an <APPROVAL-EVENT>."
  (make-instance '<approval-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :tool-call-id tool-call-id
                 :tool-id tool-id
                 :phase phase
                 :approved-p approved-p
                 :reason reason
                 :arguments arguments))

(defclass <tool-intent-event> (<session-event>)
  ((tool-call-id :initarg :tool-call-id
                 :reader tool-intent-event-tool-call-id)
   (tool-id :initarg :tool-id
            :reader tool-intent-event-tool-id)
   (arguments :initarg :arguments
              :initform nil
              :reader tool-intent-event-arguments)
   (side-effect-p :initarg :side-effect-p
                  :initform t
                  :reader tool-intent-event-side-effect-p))
  (:documentation "Durable side-effect intent recorded with frozen arguments before handler execution."))

(defmethod session-event-type ((event <tool-intent-event>))
  (declare (ignore event))
  :tool-intent)

(defmethod initialize-instance :after ((event <tool-intent-event>) &key)
  (%require-event-turn-and-step event "Tool intent event")
  (unless (%non-empty-string-p (tool-intent-event-tool-call-id event))
    (%invalid-event "Tool intent event requires a non-empty tool call id."))
  (unless (and (tool-intent-event-tool-id event)
               (symbolp (tool-intent-event-tool-id event)))
    (%invalid-event "Tool intent event requires a non-nil symbol tool id."))
  (unless (%proper-list-value-p (tool-intent-event-arguments event))
    (%invalid-event "Tool intent arguments must be a proper list."))
  (unless (member (tool-intent-event-side-effect-p event) '(t nil))
    (%invalid-event "Tool intent side-effect-p must be T or NIL."))
  (setf (slot-value event 'arguments) (copy-list (tool-intent-event-arguments event))))

(defun make-tool-intent-event (&key turn step tool-call-id tool-id arguments
                                    (side-effect-p t) (sequence 0))
  "Create a <TOOL-INTENT-EVENT>."
  (make-instance '<tool-intent-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :tool-call-id tool-call-id
                 :tool-id tool-id
                 :arguments arguments
                 :side-effect-p side-effect-p))

(defclass <tool-result-event> (<session-event>)
  ((tool-call-id :initarg :tool-call-id
                 :reader tool-result-event-tool-call-id)
   (tool-name :initarg :tool-name
              :reader tool-result-event-tool-name)
   (observation :initarg :observation
                :reader tool-result-event-observation)
   (status :initarg :status
           :initform :ok
           :reader tool-result-event-status)
   (outcome :initarg :outcome
            :initform :completed
            :reader tool-result-event-outcome)
   (condition :initarg :condition
              :initform nil
              :reader tool-result-event-condition))
  (:documentation "Records a tool observation, error, cancellation, or unknown recovery outcome."))

(defmethod session-event-type ((event <tool-result-event>))
  (declare (ignore event))
  :tool-result)

(defmethod initialize-instance :after ((event <tool-result-event>) &key)
  (%require-event-turn-and-step event "Tool result event")
  (unless (%non-empty-string-p (tool-result-event-tool-call-id event))
    (%invalid-event "Tool result event requires a non-empty tool call id."))
  (unless (and (tool-result-event-tool-name event)
               (symbolp (tool-result-event-tool-name event)))
    (%invalid-event "Tool result event requires a non-nil symbol tool name."))
  (unless (stringp (tool-result-event-observation event))
    (%invalid-event (format nil "Tool result observation must be a string, got ~S."
                            (tool-result-event-observation event))))
  (let ((status (tool-result-event-status event))
        (outcome (tool-result-event-outcome event)))
    (%validate-event-status status "Tool result status")
    (unless (member outcome '(:completed :error :denied :cancelled :unknown) :test #'eq)
      (%invalid-event (format nil "Invalid tool outcome ~S." outcome)))
    (unless (or (and (eq status :ok) (eq outcome :completed))
                (and (eq status :error) (member outcome '(:error :denied) :test #'eq))
                (and (eq status :cancelled) (eq outcome :cancelled))
                (and (eq status :unknown) (eq outcome :unknown)))
      (%invalid-event
       (format nil "Tool result status ~S is inconsistent with outcome ~S."
               status outcome))))
  (%validate-event-condition (tool-result-event-condition event) "Tool result condition"))

(defun make-tool-result-event (&key turn step tool-call-id tool-name observation
                                    (status :ok) (outcome :completed) condition
                                    (sequence 0))
  "Create a <TOOL-RESULT-EVENT>."
  (make-instance '<tool-result-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :tool-call-id tool-call-id
                 :tool-name tool-name
                 :observation observation
                 :status status
                 :outcome outcome
                 :condition condition))

(defclass <retry-event> (<session-event>)
  ((attempt :initarg :attempt
            :reader retry-event-attempt)
   (delay :initarg :delay
          :reader retry-event-delay)
   (condition :initarg :condition
              :reader retry-event-condition))
  (:documentation "Records a scheduled retry after a failed attempt at a durable step boundary."))

(defmethod session-event-type ((event <retry-event>))
  (declare (ignore event))
  :retry)

(defmethod initialize-instance :after ((event <retry-event>) &key)
  (%require-event-turn-and-step event "Retry event")
  (unless (and (integerp (retry-event-attempt event))
               (plusp (retry-event-attempt event)))
    (%invalid-event (format nil "Retry attempt must be a positive integer, got ~S."
                            (retry-event-attempt event))))
  (unless (and (realp (retry-event-delay event))
               (>= (retry-event-delay event) 0))
    (%invalid-event (format nil "Retry delay must be a non-negative real, got ~S."
                            (retry-event-delay event))))
  (unless (typep (retry-event-condition event) 'error)
    (%invalid-event "Retry event requires an error condition.")))

(defun make-retry-event (&key turn step attempt delay condition (sequence 0))
  "Create a <RETRY-EVENT>."
  (make-instance '<retry-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :attempt attempt
                 :delay delay
                 :condition condition))

;;; Interruption and closer events

(defclass <interruption-event> (<session-event>)
  ((kind :initarg :kind
         :initform :cancel
         :reader interruption-event-kind)
   (reason :initarg :reason
           :reader interruption-event-reason))
  (:documentation "Records an interruption or cancellation of an active run."))

(defmethod session-event-type ((event <interruption-event>))
  (declare (ignore event))
  :interruption)

(defmethod initialize-instance :after ((event <interruption-event>) &key)
  (unless (member (interruption-event-kind event) '(:cancel :interrupt) :test #'eq)
    (%invalid-event (format nil "Interruption kind must be :CANCEL or :INTERRUPT, got ~S."
                            (interruption-event-kind event))))
  (unless (stringp (interruption-event-reason event))
    (%invalid-event (format nil "Interruption reason must be a string, got ~S."
                            (interruption-event-reason event)))))

(defun make-interruption-event (&key turn step (kind :cancel) reason (sequence 0))
  "Create an <INTERRUPTION-EVENT>."
  (make-instance '<interruption-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :kind kind
                 :reason reason))

(defclass <closer-event> (<session-event>)
  ((target :initarg :target
           :initform :log
           :reader closer-event-target)
   (status :initarg :status
           :reader closer-event-status)
   (reason :initarg :reason
           :reader closer-event-reason))
  (:documentation "Records a synthetic closer for an unfinished turn, step, tool, or log."))

(defmethod session-event-type ((event <closer-event>))
  (declare (ignore event))
  :closer)

(defmethod initialize-instance :after ((event <closer-event>) &key)
  (unless (member (closer-event-target event) '(:log :turn :step :tool) :test #'eq)
    (%invalid-event (format nil "Closer target must be :LOG, :TURN, :STEP, or :TOOL, got ~S."
                            (closer-event-target event))))
  (unless (member (closer-event-status event) '(:recovered :closed :unknown) :test #'eq)
    (%invalid-event (format nil "Closer status must be :RECOVERED, :CLOSED, or :UNKNOWN, got ~S."
                            (closer-event-status event))))
  (unless (stringp (closer-event-reason event))
    (%invalid-event (format nil "Closer reason must be a string, got ~S."
                            (closer-event-reason event)))))

(defun make-closer-event (&key turn step (target :log) status reason (sequence 0))
  "Create a <CLOSER-EVENT>."
  (make-instance '<closer-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :target target
                 :status status
                 :reason reason))

;;; Tool pipeline audit events

(defclass <tool-guard-event> (<session-event>)
  ((tool-call-id :initarg :tool-call-id
                 :reader tool-guard-event-tool-call-id)
   (tool-id :initarg :tool-id
            :reader tool-guard-event-tool-id)
   (guard :initarg :guard
          :reader tool-guard-event-guard)
   (allowed-p :initarg :allowed-p
              :initform nil
              :reader tool-guard-event-allowed-p)
   (reason :initarg :reason
           :initform nil
           :reader tool-guard-event-reason)
   (arguments :initarg :arguments
              :initform nil
              :reader tool-guard-event-arguments))
  (:documentation "Records one monotonic deny-only guard decision for a tool call."))

(defmethod session-event-type ((event <tool-guard-event>))
  (declare (ignore event))
  :tool-guard)

(defmethod initialize-instance :after ((event <tool-guard-event>) &key)
  (%require-event-turn-and-step event "Tool guard event")
  (unless (%non-empty-string-p (tool-guard-event-tool-call-id event))
    (%invalid-event "Tool guard event requires a non-empty tool call id."))
  (unless (and (tool-guard-event-tool-id event)
               (symbolp (tool-guard-event-tool-id event)))
    (%invalid-event "Tool guard event requires a non-nil symbol tool id."))
  (unless (and (tool-guard-event-guard event)
               (or (symbolp (tool-guard-event-guard event))
                   (stringp (tool-guard-event-guard event))))
    (%invalid-event "Tool guard event requires a non-nil symbol or string guard."))
  (unless (member (tool-guard-event-allowed-p event) '(t nil))
    (%invalid-event "Tool guard allowed-p must be T or NIL."))
  (unless (or (null (tool-guard-event-reason event))
              (stringp (tool-guard-event-reason event)))
    (%invalid-event "Tool guard reason must be NIL or a string."))
  (unless (%proper-list-value-p (tool-guard-event-arguments event))
    (%invalid-event "Tool guard event arguments must be a proper list."))
  (setf (slot-value event 'arguments)
        (copy-list (tool-guard-event-arguments event))))

(defun make-tool-guard-event (&key turn step tool-call-id tool-id guard
                                  (allowed-p nil) reason arguments (sequence 0))
  "Create a <TOOL-GUARD-EVENT>."
  (make-instance '<tool-guard-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :tool-call-id tool-call-id
                 :tool-id tool-id
                 :guard guard
                 :allowed-p allowed-p
                 :reason reason
                 :arguments arguments))

(defclass <sandbox-event> (<session-event>)
  ((tool-call-id :initarg :tool-call-id
                 :reader sandbox-event-tool-call-id)
   (tool-id :initarg :tool-id
            :reader sandbox-event-tool-id)
   (mode :initarg :mode
         :reader sandbox-event-mode)
   (backend-name :initarg :backend-name
                 :initform nil
                 :reader sandbox-event-backend-name)
   (enforcement :initarg :enforcement
                :initform nil
                :reader sandbox-event-enforcement)
   (allowed-p :initarg :allowed-p
              :initform nil
              :reader sandbox-event-allowed-p)
   (reason :initarg :reason
           :initform nil
           :reader sandbox-event-reason)
   (policy-summary :initarg :policy-summary
                   :initform nil
                   :reader sandbox-event-policy-summary)
   (arguments :initarg :arguments
              :initform nil
              :reader sandbox-event-arguments))
  (:documentation "Records sandbox policy resolution and enforcement reporting for a tool call."))

(defmethod session-event-type ((event <sandbox-event>))
  (declare (ignore event))
  :sandbox)

(defmethod initialize-instance :after ((event <sandbox-event>) &key)
  (%require-event-turn-and-step event "Sandbox event")
  (unless (%non-empty-string-p (sandbox-event-tool-call-id event))
    (%invalid-event "Sandbox event requires a non-empty tool call id."))
  (unless (and (sandbox-event-tool-id event)
               (symbolp (sandbox-event-tool-id event)))
    (%invalid-event "Sandbox event requires a non-nil symbol tool id."))
  (unless (and (sandbox-event-mode event)
               (symbolp (sandbox-event-mode event)))
    (%invalid-event "Sandbox event requires a non-nil symbol mode."))
  (unless (or (null (sandbox-event-backend-name event))
              (symbolp (sandbox-event-backend-name event))
              (stringp (sandbox-event-backend-name event)))
    (%invalid-event "Sandbox backend name must be NIL, a symbol, or a string."))
  (unless (%proper-list-value-p (sandbox-event-enforcement event))
    (%invalid-event "Sandbox enforcement must be a proper list."))
  (unless (member (sandbox-event-allowed-p event) '(t nil))
    (%invalid-event "Sandbox allowed-p must be T or NIL."))
  (unless (or (null (sandbox-event-reason event))
              (stringp (sandbox-event-reason event)))
    (%invalid-event "Sandbox reason must be NIL or a string."))
  (unless (%proper-list-value-p (sandbox-event-policy-summary event))
    (%invalid-event "Sandbox policy-summary must be a proper list."))
  (unless (%proper-list-value-p (sandbox-event-arguments event))
    (%invalid-event "Sandbox arguments must be a proper list."))
  (setf (slot-value event 'enforcement)
        (copy-list (sandbox-event-enforcement event))
        (slot-value event 'policy-summary)
        (copy-list (sandbox-event-policy-summary event))
        (slot-value event 'arguments)
        (copy-list (sandbox-event-arguments event))))

(defun make-sandbox-event (&key turn step tool-call-id tool-id mode
                               backend-name enforcement (allowed-p nil) reason
                               policy-summary arguments (sequence 0))
  "Create a <SANDBOX-EVENT>."
  (make-instance '<sandbox-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :tool-call-id tool-call-id
                 :tool-id tool-id
                 :mode mode
                 :backend-name backend-name
                 :enforcement enforcement
                 :allowed-p allowed-p
                 :reason reason
                 :policy-summary policy-summary
                 :arguments arguments))

;;; Context governance events

(defun %validate-sequence-reference-list (value description)
  (unless (and (%proper-list-value-p value)
               (every (lambda (item) (and (integerp item) (plusp item))) value))
    (%invalid-event (format nil "~A must be a list of positive sequence integers, got ~S."
                            description value)))
  (unless (= (length value) (length (remove-duplicates value)))
    (%invalid-event (format nil "~A must not contain duplicate sequences." description)))
  (copy-list value))

(defun %validate-event-metadata-plist (value description)
  (unless (and (%proper-list-value-p value) (evenp (length value)))
    (%invalid-event (format nil "~A must be a proper property list, got ~S."
                            description value)))
  (copy-list value))

(defclass <compaction-event> (<session-event>)
  ((strategy :initarg :strategy
             :initform :region
             :reader compaction-event-strategy)
   (reason :initarg :reason
           :initform "Context compacted."
           :reader compaction-event-reason)
   (start-sequence :initarg :start-sequence
                   :initform nil
                   :reader compaction-event-start-sequence)
   (end-sequence :initarg :end-sequence
                 :initform nil
                 :reader compaction-event-end-sequence)
   (summary :initarg :summary
            :initform nil
            :reader compaction-event-summary)
   (pruned-sequences :initarg :pruned-sequences
                     :initform nil
                     :reader compaction-event-pruned-sequences)
   (artifact-references :initarg :artifact-references
                        :initform nil
                        :reader compaction-event-artifact-references)
   (metadata :initarg :metadata
             :initform nil
             :reader compaction-event-metadata))
  (:documentation "Log-only record of context compaction.

A compaction event never alters prior log facts. Projections use its range,
summary message, and pruned tool-result sequences to derive compacted model
history while retaining the originals for replay and inspection."))

(defmethod session-event-type ((event <compaction-event>))
  (declare (ignore event))
  :compaction)

(defmethod initialize-instance :after ((event <compaction-event>) &key)
  (let ((strategy (compaction-event-strategy event))
        (reason (compaction-event-reason event))
        (start (compaction-event-start-sequence event))
        (end (compaction-event-end-sequence event))
        (summary (compaction-event-summary event))
        (pruned (compaction-event-pruned-sequences event))
        (references (compaction-event-artifact-references event)))
    (unless (member strategy '(:region :prune :overflow :manual) :test #'eq)
      (%invalid-event (format nil "Compaction strategy must be :REGION, :PRUNE, :OVERFLOW, or :MANUAL, got ~S."
                              strategy)))
    (unless (and (stringp reason) (plusp (length reason)))
      (%invalid-event "Compaction reason must be a non-empty string."))
    (unless (or (and (null start) (null end))
                (and (integerp start) (plusp start)
                     (integerp end) (>= end start)))
      (%invalid-event (format nil "Compaction range must be NIL/NIL or positive START <= END, got ~S/~S."
                              start end)))
    (when (and start (null (compaction-event-pruned-sequences event))
               (null summary))
      (%invalid-event "Compaction range requires a summary message or pruned sequences."))
    (when (null start)
      (unless (and (%proper-list-value-p pruned) pruned)
        (%invalid-event "Compaction without a range requires at least one pruned sequence.")))
    (when summary
      (unless (typep summary '<message>)
        (%invalid-event (format nil "Compaction summary must be NIL or a <MESSAGE>, got ~S."
                                summary)))
      (unless (member (message-role summary) '(:system :developer :user) :test #'eq)
        (%invalid-event (format nil "Compaction summary role must be :SYSTEM, :DEVELOPER, or :USER, got ~S."
                                (message-role summary)))))
    (setf (slot-value event 'pruned-sequences)
          (%validate-sequence-reference-list pruned "Compaction pruned sequences")
          (slot-value event 'artifact-references)
          (progn
            (unless (%proper-list-value-p references)
              (%invalid-event "Compaction artifact references must be a proper list."))
            (copy-list references))
          (slot-value event 'metadata)
          (%validate-event-metadata-plist (compaction-event-metadata event)
                                          "Compaction metadata"))))

(defun make-compaction-event (&key (strategy :region) reason
                                    start-sequence end-sequence summary
                                    pruned-sequences artifact-references metadata
                                    turn step (sequence 0))
  "Create a <COMPACTION-EVENT>."
  (make-instance '<compaction-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :strategy strategy
                 :reason reason
                 :start-sequence start-sequence
                 :end-sequence end-sequence
                 :summary summary
                 :pruned-sequences pruned-sequences
                 :artifact-references artifact-references
                 :metadata metadata))

(defclass <artifact-event> (<session-event>)
  ((artifact-id :initarg :artifact-id
                :reader artifact-event-artifact-id)
   (kind :initarg :kind
         :initform :artifact
         :reader artifact-event-kind)
   (locator :initarg :locator
            :reader artifact-event-locator)
   (media-type :initarg :media-type
               :initform "text/plain"
               :reader artifact-event-media-type)
   (size :initarg :size
         :reader artifact-event-size)
   (digest :initarg :digest
           :reader artifact-event-digest)
   (source-sequence :initarg :source-sequence
                    :initform nil
                    :reader artifact-event-source-sequence)
   (metadata :initarg :metadata
             :initform nil
             :reader artifact-event-metadata))
  (:documentation "Durable reference to immutable content attached to a session.

Artifact payload bytes live in a content store; the event records the opaque
locator, digest, capacity, and optional source event sequence for replay and
retrieval guidance."))

(defmethod session-event-type ((event <artifact-event>))
  (declare (ignore event))
  :artifact)

(defmethod initialize-instance :after ((event <artifact-event>) &key)
  (let ((id (artifact-event-artifact-id event))
        (kind (artifact-event-kind event))
        (locator (artifact-event-locator event))
        (media-type (artifact-event-media-type event))
        (size (artifact-event-size event))
        (digest (artifact-event-digest event))
        (source (artifact-event-source-sequence event)))
    (unless (and (stringp id) (plusp (length id)))
      (%invalid-event "Artifact event requires a non-empty artifact id."))
    (unless (and kind (symbolp kind))
      (%invalid-event "Artifact event requires a non-nil symbol kind."))
    (unless (and (stringp locator) (plusp (length locator)))
      (%invalid-event "Artifact event requires a non-empty locator."))
    (unless (and (stringp media-type) (plusp (length media-type)))
      (%invalid-event "Artifact event media type must be a non-empty string."))
    (unless (and (integerp size) (>= size 0))
      (%invalid-event (format nil "Artifact event size must be a non-negative integer, got ~S."
                              size)))
    (unless (and (stringp digest) (plusp (length digest)))
      (%invalid-event "Artifact event requires a non-empty digest."))
    (unless (or (null source) (and (integerp source) (plusp source)))
      (%invalid-event (format nil "Artifact source sequence must be NIL or a positive integer, got ~S."
                              source)))
    (setf (slot-value event 'metadata)
          (%validate-event-metadata-plist (artifact-event-metadata event)
                                          "Artifact event metadata"))))

(defun make-artifact-event (&key artifact-id (kind :artifact) locator
                                  (media-type "text/plain") size digest
                                  source-sequence metadata turn step (sequence 0))
  "Create an <ARTIFACT-EVENT>."
  (make-instance '<artifact-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :artifact-id artifact-id
                 :kind kind
                 :locator locator
                 :media-type media-type
                 :size size
                 :digest digest
                 :source-sequence source-sequence
                 :metadata metadata))

(defclass <instruction-event> (<session-event>)
  ((source :initarg :source
           :reader instruction-event-source)
   (digest :initarg :digest
           :reader instruction-event-digest)
   (message :initarg :message
            :reader instruction-event-message)
   (truncated-p :initarg :truncated-p
                :initform nil
                :reader instruction-event-truncated-p)
   (supersedes :initarg :supersedes
               :initform nil
               :reader instruction-event-supersedes)
   (metadata :initarg :metadata
             :initform nil
             :reader instruction-event-metadata))
  (:documentation "Durable sourced instruction message loaded from workspace files.

SUPERSEDES lists prior instruction-event sequences replaced after file edits."))

(defmethod session-event-type ((event <instruction-event>))
  (declare (ignore event))
  :instruction)

(defmethod initialize-instance :after ((event <instruction-event>) &key)
  (let ((source (instruction-event-source event))
        (digest (instruction-event-digest event))
        (message (instruction-event-message event))
        (truncated (instruction-event-truncated-p event)))
    (unless (and (stringp source) (plusp (length source)))
      (%invalid-event "Instruction event requires a non-empty source string."))
    (unless (and (stringp digest) (plusp (length digest)))
      (%invalid-event "Instruction event requires a non-empty digest string."))
    (unless (typep message '<message>)
      (%invalid-event (format nil "Instruction event requires a <MESSAGE>, got ~S."
                              message)))
    (unless (member (message-role message) '(:system :developer :user) :test #'eq)
      (%invalid-event (format nil "Instruction message role must be :SYSTEM, :DEVELOPER, or :USER, got ~S."
                              (message-role message))))
    (unless (member truncated '(t nil))
      (%invalid-event (format nil "Instruction truncated flag must be T or NIL, got ~S."
                              truncated)))
    (setf (slot-value event 'supersedes)
          (%validate-sequence-reference-list (instruction-event-supersedes event)
                                             "Instruction supersedes")
          (slot-value event 'metadata)
          (%validate-event-metadata-plist (instruction-event-metadata event)
                                          "Instruction metadata"))))

(defun make-instruction-event (&key source digest message (truncated-p nil)
                                    supersedes metadata turn step (sequence 0))
  "Create an <INSTRUCTION-EVENT>."
  (make-instance '<instruction-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :source source
                 :digest digest
                 :message message
                 :truncated-p truncated-p
                 :supersedes supersedes
                 :metadata metadata))

;;; Generic durable extension/domain events

(defun %valid-extension-value-p (value &optional (depth 0))
  (and (<= depth 32)
       (cond
         ((or (null value) (eq value t) (symbolp value)) t)
         ((stringp value) t)
         ((realp value) t)
         ((consp value)
          (and (listp (cdr (last value)))
               (every (lambda (item) (%valid-extension-value-p item (1+ depth)))
                      value)))
         (t nil))))

(defclass <extension-event> (<session-event>)
  ((kind :initarg :kind
         :reader extension-event-kind)
   (data :initarg :data
         :initform nil
         :reader %extension-event-data)
   (source :initarg :source
           :initform nil
           :reader extension-event-source))
  (:documentation "Generic durable event carrying a namespaced extension KIND and safe data.

Orchestration subsystems (skills catalog, tasks, planning, background jobs,
workflows, subagent lifecycle) use extension events for deterministic durable
projections without coupling the agent log to domain classes."))

(defmethod session-event-type ((event <extension-event>))
  (declare (ignore event))
  :extension)

(defmethod initialize-instance :after ((event <extension-event>) &key)
  (let ((kind (extension-event-kind event))
        (data (slot-value event 'data))
        (source (extension-event-source event)))
    (unless (and kind (symbolp kind))
      (%invalid-event (format nil "Extension event kind must be a non-nil symbol, got ~S."
                              kind)))
    (unless (%valid-extension-value-p data)
      (%invalid-event (format nil "Extension event data must be a safe serializable datum, got ~S."
                              data)))
    (unless (or (null source) (stringp source) (symbolp source))
      (%invalid-event (format nil "Extension event source must be NIL, a string, or symbol, got ~S."
                              source)))
    (setf (slot-value event 'data) (copy-tree data)
          (slot-value event 'source)
          (if (stringp source) (copy-seq source) source))))

(defun extension-event-data (event)
  "Return a fresh copy of EVENT's safe data datum."
  (check-type event <extension-event>)
  (copy-tree (%extension-event-data event)))

(defun make-extension-event (&key kind data source turn step (sequence 0))
  "Create an <EXTENSION-EVENT>."
  (make-instance '<extension-event>
                 :sequence sequence
                 :turn turn
                 :step step
                 :kind kind
                 :data data
                 :source source))
