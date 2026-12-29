(in-package #:ailh-skills)

;;; RFC-0022 declarative skill, capability bundle, and package DSL

(defun %dsl-clause (clauses name)
  (find name clauses
        :key (lambda (clause) (and (consp clause) (car clause)))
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
        ((listp value) (mapcan #'%dsl-flatten-symbols value))
        (t (error 'invalid-skill
                  :reason (format nil "Expected symbol or symbol list, got ~S."
                                  value)))))

(defun %dsl-instruction-string (values)
  (cond ((null values) nil)
        ((every #'stringp values)
         (with-output-to-string (stream)
           (loop for line in values
                 for first = t then nil
                 unless first do (terpri stream)
                 do (write-string line stream))))
        (t (error 'invalid-skill
                  :reason "Skill instructions clauses must contain strings."))))

(defun %dsl-schema-entry (entry)
  (cond ((symbolp entry) (list :name entry :type t :required-p nil))
        ((and (consp entry) (symbolp (first entry)))
         (let ((rest (cdr entry)))
           (list :name (first entry)
                 :type (getf rest :type t)
                 :required-p (if (member :required rest)
                                 (getf rest :required)
                                 (if (member :required-p rest)
                                     (getf rest :required-p)
                                     nil))
                 :required (getf rest :required)
                 :default (getf rest :default)
                 :default-supplied-p (not (null (member :default rest)))
                 :description (or (getf rest :description) ""))))
        (t (error 'invalid-skill
                  :reason (format nil "Invalid skill schema entry ~S." entry)))))

(defun %dsl-schema (clauses name)
  (let ((values (%dsl-clause-values clauses name)))
    (when values
      (let ((entries (if (and (= (length values) 1)
                              (listp (first values)))
                         (first values)
                         values)))
        (mapcar #'%dsl-schema-entry entries)))))

(defun %dsl-clauses-to-plist (clauses)
  (let ((result '()))
    (dolist (clause clauses (nreverse result))
      (cond ((null clause))
            ((and (listp clause)
                  (keywordp (first clause))
                  (evenp (length clause)))
             (loop for (key value) on clause by #'cddr
                   do (push key result)
                      (push value result)))
            (t (error 'invalid-skill
                      :reason (format nil "Invalid skill clause ~S." clause)))))))

(defun %dsl-plist-value (clauses name)
  (let ((values (%dsl-clause-values clauses name)))
    (cond ((null values) nil)
          ((every (lambda (item)
                    (and (consp item)
                         (keywordp (first item))))
                  values)
           (%dsl-clauses-to-plist values))
          ((and (= (length values) 1)
                (listp (first values)))
           (if (every #'consp (first values))
               (%dsl-clauses-to-plist (first values))
               (if (evenp (length (first values)))
                   (copy-list (first values))
                   (copy-tree (first values)))))
          ((evenp (length values)) (copy-list values))
          (t (copy-tree values)))))

(defun make-skill-from-form (name clauses)
  "Build a SKILL from the declarative clauses of DEFINE-SKILL."
  (unless (and name (symbolp name) (not (keywordp name)))
    (error 'invalid-skill :reason "DEFINE-SKILL requires a non-keyword symbol name."))
  (let* ((version (or (first (%dsl-clause-values clauses :version)) "1.0.0"))
         (description (or (first (%dsl-clause-values clauses :description)) ""))
         (category (%dsl-clause-values clauses :category))
         (tags (or (%dsl-flatten-symbols (%dsl-clause-values clauses :tags))
                   (%dsl-flatten-symbols category)))
         (category-ids (%dsl-flatten-symbols category))
         (keywords (%dsl-flatten-symbols
                    (%dsl-clause-values clauses :keywords)))
         (inputs (%dsl-schema clauses :inputs))
         (outputs (%dsl-schema clauses :outputs))
         (tools (%dsl-flatten-symbols (%dsl-clause-values clauses :tools)))
         (workflows (%dsl-flatten-symbols
                     (append (%dsl-clause-values clauses :workflow)
                             (%dsl-clause-values clauses :workflows))))
         (constraints (%dsl-plist-value clauses :constraints))
         (requirements (%dsl-plist-value clauses :requirements))
         (dependency-values (%dsl-clause-values clauses :dependencies))
         (dependencies (when dependency-values
                         (copy-tree (if (and (= (length dependency-values) 1)
                                             (listp (first dependency-values)))
                                        (first dependency-values)
                                        dependency-values))))
         (quality (or (%dsl-plist-value clauses :quality-criteria)
                      (%dsl-plist-value clauses :quality)))
         (failure-handling (%dsl-plist-value clauses :failure-handling))
         (security (or (%dsl-plist-value clauses :security)
                       (%dsl-plist-value clauses :security-requirements)))
         (metadata (%dsl-plist-value clauses :metadata))
         (explicit-name (first (%dsl-clause-values clauses :name)))
         (arguments
           (list :id (%dsl-id name)
                 :description description
                 :instructions (%dsl-instruction-string
                               (%dsl-clause-values clauses :instructions))
                 :keywords keywords
                 :metadata metadata
                 :version version
                 :status (or (first (%dsl-clause-values clauses :status))
                             :active)
                 :status-reason (first (%dsl-clause-values clauses
                                                         :status-reason))
                 :category (if (and (= (length category-ids) 1)
                                    (keywordp (first category-ids)))
                               (first category-ids)
                               category-ids)
                 :tags tags
                 :input-schema inputs
                 :output-schema outputs
                 :tools tools
                 :workflows workflows
                 :dependencies dependencies
                 :requirements requirements
                 :constraints constraints
                 :quality-criteria quality
                 :failure-handling failure-handling
                 :security-requirements security
                 :package-id (first (%dsl-clause-values clauses :package-id))
                 :package-version (first (%dsl-clause-values clauses
                                                           :package-version))
                 :content-hash (first (%dsl-clause-values clauses
                                                         :content-hash))
                 :provenance (%dsl-plist-value clauses :provenance))))
    (when explicit-name
      (setf arguments (append arguments (list :name explicit-name))))
    (apply #'make-skill arguments)))

(defmacro define-skill (name &body clauses)
  "Declare a SKILL from declarative clauses without executing code or installing anything."
  `(make-skill-from-form ',name ',clauses))

(defun make-capability-bundle-from-form (name clauses)
  "Build a CAPABILITY-BUNDLE from the clauses of DEFINE-CAPABILITY-BUNDLE."
  (unless (and name (symbolp name) (not (keywordp name)))
    (error 'invalid-capability-bundle
           :reason "DEFINE-CAPABILITY-BUNDLE requires a non-keyword symbol name."))
  (let* ((requirements-values
           (%dsl-clause-values clauses :capability-requirements))
         (requirements
           (when requirements-values
             (if (and (= (length requirements-values) 1)
                      (listp (first requirements-values)))
                 (first requirements-values)
                 requirements-values)))
         (dependencies (%dsl-clause-values clauses :dependencies))
         (dependencies (when dependencies
                         (if (and (= (length dependencies) 1)
                                  (listp (first dependencies)))
                             (first dependencies)
                             (copy-tree dependencies)))))
    (make-capability-bundle
     :id (%dsl-id name)
     :name (or (first (%dsl-clause-values clauses :name)) (symbol-name name))
     :version (or (first (%dsl-clause-values clauses :version)) "1.0.0")
     :description (or (first (%dsl-clause-values clauses :description)) "")
     :skills (%dsl-flatten-symbols (%dsl-clause-values clauses :skills))
     :tools (%dsl-flatten-symbols (%dsl-clause-values clauses :tools))
     :workflows (%dsl-flatten-symbols (%dsl-clause-values clauses :workflows))
     :dependencies dependencies
     :capability-requirements requirements
     :constraints (%dsl-plist-value clauses :constraints)
     :metadata (%dsl-plist-value clauses :metadata))))

(defmacro define-capability-bundle (name &body clauses)
  "Declare an agent-facing CAPABILITY-BUNDLE without granting permissions."
  `(make-capability-bundle-from-form ',name ',clauses))

(defun %dsl-dependency-plist (values)
  (cond ((null values) nil)
        ((every #'%proper-plist-p values)
         (apply #'append (mapcar #'copy-tree values)))
        ((%proper-plist-p values) (copy-list values))
        (t (copy-tree values))))

(defun make-skill-package-manifest-from-form (name clauses)
  "Build a SKILL-PACKAGE-MANIFEST from the clauses of DEFINE-SKILL-PACKAGE."
  (let* ((skills (%dsl-flatten-symbols (%dsl-clause-values clauses :skills)))
         (tools (%dsl-flatten-symbols (%dsl-clause-values clauses :tools)))
         (workflows (%dsl-flatten-symbols
                     (%dsl-clause-values clauses :workflows)))
         (package-type (or (first (%dsl-clause-values clauses :package-type))
                           (cond ((and tools (null skills)) :tool-package)
                                 ((and skills tools) :hybrid)
                                 (t :skill-package))))
         (contents-values (%dsl-clause-values clauses :contents))
         (contents (when contents-values
                     (copy-tree (if (and (= (length contents-values) 1)
                                         (listp (first contents-values)))
                                    (first contents-values)
                                    contents-values))))
         (tests-values (%dsl-clause-values clauses :tests))
         (tests (when tests-values
                  (%dsl-flatten-symbols
                   (if (and (= (length tests-values) 1)
                            (listp (first tests-values)))
                       (first tests-values)
                       tests-values))))
         (explicit-name (first (%dsl-clause-values clauses :name)))
         (arguments
           (list :package-id (or (first (%dsl-clause-values clauses :id))
                                 (string-downcase (symbol-name name)))
                 :version (or (first (%dsl-clause-values clauses :version))
                              "1.0.0")
                 :description (or (first (%dsl-clause-values clauses
                                                          :description))
                                  "")
                 :package-type package-type
                 :publisher-id (or (first (%dsl-clause-values clauses
                                                              :publisher-id))
                                   (first (%dsl-clause-values clauses
                                                              :publisher)))
                 :publisher-name (first (%dsl-clause-values clauses
                                                             :publisher-name))
                 :license (first (%dsl-clause-values clauses :license))
                 :skills skills
                 :tools tools
                 :workflows workflows
                 :contents contents
                 :dependencies (%dsl-dependency-plist
                                (%dsl-clause-values clauses :dependencies))
                 :compatibility (%dsl-plist-value clauses :compatibility)
                 :security (%dsl-plist-value clauses :security)
                 :tests tests
                 :metadata (%dsl-plist-value clauses :metadata))))
    (when explicit-name
      (setf arguments (append arguments (list :name explicit-name))))
    (apply #'make-skill-package-manifest arguments)))

(defmacro define-skill-package (name &body clauses)
  "Declare a SKILL-PACKAGE-MANIFEST without network, install, or execution side effects."
  `(make-skill-package-manifest-from-form ',name ',clauses))
