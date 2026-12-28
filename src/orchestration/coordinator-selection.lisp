(in-package #:ailh-orchestration)

;;; Coordinator agent descriptor selection and security/budget authorization

(defun %coordinator-descriptor-load (coordinator agent-id)
  (coordination-budget-feedback-agent-load
   (coordinator-budget-feedback coordinator) agent-id))

(defun %coordinator-descriptor-exhausted-p (coordinator agent-id)
  (coordination-budget-feedback-exhausted-p
   (coordinator-budget-feedback coordinator) agent-id))

(defun %coordinator-authorize-descriptor (coordinator task descriptor)
  (authorize-agent-selection
   (agent-descriptor-id descriptor) task
   :security-manager (coordinator-security-manager coordinator)
   :principal (coordinator-principal coordinator)
   :context (list :coordinator-id (coordinator-id coordinator)
                  :tenant-id (coordinator-tenant-id coordinator))))

(defun %coordinator-select-descriptor (coordinator task agent-id
                                                  required-capabilities)
  (%selection-assert-budget-available
   (list :budget (coordinator-budget coordinator)))
  (let ((registry (coordinator-agent-registry coordinator)))
    (if agent-id
        (let ((descriptor (or (find-agent-descriptor registry agent-id)
                              (error 'unknown-agent-descriptor :id agent-id))))
          (when (%coordinator-descriptor-exhausted-p coordinator agent-id)
            (error 'agent-selection-denied
                   :reason (format nil "Descriptor ~S exhausted execution budget feedback."
                                   agent-id)
                   :agent-id agent-id
                   :task-id (task-id task)
                   :denied-agent-ids (list agent-id)))
          (%coordinator-authorize-descriptor coordinator task descriptor)
          descriptor)
        (let ((candidates
                (discover-agent-descriptors
                 registry
                 :capabilities required-capabilities
                 :task-type (getf (task-metadata task) :task-type))))
          (unless candidates
            (error 'unknown-agent-descriptor
                   :id (or required-capabilities :auto)))
          (let ((allowed '())
                (denied '())
                (denied-decision nil)
                (exhausted '()))
            (dolist (descriptor candidates)
              (let ((descriptor-id (agent-descriptor-id descriptor)))
                (cond
                  ((%coordinator-descriptor-exhausted-p coordinator descriptor-id)
                   (setf exhausted (append exhausted (list descriptor-id))))
                  (t
                   (handler-case
                       (progn
                         (%coordinator-authorize-descriptor coordinator task descriptor)
                         (setf allowed (append allowed (list descriptor))))
                     (agent-selection-denied (condition)
                       (setf denied (append denied (list descriptor-id)))
                       (unless denied-decision
                         (setf denied-decision
                               (agent-selection-denied-decision condition)))))))))
            (unless allowed
              (cond
                (denied
                 (error 'agent-selection-denied
                        :reason (or (and denied-decision
                                         (policy-decision-reason denied-decision))
                                    "Security policy denied all candidate agent descriptors.")
                        :task-id (task-id task)
                        :decision denied-decision
                        :denied-agent-ids (append denied exhausted)))
                (exhausted
                 (error 'agent-selection-denied
                        :reason "All candidate agents exhausted execution budget feedback."
                        :task-id (task-id task)
                        :denied-agent-ids exhausted))
                (t
                 (error 'unknown-agent-descriptor
                        :id (or required-capabilities :auto)))))
            (let ((best (first allowed))
                  (best-load (%coordinator-descriptor-load
                              coordinator (agent-descriptor-id (first allowed)))))
              (dolist (descriptor (rest allowed))
                (let ((load (%coordinator-descriptor-load
                             coordinator (agent-descriptor-id descriptor))))
                  (when (< load best-load)
                    (setf best descriptor best-load load))))
              best))))))
