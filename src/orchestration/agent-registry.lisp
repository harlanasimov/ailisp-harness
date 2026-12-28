(in-package #:ailh-orchestration)

;;; Orchestration agent descriptors and registry

(defclass agent-descriptor ()
  ((id :initarg :id :reader agent-descriptor-id)
   (name :initarg :name :initform nil :reader agent-descriptor-name)
   (agent-type :initarg :agent-type :initform nil :reader agent-descriptor-type)
   (description :initarg :description :initform "" :reader agent-descriptor-description)
   (version :initarg :version :initform "1.0.0" :reader agent-descriptor-version)
   (capabilities :initarg :capabilities :initform nil :reader %agent-descriptor-capabilities)
   (input-schema :initarg :input-schema :initform nil
                 :reader %agent-descriptor-input-schema)
   (output-schema :initarg :output-schema :initform nil
                  :reader %agent-descriptor-output-schema)
   (resource-requirements :initarg :resource-requirements :initform nil
                          :reader %agent-descriptor-resource-requirements)
   (supported-tasks :initarg :supported-tasks :initform nil
                    :reader %agent-descriptor-supported-tasks)
   (provider-id :initarg :provider-id :initform nil :reader agent-descriptor-provider-id)
   (model :initarg :model :initform nil :reader agent-descriptor-model)
   (system-prompt :initarg :system-prompt :initform nil
                  :reader agent-descriptor-system-prompt)
   (tool-ids :initarg :tool-ids :initform nil :reader %agent-descriptor-tool-ids)
   (max-turns :initarg :max-turns :initform nil :reader agent-descriptor-max-turns)
   (metadata :initarg :metadata :initform nil :reader %agent-descriptor-metadata)
   (content-hash :initarg :content-hash :initform nil
                 :reader agent-descriptor-content-hash))
  (:documentation "Immutable dispatch descriptor for an orchestration agent."))

(defun %descriptor-invalid (reason)
  (error 'invalid-agent-descriptor :reason reason))

(defun %descriptor-symbol-list (values description)
  (unless (and (%proper-list-p values)
               (every (lambda (value) (and value (symbolp value))) values))
    (%descriptor-invalid
     (format nil "~A must be a list of non-NIL symbols, got ~S." description values)))
  (copy-list values))

(defun %descriptor-id-list (values description)
  (unless (and (%proper-list-p values)
               (every (lambda (value)
                        (or (and value (symbolp value))
                            (%orchestration-non-empty-string-p value)))
                      values))
    (%descriptor-invalid
     (format nil "~A must be a list of non-NIL symbols or non-empty strings, got ~S."
             description values)))
  (copy-list values))

(defun %descriptor-canonical-data (descriptor)
  (list :id (agent-descriptor-id descriptor)
        :name (agent-descriptor-name descriptor)
        :agent-type (agent-descriptor-type descriptor)
        :description (agent-descriptor-description descriptor)
        :version (agent-descriptor-version descriptor)
        :capabilities (copy-list (%agent-descriptor-capabilities descriptor))
        :input-schema (%copy-data (%agent-descriptor-input-schema descriptor))
        :output-schema (%copy-data (%agent-descriptor-output-schema descriptor))
        :resource-requirements
        (let ((requirements (%agent-descriptor-resource-requirements descriptor)))
          (cond
            ((typep requirements 'task-resource-requirements)
             (task-resource-requirements-data requirements))
            ((%safe-data-p requirements) (%copy-data requirements))
            (t nil)))
        :supported-tasks (copy-list (%agent-descriptor-supported-tasks descriptor))
        :provider-id (agent-descriptor-provider-id descriptor)
        :model (agent-descriptor-model descriptor)
        :system-prompt (agent-descriptor-system-prompt descriptor)
        :tool-ids (copy-list (%agent-descriptor-tool-ids descriptor))
        :max-turns (agent-descriptor-max-turns descriptor)
        :metadata (%copy-data (%agent-descriptor-metadata descriptor))))

(defmethod initialize-instance :after ((descriptor agent-descriptor) &key)
  (let ((id (agent-descriptor-id descriptor))
        (name (agent-descriptor-name descriptor))
        (description (agent-descriptor-description descriptor))
        (version (agent-descriptor-version descriptor))
        (provider-id (agent-descriptor-provider-id descriptor))
        (model (agent-descriptor-model descriptor))
        (system-prompt (agent-descriptor-system-prompt descriptor))
        (max-turns (agent-descriptor-max-turns descriptor)))
    (unless (and id (symbolp id))
      (%descriptor-invalid
       (format nil "Agent descriptor id must be a non-NIL symbol, got ~S." id)))
    (unless (or (null name) (stringp name))
      (%descriptor-invalid (format nil "Agent descriptor name must be a string, got ~S." name)))
    (unless (stringp description)
      (%descriptor-invalid
       (format nil "Agent descriptor description must be a string, got ~S." description)))
    (unless (and (stringp version) (plusp (length version)))
      (%descriptor-invalid
       (format nil "Agent descriptor version must be a non-empty string, got ~S." version)))
    (unless (or (null provider-id) (and (symbolp provider-id) provider-id))
      (%descriptor-invalid
       (format nil "Agent descriptor provider id must be NIL or a non-NIL symbol, got ~S."
               provider-id)))
    (unless (or (null model) (%orchestration-non-empty-string-p model))
      (%descriptor-invalid
       (format nil "Agent descriptor model must be NIL or a non-empty string, got ~S." model)))
    (unless (or (null system-prompt) (stringp system-prompt))
      (%descriptor-invalid
       (format nil "Agent descriptor system prompt must be NIL or a string, got ~S."
               system-prompt)))
    (unless (or (null max-turns) (and (integerp max-turns) (plusp max-turns)))
      (%descriptor-invalid
       (format nil "Agent descriptor max turns must be NIL or a positive integer, got ~S."
               max-turns)))
    (unless (or (null (%agent-descriptor-input-schema descriptor))
                (%safe-data-p (%agent-descriptor-input-schema descriptor)))
      (%descriptor-invalid "Agent descriptor input-schema must be NIL or safe data."))
    (unless (or (null (%agent-descriptor-output-schema descriptor))
                (%safe-data-p (%agent-descriptor-output-schema descriptor)))
      (%descriptor-invalid "Agent descriptor output-schema must be NIL or safe data."))
    (let ((requirements (%agent-descriptor-resource-requirements descriptor)))
      (unless (or (null requirements)
                  (typep requirements 'task-resource-requirements)
                  (%safe-data-p requirements))
        (%descriptor-invalid
         "Agent descriptor resource-requirements must be NIL, a TASK-RESOURCE-REQUIREMENTS, or safe data.")))
    (setf (slot-value descriptor 'input-schema)
          (%copy-data (%agent-descriptor-input-schema descriptor))
          (slot-value descriptor 'output-schema)
          (%copy-data (%agent-descriptor-output-schema descriptor))
          (slot-value descriptor 'capabilities)
          (%descriptor-symbol-list (%agent-descriptor-capabilities descriptor)
                                   "Agent descriptor capabilities")
          (slot-value descriptor 'supported-tasks)
          (%descriptor-symbol-list (%agent-descriptor-supported-tasks descriptor)
                                   "Agent descriptor supported tasks")
          (slot-value descriptor 'tool-ids)
          (%descriptor-id-list (%agent-descriptor-tool-ids descriptor)
                               "Agent descriptor tool ids")
          (slot-value descriptor 'metadata)
          (%validate-metadata (%agent-descriptor-metadata descriptor)
                              (lambda (reason)
                                (error 'invalid-agent-descriptor :reason reason))))
    (setf (slot-value descriptor 'content-hash)
          (%orchestration-digest (%descriptor-canonical-data descriptor)))))

(defun make-agent-descriptor (&key id name agent-type (description "") (version "1.0.0")
                                   capabilities input-schema output-schema
                                   resource-requirements supported-tasks provider-id model
                                   system-prompt tool-ids max-turns metadata)
  "Create a validated immutable AGENT-DESCRIPTOR."
  (when agent-type
    (unless (or (and agent-type (symbolp agent-type))
                (%orchestration-non-empty-string-p agent-type))
      (%descriptor-invalid
       (format nil "Agent descriptor agent-type must be NIL, a non-NIL symbol, or non-empty string, got ~S."
               agent-type))))
  (make-instance 'agent-descriptor
                 :id id
                 :name (or name (and id (symbolp id) (string-upcase (symbol-name id))))
                 :agent-type agent-type
                 :description description
                 :version version
                 :capabilities capabilities
                 :input-schema input-schema
                 :output-schema output-schema
                 :resource-requirements resource-requirements
                 :supported-tasks supported-tasks
                 :provider-id provider-id
                 :model model
                 :system-prompt system-prompt
                 :tool-ids tool-ids
                 :max-turns max-turns
                 :metadata metadata))

(defun agent-descriptor-capabilities (descriptor)
  "Return a fresh copy of DESCRIPTOR's capability list."
  (check-type descriptor agent-descriptor)
  (copy-list (%agent-descriptor-capabilities descriptor)))

(defun agent-descriptor-supported-tasks (descriptor)
  "Return a fresh copy of DESCRIPTOR's supported task list."
  (check-type descriptor agent-descriptor)
  (copy-list (%agent-descriptor-supported-tasks descriptor)))

(defun agent-descriptor-input-schema (descriptor)
  "Return a fresh copy of DESCRIPTOR's input schema."
  (check-type descriptor agent-descriptor)
  (%copy-data (%agent-descriptor-input-schema descriptor)))

(defun agent-descriptor-output-schema (descriptor)
  "Return a fresh copy of DESCRIPTOR's output schema."
  (check-type descriptor agent-descriptor)
  (%copy-data (%agent-descriptor-output-schema descriptor)))

(defun agent-descriptor-resource-requirements (descriptor)
  "Return DESCRIPTOR's resource requirements."
  (check-type descriptor agent-descriptor)
  (let ((requirements (%agent-descriptor-resource-requirements descriptor)))
    (cond
      ((typep requirements 'task-resource-requirements)
       (task-resource-requirements-from-data
        (task-resource-requirements-data requirements)))
      ((%plist-p requirements)
       (task-resource-requirements-from-data requirements))
      ((%safe-data-p requirements) (%copy-data requirements))
      (t nil))))

(defun agent-descriptor-tool-ids (descriptor)
  "Return a fresh copy of DESCRIPTOR's tool id list."
  (check-type descriptor agent-descriptor)
  (copy-list (%agent-descriptor-tool-ids descriptor)))

(defun agent-descriptor-metadata (descriptor)
  "Return a fresh copy of DESCRIPTOR's metadata plist."
  (check-type descriptor agent-descriptor)
  (copy-list (%agent-descriptor-metadata descriptor)))

(defun agent-descriptor-data (descriptor)
  "Return a portable plist representation of DESCRIPTOR."
  (check-type descriptor agent-descriptor)
  (append (%descriptor-canonical-data descriptor)
          (list :content-hash (agent-descriptor-content-hash descriptor))))

(defun agent-descriptor-from-data (data)
  "Build a descriptor from DATA, verifying an optional stored content hash."
  (unless (%plist-p data)
    (%descriptor-invalid (format nil "Agent descriptor data must be a plist, got ~S." data)))
  (let ((descriptor
          (make-agent-descriptor
           :id (getf data :id)
           :name (getf data :name nil)
           :agent-type (getf data :agent-type nil)
           :description (getf data :description "")
           :version (getf data :version "1.0.0")
           :capabilities (getf data :capabilities nil)
           :input-schema (getf data :input-schema nil)
           :output-schema (getf data :output-schema nil)
           :resource-requirements (getf data :resource-requirements nil)
           :supported-tasks (getf data :supported-tasks nil)
           :provider-id (getf data :provider-id nil)
           :model (getf data :model nil)
           :system-prompt (getf data :system-prompt nil)
           :tool-ids (getf data :tool-ids nil)
           :max-turns (getf data :max-turns nil)
           :metadata (getf data :metadata nil))))
    (let ((expected (getf data :content-hash)))
      (when (and expected
                 (not (string= expected (agent-descriptor-content-hash descriptor))))
        (%descriptor-invalid "Agent descriptor data content hash does not match.")))
    descriptor))

(defun agent-descriptor-valid-p (descriptor)
  "Return true when DESCRIPTOR's content hash matches its normalized content."
  (and (typep descriptor 'agent-descriptor)
       (string= (agent-descriptor-content-hash descriptor)
                (%orchestration-digest (%descriptor-canonical-data descriptor)))))

;;; Agent descriptor registry

(defclass agent-descriptor-registry ()
  ((descriptors :initform (make-hash-table :test #'equal)
                :reader %descriptor-registry-table)
   (versions :initform (make-hash-table :test #'eq)
             :reader %descriptor-registry-versions)
   (order :initform '() :accessor %descriptor-registry-order)
   (lock :initform (make-lock :name "agent-descriptor-registry")
         :reader %descriptor-registry-lock))
  (:documentation "Thread-safe versioned registry of orchestration agent descriptors."))

(defun make-agent-descriptor-registry (&key descriptors)
  "Create an agent descriptor registry seeded with DESCRIPTORS."
  (let ((registry (make-instance 'agent-descriptor-registry)))
    (dolist (descriptor descriptors registry)
      (register-agent-descriptor registry descriptor))))

(defun register-agent-descriptor (registry descriptor)
  "Register DESCRIPTOR in REGISTRY; identical duplicates are idempotent."
  (check-type registry agent-descriptor-registry)
  (check-type descriptor agent-descriptor)
  (let ((id (agent-descriptor-id descriptor))
        (version (agent-descriptor-version descriptor)))
    (with-lock ((%descriptor-registry-lock registry))
      (let* ((key (list id version))
             (existing (gethash key (%descriptor-registry-table registry))))
        (when existing
          (if (string= (agent-descriptor-content-hash existing)
                       (agent-descriptor-content-hash descriptor))
              (return-from register-agent-descriptor existing)
              (error 'duplicate-agent-descriptor :id id :version version)))
        (setf (gethash key (%descriptor-registry-table registry)) descriptor)
        (unless (member key (%descriptor-registry-order registry) :test #'equal)
          (setf (%descriptor-registry-order registry)
                (append (%descriptor-registry-order registry) (list key))))
        (let ((versions (gethash id (%descriptor-registry-versions registry))))
          (unless (member version versions :test #'string=)
            (setf (gethash id (%descriptor-registry-versions registry))
                  (append versions (list version)))))
        descriptor))))

(defun unregister-agent-descriptor (registry id &key version)
  "Remove descriptor ID (optionally only VERSION) and return removed descriptors."
  (check-type registry agent-descriptor-registry)
  (with-lock ((%descriptor-registry-lock registry))
    (let ((removed '()))
      (dolist (key (copy-list (%descriptor-registry-order registry)))
        (when (and (eq id (first key))
                   (or (null version) (string= version (second key))))
          (let ((descriptor (gethash key (%descriptor-registry-table registry))))
            (when descriptor
              (remhash key (%descriptor-registry-table registry))
              (push descriptor removed)))
          (setf (%descriptor-registry-order registry)
                (remove key (%descriptor-registry-order registry) :test #'equal))))
      (let ((remaining (loop for key in (%descriptor-registry-order registry)
                             when (eq id (first key))
                               collect (second key))))
        (if remaining
            (setf (gethash id (%descriptor-registry-versions registry)) remaining)
            (remhash id (%descriptor-registry-versions registry))))
      (nreverse removed))))

(defun %latest-descriptor-version (versions)
  (when versions
    (reduce (lambda (left right)
              (if (>= (compare-versions left right) 0) left right))
            versions)))

(defun find-agent-descriptor (registry id &key version)
  "Return the latest (or exact VERSION) descriptor for ID, or NIL."
  (check-type registry agent-descriptor-registry)
  (with-lock ((%descriptor-registry-lock registry))
    (let ((effective-version
            (or version
                (%latest-descriptor-version
                 (gethash id (%descriptor-registry-versions registry))))))
      (and effective-version
           (gethash (list id effective-version)
                    (%descriptor-registry-table registry))))))

(defun list-agent-descriptors (registry &key id)
  "Return descriptors in registration order, optionally filtered by ID."
  (check-type registry agent-descriptor-registry)
  (with-lock ((%descriptor-registry-lock registry))
    (loop for key in (%descriptor-registry-order registry)
          for descriptor = (gethash key (%descriptor-registry-table registry))
          when (and descriptor (or (null id) (eq id (first key))))
            collect descriptor)))

(defun agent-descriptor-registry-ids (registry)
  "Return unique registered descriptor ids in first-registration order."
  (let ((seen '()))
    (dolist (descriptor (list-agent-descriptors registry) (nreverse seen))
      (let ((id (agent-descriptor-id descriptor)))
        (unless (member id seen :test #'eq)
          (push id seen))))))

(defun discover-agent-descriptors (registry &key capabilities task-type)
  "Return latest descriptors matching all CAPABILITIES and optional TASK-TYPE."
  (let ((ids (agent-descriptor-registry-ids registry)))
    (loop for id in ids
          for descriptor = (find-agent-descriptor registry id)
          when (and descriptor
                    (or (null capabilities)
                        (every (lambda (capability)
                                 (member capability
                                         (agent-descriptor-capabilities descriptor)
                                         :test #'eq))
                               capabilities))
                    (or (null task-type)
                        (member task-type
                                (agent-descriptor-supported-tasks descriptor)
                                :test #'eq)))
            collect descriptor)))

(defmethod definition-descriptor-of ((descriptor agent-descriptor))
  (let ((metadata (agent-descriptor-metadata descriptor)))
    (make-definition-descriptor
     :id (agent-descriptor-id descriptor)
     :kind :agent
     :version (agent-descriptor-version descriptor)
     :schema :agent-descriptor-v1
     :source (or (getf metadata :source) :builtin)
     :owner :orchestration
     :status :active
     :metadata metadata
     :content (%descriptor-canonical-data descriptor))))
