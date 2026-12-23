(in-package #:ailh-orchestration)

;;; RFC-0005 agent group member model and lifecycle state helpers

(defparameter +agent-group-types+ '(:static :dynamic :hierarchical :peer)
  "Recognized RFC-0005 agent group types.")

(defparameter +agent-group-states+
  '(:created :initialized :active :draining :stopped :disposed)
  "Explicit RFC-0005 agent group lifecycle states.")

(defparameter +agent-group-transition-table+
  '((:created :initialized :disposed)
    (:initialized :active :stopped :disposed)
    (:active :draining :stopped :disposed)
    (:draining :stopped :disposed)
    (:stopped :disposed)
    (:disposed))
  "Allowed agent group lifecycle transitions.")

(defun %agent-group-invalid (reason)
  (error 'invalid-agent-group :reason reason))

(defun %agent-group-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %validate-agent-group-id (value description)
  (unless (%agent-group-id-p value)
    (%agent-group-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun valid-agent-group-transition-p
    (group-or-from &optional (old-or-to nil old-or-to-supplied-p) new)
  "Return true when an agent group may move to NEW from OLD.

Supports both (valid-agent-group-transition-p group old new) and
(valid-agent-group-transition-p old new)."
  (let* ((old (if (and old-or-to-supplied-p new) old-or-to group-or-from))
         (target (if (and old-or-to-supplied-p new) new old-or-to)))
    (cond
      ((or (not (member old +agent-group-states+ :test #'eq))
           (not (member target +agent-group-states+ :test #'eq)))
       nil)
      ((eq old target) t)
      (t (member target (cdr (assoc old +agent-group-transition-table+))
                 :test #'eq)))))

(defun %agent-group-transition-invalid (group from to &optional reason)
  (error 'invalid-agent-group-transition
         :group-id (if (typep group 'agent-group)
                       (agent-group-id group)
                       group)
         :from from :to to :reason reason))

(defclass agent-group-member ()
  ((agent-id :initarg :agent-id :reader agent-group-member-agent-id)
   (role :initarg :role :initform :worker :reader agent-group-member-role)
   (allowed-capabilities :initarg :allowed-capabilities :initform nil
                         :reader %agent-group-member-allowed-capabilities)
   (communication-policy :initarg :communication-policy :initform nil
                         :reader %agent-group-member-communication-policy)
   (task-assignment-policy :initarg :task-assignment-policy :initform nil
                           :reader %agent-group-member-task-assignment-policy)
   (metadata :initarg :metadata :initform nil
             :reader %agent-group-member-metadata))
  (:documentation "Explicit RFC-0005 agent group membership record."))

(defun make-agent-group-member (&key agent-id (role :worker) allowed-capabilities
                                     communication-policy task-assignment-policy
                                     metadata)
  "Create a validated immutable AGENT-GROUP-MEMBER."
  (%validate-agent-group-id agent-id "Agent group member agent-id")
  (unless (and role (symbolp role))
    (%agent-group-invalid
     (format nil "Agent group member role must be a non-NIL symbol, got ~S." role)))
  (unless (and (%proper-list-p allowed-capabilities)
               (every (lambda (capability)
                        (and capability (symbolp capability)))
                      allowed-capabilities))
    (%agent-group-invalid
     (format nil "Agent group member capabilities must be a symbol list, got ~S."
             allowed-capabilities)))
  (dolist (pair (list (cons "Communication policy" communication-policy)
                      (cons "Task assignment policy" task-assignment-policy)
                      (cons "Member metadata" metadata)))
    (%validate-metadata (cdr pair)
                        (lambda (reason) (%agent-group-invalid reason)))
    (%require-safe-data (cdr pair) (format nil "Agent group member ~A" (car pair))
                        (lambda (reason) (%agent-group-invalid reason))))
  (make-instance 'agent-group-member
                 :agent-id (%validate-agent-group-id
                            agent-id "Agent group member agent-id")
                 :role role
                 :allowed-capabilities (copy-list allowed-capabilities)
                 :communication-policy (%copy-data communication-policy)
                 :task-assignment-policy (%copy-data task-assignment-policy)
                 :metadata (%copy-data metadata)))

(defun agent-group-member-allowed-capabilities (member)
  "Return a fresh copy of MEMBER's allowed capabilities."
  (check-type member agent-group-member)
  (copy-list (%agent-group-member-allowed-capabilities member)))

(defun agent-group-member-communication-policy (member)
  "Return a fresh copy of MEMBER's communication policy."
  (check-type member agent-group-member)
  (%copy-data (%agent-group-member-communication-policy member)))

(defun agent-group-member-task-assignment-policy (member)
  "Return a fresh copy of MEMBER's task assignment policy."
  (check-type member agent-group-member)
  (%copy-data (%agent-group-member-task-assignment-policy member)))

(defun agent-group-member-metadata (member)
  "Return a fresh copy of MEMBER's metadata."
  (check-type member agent-group-member)
  (%copy-data (%agent-group-member-metadata member)))

(defun agent-group-member-to-plist (member)
  "Serialize MEMBER to a safe plist."
  (check-type member agent-group-member)
  (list :agent-id (agent-group-member-agent-id member)
        :role (agent-group-member-role member)
        :allowed-capabilities (agent-group-member-allowed-capabilities member)
        :communication-policy (agent-group-member-communication-policy member)
        :task-assignment-policy
        (agent-group-member-task-assignment-policy member)
        :metadata (agent-group-member-metadata member)))

(defun agent-group-member-from-plist (plist)
  "Deserialize a member plist."
  (unless (%plist-p plist)
    (%agent-group-invalid
     (format nil "Agent group member data must be a plist, got ~S." plist)))
  (make-agent-group-member
   :agent-id (getf plist :agent-id)
   :role (getf plist :role :worker)
   :allowed-capabilities (getf plist :allowed-capabilities nil)
   :communication-policy (getf plist :communication-policy nil)
   :task-assignment-policy (getf plist :task-assignment-policy nil)
   :metadata (getf plist :metadata nil)))

(defmethod coordination-member-data ((member agent-group-member))
  (let ((capabilities (%agent-group-member-allowed-capabilities member)))
    (list :agent-id (agent-group-member-agent-id member)
          :role (agent-group-member-role member)
          :allowed-capabilities (copy-list capabilities)
          :capabilities-restricted-p (and capabilities t)
          :supported-tasks nil
          :communication-policy
          (%copy-data (%agent-group-member-communication-policy member))
          :task-assignment-policy
          (%copy-data (%agent-group-member-task-assignment-policy member))
          :metadata (%copy-data (%agent-group-member-metadata member)))))
