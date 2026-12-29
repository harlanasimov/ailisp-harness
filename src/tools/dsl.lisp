(in-package #:ailh-tools)

;;; RFC-0022 declarative tool, provider, and discovery policy DSL

(defun %dsl-clause (clauses name)
  (find name clauses :key (lambda (clause)
                             (and (consp clause) (car clause)))
        :test #'eq))

(defun %dsl-clause-values (clauses name)
  (let ((clause (%dsl-clause clauses name)))
    (and clause (cdr clause))))

(defun %dsl-id (value)
  (if (and value (symbolp value))
      (if (keywordp value)
          value
          (intern (string-upcase (symbol-name value)) :keyword))
      value))

(defun %dsl-flatten-symbols (value)
  (cond ((null value) nil)
        ((symbolp value) (list (%dsl-id value)))
        ((listp value)
         (mapcan #'%dsl-flatten-symbols value))
        (t (error 'invalid-tool-definition
                  :reason (format nil "Expected symbol or symbol list, got ~S."
                                  value)))))

(defun %dsl-timeout (value)
  (cond ((null value) nil)
        ((realp value)
         (unless (plusp value)
           (error 'invalid-tool-definition
                  :reason "Tool timeout must be positive."))
         value)
        ((stringp value)
         (let* ((lower (string-downcase (string-trim '(#\Space #\Tab) value)))
                (length (length lower)))
           (cond ((and (> length 1) (char= (char lower (1- length)) #\s))
                  (let ((number (parse-integer lower :end (1- length)
                                               :junk-allowed t)))
                    (unless (and number (plusp number))
                      (error 'invalid-tool-definition
                             :reason (format nil "Invalid timeout string ~S." value)))
                    number))
                 ((and (> length 2) (string= "ms" lower :start1 (- length 2)))
                  (let ((number (parse-integer lower :end (- length 2)
                                               :junk-allowed t)))
                    (unless (and number (plusp number))
                      (error 'invalid-tool-definition
                             :reason (format nil "Invalid timeout string ~S." value)))
                    (/ number 1000.0)))
                 (t (error 'invalid-tool-definition
                           :reason (format nil "Invalid timeout string ~S." value))))))
        (t (error 'invalid-tool-definition
                  :reason (format nil "Unsupported timeout value ~S." value)))))

(defun %dsl-parameter-plist (form)
  (cond ((symbolp form) (list :name form))
        ((and (consp form) (symbolp (car form)))
         (let ((name (car form))
               (rest (cdr form)))
           (list :name name
                 :type (getf rest :type t)
                 :description (or (getf rest :description) "")
                 :required-p (if (member :required rest)
                                 (getf rest :required)
                                 (if (member :required-p rest)
                                     (getf rest :required-p)
                                     nil))
                 :default (getf rest :default)
                 :default-supplied-p (not (null (member :default rest))))))
        (t (error 'invalid-tool-definition
                  :reason (format nil "Invalid parameter declaration ~S." form)))))

(defun make-tool-from-form (name clauses)
  "Build a TOOL-DEFINITION from the clause list of DEFINE-TOOL."
  (let* ((description (or (first (%dsl-clause-values clauses :description)) ""))
         (provider-clause (%dsl-clause-values clauses :provider))
         (provider-id (cond ((and provider-clause (symbolp (first provider-clause)))
                             (%dsl-id (first provider-clause)))
                            ((getf (%dsl-clause-values clauses :options) :provider-id)
                             (%dsl-id (getf (%dsl-clause-values clauses :options)
                                            :provider-id)))
                            (t nil)))
         (provider-config (if (and provider-clause
                                   (symbolp (first provider-clause)))
                              (rest provider-clause)
                              nil))
         (parameters-form (first (%dsl-clause-values clauses :parameters)))
         (side-effects (first (%dsl-clause-values clauses :side-effects)))
         (capabilities (%dsl-flatten-symbols
                        (%dsl-clause-values clauses :capabilities)))
         (tags (%dsl-flatten-symbols (%dsl-clause-values clauses :tags)))
         (metadata (%dsl-clause-values clauses :metadata))
         (timeout (when (%dsl-clause clauses :timeout)
                    (%dsl-timeout (first (%dsl-clause-values clauses :timeout))))))
    (make-tool-definition
     :id (%dsl-id name)
     :name (or (first (%dsl-clause-values clauses :name))
               (symbol-name name))
     :description description
     :version (or (first (%dsl-clause-values clauses :version)) "1.0.0")
     :parameters (when parameters-form
                   (mapcar #'%dsl-parameter-plist parameters-form))
     :input-schema (first (%dsl-clause-values clauses :input-schema))
     :output-schema (first (%dsl-clause-values clauses :output-schema))
     :provider-id provider-id
     :operation (first (%dsl-clause-values clauses :operation))
     :side-effect-p (and side-effects
                         (not (eq side-effects :read-only)))
     :side-effect-class side-effects
     :idempotency (first (%dsl-clause-values clauses :idempotency))
     :required-capabilities capabilities
     :security-profile (%dsl-clause-values clauses :security-profile)
     :error-contract (%dsl-clause-values clauses :error-contract)
     :tags tags
     :timeout timeout
     :host-mode (or (first (%dsl-clause-values clauses :host-mode)) :in-process)
     :concurrency-safety
     (or (first (%dsl-clause-values clauses :concurrency-safety)) :exclusive)
     :metadata (append (list :provider-config (copy-list provider-config))
                       (copy-list metadata)))))

(defmacro define-tool (name &body clauses)
  "Declare a TOOL-DEFINITION from declarative clauses with no side effects."
  `(make-tool-from-form ',name ',clauses))

(defun make-tool-provider-from-form (name clauses)
  "Build a TOOL-PROVIDER descriptor from the clause list of DEFINE-TOOL-PROVIDER."
  (let* ((health-symbol (first (%dsl-clause-values clauses :health-check)))
         (health-check (and health-symbol
                            (or (and (fboundp health-symbol)
                                     (symbol-function health-symbol))
                                health-symbol)))
         (metadata (%dsl-clause-values clauses :metadata)))
    (make-tool-provider
     :id (%dsl-id name)
     :name (or (first (%dsl-clause-values clauses :name)) (symbol-name name))
     :version (or (first (%dsl-clause-values clauses :version)) "1.0.0")
     :kind (or (first (%dsl-clause-values clauses :type)) :native)
     :status (or (first (%dsl-clause-values clauses :status)) :available)
     :capabilities (%dsl-flatten-symbols
                    (%dsl-clause-values clauses :capabilities))
     :tool-ids (%dsl-flatten-symbols (%dsl-clause-values clauses :tools))
     :config (%dsl-clause-values clauses :config)
     :metadata (append (list :compatibility
                             (copy-list (%dsl-clause-values clauses
                                                            :compatibility)))
                       (copy-list metadata))
     :health-check health-check
     :executable-p (first (%dsl-clause-values clauses :executable-p))
     :security-profile (%dsl-clause-values clauses :security-profile))))

(defmacro define-tool-provider (name &body clauses)
  "Declare a TOOL-PROVIDER descriptor from declarative clauses."
  `(make-tool-provider-from-form ',name ',clauses))

(defun make-discovery-policy-from-form (name clauses)
  "Build a normalized discovery policy plist from DEFINE-DISCOVERY-POLICY clauses."
  (list :name name
        :sources (copy-list (%dsl-clause-values clauses :sources))
        :ranking (copy-list (%dsl-clause-values clauses :ranking))
        :exclude (copy-list (%dsl-clause-values clauses :exclude))
        :max-results (first (%dsl-clause-values clauses :max-results))
        :metadata (copy-list (%dsl-clause-values clauses :metadata))))

(defmacro define-discovery-policy (name &body clauses)
  "Declare a normalized discovery policy plist without side effects."
  `(make-discovery-policy-from-form ',name ',clauses))
