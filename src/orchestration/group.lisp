(in-package #:ailh-orchestration)

;;; RFC-0005 agent group lifecycle and coordination

(defclass agent-group ()
  ((id :initarg :id :reader agent-group-id)
   (name :initarg :name :reader agent-group-name)
   (type :initarg :type :initform :static :reader agent-group-type)
   (members :initarg :members :initform nil :accessor %agent-group-members)
   (coordinator :initarg :coordinator :initform nil
                :accessor %agent-group-coordinator)
   (strategy :initarg :strategy :reader agent-group-strategy)
   (policy :initarg :policy :initform nil :reader %agent-group-policy)
   (metadata :initarg :metadata :initform nil
             :reader %agent-group-metadata)
   (state :initarg :state :initform :created :accessor %agent-group-state)
   (revision :initarg :revision :initform 1 :accessor %agent-group-revision)
   (target :initarg :target :initform nil :reader %agent-group-target)
   (lock :initform (make-lock :name "agent-group")
         :reader %agent-group-lock))
  (:documentation "RFC-0005 agent group with explicit membership, strategy, policy, and lifecycle."))

(defun %agent-group-normalize-member (agent)
  (cond
    ((typep agent 'agent-group-member) agent)
    ((typep agent 'agent-descriptor)
     (make-agent-group-member
      :agent-id (agent-descriptor-id agent)
      :role :worker
      :allowed-capabilities (agent-descriptor-capabilities agent)
      :metadata (let ((metadata (agent-descriptor-metadata agent)))
                  (append (list :descriptor-version (agent-descriptor-version agent)
                                :descriptor-content-hash
                                (agent-descriptor-content-hash agent))
                          metadata))))
    ((%plist-p agent)
     (let ((copy (%copy-data agent)))
       (make-agent-group-member
        :agent-id (or (getf copy :agent-id) (getf copy :id))
        :role (getf copy :role :worker)
        :allowed-capabilities (or (getf copy :allowed-capabilities)
                                  (getf copy :capabilities))
        :communication-policy (getf copy :communication-policy nil)
        :task-assignment-policy (getf copy :task-assignment-policy nil)
        :metadata (getf copy :metadata nil))))
    ((or (and agent (symbolp agent))
         (%orchestration-non-empty-string-p agent))
     (make-agent-group-member :agent-id agent))
    (t (%agent-group-invalid
        (format nil "Agent group member must be a member, descriptor, plist, or id, got ~S."
                agent)))))

(defun %coordination-strategy-from-definition (value default-kind)
  (cond
    ((null value) (make-coordination-strategy default-kind))
    ((typep value 'coordination-strategy) value)
    ((or (and value (symbolp value))
         (%orchestration-non-empty-string-p value))
     (make-coordination-strategy
      (if (stringp value)
          (intern (string-upcase value) :keyword)
          value)))
    ((%plist-p value)
     (let* ((kind (or (getf value :kind)
                      (getf value :strategy)
                      default-kind))
            (arguments '()))
       (when (%plist-has-key-p value :name)
         (setf arguments (append arguments (list :name (getf value :name)))))
       (when (%plist-has-key-p value :policy)
         (setf arguments (append arguments (list :policy (getf value :policy)))))
       (when (%plist-has-key-p value :blackboard)
         (setf arguments (append arguments
                                 (list :blackboard (getf value :blackboard)))))
       (apply #'make-coordination-strategy kind arguments)))
    (t (%agent-group-invalid
        (format nil "Agent group strategy must be a strategy, kind, or plist, got ~S."
                value)))))

(defun %default-group-strategy-kind (type)
  (case type
    (:hierarchical :hierarchical)
    (:dynamic :dynamic)
    (:peer :parallel)
    (otherwise :sequential)))

(defun agent-group-to-plist (group)
  "Serialize GROUP into a portable safe plist including membership, state, revision, and strategy definition."
  (check-type group agent-group)
  (with-lock ((%agent-group-lock group))
    (let* ((strategy (agent-group-strategy group))
           (strategy-data
             (when strategy
               (let ((data (list :name (coordination-strategy-name strategy)
                                 :kind (coordination-strategy-kind strategy)
                                 :policy (coordination-strategy-policy strategy))))
                 (when (typep strategy 'blackboard-coordination-strategy)
                   (let ((board (%blackboard-strategy-blackboard strategy)))
                     (when board
                       (setf data (append data
                                          (list :blackboard-id (blackboard-id board)))))))
                 data))))
      (list :id (agent-group-id group)
            :name (agent-group-name group)
            :type (agent-group-type group)
            :members (mapcar #'agent-group-member-to-plist
                             (%agent-group-members group))
            :coordinator (let ((coordinator (%agent-group-coordinator group)))
                           (if (stringp coordinator)
                               (copy-seq coordinator)
                               coordinator))
            :strategy strategy-data
            :policy (%copy-data (%agent-group-policy group))
            :metadata (%copy-data (%agent-group-metadata group))
            :state (%agent-group-state group)
            :revision (%agent-group-revision group)))))

(defun agent-group-from-plist (plist &key target blackboard)
  "Restore an AGENT-GROUP from a portable plist, preserving state and revision."
  (unless (%plist-p plist)
    (%agent-group-invalid
     (format nil "Agent group data must be a plist, got ~S." plist)))
  (let* ((state (or (getf plist :state) :created))
         (revision (or (getf plist :revision) 1))
         (strategy-data (getf plist :strategy))
         (effective-strategy
           (if (and blackboard (%plist-p strategy-data)
                    (getf strategy-data :blackboard-id))
               (append (list :blackboard blackboard) strategy-data)
               strategy-data)))
    (unless (member state +agent-group-states+ :test #'eq)
      (%agent-group-invalid
       (format nil "Agent group data state is invalid: ~S." state)))
    (unless (and (integerp revision) (plusp revision))
      (%agent-group-invalid
       (format nil "Agent group data revision must be a positive integer, got ~S."
               revision)))
    (let* ((members (mapcar (lambda (member-data)
                              (if (typep member-data 'agent-group-member)
                                  member-data
                                  (agent-group-member-from-plist member-data)))
                            (getf plist :members nil)))
           (group (make-agent-group
                   :id (getf plist :id)
                   :name (getf plist :name)
                   :type (getf plist :type :static)
                   :members members
                   :coordinator (getf plist :coordinator nil)
                   :strategy effective-strategy
                   :policy (getf plist :policy nil)
                   :metadata (getf plist :metadata nil))))
      (with-lock ((%agent-group-lock group))
        (setf (%agent-group-state group) state
              (%agent-group-revision group) revision
              (slot-value group 'target) target))
      group)))

(defun %agent-group-audit (group event &optional data)
  (let* ((target (%agent-group-target group))
         (snapshot (agent-group-to-plist group)))
    (when target
      (%append-extension
       target :agent-group
       (list :group-id (getf snapshot :id)
             :event event
             :state (getf snapshot :state)
             :revision (getf snapshot :revision)
             :data data
             :group snapshot))))
  group)

(defun make-agent-group (&key id name (type :static) members coordinator
                              strategy coordination-strategy policy metadata
                              target log handle)
  "Create a validated AGENT-GROUP in the :CREATED lifecycle state."
  (when (and log handle)
    (%agent-group-invalid "Specify at most one of :LOG or :HANDLE."))
  (let ((effective-target (or target log handle)))
    (when (and effective-target
               (not (or (typep effective-target 'session-log)
                        (typep effective-target 'session-handle))))
      (%agent-group-invalid
       (format nil "Agent group target must be NIL, a SESSION-LOG, or SESSION-HANDLE, got ~S."
               effective-target)))
    (let* ((effective-id (or id (format nil "group-~A" (gensym "GRP-"))))
           (normalized-type (if (and type (symbolp type))
                                (intern (string-upcase (symbol-name type)) :keyword)
                                type)))
      (%validate-agent-group-id effective-id "Agent group id")
      (unless (member normalized-type +agent-group-types+ :test #'eq)
        (%agent-group-invalid
         (format nil "Agent group type must be one of ~S, got ~S."
                 +agent-group-types+ type)))
      (unless (or (null name) (stringp name))
        (%agent-group-invalid
         (format nil "Agent group name must be NIL or a string, got ~S." name)))
      (%validate-metadata policy (lambda (reason) (%agent-group-invalid reason)))
      (%require-safe-data policy "Agent group policy"
                          (lambda (reason) (%agent-group-invalid reason)))
      (%validate-metadata metadata (lambda (reason) (%agent-group-invalid reason)))
      (%require-safe-data metadata "Agent group metadata"
                          (lambda (reason) (%agent-group-invalid reason)))
      (unless (or (null members) (%proper-list-p members))
        (%agent-group-invalid "Agent group members must be a proper list."))
      (let* ((normalized-members
               (mapcar #'%agent-group-normalize-member members))
             (seen (make-hash-table :test #'equal))
             (coordinator-id (and coordinator
                                  (%validate-agent-group-id coordinator
                                                            "Agent group coordinator")))
             (effective-strategy
               (progn
                 (when (and strategy coordination-strategy
                            (not (eq strategy coordination-strategy)))
                   (%agent-group-invalid
                    "Specify at most one conflicting :STRATEGY or :COORDINATION-STRATEGY."))
                 (or strategy coordination-strategy)))
             (strategy-object
               (%coordination-strategy-from-definition
                effective-strategy (%default-group-strategy-kind normalized-type))))
        (dolist (member normalized-members)
          (let ((member-id (agent-group-member-agent-id member)))
            (when (nth-value 1 (gethash member-id seen))
              (%agent-group-invalid
               (format nil "Duplicate agent group member ~S." member-id)))
            (setf (gethash member-id seen) member)))
        (when coordinator-id
          (unless (nth-value 1 (gethash coordinator-id seen))
            (%agent-group-invalid
             (format nil "Agent group coordinator ~S must be a group member."
                     coordinator-id))))
        (let ((group
                (make-instance 'agent-group
                               :id (%validate-agent-group-id effective-id "Agent group id")
                               :name (or name (if (stringp effective-id)
                                                  effective-id
                                                  (string-upcase (symbol-name effective-id))))
                               :type normalized-type
                               :members normalized-members
                               :coordinator coordinator-id
                               :strategy strategy-object
                               :policy (%copy-data policy)
                               :metadata (%copy-data metadata)
                               :state :created
                               :revision 1
                               :target effective-target)))
          (%agent-group-audit group :created (list :type normalized-type))
          group)))))

(defun agent-group-members (group)
  "Return GROUP's members in membership order."
  (check-type group agent-group)
  (with-lock ((%agent-group-lock group))
    (copy-list (%agent-group-members group))))

(defun agent-group-member-ids (group)
  "Return GROUP's member agent ids in membership order."
  (mapcar #'agent-group-member-agent-id (agent-group-members group)))

(defun find-agent-group-member (group agent-id)
  "Return GROUP's member record for AGENT-ID, or NIL."
  (check-type group agent-group)
  (%validate-agent-group-id agent-id "Agent id")
  (find agent-id (agent-group-members group)
        :key #'agent-group-member-agent-id :test #'equal))

(defun agent-group-coordinator (group)
  "Return GROUP's coordinator agent id, or NIL."
  (check-type group agent-group)
  (with-lock ((%agent-group-lock group))
    (let ((coordinator (%agent-group-coordinator group)))
      (if (stringp coordinator) (copy-seq coordinator) coordinator))))

(defun agent-group-policy (group)
  "Return a fresh copy of GROUP's policy plist."
  (check-type group agent-group)
  (%copy-data (%agent-group-policy group)))

(defun agent-group-metadata (group)
  "Return a fresh copy of GROUP's metadata plist."
  (check-type group agent-group)
  (%copy-data (%agent-group-metadata group)))

(defun agent-group-state (group)
  "Return GROUP's lifecycle state."
  (check-type group agent-group)
  (with-lock ((%agent-group-lock group))
    (%agent-group-state group)))

(defun agent-group-revision (group)
  "Return GROUP's monotonically increasing revision."
  (check-type group agent-group)
  (with-lock ((%agent-group-lock group))
    (%agent-group-revision group)))

(defun agent-group-active-p (group)
  "Return true when GROUP is :ACTIVE."
  (eq (agent-group-state group) :active))

(defun agent-group-stopped-p (group)
  "Return true when GROUP is :STOPPED or :DISPOSED."
  (member (agent-group-state group) '(:stopped :disposed) :test #'eq))

(defun agent-group-disposed-p (group)
  "Return true when GROUP is :DISPOSED."
  (eq (agent-group-state group) :disposed))

(defun %agent-group-mutability-error (group operation)
  (let ((state (%agent-group-state group))
        (type (agent-group-type group)))
    (unless (or (member state '(:created :initialized) :test #'eq)
                (and (eq state :active) (eq type :dynamic)))
      (%agent-group-invalid
       (format nil "Cannot ~A members of ~A agent group ~S in state ~S."
               operation type (agent-group-id group) state)))))

(defun add-agent-to-group (group agent &key (role nil role-supplied-p)
                                        allowed-capabilities
                                        communication-policy task-assignment-policy
                                        metadata)
  "Add AGENT to GROUP under membership and lifecycle rules; return GROUP."
  (check-type group agent-group)
  (let ((normalized
          (cond
            ((typep agent 'agent-group-member)
             (if (or role-supplied-p allowed-capabilities communication-policy
                     task-assignment-policy metadata)
                 (make-agent-group-member
                  :agent-id (agent-group-member-agent-id agent)
                  :role (if role-supplied-p role (agent-group-member-role agent))
                  :allowed-capabilities
                  (or allowed-capabilities
                      (agent-group-member-allowed-capabilities agent))
                  :communication-policy
                  (or communication-policy
                      (agent-group-member-communication-policy agent))
                  :task-assignment-policy
                  (or task-assignment-policy
                      (agent-group-member-task-assignment-policy agent))
                  :metadata (or metadata (agent-group-member-metadata agent)))
                 agent))
            ((typep agent 'agent-descriptor)
             (let ((member (%agent-group-normalize-member agent)))
               (if (or role-supplied-p allowed-capabilities communication-policy
                       task-assignment-policy metadata)
                   (make-agent-group-member
                    :agent-id (agent-group-member-agent-id member)
                    :role (if role-supplied-p role (agent-group-member-role member))
                    :allowed-capabilities
                    (or allowed-capabilities
                        (agent-group-member-allowed-capabilities member))
                    :communication-policy
                    (or communication-policy
                        (agent-group-member-communication-policy member))
                    :task-assignment-policy
                    (or task-assignment-policy
                        (agent-group-member-task-assignment-policy member))
                    :metadata (or metadata (agent-group-member-metadata member)))
                   member)))
            (t
             (let ((base (cond
                           ((%plist-p agent)
                            (let ((copy (%copy-data agent)))
                              (list :agent-id (or (getf copy :agent-id)
                                                  (getf copy :id))
                                    :role (getf copy :role :worker)
                                    :allowed-capabilities
                                    (or (getf copy :allowed-capabilities)
                                        (getf copy :capabilities))
                                    :communication-policy
                                    (getf copy :communication-policy nil)
                                    :task-assignment-policy
                                    (getf copy :task-assignment-policy nil)
                                    :metadata (getf copy :metadata nil))))
                           (t (list :agent-id agent)))))
               (make-agent-group-member
                :agent-id (getf base :agent-id)
                :role (if role-supplied-p role (getf base :role :worker))
                :allowed-capabilities
                (or allowed-capabilities (getf base :allowed-capabilities))
                :communication-policy
                (or communication-policy (getf base :communication-policy nil))
                :task-assignment-policy
                (or task-assignment-policy (getf base :task-assignment-policy nil))
                :metadata (or metadata (getf base :metadata nil))))))))
    (let ((agent-id (agent-group-member-agent-id normalized)))
      (with-lock ((%agent-group-lock group))
        (%agent-group-mutability-error group "add")
        (when (find agent-id (%agent-group-members group)
                    :key #'agent-group-member-agent-id :test #'equal)
          (%agent-group-invalid
           (format nil "Agent ~S is already a member of group ~S."
                   agent-id (agent-group-id group))))
        (setf (%agent-group-members group)
              (append (%agent-group-members group) (list normalized)))
        (when (and (null (%agent-group-coordinator group))
                   (eq (agent-group-member-role normalized) :coordinator))
          (setf (%agent-group-coordinator group) agent-id))
        (incf (%agent-group-revision group)))
      (%agent-group-audit group :member-added
                          (list :agent-id agent-id
                                :role (agent-group-member-role normalized)))
      group)))

(defun remove-agent-from-group (group agent)
  "Remove AGENT (id or member) from GROUP; return GROUP."
  (check-type group agent-group)
  (let* ((agent-id (cond
                     ((typep agent 'agent-group-member)
                      (agent-group-member-agent-id agent))
                     (t (%validate-agent-group-id agent "Agent id")))))
    (with-lock ((%agent-group-lock group))
      (%agent-group-mutability-error group "remove")
      (let ((member (find agent-id (%agent-group-members group)
                          :key #'agent-group-member-agent-id :test #'equal)))
        (unless member
          (%agent-group-invalid
           (format nil "Agent ~S is not a member of group ~S."
                   agent-id (agent-group-id group))))
        (setf (%agent-group-members group)
              (remove member (%agent-group-members group) :test #'eq))
        (when (equal agent-id (%agent-group-coordinator group))
          (setf (%agent-group-coordinator group) nil))
        (incf (%agent-group-revision group))))
    (%agent-group-audit group :member-removed (list :agent-id agent-id))
    group))

(defun transition-agent-group (group target-state &key reason)
  "Transition GROUP to TARGET-STATE using the explicit RFC-0005 lifecycle table."
  (check-type group agent-group)
  (unless (member target-state +agent-group-states+ :test #'eq)
    (%agent-group-invalid
     (format nil "Unknown agent group state ~S." target-state)))
  (with-lock ((%agent-group-lock group))
    (let ((current (%agent-group-state group)))
      (unless (valid-agent-group-transition-p current target-state)
        (%agent-group-transition-invalid group current target-state reason))
      (unless (eq current target-state)
        (setf (%agent-group-state group) target-state)
        (incf (%agent-group-revision group)))))
  (%agent-group-audit group target-state
                      (list :reason reason
                            :destroyed-members nil))
  group)

(defun initialize-agent-group (group)
  "Move GROUP from :CREATED to :INITIALIZED."
  (transition-agent-group group :initialized :reason "initialize"))

(defun start-agent-group (group)
  "Start GROUP, driving it through initialization to :ACTIVE."
  (check-type group agent-group)
  (let ((state (agent-group-state group)))
    (cond
      ((eq state :active) group)
      ((eq state :created)
       (transition-agent-group group :initialized :reason "start")
       (transition-agent-group group :active :reason "start"))
      ((eq state :initialized)
       (transition-agent-group group :active :reason "start"))
      (t (with-lock ((%agent-group-lock group))
           (%agent-group-transition-invalid group state :active "start"))))))

(defun drain-agent-group (group &key reason)
  "Move an :ACTIVE group into :DRAINING."
  (transition-agent-group group :draining :reason reason))

(defun stop-agent-group (group &key reason)
  "Stop GROUP without destroying its member agent definitions."
  (check-type group agent-group)
  (let ((state (agent-group-state group)))
    (cond
      ((eq state :stopped) group)
      ((eq state :active)
       (transition-agent-group group :draining :reason (or reason "stop"))
       (transition-agent-group group :stopped :reason (or reason "stop")))
      ((eq state :draining)
       (transition-agent-group group :stopped :reason (or reason "stop")))
      ((eq state :created)
       (transition-agent-group group :initialized :reason (or reason "stop"))
       (transition-agent-group group :stopped :reason (or reason "stop")))
      ((eq state :initialized)
       (transition-agent-group group :stopped :reason (or reason "stop")))
      (t (with-lock ((%agent-group-lock group))
           (%agent-group-transition-invalid group state :stopped reason))))))

(defun dispose-agent-group (group &key reason)
  "Dispose GROUP. Member agent definitions are not destroyed."
  (check-type group agent-group)
  (let ((state (agent-group-state group)))
    (if (eq state :disposed)
        group
        (transition-agent-group group :disposed :reason reason))))

(defun agent-group-report (group)
  "Return a deterministic portable report for GROUP."
  (check-type group agent-group)
  (with-lock ((%agent-group-lock group))
    (let ((strategy (agent-group-strategy group)))
      (list :id (agent-group-id group)
            :name (agent-group-name group)
            :type (agent-group-type group)
            :state (%agent-group-state group)
            :revision (%agent-group-revision group)
            :coordinator
            (let ((coordinator (%agent-group-coordinator group)))
              (if (stringp coordinator) (copy-seq coordinator) coordinator))
            :members (mapcar #'agent-group-member-to-plist
                             (%agent-group-members group))
            :strategy (and strategy
                           (list :name (coordination-strategy-name strategy)
                                 :kind (coordination-strategy-kind strategy)
                                 :policy (coordination-strategy-policy strategy)))
            :policy (%copy-data (%agent-group-policy group))
            :metadata (%copy-data (%agent-group-metadata group))))))

;;; Group coordination integration

(defun coordinate-agent-group (group task &optional context)
  "Run GROUP's coordination strategy for TASK using GROUP members and policy."
  (check-type group agent-group)
  (unless (agent-group-active-p group)
    (%agent-group-invalid
     (format nil "Agent group ~S must be ACTIVE before coordination, current state is ~S."
             (agent-group-id group) (agent-group-state group))))
  (let* ((context (or context '()))
         (target (%agent-group-target group))
         (effective-context
           (%coordination-context-put
            (%coordination-context-put
             (%coordination-context-put
              (%coordination-context-put context
                                         :group-id (agent-group-id group))
              :group-policy (agent-group-policy group))
             :coordinator (agent-group-coordinator group))
            :members (agent-group-members group))))
    (when (and target (null (%coordination-event-target effective-context)))
      (setf effective-context
            (%coordination-context-put effective-context :event-log target)))
    (let ((run (run-coordination-strategy
                (agent-group-strategy group) task effective-context)))
      (append (list :group-id (agent-group-id group)
                    :group-state (agent-group-state group))
              run))))
