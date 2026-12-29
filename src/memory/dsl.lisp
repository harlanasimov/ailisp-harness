(in-package #:ailh-memory)

(defun %memory-dsl-validate-name (name form)
  (unless (and (symbolp name) name (not (keywordp name)))
    (error "~A requires a non-keyword symbol name, got ~S." form name))
  name)

(defun %memory-dsl-validate-clauses (clauses allowed form)
  (unless (%proper-list-p clauses)
    (error "~A clauses must be a proper list." form))
  (dolist (clause clauses)
    (unless (and (%proper-list-p clause)
                 (keywordp (first clause))
                 (rest clause))
      (error "~A clause must be a non-empty list starting with a keyword, got ~S."
             form clause))
    (let ((key (first clause)))
      (unless (member key allowed :test #'eq)
        (error "~A does not support clause ~S; allowed clauses: ~{~S~^, ~}."
               form key allowed))
      (unless (%safe-value-p (rest clause))
        (error "~A clause ~S contains unsupported data." form key))))
  clauses)

(defun %memory-dsl-clauses-to-plist (name kind clauses &key allow-repeated-p)
  (let ((plist (list :id name :definition-kind kind)))
    (if allow-repeated-p
        (progn
          (setf (getf plist :rules)
                (mapcar (lambda (clause)
                          (cons :rule (copy-list clause)))
                        clauses))
          (setf (getf plist :allow)
                (mapcar #'copy-list
                        (remove-if-not (lambda (clause)
                                         (eq (first clause) :allow))
                                       clauses))
                (getf plist :deny)
                (mapcar #'copy-list
                        (remove-if-not (lambda (clause)
                                         (eq (first clause) :deny))
                                       clauses))))
        (dolist (clause clauses)
          (let ((key (first clause))
                (value (if (= (length (rest clause)) 1)
                           (second clause)
                           (copy-list (rest clause)))))
            (setf (getf plist key) value))))
    plist))

(defmacro define-memory-scope (name &body clauses)
  "Declaratively define an RFC-0013 memory scope configuration plist."
  (%memory-dsl-validate-name name 'define-memory-scope)
  (%memory-dsl-validate-clauses
   clauses
   '(:type :scope-type :owner :owner-id :sharing-policy :retention
     :retention-policy :description :tenant-id :parent-scope-id
     :access-policy :metadata)
   'define-memory-scope)
  (list 'quote (%memory-dsl-clauses-to-plist
                name :memory-scope clauses)))

(defmacro define-memory-policy (name &body clauses)
  "Declaratively define an RFC-0013 memory policy plist.

The DSL is declarative only; authorization remains enforced by the memory
service and optional Security Manager."
  (%memory-dsl-validate-name name 'define-memory-policy)
  (%memory-dsl-validate-clauses
   clauses
   '(:allow :deny :description :priority :enabled :metadata)
   'define-memory-policy)
  (list 'quote (%memory-dsl-clauses-to-plist
                name :memory-policy clauses :allow-repeated-p t)))

(defmacro define-memory-processor (name &body clauses)
  "Declaratively define an RFC-0013 memory processor configuration plist."
  (%memory-dsl-validate-name name 'define-memory-processor)
  (%memory-dsl-validate-clauses
   clauses
   '(:input :output :strategy :verification :preserve-provenance :extractor
     :description :max-items :metadata)
   'define-memory-processor)
  (list 'quote (%memory-dsl-clauses-to-plist
                name :memory-processor clauses)))

(defmacro define-memory-retrieval (name &body clauses)
  "Declaratively define an RFC-0013 memory retrieval configuration plist."
  (%memory-dsl-validate-name name 'define-memory-retrieval)
  (%memory-dsl-validate-clauses
   clauses
   '(:mode :memory-types :scope :max-results :token-budget :rerank
     :respect-acl :temporal-filter :filters :description :metadata)
   'define-memory-retrieval)
  (list 'quote (%memory-dsl-clauses-to-plist
                name :memory-retrieval clauses)))

(defmacro define-memory-consolidation (name &body clauses)
  "Declaratively define an RFC-0013 memory consolidation configuration plist."
  (%memory-dsl-validate-name name 'define-memory-consolidation)
  (%memory-dsl-validate-clauses
   clauses
   '(:scope :memory-types :strategy :preserve-source :detect-conflicts
     :max-items :schedule :description :metadata)
   'define-memory-consolidation)
  (list 'quote (%memory-dsl-clauses-to-plist
                name :memory-consolidation clauses)))
