(in-package #:ailh-workflow)

;;; Versioned workflow activity graph definitions

(defparameter +workflow-activity-kinds+
  '(:agent :handler :function :transform :tool :subworkflow :loop
    :timer :signal :external-event :approval :human-task :compensation))

(defclass workflow-activity ()
  ((id :initarg :id :reader workflow-activity-id)
   (description :initarg :description :initform "" :reader workflow-activity-description)
   (kind :initarg :kind :initform :agent :reader workflow-activity-kind)
   (prompt :initarg :prompt :initform nil :reader workflow-activity-prompt)
   (handler :initarg :handler :initform nil :reader %workflow-activity-handler)
   (depends-on :initarg :depends-on :initform nil :reader %workflow-activity-depends-on)
   (condition :initarg :condition :initform nil :reader %workflow-activity-condition)
   (max-attempts :initarg :max-attempts :initform 1
                 :reader workflow-activity-max-attempts)
   (retry-delay :initarg :retry-delay :initform 0
                :reader workflow-activity-retry-delay)
   (retry-if :initarg :retry-if :initform nil :reader %workflow-activity-retry-if)
   (timeout :initarg :timeout :initform nil :reader workflow-activity-timeout)
   (compensation :initarg :compensation :initform nil
                 :reader %workflow-activity-compensation)
   (skill-id :initarg :skill-id :initform nil :reader workflow-activity-skill-id)
   (max-turns :initarg :max-turns :initform nil :reader workflow-activity-max-turns)
   (output-parser :initarg :output-parser :initform nil
                  :reader %workflow-activity-output-parser)
   (metadata :initarg :metadata :initform nil :reader %workflow-activity-metadata)
   (due-at :initarg :due-at :initform nil :reader workflow-activity-due-at)
   (signal-id :initarg :signal-id :initform nil :reader workflow-activity-signal-id)
   (approval-id :initarg :approval-id :initform nil :reader workflow-activity-approval-id)
   (approval-expires-at :initarg :approval-expires-at :initform nil
                        :reader workflow-activity-approval-expires-at)
   (run-after-skip-p :initarg :run-after-skip-p :initform nil
                     :reader workflow-activity-run-after-skip-p)
   (output :initarg :output :initform nil :reader workflow-activity-output)
   (retry-policy :initarg :retry-policy :initform nil
                 :reader workflow-activity-retry-policy)
   (max-iterations :initarg :max-iterations :initform nil
                   :reader workflow-activity-max-iterations)
   (until :initarg :until :initform nil :reader %workflow-activity-until)
   (subworkflow-id :initarg :subworkflow-id :initform nil
                   :reader workflow-activity-subworkflow-id)
   (tool-id :initarg :tool-id :initform nil :reader workflow-activity-tool-id)
   (agent :initarg :agent :initform nil :reader workflow-activity-agent)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader %workflow-activity-idempotency-key)
   (runtime-workflow-id :initarg :runtime-workflow-id :initform nil
                        :reader %workflow-activity-runtime-workflow-id)
   (runtime-step-id :initarg :runtime-step-id :initform nil
                    :reader %workflow-activity-runtime-step-id)
   (attempt :initarg :attempt :initform 0 :reader %workflow-activity-attempt)
   (activity-status :initarg :activity-status :initform nil
                    :reader %workflow-activity-status)
   (input-reference :initarg :input-reference :initform nil
                    :reader %workflow-activity-input-reference)
   (result-reference :initarg :result-reference :initform nil
                     :reader %workflow-activity-result-reference)
   (external-reference :initarg :external-reference :initform nil
                       :reader %workflow-activity-external-reference)
   (started-at :initarg :started-at :initform nil
               :reader %workflow-activity-started-at)
   (completed-at :initarg :completed-at :initform nil
                 :reader %workflow-activity-completed-at))
  (:documentation "One node in a versioned DAG workflow definition, and the durable activity representation."))

