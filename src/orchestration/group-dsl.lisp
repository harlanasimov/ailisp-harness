(in-package #:ailh-orchestration)

;;; RFC-0011 declarative agent-group DSL

(defparameter +define-agent-group-clause-keys+
  '(:version :description :type :coordination :coordinator :members
    :policy :aggregation :metadata)
  "Clause keys accepted by DEFINE-AGENT-GROUP.")

(defun %define-agent-group-clause-plist (args)
  (cond
    ((null args) nil)
    ((and (= (length args) 1)
          (%proper-list-p (first args)))
     (copy-list (first args)))
    ((and args
          (every (lambda (item)
                   (and (%proper-list-p item)
                        (evenp (length item))
                        (keywordp (first item))))
                 args))
     (apply #'append (mapcar #'copy-list args)))
    ((and (evenp (length args)) (keywordp (first args)))
     (copy-list args))
    (t (%agent-group-invalid
        (format nil "Agent group DSL clause requires a property list, got ~S." args)))))

(defun %define-agent-group-definition (name clauses)
  (unless (and name (symbolp name))
    (%agent-group-invalid
     (format nil "DEFINE-AGENT-GROUP requires a symbol name, got ~S." name)))
  (let ((definition (list :id name
                          :name (string-downcase (symbol-name name))))
        (seen '()))
    (dolist (clause clauses)
      (unless (and (%proper-list-p clause) (keywordp (first clause)))
        (%agent-group-invalid
         (format nil "DEFINE-AGENT-GROUP clause must start with a keyword, got ~S."
                 clause)))
      (let ((key (first clause))
            (args (rest clause)))
        (unless (member key +define-agent-group-clause-keys+ :test #'eq)
          (%agent-group-invalid
           (format nil "Unknown DEFINE-AGENT-GROUP clause ~S." key)))
        (when (member key seen :test #'eq)
          (%agent-group-invalid
           (format nil "Duplicate DEFINE-AGENT-GROUP clause ~S." key)))
        (push key seen)
        (cond
          ((member key '(:version :description))
           (unless (and (= (length args) 1) (stringp (first args)))
             (%agent-group-invalid
              (format nil "DEFINE-AGENT-GROUP clause ~S requires one string argument." key)))
           (setf definition (append definition (list key (first args)))))
          ((eq key :type)
           (unless (and (= (length args) 1) (symbolp (first args)))
             (%agent-group-invalid
              "DEFINE-AGENT-GROUP :TYPE requires one symbol argument."))
           (setf definition (append definition (list key (first args)))))
          ((eq key :coordination)
           (unless (and (= (length args) 1)
                        (or (symbolp (first args)) (%plist-p (first args))))
             (%agent-group-invalid
              "DEFINE-AGENT-GROUP :COORDINATION requires a strategy kind or plist."))
           (setf definition (append definition (list key (first args)))))
          ((eq key :coordinator)
           (unless (and (= (length args) 1)
                        (%validate-agent-group-id
                         (first args) "DEFINE-AGENT-GROUP coordinator"))
             (%agent-group-invalid "DEFINE-AGENT-GROUP :COORDINATOR requires one agent id."))
           (setf definition (append definition (list key (first args)))))
          ((eq key :members)
           (let ((members (if (and (= (length args) 1)
                                   (%proper-list-p (first args)))
                              (first args)
                              args)))
             (unless (and members (%proper-list-p members))
               (%agent-group-invalid
                "DEFINE-AGENT-GROUP :MEMBERS requires agent ids or member plists."))
             (setf definition (append definition (list key (copy-list members))))))
          ((eq key :aggregation)
           (let ((value (cond
                          ((and (= (length args) 1) (symbolp (first args)))
                           (first args))
                          (t (%define-agent-group-clause-plist args)))))
             (unless (or (symbolp value) (%plist-p value))
               (%agent-group-invalid
                "DEFINE-AGENT-GROUP :AGGREGATION requires a policy symbol or plist."))
             (setf definition (append definition (list key value)))))
          ((member key '(:policy :metadata))
           (let ((value (%define-agent-group-clause-plist args)))
             (%validate-metadata value
                                 (lambda (reason) (%agent-group-invalid reason)))
             (setf definition (append definition (list key value))))))))
    definition))

(defmacro define-agent-group (name &body clauses)
  "Declaratively define an RFC-0011 agent-group configuration plist.

Macro expansion validates clauses and yields a quoted declarative plist without
creating groups, starting agents, registering services, or executing tasks."
  (list 'quote (%define-agent-group-definition name clauses)))
