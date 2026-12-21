(in-package #:lisp-harness.session)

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

(defclass <session> ()
  ((id :initarg :id
       :reader session-id)
   (metadata :initarg :metadata
             :initform nil
             :reader %session-metadata)
   (messages :initarg :messages
             :initform nil
             :reader %session-messages)
   (steps :initarg :steps
          :initform nil
          :reader %session-steps))
  (:documentation "Immutable snapshot of conversation messages and agent trace steps.

Messages are chronological <MESSAGE> objects. Steps are chronological
<MODEL-STEP>/<TOOL-STEP> objects. Metadata is a property list of non-NIL symbol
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

(defmethod initialize-instance :after ((session <session>) &key)
  (let ((id (session-id session))
        (metadata (%session-metadata session))
        (messages (%session-messages session))
        (steps (%session-steps session)))
    (%validate-session-id id)
    (%validate-session-metadata metadata)
    (unless (and (%proper-list-p messages)
                 (every (lambda (message) (typep message '<message>)) messages))
      (error 'invalid-session
             :reason "Session messages must be a list of <MESSAGE> instances."))
    (unless (and (%proper-list-p steps)
                 (every (lambda (step)
                          (or (typep step '<model-step>)
                              (typep step '<tool-step>)))
                        steps))
      (error 'invalid-session
             :reason "Session steps must be a list of <MODEL-STEP> or <TOOL-STEP> instances."))
    (setf (slot-value session 'metadata) (copy-list metadata)
          (slot-value session 'messages) (copy-list messages)
          (slot-value session 'steps) (copy-list steps))))

(defun make-session (&key id metadata messages steps)
  "Create and validate an immutable <SESSION> snapshot.

ID must be a safe non-empty string. METADATA is an optional property list.
MESSAGES is a chronological list of <MESSAGE> objects. STEPS is a chronological
list of <MODEL-STEP>/<TOOL-STEP> objects."
  (make-instance '<session>
                 :id id
                 :metadata metadata
                 :messages messages
                 :steps steps))

(defun session-metadata (session)
  "Return a fresh copy of SESSION's metadata property list."
  (check-type session <session>)
  (copy-list (%session-metadata session)))

(defun session-messages (session)
  "Return SESSION's chronological messages as a fresh list."
  (check-type session <session>)
  (copy-list (%session-messages session)))

(defun session-steps (session)
  "Return SESSION's chronological steps as a fresh list."
  (check-type session <session>)
  (copy-list (%session-steps session)))

(defun session-message-count (session)
  "Return the number of messages in SESSION."
  (check-type session <session>)
  (length (%session-messages session)))

(defun session-step-count (session)
  "Return the number of trace steps in SESSION."
  (check-type session <session>)
  (length (%session-steps session)))
