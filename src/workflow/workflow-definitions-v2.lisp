(in-package #:ailh-workflow)

;;; RFC-0021 workflow definition and step definition models

(defparameter +workflow-step-kinds+
  '(:function :handler :agent :tool :parallel :sequence :condition :loop
    :subworkflow :approval :signal :timer :transform :compensation
    :human-task :external-event)
  "Workflow step/activity kinds recognized by RFC-0021.")

(defun %workflow-step-kind (value)
  (let ((kind (cond
                ((keywordp value) value)
                ((symbolp value)
                 (intern (string-upcase (symbol-name value)) :keyword))
                (t value))))
    (unless (member kind +workflow-step-kinds+ :test #'eq)
      (error 'workflow-definition-invalid
             :reason (format nil "Unknown workflow step kind ~S; expected one of ~S."
                             value +workflow-step-kinds+)))
    kind))

(defun %step-dependency-list (value)
  (cond
    ((null value) nil)
    ((%proper-list-p value)
     (remove-duplicates
      (mapcar (lambda (dependency)
                (unless (and dependency
                             (or (symbolp dependency)
                                 (%orchestration-non-empty-string-p dependency)))
                  (error 'workflow-definition-invalid
                         :reason (format nil "Step dependency must be a symbol or non-empty string, got ~S."
                                         dependency)))
                dependency)
              value)
      :test #'equal))
    (t
     (error 'workflow-definition-invalid
            :reason (format nil "Step dependencies must be a proper list, got ~S." value)))))

(defclass workflow-step-definition ()
  ((id :initarg :id :reader step-definition-id)
   (name :initarg :name :reader step-definition-name)
   (kind :initarg :kind :initform :agent :reader step-definition-kind)
   (dependencies :initarg :dependencies :initform nil
                 :reader %step-definition-dependencies)
   (input-mapping :initarg :input-mapping :initform nil
                  :reader step-definition-input-mapping)
   (output-schema :initarg :output-schema :initform nil
                  :reader step-definition-output-schema)
   (retry-policy :initarg :retry-policy :initform nil
                 :reader step-definition-retry-policy)
   (timeout-policy :initarg :timeout-policy :initform nil
                   :reader step-definition-timeout-policy)
   (compensation :initarg :compensation :initform nil
                 :reader step-definition-compensation)
   (metadata :initarg :metadata :initform nil
             :reader %step-definition-metadata)
   (prompt :initarg :prompt :initform nil :reader %step-definition-prompt)
   (handler :initarg :handler :initform nil :reader %step-definition-handler)
   (skill-id :initarg :skill-id :initform nil :reader step-definition-skill-id)
   (max-turns :initarg :max-turns :initform nil :reader step-definition-max-turns)
   (condition :initarg :condition :initform nil :reader %step-definition-condition)
   (max-attempts :initarg :max-attempts :initform nil
                 :reader step-definition-max-attempts)
   (retry-delay :initarg :retry-delay :initform nil
                :reader step-definition-retry-delay)
   (retry-if :initarg :retry-if :initform nil :reader %step-definition-retry-if)
   (timeout :initarg :timeout :initform nil :reader step-definition-timeout)
   (output-parser :initarg :output-parser :initform nil
                  :reader %step-definition-output-parser)
   (due-at :initarg :due-at :initform nil :reader step-definition-due-at)
   (signal-id :initarg :signal-id :initform nil
              :reader step-definition-signal-id)
   (approval-id :initarg :approval-id :initform nil
                :reader step-definition-approval-id)
   (approval-expires-at :initarg :approval-expires-at :initform nil
                        :reader step-definition-approval-expires-at)
   (run-after-skip-p :initarg :run-after-skip-p :initform nil
                     :reader step-definition-run-after-skip-p)
   (output :initarg :output :initform nil :reader step-definition-output)
   (max-iterations :initarg :max-iterations :initform nil
                   :reader step-definition-max-iterations)
   (until :initarg :until :initform nil :reader %step-definition-until)
   (subworkflow-id :initarg :subworkflow-id :initform nil
                   :reader step-definition-subworkflow-id)
   (tool-id :initarg :tool-id :initform nil :reader step-definition-tool-id)
   (agent :initarg :agent :initform nil :reader step-definition-agent)
   (idempotency :initarg :idempotency :initform nil
                :reader step-definition-idempotency))
  (:documentation "Normalized declarative RFC-0021 workflow step definition."))

(defun step-definition-dependencies (step)
  "Return a fresh copy of STEP's dependencies."
  (check-type step workflow-step-definition)
  (copy-list (%step-definition-dependencies step)))

(defun step-definition-metadata (step)
  "Return a fresh copy of STEP's metadata plist."
  (check-type step workflow-step-definition)
  (%copy-data (%step-definition-metadata step)))

(defun step-definition-handler (step)
  (check-type step workflow-step-definition)
  (%step-definition-handler step))

(defun step-definition-condition (step)
  (check-type step workflow-step-definition)
  (%step-definition-condition step))

(defun step-definition-retry-if (step)
  (check-type step workflow-step-definition)
  (%step-definition-retry-if step))

(defun step-definition-output-parser (step)
  (check-type step workflow-step-definition)
  (%step-definition-output-parser step))

(defun step-definition-until (step)
  (check-type step workflow-step-definition)
  (%step-definition-until step))

(defun %normalize-retry-policy-spec (value)
  (cond
    ((null value) nil)
    ((typep value 'retry-policy) value)
    ((%plist-p value) (retry-policy-from-data value))
    (t
     (error 'workflow-definition-invalid
            :reason (format nil "Step retry policy must be NIL, RETRY-POLICY, or plist, got ~S."
                            value)))))

(defun make-workflow-step-definition
    (&key id name (kind :agent) dependencies input-mapping output-schema
          retry-policy timeout-policy compensation metadata prompt handler
          skill-id max-turns condition max-attempts retry-delay retry-if
          timeout output-parser due-at signal-id approval-id approval-expires-at
          run-after-skip-p output max-iterations until subworkflow-id tool-id
          agent idempotency)
  "Create and validate a WORKFLOW-STEP-DEFINITION."
  (unless (and id (or (symbolp id) (%orchestration-non-empty-string-p id)))
    (error 'workflow-definition-invalid
           :reason (format nil "Workflow step id must be a symbol or non-empty string, got ~S."
                           id)))
  (let ((kind (%workflow-step-kind kind)))
    (unless (or (null name) (stringp name))
      (error 'workflow-definition-invalid
             :reason (format nil "Workflow step name must be a string, got ~S." name)))
    (unless (or (null prompt) (stringp prompt))
      (error 'workflow-definition-invalid
             :reason (format nil "Workflow step prompt must be a string or NIL, got ~S."
                             prompt)))
    (when (and (eq kind :agent) (null prompt))
      (setf prompt (format nil "Execute workflow step ~A." (or name id))))
    (unless (or (null max-attempts)
                (and (integerp max-attempts) (plusp max-attempts)))
      (error 'workflow-definition-invalid
             :reason (format nil "Step max-attempts must be NIL or a positive integer, got ~S."
                             max-attempts)))
    (when (and retry-delay (not (%non-negative-real-p retry-delay)))
      (error 'workflow-definition-invalid
             :reason (format nil "Step retry-delay must be NIL or a non-negative real, got ~S."
                             retry-delay)))
    (let ((normalized-retry-policy (%normalize-retry-policy-spec retry-policy))
          (normalized-handler
            (%normalize-callable handler "Workflow step handler"
                                 (lambda (reason)
                                   (error 'workflow-definition-invalid :reason reason))))
          (normalized-condition
            (%normalize-callable condition "Workflow step condition"
                                 (lambda (reason)
                                   (error 'workflow-definition-invalid :reason reason))))
          (normalized-retry-if
            (%normalize-callable retry-if "Workflow step retry-if"
                                 (lambda (reason)
                                   (error 'workflow-definition-invalid :reason reason))))
          (normalized-until
            (%normalize-callable until "Workflow step until"
                                 (lambda (reason)
                                   (error 'workflow-definition-invalid :reason reason))))
          (normalized-compensation
            (%normalize-callable compensation "Workflow step compensation"
                                 (lambda (reason)
                                   (error 'workflow-definition-invalid :reason reason)))))
      (make-instance
       'workflow-step-definition
       :id id
       :name (or name (string-downcase (princ-to-string id)))
       :kind kind
       :dependencies (%step-dependency-list dependencies)
       :input-mapping (%require-safe-data input-mapping "Step input mapping"
                                         (lambda (reason)
                                           (error 'workflow-definition-invalid :reason reason)))
       :output-schema (%require-safe-data output-schema "Step output schema"
                                          (lambda (reason)
                                            (error 'workflow-definition-invalid :reason reason)))
       :retry-policy normalized-retry-policy
       :timeout-policy (%require-safe-data timeout-policy "Step timeout policy"
                                           (lambda (reason)
                                             (error 'workflow-definition-invalid :reason reason)))
       :compensation normalized-compensation
       :metadata (%require-safe-data metadata "Step metadata"
                                     (lambda (reason)
                                       (error 'workflow-definition-invalid :reason reason)))
       :prompt prompt
       :handler normalized-handler
       :skill-id skill-id
       :max-turns max-turns
       :condition normalized-condition
       :max-attempts max-attempts
       :retry-delay retry-delay
       :retry-if normalized-retry-if
       :timeout timeout
       :output-parser output-parser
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
       :idempotency idempotency))))

(defun %step-definition-from-object (value)
  (cond
    ((typep value 'workflow-step-definition) value)
    ((typep value 'workflow-activity)
     (make-workflow-step-definition
      :id (workflow-activity-id value)
      :name (workflow-activity-description value)
      :kind (workflow-activity-kind value)
      :dependencies (workflow-activity-depends-on value)
      :output-schema (workflow-activity-metadata value)
      :compensation (workflow-activity-compensation value)
      :metadata (workflow-activity-metadata value)
      :prompt (workflow-activity-prompt value)
      :handler (workflow-activity-handler value)
      :skill-id (workflow-activity-skill-id value)
      :max-turns (workflow-activity-max-turns value)
      :condition (workflow-activity-condition value)
      :max-attempts (workflow-activity-max-attempts value)
      :retry-delay (workflow-activity-retry-delay value)
      :retry-if (workflow-activity-retry-if value)
      :timeout (workflow-activity-timeout value)
      :output-parser (workflow-activity-output-parser value)
      :due-at (workflow-activity-due-at value)
      :signal-id (workflow-activity-signal-id value)
      :approval-id (workflow-activity-approval-id value)
      :run-after-skip-p (workflow-activity-run-after-skip-p value)
      :output (workflow-activity-output value)))
    ((%plist-p value)
     (let ((deps (or (getf value :dependencies)
                     (getf value :depends-on)
                     (getf value :after))))
       (apply #'make-workflow-step-definition
              (append
               (list :id (or (getf value :id)
                             (error 'workflow-definition-invalid
                                    :reason "Workflow step plist requires :id."))
                     :name (getf value :name)
                     :kind (or (getf value :kind) (getf value :type) :agent)
                     :dependencies deps
                     :input-mapping (getf value :input-mapping)
                     :output-schema (getf value :output-schema)
                     :retry-policy (getf value :retry-policy)
                     :timeout-policy (getf value :timeout-policy)
                     :compensation (getf value :compensation)
                     :metadata (getf value :metadata)
                     :prompt (getf value :prompt)
                     :handler (getf value :handler)
                     :skill-id (getf value :skill-id)
                     :max-turns (getf value :max-turns)
                     :condition (getf value :condition)
                     :max-attempts (getf value :max-attempts)
                     :retry-delay (getf value :retry-delay)
                     :retry-if (getf value :retry-if)
                     :timeout (getf value :timeout)
                     :output-parser (getf value :output-parser)
                     :due-at (getf value :due-at)
                     :signal-id (getf value :signal-id)
                     :approval-id (getf value :approval-id)
                     :approval-expires-at (getf value :approval-expires-at)
                     :run-after-skip-p (getf value :run-after-skip-p)
                     :output (getf value :output)
                     :max-iterations (getf value :max-iterations)
                     :until (getf value :until)
                     :subworkflow-id (getf value :subworkflow-id)
                     :tool-id (getf value :tool-id)
                     :agent (getf value :agent)
                     :idempotency (getf value :idempotency))))))
    (t
     (error 'workflow-definition-invalid
            :reason (format nil "Workflow step must be a step definition, activity, or plist, got ~S."
                            value)))))

(defun %workflow-definition-cycle-path (steps candidate-id)
  (let ((by-id (make-hash-table :test #'equal))
        (state (make-hash-table :test #'equal))
        (found nil))
    (dolist (step steps)
      (setf (gethash (step-definition-id step) by-id) step))
    (labels ((visit (id stack)
               (when (or found (not (gethash id by-id))) (return-from visit nil))
               (case (gethash id state)
                 (:done nil)
                 (:visiting
                  (let* ((tail (member id stack :test #'equal))
                         (cycle (reverse (cons id tail))))
                    (setf found cycle)))
                 (otherwise
                  (setf (gethash id state) :visiting)
                  (dolist (dependency (step-definition-dependencies (gethash id by-id)))
                    (visit dependency (cons id stack)))
                  (setf (gethash id state) :done)))))
      (visit candidate-id nil))
    found))

(defclass workflow-definition ()
  ((id :initarg :id :reader workflow-definition-id)
   (name :initarg :name :reader workflow-definition-name)
   (version :initarg :version :reader workflow-definition-version)
   (description :initarg :description :initform ""
                :reader workflow-definition-description)
   (input-schema :initarg :input-schema :initform nil
                 :reader workflow-definition-input-schema)
   (output-schema :initarg :output-schema :initform nil
                  :reader workflow-definition-output-schema)
   (steps :initarg :steps :reader %workflow-definition-steps)
   (dependencies :initarg :dependencies :initform nil
                 :reader workflow-definition-dependencies)
   (policies :initarg :policies :initform nil
             :reader %workflow-definition-policies)
   (metadata :initarg :metadata :initform nil
             :reader %workflow-definition-metadata)
   (max-turns :initarg :max-turns :initform nil
              :reader workflow-definition-max-turns)
   (parallel-p :initarg :parallel-p :initform nil
               :reader workflow-definition-parallel-p)
   (max-parallel :initarg :max-parallel :initform 1
                 :reader workflow-definition-max-parallel)
   (budget :initarg :budget :initform nil
           :reader workflow-definition-budget)
   (timeout :initarg :timeout :initform nil
            :reader workflow-definition-timeout)
   (deadline :initarg :deadline :initform nil
             :reader workflow-definition-deadline))
  (:documentation "Unified RFC-0021 workflow definition model independent of execution instances."))

(defun workflow-definition-steps (definition)
  "Return a fresh list of DEFINITION's step definitions."
  (check-type definition workflow-definition)
  (copy-list (%workflow-definition-steps definition)))

(defun workflow-definition-metadata (definition)
  "Return a fresh copy of DEFINITION's metadata plist."
  (check-type definition workflow-definition)
  (%copy-data (%workflow-definition-metadata definition)))

(defun workflow-definition-policies (definition)
  "Return a fresh copy of DEFINITION's policies plist."
  (check-type definition workflow-definition)
  (%copy-data (%workflow-definition-policies definition)))

(defun make-workflow-definition
    (&key id name (version "1.0.0") (description "") input-schema output-schema
          steps dependencies policies metadata max-turns parallel-p
          (max-parallel 1) budget timeout deadline)
  "Create and validate a unified RFC-0021 WORKFLOW-DEFINITION."
  (unless (and id (symbolp id))
    (error 'workflow-definition-invalid
           :reason (format nil "Workflow definition id must be a non-NIL symbol, got ~S." id)))
  (unless (and (stringp version) (plusp (length version)))
    (error 'workflow-definition-invalid
           :reason (format nil "Workflow definition version must be a non-empty string, got ~S."
                           version)))
  (unless (stringp description)
    (error 'workflow-definition-invalid
           :reason (format nil "Workflow definition description must be a string, got ~S."
                           description)))
  (unless (and (%proper-list-p steps) steps)
    (error 'workflow-definition-invalid
           :reason "Workflow definition :steps must be a non-empty proper list."))
  (unless (or (null dependencies) (%plist-p dependencies)
              (and (%proper-list-p dependencies)
                   (every (lambda (entry)
                            (and (consp entry)
                                 (or (symbolp (car entry))
                                     (%orchestration-non-empty-string-p (car entry)))))
                          dependencies)))
    (error 'workflow-definition-invalid
           :reason (format nil "Workflow definition dependencies must be a plist or alist, got ~S."
                           dependencies)))
  (let* ((normalized-steps (mapcar #'%step-definition-from-object steps))
         (step-ids (mapcar #'step-definition-id normalized-steps)))
    (unless (= (length step-ids)
               (length (remove-duplicates step-ids :test #'equal)))
      (let ((duplicate
              (loop for id in step-ids
                    for count = (count id step-ids :test #'equal)
                    when (> count 1) return id)))
        (error 'duplicate-workflow-step :step-id duplicate)))
    (dolist (step normalized-steps)
      (let* ((step-id (step-definition-id step))
             (extra-deps (cond
                           ((null dependencies) nil)
                           ((%plist-p dependencies) (getf dependencies step-id))
                           (t (cdr (assoc step-id dependencies :test #'equal)))))
             (effective (remove-duplicates
                         (append (step-definition-dependencies step)
                                 (if (%proper-list-p extra-deps)
                                     (copy-list extra-deps)
                                     (if extra-deps (list extra-deps) nil)))
                         :test #'equal)))
        (dolist (dependency effective)
          (unless (member dependency step-ids :test #'equal)
            (error 'workflow-definition-invalid
                   :reason (format nil "Workflow step ~S depends on unknown step ~S."
                                   step-id dependency))))
        (when (member step-id effective :test #'equal)
          (error 'workflow-dependency-cycle
                 :workflow-id id
                 :activity-id step-id
                 :activity-ids (list step-id step-id)))
        (setf (slot-value step 'dependencies) effective)))
    (dolist (step normalized-steps)
      (let ((cycle (%workflow-definition-cycle-path normalized-steps
                                                     (step-definition-id step))))
        (when cycle
          (error 'workflow-dependency-cycle
                 :workflow-id id
                 :activity-id (step-definition-id step)
                 :activity-ids cycle))))
    (unless (and (integerp max-parallel) (plusp max-parallel))
      (error 'workflow-definition-invalid
             :reason (format nil "Workflow definition max-parallel must be a positive integer, got ~S."
                             max-parallel)))
    (make-instance 'workflow-definition
                   :id id
                   :name (or name (string-downcase (symbol-name id)))
                   :version (copy-seq version)
                   :description description
                   :input-schema (%require-safe-data input-schema "Workflow input schema"
                                                     (lambda (reason)
                                                       (error 'workflow-definition-invalid
                                                              :reason reason)))
                   :output-schema (%require-safe-data output-schema "Workflow output schema"
                                                      (lambda (reason)
                                                        (error 'workflow-definition-invalid
                                                               :reason reason)))
                   :steps normalized-steps
                   :dependencies (%require-safe-data dependencies "Workflow dependencies"
                                                     (lambda (reason)
                                                       (error 'workflow-definition-invalid
                                                              :reason reason)))
                   :policies (%require-safe-data policies "Workflow policies"
                                                 (lambda (reason)
                                                   (error 'workflow-definition-invalid
                                                          :reason reason)))
                   :metadata (%require-safe-data metadata "Workflow definition metadata"
                                                 (lambda (reason)
                                                   (error 'workflow-definition-invalid
                                                          :reason reason)))
                   :max-turns max-turns
                   :parallel-p (and parallel-p t)
                   :max-parallel max-parallel
                   :budget budget
                   :timeout timeout
                   :deadline deadline)))

(defun workflow-step-definition-data (step)
  "Return a portable description of STEP for persistence/audit."
  (check-type step workflow-step-definition)
  (list :id (step-definition-id step)
        :name (step-definition-name step)
        :kind (step-definition-kind step)
        :dependencies (step-definition-dependencies step)
        :input-mapping (step-definition-input-mapping step)
        :output-schema (step-definition-output-schema step)
        :retry-policy (and (step-definition-retry-policy step)
                           (retry-policy-data (step-definition-retry-policy step)))
        :timeout-policy (step-definition-timeout-policy step)
        :compensation-p (not (null (step-definition-compensation step)))
        :metadata (step-definition-metadata step)
        :prompt (%step-definition-prompt step)
        :handler-p (not (null (%step-definition-handler step)))
        :skill-id (step-definition-skill-id step)
        :max-turns (step-definition-max-turns step)
        :condition-p (not (null (%step-definition-condition step)))
        :max-attempts (step-definition-max-attempts step)
        :retry-delay (step-definition-retry-delay step)
        :retry-if-p (not (null (%step-definition-retry-if step)))
        :timeout (step-definition-timeout step)
        :output-parser (workflow-output-parser-spec (step-definition-output-parser step))
        :due-at (step-definition-due-at step)
        :signal-id (step-definition-signal-id step)
        :approval-id (step-definition-approval-id step)
        :approval-expires-at (step-definition-approval-expires-at step)
        :run-after-skip-p (step-definition-run-after-skip-p step)
        :output (step-definition-output step)
        :max-iterations (step-definition-max-iterations step)
        :until-p (not (null (%step-definition-until step)))
        :subworkflow-id (step-definition-subworkflow-id step)
        :tool-id (step-definition-tool-id step)
        :agent (step-definition-agent step)
        :idempotency (step-definition-idempotency step)))

(defun workflow-definition-data (definition)
  "Return a portable representation of DEFINITION."
  (check-type definition workflow-definition)
  (list :id (workflow-definition-id definition)
        :name (workflow-definition-name definition)
        :version (workflow-definition-version definition)
        :description (workflow-definition-description definition)
        :input-schema (workflow-definition-input-schema definition)
        :output-schema (workflow-definition-output-schema definition)
        :steps (mapcar #'workflow-step-definition-data
                       (workflow-definition-steps definition))
        :dependencies (workflow-definition-dependencies definition)
        :policies (workflow-definition-policies definition)
        :metadata (workflow-definition-metadata definition)
        :max-turns (workflow-definition-max-turns definition)
        :parallel-p (workflow-definition-parallel-p definition)
        :max-parallel (workflow-definition-max-parallel definition)
        :budget (getf (workflow-definition-metadata definition) :budget)
        :timeout (workflow-definition-timeout definition)
        :deadline (workflow-definition-deadline definition)))

(defmethod definition-descriptor-of ((definition workflow-definition))
  (make-definition-descriptor
   :id (workflow-definition-id definition)
   :kind :workflow
   :version (workflow-definition-version definition)
   :schema :workflow-definition-v1
   :source (or (getf (workflow-definition-metadata definition) :source) :builtin)
   :owner :workflow
   :status :active
   :metadata (workflow-definition-metadata definition)
   :content (workflow-definition-data definition)))

(defun compile-workflow-definition (definition)
  "Compile DEFINITION into an immutable WORKFLOW-VERSION."
  (check-type definition workflow-definition)
  (let* ((steps (workflow-definition-steps definition))
         (activities
           (mapcar
            (lambda (step)
              (make-workflow-activity
               :id (step-definition-id step)
               :description (step-definition-name step)
               :kind (step-definition-kind step)
               :prompt (%step-definition-prompt step)
               :handler (%step-definition-handler step)
               :depends-on (step-definition-dependencies step)
               :condition (%step-definition-condition step)
               :max-attempts (or (step-definition-max-attempts step)
                                 (and (step-definition-retry-policy step)
                                      (retry-max-attempts
                                       (step-definition-retry-policy step)))
                                 1)
               :retry-delay (or (step-definition-retry-delay step)
                                (and (step-definition-retry-policy step)
                                     (retry-initial-delay
                                      (step-definition-retry-policy step)))
                                0)
               :retry-if (%step-definition-retry-if step)
               :timeout (step-definition-timeout step)
               :compensation (step-definition-compensation step)
               :skill-id (step-definition-skill-id step)
               :max-turns (step-definition-max-turns step)
               :output-parser (or (%step-definition-output-parser step)
                                  (getf (step-definition-metadata step)
                                        :output-parser))
               :metadata (step-definition-metadata step)
               :due-at (step-definition-due-at step)
               :signal-id (step-definition-signal-id step)
               :approval-id (step-definition-approval-id step)
               :approval-expires-at (step-definition-approval-expires-at step)
               :run-after-skip-p (step-definition-run-after-skip-p step)
               :output (step-definition-output step)
               :max-iterations (step-definition-max-iterations step)
               :until (%step-definition-until step)
               :subworkflow-id (step-definition-subworkflow-id step)
               :tool-id (step-definition-tool-id step)
               :agent (step-definition-agent step)
               :retry-policy (step-definition-retry-policy step)
               :idempotency-key (step-definition-idempotency step)))
            steps)))
    (make-workflow-version
     :id (workflow-definition-id definition)
     :version (workflow-definition-version definition)
     :description (if (plusp (length (workflow-definition-description definition)))
                      (workflow-definition-description definition)
                      (workflow-definition-name definition))
     :activities activities
     :metadata (workflow-definition-metadata definition)
     :max-turns (workflow-definition-max-turns definition)
     :parallel-p (workflow-definition-parallel-p definition)
     :max-parallel (workflow-definition-max-parallel definition)
     :timeout (workflow-definition-timeout definition)
     :deadline (workflow-definition-deadline definition)
     :budget (workflow-definition-budget definition))))
