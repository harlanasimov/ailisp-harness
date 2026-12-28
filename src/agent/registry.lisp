(in-package #:ailh-agent-runtime)

(defclass agent-registry ()
  ((definitions :initform (make-hash-table :test #'equal)
                :reader %registry-definitions)
   (definition-order :initform '()
                     :accessor %registry-definition-order)
   (definition-index :initform (make-hash-table :test #'equal)
                     :reader %registry-definition-index)
   (event-kernel :initarg :event-kernel :initform nil
                 :accessor agent-registry-event-kernel)
   (event-context :initarg :event-context :initform nil
                  :accessor agent-registry-event-context)
   (lock :initform (make-lock :name "agent-registry")
         :reader %registry-lock))
  (:documentation "Thread-safe registry of immutable agent definitions."))

(defun make-agent-registry (&key definitions event-kernel event-context)
  "Create an AGENT-REGISTRY, optionally seeded with DEFINITIONS."
  (let ((registry (make-instance 'agent-registry
                                 :event-kernel event-kernel
                                 :event-context event-context)))
    (dolist (definition definitions registry)
      (register-agent-definition registry definition))
    registry))

(defun %registry-emit-event (registry type data &key correlation-id causation-id)
  (let* ((context (agent-registry-event-context registry))
         (kernel (or (agent-registry-event-kernel registry)
                     (and context (context-kernel context))
                     (current-kernel))))
    (when kernel
      (handler-case
          (kernel-emit-event kernel type
                             :data data
                             :source :agent-registry
                             :correlation-id correlation-id
                             :causation-id causation-id)
        (error () nil)))))

(defun %definition-key (id version)
  (list id version))

(defun %definition-key-by-id (id)
  (list id nil))

(defgeneric register-agent-definition (registry definition)
  (:documentation "Register DEFINITION in REGISTRY and return it."))

(defmethod register-agent-definition ((registry agent-registry) definition)
  (check-type registry agent-registry)
  (check-type definition agent-definition)
  (with-lock ((%registry-lock registry))
    (let* ((id (agent-definition-id definition))
           (version (agent-definition-version definition))
           (key (%definition-key id version))
           (existing (gethash key (%registry-definitions registry))))
      (when existing
        (if (string= (agent-definition-content-hash existing)
                     (agent-definition-content-hash definition))
            (return-from register-agent-definition existing)
            (error 'agent-definition-version-conflict
                   :id id :version version)))
      (setf (gethash key (%registry-definitions registry)) definition)
      (setf (%registry-definition-order registry)
            (append (%registry-definition-order registry) (list key)))
      (let ((versions (gethash id (%registry-definition-index registry))))
        (unless (member version versions :test #'string=)
          (setf (gethash id (%registry-definition-index registry))
                (append versions (list version)))))
      (unless existing
        (%registry-emit-event registry :agent/definition-registered
                              (list :agent-id id
                                    :definition-id id
                                    :version version
                                    :snapshot-id (agent-definition-snapshot-id definition))
                              :correlation-id (format nil "~A:~A" id version)))
      definition)))

(defgeneric unregister-agent-definition (registry id &key version)
  (:documentation "Remove definition ID (and optionally VERSION) from REGISTRY."))

(defmethod unregister-agent-definition ((registry agent-registry) id &key version)
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (let ((removed '()))
      (dolist (key (copy-list (%registry-definition-order registry)))
        (when (and (equal (first key) id)
                   (or (null version) (string= (second key) version)))
          (remhash key (%registry-definitions registry))
          (setf (%registry-definition-order registry)
                (remove key (%registry-definition-order registry) :test #'equal))
          (push (second key) removed)))
      (when removed
        (let ((versions (remove-if (lambda (item) (member item removed :test #'string=))
                                   (gethash id (%registry-definition-index registry)))))
          (if versions
              (setf (gethash id (%registry-definition-index registry)) versions)
              (remhash id (%registry-definition-index registry)))))
      (nreverse removed))))

(defun %latest-definition-version (versions)
  (when versions
    (reduce (lambda (left right)
              (if (>= (compare-versions left right) 0) left right))
            versions)))

(defgeneric find-agent-definition (registry id &key version)
  (:documentation "Find definition ID (optionally VERSION) in REGISTRY."))

(defmethod find-agent-definition ((registry agent-registry) id &key version)
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (let* ((effective-version
             (or version
                 (%latest-definition-version
                  (gethash id (%registry-definition-index registry))))))
      (when effective-version
        (gethash (%definition-key id effective-version)
                 (%registry-definitions registry))))))

(defun list-agent-definitions (registry &key id context)
  "Return registered definitions in registration order, optionally filtered by ID."
  (declare (ignore context))
  (check-type registry agent-registry)
  (with-lock ((%registry-lock registry))
    (loop for key in (%registry-definition-order registry)
          for definition = (gethash key (%registry-definitions registry))
          when (and definition (or (null id) (equal id (first key))))
            collect definition)))

(defgeneric discover-agents (registry &key capabilities task-type availability)
  (:documentation "Discover definitions matching capabilities, task type, and availability."))

(defmethod discover-agents ((registry agent-registry)
                            &key capabilities task-type availability)
  (declare (ignore availability))
  (let* ((definitions (list-agent-definitions registry))
         (ids (remove-duplicates
               (mapcar #'agent-definition-id definitions)
               :test #'equal)))
    (remove-if-not
     (lambda (definition)
       (and (or (null capabilities)
                (every (lambda (capability)
                         (member capability
                                 (agent-definition-capabilities definition)
                                 :test #'equal))
                       capabilities))
            (or (null task-type)
                (member task-type
                        (agent-definition-supported-tasks definition)
                        :test #'equal))))
     (loop for id in ids
           for definition = (find-agent-definition registry id)
           when definition collect definition))))
