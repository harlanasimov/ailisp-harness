(in-package #:ailh-tests)

(in-suite :ailh-task)

(defclass rfc10-custom-task-store (ailh-task:task-store)
  ((items :initform (make-hash-table :test #'equal)
          :reader rfc10-custom-task-store-items))
  (:documentation "Test replaceable Task store."))

(defmethod ailh-task:task-store-get ((store rfc10-custom-task-store) task-id)
  (let ((task (gethash task-id (rfc10-custom-task-store-items store))))
    (when task (copy-tree task))))

(defmethod ailh-task:task-store-put ((store rfc10-custom-task-store) task)
  (setf (gethash (ailh-task:task-id task) (rfc10-custom-task-store-items store))
        (copy-tree task))
  task)

(defmethod ailh-task:task-store-delete ((store rfc10-custom-task-store) task-id)
  (remhash task-id (rfc10-custom-task-store-items store)))

(defmethod ailh-task:task-store-list ((store rfc10-custom-task-store))
  (loop for task being the hash-values of (rfc10-custom-task-store-items store)
        collect (copy-tree task)))

(defmethod ailh-task:task-store-exists-p ((store rfc10-custom-task-store) task-id)
  (not (null (gethash task-id (rfc10-custom-task-store-items store)))))

(test rfc10-task-lifecycle-dependencies-and-multiple-runs
  (let ((service (ailh-task:make-task-service)))
    (let ((a (ailh-task:create-task service (list :task-id "task-a" :objective "A" :owner "alice")))
          (b (ailh-task:create-task service (list :task-id "task-b" :objective "B"
                                                  :depends-on (list "task-a") :owner "alice"))))
      (is (string= "task-a" (ailh-task:task-id a)))
      (is (eq :created (ailh-task:task-state a)))
      (is (equal '("task-a") (ailh-task:task-depends-on b)))
      (signals ailh-task:invalid-task-transition
        (ailh-task:task-ready service "task-b"))
      (ailh-task:task-ready service "task-a")
      (is (eq :ready (ailh-task:task-state (ailh-task:get-task service "task-a"))))
      (ailh-task:task-start service "task-a" "run-1")
      (ailh-task:task-start service "task-a" "run-2")
      (is (equal '("run-1" "run-2")
                 (ailh-task:task-run-ids (ailh-task:get-task service "task-a"))))
      (ailh-task:task-complete service "task-a" (list :result-ref "result-a"))
      (is (eq :completed (ailh-task:task-state (ailh-task:get-task service "task-a"))))
      (is (eq :ready (ailh-task:task-state (ailh-task:get-task service "task-b"))))
      (is (equal '("task-b")
                 (mapcar #'ailh-task:task-id (ailh-task:list-ready-tasks service))))
      (signals ailh-task:invalid-task-transition
        (ailh-task:task-complete service "task-a" "again"))
      (signals ailh-task:duplicate-task
        (ailh-task:create-task service (list :task-id "task-a" :objective "dup"))))))

(test rfc10-task-dependency-cycle-and-store-replacement
  (let* ((store (make-instance 'rfc10-custom-task-store))
         (service (ailh-task:make-task-service :store store)))
    (ailh-task:create-task service (list :task-id "x" :objective "X"))
    (ailh-task:create-task service (list :task-id "y" :objective "Y" :depends-on (list "x")))
    (signals ailh-task:task-dependency-cycle
      (ailh-task:add-task-dependency service "x" "y"))
    (is (every (lambda (task) (stringp (ailh-task:task-id task)))
               (ailh-task:task-store-list store)))
    (signals ailh-task:unknown-task
      (ailh-task:create-task service
                             (list :task-id "z" :objective "Z"
                                   :depends-on (list "missing"))))
    (let ((version (ailh-task:task-version (ailh-task:get-task service "x"))))
      (signals ailh-task:task-version-conflict
        (ailh-task:update-task service "x"
                               (list :expected-version (+ version 99)
                                     :description "stale"))))))

(test rfc10-task-completion-criteria-retry-and-authorization
  (let ((service (ailh-task:make-task-service)))
    (ailh-task:create-task service
                           (list :task-id "crit" :objective "Criteria"
                                 :completion-criteria (list :tests-passed)
                                 :owner "alice"
                                 :retry-policy (list :enabled-p t :max-retries 2)))
    (ailh-task:task-ready service "crit")
    (ailh-task:task-start service "crit" "run-c")
    (signals ailh-task:task-completion-criteria-failed
      (ailh-task:task-complete service "crit" (list :tests-passed nil)))
    (is (eq :running (ailh-task:task-state (ailh-task:get-task service "crit"))))
    (ailh-task:task-fail service "crit" "transient failure")
    (signals ailh-task:task-retry-not-allowed
      (ailh-task:create-task service (list :task-id "no-retry" :objective "No retry"))
      (ailh-task:task-ready service "no-retry")
      (ailh-task:task-start service "no-retry" "run-nr")
      (ailh-task:task-fail service "no-retry" "fail")
      (ailh-task:task-reopen service "no-retry" "reopen"))
    (let ((reopened (ailh-task:task-reopen service "crit" "retry")))
      (is (eq :ready (ailh-task:task-state reopened)))
      (ailh-task:task-start service "crit" "run-c2"))
    (ailh-task:task-complete service "crit" (list :tests-passed t))
    (is (eq :completed (ailh-task:task-state (ailh-task:get-task service "crit"))))
    (signals ailh-task:task-access-denied
      (ailh-task:get-task service "crit" (list :principal "bob")))
    (signals ailh-task:task-access-denied
      (ailh-task:create-task service
                             (list :task-id "denied" :objective "Denied")
                             (list :authorizer (lambda (&rest arguments)
                                                 (declare (ignore arguments))
                                                 nil))))
    (is (equal '("crit")
               (mapcar #'ailh-task:task-id
                       (ailh-task:list-tasks service :state :completed))))))

(test rfc10-task-plugin-contract-and-reopen-cancel
  (let* ((plugin (ailh-task:make-task-core-plugin))
         (services (mapcar (lambda (entry) (getf entry :id))
                           (ailh-kernel:plugin-provided-services plugin))))
    (is (eq :core/task (ailh-kernel:plugin-id plugin)))
    (is (member :task-service services :test #'eq)))
  (let ((service (ailh-task:make-task-service)))
    (ailh-task:create-task service (list :task-id "cancel-me" :objective "Cancel"))
    (let ((cancelled (ailh-task:cancel-task service "cancel-me" "no longer needed")))
      (is (eq :cancelled (ailh-task:task-state cancelled))))
    (signals ailh-task:task-retry-not-allowed
      (ailh-task:task-reopen service "cancel-me" "retry without policy"))
    (ailh-task:create-task service (list :task-id "block-me" :objective "Block"))
    (ailh-task:task-ready service "block-me")
    (let ((blocked (ailh-task:task-block service "block-me" "waiting")))
      (is (eq :blocked (ailh-task:task-state blocked))))
    (is (eq :ready (ailh-task:task-state (ailh-task:task-ready service "block-me"))))
    (let* ((store-event (list))
           (event-service
             (ailh-task:make-task-service
              :event-sink (lambda (type payload)
                            (push (list type payload) store-event)))))
      (ailh-task:create-task event-service (list :task-id "evt" :objective "Event"))
      (is (eq :task/created (first (first store-event)))))))
