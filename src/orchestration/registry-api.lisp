(in-package #:ailh-orchestration)

;;; RFC-0011 agent definition registry API over descriptor and RFC-0009 registries

(defun %registry-definition-id-symbol (id)
  (cond
    ((and id (symbolp id)) id)
    ((and id (stringp id) (plusp (length id)))
     (intern (string-upcase id) :keyword))
    (t (%descriptor-invalid
        (format nil "Agent definition id must be a symbol or non-empty string, got ~S."
                id)))))

(defun agent-descriptor-to-definition (descriptor)
  "Convert an orchestration AGENT-DESCRIPTOR into an RFC-0009 AGENT-DEFINITION."
  (check-type descriptor agent-descriptor)
  (let ((version (agent-descriptor-version descriptor)))
    (ailh-agent-runtime:make-agent-definition
     :id (agent-descriptor-id descriptor)
     :name (or (agent-descriptor-name descriptor)
               (let ((id (agent-descriptor-id descriptor)))
                 (if (stringp id) id (symbol-name id))))
     :version (if (and (stringp version) (plusp (length version)))
                  version
                  "1.0.0")
     :description (agent-descriptor-description descriptor)
     :instructions (agent-descriptor-system-prompt descriptor)
     :tools (agent-descriptor-tool-ids descriptor)
     :capabilities (agent-descriptor-capabilities descriptor)
     :supported-tasks (agent-descriptor-supported-tasks descriptor)
     :metadata (append
                (list :provider-id (agent-descriptor-provider-id descriptor)
                      :model (agent-descriptor-model descriptor)
                      :max-turns (agent-descriptor-max-turns descriptor)
                      :agent-type (agent-descriptor-type descriptor)
                      :input-schema (agent-descriptor-input-schema descriptor)
                      :output-schema (agent-descriptor-output-schema descriptor)
                      :resource-requirements
                      (let ((requirements
                              (agent-descriptor-resource-requirements descriptor)))
                        (if (typep requirements 'task-resource-requirements)
                            (task-resource-requirements-data requirements)
                            requirements)))
                (agent-descriptor-metadata descriptor)))))

(defun agent-definition-to-descriptor (definition)
  "Convert an RFC-0009 AGENT-DEFINITION into an orchestration AGENT-DESCRIPTOR."
  (check-type definition ailh-agent-runtime:agent-definition)
  (let* ((raw-id (ailh-agent-runtime:agent-definition-id definition))
         (id (%registry-definition-id-symbol raw-id))
         (metadata (ailh-agent-runtime:agent-definition-metadata definition))
         (name (ailh-agent-runtime:agent-definition-name definition))
         (description (or (ailh-agent-runtime:agent-definition-description definition) "")))
    (make-agent-descriptor
     :id id
     :name name
     :description description
     :version (ailh-agent-runtime:agent-definition-version definition)
     :capabilities (ailh-agent-runtime:agent-definition-capabilities definition)
     :supported-tasks (ailh-agent-runtime:agent-definition-supported-tasks definition)
     :agent-type (getf metadata :agent-type)
     :provider-id (or (getf metadata :provider-id)
                      (getf metadata :provider))
     :model (or (getf metadata :model)
                (let ((policy (ailh-agent-runtime:agent-definition-model-policy definition)))
                  (and (listp policy) (getf policy :model))))
     :input-schema (getf metadata :input-schema)
     :output-schema (getf metadata :output-schema)
     :resource-requirements (getf metadata :resource-requirements)
     :system-prompt (ailh-agent-runtime:agent-definition-instructions definition)
     :tool-ids (ailh-agent-runtime:agent-definition-tools definition)
     :max-turns (or (getf metadata :max-turns)
                    (let ((policy (ailh-agent-runtime:agent-definition-execution-policy definition)))
                      (and (listp policy) (getf policy :max-turns))))
     :metadata metadata)))

(defgeneric register-agent-definition (registry definition)
  (:documentation "Register an immutable agent DEFINITION in REGISTRY."))

(defmethod register-agent-definition ((registry agent-descriptor-registry) definition)
  (cond
    ((typep definition 'agent-descriptor)
     (register-agent-descriptor registry definition))
    ((typep definition 'ailh-agent-runtime:agent-definition)
     (register-agent-descriptor registry (agent-definition-to-descriptor definition)))
    (t
     (%descriptor-invalid
      (format nil "Agent definition must be a descriptor or RFC-0009 definition, got ~S."
              definition)))))

(defmethod register-agent-definition ((registry ailh-agent-runtime:agent-registry) definition)
  (cond
    ((typep definition 'ailh-agent-runtime:agent-definition)
     (ailh-agent-runtime:register-agent-definition registry definition))
    ((typep definition 'agent-descriptor)
     (ailh-agent-runtime:register-agent-definition
      registry (agent-descriptor-to-definition definition)))
    (t
     (%descriptor-invalid
      (format nil "Agent definition must be a descriptor or RFC-0009 definition, got ~S."
              definition)))))

(defgeneric unregister-agent-definition (registry id &key version)
  (:documentation "Remove agent definition ID (and optionally VERSION) from REGISTRY."))

(defmethod unregister-agent-definition ((registry agent-descriptor-registry) id
                                        &key version)
  (let ((descriptor-id (cond
                         ((and (symbolp id) id) id)
                         ((and (stringp id) (plusp (length id)))
                          (or (find-symbol (string-upcase id) :ailh-orchestration)
                              (intern (string-upcase id) :keyword)))
                         (t (%descriptor-invalid
                             (format nil "Unregister agent id must be a symbol or string, got ~S."
                                     id))))))
    (unregister-agent-descriptor registry descriptor-id :version version)))

(defmethod unregister-agent-definition ((registry ailh-agent-runtime:agent-registry) id
                                        &key version)
  (ailh-agent-runtime:unregister-agent-definition registry id :version version))

(defgeneric find-agent-definition (registry id &key version)
  (:documentation "Find agent definition ID (optionally VERSION) in REGISTRY."))

(defmethod find-agent-definition ((registry agent-descriptor-registry) id &key version)
  (let ((descriptor-id (cond
                         ((and (symbolp id) id) id)
                         ((and (stringp id) (plusp (length id)))
                          (or (find-symbol (string-upcase id) :ailh-orchestration)
                              (intern (string-upcase id) :keyword)))
                         (t nil))))
    (and descriptor-id
         (find-agent-descriptor registry descriptor-id :version version))))

(defmethod find-agent-definition ((registry ailh-agent-runtime:agent-registry) id
                                  &key version)
  (ailh-agent-runtime:find-agent-definition registry id :version version))

(defgeneric discover-agents (registry &key capabilities task-type availability context)
  (:documentation "Discover agent definitions matching capabilities, task type, and availability."))

(defmethod discover-agents ((registry agent-descriptor-registry)
                            &key capabilities task-type availability context)
  (declare (ignore availability context))
  (discover-agent-descriptors registry
                               :capabilities capabilities
                               :task-type task-type))

(defmethod discover-agents ((registry ailh-agent-runtime:agent-registry)
                            &key capabilities task-type availability context)
  (declare (ignore context))
  (ailh-agent-runtime:discover-agents registry
                                      :capabilities capabilities
                                      :task-type task-type
                                      :availability availability))

(defgeneric list-agent-definitions (registry &key id capability capabilities status)
  (:documentation "List registered agent definitions filtered by id, capability, or status."))

(defmethod list-agent-definitions ((registry agent-descriptor-registry)
                                   &key id capability capabilities status)
  (let* ((required (cond
                     (capabilities capabilities)
                     (capability (if (listp capability) capability (list capability)))
                     (t nil)))
         (descriptor-id (and id
                             (cond
                               ((symbolp id) id)
                               ((stringp id)
                                (or (find-symbol (string-upcase id) :ailh-orchestration)
                                    (intern (string-upcase id) :keyword)))
                               (t nil)))))
    (remove-if-not
     (lambda (descriptor)
       (and (or (null required)
                (every (lambda (item)
                         (member item (agent-descriptor-capabilities descriptor)
                                 :test #'eq))
                       required))
            (or (null status)
                (equal status (getf (agent-descriptor-metadata descriptor) :status)))))
     (list-agent-descriptors registry :id descriptor-id))))

(defmethod list-agent-definitions ((registry ailh-agent-runtime:agent-registry)
                                   &key id capability capabilities status)
  (declare (ignore capability capabilities))
  (let ((definitions (ailh-agent-runtime:list-agent-definitions registry :id id)))
    (if status
        (remove-if-not (lambda (definition)
                         (equal status
                                (getf (ailh-agent-runtime:agent-definition-metadata
                                       definition)
                                      :status)))
                       definitions)
        definitions)))

(defun registry-agent-descriptor (registry id)
  "Resolve ID to an AGENT-DESCRIPTOR from either registry kind, or NIL."
  (let ((definition (find-agent-definition registry id)))
    (cond
      ((typep definition 'agent-descriptor) definition)
      ((typep definition 'ailh-agent-runtime:agent-definition)
       (agent-definition-to-descriptor definition))
      (t nil))))
