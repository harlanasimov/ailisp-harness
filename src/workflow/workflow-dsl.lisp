(in-package #:ailh-workflow)

;;; RFC-0021 declarative workflow, plan, activity, approval, and compensation DSL

(defparameter +define-workflow-clause-keys+
  '(:version :description :name :input :output :budget :constraints :steps
    :policies :metadata :max-turns :parallel :max-parallel :timeout :deadline)
  "Clause keys accepted by DEFINE-WORKFLOW.")

(defparameter +define-plan-clause-keys+
  '(:goal :constraints :assumptions :steps :metadata :version
    :estimated-cost :estimated-duration :risk-assessment)
  "Clause keys accepted by DEFINE-PLAN.")

(defparameter +workflow-step-dsl-keys+
  '(:name :type :kind :prompt :handler :agent :after :dependencies :depends-on
    :condition :max-attempts :retry-delay :retry-if :retry-policy :timeout
    :compensation :skill-id :max-turns :output-parser :metadata :due-at
    :signal-id :approval-id :approval-expires-at :run-after-skip-p :output
    :max-iterations :until :subworkflow-id :tool-id :idempotency-key
    :idempotency :input-mapping :output-schema :timeout-policy :description)
  "Keyword arguments accepted inside a workflow or plan step DSL form.")

(defun %dsl-invalid (form reason)
  (error 'workflow-definition-invalid
         :reason (format nil "~A: ~A" form reason)))

(defun %dsl-keyword-list (values description form)
  (unless (%proper-list-p values)
    (%dsl-invalid form (format nil "~A must be a proper list, got ~S."
                               description values)))
  values)

