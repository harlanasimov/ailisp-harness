(in-package #:ailh-agent-runtime)

;;; RFC-0009 Agent Definition Registry API methods

(defun %runtime-copy-data (value)
  (cond
    ((consp value) (cons (%runtime-copy-data (car value))
                         (%runtime-copy-data (cdr value))))
    ((vectorp value) (copy-seq value))
    (t value)))

(defmethod validate-agent-definition ((registry agent-registry) definition
                                      &optional context)
  (declare (ignore context))
  (check-type definition agent-definition)
  (unless (agent-definition-valid-p definition)
    (error 'agent-definition-invalid
           :definition-id (agent-definition-id definition)
           :reason "Agent definition failed validation."))
  definition)

(defmethod get-agent-definition ((registry agent-registry) agent-id
                                 &key version context)
  (declare (ignore context))
  (or (find-agent-definition registry agent-id :version version)
      (error 'agent-definition-not-found
             :id agent-id :version version)))

(defmethod register-agent-definition-version ((registry agent-registry)
                                              definition &optional context)
  (validate-agent-definition registry definition context)
  (let* ((id (agent-definition-id definition))
         (version (agent-definition-version definition))
         (existing (find-agent-definition registry id :version version)))
    (when existing
      (if (string= (agent-definition-content-hash existing)
                   (agent-definition-content-hash definition))
          (return-from register-agent-definition-version existing)
          (error 'agent-definition-version-conflict
                 :id id :version version)))
    (register-agent-definition registry definition)
    (let* ((kernel (or (and context (context-kernel context))
                       (current-kernel))))
      (when kernel
        (handler-case
            (kernel-emit-event kernel :agent/definition-version-registered
                               :data (list :agent-id id
                                           :definition-id id
                                           :version version
                                           :snapshot-id
                                           (agent-definition-snapshot-id definition))
                               :source :agent-registry
                               :correlation-id (format nil "~A:~A" id version))
          (error () nil))))
    definition))
