(in-package #:ailh-dsl)

;;; Adapt declarative definitions to owning-domain public constructors

(defun %policy-plist-value (value)
  (cond
    ((null value) nil)
    ((and (%proper-plist-p value)
          (loop for (key nil) on value by #'cddr always (keywordp key)))
     (copy-tree value))
    ((and (listp value) (keywordp (first value)))
     (let ((adjusted (list* :mode (first value) (rest value))))
       (if (and (%proper-plist-p adjusted)
                (loop for (key nil) on adjusted by #'cddr always (keywordp key)))
           adjusted
           (list :mode value))))
    ((keywordp value) (list :mode value))
    (t (list :value value))))

(defun %reference-or-plist-policy (value)
  (cond
    ((null value) nil)
    ((%proper-plist-p value) (copy-tree value))
    ((or (keywordp value) (symbolp value) (stringp value))
     (list :id value))
    ((listp value) (list :options (copy-tree value)))
    (t (list :value value))))

(defun %agent-domain-policy (content key)
  (let ((value (getf content key)))
    (if (eq key :model)
        (cond
          ((null value) nil)
          ((%proper-plist-p value) (copy-tree value))
          ((%reference-id value) (list :id (%reference-id value)))
          ((listp value) (list :options (copy-tree value)))
          (t nil))
        (%reference-or-plist-policy value))))

(defun %workflow-step-domain-plist (step)
  (let ((result (list :id (getf step :id)
                      :name (getf step :name)
                      :kind (getf step :kind :agent)
                      :dependencies (copy-list (getf step :dependencies)))))
    (dolist (key '(:input-mapping :output-schema :metadata))
      (let ((value (getf step key)))
        (when (and value (%proper-plist-p value))
          (setf result (append result (list key (copy-tree value)))))))
    (dolist (key '(:prompt :skill-id :max-turns :max-attempts :retry-delay
                   :timeout :tool-id :agent :idempotency))
      (let ((value (getf step key)))
        (when (and value (%safe-data-p value))
          (setf result (append result (list key (%copy-data value)))))))
    result))

(defun %workflow-domain-step-list (definition)
  (mapcar (lambda (step)
            (let* ((metadata (getf step :metadata))
                   (extra (append (when (getf step :condition)
                                    (list :condition-form (getf step :condition)))
                                  (when (getf step :input)
                                    (list :input-form (getf step :input)))
                                  (when (getf step :output)
                                    (list :output-form (getf step :output))))))
              (if extra
                  (let ((plist (%workflow-step-domain-plist step)))
                    (setf (getf plist :metadata)
                          (append (copy-list metadata) extra))
                    plist)
                  (%workflow-step-domain-plist step))))
          (workflow-definition-steps definition)))

(defun %agent-domain-definition (definition)
  (let ((content (definition-content definition)))
    (make-agent-definition
     :id (definition-id definition)
     :name (definition-name definition)
     :version (definition-version definition)
     :description (getf content :description)
     :instructions (or (getf content :system-prompt)
                       (getf content :instructions))
     :model-policy (%agent-domain-policy content :model)
     :tools (copy-list (getf content :tools))
     :skills (copy-list (getf content :skills))
     :capabilities (copy-list (getf content :capabilities))
     :supported-tasks (copy-list (getf content :supported-tasks))
     :context-policy (%reference-or-plist-policy (getf content :context))
     :execution-policy (%reference-or-plist-policy (getf content :execution))
     :handoff-policy (%reference-or-plist-policy (getf content :delegation))
     :middleware (copy-list (getf content :middleware))
     :metadata (copy-tree (definition-metadata definition)))))

(defun %tool-domain-id (id)
  (cond
    ((keywordp id) id)
    ((and (symbolp id) id) id)
    ((and (stringp id) (plusp (length id)))
     (intern (string-upcase id) :keyword))
    (t :tool)))

(defun %tool-domain-definition (definition)
  (let* ((content (definition-content definition))
         (timeout (getf content :timeout))
         (side-effects (getf content :side-effects)))
    (make-tool-definition
     :id (%tool-domain-id (definition-id definition))
     :name (definition-name definition)
     :version (definition-version definition)
     :description (or (getf content :description) "")
     :parameters nil
     :input-schema (copy-tree (getf content :input-schema))
     :output-schema (copy-tree (getf content :output-schema))
     :timeout (and (realp timeout) (plusp timeout) timeout)
     :host-mode (or (%keyword-value (getf content :host-mode) :in-process) :in-process)
     :concurrency-safety (or (%keyword-value (getf content :concurrency-safety) :exclusive)
                             :exclusive)
     :side-effect-p (and side-effects (not (eq side-effects :read-only)))
     :side-effect-class (getf content :side-effects)
     :idempotency (getf content :idempotency)
     :required-capabilities (copy-list (getf content :capabilities))
     :provider-id (%reference-id (getf content :provider))
     :operation (getf content :operation)
     :security-profile (%policy-plist-value (getf content :security-profile))
     :error-contract (%policy-plist-value (getf content :error-contract))
     :tags (copy-list (getf content :tags))
     :metadata (append (copy-list (definition-metadata definition))
                       (list :dsl-form (definition-form definition))))))

(defun %workflow-domain-id (id)
  (cond
    ((keywordp id) id)
    ((and (symbolp id) id) id)
    ((and (stringp id) (plusp (length id)))
     (intern (string-upcase id) :keyword))
    (t :workflow)))

(defun %workflow-domain-definition (definition)
  (let* ((content (definition-content definition))
         (dependencies (getf content :dependencies-clause))
         (timeout (getf content :timeout))
         (deadline (getf content :deadline)))
    (make-workflow-definition
     :id (%workflow-domain-id (definition-id definition))
     :name (definition-name definition)
     :version (definition-version definition)
     :description (or (getf content :description) "")
     :input-schema (copy-tree (getf content :input))
     :output-schema (copy-tree (getf content :output))
     :steps (%workflow-domain-step-list definition)
     :dependencies (cond ((%proper-plist-p dependencies) (copy-tree dependencies))
                         ((and (%proper-list-p dependencies)
                               (every #'consp dependencies))
                          (copy-tree dependencies))
                         (t nil))
     :policies (%policy-plist-value (or (getf content :policies)
                                       (getf content :policy)))
     :metadata (copy-tree (definition-metadata definition))
     :max-turns (getf content :max-turns)
     :parallel-p (if (getf content :parallel) t nil)
     :max-parallel (or (getf content :max-parallel) 1)
     :budget (copy-tree (getf content :budget))
     :timeout (and (realp timeout) timeout)
     :deadline (and (realp deadline) deadline))))

;;; Declarative policy evaluation and RFC-0023 Security Manager integration

(defun %request-property (request key)
  (cond
    ((typep request 'security-request)
     (case key
       (:action (security-request-action request))
       (:resource (security-request-resource request))
       (:tool-id (security-request-tool-id request))
       (:permission (security-request-permission request))
       (:scope (let ((metadata (security-request-metadata request)))
                 (and (%proper-plist-p metadata) (getf metadata :scope))))
       (:operation (let ((context (security-request-context request)))
                     (and (%proper-plist-p context) (getf context :operation))))
       (:capability (let ((metadata (security-request-metadata request)))
                      (and (%proper-plist-p metadata) (getf metadata :capability))))
       (:approvals (let ((metadata (security-request-metadata request)))
                     (and (%proper-plist-p metadata) (getf metadata :approvals))))
       (otherwise (let ((metadata (security-request-metadata request)))
                    (and (%proper-plist-p metadata) (getf metadata key))))))
    ((%proper-plist-p request)
     (getf request key))
    (t nil)))

(defun %request-unless-satisfied-p (rule request)
  (let ((token (getf rule :unless)))
    (and token
         (let ((approvals (%request-property request :approvals))
               (metadata-token (%request-property request token)))
           (or (member token approvals :test #'eq)
               (and metadata-token t))))))

(defun %rule-matches-p (rule request)
  (and (not (%request-unless-satisfied-p rule request))
       (loop for key in '(:action :resource :tool-id :permission :scope :operation)
             for expected = (getf rule key)
             always (or (null expected)
                        (let ((actual (%request-property request key)))
                          (and actual
                               (or (equal expected actual)
                                   (%id-equal-p expected actual))))))
       (let ((capability-rule (getf rule :requires-capability)))
         (or (null capability-rule)
             (let ((actual (%request-property request :capability)))
               (if (eq capability-rule t)
                   (and actual t)
                   (and actual (or (equal capability-rule actual)
                                   (%id-equal-p capability-rule actual)))))))))

(defun %rule-obligations (rule)
  (let ((obligations '()))
    (loop for (key value) on rule by #'cddr
          unless (member key '(:decision :action :resource :tool-id :permission
                               :scope :operation :requires-capability :unless)
                       :test #'eq)
            do (setf obligations (append obligations (list key value))))
    obligations))

(defun %policy-evaluation-result (decision rule decision-source obligations
                                  &key default-p)
  (list :decision decision
        :reason (if default-p
                    (format nil "Policy ~A applied its default ~A decision."
                            decision-source (symbol-name decision))
                    (format nil "Policy ~A matched ~A rule."
                            decision-source (symbol-name decision)))
        :matched-rules (when rule (list (getf rule :decision)))
        :obligations obligations
        :approval-required-p (and (member decision '(:require-approval :indeterminate)
                                           :test #'eq)
                                  t)
        :audit-level :standard))

(defun policy-definition-evaluate (definition request)
  "Evaluate DEFINITION's declarative policy rules against REQUEST.

Rules are plain data (no arbitrary evaluation). Mandatory deny wins; conflicts
fail closed. The result is a policy decision plist accepted by
AILH-SECURITY:MAKE-SECURITY-POLICY."
  (check-type definition policy-definition)
  (let* ((rules (policy-definition-rules definition))
         (matching (remove-if-not (lambda (rule) (%rule-matches-p rule request))
                                  rules))
         (denies (remove-if-not (lambda (rule) (eq :deny (getf rule :decision)))
                                matching))
         (approvals (remove-if-not
                     (lambda (rule) (eq :require-approval (getf rule :decision)))
                     matching))
         (constraints (remove-if-not
                       (lambda (rule) (eq :allow-with-constraints (getf rule :decision)))
                       matching))
         (allows (remove-if-not (lambda (rule) (eq :allow (getf rule :decision)))
                                matching))
         (default (policy-definition-default-decision definition)))
    (cond
      (denies
       (%policy-evaluation-result :deny (first denies)
                                  (definition-name definition) nil))
      (approvals
       (%policy-evaluation-result :require-approval (first approvals)
                                  (definition-name definition)
                                  (%rule-obligations (first approvals))))
      (constraints
       (%policy-evaluation-result :allow-with-constraints (first constraints)
                                  (definition-name definition)
                                  (%rule-obligations (first constraints))))
      (allows
       (%policy-evaluation-result :allow (first allows)
                                  (definition-name definition) nil))
      (t
       (%policy-evaluation-result default nil
                                  (definition-name definition) nil
                                  :default-p t)))))

(defun policy-definition-security-policy (definition &key priority)
  "Compile POLICY-DEFINITION into an RFC-0023 SECURITY-POLICY callback.

The policy only returns declarative decisions; authorization remains owned by
AILH-SECURITY and is never bypassed by DSL updates."
  (check-type definition policy-definition)
  (let ((content (definition-content definition)))
    (make-security-policy
     :id (definition-id definition)
     :name (definition-name definition)
     :priority (or priority (getf content :priority) 0)
     :enabled-p (if (getf content :enabled) t nil)
     :function (lambda (manager request)
                 (declare (ignore manager))
                 (policy-definition-evaluate definition request)))))

;;; Execution profile and memory domain adaptation

(defun execution-profile-definition-to-domain (definition)
  "Build an RFC-0012 EXECUTION-PROFILE from DEFINITION's declarative constraints.

The profile only describes execution constraints and grants no authorization."
  (check-type definition execution-profile-definition)
  (let* ((content (definition-content definition))
         (resources (or (getf content :resource-limits)
                        (getf content :resources)))
         (timeout (getf content :timeout))
         (effective-resources
           (cond
             ((null resources) (when timeout (list :timeout timeout)))
             ((%proper-plist-p resources)
              (append (copy-tree resources) (when timeout (list :timeout timeout))))
             (t (list :options resources :timeout timeout)))))
    (make-execution-profile
     :id (definition-id definition)
     :name (definition-name definition)
     :version (definition-version definition)
     :isolation-level (getf content :isolation-level :l1)
     :allowed-operations (or (getf content :allowed-operations) :all)
     :filesystem-policy (%policy-plist-value
                         (or (getf content :filesystem-policy)
                             (getf content :filesystem)))
     :network-policy (%policy-plist-value
                      (or (getf content :network-policy)
                          (getf content :network)))
     :process-policy (%policy-plist-value
                      (or (getf content :process-policy)
                          (getf content :process)))
     :resource-limits (%policy-plist-value effective-resources)
     :secret-policy (%policy-plist-value (getf content :secret-policy))
     :audit-policy (%policy-plist-value (getf content :audit-policy)))))

(defun %memory-policy-plist (value)
  (cond
    ((null value) nil)
    ((%proper-plist-p value) (copy-tree value))
    ((listp value) (list :mode value))
    (t (list :type value))))

(defun %memory-scope-domain-object (definition)
  (let ((content (definition-content definition)))
    (make-memory-scope
     :id (definition-id definition)
     :scope-type (%keyword-value (or (getf content :scope-type)
                                    (getf content :type))
                                 :project)
     :owner-id (or (getf content :owner-id) (getf content :owner))
     :tenant-id (getf content :tenant-id)
     :parent-scope-id (getf content :parent-scope-id)
     :sharing-policy (%keyword-value (getf content :sharing-policy) :private)
     :access-policy (%memory-policy-plist (getf content :access-policy))
     :retention-policy (%memory-policy-plist
                        (or (getf content :retention-policy)
                            (getf content :retention)))
     :description (getf content :description)
     :metadata (copy-tree (getf content :metadata)))))

(defgeneric definition-domain-object (definition)
  (:documentation "Return the owning-domain public object or declarative payload for DEFINITION.

Domain constructors perform validation only; runtime authorization, execution,
and plugin activation remain with the owning RFC services."))

(defmethod definition-domain-object ((definition agent-definition))
  (%agent-domain-definition definition))

(defmethod definition-domain-object ((definition tool-definition))
  (%tool-domain-definition definition))

(defmethod definition-domain-object ((definition workflow-definition))
  (%workflow-domain-definition definition))

(defmethod definition-domain-object ((definition policy-definition))
  (policy-definition-security-policy definition))

(defmethod definition-domain-object ((definition execution-profile-definition))
  (execution-profile-definition-to-domain definition))

(defmethod definition-domain-object ((definition memory-definition))
  (if (eq :memory-scope (memory-definition-kind definition))
      (%memory-scope-domain-object definition)
      (copy-tree (definition-content definition))))

(defmethod definition-domain-object ((definition plugin-definition))
  (copy-tree (definition-content definition)))

(defmethod definition-domain-object ((definition model-definition))
  (copy-tree (definition-content definition)))

(defmethod definition-domain-object ((definition team-definition))
  (copy-tree (definition-content definition)))

(defmethod definition-domain-object ((definition runtime-definition))
  (copy-tree (definition-content definition)))

(defmethod definition-domain-object ((definition definition))
  (copy-tree (definition-content definition)))
