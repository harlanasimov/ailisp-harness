(in-package #:ailh-dsl)

;;; Definition dependency resolution and graph validation

(defun %version-constraint-satisfied-p (version constraint)
  (cond
    ((null constraint) t)
    ((stringp constraint)
     (let ((trimmed (string-trim '(#\Space #\Tab) constraint)))
       (cond
         ((uiop:string-prefix-p ">=" trimmed)
          (>= (compare-versions version (subseq trimmed 2)) 0))
         ((uiop:string-prefix-p "<=" trimmed)
          (<= (compare-versions version (subseq trimmed 2)) 0))
         ((uiop:string-prefix-p ">" trimmed)
          (> (compare-versions version (subseq trimmed 1)) 0))
         ((uiop:string-prefix-p "<" trimmed)
          (< (compare-versions version (subseq trimmed 1)) 0))
         ((uiop:string-prefix-p "^" trimmed)
          (let ((target (subseq trimmed 1)))
            (and (>= (compare-versions version target) 0)
                 (string= (first (uiop:split-string version :separator "."))
                          (first (uiop:split-string target :separator "."))))))
         ((uiop:string-prefix-p "~" trimmed)
          (let* ((target (subseq trimmed 1))
                 (version-parts (uiop:split-string version :separator "."))
                 (target-parts (uiop:split-string target :separator ".")))
            (and (>= (compare-versions version target) 0)
                 (string= (first version-parts) (first target-parts))
                 (string= (second version-parts) (second target-parts)))))
         ((uiop:string-prefix-p "=" trimmed)
          (= (compare-versions version (subseq trimmed 1)) 0))
         (t (= (compare-versions version trimmed) 0)))))
    (t nil)))

(defun %descriptor-matches-kind-p (requested actual)
  (or (eq requested actual)
      (and (eq requested :memory) (%memory-kind-p actual))
      (eq requested :definition)))

(defun %descriptor-matches-id-p (descriptor id)
  (%id-equal-p (definition-descriptor-id descriptor) id))

(defun %matching-descriptors (registry kind id &key version)
  (let ((matches '()))
    (dolist (descriptor (definition-registry-list (%dsl-registry-descriptors registry))
                         (nreverse matches))
      (when (and (%descriptor-matches-kind-p kind (definition-descriptor-kind descriptor))
                 (%descriptor-matches-id-p descriptor id)
                 (or (null version)
                     (string= version (definition-descriptor-version descriptor))))
        (push descriptor matches)))))

(defun %latest-descriptor (descriptors)
  (when descriptors
    (reduce (lambda (left right)
              (if (>= (compare-versions (definition-descriptor-version left)
                                        (definition-descriptor-version right))
                      0)
                  left
                  right))
            descriptors)))

(defun %select-descriptor (descriptors)
  (let ((active (find-if (lambda (descriptor)
                           (eq :active (definition-descriptor-status descriptor)))
                         descriptors)))
    (or active (%latest-descriptor descriptors))))

(defun %lookup-definition-descriptor (registry kind id &key version)
  (let* ((matches (%matching-descriptors registry kind id :version version))
         (selected (%select-descriptor matches)))
    (and selected
         (definition-descriptor-kind selected)
         selected)))

(defun %resolve-registry-definition (registry kind id &optional version)
  (let* ((lookup-kind (or kind :definition))
         (descriptor (%lookup-definition-descriptor registry lookup-kind id
                                                    :version version)))
    (unless descriptor
      (error 'definition-not-found
             :kind kind
             :id id
             :version version))
    (definition-from-descriptor descriptor)))

(defun %validate-dependency-version (descriptor dependency form)
  (let ((constraint (getf dependency :version))
        (actual (definition-descriptor-version descriptor)))
    (unless (%version-constraint-satisfied-p actual constraint)
      (error 'definition-incompatible
             :form form
             :kind (definition-descriptor-kind descriptor)
             :id (definition-descriptor-id descriptor)
             :reason (format nil "Version ~A does not satisfy constraint ~A."
                             actual constraint)))))

(defun %resolve-dependency-list (registry definition form)
  (let ((resolved '())
        (visited (make-hash-table :test #'equal)))
    (labels ((visit (current path)
               (dolist (dependency (definition-dependencies current))
                 (let ((kind (getf dependency :kind))
                       (id (getf dependency :id))
                       (optional (getf dependency :optional)))
                   (unless (member kind '(:service :system :plugin-host) :test #'eq)
                     (let* ((descriptor (%lookup-definition-descriptor registry kind id))
                            (key (and descriptor
                                      (list (definition-descriptor-kind descriptor)
                                            (definition-descriptor-id descriptor)))))
                       (cond
                         ((null descriptor)
                          (unless optional
                            (error 'definition-dependency-missing
                                   :form form
                                   :kind kind
                                   :id id)))
                         (t
                          (when (member key path :test #'equal)
                            (error 'definition-dependency-cycle
                                   :form form
                                   :cycle (append (reverse path) (list key))))
                          (%validate-dependency-version descriptor dependency form)
                          (unless (gethash key visited)
                            (setf (gethash key visited) t)
                            (visit (definition-from-descriptor descriptor)
                                   (cons key path))
                            (push descriptor resolved))))))))))
      (visit definition (list (list (definition-kind definition)
                                    (definition-id definition))))
      (nreverse resolved))))

(defun resolve-definition-dependencies (registry definition)
  "Return registered definitions in dependency-first order for DEFINITION.

Signals DEFINITION-DEPENDENCY-MISSING, DEFINITION-DEPENDENCY-CYCLE, or
DEFINITION-INCOMPATIBLE when required dependencies are unavailable, cyclic,
or violate version constraints."
  (check-type registry dsl-registry)
  (check-type definition definition)
  (mapcar #'definition-from-descriptor
          (%resolve-dependency-list registry definition
                                    (list (definition-kind definition)
                                          (definition-id definition)))))

(defun validate-definition-dependencies (registry definition)
  "Validate DEFINITION's dependencies and return a structured report plist."
  (check-type registry dsl-registry)
  (check-type definition definition)
  (handler-case
      (let ((resolved (resolve-definition-dependencies registry definition)))
        (list :valid-p t
              :definition-id (definition-id definition)
              :definition-kind (definition-kind definition)
              :dependencies resolved
              :errors nil))
    (definition-dependency-missing (condition)
      (list :valid-p nil
            :definition-id (definition-id definition)
            :definition-kind (definition-kind definition)
            :dependencies nil
            :errors (list (list :kind :missing
                                :dependency-kind (definition-dependency-missing-kind condition)
                                :dependency-id (definition-dependency-missing-id condition)
                                :reason (princ-to-string condition)))))
    (definition-dependency-cycle (condition)
      (list :valid-p nil
            :definition-id (definition-id definition)
            :definition-kind (definition-kind definition)
            :dependencies nil
            :errors (list (list :kind :cycle
                                :cycle (definition-dependency-cycle-cycle condition)
                                :reason (princ-to-string condition)))))
    (definition-incompatible (condition)
      (list :valid-p nil
            :definition-id (definition-id definition)
            :definition-kind (definition-kind definition)
            :dependencies nil
            :errors (list (list :kind :incompatible
                                :dependency-kind (definition-incompatible-kind condition)
                                :dependency-id (definition-incompatible-id condition)
                                :reason (princ-to-string condition)))))
    (dsl-error (condition)
      (list :valid-p nil
            :definition-id (definition-id definition)
            :definition-kind (definition-kind definition)
            :dependencies nil
            :errors (list (list :kind :error :reason (princ-to-string condition)))))))

(defun %definition-node-key (definition)
  (list (definition-kind definition) (definition-id definition)))

(defun %definition-node-label (definition)
  (format nil "~S/~S"
          (definition-kind definition)
          (definition-id definition)))

(defun %graph-latest-definitions (registry)
  (let ((by-key (make-hash-table :test #'equal))
        (order '()))
    (dolist (descriptor (definition-registry-list (%dsl-registry-descriptors registry)))
      (let ((key (list (definition-descriptor-kind descriptor)
                       (definition-descriptor-id descriptor))))
        (unless (gethash key by-key)
          (push key order))
        (setf (gethash key by-key)
              (let ((existing (gethash key by-key)))
                (cond
                  ((null existing) descriptor)
                  ((eq :active (definition-descriptor-status descriptor)) descriptor)
                  ((eq :active (definition-descriptor-status existing)) existing)
                  ((>= (compare-versions (definition-descriptor-version descriptor)
                                        (definition-descriptor-version existing))
                       0)
                   descriptor)
                  (t existing))))))
    (mapcar (lambda (key) (definition-from-descriptor (gethash key by-key)))
            (nreverse order))))

(defun %dependency-graph-cycles (node-keys edges)
  (let ((cycles '()))
    (labels ((visit (key path)
               (cond
                 ((member key path :test #'equal)
                  (let ((tail (member key path :test #'equal)))
                    (push (reverse (cons key tail)) cycles)))
                 ((not (member key node-keys :test #'equal)) nil)
                 (t
                  (dolist (dependency (gethash key edges))
                    (visit dependency (cons key path)))))))
      (dolist (key node-keys)
        (visit key nil)))
    (remove-duplicates cycles :test #'equal)))

(defun definition-dependency-graph (registry)
  "Return the registry's definition dependency graph with missing nodes and cycles."
  (check-type registry dsl-registry)
  (let* ((definitions (%graph-latest-definitions registry))
         (node-keys (mapcar #'%definition-node-key definitions))
         (edges (make-hash-table :test #'equal))
         (missing '())
         (graph-edges '()))
    (dolist (definition definitions)
      (let* ((from-key (%definition-node-key definition))
             (from-label (%definition-node-label definition))
             (dependencies '()))
        (dolist (dependency (definition-dependencies definition))
          (unless (member (getf dependency :kind) '(:service :system :plugin-host) :test #'eq)
            (let ((descriptor (%lookup-definition-descriptor
                               registry (getf dependency :kind) (getf dependency :id))))
              (if descriptor
                  (let* ((to-definition (definition-from-descriptor descriptor))
                         (to-key (%definition-node-key to-definition)))
                    (pushnew to-key dependencies :test #'equal)
                    (push (list :from from-label
                                :to (%definition-node-label to-definition))
                          graph-edges))
                  (unless (getf dependency :optional)
                    (push (list :from from-label
                                :dependency-kind (getf dependency :kind)
                                :dependency-id (getf dependency :id))
                          missing))))))
        (setf (gethash from-key edges) (nreverse dependencies))))
    (list :nodes (mapcar #'%definition-node-label definitions)
          :edges (nreverse graph-edges)
          :missing (nreverse missing)
          :cycles (%dependency-graph-cycles node-keys edges))))
