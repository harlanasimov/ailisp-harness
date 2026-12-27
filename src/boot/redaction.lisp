(in-package #:ailh-boot)


(defun %bootstrap-merge-plists (base overlay)
  (let ((result (copy-list base)))
    (loop for (key value) on overlay by #'cddr
          do (let* ((existing (when (loop for tail on result by #'cddr
                                          thereis (eq (car tail) key))
                               (getf result key)))
                    (merged
                      (if (and existing value
                               (config-proper-plist-p existing)
                               (config-proper-plist-p value))
                          (%bootstrap-merge-plists existing value)
                          (copy-tree value))))
               (setf result (config-plist-set result key merged))))
    result))

(defparameter +bootstrap-secret-value-placeholder+ "[REDACTED]"
  "Replacement text used when redacting secrets from profile and diagnostic dumps.")

(defun %bootstrap-proper-list-p (value)
  (and (listp value)
       (handler-case (not (null (list-length value)))
         (error () nil))))

(defun %bootstrap-schema-secret-keys ()
  (let ((registry (default-config-schema-registry))
        (keys '()))
    (dolist (domain (config-schema-domain-names registry)
                     (remove-duplicates keys :test #'eq))
      (handler-case
          (dolist (field (config-schema-domain-plists registry domain))
            (when (getf field :secret-p)
              (push (getf field :key) keys)))
        (error () nil)))))

(defun %bootstrap-secret-key-p (key secret-keys)
  (or (member key secret-keys :test #'eq)
      (let ((name (and (symbolp key) (symbol-name key))))
        (and name
             (not (some (lambda (suffix)
                          (uiop:string-suffix-p name suffix))
                        '("-ENV" "-NAME" "-REF" "-REFERENCE" "-PATH"
                          "-DIR" "-DIRECTORY")))
             (or (member name '("TOKEN" "SECRET" "PASSWORD" "PASSWD" "API-KEY"
                                "AUTH-TOKEN" "ACCESS-TOKEN" "REFRESH-TOKEN"
                                "CLIENT-SECRET" "BEARER-TOKEN" "PRIVATE-KEY")
                         :test #'string=)
                 (some (lambda (suffix)
                         (uiop:string-suffix-p name suffix))
                       '("-TOKEN" "-SECRET" "-PASSWORD" "-PASSWD"
                         "-API-KEY")))))))

(defun bootstrap-redact-profile-values (value)
  "Return a detached copy of VALUE with secrets replaced for safe dumps.

Redacts configuration fields marked secret by the shared schema (for example
:AUTH-TOKEN), secret-like keys such as :TOKEN/:SECRET/:PASSWORD/:API-KEY
(without touching credential environment or path references), and literal
values in :HEADERS and :ENVIRONMENT collections. Keys and collection entry
names are preserved for diagnostics; matching values become \"[REDACTED]\"."
  (let ((secret-keys (%bootstrap-schema-secret-keys))
        (placeholder +bootstrap-secret-value-placeholder+))
    (labels
        ((proper-list-p (node)
           (%bootstrap-proper-list-p node))
         (alist-p (node)
           (and (proper-list-p node)
                (every (lambda (entry)
                         (and (consp entry)
                              (not (proper-list-p (cdr entry)))))
                       node)))
         (plist-p (node)
           (and (proper-list-p node)
                (evenp (length node))
                (loop for (key nil) on node by #'cddr
                      always (keywordp key))))
         (redact-value (val)
           (if (null val) nil placeholder))
         (redact-collection (node)
           (cond
             ((null node) nil)
             ((alist-p node)
              (mapcar (lambda (entry)
                        (cons (copy-tree (car entry))
                              (redact-value (cdr entry))))
                      node))
             ((and (proper-list-p node)
                   (every (lambda (entry)
                            (and (proper-list-p entry)
                                 (evenp (length entry))
                                 (keywordp (first entry))))
                          node))
              (mapcar
               (lambda (entry)
                 (let ((result '()))
                   (loop for (key val) on entry by #'cddr
                         do (setf result
                                  (append result
                                          (list key
                                                (if (member key '(:name :key :header :variable)
                                                            :test #'eq)
                                                    (redact val)
                                                    (redact-value val))))))
                   result))
               node))
             ((proper-list-p node)
              (mapcar (lambda (entry)
                        (if (or (stringp entry) (numberp entry)
                                (characterp entry))
                            placeholder
                            (redact entry)))
                      node))
             (t placeholder)))
         (redact (node)
           (cond
             ((or (null node) (eq node t) (keywordp node)
                  (numberp node) (characterp node) (stringp node))
              (copy-tree node))
             ((or (symbolp node) (pathnamep node)) node)
             ((consp node)
              (cond
                ((alist-p node)
                 (mapcar (lambda (entry)
                           (cons (copy-tree (car entry))
                                 (if (%bootstrap-secret-key-p
                                      (car entry) secret-keys)
                                     (redact-value (cdr entry))
                                     (redact (cdr entry)))))
                         node))
                ((plist-p node)
                 (let ((result '()))
                   (loop for (key val) on node by #'cddr
                         do (let ((redacted
                                    (cond
                                      ((%bootstrap-secret-key-p
                                        key secret-keys)
                                       (redact-value val))
                                      ((member key '(:headers :environment)
                                               :test #'eq)
                                       (redact-collection val))
                                      (t (redact val)))))
                              (setf result
                                    (append result (list key redacted)))))
                   result))
                ((proper-list-p node) (mapcar #'redact node))
                (t placeholder)))
             (t node))))
      (redact value))))
