(in-package #:ailh-tests)

(in-suite :ailh-content)

(test rfc10-artifact-lifecycle-provenance-and-versioning
  (let* ((content-store (ailh-content:make-memory-content-store))
         (service (ailh-content:make-artifact-service :content-store content-store)))
    (let* ((created (ailh-content:create-artifact
                     service (list :artifact-id "art-report-1"
                                   :artifact-type :report
                                   :name "Report"
                                   :owner "alice"
                                   :provenance (list :run-id "run-1"
                                                     :task-id "task-1"
                                                     :workspace-id "ws-1"
                                                     :session-id "session-1"))))
           (available (ailh-content:activate-artifact service "art-report-1"))
           (versioned (ailh-content:version-artifact
                       service "art-report-1"
                       (list :content "new report body"))))
      (is (string= "art-report-1" (ailh-content:artifact-id created)))
      (is (eq :created (ailh-content:artifact-state created)))
      (is (eq :available (ailh-content:artifact-state available)))
      (is (= 2 (ailh-content:artifact-version versioned)))
      (is (string= "art-report-1" (ailh-content:artifact-supersedes versioned)))
      (is (eq :superseded
              (ailh-content:artifact-state
               (ailh-content:get-artifact service "art-report-1"))))
      (is (string= (ailh-content:artifact-id versioned)
                   (ailh-content:artifact-superseded-by
                    (ailh-content:get-artifact service "art-report-1"))))
      (is (member "art-report-1"
                  (mapcar #'ailh-content:artifact-id
                          (ailh-content:list-artifacts service :run-id "run-1"))
                  :test #'string=))
      (is (member "art-report-1-v2"
                  (mapcar #'ailh-content:artifact-id
                          (ailh-content:list-artifacts service :type :report))
                  :test #'string=))
      (let ((verified (ailh-content:verify-artifact service "art-report-1")))
        (is (getf verified :valid-p)))
      (ailh-content:archive-artifact service "art-report-1")
      (let ((deleted (ailh-content:delete-artifact
                      service "art-report-1" :retention-policy :delete)))
        (is (eq :deleted (ailh-content:artifact-state deleted))))
      (is (eq :available
              (ailh-content:artifact-state
               (ailh-content:get-artifact service (ailh-content:artifact-id versioned)))))
      (ailh-content:archive-artifact service (ailh-content:artifact-id versioned))
      (is (eq :archived
              (ailh-content:artifact-state
               (ailh-content:get-artifact service (ailh-content:artifact-id versioned))))))))

(test rfc10-artifact-retention-authorization-and-content-store
  (let* ((content-store (ailh-content:make-memory-content-store))
         (service (ailh-content:make-artifact-service :content-store content-store)))
    (let ((artifact (ailh-content:create-artifact
                     service (list :artifact-id "art-content-1"
                                   :artifact-type :document
                                   :name "Doc"
                                   :content "hello world"
                                   :owner "alice"
                                   :retention (list :retain t)))))
      (is (eq :available (ailh-content:artifact-state artifact)))
      (is (not (null (ailh-content:artifact-content-reference artifact))))
      (let ((verified (ailh-content:verify-artifact service "art-content-1")))
        (is (getf verified :valid-p)))
      (ailh-content:archive-artifact service "art-content-1")
      (signals ailh-content:artifact-retention-conflict
        (ailh-content:delete-artifact service "art-content-1"
                                      :retention-policy :retain))
      (signals ailh-content:artifact-retention-conflict
        (ailh-content:delete-artifact service "art-content-1"
                                      :retention-policy :delete)))
    (signals ailh-content:artifact-access-denied
      (ailh-content:get-artifact service "art-content-1" (list :principal "bob")))
    (signals ailh-content:artifact-access-denied
      (ailh-content:create-artifact
       service (list :artifact-id "art-denied" :artifact-type :document :name "x")
       (list :authorizer (lambda (&rest arguments)
                           (declare (ignore arguments))
                           nil))))
    (let ((plain (ailh-content:create-artifact
                  service (list :artifact-id "art-plain-1"
                                :artifact-type :document :name "Plain"
                                :content "body"))))
      (declare (ignore plain))
      (signals ailh-content:invalid-artifact-transition
        (ailh-content:delete-artifact service "art-plain-1"
                                      :retention-policy :delete)))))

(test rfc10-artifact-plugin-provides-artifact-service
  (let* ((plugin (ailh-content:make-content-store-core-plugin))
         (services (mapcar (lambda (entry) (getf entry :id))
                           (ailh-kernel:plugin-provided-services plugin))))
    (is (member :content-store services :test #'eq))
    (is (member :artifact-service services :test #'eq))))
