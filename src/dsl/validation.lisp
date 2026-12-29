(in-package #:ailh-dsl)

;;; RFC-0014 DSL form parsing and structural validation

(defun %invalid-syntax (form control &rest arguments)
  (error 'dsl-syntax-error
         :form form
         :reason (apply #'format nil control arguments)))

(defun %invalid-validation (form control &rest arguments)
  (error 'dsl-validation-error
         :form form
         :reason (apply #'format nil control arguments)))

(defun %parse-clauses (macro-name clauses allowed &key repeated-keys)
  (unless (%proper-list-p clauses)
    (%invalid-syntax (list macro-name 'clauses)
                     "~A clauses must be a proper list, got ~S." macro-name clauses))
  (let ((parsed '())
        (seen '()))
    (dolist (clause clauses)
      (unless (and (%proper-list-p clause) (keywordp (first clause)))
        (%invalid-syntax clause
                         "~A clause must start with a keyword, got ~S."
                         macro-name clause))
      (let ((key (first clause)))
        (unless (member key allowed :test #'eq)
          (%invalid-syntax clause "Unknown ~A clause ~S." macro-name key))
        (unless (or (member key repeated-keys :test #'eq)
                    (not (member key seen :test #'eq)))
          (%invalid-syntax clause "Duplicate ~A clause ~S." macro-name key))
        (pushnew key seen :test #'eq)
        (push (cons key (rest clause)) parsed)))
    (nreverse parsed)))

(defun %clause-entry (parsed key)
  (find key parsed :key #'car :test #'eq))

(defun %clause-present-p (parsed key)
  (not (null (%clause-entry parsed key))))

(defun %clause-values (parsed key)
  (let ((entry (%clause-entry parsed key)))
    (and entry (copy-list (cdr entry)))))

(defun %clause-last-values (parsed key)
  (let ((entry (find key parsed :key #'car :test #'eq :from-end t)))
    (and entry (copy-list (cdr entry)))))

(defun %single-clause-value (parsed key form &key default)
  (let ((values (%clause-values parsed key)))
    (cond
      ((null values) default)
      ((= (length values) 1) (first values))
      (t (%invalid-syntax form "Clause ~S requires exactly one value, got ~S."
                          key values)))))

(defun %require-string-value (parsed key form &key default)
  (let ((value (%single-clause-value parsed key form :default default)))
    (unless (stringp value)
      (%invalid-syntax (list* key (or (%clause-values parsed key) nil))
                       "Clause ~S requires a string, got ~S." key value))
    value))

(defun %require-positive-real (parsed key form &key default)
  (let ((value (%single-clause-value parsed key form :default default)))
    (unless (and (realp value) (plusp value))
      (%invalid-syntax form "Clause ~S requires a positive number, got ~S." key value))
    value))

(defun %require-positive-integer (parsed key form &key default)
  (let ((value (%single-clause-value parsed key form :default default)))
    (unless (and (integerp value) (plusp value))
      (%invalid-syntax form "Clause ~S requires a positive integer, got ~S." key value))
    value))

(defun %boolean-clause-value (parsed key form &key default)
  (let ((value (%single-clause-value parsed key form :default default)))
    (unless (member value '(t nil) :test #'eq)
      (%invalid-syntax form "Clause ~S requires T or NIL, got ~S." key value))
    value))

(defun %list-clause-value (parsed key form)
  (declare (ignore form))
  (let ((values (%clause-values parsed key)))
    (cond
      ((null values) nil)
      ((and (= (length values) 1) (%proper-list-p (first values)))
       (copy-list (first values)))
      (t (copy-list values)))))

(defun %clause-args-value (parsed key)
  (let ((values (%clause-values parsed key)))
    (cond
      ((null values) nil)
      ((= (length values) 1) (first values))
      (t (copy-list values)))))

(defun %plist-or-value (parsed key form)
  (let ((values (%clause-values parsed key)))
    (cond
      ((null values) nil)
      ((= (length values) 1) (first values))
      ((and (%proper-list-p values)
            (evenp (length values))
            (loop for (k nil) on values by #'cddr always (keywordp k)))
       (copy-list values))
      (t (%invalid-syntax form "Clause ~S must contain one value or a property list, got ~S."
                          key values)))))

(defun %ensure-clause-safe (parsed key form)
  (let ((values (%clause-values parsed key)))
    (when values
      (%ensure-safe-data values (format nil "Clause ~S" key) :form form)))
  parsed)

(defun %definition-base (kind macro-name name parsed form &key description)
  (unless (and name (symbolp name) (not (keywordp name)))
    (%invalid-syntax form "~A requires a non-keyword symbol name, got ~S."
                     macro-name (or name :missing)))
  (let ((version (or (first (%clause-values parsed :version))
                     +definition-default-version+))
        (explicit-name (%single-clause-value parsed :name form
                                             :default (string-downcase (symbol-name name))))
        (description (%single-clause-value parsed :description form
                                           :default (or description "")))
        (metadata (%plist-or-value parsed :metadata form)))
    (unless (valid-definition-version-p version)
      (%invalid-syntax form "Clause :VERSION must be a dotted numeric version, got ~S."
                       version))
    (unless (and (stringp explicit-name) (plusp (length explicit-name)))
      (%invalid-syntax form "Clause :NAME must be a non-empty string, got ~S." explicit-name))
    (unless (stringp description)
      (%invalid-syntax form "Clause :DESCRIPTION must be a string, got ~S." description))
    (list :id name
          :kind kind
          :name explicit-name
          :version version
          :description description
          :metadata (%ensure-metadata metadata form))))

(defun %dependency-id (value form)
  (let ((id (%reference-id value)))
    (unless (valid-definition-id-p id)
      (%invalid-syntax form "Dependency reference requires a symbol, keyword, or string id, got ~S."
                       value))
    id))

(defun %parse-dependency-entry (entry form)
  (cond
    ((and (%proper-list-p entry) (keywordp (first entry)) (rest entry))
     (let ((kind (first entry))
           (id (%dependency-id (second entry) form))
           (rest (cddr entry)))
       (unless (%proper-plist-p rest)
         (%invalid-syntax form "Dependency entry must end with a property list, got ~S."
                          entry))
       (let ((version (getf rest :version)))
         (when version
           (unless (%version-constraint-p version)
             (%invalid-syntax form "Dependency version constraint must be a version or comparison constraint, got ~S."
                              version)))
         (list :kind kind
               :id id
               :version version
               :optional (and (getf rest :optional) t)))))
    ((or (keywordp entry)
         (and (symbolp entry) entry)
         (and (stringp entry) (plusp (length entry))))
     (list :kind :definition :id entry :version nil :optional nil))
    (t
     (%invalid-syntax form "Invalid dependency entry ~S." entry))))

(defun %parse-requires (parsed key form)
  (let* ((raw (%clause-values parsed key))
         (entries
           (cond
             ((null raw) nil)
             ((and (= (length raw) 1)
                   (%proper-list-p (first raw))
                   (every (lambda (item) (and (%proper-list-p item) (%proper-list-p (first item))))
                          (first raw)))
              (first raw))
             (t raw))))
    (mapcar (lambda (entry) (%parse-dependency-entry entry form)) entries)))

(defun %reference-dependency (kind value &optional version)
  (let ((id (%reference-id value)))
    (and id value
         (list :kind kind :id id :version version :optional nil))))

(defun %reference-dependencies (kind values &optional version)
  (loop for value in (if (listp values) values (list values))
        for dependency = (%reference-dependency kind value version)
        when dependency collect dependency))

(defun %optional-reference-dependency (kind value &optional version)
  (let ((dependency (%reference-dependency kind value version)))
    (when dependency (list dependency))))

(defun %dedupe-dependencies (dependencies)
  (remove-duplicates (copy-tree dependencies)
                     :test (lambda (left right)
                             (and (eq (getf left :kind) (getf right :kind))
                                  (%id-equal-p (getf left :id) (getf right :id))
                                  (equal (getf left :version) (getf right :version))))
                     :from-end t))

;;; Agent definition form

(defparameter +agent-dsl-keys+
  '(:version :description :name :system-prompt :instructions :model :tools
    :skills :capabilities :supported-tasks :memory :policy :workflow :context
    :limits :requires :metadata :extends :execution :delegation :middleware))

(defun %normalize-agent-form (name clauses)
  (let* ((form (list* 'define-agent name clauses))
         (parsed (%parse-clauses 'define-agent clauses +agent-dsl-keys+))
         (base (%definition-base :agent 'define-agent name parsed form))
         (model (%plist-or-value parsed :model form))
         (tools (%list-clause-value parsed :tools form))
         (skills (%list-clause-value parsed :skills form))
         (capabilities (%list-clause-value parsed :capabilities form))
         (supported-tasks (%list-clause-value parsed :supported-tasks form))
         (memory (%plist-or-value parsed :memory form))
         (policy (%plist-or-value parsed :policy form))
         (workflow (%plist-or-value parsed :workflow form))
         (context (%plist-or-value parsed :context form))
         (limits (%plist-or-value parsed :limits form))
         (execution (%plist-or-value parsed :execution form))
         (delegation (%plist-or-value parsed :delegation form))
         (extends (%single-clause-value parsed :extends form))
         (middleware (%list-clause-value parsed :middleware form))
         (explicit (%parse-requires parsed :requires form))
         (derived (append
                   (%optional-reference-dependency :agent extends)
                   (%optional-reference-dependency :model model)
                   (%optional-reference-dependency :policy policy)
                   (%optional-reference-dependency :workflow workflow)
                   (%optional-reference-dependency :memory memory)
                   (%reference-dependencies :tool tools)))
         (dependencies (%dedupe-dependencies (append explicit derived))))
    (dolist (key +agent-dsl-keys+)
      (%ensure-clause-safe parsed key form))
    (append base
            (list :system-prompt (%single-clause-value parsed :system-prompt form)
                  :instructions (%single-clause-value parsed :instructions form)
                  :model model
                  :tools tools
                  :skills skills
                  :capabilities capabilities
                  :supported-tasks supported-tasks
                  :memory memory
                  :policy policy
                  :workflow workflow
                  :context context
                  :limits limits
                  :execution execution
                  :delegation delegation
                  :middleware middleware
                  :extends extends
                  :requires explicit
                  :dependencies dependencies))))

;;; Tool definition form

(defparameter +tool-dsl-keys+
  '(:version :description :name :input-schema :output-schema :capabilities
    :execution-profile :timeout :idempotency :handler :metadata :provider
    :operation :side-effects :parameters :tags :host-mode :concurrency-safety
    :security-profile :error-contract :requires))

(defun %normalize-tool-form (name clauses)
  (let* ((form (list* 'define-tool name clauses))
         (parsed (%parse-clauses 'define-tool clauses +tool-dsl-keys+))
         (base (%definition-base :tool 'define-tool name parsed form))
         (timeout (%single-clause-value parsed :timeout form))
         (profile (%plist-or-value parsed :execution-profile form))
         (explicit (%parse-requires parsed :requires form))
         (derived (when profile
                    (%optional-reference-dependency :execution-profile profile)))
         (dependencies (%dedupe-dependencies (append explicit derived))))
    (when timeout
      (unless (or (and (realp timeout) (plusp timeout))
                  (and (stringp timeout) (plusp (length timeout))))
        (%invalid-syntax form "Tool :TIMEOUT must be a positive number or duration string, got ~S."
                         timeout)))
    (dolist (key +tool-dsl-keys+)
      (%ensure-clause-safe parsed key form))
    (append base
            (list :input-schema (%plist-or-value parsed :input-schema form)
                  :output-schema (%plist-or-value parsed :output-schema form)
                  :capabilities (%list-clause-value parsed :capabilities form)
                  :execution-profile profile
                  :timeout timeout
                  :idempotency (%single-clause-value parsed :idempotency form)
                  :handler (%single-clause-value parsed :handler form)
                  :provider (%single-clause-value parsed :provider form)
                  :operation (%single-clause-value parsed :operation form)
                  :side-effects (%single-clause-value parsed :side-effects form)
                  :parameters (%list-clause-value parsed :parameters form)
                  :tags (%list-clause-value parsed :tags form)
                  :host-mode (%single-clause-value parsed :host-mode form)
                  :concurrency-safety (%single-clause-value parsed :concurrency-safety form)
                  :security-profile (%plist-or-value parsed :security-profile form)
                  :error-contract (%plist-or-value parsed :error-contract form)
                  :requires explicit
                  :dependencies dependencies))))

;;; Workflow definition form

(defparameter +workflow-dsl-keys+
  '(:version :description :name :input :output :budget :constraints :steps
    :dependencies :policy :policies :limits :failure-policy :metadata
    :max-turns :parallel :max-parallel :timeout :deadline))

(defparameter +workflow-step-dsl-keys+
  '(:name :kind :tool :agent :depends-on :after :dependencies :condition :input
    :output :max-attempts :retry-delay :timeout :prompt :skill-id :max-turns
    :compensation :metadata :idempotency))

(defun %parse-step-ref-list (values form)
  (let ((items (if (and (= (length values) 1) (%proper-list-p (first values)))
                   (first values)
                   values)))
    (unless (every (lambda (item)
                     (or (symbolp item) (keywordp item) (stringp item)))
                   items)
      (%invalid-syntax form "Step dependency list must contain symbols or strings, got ~S."
                       items))
    (copy-list items)))

(defun %parse-step-form (form step-form)
  (declare (ignore step-form))
  (unless (and (%proper-list-p form)
               (member (first form) '(step plan-step) :test #'eq))
    (%invalid-syntax form "Expected STEP or PLAN-STEP form, got ~S." form))
  (let ((id (second form))
        (clauses (cddr form))
        (result (list)))
    (unless (and id (symbolp id) (not (keywordp id)))
      (%invalid-syntax form "STEP requires a non-keyword symbol id, got ~S." id))
    (dolist (clause clauses)
      (unless (and (%proper-list-p clause) (keywordp (first clause)))
        (%invalid-syntax clause "STEP clause must start with a keyword, got ~S." clause))
      (let ((key (first clause))
            (values (rest clause)))
        (unless (member key +workflow-step-dsl-keys+ :test #'eq)
          (%invalid-syntax clause "Unknown STEP clause ~S." key))
        (%ensure-safe-data values (format nil "STEP clause ~S" key) :form clause)
        (cond
          ((member key '(:depends-on :after :dependencies) :test #'eq)
           (let ((deps (%parse-step-ref-list values clause)))
             (setf result (append result (list :dependencies deps)))))
          ((member key '(:tool :agent :condition :prompt :input :output
                         :name :kind :skill-id :idempotency :timeout
                         :max-attempts :retry-delay :max-turns :compensation
                         :metadata) :test #'eq)
           (let ((value (if (= (length values) 1) (first values) (copy-list values))))
             (setf result (append result (list key value)))))
          (t (%invalid-syntax clause "Unsupported STEP clause ~S." key)))))
    (let* ((tool-id (%reference-id (getf result :tool)))
           (agent (%reference-id (getf result :agent)))
           (kind (or (getf result :kind)
                     (if tool-id :tool :agent)))
           (step (append (list :id id
                               :name (or (getf result :name) (string-downcase (symbol-name id)))
                               :kind (%keyword-value kind :agent))
                         (loop for (key value) on result by #'cddr
                               when (member key
                                            '(:dependencies :condition :prompt
                                              :input :output :max-attempts
                                              :retry-delay :timeout :skill-id
                                              :max-turns :compensation :metadata
                                              :idempotency)
                                            :test #'eq)
                                 append (list key value))
                         (when tool-id (list :tool-id tool-id))
                         (when agent (list :agent agent)))))
      (%ensure-safe-data step "Workflow step" :form form))))

(defun %parse-workflow-steps (args form)
  (let ((items (cond
                 ((null args) nil)
                 ((and (= (length args) 1)
                       (%proper-list-p (first args))
                       (every #'%proper-list-p (first args)))
                  (first args))
                 (t args))))
    (when (null items)
      (%invalid-syntax form "Workflow :STEPS must contain at least one step form."))
    (loop for item in items
          append
          (cond
            ((and (%proper-list-p item)
                  (member (first item) '(step plan-step) :test #'eq))
             (list (%parse-step-form item form)))
            ((and (%proper-list-p item) (eq (first item) 'parallel))
             (let ((children (cdr item)))
               (when (null children)
                 (%invalid-syntax item "PARALLEL requires at least one STEP."))
               (mapcar (lambda (child)
                         (let ((step (%parse-step-form child form)))
                           (setf (getf step :metadata)
                                 (append (copy-list (getf step :metadata))
                                         (list :parallel-group t)))
                           step))
                       children)))
            ((and (%proper-list-p item) (eq (first item) 'sequence))
             (mapcar (lambda (child) (%parse-step-form child form)) (cdr item)))
            (t (%invalid-syntax item "Expected STEP, PLAN-STEP, PARALLEL, or SEQUENCE form, got ~S." item))))))

(defun %normalize-workflow-form (name clauses)
  (let* ((form (list* 'define-workflow name clauses))
         (parsed (%parse-clauses 'define-workflow clauses +workflow-dsl-keys+))
         (base (%definition-base :workflow 'define-workflow name parsed form))
         (steps (%parse-workflow-steps (%clause-values parsed :steps) form))
         (parallel (%boolean-clause-value parsed :parallel form :default nil))
         (max-parallel (%require-positive-integer parsed :max-parallel form :default 1))
         (policies (%plist-or-value parsed :policies form))
         (policy (%plist-or-value parsed :policy form))
         (dependencies-clause (%plist-or-value parsed :dependencies form))
         (explicit (%parse-requires parsed :requires form))
         (step-dependencies
           (loop for step in steps
                 append (append
                         (%optional-reference-dependency :tool (getf step :tool-id))
                         (%optional-reference-dependency :agent (getf step :agent)))))
         (derived (append (%optional-reference-dependency :policy policy)
                          (%reference-dependencies :policy policies)
                          step-dependencies))
         (dependencies (%dedupe-dependencies (append explicit derived))))
    (dolist (key +workflow-dsl-keys+)
      (%ensure-clause-safe parsed key form))
    (append base
            (list :steps steps
                  :dependencies-clause dependencies-clause
                  :policy policy
                  :policies policies
                  :limits (%plist-or-value parsed :limits form)
                  :failure-policy (%plist-or-value parsed :failure-policy form)
                  :input (%plist-or-value parsed :input form)
                  :output (%plist-or-value parsed :output form)
                  :budget (%plist-or-value parsed :budget form)
                  :constraints (%plist-or-value parsed :constraints form)
                  :max-turns (%single-clause-value parsed :max-turns form)
                  :parallel parallel
                  :max-parallel max-parallel
                  :timeout (%single-clause-value parsed :timeout form)
                  :deadline (%single-clause-value parsed :deadline form)
                  :requires explicit
                  :dependencies dependencies))))

;;; Policy definition form

(defparameter +policy-dsl-keys+
  '(:version :description :name :rules :default :metadata :priority :enabled))

(defparameter +policy-decisions+
  '(:allow :deny :require-approval :allow-with-constraints :indeterminate))

(defun %policy-rule-decision (symbol form)
  (let ((name (string-downcase (symbol-name symbol))))
    (cond
      ((string= name "allow") :allow)
      ((string= name "deny") :deny)
      ((string= name "require-approval") :require-approval)
      ((string= name "allow-with-constraints") :allow-with-constraints)
      ((string= name "allow-with-approval") :require-approval)
      ((member symbol +policy-decisions+ :test #'eq) symbol)
      (t (%invalid-syntax form "Unknown policy rule verb ~S." symbol)))))

(defun %parse-policy-rule (rule form)
  (declare (ignore form))
  (cond
    ((and (%proper-list-p rule) (symbolp (first rule)))
     (let* ((decision (%policy-rule-decision (first rule) rule))
            (rest (rest rule))
            (rule-form (append (list :decision decision) (copy-list rest))))
       (unless (%proper-plist-p rule-form)
         (%invalid-syntax rule "Policy rule must be a verb followed by keyword-value pairs, got ~S."
                          rule))
       (%ensure-safe-data rule-form "Policy rule" :form rule)
       (when (getf rule-form :unless)
         (let ((unless-id (%reference-id (getf rule-form :unless))))
           (unless unless-id
             (%invalid-syntax rule "Policy rule :UNLESS must reference a condition or capability, got ~S."
                              (getf rule-form :unless)))))
       rule-form))
    (t (%invalid-syntax rule "Policy rule must be a list starting with a rule verb, got ~S." rule))))

(defun %parse-policy-rules (args form)
  (let ((rules (cond
                 ((null args) nil)
                 ((and (= (length args) 1)
                       (%proper-list-p (first args))
                       (every #'%proper-list-p (first args)))
                  (first args))
                 (t args))))
    (mapcar (lambda (rule) (%parse-policy-rule rule form)) rules)))

(defun %normalize-policy-form (name clauses)
  (let* ((form (list* 'define-policy name clauses))
         (parsed (%parse-clauses 'define-policy clauses +policy-dsl-keys+))
         (base (%definition-base :policy 'define-policy name parsed form))
         (rules (%parse-policy-rules (%clause-values parsed :rules) form))
         (default (%keyword-value (%single-clause-value parsed :default form :default :deny)
                                  :deny))
         (priority (%single-clause-value parsed :priority form :default 0))
         (enabled (%boolean-clause-value parsed :enabled form :default t)))
    (unless (member default +policy-decisions+ :test #'eq)
      (%invalid-syntax form "Policy :DEFAULT must be one of ~S, got ~S."
                       +policy-decisions+ default))
    (unless (integerp priority)
      (%invalid-syntax form "Policy :PRIORITY must be an integer, got ~S." priority))
    (dolist (key +policy-dsl-keys+)
      (%ensure-clause-safe parsed key form))
    (append base
            (list :rules rules
                  :default default
                  :priority priority
                  :enabled enabled
                  :dependencies nil))))

;;; Plugin definition form

(defparameter +plugin-dsl-keys+
  '(:id :system :factory :implementation :version :description :name :type
    :requires :provides :consumes :configuration :capabilities :permissions
    :metadata :kernel-compatibility :manifest-version :dependencies :lifecycle
    :initialize :start :stop :dispose))

(defun %normalize-plugin-form (name clauses)
  (let* ((form (list* 'define-plugin name clauses))
         (parsed (%parse-clauses 'define-plugin clauses +plugin-dsl-keys+))
         (base (%definition-base :plugin 'define-plugin name parsed form))
         (requires (%parse-requires parsed :requires form))
         (dependencies (%dedupe-dependencies
                        (remove-if (lambda (entry) (eq (getf entry :kind) :system))
                                   requires))))
    (dolist (key +plugin-dsl-keys+)
      (%ensure-clause-safe parsed key form))
    (append base
            (list :plugin-id (%single-clause-value parsed :id form)
                  :system (%single-clause-value parsed :system form)
                  :factory (%single-clause-value parsed :factory form)
                  :implementation (%single-clause-value parsed :implementation form)
                  :type (%keyword-value (%single-clause-value parsed :type form) :plugin)
                  :requires requires
                  :provides (%list-clause-value parsed :provides form)
                  :consumes (%plist-or-value parsed :consumes form)
                  :configuration (%plist-or-value parsed :configuration form)
                  :capabilities (%list-clause-value parsed :capabilities form)
                  :permissions (%list-clause-value parsed :permissions form)
                  :kernel-compatibility (%plist-or-value parsed :kernel-compatibility form)
                  :manifest-version (%single-clause-value parsed :manifest-version form)
                  :lifecycle (%plist-or-value parsed :lifecycle form)
                  :initialize (%single-clause-value parsed :initialize form)
                  :start (%single-clause-value parsed :start form)
                  :stop (%single-clause-value parsed :stop form)
                  :dispose (%single-clause-value parsed :dispose form)
                  :dependencies dependencies))))

;;; Memory definition forms

(defparameter +memory-dsl-keys+
  '((:memory-scope . (:version :type :scope-type :owner :owner-id :sharing-policy
                      :retention :retention-policy :description :tenant-id
                      :parent-scope-id :access-policy :metadata))
    (:memory-policy . (:version :allow :deny :description :priority :enabled :metadata))
    (:memory-processor . (:version :input :output :strategy :verification
                          :preserve-provenance :extractor :description :max-items
                          :metadata))
    (:memory-retrieval . (:version :mode :memory-types :scope :max-results
                          :token-budget :rerank :respect-acl :temporal-filter
                          :filters :description :metadata))
    (:memory-consolidation . (:version :scope :memory-types :strategy
                              :preserve-source :detect-conflicts :max-items
                              :schedule :description :metadata))))

(defun %normalize-memory-form (kind macro-name name clauses)
  (let* ((form (list* macro-name name clauses))
         (allowed (cdr (assoc kind +memory-dsl-keys+ :test #'eq)))
         (repeated (when (eq kind :memory-policy) '(:allow :deny)))
         (parsed (%parse-clauses macro-name clauses allowed :repeated-keys repeated))
         (base (%definition-base kind macro-name name parsed form))
         (content (copy-list base)))
    (dolist (entry parsed)
      (let ((key (first entry))
            (values (cdr entry)))
        (%ensure-safe-data values (format nil "Memory clause ~S" key) :form form)
        (if (member key '(:allow :deny) :test #'eq)
            (let ((rules (getf content :rules)))
              (setf (getf content :rules)
                    (append rules
                            (list (cons key (copy-list values))))))
            (setf (getf content key)
                  (if (= (length values) 1)
                      (first values)
                      (copy-list values))))))
    (setf (getf content :definition-kind) kind)
    (setf (getf content :dependencies) nil)
    (%ensure-metadata (getf content :metadata) form)
    content))

;;; Execution profile definition form

(defparameter +execution-profile-dsl-keys+
  '(:version :description :name :backend :isolation-level :filesystem :network
    :process :resources :timeout :allowed-operations :filesystem-policy
    :network-policy :process-policy :resource-limits :secret-policy
    :audit-policy))

(defparameter +execution-isolation-level-aliases+
  '((:in-process . :l0) (:trusted-internal . :l0) (:l0 . :l0)
    (:process . :l1) (:restricted-process . :l1) (:l1 . :l1)
    (:sandbox . :l2) (:os-sandbox . :l2) (:l2 . :l2)
    (:container . :l3) (:container-sandbox . :l3) (:l3 . :l3)
    (:vm . :l4) (:microvm . :l4) (:l4 . :l4)
    (:remote . :l5) (:remote-worker . :l5) (:l5 . :l5)))

(defun %execution-isolation-level-keyword (value form)
  (let* ((keyword (%keyword-value value nil))
         (mapped (cdr (assoc keyword +execution-isolation-level-aliases+ :test #'eq))))
    (unless (and keyword mapped)
      (%invalid-syntax form "Unknown execution isolation level ~S." value))
    mapped))

(defun %normalize-execution-profile-form (name clauses)
  (let* ((form (list* 'define-execution-profile name clauses))
         (parsed (%parse-clauses 'define-execution-profile clauses
                                 +execution-profile-dsl-keys+))
         (base (%definition-base :execution-profile 'define-execution-profile name parsed form))
         (requested (%single-clause-value parsed :isolation-level form))
         (isolation (if requested
                        (%execution-isolation-level-keyword requested form)
                        :l1))
         (timeout (%single-clause-value parsed :timeout form))
         (allowed (%list-clause-value parsed :allowed-operations form)))
    (when timeout
      (%require-positive-real parsed :timeout form))
    (dolist (key +execution-profile-dsl-keys+)
      (%ensure-clause-safe parsed key form))
    (append base
            (list :backend (%single-clause-value parsed :backend form)
                  :isolation-level isolation
                  :requested-isolation-level requested
                  :filesystem (%clause-args-value parsed :filesystem)
                  :network (%clause-args-value parsed :network)
                  :process (%clause-args-value parsed :process)
                  :resources (%clause-args-value parsed :resources)
                  :timeout timeout
                  :allowed-operations allowed
                  :filesystem-policy (%plist-or-value parsed :filesystem-policy form)
                  :network-policy (%plist-or-value parsed :network-policy form)
                  :process-policy (%plist-or-value parsed :process-policy form)
                  :resource-limits (%plist-or-value parsed :resource-limits form)
                  :secret-policy (%plist-or-value parsed :secret-policy form)
                  :audit-policy (%plist-or-value parsed :audit-policy form)
                  :dependencies nil))))

;;; Model definition form

(defparameter +model-dsl-keys+
  '(:version :description :name :provider :model :temperature :max-output-tokens
    :timeout :streaming :retry :metadata :max-tokens :top-p :modalities
    :capabilities))

(defparameter +secret-safe-policy-keys+
  '("SECRET-POLICY" "SECRET-MANAGER" "SECRET-REFERENCE" "SECRET-REF"
    "SECRET-PROVIDER" "SECRET-SCOPE" "PASSWORD-POLICY" "CREDENTIAL-POLICY"
    "ACCESS-TOKEN-POLICY" "PRIVATE-KEY-REFERENCE" "PRIVATE-KEY-PATH")
  "Policy and reference key names that mention secrets without carrying secret values.")

(defun %secret-data-key-p (key)
  (and (symbolp key)
       (let ((name (string-upcase (symbol-name key))))
         (and (not (member name +secret-safe-policy-keys+ :test #'string=))
              (or (search "API-KEY" name)
                  (search "API_KEY" name)
                  (search "SECRET" name)
                  (search "PASSWORD" name)
                  (search "CREDENTIAL" name)
                  (search "ACCESS-TOKEN" name)
                  (search "PRIVATE-KEY" name))))))

(defun %reject-secret-data (value form)
  (when (%safe-data-p value)
    (cond
      ((and (consp value) (symbolp (first value)) (%secret-data-key-p (first value)))
       (%invalid-validation form "DSL definitions must not contain secrets or credential fields (~S)."
                            (first value)))
      ((consp value)
       (dolist (item value)
         (%reject-secret-data item form)))))
  value)

(defun %normalize-model-form (name clauses)
  (let* ((form (list* 'define-model name clauses))
         (parsed (%parse-clauses 'define-model clauses +model-dsl-keys+))
         (base (%definition-base :model 'define-model name parsed form))
         (provider (%single-clause-value parsed :provider form))
         (model (%single-clause-value parsed :model form))
         (temperature (%single-clause-value parsed :temperature form))
         (max-output (%single-clause-value parsed :max-output-tokens form))
         (timeout (%single-clause-value parsed :timeout form))
         (streaming (%boolean-clause-value parsed :streaming form :default nil)))
    (unless (%reference-id provider)
      (%invalid-validation form "Model definition requires :PROVIDER, got ~S." provider))
    (unless (or (stringp model) (symbolp model) (keywordp model))
      (%invalid-validation form "Model definition requires :MODEL, got ~S." model))
    (when (and temperature (or (not (realp temperature)) (minusp temperature)))
      (%invalid-syntax form "Model :TEMPERATURE must be a non-negative real, got ~S." temperature))
    (when max-output
      (%require-positive-integer parsed :max-output-tokens form))
    (when timeout
      (%require-positive-real parsed :timeout form))
    (dolist (key +model-dsl-keys+)
      (%ensure-clause-safe parsed key form)
      (%reject-secret-data (%clause-values parsed key) form))
    (append base
            (list :provider provider
                  :model model
                  :temperature temperature
                  :max-output-tokens max-output
                  :timeout timeout
                  :streaming streaming
                  :retry (%plist-or-value parsed :retry form)
                  :max-tokens (%single-clause-value parsed :max-tokens form)
                  :top-p (%single-clause-value parsed :top-p form)
                  :modalities (%list-clause-value parsed :modalities form)
                  :capabilities (%list-clause-value parsed :capabilities form)
                  :dependencies nil))))

;;; Team definition form

(defparameter +team-dsl-keys+
  '(:version :description :name :agents :coordinator :memory :workflow :policy
    :coordination-strategy :strategy :metadata))

(defparameter +team-strategies+
  '(:sequential :parallel :hierarchical :delegation :consensus :pipeline))

(defun %normalize-team-form (name clauses)
  (let* ((form (list* 'define-team name clauses))
         (parsed (%parse-clauses 'define-team clauses +team-dsl-keys+))
         (base (%definition-base :team 'define-team name parsed form))
         (agents (%list-clause-value parsed :agents form))
         (coordinator (%single-clause-value parsed :coordinator form))
         (memory (%plist-or-value parsed :memory form))
         (workflow (%single-clause-value parsed :workflow form))
         (policy (%single-clause-value parsed :policy form))
         (strategy (%keyword-value
                    (%single-clause-value parsed :coordination-strategy form
                                          :default (%single-clause-value parsed :strategy form
                                                                        :default :sequential))
                    :sequential))
         (derived (append (%reference-dependencies :agent agents)
                          (%optional-reference-dependency :agent coordinator)
                          (%optional-reference-dependency :workflow workflow)
                          (%optional-reference-dependency :policy policy)))
         (dependencies (%dedupe-dependencies derived)))
    (unless (member strategy +team-strategies+ :test #'eq)
      (%invalid-syntax form "Team coordination strategy must be one of ~S, got ~S."
                       +team-strategies+ strategy))
    (dolist (key +team-dsl-keys+)
      (%ensure-clause-safe parsed key form))
    (append base
            (list :agents agents
                  :coordinator coordinator
                  :memory memory
                  :workflow workflow
                  :policy policy
                  :coordination-strategy strategy
                  :dependencies dependencies))))

;;; Runtime profile definition form

(defparameter +runtime-profile-dsl-keys+
  '(:version :description :name :configuration :bundles :plugins :runtime
    :plugin-defaults :governance :environment-compatibility :metadata :extends))

(defun %normalize-runtime-profile-form (name clauses)
  (let* ((form (list* 'define-runtime-profile name clauses))
         (parsed (%parse-clauses 'define-runtime-profile clauses
                                 +runtime-profile-dsl-keys+))
         (base (%definition-base :runtime 'define-runtime-profile name parsed form)))
    (dolist (key +runtime-profile-dsl-keys+)
      (%ensure-clause-safe parsed key form))
    (append base
            (list :configuration (%plist-or-value parsed :configuration form)
                  :bundles (%list-clause-value parsed :bundles form)
                  :plugins (%list-clause-value parsed :plugins form)
                  :runtime (%plist-or-value parsed :runtime form)
                  :plugin-defaults (%plist-or-value parsed :plugin-defaults form)
                  :governance (%plist-or-value parsed :governance form)
                  :environment-compatibility (%plist-or-value parsed :environment-compatibility form)
                  :extends (%single-clause-value parsed :extends form)
                  :dependencies nil))))

(defun %normalize-definition-form (macro-name name clauses)
  (let* ((form (list* macro-name name clauses))
         (kind
           (case macro-name
             (define-agent :agent)
             (define-tool :tool)
             (define-workflow :workflow)
             (define-policy :policy)
             (define-plugin :plugin)
             (define-memory-scope :memory-scope)
             (define-memory-policy :memory-policy)
             (define-memory-processor :memory-processor)
             (define-memory-retrieval :memory-retrieval)
             (define-memory-consolidation :memory-consolidation)
             (define-execution-profile :execution-profile)
             (define-model :model)
             (define-team :team)
             (define-runtime-profile :runtime)
             (otherwise
              (%invalid-syntax form "Unknown DSL macro ~S." macro-name)))))
    (let ((spec
            (case kind
              (:agent (%normalize-agent-form name clauses))
              (:tool (%normalize-tool-form name clauses))
              (:workflow (%normalize-workflow-form name clauses))
              (:policy (%normalize-policy-form name clauses))
              (:plugin (%normalize-plugin-form name clauses))
              ((:memory-scope :memory-policy :memory-processor :memory-retrieval
                :memory-consolidation)
               (%normalize-memory-form kind macro-name name clauses))
              (:execution-profile (%normalize-execution-profile-form name clauses))
              (:model (%normalize-model-form name clauses))
              (:team (%normalize-team-form name clauses))
              (:runtime (%normalize-runtime-profile-form name clauses)))))
      (setf (getf spec :dependencies)
            (getf spec :dependencies))
      spec)))

(defun %validate-definition-spec (spec form)
  (unless (%proper-plist-p spec)
    (%invalid-validation form "Normalized definition spec must be a property list."))
  (let ((id (getf spec :id))
        (kind (getf spec :kind))
        (name (getf spec :name))
        (version (getf spec :version))
        (metadata (getf spec :metadata))
        (dependencies (getf spec :dependencies)))
    (unless (valid-definition-id-p id)
      (%invalid-validation form "Definition id must be a valid symbol or string, got ~S." id))
    (unless (definition-kind-p kind)
      (%invalid-validation form "Definition kind ~S is not recognized." kind))
    (unless (and (stringp name) (plusp (length name)))
      (%invalid-validation form "Definition name must be a non-empty string, got ~S." name))
    (unless (valid-definition-version-p version)
      (%invalid-validation form "Definition version must be a dotted numeric string, got ~S."
                           version))
    (unless (or (null metadata) (%proper-plist-p metadata))
      (%invalid-validation form "Definition metadata must be NIL or a property list."))
    (unless (%proper-list-p dependencies)
      (%invalid-validation form "Definition dependencies must be a proper list."))
    (dolist (dependency dependencies)
      (unless (and (%proper-plist-p dependency)
                   (keywordp (getf dependency :kind))
                   (valid-definition-id-p (getf dependency :id)))
        (%invalid-validation form "Malformed definition dependency ~S." dependency)))
    (%reject-secret-data (getf spec :metadata) form)
    (%ensure-safe-data spec "Normalized definition spec" :form form)
    spec))

(defun validate-definition-form (form)
  "Validate FORM as a declarative RFC-0014 definition macro call.

Returns a property list with :VALID-P, :KIND, :SPEC, :ERRORS, and :CONDITION.
The form is inspected without evaluating any user code."
  (handler-case
      (cond
        ((and (%proper-list-p form) (symbolp (first form))
              (eq (first form) 'define-definition)
              (rest form) (rest (rest form))
              (symbolp (third form)))
         (let* ((resolved (%macro-name-for-kind (second form)))
                (spec (%normalize-definition-form resolved (third form)
                                                  (cdddr form))))
           (list :valid-p t
                 :kind (getf spec :kind)
                 :spec spec
                 :errors nil
                 :condition nil)))
        ((and (%proper-list-p form) (symbolp (first form)) (rest form)
              (symbolp (second form)))
         (let* ((macro-name (first form))
                (name (second form))
                (clauses (cddr form)))
           (if (member macro-name +dsl-macro-names+ :test #'eq)
               (let ((spec (%normalize-definition-form macro-name name clauses)))
                 (list :valid-p t
                       :kind (getf spec :kind)
                       :spec spec
                       :errors nil
                       :condition nil))
               (list :valid-p nil
                     :kind nil
                     :spec nil
                     :errors (list (format nil "Unknown DSL macro ~S." macro-name))
                     :condition nil))))
        (t
         (list :valid-p nil
               :kind nil
               :spec nil
               :errors (list "Definition form must be a list beginning with a DSL macro, a symbol name, and clauses.")
               :condition nil)))
    (dsl-error (condition)
      (list :valid-p nil
            :kind nil
            :spec nil
            :errors (list (princ-to-string condition))
            :condition condition))))
