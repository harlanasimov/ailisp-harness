(in-package #:ailh-dsl)

;;; Shared definition kinds, macro names, and data helpers

(defparameter +definition-kinds+
  '(:agent :tool :workflow :policy :plugin
    :memory-scope :memory-policy :memory-processor :memory-retrieval
    :memory-consolidation
    :execution-profile :model :team :runtime)
  "All RFC-0014 definition kinds recognized by the unified DSL model.")

(defparameter +dsl-macro-names+
  '(define-agent
    define-tool
    define-workflow
    define-policy
    define-plugin
    define-memory-scope
    define-memory-policy
    define-memory-processor
    define-memory-retrieval
    define-memory-consolidation
    define-execution-profile
    define-model
    define-team
    define-runtime-profile)
  "Symbols naming the declarative RFC-0014 definition macros.")

(defun definition-kind-p (kind)
  "Return true when KIND is a recognized RFC-0014 definition kind."
  (member kind +definition-kinds+ :test #'eq))

(defun %memory-kind-p (kind)
  (member kind '(:memory-scope :memory-policy :memory-processor
                 :memory-retrieval :memory-consolidation)
          :test #'eq))

(defun %proper-list-p (value)
  (let ((slow value)
        (fast value))
    (loop
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast)
            slow (cdr slow))
      (when (eq slow fast)
        (return nil)))))

(defun %proper-plist-p (value)
  (and (%proper-list-p value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (and key (symbolp key)))))

(defun %safe-data-p (value)
  (cond
    ((null value) t)
    ((or (keywordp value) (eq value t)) t)
    ((and (symbolp value) value) t)
    ((stringp value) t)
    ((realp value) t)
    ((consp value)
     (and (%proper-list-p value)
          (every #'%safe-data-p value)))
    (t nil)))

(defun %copy-data (value)
  (cond
    ((stringp value) (copy-seq value))
    ((consp value) (cons (%copy-data (car value)) (%copy-data (cdr value))))
    (t value)))

(defun %ensure-safe-data (value label &key form)
  (unless (%safe-data-p value)
    (error 'dsl-validation-error
           :form form
           :reason (format nil "~A must contain only safe Lisp data, got ~S."
                           label value)))
  (%copy-data value))

(defun %ensure-metadata (value form)
  (unless (or (null value) (%proper-plist-p value))
    (error 'dsl-validation-error
           :form form
           :reason (format nil "Metadata must be a property list, got ~S." value)))
  (loop for (key item) on value by #'cddr
        do (unless (and key (symbolp key))
             (error 'dsl-validation-error
                    :form form
                    :reason "Metadata keys must be symbols."))
           (%ensure-safe-data item
                              (format nil "Metadata value for ~S" key)
                              :form form))
  (%copy-data value))

(defun %id-string (id)
  (cond
    ((stringp id) (copy-seq id))
    ((and (symbolp id) id) (symbol-name id))
    (t nil)))

(defun %id-equal-p (left right)
  (cond
    ((equal left right) t)
    ((and (symbolp left) (symbolp right))
     (and (symbol-package left)
          (eq (symbol-package left) (symbol-package right))
          (string-equal (symbol-name left) (symbol-name right))))
    ((and (symbolp left) (stringp right))
     (string-equal (symbol-name left) right))
    ((and (stringp left) (symbolp right))
     (string-equal left (symbol-name right)))
    (t nil)))

(defun %version-constraint-p (value)
  (and (stringp value)
       (let* ((trimmed (string-trim '(#\Space #\Tab) value))
              (body (cond
                      ((uiop:string-prefix-p ">=" trimmed) (subseq trimmed 2))
                      ((uiop:string-prefix-p "<=" trimmed) (subseq trimmed 2))
                      ((uiop:string-prefix-p ">" trimmed) (subseq trimmed 1))
                      ((uiop:string-prefix-p "<" trimmed) (subseq trimmed 1))
                      ((uiop:string-prefix-p "^" trimmed) (subseq trimmed 1))
                      ((uiop:string-prefix-p "~" trimmed) (subseq trimmed 1))
                      ((uiop:string-prefix-p "=" trimmed) (subseq trimmed 1))
                      (t trimmed))))
         (and (plusp (length body))
              (valid-definition-version-p body)))))

(defun %normalize-kind (kind &optional form)
  (let ((normalized
          (cond
            ((keywordp kind) kind)
            ((and (symbolp kind) kind)
             (intern (string-upcase (symbol-name kind)) :keyword))
            ((and (stringp kind) (plusp (length kind)))
             (intern (string-upcase kind) :keyword))
            (t nil))))
    (unless normalized
      (error 'dsl-syntax-error
             :form form
             :reason (format nil "Definition kind must be a keyword, symbol, or string, got ~S."
                             kind)))
    normalized))

(defun %macro-name-for-kind (kind)
  (case (%normalize-kind kind)
    (:agent 'define-agent)
    (:tool 'define-tool)
    (:workflow 'define-workflow)
    (:policy 'define-policy)
    (:plugin 'define-plugin)
    (:memory-scope 'define-memory-scope)
    (:memory-policy 'define-memory-policy)
    (:memory-processor 'define-memory-processor)
    (:memory-retrieval 'define-memory-retrieval)
    (:memory-consolidation 'define-memory-consolidation)
    (:execution-profile 'define-execution-profile)
    (:model 'define-model)
    (:team 'define-team)
    (:runtime 'define-runtime-profile)
    (otherwise
     (error 'dsl-syntax-error
            :form kind
            :reason (format nil "Unknown definition kind ~S." kind)))))

(defun %keyword-value (value &optional (default nil))
  (cond
    ((null value) default)
    ((keywordp value) value)
    ((and (symbolp value) value)
     (intern (string-upcase (symbol-name value)) :keyword))
    ((and (stringp value) (plusp (length value)))
     (intern (string-upcase value) :keyword))
    (t value)))

(defun %reference-id (value)
  (cond
    ((or (keywordp value) (and (symbolp value) value)
         (and (stringp value) (plusp (length value))))
     value)
    ((and (consp value) (eq (first value) 'quote) (= (length value) 2))
     (%reference-id (second value)))
    ((and (%proper-plist-p value) (getf value :id))
     (%reference-id (getf value :id)))
    (t nil)))

(defun definition-reference (value)
  "Return the normalized reference id for VALUE, or NIL when VALUE is not a definition reference."
  (%reference-id value))
