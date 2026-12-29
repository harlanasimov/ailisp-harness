(in-package #:ailh-workflow)

;;; RFC-0021 planning model, planners, validation, risk, optimization, and compilation

(defparameter +plan-statuses+
  '(:draft :validated :optimized :approved :active :superseded :rejected :compiled)
  "Lifecycle statuses for an execution plan.")

(defparameter +plan-risk-levels+
  '(:low :medium :high :critical)
  "Ordered RFC-0021 plan risk levels from lowest to highest.")

(defclass execution-plan ()
  ((id :initarg :id :reader plan-id)
   (goal :initarg :goal :reader plan-goal)
   (steps :initarg :steps :reader %plan-steps)
   (dependencies :initarg :dependencies :initform nil
                 :reader plan-dependencies)
   (assumptions :initarg :assumptions :initform nil
                :reader plan-assumptions)
   (constraints :initarg :constraints :initform nil
                :reader plan-constraints)
   (risk-assessment :initarg :risk-assessment :initform :low
                    :accessor plan-risk-assessment)
   (estimated-cost :initarg :estimated-cost :initform nil
                   :reader plan-estimated-cost)
   (estimated-duration :initarg :estimated-duration :initform nil
                       :reader plan-estimated-duration)
   (status :initarg :status :initform :draft :accessor plan-status)
   (version :initarg :version :initform 1 :reader plan-version)
   (metadata :initarg :metadata :initform nil :reader %plan-metadata))
  (:documentation "RFC-0021 execution plan independent of workflow instances."))

(defun plan-steps (plan)
  "Return a fresh copy of PLAN's normalized step definitions."
  (check-type plan execution-plan)
  (copy-list (%plan-steps plan)))

(defun plan-metadata (plan)
  "Return a fresh copy of PLAN's metadata plist."
  (check-type plan execution-plan)
  (%copy-data (%plan-metadata plan)))

(defun %plan-normalize-step (step index)
  (cond
    ((typep step 'workflow-step-definition) step)
    ((%plist-p step)
     (let* ((id (or (getf step :id)
                    (error 'workflow-plan-invalid
                           :reason (format nil "Plan step #~D requires an :id." index))))
            (kind (or (getf step :kind) (getf step :type) :agent))
            (deps (or (getf step :dependencies)
                      (getf step :depends-on)
                      (getf step :after)))
            (prompt (or (getf step :prompt)
                        (when (eq kind :agent)
                          (format nil "Execute plan step ~A." id)))))
       (make-workflow-step-definition
        :id id
        :name (or (getf step :name) (string-downcase (princ-to-string id)))
        :kind kind
        :dependencies deps
        :input-mapping (getf step :input-mapping)
        :output-schema (getf step :output-schema)
        :retry-policy (getf step :retry-policy)
        :timeout-policy (getf step :timeout-policy)
        :compensation (getf step :compensation)
        :metadata (getf step :metadata)
        :prompt prompt
        :handler (getf step :handler)
        :skill-id (getf step :skill-id)
        :max-turns (getf step :max-turns)
        :condition (getf step :condition)
        :max-attempts (getf step :max-attempts)
        :retry-delay (getf step :retry-delay)
        :retry-if (getf step :retry-if)
        :timeout (getf step :timeout)
        :output-parser (getf step :output-parser)
        :due-at (getf step :due-at)
        :signal-id (getf step :signal-id)
        :approval-id (getf step :approval-id)
        :approval-expires-at (getf step :approval-expires-at)
        :run-after-skip-p (getf step :run-after-skip-p)
        :output (getf step :output)
        :max-iterations (getf step :max-iterations)
        :until (getf step :until)
        :subworkflow-id (getf step :subworkflow-id)
        :tool-id (getf step :tool-id)
        :agent (getf step :agent)
        :idempotency (getf step :idempotency))))
    ((typep step 'workflow-activity) (%step-definition-from-object step))
    (t
     (error 'workflow-plan-invalid
            :reason (format nil "Plan step #~D must be a step definition, activity, or plist, got ~S."
                            index step)))))

(defun %plan-dependency-cycle-p (steps)
  (let ((by-id (make-hash-table :test #'equal))
        (state (make-hash-table :test #'equal))
        (cycle nil))
    (dolist (step steps)
      (setf (gethash (step-definition-id step) by-id) step))
    (labels ((visit (id stack)
               (when (or cycle (not (gethash id by-id))) (return-from visit nil))
               (case (gethash id state)
                 (:done nil)
                 (:visiting
                  (let ((tail (member id stack :test #'equal)))
                    (setf cycle (reverse (cons id tail)))))
                 (otherwise
                  (setf (gethash id state) :visiting)
                  (dolist (dependency (step-definition-dependencies (gethash id by-id)))
                    (visit dependency (cons id stack)))
                  (setf (gethash id state) :done)))))
      (dolist (step steps)
        (visit (step-definition-id step) nil)))
    cycle))

(defun make-execution-plan (&key id goal steps dependencies assumptions constraints
                              (risk-assessment :low) estimated-cost
                              estimated-duration (status :draft) (version 1)
                              metadata)
  "Create and validate an RFC-0021 EXECUTION-PLAN."
  (unless (or (and id (symbolp id))
              (%orchestration-non-empty-string-p id))
    (error 'workflow-plan-invalid
           :reason (format nil "Plan id must be a symbol or non-empty string, got ~S." id)))
  (unless (or (stringp goal) (%plist-p goal) (typep goal 'workflow-definition))
    (error 'workflow-plan-invalid
           :reason (format nil "Plan goal must be a string or structured plist, got ~S." goal)))
  (unless (and (%proper-list-p steps) steps)
    (error 'workflow-plan-invalid
           :plan-id id
           :reason "Plan :steps must be a non-empty proper list."))
  (unless (member status +plan-statuses+ :test #'eq)
    (error 'workflow-plan-invalid
           :plan-id id
           :reason (format nil "Unknown plan status ~S." status)))
  (unless (member risk-assessment +plan-risk-levels+ :test #'eq)
    (error 'workflow-plan-invalid
           :plan-id id
           :reason (format nil "Plan risk assessment must be one of ~S, got ~S."
                           +plan-risk-levels+ risk-assessment)))
  (unless (and (integerp version) (plusp version))
    (error 'workflow-plan-invalid
           :plan-id id
           :reason (format nil "Plan version must be a positive integer, got ~S." version)))
  (let* ((normalized (loop for step in steps
                           for index from 1
                           collect (%plan-normalize-step step index)))
         (ids (mapcar #'step-definition-id normalized)))
    (unless (= (length ids) (length (remove-duplicates ids :test #'equal)))
      (error 'workflow-plan-invalid
             :plan-id id
             :reason "Plan step ids must be unique."))
    (dolist (step normalized)
      (let ((deps (step-definition-dependencies step)))
        (dolist (dependency deps)
          (unless (member dependency ids :test #'equal)
            (error 'workflow-plan-invalid
                   :plan-id id
                   :reason (format nil "Plan step ~S depends on unknown step ~S."
                                   (step-definition-id step) dependency))))
        (when (member (step-definition-id step) deps :test #'equal)
          (error 'workflow-plan-invalid
                 :plan-id id
                 :reason (format nil "Plan step ~S depends on itself."
                                 (step-definition-id step))))))
    (let ((cycle (%plan-dependency-cycle-p normalized)))
      (when cycle
        (error 'workflow-dependency-cycle
               :workflow-id id
               :activity-id (first cycle)
               :activity-ids cycle)))
    (let ((effective-dependencies
            (or dependencies
                (loop for step in normalized
                      when (step-definition-dependencies step)
                        collect (cons (step-definition-id step)
                                      (step-definition-dependencies step))))))
      (make-instance 'execution-plan
                     :id id
                     :goal (if (stringp goal) (copy-seq goal) (%copy-data goal))
                     :steps normalized
                     :dependencies (%require-safe-data
                                    effective-dependencies "Plan dependencies"
                                    (lambda (reason)
                                      (error 'workflow-plan-invalid
                                             :plan-id id :reason reason)))
                     :assumptions (%require-safe-data assumptions "Plan assumptions"
                                                      (lambda (reason)
                                                        (error 'workflow-plan-invalid
                                                               :plan-id id :reason reason)))
                     :constraints (%require-safe-data constraints "Plan constraints"
                                                      (lambda (reason)
                                                        (error 'workflow-plan-invalid
                                                               :plan-id id :reason reason)))
                     :risk-assessment risk-assessment
                     :estimated-cost estimated-cost
                     :estimated-duration estimated-duration
                     :status status
                     :version version
                     :metadata (%require-safe-data metadata "Plan metadata"
                                                   (lambda (reason)
                                                     (error 'workflow-plan-invalid
                                                            :plan-id id :reason reason)))))))

(defun plan-data (plan)
  "Return a portable plist representation of PLAN."
  (check-type plan execution-plan)
  (list :id (plan-id plan)
        :goal (if (stringp (plan-goal plan))
                  (copy-seq (plan-goal plan))
                  (%copy-data (plan-goal plan)))
        :steps (mapcar #'workflow-step-definition-data (plan-steps plan))
        :dependencies (%copy-data (plan-dependencies plan))
        :assumptions (%copy-data (plan-assumptions plan))
        :constraints (%copy-data (plan-constraints plan))
        :risk-assessment (plan-risk-assessment plan)
        :estimated-cost (plan-estimated-cost plan)
        :estimated-duration (plan-estimated-duration plan)
        :status (plan-status plan)
        :version (plan-version plan)
        :metadata (plan-metadata plan)))

(defun execution-plan-from-data (data)
  "Build an EXECUTION-PLAN from portable DATA."
  (unless (%plist-p data)
    (error 'workflow-plan-invalid :reason "Plan data must be a property list."))
  (flet ((placeholder ()
           (lambda (&rest arguments)
             (declare (ignore arguments))
             nil)))
    (let ((steps
            (loop for step in (getf data :steps)
                  collect (let ((kind (getf step :kind :agent)))
                            (make-workflow-step-definition
                             :id (getf step :id)
                             :name (getf step :name)
                             :kind kind
                             :dependencies (getf step :dependencies)
                             :input-mapping (getf step :input-mapping)
                             :output-schema (getf step :output-schema)
                             :retry-policy (getf step :retry-policy)
                             :timeout-policy (getf step :timeout-policy)
                             :compensation (and (getf step :compensation-p) (placeholder))
                             :metadata (getf step :metadata)
                             :prompt (getf step :prompt)
                             :handler (and (getf step :handler-p) (placeholder))
                             :skill-id (getf step :skill-id)
                             :max-turns (getf step :max-turns)
                             :condition (and (getf step :condition-p) (placeholder))
                             :max-attempts (getf step :max-attempts)
                             :retry-delay (getf step :retry-delay)
                             :retry-if (and (getf step :retry-if-p) (placeholder))
                             :timeout (getf step :timeout)
                             :output-parser (getf step :output-parser)
                             :due-at (getf step :due-at)
                             :signal-id (getf step :signal-id)
                             :approval-id (getf step :approval-id)
                             :approval-expires-at (getf step :approval-expires-at)
                             :run-after-skip-p (getf step :run-after-skip-p)
                             :output (getf step :output)
                             :max-iterations (getf step :max-iterations)
                             :until (and (getf step :until-p) (placeholder))
                             :subworkflow-id (getf step :subworkflow-id)
                             :tool-id (getf step :tool-id)
                             :agent (getf step :agent)
                             :idempotency (getf step :idempotency))))))
      (make-execution-plan
       :id (getf data :id)
       :goal (getf data :goal)
       :steps steps
       :dependencies (getf data :dependencies)
       :assumptions (getf data :assumptions)
       :constraints (getf data :constraints)
       :risk-assessment (getf data :risk-assessment :low)
       :estimated-cost (getf data :estimated-cost)
       :estimated-duration (getf data :estimated-duration)
       :status (getf data :status :draft)
       :version (getf data :version 1)
       :metadata (getf data :metadata)))))

;;; Planner, validator, optimizer, approval, and compiler protocol

(defgeneric interpret-goal (planner goal context)
  (:documentation "Convert GOAL into a structured goal plist."))

(defgeneric extract-constraints (planner goal context)
  (:documentation "Extract planning constraints from GOAL and CONTEXT."))

(defgeneric generate-candidate-plans (planner goal constraints)
  (:documentation "Generate one or more candidate EXECUTION-PLAN objects."))

(defgeneric validate-plan (validator plan context)
  (:documentation "Validate PLAN and return it, signaling WORKFLOW-PLAN-INVALID on errors."))

(defgeneric assess-plan-risk (validator plan context)
  (:documentation "Assess and return PLAN's risk level."))

(defgeneric optimize-plan (optimizer plan constraints)
  (:documentation "Return an optimized PLAN preserving goal, dependencies, and security."))

(defgeneric approve-plan (approval-manager plan approval-context)
  (:documentation "Apply required plan approval and mark the plan approved."))

(defgeneric compile-plan (compiler plan)
  (:documentation "Compile an approved or validated PLAN into a WORKFLOW-VERSION."))

(defgeneric workflow-compile (compiler definition)
  (:documentation "Compile a workflow definition or plan into an immutable WORKFLOW-VERSION."))

(defclass deterministic-planner ()
  ((id :initarg :id :initform :deterministic-planner :reader planner-id)
   (templates :initarg :templates :initform nil :reader planner-templates)
   (steps :initarg :steps :initform nil :reader planner-steps))
  (:documentation "Deterministic rule/template planner implementing the RFC-0021 planner protocol."))

(defun make-deterministic-planner (&key (id :deterministic-planner) plan templates steps)
  "Create a deterministic planner from a PLAN, TEMPLATES, or STEPS."
  (make-instance 'deterministic-planner
                 :id id
                 :templates (cond
                              (templates (copy-list templates))
                              (plan (list plan))
                              (t nil))
                 :steps (copy-list steps)))

(defmethod interpret-goal ((planner deterministic-planner) goal context)
  (declare (ignore planner))
  (cond
    ((%plist-p goal)
     (let ((copy (%copy-data goal)))
       (when (and context (not (getf copy :constraints)))
         (setf (getf copy :constraints) (%copy-data context)))
       copy))
    ((stringp goal)
     (list :primary-objective (copy-seq goal)
           :expected-outcome nil
           :required-artifacts nil
           :constraints (when (%plist-p context) (%copy-data context))
           :deadline (getf context :deadline)
           :budget (getf context :budget)
           :required-skills (copy-list (getf context :required-skills))
           :required-tools (copy-list (getf context :required-tools))
           :security-requirements (copy-list (getf context :security-requirements))
           :approval-required-p (and (getf context :approval-required-p) t)))
    (t
     (error 'workflow-plan-invalid
            :reason (format nil "Goal must be a string, plist, or workflow definition, got ~S."
                            goal)))))

(defmethod extract-constraints ((planner deterministic-planner) goal context)
  (declare (ignore planner))
  (let ((constraints '()))
    (when (%plist-p goal)
      (setf constraints (append constraints
                                (let ((value (getf goal :constraints)))
                                  (if (%plist-p value) value nil)))))
    (when (%plist-p context)
      (dolist (key '(:deadline :budget :max-cost :max-tokens :max-tool-calls
                     :max-duration :max-concurrency :approval-required-p
                     :require-source-verification :capabilities :agents :tools))
        (when (member key context)
          (setf (getf constraints key) (%copy-data (getf context key))))))
    constraints))

(defun %planner-template-steps (template)
  (cond
    ((typep template 'execution-plan) (plan-steps template))
    ((typep template 'workflow-definition) (workflow-definition-steps template))
    ((%plist-p template) (getf template :steps))
    ((%proper-list-p template) template)
    (t nil)))

(defmethod generate-candidate-plans ((planner deterministic-planner)
                                     goal constraints)
  (let* ((goal-value (if (%plist-p goal)
                         (or (getf goal :primary-objective)
                             (getf goal :goal)
                             goal)
                         goal))
         (templates (planner-templates planner))
         (step-source (or (planner-steps planner)
                          (and templates
                               (%planner-template-steps (first templates)))))
         (plan-id (intern (format nil "PLAN-~A"
                                  (substitute #\- #\Space
                                              (string-upcase
                                               (if (stringp goal-value)
                                                   goal-value
                                                   (princ-to-string goal-value)))))
                          :keyword)))
    (cond
      ((and templates
            (typep (first templates) 'execution-plan))
       (list (first templates)))
      ((and templates (%plist-p (first templates))
            (getf (first templates) :id))
       (list (make-execution-plan
              :id (getf (first templates) :id)
              :goal (or (getf (first templates) :goal) goal-value)
              :steps (or (getf (first templates) :steps) step-source)
              :dependencies (getf (first templates) :dependencies)
              :assumptions (getf (first templates) :assumptions)
              :constraints (or (getf (first templates) :constraints) constraints)
              :metadata (getf (first templates) :metadata))))
      ((and step-source (%proper-list-p step-source))
       (list (make-execution-plan
              :id plan-id
              :goal goal-value
              :steps step-source
              :constraints constraints)))
      (t
       (list (make-execution-plan
              :id plan-id
              :goal goal-value
              :steps (list (list :id :execute-goal
                                 :name "Execute goal"
                                 :kind :agent
                                 :prompt (format nil "Complete goal: ~A" goal-value)))
              :constraints constraints))))))

(defclass plan-validator ()
  ((id :initarg :id :initform :plan-validator :reader validator-id))
  (:documentation "Default RFC-0021 plan validator."))

(defun make-plan-validator (&key (id :plan-validator))
  "Create a default plan validator."
  (make-instance 'plan-validator :id id))

(defun %plan-constraint-value (plan key)
  (let ((constraints (plan-constraints plan)))
    (or (getf constraints key)
        (getf (plan-metadata plan) key))))

(defun %plan-deadline-violated-p (plan context)
  (let* ((deadline (%plan-constraint-value plan :deadline))
         (now (getf context :now)))
    (and (realp deadline) (realp now) (< deadline now))))

(defun %plan-check-available (steps key context)
  (let ((available (getf context key)))
    (when (%proper-list-p available)
      (dolist (step steps)
        (let ((candidate (case key
                           (:available-tools (step-definition-tool-id step))
                           (:available-agents (step-definition-agent step))
                           (:available-skills (step-definition-skill-id step))
                           (otherwise nil))))
          (when (and candidate (not (member candidate available :test #'equal)))
            (error 'workflow-plan-invalid
                   :plan-id (step-definition-id step)
                   :reason (format nil "Plan step ~S requires ~A ~S which is unavailable."
                                   (step-definition-id step) key candidate))))))))

(defmethod validate-plan ((validator plan-validator) plan context)
  (declare (ignore validator))
  (check-type plan execution-plan)
  (unless (%proper-list-p (plan-steps plan))
    (error 'workflow-plan-invalid :plan-id (plan-id plan)
           :reason "Plan must contain a non-empty step list."))
  (let ((steps (plan-steps plan)))
    (let ((cycle (%plan-dependency-cycle-p steps)))
      (when cycle
        (error 'workflow-dependency-cycle
               :workflow-id (plan-id plan)
               :activity-id (first cycle)
               :activity-ids cycle)))
    (when (%proper-list-p context)
      (%plan-check-available steps :available-tools context)
      (%plan-check-available steps :available-agents context)
      (%plan-check-available steps :available-skills context)
      (when (%plan-deadline-violated-p plan context)
        (error 'workflow-plan-invalid
               :plan-id (plan-id plan)
               :reason "Plan deadline is already in the past."))
      (let ((budget-limit (or (%plan-constraint-value plan :budget)
                              (%plan-constraint-value plan :max-cost)))
            (estimated (or (plan-estimated-cost plan)
                           (%plan-constraint-value plan :estimated-cost))))
        (when (and (realp budget-limit)
                   (realp estimated)
                   (> estimated budget-limit))
          (error 'workflow-plan-invalid
                 :plan-id (plan-id plan)
                 :reason (format nil "Plan estimated cost ~A exceeds budget ~A."
                                 estimated budget-limit))))))
  (setf (plan-status plan) :validated)
  plan)

(defmethod assess-plan-risk ((validator plan-validator) plan context)
  (declare (ignore validator))
  (check-type plan execution-plan)
  (let ((score 0)
        (steps (plan-steps plan)))
    (dolist (step steps)
      (let ((kind (step-definition-kind step))
            (metadata (step-definition-metadata step)))
        (case kind
          ((:agent :approval :human-task :sequence :condition) (incf score 0))
          ((:handler :function :transform :loop) (incf score 1))
          ((:tool :subworkflow :compensation :external-event) (incf score 2))
          (:signal (incf score 1))
          (:timer (incf score 0))
          (otherwise (incf score 1)))
        (let ((side-effect (or (getf metadata :side-effect)
                               (getf metadata :risk))))
          (case side-effect
            (:read-only nil)
            (:local-write (incf score 1))
            ((:external-write :external :financial) (incf score 2))
            ((:destructive :administrative) (incf score 4))
            (:critical (incf score 5))))))
    (when (%plan-constraint-value plan :approval-required-p)
      (incf score 1))
    (when (and (%proper-list-p context)
               (getf context :external-side-effects-p))
      (incf score 2))
    (let ((level (cond
                   ((>= score 5) :critical)
                   ((>= score 3) :high)
                   ((>= score 1) :medium)
                   (t :low))))
      (setf (plan-risk-assessment plan) level)
      level)))

(defclass plan-optimizer ()
  ((id :initarg :id :initform :plan-optimizer :reader optimizer-id))
  (:documentation "Default RFC-0021 plan optimizer."))

(defun make-plan-optimizer (&key (id :plan-optimizer))
  "Create a default plan optimizer."
  (make-instance 'plan-optimizer :id id))

(defun %topological-plan-steps (steps)
  (let ((by-id (make-hash-table :test #'equal))
        (visited (make-hash-table :test #'equal))
        (ordered '()))
    (dolist (step steps)
      (setf (gethash (step-definition-id step) by-id) step))
    (labels ((visit (id)
               (unless (gethash id visited)
                 (setf (gethash id visited) t)
                 (let ((step (gethash id by-id)))
                   (when step
                     (dolist (dependency (step-definition-dependencies step))
                       (visit dependency))
                     (push step ordered)))))
             (visit-id (id) (visit id)))
      (dolist (step steps)
        (visit-id (step-definition-id step)))
      (nreverse ordered))))

(defmethod optimize-plan ((optimizer plan-optimizer) plan constraints)
  (declare (ignore optimizer))
  (check-type plan execution-plan)
  (let* ((steps (%topological-plan-steps (plan-steps plan)))
         (effective-constraints (if constraints constraints (plan-constraints plan)))
         (status (if (member (plan-status plan) '(:draft :validated) :test #'eq)
                     :optimized
                     (plan-status plan)))
         (optimized (make-execution-plan
                     :id (plan-id plan)
                     :goal (plan-goal plan)
                     :steps steps
                     :dependencies (plan-dependencies plan)
                     :assumptions (plan-assumptions plan)
                     :constraints effective-constraints
                     :risk-assessment (plan-risk-assessment plan)
                     :estimated-cost (plan-estimated-cost plan)
                     :estimated-duration (plan-estimated-duration plan)
                     :status status
                     :version (plan-version plan)
                     :metadata (append (copy-tree (plan-metadata plan))
                                       (list :optimized-p t)))))
    optimized))

(defclass plan-approval-manager ()
  ((id :initarg :id :initform :plan-approval-manager
       :reader plan-approval-manager-id))
  (:documentation "Default RFC-0021 plan approval manager integrating security decisions."))

(defun make-plan-approval-manager (&key (id :plan-approval-manager))
  "Create a default plan approval manager."
  (make-instance 'plan-approval-manager :id id))

(defmethod approve-plan ((manager plan-approval-manager) plan approval-context)
  (declare (ignore manager))
  (check-type plan execution-plan)
  (let* ((context (if (%plist-p approval-context) approval-context nil))
         (required (or (getf context :requires-approval-p)
                       (%plan-constraint-value plan :approval-required-p)
                       (%plan-constraint-value plan :require-approval)))
         (hook (getf context :approval-hook))
         (security-manager (getf context :security-manager))
         (security-pipeline (getf context :security-pipeline))
         (principal (getf context :principal)))
    (when (and (or required hook security-manager security-pipeline)
               (not (getf context :approval-override)))
      (let* ((info (list :plan-id (plan-id plan)
                         :plan-version (plan-version plan)
                         :goal (if (stringp (plan-goal plan))
                                   (plan-goal plan)
                                   (%copy-data (plan-goal plan)))
                         :risk-assessment (or (assess-plan-risk
                                               (make-plan-validator) plan context)
                                              (plan-risk-assessment plan))
                         :action-summary (getf context :action-summary "Approve plan")))
             (result (if (or security-manager security-pipeline)
                         (%workflow-authorize-approval
                          security-manager principal
                          (or hook (getf context :approval-hook))
                          (if (or required hook) :ask :defer)
                          (lambda (request)
                            (declare (ignore request))
                            info)
                          :action :workflow-plan-approval
                          :resource (plan-id plan)
                          :requires-approval-p (and (or required hook) t)
                          :metadata info
                          :security-pipeline security-pipeline)
                         (if hook
                             (handler-case
                                 (multiple-value-bind (approved reason)
                                     (funcall hook info)
                                   (list :allowed-p (and approved t)
                                         :reason reason))
                               (error (condition)
                                 (list :allowed-p nil
                                       :reason (princ-to-string condition))))
                             (list :allowed-p t :reason "No approval required.")))))
        (let ((allowed (or (and (%plist-p result) (getf result :allowed-p))
                           (handler-case
                               (and (not (%plist-p result))
                                    (security-decision-result-allowed-p result))
                             (error () nil)))))
          (unless allowed
            (error 'workflow-approval-denied
                   :step-id (plan-id plan)
                   :reason (or (and (%plist-p result) (getf result :reason))
                               (handler-case
                                   (security-decision-result-approval-reason result)
                                 (error () nil))
                               "Plan approval denied."))))))
    (setf (plan-status plan) :approved)
    plan))

(defclass plan-compiler ()
  ((id :initarg :id :initform :plan-compiler :reader plan-compiler-id))
  (:documentation "Default RFC-0021 plan-to-workflow compiler."))

(defun make-plan-compiler (&key (id :plan-compiler))
  "Create a default plan compiler."
  (make-instance 'plan-compiler :id id))

(defun %plan-timeout-value (plan)
  (let ((duration (%plan-constraint-value plan :max-duration)))
    (cond
      ((realp duration) duration)
      (t (getf (plan-metadata plan) :timeout)))))

(defun %plan-deadline-value (plan)
  (let ((deadline (%plan-constraint-value plan :deadline)))
    (and (realp deadline) deadline)))

(defmethod compile-plan ((compiler plan-compiler) plan)
  (declare (ignore compiler))
  (check-type plan execution-plan)
  (unless (member (plan-status plan) '(:validated :optimized :approved :active)
                  :test #'eq)
    (validate-plan (make-plan-validator) plan nil))
  (let* ((goal (plan-goal plan))
         (description (if (stringp goal) goal
                          (format nil "~A" goal)))
         (definition
           (make-workflow-definition
            :id (plan-id plan)
            :name (string-downcase
                   (if (symbolp (plan-id plan))
                       (symbol-name (plan-id plan))
                       (plan-id plan)))
            :version (format nil "~D" (plan-version plan))
            :description description
            :steps (plan-steps plan)
            :dependencies (plan-dependencies plan)
            :policies (plan-constraints plan)
            :metadata (append (copy-tree (plan-metadata plan))
                              (list :plan-id (plan-id plan)
                                    :risk-assessment (plan-risk-assessment plan)))
            :budget (%plan-constraint-value plan :budget)
            :timeout (%plan-timeout-value plan)
            :deadline (%plan-deadline-value plan))))
    (setf (plan-status plan) :compiled)
    (compile-workflow-definition definition)))

(defmethod workflow-compile (compiler definition)
  (cond
    ((typep definition 'workflow-definition)
     (compile-workflow-definition definition))
    ((typep definition 'execution-plan)
     (compile-plan (if (typep compiler 'plan-compiler)
                       compiler
                       (make-plan-compiler))
                   definition))
    ((typep definition 'workflow-version)
     definition)
    (t
     (error 'workflow-definition-invalid
            :reason (format nil "Cannot compile ~S." definition)))))

;;; Plan revisions

(defclass plan-revision ()
  ((id :initarg :id :reader plan-revision-id)
   (workflow-id :initarg :workflow-id :reader plan-revision-workflow-id)
   (base-revision :initarg :base-revision :initform nil
                  :reader plan-revision-base)
   (plan :initarg :plan :reader plan-revision-plan)
   (change-summary :initarg :change-summary :initform ""
                   :reader plan-revision-summary)
   (validation-result :initarg :validation-result :initform nil
                      :reader plan-revision-validation)
   (status :initarg :status :initform :draft
           :accessor plan-revision-status))
  (:documentation "RFC-0021 immutable plan revision referencing an original plan and workflow."))

(defun make-plan-revision (&key id workflow-id base-revision new-plan plan
                                (change-summary "") validation-result
                                (status :draft))
  "Create a validated PLAN-REVISION for workflow execution."
  (let ((effective-plan (or new-plan plan)))
    (unless (typep effective-plan 'execution-plan)
      (error 'workflow-plan-invalid
             :reason "Plan revision requires a NEW-PLAN execution plan."))
    (unless workflow-id
      (error 'workflow-plan-invalid
             :reason "Plan revision requires a workflow id."))
    (unless (and (stringp change-summary))
      (error 'workflow-plan-invalid
             :reason "Plan revision change summary must be a string."))
    (unless (member status '(:draft :validated :approved :active :superseded :rejected)
                    :test #'eq)
      (error 'workflow-plan-invalid
             :reason (format nil "Unknown plan revision status ~S." status)))
    (make-instance 'plan-revision
                   :id (or id (intern (format nil "REVISION-~A"
                                              (plan-version effective-plan))
                                      :keyword))
                   :workflow-id workflow-id
                   :base-revision base-revision
                   :plan effective-plan
                   :change-summary (copy-seq change-summary)
                   :validation-result (%copy-data validation-result)
                   :status status)))

(defun validate-plan-revision (revision &optional context)
  "Validate REVISION's plan, record the result, and return REVISION."
  (check-type revision plan-revision)
  (handler-case
      (progn
        (validate-plan (make-plan-validator) (plan-revision-plan revision) context)
        (setf (slot-value revision 'validation-result)
              (list :valid-p t :errors nil)
              (plan-revision-status revision) :validated))
    (workflow-error (condition)
      (setf (slot-value revision 'validation-result)
            (list :valid-p nil :errors (list (princ-to-string condition)))
            (plan-revision-status revision) :rejected)
      (error condition)))
  revision)

(defun activate-plan-revision (revision &optional context)
  "Validate and activate REVISION, compiling its plan to a workflow version."
  (check-type revision plan-revision)
  (unless (eq (plan-revision-status revision) :validated)
    (validate-plan-revision revision context))
  (let ((compiled (compile-plan (make-plan-compiler)
                                (plan-revision-plan revision))))
    (setf (plan-revision-status revision) :active
          (plan-status (plan-revision-plan revision)) :active)
    compiled))

(defun plan-revision-data (revision)
  "Return a portable plist representation of REVISION."
  (check-type revision plan-revision)
  (list :id (plan-revision-id revision)
        :workflow-id (plan-revision-workflow-id revision)
        :base-revision (plan-revision-base revision)
        :plan (plan-data (plan-revision-plan revision))
        :change-summary (plan-revision-summary revision)
        :validation-result (%copy-data (plan-revision-validation revision))
        :status (plan-revision-status revision)))
