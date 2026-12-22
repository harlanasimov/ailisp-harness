(in-package #:ailh-agent-lifecycle)

(defun %valid-id-p (value)
  (or (and (stringp value) (plusp (length value)))
      (and (symbolp value) value)))

(defun %id-string (value)
  (cond
    ((stringp value) value)
    ((symbolp value) (symbol-name value))
    (t (princ-to-string value))))

(defun %valid-version-p (value)
  (and (stringp value)
       (plusp (length value))
       (every (lambda (character)
                (or (digit-char-p character) (char= character #\.)))
              value)
       (not (char= (char value 0) #\.))
       (not (char= (char value (1- (length value))) #\.))
       (not (search ".." value))))

(defun %proper-plist-p (value)
  (and (listp value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %copy-data (value)
  (cond
    ((stringp value) (copy-seq value))
    ((consp value) (cons (%copy-data (car value)) (%copy-data (cdr value))))
    (t value)))

(defclass agent-definition ()
  ((id :initarg :id :reader agent-definition-id)
   (name :initarg :name :reader agent-definition-name)
   (version :initarg :version :initform +ailisp-harness-version+ :reader agent-definition-version)
   (description :initarg :description :initform nil
                :reader agent-definition-description)
   (instructions :initarg :instructions :initform nil
                 :reader agent-definition-instructions)
   (model-policy :initarg :model-policy :initform nil
                 :reader agent-definition-model-policy)
   (tools :initarg :tools :initform nil :reader agent-definition-tools)
   (skills :initarg :skills :initform nil :reader agent-definition-skills)
   (capabilities :initarg :capabilities :initform nil
                 :reader agent-definition-capabilities)
   (supported-tasks :initarg :supported-tasks :initform nil
                    :reader agent-definition-supported-tasks)
   (context-policy :initarg :context-policy :initform nil
                   :reader agent-definition-context-policy)
   (execution-policy :initarg :execution-policy :initform nil
                     :reader agent-definition-execution-policy)
   (handoff-policy :initarg :handoff-policy :initform nil
                   :reader agent-definition-handoff-policy)
   (middleware :initarg :middleware :initform nil
               :reader agent-definition-middleware)
   (metadata :initarg :metadata :initform nil
             :reader agent-definition-metadata)
   (content-hash :initarg :content-hash :initform nil
                 :reader agent-definition-content-hash))
  (:documentation "Immutable, versioned definition of an agent.

Instances are configured by definitions but retain separate runtime state."))

(defun agent-definition-data (definition)
  "Return a portable plist representation of DEFINITION."
  (check-type definition agent-definition)
  (list :id (agent-definition-id definition)
        :name (agent-definition-name definition)
        :version (agent-definition-version definition)
        :description (agent-definition-description definition)
        :instructions (agent-definition-instructions definition)
        :model-policy (%copy-data (agent-definition-model-policy definition))
        :tools (%copy-data (agent-definition-tools definition))
        :skills (%copy-data (agent-definition-skills definition))
        :capabilities (%copy-data (agent-definition-capabilities definition))
        :supported-tasks (%copy-data (agent-definition-supported-tasks definition))
        :context-policy (%copy-data (agent-definition-context-policy definition))
        :execution-policy (%copy-data (agent-definition-execution-policy definition))
        :handoff-policy (%copy-data (agent-definition-handoff-policy definition))
        :middleware (mapcar (lambda (middleware)
                              (list :name (agent-middleware-name middleware)
                                    :order (agent-middleware-order middleware)))
                            (agent-definition-middleware definition))
        :metadata (%copy-data (agent-definition-metadata definition))))

(defun %definition-canonical-data (definition)
  (let ((data (agent-definition-data definition)))
    (remf data :middleware)
    data))

(defmethod initialize-instance :after ((definition agent-definition) &key)
  (let ((id (agent-definition-id definition))
        (name (agent-definition-name definition))
        (version (agent-definition-version definition))
        (description (agent-definition-description definition))
        (instructions (agent-definition-instructions definition))
        (model-policy (agent-definition-model-policy definition))
        (tools (agent-definition-tools definition))
        (skills (agent-definition-skills definition))
        (capabilities (agent-definition-capabilities definition))
        (supported-tasks (agent-definition-supported-tasks definition))
        (context-policy (agent-definition-context-policy definition))
        (execution-policy (agent-definition-execution-policy definition))
        (handoff-policy (agent-definition-handoff-policy definition))
        (middleware (agent-definition-middleware definition))
        (metadata (agent-definition-metadata definition)))
    (unless (%valid-id-p id)
      (error 'invalid-agent-definition
             :reason (format nil "Definition id must be a non-empty string or symbol, got ~S." id)))
    (unless (and (stringp name) (plusp (length name)))
      (error 'invalid-agent-definition
             :reason (format nil "Definition name must be a non-empty string, got ~S." name)))
    (unless (%valid-version-p version)
      (error 'invalid-agent-definition
             :reason (format nil "Definition version must be a dotted numeric string, got ~S."
                             version)))
    (unless (or (null description) (stringp description))
      (error 'invalid-agent-definition
             :reason "Definition description must be NIL or a string."))
    (unless (or (null instructions) (stringp instructions))
      (error 'invalid-agent-definition
             :reason "Definition instructions must be NIL or a string."))
    (dolist (entry (list (cons model-policy "model policy")
                         (cons context-policy "context policy")
                         (cons execution-policy "execution policy")
                         (cons handoff-policy "handoff policy")
                         (cons metadata "metadata")))
      (unless (or (null (car entry)) (%proper-plist-p (car entry)))
        (error 'invalid-agent-definition
               :reason (format nil "Definition ~A must be NIL or a property list."
                               (cdr entry)))))
    (dolist (entry (list (cons tools "tools") (cons skills "skills")
                         (cons capabilities "capabilities")
                         (cons supported-tasks "supported tasks")))
      (unless (or (null (car entry)) (listp (car entry)))
        (error 'invalid-agent-definition
               :reason (format nil "Definition ~A must be NIL or a list." (cdr entry)))))
    (unless (or (null middleware)
                (every (lambda (item) (typep item 'agent-middleware)) middleware))
      (error 'invalid-agent-definition
             :reason "Definition middleware must be NIL or a list of AGENT-MIDDLEWARE."))
    (setf (slot-value definition 'model-policy) (%copy-data model-policy)
          (slot-value definition 'tools) (%copy-data tools)
          (slot-value definition 'skills) (%copy-data skills)
          (slot-value definition 'capabilities) (%copy-data capabilities)
          (slot-value definition 'supported-tasks) (%copy-data supported-tasks)
          (slot-value definition 'context-policy) (%copy-data context-policy)
          (slot-value definition 'execution-policy) (%copy-data execution-policy)
          (slot-value definition 'handoff-policy) (%copy-data handoff-policy)
          (slot-value definition 'middleware) (copy-list middleware)
          (slot-value definition 'metadata) (%copy-data metadata))
    (unless (agent-definition-content-hash definition)
      (setf (slot-value definition 'content-hash)
            (persistence-digest (%definition-canonical-data definition))))))

(defun make-agent-definition (&key id name (version +ailisp-harness-version+) description instructions
                                   model-policy tools skills capabilities
                                   supported-tasks context-policy execution-policy
                                   handoff-policy middleware metadata content-hash)
  "Create an immutable, versioned AGENT-DEFINITION."
  (make-instance 'agent-definition
                 :id id :name name :version version :description description
                 :instructions instructions :model-policy model-policy
                 :tools tools :skills skills :capabilities capabilities
                 :supported-tasks supported-tasks
                 :context-policy context-policy :execution-policy execution-policy
                 :handoff-policy handoff-policy :middleware middleware
                 :metadata metadata :content-hash content-hash))

(defun agent-definition-snapshot-id (definition)
  "Return the deterministic definition snapshot id for DEFINITION."
  (check-type definition agent-definition)
  (format nil "agent-definition-~A" (agent-definition-content-hash definition)))

(defun agent-definition-valid-p (definition)
  "Return T when DEFINITION is a structurally valid AGENT-DEFINITION."
  (and (typep definition 'agent-definition)
       (handler-case
           (and (stringp (agent-definition-content-hash definition))
                (string= (agent-definition-content-hash definition)
                         (persistence-digest (%definition-canonical-data definition))))
         (error () nil))))

(defun agent-definition-from-data (data)
  "Reconstruct an AGENT-DEFINITION from portable plist DATA."
  (unless (%proper-plist-p data)
    (error 'invalid-agent-definition
           :reason "Agent definition data must be a property list."))
  (make-agent-definition
   :id (getf data :id)
   :name (getf data :name)
   :version (or (getf data :version) +ailisp-harness-version+)
   :description (getf data :description)
   :instructions (getf data :instructions)
   :model-policy (getf data :model-policy)
   :tools (getf data :tools)
   :skills (getf data :skills)
   :capabilities (getf data :capabilities)
   :supported-tasks (getf data :supported-tasks)
   :context-policy (getf data :context-policy)
   :execution-policy (getf data :execution-policy)
   :handoff-policy (getf data :handoff-policy)
   :metadata (getf data :metadata)
   :content-hash (getf data :content-hash)))

(defmethod definition-descriptor-of ((definition agent-definition))
  (let ((metadata (agent-definition-metadata definition)))
    (make-definition-descriptor
     :id (agent-definition-id definition)
     :kind :agent
     :version (agent-definition-version definition)
     :schema :agent-definition-v1
     :source (or (getf metadata :source) :builtin)
     :owner :agent-lifecycle
     :status :active
     :metadata metadata
     :content (agent-definition-data definition))))
