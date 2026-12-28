(in-package #:ailh-orchestration)

;;; Security Manager-aware agent selection

(defun %selection-invalid (reason)
  (error 'invalid-coordination :reason reason))

(defun %selection-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %selection-validate-id (value description)
  (unless (%selection-id-p value)
    (%selection-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun %selection-context-security-manager (context)
  (let ((manager (getf context :security-manager)))
    (when (and manager (not (typep manager 'security-manager)))
      (%selection-invalid
       (format nil "Coordination :SECURITY-MANAGER must be NIL or SECURITY-MANAGER, got ~S."
               manager)))
    manager))

(defun %selection-context-principal (context)
  (let ((principal (or (getf context :principal)
                       (getf context :security-principal))))
    (when (and principal (not (typep principal 'security-principal)))
      (%selection-invalid
       (format nil "Coordination :PRINCIPAL must be NIL or SECURITY-PRINCIPAL, got ~S."
               principal)))
    principal))

(defun %selection-context-tenant (context)
  (cond
    ((not (%plist-p context)) nil)
    (t (or (getf context :tenant-id)
           (getf context :identity-tenant-id)
           (let ((principal (or (getf context :principal)
                                (getf context :security-principal))))
             (and (typep principal 'security-principal)
                  (getf (security-principal-attributes principal) :tenant-id)))))))

(defun %selection-tenant-denial (agent-id task context)
  (let ((source-tenant (%selection-context-tenant context))
        (target-tenant (%selection-task-tenant task)))
    (when (and source-tenant target-tenant
               (not (tenant-isolation-allowed-p source-tenant target-tenant)))
      (make-policy-decision
       :decision :deny
       :reason (format nil "Tenant isolation denied selecting agent ~S for tenant ~S from tenant ~S."
                       agent-id target-tenant source-tenant)
       :matched-rules '(:tenant-isolation)))))

(defun %selection-task-data (task)
  (cond
    ((typep task 'task-record)
     (let ((metadata (task-metadata task)))
       (list :id (task-id task)
             :title (task-title task)
             :type (or (getf metadata :task-type)
                       (getf metadata :type))
             :role (getf metadata :role)
             :required-capabilities
             (or (getf metadata :required-capabilities)
                 (getf metadata :capabilities)))))
    ((%plist-p task)
     (list :id (or (getf task :id) (getf task :task-id))
           :title (getf task :title nil)
           :type (or (getf task :type) (getf task :task-type))
           :role (getf task :role)
           :required-capabilities
           (or (getf task :required-capabilities)
               (getf task :capabilities))))
    (t
     (list :id nil :title nil :type nil :role nil
           :required-capabilities nil))))

(defun evaluate-agent-selection-security (agent-id task
                                          &key security-manager principal
                                               context metadata)
  "Evaluate Security Manager policy for selecting AGENT-ID for TASK.

Returns NIL when no security manager is supplied, otherwise a POLICY-DECISION.
The default action is :AGENT-DISPATCH with AGENT-ID as the resource and task
metadata included in the security request metadata."
  (%selection-validate-id agent-id "Agent selection security agent-id")
  (when (and security-manager
             (not (typep security-manager 'security-manager)))
    (%selection-invalid
     (format nil "Security manager must be NIL or SECURITY-MANAGER, got ~S."
             security-manager)))
  (when (and principal (not (typep principal 'security-principal)))
    (%selection-invalid
     (format nil "Security principal must be NIL or SECURITY-PRINCIPAL, got ~S."
             principal)))
  (when (and metadata (not (%plist-p metadata)))
    (%selection-invalid
     (format nil "Agent selection security metadata must be NIL or a plist, got ~S."
             metadata)))
  (let ((tenant-denial (%selection-tenant-denial agent-id task context)))
    (when tenant-denial
      (return-from evaluate-agent-selection-security tenant-denial)))
  (when security-manager
    (let* ((task-data (%selection-task-data task))
           (task-id (getf task-data :id))
           (action (or (getf metadata :security-action)
                       (and (%plist-p context)
                            (getf context :security-action))
                       :agent-dispatch))
           (request-metadata
             (append
              (list :component :orchestration
                    :agent-id agent-id
                    :task-id task-id
                    :task-type (getf task-data :type)
                    :required-capabilities
                    (copy-list (getf task-data :required-capabilities))
                    :role (getf task-data :role)
                    :tenant-id (%selection-context-tenant context)
                    :task-tenant-id (%selection-task-tenant task))
              (copy-list metadata)))
           (request
             (make-security-request
              :principal principal
              :action action
              :resource agent-id
              :context context
              :metadata request-metadata)))
      (%validate-metadata request-metadata
                          (lambda (reason) (%selection-invalid reason)))
      (evaluate-policy security-manager request))))

(defun authorize-agent-selection (agent-id task
                                  &key security-manager principal context metadata)
  "Authorize selecting AGENT-ID for TASK or signal AGENT-SELECTION-DENIED."
  (let ((decision (evaluate-agent-selection-security
                   agent-id task
                   :security-manager security-manager
                   :principal principal
                   :context context
                   :metadata metadata)))
    (when (and decision (not (policy-decision-allowed-p decision)))
      (error 'agent-selection-denied
             :reason (or (policy-decision-reason decision)
                         (if (policy-decision-approval-required-p decision)
                             "Security policy requires approval before selecting this agent."
                             "Security policy denied agent selection."))
             :agent-id agent-id
             :task-id (getf (%selection-task-data task) :id)
             :decision decision
             :denied-agent-ids (list agent-id)))
    decision))
