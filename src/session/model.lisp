(in-package #:ailh-session)

(defun %proper-list-p (object)
  (let ((slow object)
        (fast object))
    (loop
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast)
            slow (cdr slow))
      (when (eq slow fast)
        (return nil)))))

(defun %valid-session-id-p (session-id)
  (and (stringp session-id)
       (plusp (length session-id))
       (<= (length session-id) 128)
       (not (string= session-id "."))
       (not (string= session-id ".."))
       (every (lambda (character)
                (or (char<= #\a character #\z)
                    (char<= #\A character #\Z)
                    (char<= #\0 character #\9)
                    (member character '(#\- #\_ #\.) :test #'char=)))
              session-id)))

(defun %validate-session-id (session-id)
  (unless (%valid-session-id-p session-id)
    (error 'invalid-session-id
           :reason
           (format nil
                   "Session id must be a non-empty string of at most 128 ASCII letters, digits, '-', '_', or '.', got ~S."
                   session-id)))
  session-id)

(defparameter +session-domain-states+
  '(:created :active :idle :closed :archived)
  "RFC-0010 Session aggregate lifecycle states.")

(defparameter +session-terminal-states+
  '(:closed :archived)
  "Session states that reject new execution references unless explicitly allowed.")

(defparameter +session-transition-table+
  '((:created :active :closed)
    (:active :idle :closed)
    (:idle :active :closed)
    (:closed :archived))
  "Allowed RFC-0010 Session transitions.")

(defun session-state-p (state)
  "Return true when STATE is a canonical Session state."
  (member state +session-domain-states+ :test #'eq))

(defun session-terminal-state-p (state)
  "Return true when STATE rejects execution references by default."
  (member state +session-terminal-states+ :test #'eq))

(defun valid-session-transition-p (session-or-from &optional (old-or-to nil old-or-to-supplied-p) new)
  "Return true when a Session may transition between states."
  (let* ((old (if (and old-or-to-supplied-p new) old-or-to session-or-from))
         (target (if (and old-or-to-supplied-p new) new old-or-to)))
    (cond
      ((or (not (session-state-p old)) (not (session-state-p target))) nil)
      ((eq old target) t)
      (t (member target (cdr (assoc old +session-transition-table+)) :test #'eq)))))

(defclass session ()
  ((id :initarg :id
       :initarg :session-id
       :reader session-id)
   (metadata :initarg :metadata
             :initform nil
             :reader %session-metadata)
   (messages :initarg :messages
             :initform nil
             :reader %session-messages)
   (steps :initarg :steps
          :initform nil
          :reader %session-steps)
   (state :initarg :state
          :initform :created
          :reader %session-domain-state)
   (participants :initarg :participants
                 :initform nil
                 :reader %session-participants)
   (agent-ids :initarg :agent-ids
              :initform nil
              :reader %session-agent-ids)
   (run-ids :initarg :run-ids
            :initform nil
            :reader %session-run-ids)
   (task-ids :initarg :task-ids
             :initform nil
             :reader %session-task-ids)
   (workspace-ids :initarg :workspace-ids
                  :initform nil
                  :reader %session-workspace-ids)
   (history-ref :initarg :history-ref
                :initform nil
                :reader %session-history-ref)
   (history :initarg :history
            :initform nil
            :reader %session-history)
   (created-at :initarg :created-at
               :initform nil
               :reader %session-created-at)
   (updated-at :initarg :updated-at
               :initform nil
               :reader %session-updated-at)
   (closed-at :initarg :closed-at
              :initform nil
              :reader %session-closed-at)
   (version :initarg :version
            :initform 1
            :reader %session-version))
  (:documentation "Immutable snapshot of conversation messages and agent trace steps.

Messages are chronological MESSAGE objects. Steps are chronological
MODEL-STEP/TOOL-STEP objects. Metadata is a property list of non-NIL symbol
keys to arbitrary values. Readers return fresh top-level lists."))

(defun %validate-session-metadata (metadata)
  (unless (and (%proper-list-p metadata) (evenp (length metadata)))
    (error 'invalid-session
           :reason (format nil "Session metadata must be a property list, got ~S." metadata)))
  (loop for (key nil) on metadata by #'cddr
        do (unless (and key (symbolp key))
             (error 'invalid-session
                    :reason (format nil "Session metadata key ~S must be a non-nil symbol." key))))
  metadata)

(defmethod initialize-instance :after ((session session) &key)
  (let ((id (session-id session))
        (metadata (%session-metadata session))
        (messages (%session-messages session))
        (steps (%session-steps session)))
    (%validate-session-id id)
    (%validate-session-metadata metadata)
    (unless (and (%proper-list-p messages)
                 (every (lambda (message) (typep message 'message)) messages))
      (error 'invalid-session
             :reason "Session messages must be a list of MESSAGE instances."))
    (unless (and (%proper-list-p steps)
                 (every (lambda (step)
                          (or (typep step 'model-step)
                              (typep step 'tool-step)))
                        steps))
      (error 'invalid-session
             :reason "Session steps must be a list of MODEL-STEP or TOOL-STEP instances."))
    (setf (slot-value session 'metadata) (copy-list metadata)
          (slot-value session 'messages) (copy-list messages)
          (slot-value session 'steps) (copy-list steps))))

(defun make-session (&key (id nil id-supplied-p) session-id
                            metadata messages steps state participants agent-ids
                            run-ids task-ids workspace-ids history-ref history
                            created-at updated-at closed-at (version 1))
  "Create and validate a SESSION entity or immutable snapshot.

ID must be a safe non-empty string. METADATA is an optional property list.
MESSAGES is a chronological list of MESSAGE objects. STEPS is a chronological
list of MODEL-STEP/TOOL-STEP objects. RFC-0010 aggregate keywords populate the
Session lifecycle and cross-entity stable references."
  (let ((id (if id-supplied-p id session-id)))
    (unless (or (null state) (session-state-p state))
      (error 'invalid-session
             :reason (format nil "Session state must be one of ~S, got ~S."
                             +session-domain-states+ state)))
    (unless (and (integerp version) (plusp version))
      (error 'invalid-session
             :reason (format nil "Session version must be a positive integer, got ~S."
                             version)))
    (make-instance 'session
                   :id id
                   :metadata metadata
                   :messages messages
                   :steps steps
                   :state (or state :created)
                   :participants (copy-list participants)
                   :agent-ids (copy-list agent-ids)
                   :run-ids (copy-list run-ids)
                   :task-ids (copy-list task-ids)
                   :workspace-ids (copy-list workspace-ids)
                   :history-ref history-ref
                   :history (copy-tree history)
                   :created-at (or created-at (platform-universal-time))
                   :updated-at (or updated-at created-at (platform-universal-time))
                   :closed-at closed-at
                   :version version)))

(defun session-metadata (session)
  "Return a fresh copy of SESSION's metadata property list."
  (check-type session session)
  (copy-list (%session-metadata session)))

(defun session-messages (session)
  "Return SESSION's chronological messages as a fresh list."
  (check-type session session)
  (copy-list (%session-messages session)))

(defun session-steps (session)
  "Return SESSION's chronological steps as a fresh list."
  (check-type session session)
  (copy-list (%session-steps session)))

(defun session-message-count (session)
  "Return the number of messages in SESSION."
  (check-type session session)
  (length (%session-messages session)))

(defun session-step-count (session)
  "Return the number of trace steps in SESSION."
  (check-type session session)
  (length (%session-steps session)))
(defun session-state (session)
  "Return SESSION's lifecycle state."
  (check-type session session)
  (%session-domain-state session))

(defun session-participants (session)
  "Return a fresh copy of SESSION participants."
  (check-type session session)
  (copy-tree (%session-participants session)))

(defun session-agent-ids (session)
  "Return a fresh copy of SESSION agent ids."
  (check-type session session)
  (copy-list (%session-agent-ids session)))

(defun session-run-ids (session)
  "Return a fresh copy of SESSION associated Run ids."
  (check-type session session)
  (copy-list (%session-run-ids session)))

(defun session-task-ids (session)
  "Return a fresh copy of SESSION associated Task ids."
  (check-type session session)
  (copy-list (%session-task-ids session)))

(defun session-workspace-ids (session)
  "Return a fresh copy of SESSION associated Workspace ids."
  (check-type session session)
  (copy-list (%session-workspace-ids session)))

(defun session-history-ref (session)
  "Return SESSION's history reference."
  (check-type session session)
  (%session-history-ref session))

(defun session-history (session)
  "Return a fresh copy of SESSION's domain history entries."
  (check-type session session)
  (copy-tree (%session-history session)))

(defun session-created-at (session)
  "Return SESSION creation timestamp."
  (check-type session session)
  (%session-created-at session))

(defun session-updated-at (session)
  "Return SESSION update timestamp."
  (check-type session session)
  (%session-updated-at session))

(defun session-closed-at (session)
  "Return SESSION close timestamp, or NIL."
  (check-type session session)
  (%session-closed-at session))

(defun session-version (session)
  "Return SESSION optimistic concurrency version."
  (check-type session session)
  (%session-version session))
