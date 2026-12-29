(in-package #:ailh-skills)

;;; RFC-0022 agent-facing capability composition, dependency graph, and lock

(defclass capability-requirement ()
  ((id :initarg :id :reader capability-requirement-id)
   (kind :initarg :kind :initform :capability
         :reader capability-requirement-kind)
   (version-constraint :initarg :version-constraint :initform nil
                       :reader capability-requirement-version-constraint)
   (required-p :initarg :required-p :initform t
               :reader capability-requirement-required-p)
   (permissions :initarg :permissions :initform nil
                :reader capability-requirement-permissions)
   (capabilities :initarg :capabilities :initform nil
                 :reader capability-requirement-capabilities)
   (metadata :initarg :metadata :initform nil
             :reader capability-requirement-metadata))
  (:documentation "Declared requirement for a skill, tool, workflow, plugin, or capability.

Requirements never grant authorization or permissions."))

(defun %validate-requirement-kind (kind)
  (unless (member kind '(:skill :tool :workflow :plugin :provider :capability
                        :external-service :dependency)
                  :test #'eq)
    (error 'invalid-capability-bundle
           :reason (format nil "Unsupported capability requirement kind ~S." kind)))
  kind)

(defun make-capability-requirement
    (&key id (kind :capability) version-constraint (required-p t)
          permissions capabilities metadata)
  "Create and validate a CAPABILITY-REQUIREMENT."
  (unless (and id (symbolp id))
    (error 'invalid-capability-bundle
           :reason (format nil "Requirement id must be a non-nil symbol, got ~S." id)))
  (%validate-requirement-kind kind)
  (when (and version-constraint
             (not (and (stringp version-constraint)
                       (plusp (length version-constraint)))))
    (error 'invalid-capability-bundle
           :reason "Requirement version constraint must be a non-empty string."))
  (make-instance 'capability-requirement
                 :id id
                 :kind kind
                 :version-constraint version-constraint
                 :required-p (not (null required-p))
                 :permissions (%validate-optional-symbol-list
                               permissions "Requirement permissions")
                 :capabilities (%validate-optional-symbol-list
                                capabilities "Requirement capabilities")
                 :metadata (%validate-optional-plist
                            metadata "Requirement metadata")))

(defun capability-requirement-data (requirement)
  (list :id (capability-requirement-id requirement)
        :kind (capability-requirement-kind requirement)
        :version-constraint
        (capability-requirement-version-constraint requirement)
        :required-p (capability-requirement-required-p requirement)
        :permissions (copy-list (capability-requirement-permissions requirement))
        :capabilities
        (copy-list (capability-requirement-capabilities requirement))
        :metadata (copy-list (capability-requirement-metadata requirement))))

(defun capability-requirement-from-data (data)
  (unless (%proper-plist-p data)
    (error 'invalid-capability-bundle
           :reason "Requirement data must be a property list."))
  (make-capability-requirement
   :id (getf data :id)
   :kind (or (getf data :kind) :capability)
   :version-constraint (getf data :version-constraint)
   :required-p (if (member :required-p data) (getf data :required-p) t)
   :permissions (getf data :permissions)
   :capabilities (getf data :capabilities)
   :metadata (getf data :metadata)))

(defun %capability-id (value)
  (if (and value (symbolp value) (not (keywordp value)))
      (intern (string-upcase (symbol-name value)) :keyword)
      value))

(defun %coerce-capability-requirement (value)
  (cond ((typep value 'capability-requirement) value)
        ((symbolp value)
         (make-capability-requirement :id (%capability-id value)
                                      :kind :capability))
        ((%proper-plist-p value)
         (let ((copy (copy-list value)))
           (when (getf copy :id)
             (setf (getf copy :id) (%capability-id (getf copy :id))))
           (apply #'make-capability-requirement copy)))
        ((and (listp value) (symbolp (first value)))
         (make-capability-requirement
          :id (%capability-id (first value))
          :version-constraint (second value)))
        (t (error 'invalid-capability-bundle
                  :reason (format nil "Cannot coerce capability requirement ~S."
                                  value)))))

(defun %coerce-capability-requirements (values)
  (mapcar #'%coerce-capability-requirement values))

(defclass capability-bundle ()
  ((id :initarg :id :reader bundle-id)
   (name :initarg :name :reader bundle-name)
   (version :initarg :version :initform "1.0.0" :reader bundle-version)
   (description :initarg :description :initform "" :reader bundle-description)
   (skills :initarg :skills :initform nil :reader bundle-skills)
   (tools :initarg :tools :initform nil :reader bundle-tools)
   (workflows :initarg :workflows :initform nil :reader bundle-workflows)
   (dependencies :initarg :dependencies :initform nil :reader bundle-dependencies)
   (capability-requirements :initarg :capability-requirements :initform nil
                            :reader bundle-capability-requirements)
   (constraints :initarg :constraints :initform nil :reader bundle-constraints)
   (metadata :initarg :metadata :initform nil :reader bundle-metadata))
  (:documentation "Agent-facing Skill Capability Bundle over skills/tools/workflows.

This is a domain declaration, not an RFC-0005 runtime Composition Plan/Lock
Manifest, and it never grants permissions."))

(defun make-capability-bundle
    (&key id (name nil name-supplied-p) (version "1.0.0") (description "")
          skills tools workflows dependencies capability-requirements
          constraints metadata)
  "Create and validate an agent-facing CAPABILITY-BUNDLE."
  (unless (and id (symbolp id))
    (error 'invalid-capability-bundle
           :reason (format nil "Bundle id must be a non-nil symbol, got ~S." id)))
  (handler-case (%parse-version version)
    (skill-error (condition)
      (error 'invalid-capability-bundle
             :reason (format nil "Invalid bundle version: ~A" condition))))
  (unless (stringp description)
    (error 'invalid-capability-bundle
           :reason "Bundle description must be a string."))
  (let ((effective-name (if name-supplied-p name (symbol-name id))))
    (unless (and (stringp effective-name) (plusp (length effective-name)))
      (error 'invalid-capability-bundle
             :reason "Bundle name must be a non-empty string."))
    (make-instance 'capability-bundle
                   :id id
                   :name effective-name
                   :version version
                   :description description
                   :skills (%validate-optional-symbol-list skills "Bundle skills")
                   :tools (%validate-optional-symbol-list tools "Bundle tools")
                   :workflows
                   (%validate-optional-symbol-list workflows "Bundle workflows")
                   :dependencies
                   (if dependencies (copy-tree dependencies) nil)
                   :capability-requirements
                   (%coerce-capability-requirements capability-requirements)
                   :constraints (if constraints (copy-tree constraints) nil)
                   :metadata (%validate-optional-plist metadata "Bundle metadata"))))

(defun capability-bundle-data (bundle)
  "Return a normalized plist representation of BUNDLE."
  (check-type bundle capability-bundle)
  (list :id (bundle-id bundle)
        :name (bundle-name bundle)
        :version (bundle-version bundle)
        :description (bundle-description bundle)
        :skills (copy-list (bundle-skills bundle))
        :tools (copy-list (bundle-tools bundle))
        :workflows (copy-list (bundle-workflows bundle))
        :dependencies (copy-tree (bundle-dependencies bundle))
        :capability-requirements
        (mapcar #'capability-requirement-data
                (bundle-capability-requirements bundle))
        :constraints (copy-tree (bundle-constraints bundle))
        :metadata (copy-list (bundle-metadata bundle))))

(defun capability-bundle-from-data (data)
  (unless (%proper-plist-p data)
    (error 'invalid-capability-bundle
           :reason "Bundle data must be a property list."))
  (make-capability-bundle
   :id (getf data :id)
   :name (getf data :name)
   :version (or (getf data :version) "1.0.0")
   :description (or (getf data :description) "")
   :skills (getf data :skills)
   :tools (getf data :tools)
   :workflows (getf data :workflows)
   :dependencies (getf data :dependencies)
   :capability-requirements
   (mapcar #'capability-requirement-from-data
           (getf data :capability-requirements))
   :constraints (getf data :constraints)
   :metadata (getf data :metadata)))

(defclass capability-graph-node ()
  ((id :initarg :id :reader capability-graph-node-id)
   (kind :initarg :kind :initform :capability
         :reader capability-graph-node-kind)
   (version :initarg :version :initform nil
            :reader capability-graph-node-version)
   (metadata :initarg :metadata :initform nil
             :reader capability-graph-node-metadata)))

(defclass capability-graph-edge ()
  ((from :initarg :from :reader capability-graph-edge-from)
   (to :initarg :to :reader capability-graph-edge-to)
   (kind :initarg :kind :initform :depends-on
         :reader capability-graph-edge-kind)))

(defclass capability-graph ()
  ((nodes :initform '() :accessor capability-graph-nodes)
   (edges :initform '() :accessor capability-graph-edges))
  (:documentation "Directed capability dependency graph for RFC-0022 composition."))

(defun make-capability-graph (&key nodes edges)
  "Create a CAPABILITY-GRAPH from NODES and EDGES."
  (let ((graph (make-instance 'capability-graph)))
    (dolist (node nodes graph)
      (capability-graph-add-node graph node))
    (dolist (edge edges graph)
      (capability-graph-add-edge graph edge))))

(defun capability-graph-add-node (graph node)
  "Add NODE to GRAPH and return it."
  (check-type graph capability-graph)
  (let ((value (cond ((typep node 'capability-graph-node) node)
                     ((%proper-plist-p node)
                      (make-instance 'capability-graph-node
                                     :id (getf node :id)
                                     :kind (or (getf node :kind) :capability)
                                     :version (getf node :version)
                                     :metadata (getf node :metadata)))
                     (t (error 'invalid-capability-bundle
                               :reason (format nil "Invalid graph node ~S." node))))))
    (unless (find (capability-graph-node-id value)
                  (capability-graph-nodes graph)
                  :key #'capability-graph-node-id :test #'eq)
      (push value (capability-graph-nodes graph)))
    value))

(defun capability-graph-add-edge (graph edge)
  "Add EDGE to GRAPH and return it."
  (check-type graph capability-graph)
  (let ((value (cond ((typep edge 'capability-graph-edge) edge)
                     ((%proper-plist-p edge)
                      (make-instance 'capability-graph-edge
                                     :from (getf edge :from)
                                     :to (getf edge :to)
                                     :kind (or (getf edge :kind) :depends-on)))
                     (t (error 'invalid-capability-bundle
                               :reason (format nil "Invalid graph edge ~S." edge))))))
    (push value (capability-graph-edges graph))
    value))

(defun capability-graph-data (graph)
  (check-type graph capability-graph)
  (list :nodes (mapcar (lambda (node)
                         (list :id (capability-graph-node-id node)
                               :kind (capability-graph-node-kind node)
                               :version (capability-graph-node-version node)
                               :metadata (copy-list
                                          (capability-graph-node-metadata node))))
                       (capability-graph-nodes graph))
        :edges (mapcar (lambda (edge)
                         (list :from (capability-graph-edge-from edge)
                               :to (capability-graph-edge-to edge)
                               :kind (capability-graph-edge-kind edge)))
                       (capability-graph-edges graph))))

(defun capability-graph-circular-p (graph)
  "Return true when GRAPH contains a dependency cycle."
  (check-type graph capability-graph)
  (let ((edges (capability-graph-edges graph))
        (visiting (make-hash-table :test #'eq))
        (visited (make-hash-table :test #'eq)))
    (labels ((dependencies (id)
               (loop for edge in edges
                     when (eq (capability-graph-edge-from edge) id)
                       collect (capability-graph-edge-to edge)))
             (visit (node)
               (when (gethash node visiting)
                 (return-from visit t))
               (when (gethash node visited)
                 (return-from visit nil))
               (setf (gethash node visiting) t)
               (when (some #'visit (dependencies node))
                 (return-from visit t))
               (remhash node visiting)
               (setf (gethash node visited) t)
               nil))
      (some #'visit
            (remove-duplicates
             (append (mapcar #'capability-graph-node-id
                             (capability-graph-nodes graph))
                     (mapcar #'capability-graph-edge-from edges)
                     (mapcar #'capability-graph-edge-to edges))
             :test #'eq)))))

(defclass capability-dependency-lock ()
  ((lock-version :initarg :lock-version :initform 1
                 :reader capability-lock-version)
   (bundle-id :initarg :bundle-id :reader capability-lock-bundle-id)
   (bundle-version :initarg :bundle-version
                   :reader capability-lock-bundle-version)
   (entries :initarg :entries :initform nil :reader capability-lock-entries)
   (lock-hash :initarg :lock-hash :initform nil :reader capability-lock-hash)
   (created-at :initarg :created-at :initform nil
               :reader capability-lock-created-at)
   (metadata :initarg :metadata :initform nil
             :reader capability-lock-metadata))
  (:documentation "Immutable domain dependency lock for a capability composition."))

(defun make-capability-dependency-lock
    (&key (lock-version 1) bundle-id bundle-version entries lock-hash created-at
          metadata)
  "Create and validate a CAPABILITY-DEPENDENCY-LOCK."
  (unless (and (integerp lock-version) (plusp lock-version))
    (error 'invalid-capability-bundle
           :reason "Lock version must be a positive integer."))
  (let* ((normalized-entries
           (mapcar (lambda (entry)
                     (cond ((typep entry 'capability-requirement)
                            (capability-requirement-data entry))
                           ((%proper-plist-p entry) (copy-tree entry))
                           (t (error 'invalid-capability-bundle
                                     :reason
                                     (format nil "Invalid lock entry ~S." entry)))))
                   entries))
         (effective-hash
           (or lock-hash
               (sha256-hex
                (list :bundle-id bundle-id
                      :bundle-version bundle-version
                      :entries normalized-entries)))))
    (make-instance 'capability-dependency-lock
                   :lock-version lock-version
                   :bundle-id bundle-id
                   :bundle-version bundle-version
                   :entries normalized-entries
                   :lock-hash effective-hash
                   :created-at created-at
                   :metadata (if metadata (copy-list metadata) nil))))

(defun capability-dependency-lock-data (lock)
  (check-type lock capability-dependency-lock)
  (list :lock-version (capability-lock-version lock)
        :bundle-id (capability-lock-bundle-id lock)
        :bundle-version (capability-lock-bundle-version lock)
        :entries (copy-tree (capability-lock-entries lock))
        :lock-hash (capability-lock-hash lock)
        :created-at (capability-lock-created-at lock)
        :metadata (copy-list (capability-lock-metadata lock))))

(defun capability-dependency-lock-from-data (data)
  (unless (%proper-plist-p data)
    (error 'invalid-capability-bundle
           :reason "Dependency lock data must be a property list."))
  (make-capability-dependency-lock
   :lock-version (or (getf data :lock-version) 1)
   :bundle-id (getf data :bundle-id)
   :bundle-version (getf data :bundle-version)
   :entries (getf data :entries)
   :lock-hash (getf data :lock-hash)
   :created-at (getf data :created-at)
   :metadata (getf data :metadata)))

(defclass capability-composition ()
  ((id :initarg :id :initform nil :reader capability-composition-id)
   (bundles :initarg :bundles :initform nil :reader capability-composition-bundles)
   (skills :initarg :skills :initform nil :reader capability-composition-skills)
   (tools :initarg :tools :initform nil :reader capability-composition-tools)
   (workflows :initarg :workflows :initform nil
              :reader capability-composition-workflows)
   (requirements :initarg :requirements :initform nil
                 :reader capability-composition-requirements)
   (dependencies :initarg :dependencies :initform nil
                 :reader capability-composition-dependencies)
   (graph :initarg :graph :initform nil :reader capability-composition-graph)
   (dependency-lock :initarg :dependency-lock :initform nil
                    :accessor capability-composition-dependency-lock)
   (constraints :initarg :constraints :initform nil
                :reader capability-composition-constraints)
   (metadata :initarg :metadata :initform nil
             :reader capability-composition-metadata))
  (:documentation "Domain composition result for skills/tools/workflows.

Not an RFC-0005 runtime Composition Plan or Composition Lock Manifest."))

(defun make-capability-composition (&key id bundles skills tools workflows
                                         requirements dependencies graph
                                         dependency-lock constraints metadata)
  "Create and validate a CAPABILITY-COMPOSITION."
  (make-instance 'capability-composition
                 :id id
                 :bundles (copy-list bundles)
                 :skills (%validate-optional-symbol-list skills "Composition skills")
                 :tools (%validate-optional-symbol-list tools "Composition tools")
                 :workflows
                 (%validate-optional-symbol-list workflows
                                                 "Composition workflows")
                 :requirements (%coerce-capability-requirements requirements)
                 :dependencies (if dependencies (copy-tree dependencies) nil)
                 :graph graph
                 :dependency-lock dependency-lock
                 :constraints (if constraints (copy-tree constraints) nil)
                 :metadata (%validate-optional-plist metadata
                                                    "Composition metadata")))

(defun %dependency-entry-plist (dependency)
  (cond ((typep dependency 'capability-requirement)
         (capability-requirement-data dependency))
        ((symbolp dependency)
         (list :id dependency :kind :dependency :required-p t))
        ((%proper-plist-p dependency)
         (list :id (or (getf dependency :id) (getf dependency :name))
               :kind (or (getf dependency :kind) :dependency)
               :version-constraint (or (getf dependency :version-constraint)
                                       (getf dependency :version))
               :required-p (if (member :required-p dependency)
                               (getf dependency :required-p)
                               t)
               :permissions (getf dependency :permissions)
               :capabilities (getf dependency :capabilities)
               :metadata (getf dependency :metadata)))
        ((and (consp dependency) (symbolp (first dependency)))
         (list :id (first dependency)
               :kind :dependency
               :version-constraint (second dependency)
               :required-p t))
        (t (error 'invalid-capability-bundle
                  :reason (format nil "Invalid dependency declaration ~S."
                                  dependency)))))

(defun %component-plist (component)
  (cond ((typep component 'capability-requirement)
         (list :kind :requirement
               :id (capability-requirement-id component)
               :version (capability-requirement-version-constraint component)
               :permissions (capability-requirement-permissions component)
               :capabilities (capability-requirement-capabilities component)
               :object component))
        ((typep component 'capability-bundle)
         (list :kind :bundle
               :id (bundle-id component)
               :version (bundle-version component)
               :object component))
        ((typep component 'skill)
         (list :kind :skill
               :id (skill-id component)
               :version (skill-version component)
               :permissions (getf (skill-requirements component)
                                  :permissions)
               :capabilities (getf (skill-requirements component)
                                   :capabilities)
               :object component))
        ((typep component 'ailh-tools:tool-definition)
         (list :kind :tool
               :id (ailh-tools:tool-definition-id component)
               :version (ailh-tools:tool-definition-version component)
               :capabilities
               (ailh-tools:tool-definition-required-capabilities component)
               :object component))
        ((symbolp component)
         (list :kind :requirement :id component :object nil))
        ((%proper-plist-p component)
         (let ((object (or (getf component :skill)
                           (getf component :tool)
                           (getf component :bundle))))
           (cond ((typep object 'capability-bundle)
                  (list :kind :bundle :id (bundle-id object)
                        :version (bundle-version object) :object object))
                 ((typep object 'skill)
                  (list :kind :skill :id (skill-id object)
                        :version (skill-version object) :object object))
                 (t
                  (list :kind (or (getf component :kind) :requirement)
                        :id (or (getf component :id) (getf component :name))
                        :version (or (getf component :version)
                                     (getf component :version-constraint))
                        :permissions (getf component :permissions)
                        :capabilities (getf component :capabilities)
                        :object object)))))
        (t (error 'invalid-capability-bundle
                  :reason (format nil "Unsupported composition component ~S."
                                  component)))))

(defun %merge-symbols (&rest lists)
  (remove-duplicates (apply #'append lists) :test #'eq))

(defun %merge-lists (lists)
  (remove-duplicates (apply #'append lists) :test #'eq))

(defgeneric compose-capabilities (engine components &optional context)
  (:documentation "Compose agent-facing components into a CAPABILITY-COMPOSITION.

Validates dependency cycles, duplicate/conflicting tools, version pins, and
declared requirements without granting permissions or runtime activation."))

(defmethod compose-capabilities (engine components &optional context)
  (declare (ignore engine))
  (let* ((context (if (%proper-plist-p context) context nil))
         (component-data (mapcar #'%component-plist components))
         (bundles (remove-if-not
                   (lambda (object) (typep object 'capability-bundle))
                   (mapcar (lambda (entry) (getf entry :object))
                           component-data)))
         (skills (%merge-lists
                  (append (mapcar (lambda (bundle)
                                    (copy-list (bundle-skills bundle)))
                                  bundles)
                          (loop for entry in component-data
                                when (eq (getf entry :kind) :skill)
                                  collect (list (getf entry :id))))))
         (tools (%merge-lists
                 (append (mapcar (lambda (bundle)
                                   (copy-list (bundle-tools bundle)))
                                 bundles)
                         (loop for entry in component-data
                               when (eq (getf entry :kind) :tool)
                                 collect (list (getf entry :id))))))
         (workflows (%merge-lists
                     (append (mapcar (lambda (bundle)
                                       (copy-list (bundle-workflows bundle)))
                                     bundles)
                             (loop for entry in component-data
                                   when (eq (getf entry :kind) :workflow)
                                     collect (list (getf entry :id))))))
         (requirements
           (append
            (mapcan (lambda (bundle)
                      (copy-list (bundle-capability-requirements bundle)))
                    bundles)
            (loop for entry in component-data
                  when (eq (getf entry :kind) :requirement)
                    collect (if (typep (getf entry :object)
                                       'capability-requirement)
                                (getf entry :object)
                                (make-capability-requirement
                                 :id (getf entry :id)
                                 :kind :capability
                                 :version-constraint (getf entry :version)
                                 :permissions (getf entry :permissions)
                                 :capabilities (getf entry :capabilities))))))
         (dependencies
           (append
            (mapcan (lambda (bundle)
                      (copy-tree (bundle-dependencies bundle)))
                    bundles)
            (getf context :dependencies)
            nil))
         (graph (make-capability-graph)))
    (dolist (entry component-data)
      (let ((id (getf entry :id)))
        (when id
          (capability-graph-add-node
           graph (list :id id :kind (getf entry :kind)
                       :version (getf entry :version))))))
    (dolist (requirement requirements)
      (capability-graph-add-node
       graph (list :id (capability-requirement-id requirement)
                   :kind (capability-requirement-kind requirement)
                   :version (capability-requirement-version-constraint
                             requirement)))
      (capability-graph-add-edge
       graph (list :from (or (getf context :parent-id)
                             (when bundles (bundle-id (car bundles)))
                             :composition)
                   :to (capability-requirement-id requirement))))
    (dolist (dependency dependencies)
      (let* ((entry (%dependency-entry-plist dependency))
             (id (getf entry :id)))
        (when id
          (capability-graph-add-node
           graph (list :id id :kind (getf entry :kind)
                       :version (getf entry :version-constraint)))
          (capability-graph-add-edge
           graph (list :from (or (getf context :parent-id)
                                 (when bundles (bundle-id (car bundles)))
                                 :composition)
                       :to id)))))
    ;; Detect duplicate tool ids with conflicting versions.
    (let ((versions (make-hash-table :test #'eq)))
      (dolist (entry component-data)
        (when (eq (getf entry :kind) :tool)
          (let* ((id (getf entry :id))
                 (version (getf entry :version))
                 (previous (gethash id versions)))
            (when (and previous
                       (not (string= previous version)))
              (error 'capability-dependency-conflict
                     :capability-id id
                     :reason
                     (format nil "Conflicting tool versions ~A and ~A for ~S."
                             previous version id)))
            (setf (gethash id versions) version)))))
    (when (capability-graph-circular-p graph)
      (error 'capability-composition-invalid
             :reason "Capability dependency graph contains a cycle."))
    (make-capability-composition
     :id (or (getf context :composition-id)
             (when bundles (bundle-id (car bundles)))
             :composition)
     :bundles (remove-duplicates bundles :test #'eq)
     :skills skills
     :tools tools
     :workflows workflows
     :requirements requirements
     :dependencies dependencies
     :graph graph
     :constraints
     (append (mapcan (lambda (bundle)
                       (copy-tree (bundle-constraints bundle)))
                     bundles)
             (copy-tree (getf context :constraints))
             nil)
     :metadata (copy-list (getf context :metadata)))))

(defgeneric validate-capability-composition (engine composition &optional context)
  (:documentation "Validate COMPOSITION and return a plist with :VALID-P and diagnostics.

Checks circular references, missing required components, version constraints,
and permission expansion against explicitly delegated permissions. It never
grants permissions."))

(defmethod validate-capability-composition (engine (composition capability-composition)
                                            &optional context)
  (declare (ignore engine))
  (let* ((context (if (%proper-plist-p context) context nil))
         (errors '())
         (warnings '())
         (requirements (capability-composition-requirements composition))
         (declared-permissions
           (%merge-lists
            (mapcar #'capability-requirement-permissions requirements)))
         (declared-capabilities
           (%merge-lists
            (mapcar #'capability-requirement-capabilities requirements))))
    (when (and (capability-composition-graph composition)
               (capability-graph-circular-p
                (capability-composition-graph composition)))
      (push (list :cycle) errors))
    (let ((available-skills (%requirement-set context :available-skills))
          (available-tools (%requirement-set context :available-tools))
          (available-workflows (%requirement-set context :available-workflows))
          (available-capabilities
            (%requirement-set context :available-capabilities)))
      (when (%skill-context-key-supplied-p context :available-skills)
        (dolist (skill (capability-composition-skills composition))
          (unless (member skill available-skills :test #'eq)
            (push (list :missing-skill skill) errors))))
      (when (%skill-context-key-supplied-p context :available-tools)
        (dolist (tool (capability-composition-tools composition))
          (unless (member tool available-tools :test #'eq)
            (push (list :missing-tool tool) errors))))
      (when (%skill-context-key-supplied-p context :available-workflows)
        (dolist (workflow (capability-composition-workflows composition))
          (unless (member workflow available-workflows :test #'eq)
            (push (list :missing-workflow workflow) errors))))
      (when (%skill-context-key-supplied-p context :available-capabilities)
        (dolist (capability declared-capabilities)
          (unless (member capability available-capabilities :test #'eq)
            (push (list :missing-capability capability) errors)))))
    (let ((delegated (%requirement-set context :delegated-permissions)))
      (when (%skill-context-key-supplied-p context :delegated-permissions)
        (dolist (permission declared-permissions)
          (unless (member permission delegated :test #'eq)
            (push (list :permission-expansion permission) errors)))))
    (let ((allowed-capabilities
            (%requirement-set context :delegated-capabilities)))
      (when (%skill-context-key-supplied-p context :delegated-capabilities)
        (dolist (capability declared-capabilities)
          (unless (member capability allowed-capabilities :test #'eq)
            (push (list :capability-expansion capability) errors)))))
    (list :valid-p (null errors)
          :errors (nreverse errors)
          :warnings (nreverse warnings)
          :declared-permissions declared-permissions
          :declared-capabilities declared-capabilities
          :permission-expansion-p
          (some (lambda (error) (member (first error)
                                        '(:permission-expansion
                                          :capability-expansion)
                                        :test #'eq))
                errors))))

(defgeneric resolve-capability-dependencies (engine composition &optional context)
  (:documentation "Resolve and lock COMPOSITION dependencies deterministically.

Returns a CAPABILITY-DEPENDENCY-LOCK. Signals CAPABILITY-DEPENDENCY-CONFLICT on
incompatible version constraints."))

(defmethod resolve-capability-dependencies
    (engine (composition capability-composition) &optional context)
  (declare (ignore engine))
  (declare (ignore context))
  (let ((entries (make-hash-table :test #'equal))
        (order '()))
    (flet ((add-entry (entry)
             (let* ((id (getf entry :id))
                    (kind (or (getf entry :kind) :dependency))
                    (constraint (getf entry :version-constraint))
                    (key (list kind id)))
               (unless id
                 (error 'capability-dependency-conflict
                        :reason "Dependency entry is missing :ID."))
               (let ((existing (gethash key entries)))
                 (when existing
                   (let ((previous (getf existing :version-constraint)))
                     (when (and constraint previous
                                (not (string= constraint previous)))
                       (error 'capability-dependency-conflict
                              :capability-id id
                              :reason
                              (format nil "Conflicting version constraints ~S and ~S."
                                      previous constraint)))))
                 (unless existing
                   (push key order))
                 (setf (gethash key entries)
                       (list :id id
                             :kind kind
                             :version-constraint constraint
                             :required-p (if (member :required-p entry)
                                             (getf entry :required-p)
                                             t)
                             :permissions (copy-list
                                           (getf entry :permissions))
                             :capabilities (copy-list
                                            (getf entry :capabilities))
                             :metadata (copy-list (getf entry :metadata))))))))
      (dolist (requirement (capability-composition-requirements composition))
        (add-entry (capability-requirement-data requirement)))
      (dolist (dependency (capability-composition-dependencies composition))
        (add-entry (%dependency-entry-plist dependency))))
    (let ((ordered
            (mapcar (lambda (key) (gethash key entries))
                    (sort order (lambda (left right)
                                  (let ((lk (format nil "~A/~A"
                                                    (first left) (second left)))
                                        (rk (format nil "~A/~A"
                                                    (first right) (second right))))
                                    (string< lk rk)))))))
      (make-capability-dependency-lock
       :bundle-id (capability-composition-id composition)
       :bundle-version (or (getf (capability-composition-metadata composition)
                                 :version)
                           "1.0.0")
       :entries ordered
       :metadata (list :lock-kind :capability-dependency-lock
                       :composition-id (capability-composition-id composition))))))

(defgeneric build-capability-bundle (engine composition &optional context)
  (:documentation "Validate COMPOSITION, resolve its lock, and build a CAPABILITY-BUNDLE."))

(defmethod build-capability-bundle (engine (composition capability-composition)
                                    &optional context)
  (let ((validation (validate-capability-composition engine composition context)))
    (unless (getf validation :valid-p)
      (if (getf validation :permission-expansion-p)
          (let* ((error (find-if (lambda (entry)
                                   (member (first entry)
                                           '(:permission-expansion
                                             :capability-expansion)
                                           :test #'eq))
                                 (getf validation :errors)))
                 (capability (second error)))
            (error 'capability-permission-expansion
                   :capability-id capability
                   :reason (format nil "Composition declares undelegated requirements: ~S."
                                   (getf validation :errors))))
          (error 'capability-composition-invalid
                 :reason (format nil "Capability composition is invalid: ~S"
                                 (getf validation :errors)))))
    (let* ((lock (resolve-capability-dependencies engine composition context))
           (metadata (append
                      (copy-list (capability-composition-metadata composition))
                      (list :dependency-lock
                            (capability-lock-hash lock)
                            :bundle-kind :skill-capability-bundle))))
      (setf (capability-composition-dependency-lock composition) lock)
      (make-capability-bundle
       :id (capability-composition-id composition)
       :version (or (getf metadata :version) "1.0.0")
       :skills (capability-composition-skills composition)
       :tools (capability-composition-tools composition)
       :workflows (capability-composition-workflows composition)
       :dependencies (copy-tree (capability-composition-dependencies composition))
       :capability-requirements
       (copy-list (capability-composition-requirements composition))
       :constraints (copy-tree (capability-composition-constraints composition))
       :metadata metadata))))

(defgeneric discover-capability-bundles (bundles request &optional context)
  (:documentation "Return capability bundles matching a simple domain query."))

(defmethod discover-capability-bundles (bundles request &optional context)
  (declare (ignore context))
  (let* ((query (cond ((stringp request) request)
                      ((%proper-plist-p request) (getf request :query))
                      (t nil)))
         (needle (and query (string-upcase query))))
    (remove-if-not
     (lambda (bundle)
       (and (typep bundle 'capability-bundle)
            (or (null needle)
                (search needle (string-upcase (symbol-name (bundle-id bundle))))
                (search needle (string-upcase (bundle-name bundle)))
                (some (lambda (skill)
                        (search needle (string-upcase (symbol-name skill))))
                      (bundle-skills bundle)))))
     bundles)))
