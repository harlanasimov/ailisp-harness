(in-package #:ailh-agent-runtime)

;;; RFC-0009 handoff/delegation orchestration over the RFC-0007 Run Manager

(defun %handoff-emit (manager transfer event-type payload context)
  (let* ((context (or context (run-manager-context manager)))
         (kernel (or (and context (context-kernel context))
                     (run-manager-event-kernel manager)
                     (current-kernel)))
         (full-payload (append (list :handoff-id (handoff-transfer-id transfer)
                                     :parent-run-id (handoff-transfer-parent-run-id transfer)
                                     :child-run-id (handoff-transfer-child-run-id transfer)
                                     :type (handoff-transfer-type transfer)
                                     :definition-id (handoff-transfer-definition-id transfer)
                                     :task-id (handoff-transfer-task-id transfer))
                               payload)))
    (let ((store (run-manager-event-store manager)))
      (when store
        (handler-case
            (append-event store
                          (make-persistent-event
                           :aggregate-type :handoff
                           :aggregate-id (handoff-transfer-id transfer)
                           :event-type event-type
                           :payload (copy-list full-payload)))
          (error () nil))))
    (when kernel
      (handler-case
          (kernel-emit-event kernel event-type
                             :data full-payload
                             :source :agent-handoff
                             :correlation-id (or (handoff-transfer-parent-run-id transfer)
                                                 (handoff-transfer-id transfer))
                             :causation-id (handoff-transfer-id transfer))
        (error () nil)))
    full-payload))

(defun %handoff-definition-exists-p (manager definition-id version context)
  (let* ((registry (or (run-manager-registry manager)
                       (%run-manager-resolve-service manager :agent-registry context))))
    (and registry
         (handler-case
             (progn
               (get-agent-definition registry definition-id
                                     :version version :context context)
               t)
           (error () nil)))))

(defun %handoff-definition-capabilities (manager definition-id version context)
  (let* ((registry (or (run-manager-registry manager)
                       (%run-manager-resolve-service manager :agent-registry context)))
         (definition (and registry
                          (handler-case
                              (get-agent-definition registry definition-id
                                                    :version version :context context)
                            (error () nil)))))
    (and definition (copy-list (agent-definition-capabilities definition)))))

(defun %handoff-parent-run (manager transfer)
  (let ((parent-id (handoff-transfer-parent-run-id transfer)))
    (and parent-id
         (handler-case (run-manager-get-run manager parent-id)
           (error () nil)))))

(defun %handoff-policy-value (manager transfer key default)
  (let* ((parent-run (%handoff-parent-run manager transfer))
         (snapshot (and parent-run (run-definition-snapshot parent-run)))
         (policy (and (listp snapshot) (getf snapshot :handoff-policy))))
    (or (and (listp policy) (getf policy key)) default)))

(defun handoff-validate (manager transfer &key context)
  "Validate TRANSFER policy, target, depth, cycle, budget, and capability bounds.

Transitions TRANSFER from :CREATED to :VALIDATED and emits
:AGENT/HANDOFF-REQUESTED. Signals typed handoff conditions on rejection."
  (check-type manager run-manager)
  (unless (typep transfer 'ailh-agent-protocol:handoff-transfer)
    (error 'invalid-handoff
           :reason (format nil "Expected a HANDOFF-TRANSFER, got ~S." transfer)))
  (unless (eq (handoff-transfer-state transfer) :created)
    (error 'invalid-handoff
           :handoff-id (handoff-transfer-id transfer)
           :reason "Only a :CREATED handoff transfer can be validated."))
  (let* ((parent-run (%handoff-parent-run manager transfer))
         (parent-def-id (and parent-run (run-definition-id parent-run)))
         (parent-version (and parent-run (run-definition-version parent-run)))
         (definition-id (handoff-transfer-definition-id transfer))
         (definition-version (handoff-transfer-definition-version transfer))
         (target-exists-p (%handoff-definition-exists-p manager definition-id
                                                        definition-version context))
         (target-caps (%handoff-definition-capabilities manager definition-id
                                                        definition-version context))
         (parent-caps (and parent-def-id
                           (%handoff-definition-capabilities manager parent-def-id
                                                             parent-version context)))
         (allowed-caps (handoff-transfer-allowed-capabilities transfer))
         (max-depth (%handoff-policy-value manager transfer :max-depth 4))
         (max-children (%handoff-policy-value manager transfer :max-children 16))
         (depth (or (handoff-transfer-depth transfer)
                    (and parent-run 1) 0)))
    (when (and max-depth (> depth max-depth))
      (error 'handoff-depth-exceeded
             :handoff-id (handoff-transfer-id transfer)
             :parent-run-id (handoff-transfer-parent-run-id transfer)
             :depth depth :max-depth max-depth
             :reason "Handoff delegation depth exceeded."))
    (when (and parent-run
               max-children
               (>= (length (run-child-run-ids parent-run)) max-children))
      (error 'handoff-error
             :handoff-id (handoff-transfer-id transfer)
             :parent-run-id (run-id parent-run)
             :reason "Handoff maximum child count exceeded."))
    ;; Cycle prevention across ancestor Runs/definitions.
    (let ((ancestor parent-run)
          (seen 0))
      (loop while (and ancestor (< seen 128))
            do (when (equal (run-definition-id ancestor) definition-id)
                 (error 'handoff-cycle-error
                        :handoff-id (handoff-transfer-id transfer)
                        :parent-run-id (handoff-transfer-parent-run-id transfer)
                        :reason "Handoff delegation would create a cycle."))
               (incf seen)
               (setf ancestor (and (run-parent-run-id ancestor)
                                   (handler-case
                                       (run-manager-get-run manager
                                                            (run-parent-run-id ancestor))
                                     (error () nil))))))
    ;; Capability restriction: the child cannot gain capabilities the parent lacks.
    (when (and parent-caps target-caps
               (not (every (lambda (capability)
                             (member capability parent-caps :test #'equal))
                           target-caps)))
      (error 'handoff-acceptance-denied
             :handoff-id (handoff-transfer-id transfer)
             :parent-run-id (handoff-transfer-parent-run-id transfer)
             :reason "Target agent capabilities exceed parent capabilities."))
    (when (and allowed-caps target-caps
               (not (every (lambda (capability)
                             (member capability allowed-caps :test #'equal))
                           target-caps)))
      (error 'handoff-acceptance-denied
             :handoff-id (handoff-transfer-id transfer)
             :parent-run-id (handoff-transfer-parent-run-id transfer)
             :reason "Target agent capabilities exceed allowed handoff capabilities."))
    (when (and allowed-caps parent-caps
               (not (every (lambda (capability)
                             (member capability parent-caps :test #'equal))
                           allowed-caps)))
      (error 'handoff-acceptance-denied
             :handoff-id (handoff-transfer-id transfer)
             :parent-run-id (handoff-transfer-parent-run-id transfer)
             :reason "Requested handoff capabilities exceed parent capabilities."))
    (unless target-exists-p
      (error 'handoff-acceptance-denied
             :handoff-id (handoff-transfer-id transfer)
             :parent-run-id (handoff-transfer-parent-run-id transfer)
             :reason "Target agent definition is not registered."))
    (transition-handoff-state transfer :validated :reason "validated")
    (%handoff-emit manager transfer :agent/handoff-requested
                   (list :state (handoff-transfer-state transfer)
                         :depth depth)
                   context)
    transfer))

(defun handoff-accept (manager transfer &key context)
  "Accept TRANSFER, create its child Run through MANAGER, and return TRANSFER.

Child Runs receive independent Context/Scope/capability/budget/deadline
boundaries and retain parent/task/correlation identities."
  (check-type manager run-manager)
  (when (eq (handoff-transfer-state transfer) :created)
    (handoff-validate manager transfer :context context))
  (unless (eq (handoff-transfer-state transfer) :validated)
    (error 'invalid-handoff
           :handoff-id (handoff-transfer-id transfer)
           :reason "Only a :VALIDATED handoff transfer can be accepted."))
  (let* ((parent-run (%handoff-parent-run manager transfer))
         (request (list :agent-id (handoff-transfer-definition-id transfer)
                        :version (handoff-transfer-definition-version transfer)
                        :parent-run-id (handoff-transfer-parent-run-id transfer)
                        :task-id (handoff-transfer-task-id transfer)
                        :session-id (and parent-run (run-session-id parent-run))
                        :limits (handoff-transfer-budget transfer)
                        :metadata (append (list :handoff-id (handoff-transfer-id transfer)
                                                :handoff-type (handoff-transfer-type transfer)
                                                :trust-boundary
                                                (handoff-transfer-trust-boundary transfer)
                                                :allowed-capabilities
                                                (handoff-transfer-allowed-capabilities transfer))
                                          (copy-list (handoff-transfer-metadata transfer)))
                        :messages (handoff-transfer-messages transfer)
                        :task-description (handoff-transfer-task-description transfer)))
         (child (run-manager-create-run manager request context)))
    (setf (handoff-transfer-child-run-id transfer) (run-id child))
    (transition-handoff-state transfer :accepted :reason "accepted")
    (%handoff-emit manager transfer :agent/handoff-accepted
                   (list :state (handoff-transfer-state transfer)
                         :child-run-id (run-id child))
                   context)
    transfer))

(defun handoff-start (manager transfer &key context)
  "Start the child Run for an accepted TRANSFER and update handoff state."
  (check-type manager run-manager)
  (when (eq (handoff-transfer-state transfer) :validated)
    (setf transfer (handoff-accept manager transfer :context context)))
  (unless (eq (handoff-transfer-state transfer) :accepted)
    (error 'invalid-handoff
           :handoff-id (handoff-transfer-id transfer)
           :reason "Only an :ACCEPTED handoff transfer can be started."))
  (let* ((child-id (handoff-transfer-child-run-id transfer))
         (parent-run (%handoff-parent-run manager transfer)))
    (transition-handoff-state transfer :running :reason "running")
    (when (and parent-run
               (member (handoff-transfer-type transfer)
                       '(:delegate :consult :handoff))
               (eq (run-state parent-run) :running))
      (handler-case
          (run-manager-suspend-run manager (run-id parent-run)
                                   :reason :handoff :context context)
        (error () nil)))
    (run-manager-queue-run manager child-id context)
    (handler-case
        (let ((child (run-manager-start-run manager child-id context)))
          (let ((state (handoff-transfer-state transfer))
                (child-state (run-state child)))
            (declare (ignore state))
            (case child-state
              (:completed
               (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :completed)
                 (transition-handoff-state transfer :completed :reason "child completed"))
               (%handoff-emit manager transfer :agent/handoff-completed
                              (list :state :completed
                                    :child-run-id child-id)
                              context)
               (when (and parent-run
                          (member (handoff-transfer-type transfer) '(:delegate :consult))
                          (eq (run-state parent-run) :waiting))
                 (handler-case
                     (run-manager-resume-run manager (run-id parent-run) context)
                   (error () nil)))
               transfer)
              (:cancelled
               (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :cancelled)
                 (transition-handoff-state transfer :cancelled :reason "child cancelled"))
               transfer)
              (:waiting
               (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :waiting)
                 (transition-handoff-state transfer :waiting :reason "child waiting"))
               transfer)
              (otherwise
               (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :failed)
                 (transition-handoff-state transfer :failed :reason "child failed"))
               (%handoff-emit manager transfer :agent/handoff-failed
                              (list :state :failed :child-run-id child-id
                                    :reason (run-state child))
                              context)
               transfer))))
      (run-cancelled (condition)
        (declare (ignore condition))
        (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :cancelled)
          (transition-handoff-state transfer :cancelled :reason "child cancelled"))
        transfer)
      (run-timed-out (condition)
        (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :failed)
          (transition-handoff-state transfer :failed :reason "child timed out"))
        (%handoff-emit manager transfer :agent/handoff-failed
                       (list :state :failed :child-run-id child-id
                             :reason (princ-to-string condition))
                       context)
        transfer)
      (error (condition)
        (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :failed)
          (transition-handoff-state transfer :failed :reason "child error"))
        (%handoff-emit manager transfer :agent/handoff-failed
                       (list :state :failed :child-run-id child-id
                             :reason (princ-to-string condition))
                       context)
        transfer))))

(defun handoff-fail (manager transfer reason &key context)
  (check-type manager run-manager)
  (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :failed)
    (transition-handoff-state transfer :failed :reason reason)
    (%handoff-emit manager transfer :agent/handoff-failed
                   (list :state :failed :reason reason)
                   context))
  transfer)

(defun handoff-reject (manager transfer reason &key context)
  (check-type manager run-manager)
  (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :rejected)
    (transition-handoff-state transfer :rejected :reason reason)
    (%handoff-emit manager transfer :agent/handoff-failed
                   (list :state :rejected :reason reason)
                   context))
  transfer)

(defun handoff-cancel (manager transfer &key reason context)
  (check-type manager run-manager)
  (let ((child-id (handoff-transfer-child-run-id transfer)))
    (when (and child-id
               (handler-case (run-manager-get-run manager child-id)
                 (error () nil)))
      (handler-case
          (run-manager-cancel-run manager child-id
                                  :reason (or reason "handoff cancelled")
                                  :context context)
        (error () nil))))
  (when (handoff-transition-allowed-p (handoff-transfer-state transfer) :cancelled)
    (transition-handoff-state transfer :cancelled :reason reason))
  transfer)
