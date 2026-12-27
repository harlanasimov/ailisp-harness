(in-package #:ailh-tests)

(in-suite :ailh-session)

(test rfc10-session-aggregate-lifecycle-and-relationships
  (let* ((service (ailh-session:make-session-service
                   :backend (ailh-session:make-memory-session-backend))))
    (let* ((created (ailh-session:create-session
                     service (list :session-id "session-rfc10"
                                   :participants (list "alice" "bob"))))
           (active (ailh-session:activate-session service "session-rfc10"))
           (attached-run (ailh-session:attach-session-run
                          service "session-rfc10" "run-1"))
           (attached-task (ailh-session:attach-session-task
                           service "session-rfc10" "task-1"))
           (closed (ailh-session:close-session service "session-rfc10"
                                               :reason "complete")))
      (declare (ignore active attached-run attached-task))
      (is (string= "session-rfc10" (ailh-session:session-id created)))
      (is (eq :created (ailh-session:session-state created)))
      (is (equal '("alice" "bob") (ailh-session:session-participants created)))
      (is (equal '("run-1") (ailh-session:session-run-ids closed)))
      (is (equal '("task-1") (ailh-session:session-task-ids closed)))
      (is (eq :closed (ailh-session:session-state closed)))
      (signals ailh-session:invalid-session-transition
        (ailh-session:attach-session-run service "session-rfc10" "run-2"))
      (let ((history (ailh-session:project-session-history
                      service "session-rfc10")))
        (is (>= (getf history :count) 4))
        (is (equal '("run-1") (getf history :run-ids))))
      (let ((archived (ailh-session:archive-session service "session-rfc10")))
        (is (eq :archived (ailh-session:session-state archived))))
      (signals ailh-session:unknown-session
        (ailh-session:get-session service "missing-session")))))

(test rfc10-session-idle-reactivation-and-authorization
  (let* ((service (ailh-session:make-session-service
                   :backend (ailh-session:make-memory-session-backend))))
    (ailh-session:create-session service (list :session-id "s-auth" :owner "alice"))
    (ailh-session:activate-session service "s-auth")
    (is (eq :idle (ailh-session:session-state
                   (ailh-session:idle-session service "s-auth"))))
    (is (eq :active (ailh-session:session-state
                     (ailh-session:activate-session service "s-auth"))))
    (signals ailh-session:session-access-denied
      (ailh-session:get-session service "s-auth" (list :principal "bob")))
    (signals ailh-session:session-access-denied
      (ailh-session:create-session
       service (list :session-id "s-denied")
       (list :authorizer (lambda (&rest arguments)
                           (declare (ignore arguments))
                           nil))))
    (is (not (null (ailh-session:find-session service "s-auth"
                                               (list :principal "alice")))))
    (is (equal '("s-auth")
               (mapcar #'ailh-session:session-id
                       (ailh-session:list-sessions service :state :active))))))

(test rfc10-session-domain-store-is-replaceable
  (let* ((store (ailh-session:make-memory-session-domain-store))
         (service (ailh-session:make-session-service
                   :backend (ailh-session:make-memory-session-backend)
                   :domain-store store)))
    (ailh-session:create-session service (list :session-id "s-store"))
    (is (not (null (ailh-session:session-domain-store-get store "s-store"))))
    (ailh-session:close-session service "s-store")
    (is (eq :closed (ailh-session:session-state
                     (ailh-session:session-domain-store-get store "s-store"))))))