(defun %activity-invalid (reason)
  (error 'invalid-workflow-activity :reason reason))

(defun %activity-callable (value description)
  (%normalize-callable value description
                       (lambda (reason)
                         (error 'invalid-workflow-activity :reason reason))))

(defun make-workflow-activity (&key id (description "") (kind :agent) prompt
                                    handler depends-on condition
                                    (max-attempts 1) (retry-delay 0)
                                    retry-if retry-policy timeout compensation
                                    skill-id max-turns output-parser metadata
                                    due-at signal-id approval-id
                                    approval-expires-at run-after-skip-p output
                                    max-iterations until subworkflow-id tool-id
                                    agent idempotency-key runtime-workflow-id
                                    runtime-step-id (attempt 0) activity-status
                                    input-reference result-reference
                                    external-reference started-at completed-at)
  "Create and validate a WORKFLOW-ACTIVITY."
  (flet ((invalid (reason) (%activity-invalid reason)))
    (unless (and id (symbolp id))
      (invalid (format nil "Activity id must be a non-NIL symbol, got ~S." id)))
    (unless (stringp description)
      (invalid (format nil "Activity description must be a string, got ~S." description)))
    (unless (member kind +workflow-activity-kinds+ :test #'eq)
      (invalid (format nil "Activity kind must be one of ~S, got ~S."
                       +workflow-activity-kinds+ kind)))
    (unless (and (%proper-list-p depends-on)
                 (every (lambda (dependency) (and dependency (symbolp dependency)))
                        depends-on))
      (invalid (format nil "Activity dependencies must be a list of non-NIL symbols, got ~S."
                       depends-on)))
    (when (member id depends-on :test #'eq)
      (invalid "Activity cannot depend on itself."))
    (unless (or (null prompt) (stringp prompt))
      (invalid (format nil "Activity prompt must be NIL or a string, got ~S." prompt)))
    (when (and (eq kind :agent) (not (stringp prompt)))
      (invalid "Agent activities require a string :PROMPT."))
    (unless (and (integerp max-attempts) (plusp max-attempts))
      (invalid (format nil "Activity max attempts must be a positive integer, got ~S."
                       max-attempts)))
    (unless (and (realp retry-delay) (>= retry-delay 0))
      (invalid (format nil "Activity retry delay must be a non-negative real, got ~S."
                       retry-delay)))
    (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
      (invalid (format nil "Activity timeout must be NIL or a positive real, got ~S."
                       timeout)))
    (unless (or (null skill-id) (and (symbolp skill-id) skill-id))
      (invalid (format nil "Activity skill id must be NIL or a non-NIL symbol, got ~S."
                       skill-id)))
    (unless (or (null max-turns) (and (integerp max-turns) (plusp max-turns)))
      (invalid (format nil "Activity max turns must be NIL or a positive integer, got ~S."
                       max-turns)))
    (when (and due-at (not (and (realp due-at) (>= due-at 0))))
      (invalid (format nil "Timer activity due-at must be a non-negative real, got ~S."
                       due-at)))
    (when (and (eq kind :timer) (null due-at))
      (invalid "Timer activities require :DUE-AT."))
    (unless (or (null signal-id) (and signal-id (symbolp signal-id)))
      (invalid (format nil "Signal id must be NIL or a non-NIL symbol, got ~S." signal-id)))
    (when (and (eq kind :signal) (null signal-id))
      (invalid "Signal activities require :SIGNAL-ID."))
    (unless (or (null approval-id)
                (and approval-id (symbolp approval-id))
                (%orchestration-non-empty-string-p approval-id))
      (invalid (format nil "Approval id must be NIL, a symbol, or non-empty string, got ~S."
                       approval-id)))
    (when (and approval-expires-at
               (not (and (realp approval-expires-at) (>= approval-expires-at 0))))
      (invalid (format nil "Approval expiry must be NIL or a non-negative real, got ~S."
                       approval-expires-at)))
    (unless (or (null output) (stringp output))
      (invalid (format nil "Activity output must be NIL or a string, got ~S." output)))
    (when (and max-iterations
               (not (and (integerp max-iterations) (plusp max-iterations))))
      (invalid (format nil "Loop max iterations must be NIL or a positive integer, got ~S."
                       max-iterations)))
    (when (and subworkflow-id
               (not (or (symbolp subworkflow-id)
                        (%orchestration-non-empty-string-p subworkflow-id))))
      (invalid (format nil "Subworkflow id must be NIL, a symbol, or non-empty string, got ~S."
                       subworkflow-id)))
    (when (and tool-id
               (not (or (symbolp tool-id)
                        (%orchestration-non-empty-string-p tool-id))))
      (invalid (format nil "Tool id must be NIL, a symbol, or non-empty string, got ~S."
                       tool-id)))
    (when (and agent
               (not (or (symbolp agent)
                        (%orchestration-non-empty-string-p agent))))
      (invalid (format nil "Activity agent must be NIL, a symbol, or non-empty string, got ~S."
                       agent)))
    (unless (and (integerp attempt) (>= attempt 0))
      (invalid (format nil "Activity attempt must be a non-negative integer, got ~S."
                       attempt)))
    (let ((normalized-handler (%activity-callable handler "Activity handler"))
          (normalized-condition (%activity-callable condition "Activity condition"))
          (normalized-retry-if (%activity-callable retry-if "Activity retry-if"))
          (normalized-until (%activity-callable until "Activity until"))
          (normalized-retry-policy
            (cond
              ((null retry-policy) nil)
              ((typep retry-policy 'retry-policy) retry-policy)
              ((%plist-p retry-policy) (retry-policy-from-data retry-policy))
              (t (invalid (format nil "Activity retry policy must be NIL, RETRY-POLICY, or plist, got ~S."
                                  retry-policy)))))
          (normalized-compensation
            (%activity-callable compensation "Activity compensation"))
          (normalized-parser
            (%normalize-workflow-output-parser output-parser)))
      (when (and (member kind '(:handler :function :transform :compensation)
                         :test #'eq)
                 (null normalized-handler))
        (invalid (format nil "~A activities require a callable :HANDLER." kind)))
      (when (and (eq kind :loop)
                 (null normalized-handler)
                 (or (null prompt) (not (stringp prompt))))
        (invalid "Loop activities require a callable :HANDLER or string :PROMPT."))
      (when (and (eq kind :tool)
                 (null normalized-handler)
                 (null tool-id))
        (invalid "Tool activities require a callable :HANDLER or a :TOOL-ID."))
      (when (and (eq kind :subworkflow)
                 (null normalized-handler)
                 (null subworkflow-id))
        (invalid "Subworkflow activities require a :SUBWORKFLOW-ID or :HANDLER."))
      (when (and (member kind '(:signal :external-event) :test #'eq)
                 (null signal-id))
        (invalid "Signal activities require :SIGNAL-ID."))
      (when (and (eq kind :timer) (null due-at))
        (invalid "Timer activities require :DUE-AT."))
      (make-instance 'workflow-activity
                     :id id
                     :description description
                     :kind kind
                     :prompt prompt
                     :handler normalized-handler
                     :depends-on (copy-list depends-on)
                     :condition normalized-condition
                     :max-attempts max-attempts
                     :retry-delay retry-delay
                     :retry-if normalized-retry-if
                     :retry-policy normalized-retry-policy
                     :timeout timeout
                     :compensation normalized-compensation
                     :skill-id skill-id
                     :max-turns max-turns
                     :output-parser normalized-parser
                     :metadata (%require-safe-data
                                metadata "Activity metadata"
                                (lambda (reason)
                                  (error 'invalid-workflow-activity :reason reason)))
                     :due-at due-at
                     :signal-id signal-id
                     :approval-id approval-id
                     :approval-expires-at approval-expires-at
                     :run-after-skip-p (and run-after-skip-p t)
                     :output output
                     :max-iterations max-iterations
                     :until normalized-until
                     :subworkflow-id subworkflow-id
                     :tool-id tool-id
                     :agent agent
                     :idempotency-key idempotency-key
                     :runtime-workflow-id runtime-workflow-id
                     :runtime-step-id runtime-step-id
                     :attempt attempt
                     :activity-status activity-status
                     :input-reference input-reference
                     :result-reference result-reference
                     :external-reference external-reference
                     :started-at started-at
                     :completed-at completed-at))))

(defun workflow-activity-handler (activity)
  "Return ACTIVITY's handler function."
  (check-type activity workflow-activity)
  (%workflow-activity-handler activity))

(defun workflow-activity-depends-on (activity)
  "Return a fresh copy of ACTIVITY's dependency list."
  (check-type activity workflow-activity)
  (copy-list (%workflow-activity-depends-on activity)))

(defun workflow-activity-condition (activity)
  "Return ACTIVITY's condition function."
  (check-type activity workflow-activity)
  (%workflow-activity-condition activity))

(defun workflow-activity-retry-if (activity)
  "Return ACTIVITY's retry predicate function."
  (check-type activity workflow-activity)
  (%workflow-activity-retry-if activity))

(defun workflow-activity-compensation (activity)
  "Return ACTIVITY's compensation function."
  (check-type activity workflow-activity)
  (%workflow-activity-compensation activity))

(defun workflow-activity-output-parser (activity)
  "Return ACTIVITY's output parser function."
  (check-type activity workflow-activity)
  (%workflow-activity-output-parser activity))

(defun workflow-activity-metadata (activity)
  "Return a fresh copy of ACTIVITY's metadata plist."
  (check-type activity workflow-activity)
  (%copy-data (%workflow-activity-metadata activity)))

(defun workflow-activity-until (activity)
  "Return ACTIVITY's loop termination predicate function."
  (check-type activity workflow-activity)
  (%workflow-activity-until activity))

(defun workflow-idempotency-key (workflow-id step-id &optional logical-operation-id)
  "Return the stable logical idempotency key for WORKFLOW-ID and STEP-ID.

The key excludes attempt numbers so retries reuse the same logical operation."
  (let ((logical (or logical-operation-id step-id)))
    (format nil "~A:~A:~A"
            (workflow-instance-key-string workflow-id)
            (workflow-instance-key-string step-id)
            (workflow-instance-key-string logical))))

(defun workflow-instance-key-string (value)
  (cond
    ((stringp value) (copy-seq value))
    ((symbolp value) (symbol-name value))
    (t (princ-to-string value))))

(defun workflow-activity-idempotency-key (activity &key workflow-id step-id logical-operation-id)
  "Return ACTIVITY's explicit or derived logical idempotency key."
  (check-type activity workflow-activity)
  (or (%workflow-activity-idempotency-key activity)
      (let ((effective-workflow-id (or workflow-id
                                       (%workflow-activity-runtime-workflow-id activity)))
            (effective-step-id (or step-id
                                   (%workflow-activity-runtime-step-id activity)
                                   (workflow-activity-id activity))))
        (and effective-workflow-id
             (workflow-idempotency-key effective-workflow-id effective-step-id
                                       logical-operation-id)))))

(defun %activity-canonical-data (activity)
  (list :id (workflow-activity-id activity)
        :description (workflow-activity-description activity)
        :kind (workflow-activity-kind activity)
        :prompt (workflow-activity-prompt activity)
        :handler-p (not (null (%workflow-activity-handler activity)))
        :depends-on (copy-list (%workflow-activity-depends-on activity))
        :condition-p (not (null (%workflow-activity-condition activity)))
        :max-attempts (workflow-activity-max-attempts activity)
        :retry-delay (workflow-activity-retry-delay activity)
        :retry-if-p (not (null (%workflow-activity-retry-if activity)))
        :retry-policy (and (workflow-activity-retry-policy activity)
                           (retry-policy-data (workflow-activity-retry-policy activity)))
        :timeout (workflow-activity-timeout activity)
        :compensation-p (not (null (%workflow-activity-compensation activity)))
        :skill-id (workflow-activity-skill-id activity)
        :max-turns (workflow-activity-max-turns activity)
        :output-parser-p (not (null (%workflow-activity-output-parser activity)))
        :output-parser (workflow-output-parser-spec
                        (%workflow-activity-output-parser activity))
        :metadata (%copy-data (%workflow-activity-metadata activity))
        :due-at (workflow-activity-due-at activity)
        :signal-id (workflow-activity-signal-id activity)
        :approval-id (workflow-activity-approval-id activity)
        :approval-expires-at (workflow-activity-approval-expires-at activity)
        :run-after-skip-p (workflow-activity-run-after-skip-p activity)
        :output (workflow-activity-output activity)
        :max-iterations (workflow-activity-max-iterations activity)
        :until-p (not (null (%workflow-activity-until activity)))
        :subworkflow-id (workflow-activity-subworkflow-id activity)
        :tool-id (workflow-activity-tool-id activity)
        :agent (workflow-activity-agent activity)
        :idempotency-key (%workflow-activity-idempotency-key activity)))

(defclass workflow-version ()
  ((id :initarg :id :reader workflow-version-id)
   (version :initarg :version :reader workflow-version-version)
   (description :initarg :description :initform ""
                :reader workflow-version-description)
   (activities :initarg :activities :reader %workflow-version-activities)
   (metadata :initarg :metadata :initform nil :reader %workflow-version-metadata)
   (max-turns :initarg :max-turns :initform nil :reader workflow-version-max-turns)
   (parallel-p :initarg :parallel-p :initform nil :reader workflow-version-parallel-p)
   (max-parallel :initarg :max-parallel :initform 1
                 :reader workflow-version-max-parallel)
   (timeout :initarg :timeout :initform nil :reader workflow-version-timeout)
   (deadline :initarg :deadline :initform nil :reader workflow-version-deadline)
   (budget :initarg :budget :initform nil :reader workflow-version-budget)
   (content-hash :initarg :content-hash :initform nil
                 :reader workflow-version-content-hash))
  (:documentation "Immutable, versioned DAG workflow definition with pinned content hash."))

(defun %workflow-version-invalid (reason)
  (error 'invalid-workflow :reason reason))

(defun %workflow-activity-cycle-path (activities candidate-id)
  (let ((by-id (make-hash-table :test #'eq))
        (state (make-hash-table :test #'eq))
        (found nil))
    (dolist (activity activities)
      (setf (gethash (workflow-activity-id activity) by-id) activity))
    (labels ((visit (id stack)
               (when (or found (not (gethash id by-id))) (return-from visit nil))
               (case (gethash id state)
                 (:done nil)
                 (:visiting
                  (let* ((tail (member id stack :test #'eq))
                         (cycle (reverse (cons id tail))))
                    (setf found cycle)))
                 (otherwise
                  (setf (gethash id state) :visiting)
                  (dolist (dependency
                           (workflow-activity-depends-on (gethash id by-id)))
                    (visit dependency (cons id stack)))
                  (setf (gethash id state) :done)))))
      (visit candidate-id nil))
    found))

(defun %workflow-version-canonical-data (workflow-version)
  (list :id (workflow-version-id workflow-version)
        :version (workflow-version-version workflow-version)
        :description (workflow-version-description workflow-version)
        :activities (mapcar #'%activity-canonical-data
                            (workflow-version-activities workflow-version))
        :metadata (workflow-version-metadata workflow-version)
        :max-turns (workflow-version-max-turns workflow-version)
        :parallel-p (workflow-version-parallel-p workflow-version)
        :max-parallel (workflow-version-max-parallel workflow-version)
        :timeout (workflow-version-timeout workflow-version)
        :deadline (workflow-version-deadline workflow-version)
        :budget (workflow-budget-data (workflow-version-budget workflow-version))))

(defmethod initialize-instance :after ((workflow-version workflow-version) &key)
  (let ((id (workflow-version-id workflow-version))
        (version (workflow-version-version workflow-version))
        (description (workflow-version-description workflow-version))
        (activities (workflow-version-activities workflow-version))
        (max-turns (workflow-version-max-turns workflow-version))
        (max-parallel (workflow-version-max-parallel workflow-version)))
    (unless (and id (symbolp id))
      (%workflow-version-invalid
       (format nil "Workflow version id must be a non-NIL symbol, got ~S." id)))
    (unless (and (stringp version) (plusp (length version)))
      (%workflow-version-invalid
       (format nil "Workflow version must be a non-empty string, got ~S." version)))
    (unless (stringp description)
      (%workflow-version-invalid
       (format nil "Workflow version description must be a string, got ~S." description)))
    (unless (and (%proper-list-p activities)
                 activities
                 (every (lambda (activity) (typep activity 'workflow-activity))
                        activities))
      (%workflow-version-invalid
       "Workflow version activities must be a non-empty list of WORKFLOW-ACTIVITY."))
    (unless (or (null max-turns) (and (integerp max-turns) (plusp max-turns)))
      (%workflow-version-invalid
       (format nil "Workflow version max turns must be NIL or a positive integer, got ~S."
               max-turns)))
    (unless (and (integerp max-parallel) (plusp max-parallel))
      (%workflow-version-invalid
       (format nil "Workflow version max parallel must be a positive integer, got ~S."
               max-parallel)))
    (let ((timeout (workflow-version-timeout workflow-version))
          (deadline (workflow-version-deadline workflow-version)))
      (when (and timeout (not (and (realp timeout) (plusp timeout))))
        (%workflow-version-invalid
         (format nil "Workflow version timeout must be NIL or a positive real, got ~S."
                 timeout)))
      (when (and deadline (not (and (realp deadline) (>= deadline 0))))
        (%workflow-version-invalid
         (format nil "Workflow version deadline must be NIL or a non-negative real, got ~S."
                 deadline))))
    (let ((seen '())
          (by-id (make-hash-table :test #'eq)))
      (dolist (activity activities)
        (let ((activity-id (workflow-activity-id activity)))
          (when (member activity-id seen :test #'eq)
            (error 'duplicate-workflow-step :step-id activity-id))
          (push activity-id seen)
          (setf (gethash activity-id by-id) activity)))
      (dolist (activity activities)
        (dolist (dependency (workflow-activity-depends-on activity))
          (unless (gethash dependency by-id)
            (%workflow-version-invalid
             (format nil "Activity ~S depends on unknown activity ~S."
                     (workflow-activity-id activity) dependency))))))
    (setf (slot-value workflow-version 'activities)
          (copy-list (workflow-version-activities workflow-version))
          (slot-value workflow-version 'metadata)
          (%require-safe-data
           (workflow-version-metadata workflow-version)
           "Workflow version metadata"
           (lambda (reason)
             (%workflow-version-invalid reason))))
    (dolist (activity (workflow-version-activities workflow-version))
      (let ((cycle (%workflow-activity-cycle-path
                    (workflow-version-activities workflow-version)
                    (workflow-activity-id activity))))
        (when cycle
          (error 'workflow-activity-cycle
                 :workflow-id id
                 :activity-id (workflow-activity-id activity)
                 :activity-ids cycle))))
    (setf (slot-value workflow-version 'content-hash)
          (%orchestration-digest
           (%workflow-version-canonical-data workflow-version)))))

(defun make-workflow-version (&key id (version "1.0.0") (description "")
                                   activities metadata max-turns
                                   parallel-p (max-parallel 1) timeout deadline
                                   budget)
  "Create an immutable, versioned workflow activity graph."
  (make-instance 'workflow-version
                 :id id
                 :version version
                 :description description
                 :activities activities
                 :metadata metadata
                 :max-turns max-turns
                 :parallel-p (and parallel-p t)
                 :max-parallel max-parallel
                 :timeout timeout
                 :deadline deadline
                 :budget (workflow-budget-from-spec budget
                                                     :id :workflow-budget)))

(defun workflow-version-activities (workflow-version)
  "Return a fresh list of WORKFLOW-VERSION's activities."
  (check-type workflow-version workflow-version)
  (copy-list (%workflow-version-activities workflow-version)))

(defun workflow-version-metadata (workflow-version)
  "Return a fresh copy of WORKFLOW-VERSION's metadata plist."
  (check-type workflow-version workflow-version)
  (%copy-data (%workflow-version-metadata workflow-version)))

(defun workflow-version-activity (workflow-version activity-id)
  "Return the activity ACTIVITY-ID in WORKFLOW-VERSION, or NIL."
  (check-type workflow-version workflow-version)
  (find activity-id (%workflow-version-activities workflow-version)
        :key #'workflow-activity-id :test #'eq))

(defun workflow-version-activity-count (workflow-version)
  "Return the number of activities in WORKFLOW-VERSION."
  (check-type workflow-version workflow-version)
  (length (%workflow-version-activities workflow-version)))

(defun workflow-version-pin (workflow-version)
  "Return the immutable pin plist for WORKFLOW-VERSION."
  (check-type workflow-version workflow-version)
  (list :workflow-id (workflow-version-id workflow-version)
        :version (workflow-version-version workflow-version)
        :content-hash (workflow-version-content-hash workflow-version)))

(defun workflow-version-data (workflow-version)
  "Return a portable representation of WORKFLOW-VERSION for verification."
  (check-type workflow-version workflow-version)
  (append (%workflow-version-canonical-data workflow-version)
          (list :content-hash (workflow-version-content-hash workflow-version))))

(defun workflow-version-from-data (data)
  "Build a workflow version from structural DATA, verifying :CONTENT-HASH."
  (unless (%plist-p data)
    (%workflow-version-invalid "Workflow version data must be a property list."))
  (flet ((placeholder ()
           (lambda (&rest arguments)
             (declare (ignore arguments))
             nil)))
    (let* ((activities
             (mapcar
              (lambda (item)
                (unless (%plist-p item)
                  (%workflow-version-invalid
                   "Workflow activity data must be a list of plists."))
                (make-workflow-activity
                 :id (getf item :id)
                 :description (getf item :description "")
                 :kind (getf item :kind :agent)
                 :prompt (getf item :prompt nil)
                 :handler (or (getf item :handler nil)
                              (and (getf item :handler-p nil) (placeholder)))
                 :depends-on (getf item :depends-on nil)
                 :condition (or (getf item :condition nil)
                                (and (getf item :condition-p nil) (placeholder)))
                 :max-attempts (getf item :max-attempts 1)
                 :retry-delay (getf item :retry-delay 0)
                 :retry-if (or (getf item :retry-if nil)
                               (and (getf item :retry-if-p nil) (placeholder)))
                 :retry-policy (getf item :retry-policy nil)
                 :timeout (getf item :timeout nil)
                 :compensation (or (getf item :compensation nil)
                                   (and (getf item :compensation-p nil)
                                        (placeholder)))
                 :skill-id (getf item :skill-id nil)
                 :max-turns (getf item :max-turns nil)
                 :output-parser (or (getf item :output-parser nil)
                                    (and (getf item :output-parser-p nil)
                                         (placeholder)))
                 :metadata (getf item :metadata nil)
                 :due-at (getf item :due-at nil)
                 :signal-id (getf item :signal-id nil)
                 :approval-id (getf item :approval-id nil)
                 :approval-expires-at (getf item :approval-expires-at nil)
                 :run-after-skip-p (getf item :run-after-skip-p nil)
                 :output (getf item :output nil)
                 :max-iterations (getf item :max-iterations nil)
                 :until (or (getf item :until nil)
                            (and (getf item :until-p nil) (placeholder)))
                 :subworkflow-id (getf item :subworkflow-id nil)
                 :tool-id (getf item :tool-id nil)
                 :agent (getf item :agent nil)
                 :idempotency-key (getf item :idempotency-key nil)))
              (getf data :activities))))
      (let* ((workflow-version
               (make-workflow-version
                :id (getf data :id)
                :version (getf data :version "1.0.0")
                :description (getf data :description "")
                :activities activities
                :metadata (getf data :metadata nil)
                :max-turns (getf data :max-turns nil)
                :parallel-p (getf data :parallel-p nil)
                :max-parallel (getf data :max-parallel 1)
                :timeout (getf data :timeout nil)
                :deadline (getf data :deadline nil)
                :budget (getf data :budget nil)))
             (expected (getf data :content-hash)))
        (when (and expected
                   (not (string= expected
                                 (workflow-version-content-hash workflow-version))))
          (error 'workflow-version-mismatch
                 :expected expected
                 :actual (workflow-version-content-hash workflow-version)))
        workflow-version))))

(defun workflow-version-valid-p (workflow-version)
  "Return true when WORKFLOW-VERSION's content hash matches its content."
  (and (typep workflow-version 'workflow-version)
       (string= (workflow-version-content-hash workflow-version)
                (%orchestration-digest
                 (%workflow-version-canonical-data workflow-version)))))

;;; Workflow version registry

(defclass workflow-version-registry ()
  ((entries :initform (make-hash-table :test #'equal)
            :reader %workflow-version-registry-entries)
   (versions :initform (make-hash-table :test #'eq)
             :reader %workflow-version-registry-versions)
   (order :initform '() :accessor %workflow-version-registry-order)
   (lock :initform (make-lock :name "workflow-version-registry")
         :reader %workflow-version-registry-lock))
  (:documentation "Registry of immutable workflow versions keyed by id and version."))

(defun make-workflow-version-registry (&key workflows)
  "Create a workflow version registry seeded with WORKFLOWS."
  (let ((registry (make-instance 'workflow-version-registry)))
    (dolist (workflow workflows registry)
      (workflow-version-register registry workflow))))

(defun workflow-version-register (registry workflow-version)
  "Register WORKFLOW-VERSION, allowing idempotent identical re-registration."
  (check-type registry workflow-version-registry)
  (check-type workflow-version workflow-version)
  (let ((id (workflow-version-id workflow-version))
        (version (workflow-version-version workflow-version)))
    (with-lock ((%workflow-version-registry-lock registry))
      (let* ((key (list id version))
             (existing (gethash key (%workflow-version-registry-entries registry))))
        (when existing
          (if (string= (workflow-version-content-hash existing)
                       (workflow-version-content-hash workflow-version))
              (return-from workflow-version-register existing)
              (error 'duplicate-workflow-version
                     :workflow-id id :version version)))
        (setf (gethash key (%workflow-version-registry-entries registry))
              workflow-version)
        (unless (member key (%workflow-version-registry-order registry) :test #'equal)
          (setf (%workflow-version-registry-order registry)
                (append (%workflow-version-registry-order registry) (list key))))
        (let ((versions (gethash id (%workflow-version-registry-versions registry))))
          (unless (member version versions :test #'string=)
            (setf (gethash id (%workflow-version-registry-versions registry))
                  (append versions (list version)))))
        workflow-version))))

(defun workflow-version-find (registry id &key version)
  "Return WORKFLOW-VERSION for ID and VERSION (default latest)."
  (check-type registry workflow-version-registry)
  (with-lock ((%workflow-version-registry-lock registry))
    (let* ((versions (gethash id (%workflow-version-registry-versions registry)))
           (effective
             (or version
                 (and versions
                      (reduce (lambda (left right)
                                (if (>= (compare-versions left right) 0)
                                    left right))
                              versions)))))
      (and effective
           (gethash (list id effective)
                    (%workflow-version-registry-entries registry))))))

(defun workflow-version-registry-versions (registry id)
  "Return registered versions for ID in registration order."
  (check-type registry workflow-version-registry)
  (with-lock ((%workflow-version-registry-lock registry))
    (copy-list (gethash id (%workflow-version-registry-versions registry)))))

(defun workflow-version-registry-ids (registry)
  "Return workflow ids in first-registration order."
  (check-type registry workflow-version-registry)
  (let ((seen '()))
    (with-lock ((%workflow-version-registry-lock registry))
      (dolist (key (%workflow-version-registry-order registry) (nreverse seen))
        (unless (member (first key) seen :test #'eq)
          (push (first key) seen))))))

(defun workflow-version-registry-remove (registry id &key version)
  "Remove ID (or only VERSION) from REGISTRY and return removed workflows."
  (check-type registry workflow-version-registry)
  (with-lock ((%workflow-version-registry-lock registry))
    (let ((removed '()))
      (dolist (key (copy-list (%workflow-version-registry-order registry)))
        (when (and (eq id (first key))
                   (or (null version) (string= version (second key))))
          (let ((workflow-version (gethash key (%workflow-version-registry-entries registry))))
            (when workflow-version
              (remhash key (%workflow-version-registry-entries registry))
              (push workflow-version removed)))
          (setf (%workflow-version-registry-order registry)
                (remove key (%workflow-version-registry-order registry) :test #'equal))))
      (let ((remaining (loop for key in (%workflow-version-registry-order registry)
                             when (eq id (first key))
                               collect (second key))))
        (if remaining
            (setf (gethash id (%workflow-version-registry-versions registry)) remaining)
            (remhash id (%workflow-version-registry-versions registry))))
      (nreverse removed))))

(defmethod definition-descriptor-of ((workflow-version workflow-version))
  (let ((metadata (workflow-version-metadata workflow-version)))
    (make-definition-descriptor
     :id (workflow-version-id workflow-version)
     :kind :workflow
     :version (workflow-version-version workflow-version)
     :schema :workflow-version-v1
     :source (or (getf metadata :source) :builtin)
     :owner :orchestration
     :status :active
     :metadata metadata
     :content (%workflow-version-canonical-data workflow-version))))
