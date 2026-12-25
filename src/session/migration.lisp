(in-package #:ailh-session)

;;; Version-1 session snapshot persistence compatibility (data-format import only)

(defconstant +session-storage-format-version+ 2
  "Durable event-session storage format version.")

(defun encode-session-snapshot (session)
  "Encode SESSION as a version-1 S-expression snapshot datum.

Retained for persisted version-1 session data compatibility."
  (check-type session session)
  (%encode-session-data session))

(defun decode-session-snapshot (form)
  "Decode a version-1 snapshot datum into a SESSION.

Retained for persisted version-1 session data compatibility."
  (%decode-session-data form))

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

;;; Event-session generation model

(defclass session-generation ()
  ((id :initarg :id
       :reader session-generation-id)
   (metadata :initarg :metadata
             :initform nil
             :reader %session-generation-metadata)
   (number :initarg :number
           :reader session-generation-number)
   (log :initarg :log
        :reader session-generation-log))
  (:documentation "Immutable numbered generation of a durable session event log."))

(defun make-session-generation (&key id metadata (number 0) log)
  "Create a validated SESSION-GENERATION."
  (%validate-session-id id)
  (%validate-session-metadata-composition metadata)
  (unless (and (integerp number) (>= number 0))
    (error 'invalid-session
           :reason (format nil "Session generation must be a non-negative integer, got ~S."
                           number)))
  (check-type log session-log)
  (make-instance 'session-generation
                 :id id
                 :metadata (copy-list metadata)
                 :number number
                 :log log))

(defun session-generation-metadata (generation)
  "Return a fresh copy of GENERATION's metadata plist."
  (check-type generation session-generation)
  (copy-list (%session-generation-metadata generation)))

(defun %session-generation-payload (id metadata number events-form)
  (list :version +session-storage-format-version+
        :id id
        :metadata metadata
        :generation number
        :events events-form))

(defun encode-session-generation (generation &key (checksum-p t))
  "Encode GENERATION as a deterministic version-2 S-expression datum."
  (check-type generation session-generation)
  (unless (member checksum-p '(t nil))
    (error 'invalid-session-data
           :reason (format nil "Checksum flag must be T or NIL, got ~S." checksum-p)))
  (let ((payload
          (%session-generation-payload
           (session-generation-id generation)
           (session-generation-metadata generation)
           (session-generation-number generation)
           (mapcar #'encode-session-event
                   (session-log-events (session-generation-log generation))))))
    (if checksum-p
        (append (list :ailisp-harness-session)
                payload
                (list :checksum (%session-checksum payload)))
        (append (list :ailisp-harness-session) payload))))

(defun decode-session-generation (form)
  "Decode and validate a version-2 SESSION-GENERATION datum."
  (handler-case
      (let ((plist (%require-tag form :ailisp-harness-session "session generation")))
        (unless (eql (getf plist :version) +session-storage-format-version+)
          (%invalid-data
           (format nil "Expected session storage version ~D, got ~S."
                   +session-storage-format-version+ (getf plist :version))))
        (let* ((id (getf plist :id))
               (metadata (getf plist :metadata))
               (number (getf plist :generation))
               (events-form (getf plist :events))
               (payload (%session-generation-payload
                         id metadata number events-form)))
          (when (%plist-has-key-p plist :checksum)
            (unless (%checksum-matches-p payload (getf plist :checksum))
              (%invalid-data "Session generation checksum mismatch.")))
          (unless (%proper-list-p events-form)
            (%invalid-data (format nil "Session generation :EVENTS must be a list, got ~S."
                                   events-form)))
          (let ((log (make-session-log
                      :events (mapcar #'decode-session-event events-form))))
            (make-session-generation :id id :metadata metadata
                                     :number number :log log))))
    (invalid-session-data (condition)
      (error condition))
    (error (condition)
      (%invalid-data (format nil "Could not decode session generation: ~A" condition)))))

;;; Snapshot to event-log conversion

(defun %snapshot-model-step-events (step step-number)
  (let* ((turn (agent-step-turn step))
         (status (agent-step-status step))
         (condition (agent-step-condition step))
         (request (model-step-request step))
         (response (model-step-response step))
         (attempt-events
           (cond
             ((and (eq status :ok) response)
              (list (make-assistant-attempt-start-event
                     :turn turn :step step-number :attempt 1)
                    (make-assistant-attempt-end-event
                     :turn turn :step step-number :attempt 1
                     :status :ok :response response)))
             ((and (eq status :error) condition)
              (list (make-assistant-attempt-start-event
                     :turn turn :step step-number :attempt 1)
                    (make-assistant-attempt-end-event
                     :turn turn :step step-number :attempt 1
                     :status :error :condition condition)))
             ((and (eq status :cancelled) condition)
              (list (make-assistant-attempt-start-event
                     :turn turn :step step-number :attempt 1)
                    (make-assistant-attempt-end-event
                     :turn turn :step step-number :attempt 1
                     :status :cancelled :condition condition)))
             (t nil))))
    (append
     (list (make-step-start-event :turn turn :step step-number
                                  :kind :model :request request))
     attempt-events
     (list (make-step-end-event :turn turn :step step-number
                                :kind :model :status status
                                :condition condition)))))

(defun %snapshot-tool-outcome (status)
  (case status
    (:ok :completed)
    (:cancelled :cancelled)
    (:unknown :unknown)
    (otherwise :error)))

(defun %snapshot-tool-step-events (step step-number &optional tool-message)
  (let* ((turn (agent-step-turn step))
         (status (agent-step-status step))
         (condition (agent-step-condition step))
         (original-call (tool-step-tool-call step))
         (trace-arguments (tool-step-arguments step))
         (effective-arguments
           (if trace-arguments
               (copy-list trace-arguments)
               (copy-list (tool-call-arguments original-call))))
         (call (make-tool-call :id (tool-call-id original-call)
                               :name (tool-call-name original-call)
                               :arguments effective-arguments))
         (observation
           (cond
             ((tool-step-result step) (tool-step-result step))
             (tool-message (message-content tool-message))
             (t ""))))
    (append
     (list (make-step-start-event :turn turn :step step-number :kind :tool)
           (make-tool-call-event :turn turn :step step-number :tool-call call))
     (when effective-arguments
       (list (make-tool-intent-event
              :turn turn :step step-number
              :tool-call-id (tool-call-id call)
              :tool-id (tool-call-name call)
              :arguments effective-arguments)))
     (list (make-tool-result-event
            :turn turn :step step-number
            :tool-call-id (tool-call-id call)
            :tool-name (tool-call-name call)
            :observation observation
            :status status
            :outcome (%snapshot-tool-outcome status)
            :condition condition)
           (make-step-end-event :turn turn :step step-number
                                :kind :tool :status status
                                :condition condition)))))

(defun session-log-from-snapshot (session)
  "Convert a version-1 SESSION snapshot into a fresh event log.

The conversion interleaves assistant/tool messages with corresponding model and
tool steps so derived messages and trace match the snapshot. Retained for
persisted version-1 session data compatibility."
  (check-type session session)
  (let ((log (make-session-log))
        (steps (copy-list (session-steps session)))
        (step-table (make-hash-table :test #'eql)))
    (loop for message in (session-messages session)
          do (case (message-role message)
               (:assistant
                (when (and steps (typep (first steps) 'model-step))
                  (let* ((step (pop steps))
                         (turn (agent-step-turn step))
                         (number (1+ (gethash turn step-table 0))))
                    (setf (gethash turn step-table) number)
                    (dolist (event (%snapshot-model-step-events step number))
                      (session-log-append log event))))
                (session-log-append
                 log
                 (make-message-event :message message :delivery :normal)))
               (:tool
                (if (and steps (typep (first steps) 'tool-step))
                    (let* ((step (pop steps))
                           (turn (agent-step-turn step))
                           (number (1+ (gethash turn step-table 0))))
                      (setf (gethash turn step-table) number)
                      (dolist (event (%snapshot-tool-step-events step number message))
                        (session-log-append log event)))
                    (session-log-append
                     log
                     (make-message-event :message message :delivery :normal))))
               (otherwise
                (session-log-append
                 log
                 (make-message-event :message message :delivery :normal)))))
    (loop for step in steps
          do (let* ((turn (agent-step-turn step))
                    (number (1+ (gethash turn step-table 0))))
               (setf (gethash turn step-table) number)
               (cond
                 ((typep step 'model-step)
                  (dolist (event (%snapshot-model-step-events step number))
                    (session-log-append log event)))
                 ((typep step 'tool-step)
                  (dolist (event (%snapshot-tool-step-events step number))
                    (session-log-append log event))))))
    log))

;;; Adjacent migrations

(defun %session-form-version (form)
  (let ((plist (%require-tag form :ailisp-harness-session "session data")))
    (let ((version (getf plist :version)))
      (unless (and (integerp version) (plusp version))
        (error 'invalid-session-migration
               :reason (format nil "Session version must be a positive integer, got ~S."
                               version)))
      version)))

(defun migrate-session-data (form &key (target-version +session-storage-format-version+))
  "Migrate session FORM adjacently to TARGET-VERSION.

Version 1 snapshots migrate to version 2 event generations. Non-adjacent or
unsupported version jumps signal UNSUPPORTED-SESSION-VERSION."
  (unless (and (integerp target-version) (plusp target-version))
    (error 'invalid-session-migration
           :reason (format nil "Target version must be a positive integer, got ~S."
                           target-version)))
  (let ((version (%session-form-version form)))
    (cond
      ((> version +session-storage-format-version+)
       (error 'unsupported-session-version
              :reason (format nil "Source version ~D is newer than supported version ~D."
                              version +session-storage-format-version+)))
      ((= version target-version)
       (cond
         ((= version +session-storage-format-version+)
          (let* ((generation (decode-session-generation form))
                 (plist (%require-tag form :ailisp-harness-session "session data"))
                 (checksum-p (%plist-has-key-p plist :checksum)))
            (encode-session-generation generation :checksum-p checksum-p)))
         (t
          (decode-session-snapshot form)
          form)))
      ((= version 1)
       (if (= target-version 2)
           (let* ((session (decode-session-snapshot form))
                  (generation
                    (make-session-generation
                     :id (session-id session)
                     :metadata (session-metadata session)
                     :number 0
                     :log (session-log-from-snapshot session))))
             (encode-session-generation generation))
           (error 'unsupported-session-version
                  :reason (format nil "No adjacent migration path from version ~D to ~D."
                                  version target-version))))
      (t
       (error 'unsupported-session-version
              :reason (format nil "No adjacent migration path from version ~D to ~D."
                              version target-version))))))
