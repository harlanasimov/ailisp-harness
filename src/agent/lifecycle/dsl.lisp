(in-package #:ailh-agent-lifecycle)

;;; RFC-0009 declarative agent definition and policy DSL

(defparameter +define-agent-clause-keys+
  '(:name :description :version :instructions :model :tools :skills
    :capabilities :supported-tasks :context :execution :delegation
    :middleware :metadata)
  "Clause keys accepted by DEFINE-AGENT.")

(defun %dsl-proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %dsl-plist-from-clause (clause)
  (let ((args (rest clause)))
    (cond
      ((null args) nil)
      ((and (= (length args) 1) (%dsl-proper-list-p (first args)))
       (copy-list (first args)))
      (t (copy-list args)))))

(defun %dsl-quote (value)
  (if (or (stringp value) (numberp value) (member value '(t nil) :test #'eq)
          (keywordp value))
      value
      (list 'quote value)))

(defun %parse-define-agent-clauses (name clauses)
  (unless (and name (symbolp name))
    (error 'agent-definition-invalid
           :reason (format nil "DEFINE-AGENT requires a symbol name, got ~S." name)))
  (let ((parsed nil)
        (seen nil))
    (dolist (clause clauses)
      (unless (and (%dsl-proper-list-p clause) (keywordp (first clause)))
        (error 'agent-definition-invalid
               :definition-id name
               :reason (format nil "DEFINE-AGENT clause must start with a keyword, got ~S."
                               clause)))
      (let ((key (first clause)))
        (unless (member key +define-agent-clause-keys+ :test #'eq)
          (error 'agent-definition-invalid
                 :definition-id name
                 :reason (format nil "Unknown DEFINE-AGENT clause ~S." key)))
        (when (member key seen :test #'eq)
          (error 'agent-definition-invalid
                 :definition-id name
                 :reason (format nil "Duplicate DEFINE-AGENT clause ~S." key)))
        (push key seen)
        (push clause parsed)
        (let ((args (rest clause)))
          (case key
            ((:name :description :version :instructions)
             (unless (and (= (length args) 1) (stringp (first args)))
               (error 'agent-definition-invalid
                      :definition-id name
                      :reason (format nil "DEFINE-AGENT clause ~S requires one string argument."
                                      key))))
            ((:model :context :execution :delegation :metadata)
             (unless (or (null args)
                         (and (= (length args) 1) (%dsl-proper-list-p (first args)))
                         (evenp (length args)))
               (error 'agent-definition-invalid
                      :definition-id name
                      :reason (format nil "DEFINE-AGENT clause ~S requires a property list."
                                      key)))
             (when (and (evenp (length args))
                        (not (and (= (length args) 1)
                                  (%dsl-proper-list-p (first args)))))
               (loop for (field nil) on args by #'cddr
                     unless (keywordp field)
                       do (error 'agent-definition-invalid
                                 :definition-id name
                                 :reason (format nil "DEFINE-AGENT clause ~S must use keyword fields."
                                                 key)))))
            ((:tools :skills :capabilities :supported-tasks :middleware)
             (when (and (null args) nil)
               (error 'agent-definition-invalid
                      :definition-id name
                      :reason "unreachable")))))))
    (nreverse parsed)))

(defmacro define-agent (name &body clauses)
  "Declaratively define an immutable RFC-0009 AGENT-DEFINITION.

Expansion only constructs metadata through MAKE-AGENT-DEFINITION; it never
creates/starts a Run or performs external side effects. Starting execution is
performed separately through the RFC-0007 :RUN-MANAGER service."
  (let* ((parsed (%parse-define-agent-clauses name clauses))
         (name-string (string-downcase (symbol-name name))))
    (flet ((clause-args (key)
             (let ((clause (find key parsed :key #'first)))
               (and clause (rest clause))))
           (clause-plist (key)
             (let ((clause (find key parsed :key #'first)))
               (and clause (%dsl-plist-from-clause clause)))))
      (let ((display-name (or (first (clause-args :name)) name-string))
            (description (first (clause-args :description)))
            (version (or (first (clause-args :version))
                         +ailisp-harness-version+))
            (instructions (first (clause-args :instructions)))
            (model (clause-plist :model))
            (tools (clause-args :tools))
            (skills (clause-args :skills))
            (capabilities (clause-args :capabilities))
            (supported-tasks (clause-args :supported-tasks))
            (context (clause-plist :context))
            (execution (clause-plist :execution))
            (delegation (clause-plist :delegation))
            (middleware (clause-args :middleware))
            (metadata (clause-plist :metadata)))
        `(make-agent-definition
          :id ',name
          :name ,display-name
          :version ,version
          :description ,description
          :instructions ,instructions
          :model-policy ,(%dsl-quote model)
          :tools ,(%dsl-quote tools)
          :skills ,(%dsl-quote skills)
          :capabilities ,(%dsl-quote capabilities)
          :supported-tasks ,(%dsl-quote supported-tasks)
          :context-policy ,(%dsl-quote context)
          :execution-policy ,(%dsl-quote execution)
          :handoff-policy ,(%dsl-quote delegation)
          :middleware ,(%dsl-quote middleware)
          :metadata ,(%dsl-quote metadata))))))

(defparameter +define-agent-policy-keys+
  '(:max-steps :max-tool-calls :max-model-invocations :max-tool-invocations
    :max-tokens :max-cost :max-output-bytes :max-child-runs :timeout
    :deadline :require-tool-approval :concurrency-limit)
  "Clause keys accepted by DEFINE-AGENT-POLICY.")

(defmacro define-agent-policy (name &body clauses)
  "Declaratively define an immutable agent policy plist.

Expansion validates clauses and yields a quoted policy plist without creating
Runs, registering services, or performing external side effects."
  (unless (and name (symbolp name))
    (error 'agent-definition-invalid
           :reason (format nil "DEFINE-AGENT-POLICY requires a symbol name, got ~S." name)))
  (let ((result nil)
        (seen nil))
    (dolist (clause clauses)
      (unless (and (%dsl-proper-list-p clause) (keywordp (first clause)))
        (error 'agent-definition-invalid
               :reason (format nil "DEFINE-AGENT-POLICY clause must start with a keyword, got ~S."
                               clause)))
      (let ((key (first clause))
            (args (rest clause)))
        (unless (member key +define-agent-policy-keys+ :test #'eq)
          (error 'agent-definition-invalid
                 :reason (format nil "Unknown DEFINE-AGENT-POLICY clause ~S." key)))
        (when (member key seen :test #'eq)
          (error 'agent-definition-invalid
                 :reason (format nil "Duplicate DEFINE-AGENT-POLICY clause ~S." key)))
        (push key seen)
        (if (eq key :require-tool-approval)
            (progn
              (unless (every #'symbolp args)
                (error 'agent-definition-invalid
                       :reason "DEFINE-AGENT-POLICY :REQUIRE-TOOL-APPROVAL expects tool symbols."))
              (setf result (append result (list key (copy-list args)))))
            (progn
              (unless (= (length args) 1)
                (error 'agent-definition-invalid
                       :reason (format nil "DEFINE-AGENT-POLICY clause ~S requires one value."
                                       key)))
              (setf result (append result (list key (first args))))))))
    (list 'quote result)))
