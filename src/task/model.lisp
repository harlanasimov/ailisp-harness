(in-package #:ailh-task)

(defparameter +task-states+
  '(:created :pending :ready :running :completed :failed :cancelled :blocked)
  "RFC-0010 Task lifecycle states.")

(defparameter +task-terminal-states+
  '(:completed)
  "Terminal Task state. Failed and cancelled tasks may reopen under an explicit retry policy.")

(defparameter +task-retryable-states+
  '(:failed :cancelled)
  "Task states that may return to :READY when an explicit retry policy allows it.")

(defparameter +task-transition-table+
  '((:created :pending :ready :blocked :cancelled)
    (:pending :ready :blocked :cancelled)
    (:ready :running :blocked :cancelled)
    (:running :completed :failed :cancelled :blocked)
    (:blocked :ready :cancelled :failed)
    (:failed :ready)
    (:cancelled :ready))
  "Allowed RFC-0010 Task transitions; completed is terminal.")

(defun %proper-list-p (object)
  (let ((slow object) (fast object))
    (loop
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast) slow (cdr slow))
      (when (eq slow fast) (return nil)))))

(defun %plist-p (object)
  (and (%proper-list-p object) (evenp (length object))))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %valid-task-id-p (value)
  (and (%non-empty-string-p value)
       (<= (length value) 256)
       (every (lambda (character)
                (or (graphic-char-p character)
                    (not (member character '(#\Newline #\Return #\Tab) :test #'char=))))
              value)
       (not (member value '("." "..") :test #'string=))))

(defun %timestamps ()
  (values (platform-universal-time) (platform-universal-time)))

(defun %copy-data (value)
  (cond
    ((null value) nil)
    ((stringp value) (copy-seq value))
    ((consp value) (cons (%copy-data (car value)) (%copy-data (cdr value))))
    ((and (symbolp value) value) value)
    ((or (numberp value) (characterp value) (pathnamep value)) value)
    ((vectorp value) (copy-seq value))
    (t value)))

