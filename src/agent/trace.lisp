(in-package #:lisp-harness.agent)

(defclass <agent-step> ()
  ((index :initarg :index
          :initform 0
          :accessor agent-step-index)
   (turn :initarg :turn
         :reader agent-step-turn)
   (kind :initarg :kind
         :reader agent-step-kind)
   (status :initarg :status
           :initform :ok
           :reader agent-step-status)
   (condition :initarg :condition
              :initform nil
              :reader agent-step-condition))
  (:documentation "Base class for structured agent execution steps."))

(defmethod initialize-instance :after ((step <agent-step>) &key)
  (let ((turn (agent-step-turn step))
        (kind (agent-step-kind step))
        (status (agent-step-status step))
        (condition (agent-step-condition step)))
    (unless (and (integerp turn) (plusp turn))
      (error 'invalid-agent-configuration
             :reason (format nil "Step turn must be a positive integer, got ~S." turn)))
    (unless (and kind (symbolp kind))
      (error 'invalid-agent-configuration
             :reason (format nil "Step kind must be a non-nil symbol, got ~S." kind)))
    (unless (member status '(:ok :error :cancelled :unknown) :test #'eq)
      (error 'invalid-agent-configuration
             :reason
             (format nil "Step status must be :OK, :ERROR, :CANCELLED, or :UNKNOWN, got ~S."
                     status)))
    (unless (or (null condition) (typep condition 'error))
      (error 'invalid-agent-configuration
             :reason (format nil "Step condition must be NIL or an error condition, got ~S."
                             condition)))))

(defclass <model-step> (<agent-step>)
  ((request :initarg :request
            :initform nil
            :reader model-step-request)
   (response :initarg :response
             :initform nil
             :reader model-step-response))
  (:documentation "Trace step for one model completion call."))

(defun make-model-step (&key turn request response (status :ok) condition)
  "Create a <MODEL-STEP> with kind :MODEL-CALL."
  (check-type status (member :ok :error :cancelled :unknown))
  (unless (or (null response) (typep response '<completion-response>))
    (error 'invalid-agent-configuration
           :reason (format nil "Model step response must be NIL or a <COMPLETION-RESPONSE>, got ~S."
                           response)))
  (make-instance '<model-step>
                 :kind :model-call
                 :turn turn
                 :request request
                 :response response
                 :status status
                 :condition condition))

(defclass <tool-step> (<agent-step>)
  ((tool-call :initarg :tool-call
              :reader tool-step-tool-call)
   (arguments :initarg :arguments
              :initform nil
              :reader tool-step-arguments)
   (result :initarg :result
           :initform nil
           :reader tool-step-result))
  (:documentation "Trace step for one tool invocation and its observation."))

(defun make-tool-step (&key turn tool-call arguments result (status :ok) condition)
  "Create a <TOOL-STEP> with kind :TOOL-CALL."
  (check-type status (member :ok :error :cancelled :unknown))
  (check-type tool-call <tool-call>)
  (unless (or (null result) (stringp result))
    (error 'invalid-agent-configuration
           :reason (format nil "Tool step result must be NIL or a string, got ~S." result)))
  (make-instance '<tool-step>
                 :kind :tool-call
                 :turn turn
                 :tool-call tool-call
                 :arguments arguments
                 :result result
                 :status status
                 :condition condition))

;;; Event-to-trace projection

(defun %trace-event-key (event)
  (list (session-event-turn event) (session-event-step event)))

(defun %trace-builder-put (table key builder)
  (setf (gethash key table) builder))

(defun %trace-builder-update (table key function &rest args)
  (multiple-value-bind (builder present-p) (gethash key table)
    (when present-p
      (setf (gethash key table) (apply function builder args)))))

(defun %finalize-model-trace-step (builder end-event)
  (let* ((attempt-status (getf builder :attempt-status))
         (step-status (step-end-event-status end-event))
         (condition (or (step-end-event-condition end-event)
                        (and (not (eq step-status :ok))
                             (getf builder :attempt-condition))))
         (response (when (eq step-status :ok)
                     (getf builder :response))))
    (declare (ignore attempt-status))
    (make-model-step :turn (getf builder :turn)
                     :request (getf builder :request)
                     :response response
                     :status step-status
                     :condition condition)))

(defun %finalize-tool-trace-step (builder end-event)
  (let* ((tool-call (getf builder :tool-call))
         (arguments (or (getf builder :arguments)
                        (and tool-call (copy-list (tool-call-arguments tool-call)))))
         (tool-call-id (getf builder :tool-call-id))
         (tool-name (getf builder :tool-name)))
    (when (and (null tool-call) tool-call-id tool-name)
      (setf tool-call (make-tool-call :id tool-call-id
                                      :name tool-name
                                      :arguments (or arguments nil))))
    (when tool-call
      (make-tool-step :turn (getf builder :turn)
                      :tool-call tool-call
                      :arguments arguments
                      :result (getf builder :result)
                      :status (step-end-event-status end-event)
                      :condition (or (step-end-event-condition end-event)
                                     (getf builder :result-condition))))))

(defun %session-log-project-steps (log)
  (check-type log <session-log>)
  (let ((builders (make-hash-table :test #'equal))
        (steps '()))
    (flet ((add-step (step)
             (setf (agent-step-index step) (1+ (length steps)))
             (push step steps)))
      (dolist (event (session-log-events log))
        (cond
          ((typep event '<step-start-event>)
           (let ((key (%trace-event-key event)))
             (%trace-builder-put
              builders key
              (list :turn (session-event-turn event)
                    :step (session-event-step event)
                    :kind (step-start-event-kind event)
                    :request (step-start-event-request event)
                    :arguments nil
                    :tool-call nil
                    :result nil
                    :attempt-status nil
                    :attempt-response nil
                    :attempt-condition nil))))
          ((typep event '<assistant-attempt-end-event>)
           (%trace-builder-update
            builders (%trace-event-key event)
            (lambda (builder)
              (let ((status (assistant-attempt-end-event-status event)))
                (cond
                  ((eq status :ok)
                   (setf (getf builder :response)
                         (assistant-attempt-end-event-response event)
                         (getf builder :attempt-status) :ok
                         (getf builder :attempt-condition) nil))
                  (t
                   (setf (getf builder :response) nil
                         (getf builder :attempt-status) status
                         (getf builder :attempt-condition)
                         (assistant-attempt-end-event-condition event)))))
              builder)))
          ((typep event '<tool-call-event>)
           (%trace-builder-update
            builders (%trace-event-key event)
            (lambda (builder)
              (let ((call (tool-call-event-tool-call event)))
                (setf (getf builder :tool-call) call
                      (getf builder :arguments) (copy-list (tool-call-arguments call))
                      (getf builder :tool-call-id) (tool-call-id call)
                      (getf builder :tool-name) (tool-call-name call)))
              builder)))
          ((typep event '<permission-event>)
           (%trace-builder-update
            builders (%trace-event-key event)
            (lambda (builder)
              (setf (getf builder :tool-call-id)
                    (permission-event-tool-call-id event)
                    (getf builder :tool-name)
                    (permission-event-tool-id event))
              builder)))
          ((typep event '<approval-event>)
           (%trace-builder-update
            builders (%trace-event-key event)
            (lambda (builder)
              (setf (getf builder :tool-call-id)
                    (approval-event-tool-call-id event)
                    (getf builder :tool-name)
                    (approval-event-tool-id event))
              builder)))
          ((typep event '<tool-intent-event>)
           (%trace-builder-update
            builders (%trace-event-key event)
            (lambda (builder)
              (setf (getf builder :tool-call-id)
                    (tool-intent-event-tool-call-id event)
                    (getf builder :tool-name)
                    (tool-intent-event-tool-id event))
              builder)))
          ((typep event '<tool-result-event>)
           (%trace-builder-update
            builders (%trace-event-key event)
            (lambda (builder)
              (setf (getf builder :result)
                    (tool-result-event-observation event)
                    (getf builder :result-condition)
                    (tool-result-event-condition event)
                    (getf builder :tool-call-id)
                    (tool-result-event-tool-call-id event)
                    (getf builder :tool-name)
                    (tool-result-event-tool-name event))
              builder)))
          ((typep event '<step-end-event>)
           (let* ((key (%trace-event-key event))
                  (builder (gethash key builders)))
             (when builder
               (let ((step
                       (ecase (step-end-event-kind event)
                         (:model (%finalize-model-trace-step builder event))
                         (:tool (%finalize-tool-trace-step builder event)))))
                 (when step
                   (add-step step)))
               (remhash key builders)))))))
    (nreverse steps)))

(defclass <agent-trace> ()
  ((steps :initform (make-array 0 :adjustable t :fill-pointer 0)
          :reader %agent-trace-steps)
   (event-log :initarg :event-log
              :initform nil
              :accessor %agent-trace-event-log))
  (:documentation "Chronological structured trace of agent model and tool steps.

When attached to a <SESSION-LOG>, AGENT-TRACE-STEPS is projected from events.
Standalone traces retain the local step vector."))

(defun make-agent-trace (&key event-log)
  "Create an empty <AGENT-TRACE>, optionally projected from EVENT-LOG."
  (when event-log
    (check-type event-log <session-log>))
  (make-instance '<agent-trace> :event-log event-log))

(defun session-log-project-trace (log)
  "Project LOG into a fresh <AGENT-TRACE> of model and tool steps."
  (check-type log <session-log>)
  (let ((trace (make-instance '<agent-trace>)))
    (dolist (step (%session-log-project-steps log) trace)
      (vector-push-extend step (%agent-trace-steps trace)))))

(defclass <session-log-replay> ()
  ((log :initarg :log
        :reader %session-log-replay-log)
   (conversation :initarg :conversation
                 :reader %session-log-replay-conversation)
   (trace :initarg :trace
          :reader %session-log-replay-trace))
  (:documentation "Reconstructed conversation and trace derived from a session log."))

(defun replay-session-log (log)
  "Replay LOG into a fresh <SESSION-LOG-REPLAY> with derived conversation and trace."
  (check-type log <session-log>)
  (make-instance '<session-log-replay>
                 :log log
                 :conversation (session-log-conversation log)
                 :trace (session-log-project-trace log)))

(defun session-log-replay-log (replay)
  "Return the source log of REPLAY."
  (check-type replay <session-log-replay>)
  (%session-log-replay-log replay))

(defun session-log-replay-conversation (replay)
  "Return REPLAY's reconstructed <CONVERSATION>."
  (check-type replay <session-log-replay>)
  (%session-log-replay-conversation replay))

(defun session-log-replay-trace (replay)
  "Return REPLAY's reconstructed <AGENT-TRACE>."
  (check-type replay <session-log-replay>)
  (%session-log-replay-trace replay))

(defun %next-trace-step-number-for-turn (log turn)
  (let ((maximum 0))
    (dolist (event (session-log-events log) (1+ maximum))
      (when (and (eql (session-event-turn event) turn)
                 (session-event-step event))
        (setf maximum (max maximum (session-event-step event)))))))

(defun %append-trace-step-events (log step)
  (let* ((turn (agent-step-turn step))
         (step-number (%next-trace-step-number-for-turn log turn))
         (status (agent-step-status step))
         (condition (agent-step-condition step)))
    (cond
      ((typep step '<model-step>)
       (session-log-append
        log
        (make-step-start-event :turn turn :step step-number :kind :model
                               :request (model-step-request step)))
       (cond
         ((and (eq status :ok) (model-step-response step))
          (session-log-append
           log
           (make-assistant-attempt-start-event :turn turn :step step-number :attempt 1))
          (session-log-append
           log
           (make-assistant-attempt-end-event :turn turn :step step-number :attempt 1
                                             :status :ok
                                             :response (model-step-response step))))
         ((eq status :ok)
          (session-log-append
           log
           (make-assistant-attempt-start-event :turn turn :step step-number :attempt 1))
          ;; A trace step without a response cannot satisfy attempt-end :OK;
          ;; close with an explicit error condition if one is available.
          (session-log-append
           log
           (make-assistant-attempt-end-event
            :turn turn :step step-number :attempt 1
            :status :error
            :condition (or condition
                           (make-condition 'invalid-agent-configuration
                                           :reason "Manual OK model step has no response.")))))
         (t
          (session-log-append
           log
           (make-assistant-attempt-start-event :turn turn :step step-number :attempt 1))
          (session-log-append
           log
           (make-assistant-attempt-end-event
            :turn turn :step step-number :attempt 1
            :status (if (eq status :cancelled) :cancelled :error)
            :condition (or condition
                           (make-condition 'agent-cancelled
                                           :reason "Cancelled model step without condition."))))))
       (session-log-append
        log
        (make-step-end-event :turn turn :step step-number :kind :model
                             :status status :condition condition)))
      ((typep step '<tool-step>)
       (let* ((call (tool-step-tool-call step))
              (arguments (tool-step-arguments step))
              (call-id (tool-call-id call))
              (tool-name (tool-call-name call)))
         (session-log-append
          log
          (make-step-start-event :turn turn :step step-number :kind :tool))
         (session-log-append
          log
          (make-tool-call-event :turn turn :step step-number :tool-call call))
         (when arguments
           (session-log-append
            log
            (make-tool-intent-event :turn turn :step step-number
                                    :tool-call-id call-id :tool-id tool-name
                                    :arguments arguments)))
         (session-log-append
          log
          (make-tool-result-event
           :turn turn :step step-number
           :tool-call-id call-id :tool-name tool-name
           :observation (or (tool-step-result step) "")
           :status status
           :outcome (cond ((eq status :ok) :completed)
                          ((eq status :cancelled) :cancelled)
                          ((eq status :unknown) :unknown)
                          (t :error))
           :condition condition))
         (session-log-append
          log
          (make-step-end-event :turn turn :step step-number :kind :tool
                               :status status :condition condition))))
      (t
       (error 'invalid-agent-configuration
              :reason (format nil "Unsupported trace step ~S." step))))
    step))

(defun agent-trace-add-step (trace step)
  "Append STEP to TRACE, assign its 1-based INDEX, and return STEP.

For event-backed traces STEP is translated into session events so the trace
projection remains the source of truth."
  (check-type trace <agent-trace>)
  (check-type step <agent-step>)
  (let ((log (%agent-trace-event-log trace)))
    (if log
        (progn
          (%append-trace-step-events log step)
          (setf (agent-step-index step) (length (%session-log-project-steps log)))
          step)
        (progn
          (setf (agent-step-index step) (1+ (length (%agent-trace-steps trace))))
          (vector-push-extend step (%agent-trace-steps trace))
          step))))

(defun agent-trace-steps (trace)
  "Return TRACE's steps in chronological order as a fresh list."
  (check-type trace <agent-trace>)
  (let ((log (%agent-trace-event-log trace)))
    (if log
        (%session-log-project-steps log)
        (coerce (%agent-trace-steps trace) 'list))))

(defun agent-trace-length (trace)
  "Return the number of steps in TRACE."
  (check-type trace <agent-trace>)
  (length (agent-trace-steps trace)))

(defun agent-trace-clear (trace)
  "Remove all steps from TRACE and return TRACE.

Event-backed traces are append-only; clearing them signals
INVALID-AGENT-CONFIGURATION."
  (check-type trace <agent-trace>)
  (when (%agent-trace-event-log trace)
    (error 'invalid-agent-configuration
           :reason "Cannot clear an event-backed agent trace."))
  (setf (fill-pointer (%agent-trace-steps trace)) 0)
  trace)
