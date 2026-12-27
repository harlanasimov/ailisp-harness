(in-package #:ailh-tests)

(in-suite :ailh-workspace)

(defclass rfc10-custom-workspace-store (ailh-workspace:workspace-store)
  ((items :initform (make-hash-table :test #'equal)
          :reader rfc10-custom-workspace-store-items)))

(defmethod ailh-workspace:workspace-store-get ((store rfc10-custom-workspace-store) workspace-id)
  (gethash workspace-id (rfc10-custom-workspace-store-items store)))

(defmethod ailh-workspace:workspace-store-put ((store rfc10-custom-workspace-store) workspace)
  (setf (gethash (ailh-workspace:workspace-id workspace)
                 (rfc10-custom-workspace-store-items store))
        workspace))

(defmethod ailh-workspace:workspace-store-delete ((store rfc10-custom-workspace-store) workspace-id)
  (remhash workspace-id (rfc10-custom-workspace-store-items store)))

(defmethod ailh-workspace:workspace-store-list ((store rfc10-custom-workspace-store))
  (loop for workspace being the hash-values of
        (rfc10-custom-workspace-store-items store)
        collect workspace))

(defmethod ailh-workspace:workspace-store-exists-p ((store rfc10-custom-workspace-store) workspace-id)
  (not (null (gethash workspace-id (rfc10-custom-workspace-store-items store)))))

(test rfc10-workspace-lifecycle-resources-and-retention
  (let ((service (ailh-workspace:make-workspace-service)))
    (let* ((created (ailh-workspace:create-workspace
                     service (list :workspace-id "ws-1" :owner "alice")))
           (active (ailh-workspace:activate-workspace service "ws-1"))
           (suspended (ailh-workspace:suspend-workspace service "ws-1" :reason "pause"))
           (resumed (ailh-workspace:resume-workspace service "ws-1")))
      (is (string= "ws-1" (ailh-workspace:workspace-id created)))
      (is (eq :created (ailh-workspace:workspace-state created)))
      (is (eq :active (ailh-workspace:workspace-state active)))
      (is (eq :suspended (ailh-workspace:workspace-state suspended)))
      (is (eq :active (ailh-workspace:workspace-state resumed)))
      (signals ailh-workspace:invalid-workspace-transition
        (ailh-workspace:delete-workspace service "ws-1"))
      (is (eq :archived (ailh-workspace:workspace-state
                         (ailh-workspace:archive-workspace service "ws-1"))))
      (let ((deleted (ailh-workspace:delete-workspace service "ws-1"
                                                      :retention-policy :delete)))
        (is (eq :deleted (ailh-workspace:workspace-state deleted))))
      (is (eq :deleted (ailh-workspace:workspace-state
                        (ailh-workspace:get-workspace service "ws-1"))))
      (signals ailh-workspace:invalid-workspace-transition
        (ailh-workspace:delete-workspace service "ws-1" :retention-policy :delete)))
    (let ((retained (ailh-workspace:create-workspace
                     service (list :workspace-id "ws-retained" :owner "alice"
                                   :retention (list :retain t)))))
      (is (eq :created (ailh-workspace:workspace-state retained)))
      (ailh-workspace:activate-workspace service "ws-retained")
      (ailh-workspace:archive-workspace service "ws-retained")
      (signals ailh-workspace:workspace-retention-conflict
        (ailh-workspace:delete-workspace service "ws-retained"
                                         :retention-policy :retain))
      (is (eq :archived (ailh-workspace:workspace-state
                         (ailh-workspace:get-workspace service "ws-retained")))))))

(test rfc10-workspace-organizes-tasks-artifacts-and-authorization
  (let* ((store (make-instance 'rfc10-custom-workspace-store))
         (service (ailh-workspace:make-workspace-service :store store)))
    (ailh-workspace:create-workspace
     service (list :workspace-id "ws-org" :owner "alice"))
    (let* ((with-task
             (ailh-workspace:workspace-associate-task service "ws-org" "task-1"))
           (with-artifact
             (ailh-workspace:workspace-associate-artifact service "ws-org" "art-1"))
           (with-resource
             (ailh-workspace:add-workspace-resource service "ws-org" "root-ref")))
      (declare (ignore with-task with-artifact))
      (is (member "task-1" (ailh-workspace:workspace-task-ids with-resource)
                  :test #'string=))
      (is (member "art-1" (ailh-workspace:workspace-artifact-ids with-resource)
                  :test #'string=))
      (is (member "root-ref" (ailh-workspace:workspace-resource-refs with-resource)
                  :test #'equal)))
    (signals ailh-workspace:workspace-access-denied
      (ailh-workspace:get-workspace service "ws-org" (list :principal "bob")))
    (signals ailh-workspace:workspace-access-denied
      (ailh-workspace:create-workspace
       service (list :workspace-id "ws-denied" :owner "alice")
       (list :authorizer (lambda (&rest arguments)
                           (declare (ignore arguments))
                           (list :decision :deny)))))
    (is (not (null (ailh-workspace:find-workspace service "ws-org"
                                                   (list :principal "alice")))))))

(test rfc10-workspace-plugin-contract-and-events
  (let* ((plugin (ailh-workspace:make-workspace-core-plugin))
         (services (mapcar (lambda (entry) (getf entry :id))
                           (ailh-kernel:plugin-provided-services plugin))))
    (is (eq :core/workspace (ailh-kernel:plugin-id plugin)))
    (is (member :workspace-service services :test #'eq)))
  (let ((events '()))
    (let* ((service (ailh-workspace:make-workspace-service
                     :event-sink (lambda (type payload)
                                   (push (list type payload) events)))))
      (ailh-workspace:create-workspace service (list :workspace-id "ws-evt"
                                                     :owner "alice"))
      (ailh-workspace:activate-workspace service "ws-evt")
      (is (eq :workspace/created (first (first (last events)))))
      (is (eq :workspace/activated (first (first events)))))))
