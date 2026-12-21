(in-package #:lisp-harness.orchestration)

;;; Workflow definitions

(defclass <workflow-step> ()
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
  "Create and validate a <WORKFLOW-STEP>."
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
    (make-instance '<workflow-step>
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
  (check-type step <workflow-step>)
  (copy-list (%workflow-step-metadata step)))

(defclass <workflow> ()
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
  "Create and validate a <WORKFLOW>."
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
                 (every (lambda (step) (typep step '<workflow-step>)) steps))
      (invalid "Workflow steps must be a non-empty list of <WORKFLOW-STEP> instances."))
    (let ((seen '()))
      (dolist (step steps)
        (let ((step-id (workflow-step-id step)))
          (when (member step-id seen :test #'eq)
            (error 'duplicate-workflow-step :step-id step-id))
          (push step-id seen))))
    (make-instance '<workflow>
                   :id id
                   :description description
                   :steps (copy-list steps)
                   :metadata (%validate-metadata metadata
                                                (lambda (reason) (invalid reason)))
                   :max-turns max-turns)))

(defun workflow-steps (workflow)
  "Return a fresh copy of WORKFLOW's steps."
  (check-type workflow <workflow>)
  (copy-list (%workflow-steps workflow)))

(defun workflow-metadata (workflow)
  "Return a fresh copy of WORKFLOW's metadata plist."
  (check-type workflow <workflow>)
  (copy-list (%workflow-metadata workflow)))

(defun workflow-find-step (workflow step-id)
  "Return the step in WORKFLOW with STEP-ID, or NIL."
  (check-type workflow <workflow>)
  (find step-id (%workflow-steps workflow)
        :key #'workflow-step-id
        :test #'eq))

(defun workflow-step-count (workflow)
  "Return the number of steps in WORKFLOW."
  (check-type workflow <workflow>)
  (length (%workflow-steps workflow)))

;;; Workflow registry

(defclass <workflow-registry> ()
  ((workflows :initform (make-hash-table :test #'eq)
              :reader %workflow-registry-table)
   (order :initform '()
          :accessor %workflow-registry-order))
  (:documentation "Registry of workflow definitions keyed by workflow id in registration order."))

(defun make-workflow-registry (&key workflows)
  "Create a workflow registry and register WORKFLOWS in order."
  (check-type workflows list)
  (let ((registry (make-instance '<workflow-registry>)))
    (dolist (workflow workflows registry)
      (workflow-registry-register registry workflow))))

(defun workflow-registry-register (registry workflow)
  "Register WORKFLOW in REGISTRY and return WORKFLOW.

Signal DUPLICATE-WORKFLOW when the id is already registered."
  (check-type registry <workflow-registry>)
  (check-type workflow <workflow>)
  (let ((id (workflow-id workflow)))
    (when (nth-value 1 (gethash id (%workflow-registry-table registry)))
      (error 'duplicate-workflow :workflow-id id))
    (setf (gethash id (%workflow-registry-table registry)) workflow)
    (setf (%workflow-registry-order registry)
          (append (%workflow-registry-order registry) (list workflow)))
    workflow))

(defun workflow-registry-find (registry workflow-id)
  "Return the workflow with WORKFLOW-ID in REGISTRY, or NIL."
  (check-type registry <workflow-registry>)
  (gethash workflow-id (%workflow-registry-table registry)))

(defun workflow-registry-remove (registry workflow-id)
  "Remove WORKFLOW-ID from REGISTRY.

Return true when a workflow was removed, NIL otherwise."
  (check-type registry <workflow-registry>)
  (when (nth-value 1 (gethash workflow-id (%workflow-registry-table registry)))
    (remhash workflow-id (%workflow-registry-table registry))
    (setf (%workflow-registry-order registry)
          (remove-if (lambda (workflow) (eq workflow-id (workflow-id workflow)))
                     (%workflow-registry-order registry)))
    t))

(defun workflow-registry-workflows (registry)
  "Return REGISTRY's workflows in registration order as a fresh list."
  (check-type registry <workflow-registry>)
  (copy-list (%workflow-registry-order registry)))

(defun workflow-registry-ids (registry)
  "Return REGISTRY's workflow ids in registration order."
  (check-type registry <workflow-registry>)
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

(defclass <workflow-step-result> ()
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

(defclass <workflow-run-result> ()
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

(defun %workflow-cancelled-token-p (token)
  (and token (cancellation-token-cancelled-p token)))

(defun %workflow-cancelled-condition (token)
  (make-condition 'workflow-cancelled
                  :reason (or (and token (cancellation-token-reason token))
                              "Workflow was cancelled.")))

(defun %workflow-approval-call (hook info)
  (multiple-value-bind (approved reason) (funcall hook info)
    (values (and approved t)
            (cond ((stringp reason) reason)
                  ((null reason) (if approved nil "Denied by workflow approval hook."))
                  (t (princ-to-string reason))))))

(defun %workflow-normalize-approval-hook (hook)
  (cond
    ((null hook) nil)
    ((functionp hook) hook)
    ((and (symbolp hook) (fboundp hook)) (symbol-function hook))
    (t
     (error 'invalid-workflow-execution
            :reason (format nil "Approval hook must be NIL, a function, or fbound symbol, got ~S."
                            hook)))))

(defun %workflow-make-run-result (workflow run-id stop-reason results final-output
                                          condition structured-outputs)
  (make-instance '<workflow-run-result>
                 :workflow-id (workflow-id workflow)
                 :run-id run-id
                 :stop-reason stop-reason
                 :step-results (copy-list results)
                 :final-output final-output
                 :condition condition
                 :structured-outputs (copy-list structured-outputs)))

(defun %workflow-step-result-from-projection (workflow result)
  (let* ((step-id (getf result :step-id))
         (step (workflow-find-step workflow step-id)))
    (make-instance '<workflow-step-result>
                   :step step
                   :step-id step-id
                   :index (getf result :index)
                   :prompt (getf result :prompt)
                   :output (getf result :output)
                   :agent-run-result nil
                   :status (getf result :status :ok)
                   :condition nil
                   :structured-output (getf result :structured-output))))

(defun %workflow-state-outputs (results)
  (let ((outputs '()))
    (dolist (result results)
      (when (and (eq (getf result :status :ok) :ok)
                 (getf result :step-id))
        (setf outputs (append outputs
                              (list (cons (getf result :step-id)
                                          (or (getf result :output) "")))))))
    outputs))

(defun %run-workflow-loop (workflow &key input agent-factory skill-registry event-log
                                      run-id cancellation-token approval-hook
                                      resume-state)
  (let* ((factory (%normalize-workflow-factory agent-factory))
         (approval (%workflow-normalize-approval-hook approval-hook))
         (steps (workflow-steps workflow))
         (start-index (if resume-state
                          (or (getf resume-state :next-step-index) 1)
                          1))
         (effective-input (if resume-state
                              (or (getf resume-state :input) "")
                              input))
         (prior-projected
           (if resume-state
               (remove-if
                (lambda (item)
                  (or (not (eq (getf item :status :ok) :ok))
                      (>= (getf item :index 1) start-index)))
                (getf resume-state :step-results))
               '()))
         (prior-results
           (mapcar (lambda (item)
                     (%workflow-step-result-from-projection workflow item))
                   prior-projected))
         (outputs (%workflow-state-outputs prior-projected))
         (previous (or (getf resume-state :final-output) ""))
         (structured-outputs
           (if resume-state
               (loop for result in prior-projected
                     when (eq (getf result :status :ok) :ok)
                       collect (cons (getf result :step-id)
                                     (getf result :structured-output)))
               '()))
         (results (copy-list prior-results))
         (index 0))
    (when resume-state
      (%workflow-append event-log
                        (list :action :run-resumed
                              :workflow-id (workflow-id workflow)
                              :run-id run-id
                              :next-step-index start-index)))
    (dolist (step steps)
      (incf index)
      (when (>= index start-index)
        (when (%workflow-cancelled-token-p cancellation-token)
          (let ((condition (%workflow-cancelled-condition cancellation-token)))
            (%workflow-append event-log
                              (list :action :run-finished
                                    :workflow-id (workflow-id workflow)
                                    :run-id run-id
                                    :status :cancelled
                                    :stop-reason :cancelled
                                    :next-step-index index
                                    :final-output previous
                                    :condition-text (format nil "~A" condition)))
            (return-from %run-workflow-loop
              (%workflow-make-run-result workflow run-id :cancelled results previous
                                         condition structured-outputs))))
        (let ((rendered nil))
          (handler-case
              (let* ((raw-prompt
                       (render-workflow-prompt (workflow-step-prompt step)
                                               :input effective-input
                                               :previous previous
                                               :outputs outputs))
                     (rendered-prompt
                       (%workflow-step-skill-prompt step raw-prompt skill-registry)))
                (setf rendered rendered-prompt)
                (when approval
                  (multiple-value-bind (approved reason)
                      (%workflow-approval-call
                       approval
                       (list :workflow-id (workflow-id workflow)
                             :run-id run-id
                             :step-id (workflow-step-id step)
                             :step-index index
                             :prompt rendered-prompt
                             :input effective-input))
                    (unless approved
                      (let* ((condition
                               (make-condition 'workflow-approval-denied
                                               :step-id (workflow-step-id step)
                                               :reason reason))
                             (step-result
                               (make-instance '<workflow-step-result>
                                              :step step
                                              :step-id (workflow-step-id step)
                                              :index index
                                              :prompt rendered-prompt
                                              :output nil
                                              :agent-run-result nil
                                              :status :denied
                                              :condition condition)))
                        (setf results (append results (list step-result)))
                        (%workflow-append event-log
                                          (list :action :step-started
                                                :run-id run-id
                                                :step-id (workflow-step-id step)
                                                :index index
                                                :prompt rendered-prompt))
                        (%workflow-append event-log
                                          (list :action :step-finished
                                                :run-id run-id
                                                :step-id (workflow-step-id step)
                                                :index index
                                                :prompt rendered-prompt
                                                :status :denied
                                                :next-step-index index
                                                :condition-text reason))
                        (%workflow-append event-log
                                          (list :action :run-finished
                                                :workflow-id (workflow-id workflow)
                                                :run-id run-id
                                                :status :approval-denied
                                                :stop-reason :approval-denied
                                                :next-step-index index
                                                :final-output previous
                                                :condition-text reason))
                        (return-from %run-workflow-loop
                          (%workflow-make-run-result
                           workflow run-id :approval-denied results previous
                           condition structured-outputs))))))
                (%workflow-append event-log
                                  (list :action :step-started
                                        :run-id run-id
                                        :step-id (workflow-step-id step)
                                        :index index
                                        :prompt rendered-prompt))
                (when (%workflow-cancelled-token-p cancellation-token)
                  (let ((condition (%workflow-cancelled-condition cancellation-token)))
                    (%workflow-append event-log
                                      (list :action :run-finished
                                            :workflow-id (workflow-id workflow)
                                            :run-id run-id
                                            :status :cancelled
                                            :stop-reason :cancelled
                                            :next-step-index index
                                            :final-output previous
                                            :condition-text (format nil "~A" condition)))
                    (return-from %run-workflow-loop
                      (%workflow-make-run-result workflow run-id :cancelled results
                                                 previous condition structured-outputs))))
                (let* ((agent (funcall factory step rendered-prompt)))
                  (unless (typep agent '<agent>)
                    (error 'invalid-workflow-execution
                           :reason
                           (format nil "Agent factory for step ~S returned ~S, not an <AGENT>."
                                   (workflow-step-id step) agent)))
                  (conversation-append-message (agent-conversation agent)
                                               (make-user-message rendered-prompt))
                  (let* ((max-turns (or (workflow-step-max-turns step)
                                        (workflow-max-turns workflow)))
                         (run-result
                           (if cancellation-token
                               (if max-turns
                                   (run-agent agent :max-turns max-turns
                                              :cancellation-token cancellation-token)
                                   (run-agent agent :cancellation-token cancellation-token))
                               (if max-turns
                                   (run-agent agent :max-turns max-turns)
                                   (run-agent agent))))
                         (stop-reason (agent-run-result-stop-reason run-result)))
                    (unless (typep run-result '<agent-run-result>)
                      (error 'invalid-workflow-execution
                             :reason
                             (format nil "RUN-AGENT for step ~S returned ~S, not an <AGENT-RUN-RESULT>."
                                     (workflow-step-id step) run-result)))
                    (when (or (eq stop-reason :cancelled)
                              (%workflow-cancelled-token-p cancellation-token))
                      (let ((condition (%workflow-cancelled-condition cancellation-token)))
                        (setf results
                              (append results
                                      (list (make-instance '<workflow-step-result>
                                                           :step step
                                                           :step-id (workflow-step-id step)
                                                           :index index
                                                           :prompt rendered-prompt
                                                           :output nil
                                                           :agent-run-result run-result
                                                           :status :cancelled
                                                           :condition condition))))
                        (%workflow-append event-log
                                          (list :action :step-finished
                                                :run-id run-id
                                                :step-id (workflow-step-id step)
                                                :index index
                                                :prompt rendered-prompt
                                                :status :cancelled
                                                :next-step-index index
                                                :condition-text (format nil "~A" condition)))
                        (%workflow-append event-log
                                          (list :action :run-finished
                                                :workflow-id (workflow-id workflow)
                                                :run-id run-id
                                                :status :cancelled
                                                :stop-reason :cancelled
                                                :next-step-index index
                                                :final-output previous
                                                :condition-text (format nil "~A" condition)))
                        (return-from %run-workflow-loop
                          (%workflow-make-run-result workflow run-id :cancelled results
                                                     previous condition structured-outputs))))
                    (let* ((final-message (agent-run-result-final-message run-result))
                           (output (if final-message (message-content final-message) ""))
                           (parser (workflow-step-output-parser step))
                           (structured-output
                             (when parser (funcall parser step output))))
                      (%workflow-append
                       event-log
                       (list :action :step-finished
                             :run-id run-id
                             :step-id (workflow-step-id step)
                             :index index
                             :prompt rendered-prompt
                             :output output
                             :structured-output structured-output
                             :status :ok
                             :next-step-index (1+ index)))
                      (setf previous output)
                      (setf outputs (append outputs
                                            (list (cons (workflow-step-id step) output))))
                      (setf structured-outputs
                            (append structured-outputs
                                    (list (cons (workflow-step-id step)
                                                structured-output))))
                      (setf results
                            (append results
                                    (list (make-instance '<workflow-step-result>
                                                         :step step
                                                         :step-id (workflow-step-id step)
                                                         :index index
                                                         :prompt rendered-prompt
                                                         :output output
                                                         :agent-run-result run-result
                                                         :status :ok
                                                         :condition nil
                                                         :structured-output structured-output))))))))
            (agent-cancelled (condition)
              (declare (ignore condition))
              (let ((cancelled (%workflow-cancelled-condition cancellation-token)))
                (setf results
                      (append results
                              (list (make-instance '<workflow-step-result>
                                                   :step step
                                                   :step-id (workflow-step-id step)
                                                   :index index
                                                   :prompt rendered
                                                   :output nil
                                                   :agent-run-result nil
                                                   :status :cancelled
                                                   :condition cancelled))))
                (%workflow-append event-log
                                  (list :action :step-finished
                                        :run-id run-id
                                        :step-id (workflow-step-id step)
                                        :index index
                                        :prompt rendered
                                        :status :cancelled
                                        :next-step-index index
                                        :condition-text (format nil "~A" cancelled)))
                (%workflow-append event-log
                                  (list :action :run-finished
                                        :workflow-id (workflow-id workflow)
                                        :run-id run-id
                                        :status :cancelled
                                        :stop-reason :cancelled
                                        :next-step-index index
                                        :final-output previous
                                        :condition-text (format nil "~A" cancelled)))
                (return-from %run-workflow-loop
                  (%workflow-make-run-result workflow run-id :cancelled results
                                             previous cancelled structured-outputs))))
            (error (condition)
              (setf results
                    (append results
                            (list (make-instance '<workflow-step-result>
                                                 :step step
                                                 :step-id (workflow-step-id step)
                                                 :index index
                                                 :prompt rendered
                                                 :output nil
                                                 :agent-run-result nil
                                                 :status :error
                                                 :condition condition))))
              (%workflow-append event-log
                                (list :action :step-finished
                                      :run-id run-id
                                      :step-id (workflow-step-id step)
                                      :index index
                                      :prompt rendered
                                      :status :error
                                      :next-step-index index
                                      :condition-text (format nil "~A" condition)))
              (%workflow-append event-log
                                (list :action :run-finished
                                      :workflow-id (workflow-id workflow)
                                      :run-id run-id
                                      :status :error
                                      :stop-reason :error
                                      :next-step-index index
                                      :final-output previous
                                      :condition-text (format nil "~A" condition)))
              (return-from %run-workflow-loop
                (%workflow-make-run-result workflow run-id :error results previous
                                           condition structured-outputs)))))))
    (%workflow-append event-log
                      (list :action :run-finished
                            :workflow-id (workflow-id workflow)
                            :run-id run-id
                            :status :completed
                            :stop-reason :completed
                            :next-step-index (1+ (length steps))
                            :final-output previous))
    (%workflow-make-run-result workflow run-id :completed results previous nil
                               structured-outputs)))

(defun %next-workflow-run-id (workflow event-log)
  (if event-log
      (let* ((runs (project-workflow-runs event-log))
             (count (count (workflow-id workflow) runs
                           :key (lambda (state) (getf state :workflow-id))
                           :test #'eq)))
        (format nil "~A-run-~D" (workflow-id workflow) (1+ count)))
      (format nil "~A-run-1" (workflow-id workflow))))

(defun run-workflow (workflow &key (input "") agent-factory skill-registry
                             event-log run-id cancellation-token approval-hook)
  "Execute WORKFLOW sequentially and return a <WORKFLOW-RUN-RESULT>.

AGENT-FACTORY is called as (funcall agent-factory step prompt) and must return
a fresh <AGENT>. Step prompts support {{input}}, {{previous}}, and {{step:ID}}.
Optional EVENT-LOG (<SESSION-LOG> or <SESSION-HANDLE>) records durable workflow
run/step extension events. CANCELLATION-TOKEN cooperatively stops execution;
APPROVAL-HOOK is called before each step with a context plist and may deny by
returning NIL or (VALUES NIL reason). Step OUTPUT-PARSER functions produce
structured outputs persisted in results/events."
  (check-type workflow <workflow>)
  (unless (stringp input)
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow input must be a string, got ~S." input)))
  (when skill-registry
    (unless (typep skill-registry '<skill-registry>)
      (error 'invalid-workflow-execution
             :reason (format nil "Skill registry must be NIL or a <SKILL-REGISTRY>, got ~S."
                             skill-registry))))
  (when (and event-log
             (not (or (typep event-log '<session-log>)
                      (typep event-log '<session-handle>))))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow event log must be NIL, a <SESSION-LOG>, or a <SESSION-HANDLE>, got ~S."
                           event-log)))
  (when (and run-id (not (and (stringp run-id) (plusp (length run-id)))))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow run id must be NIL or a non-empty string, got ~S."
                           run-id)))
  (when (and cancellation-token (not (typep cancellation-token '<cancellation-token>)))
    (error 'invalid-workflow-execution
           :reason (format nil "Cancellation token must be NIL or a <CANCELLATION-TOKEN>, got ~S."
                           cancellation-token)))
  (let ((effective-run-id (or run-id (%next-workflow-run-id workflow event-log))))
    (when event-log
      (%workflow-append event-log
                        (list :action :run-started
                              :workflow-id (workflow-id workflow)
                              :run-id effective-run-id
                              :input input
                              :status :running
                              :next-step-index 1)))
    (%run-workflow-loop workflow
                        :input input
                        :agent-factory agent-factory
                        :skill-registry skill-registry
                        :event-log event-log
                        :run-id effective-run-id
                        :cancellation-token cancellation-token
                        :approval-hook approval-hook
                        :resume-state nil)))

(defun resume-workflow (workflow &key run-id event-log agent-factory skill-registry
                                     cancellation-token approval-hook)
  "Resume an incomplete durable workflow run from its projected next step.

EVENT-LOG and RUN-ID are required. Prior completed steps are included in the
returned result and their outputs/structured outputs feed remaining prompts.
Cancelled, approval-denied, error, or interrupted running runs can be resumed."
  (check-type workflow <workflow>)
  (unless event-log
    (error 'invalid-workflow-execution :reason "RESUME-WORKFLOW requires :EVENT-LOG."))
  (unless (and (stringp run-id) (plusp (length run-id)))
    (error 'invalid-workflow-execution
           :reason (format nil "RESUME-WORKFLOW requires a non-empty :RUN-ID, got ~S."
                           run-id)))
  (when (and cancellation-token (not (typep cancellation-token '<cancellation-token>)))
    (error 'invalid-workflow-execution
           :reason (format nil "Cancellation token must be NIL or a <CANCELLATION-TOKEN>, got ~S."
                           cancellation-token)))
  (let ((state (project-workflow-run event-log run-id)))
    (unless state
      (error 'invalid-workflow-execution
             :reason (format nil "Cannot resume unknown workflow run ~S." run-id)))
    (unless (eq (getf state :workflow-id) (workflow-id workflow))
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow run ~S belongs to ~S, not ~S."
                             run-id (getf state :workflow-id) (workflow-id workflow))))
    (when (eq (getf state :status) :completed)
      (error 'invalid-workflow-execution
             :reason (format nil "Workflow run ~S is already completed." run-id)))
    (%run-workflow-loop workflow
                        :input (getf state :input "")
                        :agent-factory agent-factory
                        :skill-registry skill-registry
                        :event-log event-log
                        :run-id run-id
                        :cancellation-token cancellation-token
                        :approval-hook approval-hook
                        :resume-state state)))
