(in-package #:ailh-session)

(defun session-from-agent (session-id agent &key metadata)
  "Capture AGENT's current conversation and trace as a SESSION.

The session is a snapshot: later conversation or trace changes on AGENT do not
affect it."
  (check-type agent agent)
  (make-session :id session-id
                :metadata metadata
                :messages (conversation-messages (agent-conversation agent))
                :steps (agent-trace-steps (agent-trace agent))))

(defun restore-session-conversation (session)
  "Return a fresh CONVERSATION containing SESSION's messages in order."
  (check-type session session)
  (make-conversation :messages (session-messages session)))

(defun %clone-step (step)
  (cond
    ((typep step 'model-step)
     (make-model-step :turn (agent-step-turn step)
                      :request (model-step-request step)
                      :response (model-step-response step)
                      :status (agent-step-status step)
                      :condition (agent-step-condition step)))
    ((typep step 'tool-step)
     (make-tool-step :turn (agent-step-turn step)
                     :tool-call (tool-step-tool-call step)
                     :arguments (copy-list (tool-step-arguments step))
                     :result (tool-step-result step)
                     :status (agent-step-status step)
                     :condition (agent-step-condition step)))
    (t
     (error 'invalid-session
            :reason (format nil "Unsupported session step ~S." step)))))

(defun restore-session-trace (session)
  "Return a fresh AGENT-TRACE-LOG reconstructed from SESSION's steps.

Steps are cloned and assigned chronological 1-based indexes by the trace."
  (check-type session session)
  (let ((trace (make-agent-trace)))
    (dolist (step (session-steps session) trace)
      (agent-trace-add-step trace (%clone-step step)))))

(defclass session-replay ()
  ((session-id :initarg :session-id
               :reader %session-replay-session-id)
   (metadata :initarg :metadata
             :initform nil
             :reader %session-replay-metadata)
   (conversation :initarg :conversation
                 :reader %session-replay-conversation)
   (trace :initarg :trace
          :reader %session-replay-trace)
   (plugin-composition-report :initarg :plugin-composition-report
                              :initform nil
                              :reader %session-replay-plugin-composition-report))
  (:documentation "Reconstructed agent state from a persisted session."))

(defun replay-session (session)
  "Replay SESSION into a fresh SESSION-REPLAY with conversation and trace.

Recorded plugin composition metadata is validated/migrated; malformed
composition signals INVALID-SESSION-PLUGIN-COMPOSITION, and missing
composition metadata from an older persisted session is reported as a
:LEGACY-UNRECORDED data migration."
  (check-type session session)
  (let* ((metadata (session-metadata session))
         (report (session-plugin-composition-report
                  (getf metadata +session-plugin-composition-metadata-key+))))
    (make-instance 'session-replay
                   :session-id (session-id session)
                   :metadata metadata
                   :conversation (restore-session-conversation session)
                   :trace (restore-session-trace session)
                   :plugin-composition-report report)))

(defun session-replay-session-id (replay)
  "Return the id of the session replayed in REPLAY."
  (check-type replay session-replay)
  (%session-replay-session-id replay))

(defun session-replay-metadata (replay)
  "Return a fresh copy of REPLAY's session metadata."
  (check-type replay session-replay)
  (copy-list (%session-replay-metadata replay)))

(defun session-replay-plugin-composition-report (replay)
  "Return REPLAY's plugin composition validation/migration report."
  (check-type replay session-replay)
  (copy-tree (%session-replay-plugin-composition-report replay)))

(defun session-replay-conversation (replay)
  "Return REPLAY's reconstructed CONVERSATION."
  (check-type replay session-replay)
  (%session-replay-conversation replay))

(defun session-replay-trace (replay)
  "Return REPLAY's reconstructed AGENT-TRACE-LOG."
  (check-type replay session-replay)
  (%session-replay-trace replay))

(defun session-summary (session)
  "Return a deterministic inspection plist describing SESSION."
  (check-type session session)
  (let ((model-count 0)
        (tool-count 0)
        (error-count 0))
    (dolist (step (session-steps session))
      (when (typep step 'model-step)
        (incf model-count))
      (when (typep step 'tool-step)
        (incf tool-count))
      (when (eq (agent-step-status step) :error)
        (incf error-count)))
    (list :id (session-id session)
          :metadata (session-metadata session)
          :message-count (session-message-count session)
          :step-count (session-step-count session)
          :model-step-count model-count
          :tool-step-count tool-count
          :error-step-count error-count)))

(defun describe-session (session &optional (stream *standard-output*))
  "Write a human-readable description of SESSION to STREAM and return SESSION."
  (check-type session session)
  (let ((summary (session-summary session)))
    (format stream
            "Session ~S~%  metadata: ~S~%  messages: ~D~%  steps: ~D (model=~D, tool=~D, error=~D)~%"
            (getf summary :id)
            (getf summary :metadata)
            (getf summary :message-count)
            (getf summary :step-count)
            (getf summary :model-step-count)
            (getf summary :tool-step-count)
            (getf summary :error-step-count)))
  session)
