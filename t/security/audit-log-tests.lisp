(in-package #:ailh-tests)

(in-suite :ailh-security)

(defun security-audit-test-policy ()
  (make-security-policy
   :id :security-audit-test-policy
   :priority 100
   :function (lambda (manager request)
               (declare (ignore manager))
               (if (eq :forbidden (security-request-action request))
                   (make-policy-decision
                    :decision :deny
                    :reason "forbidden action"
                    :matched-rules '(:forbidden-rule))
                   (make-policy-decision
                    :decision :allow
                    :reason "audit test allow"
                    :matched-rules '(:audit-allow-rule))))))

(defun security-audit-test-request (&key action metadata)
  (make-security-request
   :principal (make-security-principal
               :id "agent:audit" :kind :agent
               :attributes '(:tenant-id "tenant-a"))
   :action (or action :tool-call)
   :resource "tool:echo"
   :metadata (or metadata
                 (list :tenant-id "tenant-a"
                       :identity-trace-id "trace-audit-1"
                       :delegation-id "delegation-audit"
                       :capability-id "capability-audit"
                       :causation-id "cause-audit"
                       :source-runtime-id "runtime-audit"
                       :api-key "audit-secret-value"
                       :nested (list :password "nested-secret" :visible "ok")))))

(test security-audit-log-append-only-hash-chain-and-redaction
  (let* ((log (make-security-audit-log))
         (manager (make-security-manager :policies (list (security-audit-test-policy))))
         (pipeline (make-security-decision-pipeline
                    :security-manager manager
                    :audit-sink (security-audit-log-sink log)))
         (allowed-result (authorize-security-request
                          pipeline (security-audit-test-request)))
         (denied-result (authorize-security-request
                         pipeline (security-audit-test-request
                                   :action :forbidden
                                   :metadata (list :tenant-id "tenant-a"
                                                   :api-key "denied-secret")))))
    (is (security-decision-result-allowed-p allowed-result))
    (is (security-decision-result-denied-p denied-result))
    (is (= 2 (security-audit-log-length log)))
    (let* ((entries (security-audit-log-entries log))
           (first-entry (first entries))
           (second-entry (second entries))
           (record (getf first-entry :record))
           (request (getf record :request))
           (metadata (getf request :metadata))
           (trace (security-audit-record-trace-data
                   (security-decision-result-audit-record allowed-result)))
           (result-trace (security-decision-result-trace-data allowed-result)))
      (is (= 1 (getf first-entry :sequence)))
      (is (= 2 (getf second-entry :sequence)))
      (is (string= ailh-security:+security-audit-log-genesis-hash+
                   (getf first-entry :previous-hash)))
      (is (string= (getf first-entry :record-hash)
                   (getf second-entry :previous-hash)))
      (is (stringp (getf second-entry :record-hash)))
      (is (not (equal (getf first-entry :record-hash)
                      (getf second-entry :record-hash))))
      (is (equal "[REDACTED]" (getf metadata :api-key)))
      (is (equal "[REDACTED]" (getf (getf metadata :nested) :password)))
      (is (equal "ok" (getf (getf metadata :nested) :visible)))
      (is (not (search "audit-secret-value" (format nil "~S" record))))
      (is (not (search "denied-secret"
                       (format nil "~S" (security-audit-log-records log)))))
      (is (equal "trace-audit-1" (getf trace :trace-id)))
      (is (equal "tenant-a" (getf trace :tenant-id)))
      (is (equal "agent:audit" (getf trace :actor-principal-id)))
      (is (equal "agent:audit" (getf trace :subject-principal-id)))
      (is (equal "tool:echo" (getf trace :resource-id)))
      (is (eq :tool-call (getf trace :action)))
      (is (equal "delegation-audit" (getf trace :delegation-id)))
      (is (equal "capability-audit" (getf trace :capability-id)))
      (is (equal "cause-audit" (getf trace :causation-id)))
      (is (equal "runtime-audit" (getf trace :source-runtime-id)))
      (is (consp (getf trace :reason-codes)))
      (is (member :audit-allow-rule (getf trace :reason-codes) :test #'eq))
      (is (eq :allowed (getf trace :outcome)))
      (is (equal "trace-audit-1"
                 (getf (getf result-trace :audit) :trace-id)))
      (is (getf result-trace :allowed-p))
      (is (not (getf result-trace :denied-p))))
    (let ((verification (security-audit-log-verify log)))
      (is (getf verification :ok))
      (is (= 2 (getf verification :length)))
      (is (null (getf verification :issues)))
      (is (string= (getf verification :head-hash)
                   (security-audit-log-head-hash log))))
    ;; Returned records are copies; mutating them cannot alter the audit log.
    (let ((copy (first (security-audit-log-records log))))
      (setf (getf copy :outcome) :tampered-in-copy)
      (is (not (eq :tampered-in-copy
                   (getf (first (security-audit-log-records log)) :outcome))))
      (is (getf (security-audit-log-verify log) :ok)))))

(test security-audit-log-file-reopen-and-tamper-detection
  (let* ((raw (merge-pathnames
               (format nil "ailisp-harness-security-audit-~D-~D/"
                       (get-universal-time) (random 1000000))
               (uiop:ensure-directory-pathname (uiop:temporary-directory)))))
    (ensure-directories-exist raw)
    (unwind-protect
         (let ((directory (uiop:ensure-directory-pathname (truename raw))))
           (let* ((repository (make-file-state-repository :directory directory))
                  (log (make-security-audit-log :repository repository))
                  (manager (make-security-manager
                            :policies (list (security-audit-test-policy))))
                  (pipeline (make-security-decision-pipeline
                             :security-manager manager
                             :audit-sink (security-audit-log-sink log))))
             (authorize-security-request pipeline (security-audit-test-request))
             (authorize-security-request pipeline (security-audit-test-request))
             (let* ((reopened-repository
                      (make-file-state-repository :directory directory))
                    (reopened (make-security-audit-log
                               :repository reopened-repository)))
               (is (= 2 (security-audit-log-length reopened)))
               (is (getf (security-audit-log-verify reopened) :ok))
               ;; Tampering with a stored entry breaks the hash chain.
               (let* ((stored (repository-get reopened-repository
                                              "security-audit:0000000000000001"))
                      (payload (copy-tree (persistent-record-payload stored)))
                      (tampered
                        (list :sequence (getf payload :sequence)
                              :previous-hash (getf payload :previous-hash)
                              :record (let ((record (copy-tree (getf payload :record))))
                                        (setf (getf record :outcome) :tampered)
                                        record)
                              :record-hash (getf payload :record-hash))))
                 (repository-save
                  reopened-repository
                  (make-persistent-record
                   :id "security-audit:0000000000000001"
                   :kind :security-audit-record
                   :payload tampered))
                 (let ((verification (security-audit-log-verify reopened)))
                   (is (not (getf verification :ok)))
                   (is (find :record-hash-mismatch (getf verification :issues)
                             :key (lambda (issue) (getf issue :issue)))))))))
      (when (probe-file raw)
        (uiop:delete-directory-tree raw :validate t :if-does-not-exist :ignore)))))

(test security-audit-log-detects-sequence-gap
  (let* ((repository (make-memory-state-repository))
         (log (make-security-audit-log :repository repository))
         (manager (make-security-manager
                   :policies (list (security-audit-test-policy))))
         (pipeline (make-security-decision-pipeline
                    :security-manager manager
                    :audit-sink (security-audit-log-sink log))))
    (authorize-security-request pipeline (security-audit-test-request))
    (authorize-security-request pipeline (security-audit-test-request))
    (repository-delete repository "security-audit:0000000000000001")
    (let ((verification (security-audit-log-verify log)))
      (is (not (getf verification :ok)))
      (is (find :sequence-gap (getf verification :issues)
                :key (lambda (issue) (getf issue :issue)))))))
