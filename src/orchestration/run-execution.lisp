(in-package #:ailh-orchestration)

;;; RFC-0007 Run Manager execution helpers for orchestration

(defun %run-execution-registry (run-manager context)
  (or (ailh-agent-runtime:run-manager-registry run-manager)
      (and context
           (handler-case (context-resolve-service context :agent-registry)
             (error () nil)))))

(defun %run-execution-ensure-definition (run-manager descriptor context)
  (when descriptor
    (let ((registry (%run-execution-registry run-manager context)))
      (when registry
        (let* ((id (agent-descriptor-id descriptor))
               (version (agent-descriptor-version descriptor))
               (existing (handler-case
                             (ailh-agent-runtime:find-agent-definition
                              registry id :version version)
                           (error () nil))))
          (unless existing
            (let ((definition (agent-descriptor-to-definition descriptor)))
              (handler-case
                  (ailh-agent-runtime:register-agent-definition-version
                   registry definition context)
                (error ()
                  (handler-case
                      (ailh-agent-runtime:register-agent-definition
                       registry definition)
                    (error () nil)))))
            (setf existing (handler-case
                               (ailh-agent-runtime:find-agent-definition
                                registry id :version version)
                             (error () nil))))
          existing)))))

(defun create-orchestration-run (run-manager agent-id task
                                 &key descriptor task-id session-id parent-run-id
                                      metadata context run-id definition-version
                                      request)
  "Create an RFC-0007 Agent Run for AGENT-ID executing TASK through RUN-MANAGER.

When DESCRIPTOR is supplied its definition is registered in the Run Manager's
agent registry if missing. Returns the created RUN object."
  (check-type run-manager ailh-agent-runtime:run-manager)
  (unless (or (and agent-id (symbolp agent-id))
              (%orchestration-non-empty-string-p agent-id))
    (error 'invalid-coordination
           :reason (format nil "Run agent id must be NIL symbol or non-empty string, got ~S."
                           agent-id)))
  (%run-execution-ensure-definition run-manager descriptor context)
  (let* ((task-text (cond
                      ((stringp task) task)
                      ((typep task 'task-record)
                       (format nil "~A: ~A" (task-title task)
                               (task-description task)))
                      ((%plist-p task)
                       (format nil "~A: ~A"
                               (or (getf task :title) (getf task :id) "task")
                               (or (getf task :description)
                                   (getf task :input)
                                   "")))
                      (t (princ-to-string task))))
         (effective-task-id (or task-id
                                (and (typep task 'task-record) (task-id task))
                                (and (%plist-p task)
                                     (or (getf task :id) (getf task :task-id)))))
         (effective-metadata
           (append (list :orchestration-task task-text
                         :orchestration-task-id effective-task-id
                         :orchestration-agent-id agent-id)
                   (copy-list metadata)))
         (effective-request
           (append (list :agent-id agent-id
                         :task-id effective-task-id
                         :session-id session-id
                         :parent-run-id parent-run-id
                         :metadata effective-metadata)
                   (when run-id (list :id run-id))
                   (when definition-version (list :version definition-version))
                   (copy-list request))))
    (ailh-agent-runtime:run-manager-create-run run-manager
                                               effective-request
                                               context)))

(defun execute-orchestration-run (run-manager run &key context)
  "Queue and start RUN through RUN-MANAGER and return its RUN-RESULT.

RUN may be a RUN object or run id string. Returns the terminal RUN-RESULT."
  (check-type run-manager ailh-agent-runtime:run-manager)
  (let* ((run-object (if (typep run 'ailh-agent-runtime:run)
                         run
                         (ailh-agent-runtime:run-manager-get-run run-manager run context)))
         (run-id (ailh-agent-runtime:run-id run-object))
         (state (ailh-agent-runtime:run-state run-object)))
    (when (eq state :created)
      (setf run-object (ailh-agent-runtime:run-manager-queue-run
                        run-manager run-id context)
            state (ailh-agent-runtime:run-state run-object)))
    (cond
      ((eq state :queued)
       (ailh-agent-runtime:run-manager-start-run run-manager run-id context))
      ((eq state :running)
       (ailh-agent-runtime:run-manager-await-run run-manager run-id :context context))
      ((eq state :waiting)
       (ailh-agent-runtime:run-manager-resume-run run-manager run-id context)))
    (let ((final (ailh-agent-runtime:run-manager-get-run run-manager run-id context)))
      (or (ailh-agent-runtime:run-manager-run-result run-manager run-id context)
          (and (ailh-agent-runtime:run-terminal-state-p
                (ailh-agent-runtime:run-state final))
               (ailh-agent-runtime:run-result final))))))

(defun make-run-manager-agent-executor (run-manager &key registry context)
  "Return a coordination executor that executes every assignment as an Agent Run."
  (check-type run-manager ailh-agent-runtime:run-manager)
  (lambda (agent-id task execution-context)
    (let* ((execution-context (or execution-context '()))
           (task-id (or (getf task :id) (getf task :task-id)))
           (run nil))
      (handler-case
          (let ((descriptor
                  (or (getf execution-context :agent-descriptor)
                      (getf execution-context :descriptor)
                      (let* ((effective-registry
                               (or registry
                                   (getf execution-context :agent-registry)
                                   (%run-execution-registry run-manager context)))
                             (resolved (and effective-registry
                                            (registry-agent-descriptor
                                             effective-registry agent-id))))
                        resolved))))
            (setf run
                  (create-orchestration-run
                   run-manager agent-id task
                   :descriptor descriptor
                   :task-id task-id
                   :session-id (getf execution-context :session-id)
                   :parent-run-id (getf execution-context :parent-run-id)
                   :metadata (append (list :coordination-run-id
                                           (getf execution-context :run-id)
                                           :assignment-id
                                           (getf (getf execution-context :assignment)
                                                 :assignment-id))
                                     (getf execution-context :metadata nil))
                   :context (or (getf execution-context :kernel-context) context)))
            (let* ((result (execute-orchestration-run run-manager run :context context))
                   (outcome (ailh-agent-runtime:run-result-outcome result)))
              (list :task-id task-id
                    :agent-id agent-id
                    :run-id (ailh-agent-runtime:run-id run)
                    :status (if (eq outcome :completed) :completed :failed)
                    :output (if (eq outcome :completed)
                                (ailh-agent-runtime:run-result-value result)
                                nil)
                    :provenance (list :source :run-manager
                                      :run-id (ailh-agent-runtime:run-id run)
                                      :outcome outcome)
                    :metadata (list :run-outcome outcome
                                    :run-reason (ailh-agent-runtime:run-result-reason result)
                                    :run-error (ailh-agent-runtime:run-result-error result)
                                    :run-usage (ailh-agent-runtime:run-counters-data
                                                (ailh-agent-runtime:run-counters run))))))
        (error (condition)
          (list :task-id task-id
                :agent-id agent-id
                :run-id (and run (ailh-agent-runtime:run-id run))
                :status :failed
                :output nil
                :provenance (if run
                                (list :source :run-manager
                                      :run-id (ailh-agent-runtime:run-id run))
                                (list :source :run-manager))
                :metadata (list :error-type (type-of condition)
                                :error-message (princ-to-string condition))))))))
