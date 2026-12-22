(in-package #:ailh-orchestration)

;;; Workflow definitions

(defclass workflow-step ()
  ((id :initarg :id
       :reader workflow-step-id)
   (description :initarg :description
                :reader workflow-step-description)
   (prompt :initarg :prompt
           :reader workflow-step-prompt)
   (skill-id :initarg :skill-id
             :initform nil
             :reader workflow-step-skill-id)
   (max-turns :initarg :max-turns
              :initform nil
              :reader workflow-step-max-turns)
   (metadata :initarg :metadata
             :initform nil
             :reader %workflow-step-metadata)
   (output-parser :initarg :output-parser
                  :initform nil
                  :reader workflow-step-output-parser))
  (:documentation "One sequential agent-backed step in a workflow definition."))

(defun %normalize-workflow-output-parser (parser)
  (cond
    ((null parser) nil)
    ((functionp parser) parser)
    ((and (symbolp parser) (fboundp parser)) (symbol-function parser))
    (t
     (error 'invalid-workflow-step
            :reason (format nil "Output parser must be NIL, a function, or fbound symbol, got ~S."
                            parser)))))

(defun make-workflow-step (&key id (description "") prompt skill-id max-turns metadata
                                 output-parser)
  "Create and validate a WORKFLOW-STEP."
  (flet ((invalid (reason)
           (error 'invalid-workflow-step :reason reason)))
    (unless (and id (symbolp id))
      (invalid (format nil "Step id must be a non-nil symbol, got ~S." id)))
    (unless (stringp description)
      (invalid (format nil "Step description must be a string, got ~S." description)))
    (unless (stringp prompt)
      (invalid (format nil "Step prompt must be a string, got ~S." prompt)))
    (unless (or (null skill-id) (and (symbolp skill-id) skill-id))
      (invalid (format nil "Step skill id must be NIL or a non-nil symbol, got ~S."
                       skill-id)))
    (unless (or (null max-turns)
                (and (integerp max-turns) (plusp max-turns)))
      (invalid (format nil "Step max turns must be NIL or a positive integer, got ~S."
                       max-turns)))
    (make-instance 'workflow-step
                   :id id
                   :description description
                   :prompt prompt
                   :skill-id skill-id
                   :max-turns max-turns
                   :metadata (%validate-metadata metadata
                                                (lambda (reason) (invalid reason)))
                   :output-parser (%normalize-workflow-output-parser output-parser))))

(defun workflow-step-metadata (step)
  "Return a fresh copy of STEP's metadata plist."
  (check-type step workflow-step)
  (copy-list (%workflow-step-metadata step)))

(defclass workflow ()
  ((id :initarg :id
       :reader workflow-id)
   (description :initarg :description
                :reader workflow-description)
   (steps :initarg :steps
          :reader %workflow-steps)
   (metadata :initarg :metadata
             :initform nil
             :reader %workflow-metadata)
   (max-turns :initarg :max-turns
              :initform nil
              :reader workflow-max-turns))
  (:documentation "Named sequential workflow definition over agent-backed steps."))

(defun make-workflow (&key id (description "") steps metadata max-turns)
  "Create and validate a WORKFLOW."
  (flet ((invalid (reason)
           (error 'invalid-workflow :reason reason)))
    (unless (and id (symbolp id))
      (invalid (format nil "Workflow id must be a non-nil symbol, got ~S." id)))
    (unless (stringp description)
      (invalid (format nil "Workflow description must be a string, got ~S." description)))
    (unless (if (null max-turns)
                t
                (and (integerp max-turns) (plusp max-turns)))
      (invalid (format nil "Workflow max turns must be NIL or a positive integer, got ~S."
                       max-turns)))
    (unless (and (%proper-list-p steps)
                 (not (null steps))
                 (every (lambda (step) (typep step 'workflow-step)) steps))
      (invalid "Workflow steps must be a non-empty list of WORKFLOW-STEP instances."))
    (let ((seen '()))
      (dolist (step steps)
        (let ((step-id (workflow-step-id step)))
          (when (member step-id seen :test #'eq)
            (error 'duplicate-workflow-step :step-id step-id))
          (push step-id seen))))
    (make-instance 'workflow
                   :id id
                   :description description
                   :steps (copy-list steps)
                   :metadata (%validate-metadata metadata
                                                (lambda (reason) (invalid reason)))
                   :max-turns max-turns)))

(defun workflow-steps (workflow)
  "Return a fresh copy of WORKFLOW's steps."
  (check-type workflow workflow)
  (copy-list (%workflow-steps workflow)))

(defun workflow-metadata (workflow)
  "Return a fresh copy of WORKFLOW's metadata plist."
  (check-type workflow workflow)
  (copy-list (%workflow-metadata workflow)))

(defun workflow-find-step (workflow step-id)
  "Return the step in WORKFLOW with STEP-ID, or NIL."
  (check-type workflow workflow)
  (find step-id (%workflow-steps workflow)
        :key #'workflow-step-id
        :test #'eq))

(defun workflow-step-count (workflow)
  "Return the number of steps in WORKFLOW."
  (check-type workflow workflow)
  (length (%workflow-steps workflow)))

;;; Workflow registry

(defclass workflow-registry ()
  ((workflows :initform (make-hash-table :test #'eq)
              :reader %workflow-registry-table)
   (order :initform '()
          :accessor %workflow-registry-order))
  (:documentation "Registry of workflow definitions keyed by workflow id in registration order."))

(defun make-workflow-registry (&key workflows)
  "Create a workflow registry and register WORKFLOWS in order."
  (check-type workflows list)
  (let ((registry (make-instance 'workflow-registry)))
    (dolist (workflow workflows registry)
      (workflow-registry-register registry workflow))))

(defun workflow-registry-register (registry workflow)
  "Register WORKFLOW in REGISTRY and return WORKFLOW.

Signal DUPLICATE-WORKFLOW when the id is already registered."
  (check-type registry workflow-registry)
  (check-type workflow workflow)
  (let ((id (workflow-id workflow)))
    (when (nth-value 1 (gethash id (%workflow-registry-table registry)))
      (error 'duplicate-workflow :workflow-id id))
    (setf (gethash id (%workflow-registry-table registry)) workflow)
    (setf (%workflow-registry-order registry)
          (append (%workflow-registry-order registry) (list workflow)))
    workflow))

(defun workflow-registry-find (registry workflow-id)
  "Return the workflow with WORKFLOW-ID in REGISTRY, or NIL."
  (check-type registry workflow-registry)
  (gethash workflow-id (%workflow-registry-table registry)))

(defun workflow-registry-remove (registry workflow-id)
  "Remove WORKFLOW-ID from REGISTRY.

Return true when a workflow was removed, NIL otherwise."
  (check-type registry workflow-registry)
  (when (nth-value 1 (gethash workflow-id (%workflow-registry-table registry)))
    (remhash workflow-id (%workflow-registry-table registry))
    (setf (%workflow-registry-order registry)
          (remove-if (lambda (workflow) (eq workflow-id (workflow-id workflow)))
                     (%workflow-registry-order registry)))
    t))

(defun workflow-registry-workflows (registry)
  "Return REGISTRY's workflows in registration order as a fresh list."
  (check-type registry workflow-registry)
  (copy-list (%workflow-registry-order registry)))

(defun workflow-registry-ids (registry)
  "Return REGISTRY's workflow ids in registration order."
  (check-type registry workflow-registry)
  (mapcar #'workflow-id (%workflow-registry-order registry)))

;;; Prompt templates

(defun %invalid-template (reason)
  (error 'invalid-workflow-template :reason reason))

(defun render-workflow-prompt (template &key (input "") (previous "") outputs)
  "Render TEMPLATE substituting {{input}}, {{previous}}, and {{step:ID}}.

OUTPUTS is an alist of (STEP-ID . STRING). Unknown, empty, or unclosed
placeholders signal INVALID-WORKFLOW-TEMPLATE."
  (unless (stringp template)
    (%invalid-template (format nil "Workflow template must be a string, got ~S." template)))
  (unless (stringp input)
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow input must be a string, got ~S." input)))
  (unless (stringp previous)
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow previous output must be a string, got ~S." previous)))
  (unless (and (%proper-list-p outputs)
               (every (lambda (entry)
                        (and (consp entry)
                             (symbolp (car entry))
                             (stringp (cdr entry))))
                      outputs))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow outputs must be an alist of (symbol . string), got ~S."
                           outputs)))
  (let ((position 0)
        (length (length template))
        (stream (make-string-output-stream)))
    (loop while (< position length)
          do (let ((start (search "{{" template :start2 position)))
               (if (null start)
                   (progn
                     (write-string template stream :start position)
                     (return))
                   (progn
                     (write-string template stream :start position :end start)
                     (let ((end (search "}}" template :start2 (+ start 2))))
                       (unless end
                         (%invalid-template
                          (format nil "Unclosed placeholder starting at position ~D." start)))
                       (let* ((raw (subseq template (+ start 2) end))
                              (name (%string-trim-whitespace raw)))
                         (cond
                           ((zerop (length name))
                            (%invalid-template "Empty placeholder '{{}}' is not allowed."))
                           ((string= name "input")
                            (write-string input stream))
                           ((string= name "previous")
                            (write-string previous stream))
                           ((and (> (length name) 5)
                                 (string-equal "step:" (subseq name 0 5)))
                            (let* ((step-name (%string-trim-whitespace (subseq name 5)))
                                   (entry (find step-name outputs
                                                :key (lambda (item) (symbol-name (car item)))
                                                :test #'string-equal)))
                              (unless entry
                                (%invalid-template
                                 (format nil "Unknown step placeholder ~S." name)))
                              (write-string (cdr entry) stream)))
                           (t
                            (%invalid-template
                             (format nil "Unknown placeholder ~S." name))))
                         (setf position (+ end 2))))))))
    (get-output-stream-string stream)))

;;; Results and execution

(defclass workflow-step-result ()
  ((step :initarg :step
         :reader workflow-step-result-step)
   (step-id :initarg :step-id
            :reader workflow-step-result-step-id)
   (index :initarg :index
          :reader workflow-step-result-index)
   (prompt :initarg :prompt
           :initform nil
           :reader workflow-step-result-prompt)
   (output :initarg :output
           :initform nil
           :reader workflow-step-result-output)
   (agent-run-result :initarg :agent-run-result
                     :initform nil
                     :reader workflow-step-result-agent-run-result)
   (status :initarg :status
           :reader workflow-step-result-status)
   (condition :initarg :condition
              :initform nil
              :reader workflow-step-result-condition)
   (structured-output :initarg :structured-output
                      :initform nil
                      :reader workflow-step-result-structured-output))
  (:documentation "Result of executing one workflow step, including rendered prompt and output."))

(defclass workflow-run-result ()
  ((workflow-id :initarg :workflow-id
                :reader workflow-run-result-workflow-id)
   (stop-reason :initarg :stop-reason
                :reader workflow-run-result-stop-reason)
   (step-results :initarg :step-results
                 :reader workflow-run-result-step-results)
   (final-output :initarg :final-output
                 :initform nil
                 :reader workflow-run-result-final-output)
   (condition :initarg :condition
              :initform nil
              :reader workflow-run-result-condition)
   (run-id :initarg :run-id
           :initform nil
           :reader workflow-run-result-run-id)
   (structured-outputs :initarg :structured-outputs
                       :initform nil
                       :reader workflow-run-result-structured-outputs))
  (:documentation "Result of RUN-WORKFLOW: completed or stopped at first step error."))

(defun %normalize-workflow-factory (factory)
  (cond
    ((functionp factory) factory)
    ((and (symbolp factory) (fboundp factory)) (symbol-function factory))
    (t
     (error 'invalid-workflow-execution
            :reason (format nil "Agent factory must be a function or fbound symbol, got ~S."
                            factory)))))

(defun %workflow-step-skill-prompt (step prompt skill-registry)
  (let ((skill-id (workflow-step-skill-id step)))
    (if (null skill-id)
        prompt
        (let* ((registry (or skill-registry
                             (error 'skill-registry-missing)))
               (skill (resolve-skill registry skill-id)))
          (render-skill-prompt skill prompt)))))

(defun %workflow-append (event-log data)
  (when event-log
    (%append-extension event-log :workflow data
                       :source "workflow"
                       :flush t))
  data)

(defun %workflow-event-data-plist (event)
  (let ((data (%copy-extension-data event)))
    (unless (eq :workflow (extension-event-kind event))
      (error 'invalid-workflow-execution
             :reason "Expected a workflow extension event."))
    data))

(defun workflow-extension-events (target &key run-id)
  "Return durable workflow extension events from TARGET, optionally by RUN-ID."
  (let ((events (%extension-events target :kind :workflow)))
    (if run-id
        (remove-if-not (lambda (event)
                         (equal run-id (getf (%copy-extension-data event) :run-id)))
                       events)
        events)))

(defun %workflow-project-states (target)
  (let ((states (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :workflow))
      (let* ((data (%workflow-event-data-plist event))
             (run-id (getf data :run-id))
             (action (getf data :action)))
        (when run-id
          (cond
            ((eq action :run-started)
             (unless (nth-value 1 (gethash run-id states))
               (setf order (append order (list run-id))))
             (setf (gethash run-id states)
                   (list :run-id run-id
                         :workflow-id (getf data :workflow-id)
                         :input (getf data :input "")
                         :status :running
                         :stop-reason nil
                         :final-output ""
                         :condition-text nil
                         :next-step-index (or (getf data :next-step-index) 1)
                         :step-results '())))
            ((nth-value 1 (gethash run-id states))
             (let ((state (gethash run-id states)))
               (cond
                 ((eq action :run-resumed)
                  (setf (getf state :status) :running
                        (getf state :stop-reason) nil
                        (getf state :condition-text) nil
                        (getf state :next-step-index)
                        (or (getf data :next-step-index)
                            (getf state :next-step-index)))
                  (setf (gethash run-id states) state))
                 ((eq action :step-finished)
                  (let* ((index (getf data :index))
                         (result (list :step-id (getf data :step-id)
                                       :index index
                                       :prompt (getf data :prompt)
                                       :output (getf data :output)
                                       :structured-output (getf data :structured-output)
                                       :status (getf data :status :ok)
                                       :condition-text (getf data :condition-text))))
                    (let ((existing (find index (getf state :step-results)
                                          :key (lambda (item) (getf item :index)))))
                      (if existing
                          (setf (getf state :step-results)
                                (mapcar (lambda (item)
                                          (if (eql index (getf item :index))
                                              result item))
                                        (getf state :step-results)))
                          (setf (getf state :step-results)
                                (append (getf state :step-results) (list result)))))
                    (when (eq (getf data :status :ok) :ok)
                      (setf (getf state :final-output) (or (getf data :output) "")))
                    (setf (getf state :next-step-index)
                          (or (getf data :next-step-index)
                              (and (integerp index) (1+ index))))
                    (setf (gethash run-id states) state)))
                 ((eq action :run-finished)
                  (setf (getf state :status) (getf data :status)
                        (getf state :stop-reason) (getf data :stop-reason)
                        (getf state :final-output) (or (getf data :final-output) "")
                        (getf state :condition-text) (getf data :condition-text)
                        (getf state :next-step-index)
                        (or (getf data :next-step-index)
                            (getf state :next-step-index)))
                  (setf (gethash run-id states) state)))))))))
    (mapcar (lambda (run-id)
              (let* ((state (gethash run-id states))
                     (results (getf state :step-results))
                     (structured (loop for result in results
                                       when (eq (getf result :status :ok) :ok)
                                         collect (cons (getf result :step-id)
                                                       (getf result :structured-output)))))
                (append state (list :step-results (copy-tree results)
                                    :structured-outputs structured))))
            order)))

(defun project-workflow-runs (target)
  "Return projected durable workflow run state plists from TARGET."
  (%workflow-project-states target))

(defun project-workflow-run (target run-id)
  "Return the projected state plist for RUN-ID, or NIL."
  (find run-id (project-workflow-runs target)
        :key (lambda (state) (getf state :run-id))
        :test #'equal))

(defun %workflow-definition-content (workflow)
  (list :id (workflow-id workflow)
        :description (workflow-description workflow)
        :steps (mapcar (lambda (step)
                         (list :id (workflow-step-id step)
                               :description (workflow-step-description step)
                               :prompt (workflow-step-prompt step)
                               :skill-id (workflow-step-skill-id step)
                               :max-turns (workflow-step-max-turns step)
                               :metadata (workflow-step-metadata step)
                               :output-parser-p
                               (not (null (workflow-step-output-parser step)))))
                       (workflow-steps workflow))
        :metadata (workflow-metadata workflow)
        :max-turns (workflow-max-turns workflow)))

(defmethod definition-descriptor-of ((workflow workflow))
  (let ((metadata (workflow-metadata workflow)))
    (make-definition-descriptor
     :id (workflow-id workflow)
     :kind :workflow
     :version +definition-default-version+
     :schema :workflow-definition-v1
     :source (or (getf metadata :source) :builtin)
     :owner :orchestration
     :status :active
     :metadata metadata
     :content (%workflow-definition-content workflow))))