(defun %dsl-flatten-clause-plist (args description form)
  (cond
    ((null args) nil)
    ((and (= (length args) 1) (%plist-p (first args)))
     (copy-list (first args)))
    ((every (lambda (item)
              (and (%plist-p item) (keywordp (first item))))
            args)
     (apply #'append (mapcar #'copy-list args)))
    ((and (evenp (length args)) (keywordp (first args)))
     (copy-list args))
    (t
     (%dsl-invalid form
                   (format nil "~A must be a property list or a list of property lists, got ~S."
                           description args)))))

(defun %dsl-quote-value (value)
  (cond
    ((or (stringp value) (numberp value) (characterp value)
         (keywordp value) (member value '(t nil) :test #'eq))
     value)
    ((and (consp value) (eq (first value) 'lambda))
     value)
    ((and (consp value) (eq (first value) 'function))
     value)
    (t (list 'quote value))))

(defun %dsl-clause-value-form (form clause-name args)
  (cond
    ((null args) nil)
    ((and (consp args) (eq (first args) 'lambda)) (first args))
    ((and (consp args) (eq (first args) 'function)) (first args))
    ((= (length args) 1) (%dsl-quote-value (first args)))
    (t
     (%dsl-invalid form
                   (format nil "Clause ~S requires one value or list, got ~S."
                           clause-name args)))))

(defun %dsl-parse-step-form (form)
  (unless (and (%proper-list-p form)
               (>= (length form) 2)
               (member (first form) '(step plan-step) :test #'eq))
    (%dsl-invalid form "Expected a (STEP id ...) or (PLAN-STEP id ...) form."))
  (let* ((head (first form))
         (id (second form))
         (args (cddr form))
         (parsed '()))
    (unless (or (keywordp id) (and (symbolp id) id))
      (%dsl-invalid form (format nil "~A id must be a symbol or keyword, got ~S."
                                 head id)))
    (unless (evenp (length args))
      (%dsl-invalid form (format nil "~A arguments must be keyword/value pairs, got ~S."
                                 head args)))
    (loop for (key value) on args by #'cddr
          do (unless (member key +workflow-step-dsl-keys+ :test #'eq)
               (%dsl-invalid form (format nil "Unknown step option ~S." key)))
             (unless (member key parsed :test #'eq)
               (push key parsed)))
    (flet ((get-value (key default)
             (loop for (k v) on args by #'cddr
                   when (eq k key) do (return v)
                   finally (return default))))
      (let ((deps (or (get-value :after nil)
                      (get-value :dependencies nil)
                      (get-value :depends-on nil)))
            (kind (or (get-value :type nil)
                      (get-value :kind nil)
                      :agent)))
        `(make-workflow-step-definition
          :id ',id
          :name ,(or (get-value :name nil)
                     (string-downcase (princ-to-string id)))
          :kind ',kind
          :dependencies ',(if (%proper-list-p deps) deps (if deps (list deps) nil))
          :input-mapping ,(%dsl-clause-value-form form :input-mapping
                                                  (let ((v (get-value :input-mapping nil)))
                                                    (if v (list v) nil)))
          :output-schema ,(%dsl-clause-value-form form :output-schema
                                                  (let ((v (get-value :output-schema nil)))
                                                    (if v (list v) nil)))
          :retry-policy ,(%dsl-clause-value-form form :retry-policy
                                                 (let ((v (get-value :retry-policy nil)))
                                                   (if v (list v) nil)))
          :timeout-policy ,(%dsl-clause-value-form form :timeout-policy
                                                   (let ((v (get-value :timeout-policy nil)))
                                                     (if v (list v) nil)))
          :compensation ,(%dsl-clause-value-form form :compensation
                                                 (let ((v (get-value :compensation nil)))
                                                   (if v (list v) nil)))
          :metadata ,(%dsl-clause-value-form form :metadata
                                             (let ((v (get-value :metadata nil)))
                                               (if v (list v) nil)))
          :prompt ,(%dsl-clause-value-form form :prompt
                                           (let ((v (get-value :prompt nil)))
                                             (if v (list v) nil)))
          :handler ,(%dsl-clause-value-form form :handler
                                            (let ((v (get-value :handler nil)))
                                              (if v (list v) nil)))
          :skill-id ,(%dsl-clause-value-form form :skill-id
                                             (let ((v (get-value :skill-id nil)))
                                               (if v (list v) nil)))
          :max-turns ,(%dsl-clause-value-form form :max-turns
                                              (let ((v (get-value :max-turns nil)))
                                                (if v (list v) nil)))
          :condition ,(%dsl-clause-value-form form :condition
                                              (let ((v (get-value :condition nil)))
                                                (if v (list v) nil)))
          :max-attempts ,(%dsl-clause-value-form form :max-attempts
                                                 (let ((v (get-value :max-attempts nil)))
                                                   (if v (list v) nil)))
          :retry-delay ,(%dsl-clause-value-form form :retry-delay
                                                (let ((v (get-value :retry-delay nil)))
                                                  (if v (list v) nil)))
          :retry-if ,(%dsl-clause-value-form form :retry-if
                                             (let ((v (get-value :retry-if nil)))
                                               (if v (list v) nil)))
          :timeout ,(%dsl-clause-value-form form :timeout
                                            (let ((v (get-value :timeout nil)))
                                              (if v (list v) nil)))
          :output-parser ,(%dsl-clause-value-form form :output-parser
                                                  (let ((v (get-value :output-parser nil)))
                                                    (if v (list v) nil)))
          :due-at ,(%dsl-clause-value-form form :due-at
                                           (let ((v (get-value :due-at nil)))
                                             (if v (list v) nil)))
          :signal-id ,(%dsl-clause-value-form form :signal-id
                                              (let ((v (get-value :signal-id nil)))
                                                (if v (list v) nil)))
          :approval-id ,(%dsl-clause-value-form form :approval-id
                                                (let ((v (get-value :approval-id nil)))
                                                  (if v (list v) nil)))
          :approval-expires-at ,(%dsl-clause-value-form form :approval-expires-at
                                                        (let ((v (get-value :approval-expires-at nil)))
                                                          (if v (list v) nil)))
          :run-after-skip-p ,(%dsl-clause-value-form form :run-after-skip-p
                                                     (let ((v (get-value :run-after-skip-p nil)))
                                                       (if v (list v) nil)))
          :output ,(%dsl-clause-value-form form :output
                                           (let ((v (get-value :output nil)))
                                             (if v (list v) nil)))
          :max-iterations ,(%dsl-clause-value-form form :max-iterations
                                                   (let ((v (get-value :max-iterations nil)))
                                                     (if v (list v) nil)))
          :until ,(%dsl-clause-value-form form :until
                                          (let ((v (get-value :until nil)))
                                            (if v (list v) nil)))
          :subworkflow-id ,(%dsl-clause-value-form form :subworkflow-id
                                                   (let ((v (get-value :subworkflow-id nil)))
                                                     (if v (list v) nil)))
          :tool-id ,(%dsl-clause-value-form form :tool-id
                                            (let ((v (get-value :tool-id nil)))
                                              (if v (list v) nil)))
          :agent ,(%dsl-clause-value-form form :agent
                                          (let ((v (get-value :agent nil)))
                                            (if v (list v) nil)))
          :idempotency ,(%dsl-clause-value-form form :idempotency
                                                (let ((v (get-value :idempotency nil)))
                                                  (if v (list v) nil))))))))

(defun %dsl-parse-steps-form (form)
  (unless (and (%proper-list-p form) (plusp (length form)))
    (%dsl-invalid form "Steps clause must contain at least one step form."))
  (let ((expressions
          (loop for item in form
                append
                (cond
                  ((and (consp item) (eq (first item) 'parallel))
                   (let ((body (cddr item)))
                     (unless body
                       (%dsl-invalid item "PARALLEL step group requires child steps."))
                     (loop for child in body
                           collect (%dsl-parse-step-form child))))
                  ((and (consp item) (eq (first item) 'sequence))
                   (let ((body (cdr item)))
                     (loop for child in body
                           collect (%dsl-parse-step-form child))))
                  ((and (consp item) (member (first item) '(step plan-step) :test #'eq))
                   (list (%dsl-parse-step-form item)))
                  (t
                   (%dsl-invalid item "Expected STEP, PLAN-STEP, PARALLEL, or SEQUENCE form."))))))
    `(list ,@expressions)))

(defun %dsl-parse-definition-clauses (name clauses allowed form)
  (declare (ignore name))
  (unless (and (%proper-list-p clauses))
    (%dsl-invalid form "Clauses must be a proper list."))
  (let ((seen '()))
    (dolist (clause clauses)
      (unless (and (%proper-list-p clause) (keywordp (first clause)))
        (%dsl-invalid form (format nil "Clause must start with a keyword, got ~S." clause)))
      (let ((key (first clause)))
        (unless (member key allowed :test #'eq)
          (%dsl-invalid form (format nil "Unknown clause ~S." key)))
        (when (member key seen :test #'eq)
          (%dsl-invalid form (format nil "Duplicate clause ~S." key)))
        (push key seen)))
    seen))

(defmacro define-workflow (name &body clauses)
  "Declaratively define an RFC-0021 WORKFLOW-DEFINITION.

Macro expansion validates clauses and constructs a normalized workflow
definition; it never executes side effects, registers services, or starts runs."
  (unless (and name (symbolp name) (not (keywordp name)))
    (%dsl-invalid 'define-workflow "DEFINE-WORKFLOW requires a non-keyword symbol name."))
  (%dsl-parse-definition-clauses name clauses +define-workflow-clause-keys+
                                 'define-workflow)
  (flet ((clause (key)
           (find key clauses :key #'first)))
    (let* ((version-clause (clause :version))
           (description-clause (clause :description))
           (name-clause (clause :name))
           (input-clause (clause :input))
           (output-clause (clause :output))
           (budget-clause (clause :budget))
           (steps-clause (clause :steps))
           (policies-clause (clause :policies))
           (metadata-clause (clause :metadata))
           (max-turns-clause (clause :max-turns))
           (parallel-clause (clause :parallel))
           (max-parallel-clause (clause :max-parallel))
           (timeout-clause (clause :timeout))
           (deadline-clause (clause :deadline)))
      (unless steps-clause
        (%dsl-invalid 'define-workflow "DEFINE-WORKFLOW requires a :STEPS clause."))
      (flet ((single-value (cl value description)
               (let ((args (rest cl)))
                 (unless (and (= (length args) 1) (funcall value (first args)))
                   (%dsl-invalid 'define-workflow
                                 (format nil "Clause ~S requires one ~A, got ~S."
                                         (first cl) description args)))
                 (first args))))
        `(make-workflow-definition
          :id ',name
          :name ,(if name-clause
                     (single-value name-clause #'stringp "string")
                     (string-downcase (symbol-name name)))
          :version ,(if version-clause
                        (single-value version-clause #'stringp "string")
                        "1.0.0")
          :description ,(if description-clause
                            (single-value description-clause #'stringp "string")
                            "")
          :input-schema ,(if input-clause
                             (%dsl-clause-value-form 'define-workflow :input
                                                     (rest input-clause))
                             nil)
          :output-schema ,(if output-clause
                              (%dsl-clause-value-form 'define-workflow :output
                                                      (rest output-clause))
                              nil)
          :budget ,(if budget-clause
                        (let ((plist (%dsl-flatten-clause-plist
                                      (rest budget-clause) "Budget clause"
                                      'define-workflow)))
                          (%dsl-quote-value plist))
                        nil)
          :steps ,(%dsl-parse-steps-form (rest steps-clause))
          :dependencies nil
          :policies ,(if policies-clause
                          (%dsl-clause-value-form 'define-workflow :policies
                                                  (rest policies-clause))
                          nil)
          :metadata ,(if metadata-clause
                         (%dsl-clause-value-form 'define-workflow :metadata
                                                 (rest metadata-clause))
                         nil)
          :max-turns ,(if max-turns-clause
                          (%dsl-clause-value-form 'define-workflow :max-turns
                                                  (rest max-turns-clause))
                          nil)
          :parallel-p ,(if parallel-clause
                           (%dsl-clause-value-form 'define-workflow :parallel
                                                   (rest parallel-clause))
                           nil)
          :max-parallel ,(if max-parallel-clause
                             (%dsl-clause-value-form 'define-workflow :max-parallel
                                                     (rest max-parallel-clause))
                             1)
          :timeout ,(if timeout-clause
                        (%dsl-clause-value-form 'define-workflow :timeout
                                                (rest timeout-clause))
                        nil)
          :deadline ,(if deadline-clause
                         (%dsl-clause-value-form 'define-workflow :deadline
                                                 (rest deadline-clause))
                         nil))))))

(defmacro define-plan (name &body clauses)
  "Declaratively define an RFC-0021 EXECUTION-PLAN."
  (unless (and name (symbolp name) (not (keywordp name)))
    (%dsl-invalid 'define-plan "DEFINE-PLAN requires a non-keyword symbol name."))
  (%dsl-parse-definition-clauses name clauses +define-plan-clause-keys+ 'define-plan)
  (flet ((clause (key)
           (find key clauses :key #'first)))
    (let* ((goal-clause (clause :goal))
           (constraints-clause (clause :constraints))
           (assumptions-clause (clause :assumptions))
           (steps-clause (clause :steps))
           (metadata-clause (clause :metadata))
           (version-clause (clause :version))
           (cost-clause (clause :estimated-cost))
           (duration-clause (clause :estimated-duration))
           (risk-clause (clause :risk-assessment)))
      (unless steps-clause
        (%dsl-invalid 'define-plan "DEFINE-PLAN requires a :STEPS clause."))
      `(make-execution-plan
        :id ',name
        :goal ,(if goal-clause
                   (%dsl-clause-value-form 'define-plan :goal (rest goal-clause))
                   (string-downcase (symbol-name name)))
        :steps ,(%dsl-parse-steps-form (rest steps-clause))
        :constraints ,(if constraints-clause
                          (let ((plist (%dsl-flatten-clause-plist
                                        (rest constraints-clause)
                                        "Plan constraints" 'define-plan)))
                            (%dsl-quote-value plist))
                          nil)
        :assumptions ,(if assumptions-clause
                          (%dsl-clause-value-form 'define-plan :assumptions
                                                  (rest assumptions-clause))
                          nil)
        :metadata ,(if metadata-clause
                       (%dsl-clause-value-form 'define-plan :metadata
                                               (rest metadata-clause))
                       nil)
        :version ,(if version-clause
                      (%dsl-clause-value-form 'define-plan :version
                                              (rest version-clause))
                      1)
        :estimated-cost ,(if cost-clause
                             (%dsl-clause-value-form 'define-plan :estimated-cost
                                                     (rest cost-clause))
                             nil)
        :estimated-duration ,(if duration-clause
                                 (%dsl-clause-value-form 'define-plan :estimated-duration
                                                         (rest duration-clause))
                                 nil)
        :risk-assessment ,(if risk-clause
                              (%dsl-clause-value-form 'define-plan :risk-assessment
                                                      (rest risk-clause))
                              :low)))))

(defun %dsl-config-plist (name kind clauses allowed form)
  (%dsl-parse-definition-clauses name clauses allowed form)
  (let ((plist (list :id name :definition-kind kind)))
    (dolist (clause clauses)
      (let ((key (first clause))
            (args (rest clause)))
        (setf plist
              (append plist
                      (list key
                            (cond
                              ((member key '(:retry :capability :bind-to :roles :metadata)
                                       :test #'eq)
                               (%dsl-flatten-clause-plist args
                                                          (format nil "Clause ~S" key)
                                                          form))
                              ((= (length args) 1) (first args))
                              (t (copy-list args))))))))
    plist))

(defmacro define-activity (name &body clauses)
  "Declaratively define an RFC-0021 activity template plist."
  (unless (and name (symbolp name) (not (keywordp name)))
    (%dsl-invalid 'define-activity "DEFINE-ACTIVITY requires a non-keyword symbol name."))
  (list 'quote
        (%dsl-config-plist
         name :activity clauses
         '(:description :input-schema :output-schema :idempotency :capability
           :retry :retry-policy :timeout :max-attempts :retry-delay :metadata)
         'define-activity)))

(defmacro define-approval-policy (name &body clauses)
  "Declaratively define an RFC-0021 approval policy plist."
  (unless (and name (symbolp name) (not (keywordp name)))
    (%dsl-invalid 'define-approval-policy
                  "DEFINE-APPROVAL-POLICY requires a non-keyword symbol name."))
  (list 'quote
        (%dsl-config-plist
         name :approval-policy clauses
         '(:description :required-approvers :roles :expires-after :on-expiry
           :bind-to :metadata)
         'define-approval-policy)))

(defmacro define-compensation (name &body clauses)
  "Declaratively define an RFC-0021 compensation policy plist."
  (unless (and name (symbolp name) (not (keywordp name)))
    (%dsl-invalid 'define-compensation
                  "DEFINE-COMPENSATION requires a non-keyword symbol name."))
  (list 'quote
        (%dsl-config-plist
         name :compensation clauses
         '(:description :for :activity :idempotency :retry :on-failure
           :timeout :metadata)
         'define-compensation)))
