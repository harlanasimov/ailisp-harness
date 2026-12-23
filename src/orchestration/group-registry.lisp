(in-package #:ailh-orchestration)

;;; RFC-0005 agent group registry

;;; Agent group registry

(defclass agent-group-registry ()
  ((groups :initform (make-hash-table :test #'equal)
           :reader %agent-group-registry-table)
   (order :initform '() :accessor %agent-group-registry-order)
   (lock :initform (make-lock :name "agent-group-registry")
         :reader %agent-group-registry-lock))
  (:documentation "Thread-safe registry of RFC-0005 agent groups."))

(defun make-agent-group-registry (&key groups)
  "Create an AGENT-GROUP-REGISTRY seeded with GROUPS."
  (let ((registry (make-instance 'agent-group-registry)))
    (dolist (group groups registry)
      (register-agent-group registry group))))

(defun register-agent-group (registry group)
  "Register GROUP in REGISTRY; return GROUP."
  (check-type registry agent-group-registry)
  (check-type group agent-group)
  (let ((id (agent-group-id group)))
    (with-lock ((%agent-group-registry-lock registry))
      (when (nth-value 1 (gethash id (%agent-group-registry-table registry)))
        (error 'duplicate-agent-group :group-id id))
      (setf (gethash id (%agent-group-registry-table registry)) group)
      (setf (%agent-group-registry-order registry)
            (append (%agent-group-registry-order registry) (list id))))
    group))

(defun find-agent-group (registry id)
  "Return the group registered under ID, or NIL."
  (check-type registry agent-group-registry)
  (%validate-agent-group-id id "Agent group id")
  (with-lock ((%agent-group-registry-lock registry))
    (gethash id (%agent-group-registry-table registry))))

(defun agent-group-registry-groups (registry)
  "Return registered groups in registration order."
  (check-type registry agent-group-registry)
  (with-lock ((%agent-group-registry-lock registry))
    (mapcar (lambda (id) (gethash id (%agent-group-registry-table registry)))
            (%agent-group-registry-order registry))))

(defun agent-group-registry-ids (registry)
  "Return registered group ids in registration order."
  (check-type registry agent-group-registry)
  (with-lock ((%agent-group-registry-lock registry))
    (copy-list (%agent-group-registry-order registry))))

(defun unregister-agent-group (registry id)
  "Remove and return group ID from REGISTRY, or NIL when absent."
  (check-type registry agent-group-registry)
  (%validate-agent-group-id id "Agent group id")
  (with-lock ((%agent-group-registry-lock registry))
    (let ((group (gethash id (%agent-group-registry-table registry))))
      (when group
        (remhash id (%agent-group-registry-table registry))
        (setf (%agent-group-registry-order registry)
              (remove id (%agent-group-registry-order registry) :test #'equal)))
      group)))

(defun %agent-group-definition-arguments (definition)
  (unless (%plist-p definition)
    (%agent-group-invalid
     (format nil "Agent group definition must be a plist, got ~S." definition)))
  (let ((arguments '()))
    (dolist (key '(:id :name :type :members :coordinator :strategy
                   :coordination-strategy :policy :metadata :target :log :handle))
      (when (%plist-has-key-p definition key)
        (setf arguments (append arguments (list key (getf definition key))))))
    arguments))

(defun create-agent-group (runtime-or-definition &optional definition)
  "Create and optionally register an AGENT-GROUP from a plist definition.

RUNTIME-OR-DEFINITION may be a group registry, session log/handle, NIL, or the
definition plist itself when called with one argument."
  (let* ((runtime (if definition runtime-or-definition nil))
         (def (if definition definition runtime-or-definition)))
    (unless (%plist-p def)
      (%agent-group-invalid
       (format nil "Agent group definition must be a plist, got ~S." def)))
    (let ((arguments (%agent-group-definition-arguments def)))
      (unless (or (null runtime)
                  (typep runtime 'session-log)
                  (typep runtime 'session-handle)
                  (typep runtime 'agent-group-registry))
        (%agent-group-invalid
         (format nil "Agent group runtime must be a registry, session log/handle, or NIL, got ~S."
                 runtime)))
      (when (and runtime
                 (or (typep runtime 'session-log)
                     (typep runtime 'session-handle))
                 (not (or (%plist-has-key-p arguments :target)
                          (%plist-has-key-p arguments :log)
                          (%plist-has-key-p arguments :handle))))
        (setf arguments (append arguments (list :target runtime))))
      (let ((group (apply #'make-agent-group arguments)))
        (if (typep runtime 'agent-group-registry)
            (register-agent-group runtime group)
            group)))))