(defun %safe-data-p (value)
  (cond
    ((null value) t)
    ((or (keywordp value) (eq value t)) t)
    ((and (symbolp value) value) t)
    ((or (stringp value) (realp value) (characterp value)) t)
    ((and (vectorp value) (not (stringp value)))
     (every #'%safe-data-p value))
    ((consp value)
     (and (%proper-list-p value) (every #'%safe-data-p value)))
    (t nil)))

(defun %require-safe-data (value description)
  (unless (%safe-data-p value)
    (error 'invalid-task
           :reason (format nil "~A must contain only safe data, got ~S."
                           description value)))
  (%copy-data value))

(defun %validate-task-id (id description)
  (unless (%valid-task-id-p id)
    (error 'invalid-task
           :reason (format nil "~A must be a non-empty safe string, got ~S."
                           description id)))
  (copy-seq id))

(defun %validate-task-id-list (values description &key allow-nil)
  (let ((values (if (and allow-nil (null values)) nil values)))
    (unless (and (%proper-list-p values)
                 (every #'%valid-task-id-p values))
      (error 'invalid-task
             :reason (format nil "~A must be a list of non-empty safe string ids, got ~S."
                             description values)))
    (remove-duplicates (copy-list values) :test #'string=)))

(defun %validate-plist (value description)
  (unless (%plist-p value)
    (error 'invalid-task
           :reason (format nil "~A must be a property list, got ~S."
                           description value)))
  (loop for (key nil) on value by #'cddr
        do (unless (and key (symbolp key))
             (error 'invalid-task
                    :reason (format nil "~A key ~S must be a non-nil symbol."
                                    description key))))
  (copy-list value))

(defun %validate-requirements (value)
  (cond
    ((null value) nil)
    ((and (%proper-list-p value) (every #'%safe-data-p value)) (%copy-data value))
    ((stringp value) (copy-seq value))
    (t (error 'invalid-task
              :reason (format nil "Task requirements must be a string or safe list, got ~S."
                              value)))))

(defun %validate-criteria (value)
  (cond
    ((null value) nil)
    ((functionp value) (list value))
    ((and (%proper-list-p value) (every (lambda (criterion)
                                          (or (functionp criterion)
                                              (%safe-data-p criterion)))
                                        value))
     (mapcar (lambda (criterion)
               (if (functionp criterion) criterion (%copy-data criterion)))
             value))
    (t (error 'invalid-task
              :reason (format nil "Task completion criteria must be a proper list of safe criteria or predicates, got ~S."
                              value)))))

(defun %validate-retry-policy (value)
  (cond
    ((null value) nil)
    ((eq value t) t)
    ((%plist-p value) (%validate-plist value "Task retry policy"))
    ((and (symbolp value) value) value)
    (t (error 'invalid-task
              :reason (format nil "Task retry policy must be NIL, T, a symbol, or a plist, got ~S."
                              value)))))

(defun %validate-provenance (value description)
  (cond
    ((null value) nil)
    ((%plist-p value) (%validate-plist value description))
    ((stringp value) (copy-seq value))
    (t (error 'invalid-task
              :reason (format nil "~A must be NIL, a string, or a plist, got ~S."
                              description value)))))

(defun task-state-p (state)
  "Return true when STATE is a canonical RFC-0010 Task state."
  (member state +task-states+ :test #'eq))

(defun task-terminal-state-p (state)
  "Return true when STATE is terminal for normal Task execution."
  (member state +task-terminal-states+ :test #'eq))

(defun task-retryable-state-p (state)
  "Return true when STATE may reopen under an explicit retry policy."
  (member state +task-retryable-states+ :test #'eq))

(defun valid-task-transition-p (task-or-from &optional (old-or-to nil old-or-to-supplied-p) new)
  "Return true when a Task may transition between states.

Supports both (valid-task-transition-p task old new) and
(valid-task-transition-p old new)."
  (let* ((old (if (and old-or-to-supplied-p new) old-or-to task-or-from))
         (target (if (and old-or-to-supplied-p new) new old-or-to)))
    (cond
      ((or (not (task-state-p old)) (not (task-state-p target))) nil)
      ((eq old target) t)
      (t (member target (cdr (assoc old +task-transition-table+)) :test #'eq)))))

(defun task-transition-reason (from to)
  "Return a human-readable reason when FROM -> TO is invalid, or NIL."
  (unless (valid-task-transition-p from to)
    (format nil "Task cannot transition from ~S to ~S." from to)))

(defun %depends-on-ids (task)
  (slot-value task 'depends-on))

(defun %task-reaches-p (records start target visited)
  (cond
    ((string= start target) t)
    ((member start visited :test #'string=) nil)
    (t
     (let ((task (find start records :key #'task-id :test #'string=)))
       (when task
         (some (lambda (dependency)
                 (%task-reaches-p records dependency target
                                  (cons start visited)))
               (%depends-on-ids task)))))))

(defun task-dependency-cycle-p (task-id depends-on tasks)
  "Return true when adding TASK-ID -> DEPENDS-ON creates a cycle in TASKS."
  (let ((records (remove task-id tasks :key #'task-id :test #'string=)))
    (or (member task-id depends-on :test #'string=)
        (some (lambda (dependency)
                (or (string= dependency task-id)
                    (%task-reaches-p records dependency task-id nil)))
              depends-on))))

(defclass task ()
  ((task-id :initarg :task-id :initarg :id :reader task-id)
   (state :initarg :state :initform :created :reader %task-state)
   (objective :initarg :objective :reader task-objective)
   (description :initarg :description :initform nil :reader task-description)
   (owner :initarg :owner :initform nil :reader task-owner)
   (assignee :initarg :assignee :initform nil :reader %task-assignee)
   (requirements :initarg :requirements :initform nil :reader task-requirements)
   (depends-on :initarg :depends-on :initform nil :reader %task-depends-on)
   (completion-criteria :initarg :completion-criteria :initform nil
                        :reader task-completion-criteria)
   (run-ids :initarg :run-ids :initform nil :reader %task-run-ids)
   (result-ref :initarg :result-ref :initform nil :reader %task-result-ref)
   (artifact-refs :initarg :artifact-refs :initform nil :reader %task-artifact-refs)
   (retry-policy :initarg :retry-policy :initform nil :reader task-retry-policy)
   (workspace-id :initarg :workspace-id :initform nil :reader task-workspace-id)
   (session-id :initarg :session-id :initform nil :reader task-session-id)
   (created-at :initarg :created-at :reader %task-created-at)
   (updated-at :initarg :updated-at :reader %task-updated-at)
   (version :initarg :version :initform 1 :reader %task-version)
   (metadata :initarg :metadata :initform nil :reader %task-metadata)
   (failure-reason :initarg :failure-reason :initform nil
                   :reader %task-failure-reason))
  (:documentation "RFC-0010 Task entity; state is independent from Run execution."))

(defclass task-record (task)
  ()
  (:documentation "Compatibility name for a Task entity record."))

(defun make-task (&key (task-id nil task-id-supplied-p) id state objective
                       description owner assignee requirements depends-on
                       completion-criteria run-ids result-ref artifact-refs
                       retry-policy workspace-id session-id created-at
                       updated-at (version 1) metadata failure-reason)
  "Create and validate an RFC-0010 TASK entity."
  (let* ((id (if task-id-supplied-p task-id id))
         (state (or state :created))
         (now (platform-universal-time))
         (created (or created-at now))
         (updated (or updated-at created)))
    (%validate-task-id id "Task id")
    (unless (task-state-p state)
      (error 'invalid-task
             :reason (format nil "Task state must be one of ~S, got ~S."
                             +task-states+ state)))
    (unless (%non-empty-string-p objective)
      (error 'invalid-task
             :reason (format nil "Task objective must be a non-empty string, got ~S."
                             objective)))
    (unless (or (null description) (stringp description))
      (error 'invalid-task
             :reason (format nil "Task description must be NIL or a string, got ~S."
                             description)))
    (dolist (entry (list (list owner "Task owner")
                         (list assignee "Task assignee")))
      (unless (or (null (first entry)) (%non-empty-string-p (first entry))
                  (and (symbolp (first entry)) (first entry) (not (eq (first entry) t))))
        (error 'invalid-task
               :reason (format nil "~A must be NIL, a non-empty string, or a symbol, got ~S."
                               (second entry) (first entry)))))
    (unless (and (integerp version) (plusp version))
      (error 'invalid-task
             :reason (format nil "Task version must be a positive integer, got ~S."
                             version)))
    (unless (or (null workspace-id) (%valid-task-id-p workspace-id))
      (error 'invalid-task
             :reason (format nil "Task workspace id must be NIL or a safe string, got ~S."
                             workspace-id)))
    (unless (or (null session-id) (%valid-task-id-p session-id))
      (error 'invalid-task
             :reason (format nil "Task session id must be NIL or a safe string, got ~S."
                             session-id)))
    (let ((dependencies (%validate-task-id-list depends-on "Task depends-on" :allow-nil t)))
      (make-instance 'task-record
                     :task-id (copy-seq id)
                     :state state
                     :objective (copy-seq objective)
                     :description (when description (copy-seq description))
                     :owner (if (stringp owner) (copy-seq owner) owner)
                     :assignee (if (stringp assignee) (copy-seq assignee) assignee)
                     :requirements (%validate-requirements requirements)
                     :depends-on dependencies
                     :completion-criteria (%validate-criteria completion-criteria)
                     :run-ids (%validate-task-id-list run-ids "Task run-ids" :allow-nil t)
                     :result-ref (%require-safe-data result-ref "Task result-ref")
                     :artifact-refs (%validate-task-id-list artifact-refs
                                                           "Task artifact-refs" :allow-nil t)
                     :retry-policy (%validate-retry-policy retry-policy)
                     :workspace-id (when workspace-id (copy-seq workspace-id))
                     :session-id (when session-id (copy-seq session-id))
                     :created-at created
                     :updated-at updated
                     :version version
                     :metadata (%validate-plist metadata "Task metadata")
                     :failure-reason (when failure-reason
                                       (copy-seq (princ-to-string failure-reason)))))))

(defun make-task-record (&rest arguments)
  "Compatibility constructor delegating to MAKE-TASK."
  (apply #'make-task arguments))

(defun task-status (task)
  "Compatibility accessor for TASK state."
  (check-type task task)
  (task-state task))

(defun task-state (task)
  "Return TASK's lifecycle state."
  (check-type task task)
  (%task-state task))

(defun task-assignee (task)
  "Return TASK's assignee."
  (check-type task task)
  (let ((value (%task-assignee task)))
    (if (stringp value) (copy-seq value) value)))

(defun task-run-ids (task)
  "Return a fresh copy of TASK's associated Run ids."
  (check-type task task)
  (copy-list (slot-value task 'run-ids)))

(defun task-depends-on (task)
  "Return a fresh copy of TASK's dependency ids."
  (check-type task task)
  (copy-list (slot-value task 'depends-on)))

(defun task-artifact-refs (task)
  "Return a fresh copy of TASK's artifact references."
  (check-type task task)
  (copy-list (slot-value task 'artifact-refs)))

(defun task-result-ref (task)
  "Return a fresh copy of TASK's result reference."
  (check-type task task)
  (%copy-data (slot-value task 'result-ref)))

(defun task-metadata (task)
  "Return a fresh copy of TASK's metadata plist."
  (check-type task task)
  (copy-list (slot-value task 'metadata)))

(defun task-version (task)
  "Return TASK's optimistic concurrency version."
  (check-type task task)
  (%task-version task))

(defun task-created-at (task)
  "Return TASK's creation timestamp."
  (check-type task task)
  (%task-created-at task))

(defun task-updated-at (task)
  "Return TASK's last update timestamp."
  (check-type task task)
  (%task-updated-at task))

(defun task-failure-reason (task)
  "Return TASK's recorded failure reason, or NIL."
  (check-type task task)
  (let ((reason (%task-failure-reason task)))
    (when reason (copy-seq reason))))

(defun %copy-task (task &key state objective description owner assignee
                                 requirements depends-on completion-criteria
                                 run-ids result-ref artifact-refs retry-policy
                                 workspace-id session-id created-at updated-at
                                 version metadata failure-reason)
  (make-instance 'task-record
                 :task-id (copy-seq (task-id task))
                 :state (or state (task-state task))
                 :objective (copy-seq (or objective (task-objective task)))
                 :description (when (or description (task-description task))
                                (copy-seq (or description (task-description task))))
                 :owner (or owner (task-owner task))
                 :assignee (or assignee (task-assignee task))
                 :requirements (%copy-data (or requirements (task-requirements task)))
                 :depends-on (copy-list (or depends-on (task-depends-on task)))
                 :completion-criteria (%copy-data
                                       (or completion-criteria
                                           (task-completion-criteria task)))
                 :run-ids (copy-list (or run-ids (task-run-ids task)))
                 :result-ref (%copy-data (or result-ref (task-result-ref task)))
                 :artifact-refs (copy-list (or artifact-refs (task-artifact-refs task)))
                 :retry-policy (%copy-data (or retry-policy (task-retry-policy task)))
                 :workspace-id (or workspace-id (task-workspace-id task))
                 :session-id (or session-id (task-session-id task))
                 :created-at (or created-at (task-created-at task))
                 :updated-at (or updated-at (platform-universal-time))
                 :version (or version (task-version task))
                 :metadata (or metadata (task-metadata task))
                 :failure-reason (or failure-reason (task-failure-reason task))))

(defun %plist-ref-equal-p (a b)
  (equal a b))

(defun task-completion-criterion-satisfied-p (criterion result)
  "Return true when CRITERION is satisfied by RESULT.

CRITERION may be a predicate function, a keyword/symbol flag, a string key,
a plist descriptor (:key/:field/:expected/:predicate), or a (key . value) pair."
  (cond
    ((null criterion) t)
    ((eq criterion t) t)
    ((functionp criterion)
     (handler-case (not (null (funcall criterion result)))
       (error () nil)))
    ((or (symbolp criterion) (stringp criterion))
     (cond
       ((and (%plist-p result)
             (loop for (key value) on result by #'cddr
                   thereis (and (equal key criterion) value)))
        t)
       ((%plist-p result)
        (loop for (key value) on result by #'cddr
              thereis (and (or (equal value criterion)
                               (and (stringp key) (stringp criterion)
                                    (string-equal key criterion)))
                           value)))
       ((stringp result) (string-equal result (princ-to-string criterion)))
       (t nil)))
    ((%plist-p criterion)
     (let ((predicate (getf criterion :predicate))
           (key (or (getf criterion :key) (getf criterion :field)))
           (expected (getf criterion :expected))
           (expected-supplied-p (not (null (or (member :expected criterion)
                                                (member :equals criterion)))))
           (equals (getf criterion :equals)))
       (cond
         (predicate (handler-case
                        (not (null (funcall predicate result)))
                      (error () nil)))
         (key
          (let* ((value (when (%plist-p result)
                          (getf result key)))
                 (matched (if expected-supplied-p
                              (%plist-ref-equal-p value
                                                  (if (member :expected criterion)
                                                      expected
                                                      equals))
                              (not (null value)))))
            matched))
         (t (every (lambda (pair)
                     (and (consp pair)
                          (%plist-p result)
                          (not (null (getf result (car pair))))))
                   (loop for (key value) on criterion by #'cddr
                         collect (list key value)))))))
    ((and (consp criterion) (not (%plist-p criterion)))
     (if (null (cdr criterion))
         (task-completion-criterion-satisfied-p (car criterion) result)
         (let* ((key (car criterion))
                (expected (cdr criterion))
                (value (when (%plist-p result) (getf result key))))
           (if (consp expected)
               (member value expected :test #'equal)
               (equal value expected)))))
    (t nil)))

(defun task-completion-criteria-satisfied-p (criteria result)
  "Return true when every completion CRITERION is satisfied by RESULT."
  (every (lambda (criterion)
           (task-completion-criterion-satisfied-p criterion result))
         criteria))

(defun task-to-plist (task)
  "Serialize TASK to a detached safe plist."
  (check-type task task)
  (list :task-id (task-id task)
        :state (task-state task)
        :objective (task-objective task)
        :description (task-description task)
        :owner (task-owner task)
        :assignee (task-assignee task)
        :requirements (%copy-data (task-requirements task))
        :depends-on (task-depends-on task)
        :completion-criteria (%copy-data (task-completion-criteria task))
        :run-ids (task-run-ids task)
        :result-ref (task-result-ref task)
        :artifact-refs (task-artifact-refs task)
        :retry-policy (%copy-data (task-retry-policy task))
        :workspace-id (task-workspace-id task)
        :session-id (task-session-id task)
        :created-at (task-created-at task)
        :updated-at (task-updated-at task)
        :version (task-version task)
        :metadata (task-metadata task)
        :failure-reason (task-failure-reason task)))

(defun task-from-plist (plist)
  "Deserialize a Task plist."
  (unless (%plist-p plist)
    (error 'invalid-task
           :reason (format nil "Task plist must be a property list, got ~S." plist)))
  (make-task :task-id (or (getf plist :task-id) (getf plist :id))
             :state (getf plist :state :created)
             :objective (or (getf plist :objective) (getf plist :title))
             :description (getf plist :description nil)
             :owner (getf plist :owner nil)
             :assignee (getf plist :assignee nil)
             :requirements (getf plist :requirements nil)
             :depends-on (getf plist :depends-on nil)
             :completion-criteria (getf plist :completion-criteria nil)
             :run-ids (getf plist :run-ids nil)
             :result-ref (getf plist :result-ref nil)
             :artifact-refs (getf plist :artifact-refs nil)
             :retry-policy (getf plist :retry-policy nil)
             :workspace-id (getf plist :workspace-id nil)
             :session-id (getf plist :session-id nil)
             :created-at (getf plist :created-at nil)
             :updated-at (getf plist :updated-at nil)
             :version (getf plist :version 1)
             :metadata (getf plist :metadata nil)
             :failure-reason (getf plist :failure-reason nil)))

(defun task-describe (task)
  "Return a detached diagnostic plist for TASK."
  (task-to-plist task))
