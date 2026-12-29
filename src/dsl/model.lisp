(in-package #:ailh-dsl)

;;; Immutable RFC-0014 definition object model

(defclass definition ()
  ((id :initarg :id :reader definition-id)
   (name :initarg :name :reader definition-name)
   (kind :initarg :kind :reader definition-kind)
   (version :initarg :version :reader definition-version)
   (status :initarg :status :initform :validated :reader definition-status)
   (schema :initarg :schema :initform :ailh-definition :reader definition-schema)
   (owner :initarg :owner :initform :dsl :reader definition-owner)
   (source :initarg :source :initform nil :reader definition-source)
   (metadata :initarg :metadata :initform nil :reader definition-metadata)
   (content :initarg :content :initform nil :reader definition-content)
   (dependencies :initarg :dependencies :initform nil :reader definition-dependencies)
   (lifecycle :initarg :lifecycle :initform nil :reader definition-lifecycle)
   (content-hash :initarg :content-hash :initform nil :reader definition-content-hash)
   (created-at :initarg :created-at :initform nil :reader definition-created-at)
   (updated-at :initarg :updated-at :initform nil :accessor definition-updated-at)
   (validation :initarg :validation :initform nil :reader %definition-validation))
  (:documentation "Base immutable RFC-0014 definition object.

Definitions are value objects: registration, lifecycle status, and activation
changes are represented by new definitions/descriptors in the unified
registry rather than in-place mutation. Active runs bind to definition
snapshots rather than live registry entries."))

(defclass agent-definition (definition) ()
  (:documentation "Declarative RFC-0014 agent definition."))

(defclass tool-definition (definition) ()
  (:documentation "Declarative RFC-0014 tool definition."))

(defclass workflow-definition (definition) ()
  (:documentation "Declarative RFC-0014 workflow definition."))

(defclass policy-definition (definition) ()
  (:documentation "Declarative RFC-0014 policy definition evaluated by RFC-0023 Security Manager."))

(defclass plugin-definition (definition) ()
  (:documentation "Declarative RFC-0014 plugin definition integrating with RFC-0008 plugin metadata."))

(defclass memory-definition (definition) ()
  (:documentation "Declarative RFC-0014 memory definition (scope/policy/processor/retrieval/consolidation)."))

(defclass execution-profile-definition (definition) ()
  (:documentation "Declarative RFC-0014 execution profile definition; never grants authorization."))

(defclass model-definition (definition) ()
  (:documentation "Declarative RFC-0014 model configuration definition (provider references only)."))

(defclass team-definition (definition) ()
  (:documentation "Declarative RFC-0014 multi-agent team definition."))

(defclass runtime-definition (definition) ()
  (:documentation "Declarative RFC-0014 runtime profile composition definition."))

(defun definition-p (value)
  "Return true when VALUE is an RFC-0014 DEFINITION."
  (typep value 'definition))

(defun %definition-class-for-kind (kind)
  (case kind
    (:agent 'agent-definition)
    (:tool 'tool-definition)
    (:workflow 'workflow-definition)
    (:policy 'policy-definition)
    (:plugin 'plugin-definition)
    ((:memory-scope :memory-policy :memory-processor :memory-retrieval
      :memory-consolidation)
     'memory-definition)
    (:execution-profile 'execution-profile-definition)
    (:model 'model-definition)
    (:team 'team-definition)
    (:runtime 'runtime-definition)
    (otherwise
     (error 'dsl-validation-error
            :reason (format nil "Unknown definition kind ~S." kind)))))

(defun definition-form (definition)
  "Return DEFINITION's original declarative source form, when available."
  (check-type definition definition)
  (let ((source (definition-source definition)))
    (and (%proper-plist-p source) (getf source :form))))

(defun definition-validation (definition)
  "Return DEFINITION's validation report plist."
  (check-type definition definition)
  (%copy-data (or (%definition-validation definition)
                  (list :valid-p t :errors nil))))

(defun %definition-from-parts (&key class descriptor content dependencies validation created-at)
  (make-instance class
                 :id (definition-descriptor-id descriptor)
                 :name (getf content :name
                             (string-downcase (princ-to-string
                                               (definition-descriptor-id descriptor))))
                 :kind (definition-descriptor-kind descriptor)
                 :version (definition-descriptor-version descriptor)
                 :status (definition-descriptor-status descriptor)
                 :schema (definition-descriptor-schema descriptor)
                 :owner (definition-descriptor-owner descriptor)
                 :source (definition-descriptor-source descriptor)
                 :metadata (definition-descriptor-metadata descriptor)
                 :content (copy-tree content)
                 :dependencies (copy-tree dependencies)
                 :lifecycle (definition-descriptor-lifecycle descriptor)
                 :content-hash (definition-descriptor-content-hash descriptor)
                 :created-at (or created-at (platform-universal-time))
                 :updated-at (or created-at (platform-universal-time))
                 :validation (copy-tree (or validation (list :valid-p t :errors nil)))))

(defun make-definition (&key kind id name version description schema owner source
                             metadata content dependencies
                             (status :validated) validation created-at)
  "Create and validate an immutable RFC-0014 DEFINITION of KIND.

CONTENT is the normalized declarative spec; ID, KIND, NAME, VERSION,
METADATA, and DEPENDENCIES are merged into it so the content hash covers the
complete definition identity. No code is evaluated and no side effects occur."
  (let* ((kind (%normalize-kind kind))
         (normalized-id id)
         (normalized-name (or name
                              (and (symbolp id) (string-downcase (symbol-name id)))
                              (and (stringp id) id)
                              (and (symbolp id) (string-downcase (symbol-name id)))))
         (normalized-version (or version +definition-default-version+))
         (normalized-metadata (%ensure-metadata metadata nil))
         (normalized-content (copy-list (or content nil))))
    (setf (getf normalized-content :id) normalized-id
          (getf normalized-content :kind) kind
          (getf normalized-content :name) normalized-name
          (getf normalized-content :version) normalized-version
          (getf normalized-content :metadata) normalized-metadata
          (getf normalized-content :dependencies) (copy-tree (or dependencies nil)))
    (when description
      (setf (getf normalized-content :description) description))
    (%ensure-safe-data normalized-content "Definition content"
                       :form (list 'make-definition kind id))
    (%reject-secret-data normalized-content (list 'make-definition kind id))
    (let ((spec (list :id normalized-id
                      :kind kind
                      :name normalized-name
                      :version normalized-version
                      :metadata normalized-metadata
                      :dependencies (or dependencies nil))))
      (%validate-definition-spec spec (list 'make-definition kind id)))
    (let* ((normalized-dependencies (copy-tree (or dependencies nil)))
           (descriptor (make-definition-descriptor
                        :id normalized-id
                        :kind kind
                        :version normalized-version
                        :schema (or schema :ailh-definition)
                        :source source
                        :owner (or owner :dsl)
                        :status status
                        :metadata normalized-metadata
                        :content normalized-content)))
      (%definition-from-parts
       :class (%definition-class-for-kind kind)
       :descriptor descriptor
       :content normalized-content
       :dependencies normalized-dependencies
       :validation (or validation (list :valid-p t :errors nil))
       :created-at created-at))))

(defun definition-from-descriptor (descriptor)
  "Construct an RFC-0014 DEFINITION value from shared DESCRIPTOR."
  (check-type descriptor definition-descriptor)
  (let* ((content (definition-descriptor-content descriptor))
         (kind (definition-descriptor-kind descriptor)))
    (%definition-from-parts
     :class (%definition-class-for-kind kind)
     :descriptor descriptor
     :content content
     :dependencies (getf content :dependencies)
     :validation (list :valid-p t :errors nil))))

(defun definition-to-descriptor (definition)
  "Return the shared RFC-0015/RFC-0008 DEFINITION-DESCRIPTOR for DEFINITION."
  (check-type definition definition)
  (definition-descriptor-of definition))

(defmethod definition-descriptor-of ((definition definition))
  (make-definition-descriptor
   :id (definition-id definition)
   :kind (definition-kind definition)
   :version (definition-version definition)
   :schema (definition-schema definition)
   :source (definition-source definition)
   :owner (definition-owner definition)
   :status (definition-status definition)
   :lifecycle (definition-lifecycle definition)
   :metadata (definition-metadata definition)
   :content (definition-content definition)
   :content-hash (definition-content-hash definition)))

;;; Domain field accessors over declarative content

(defun %content-value (definition key)
  (check-type definition definition)
  (%copy-data (getf (definition-content definition) key)))

(defun agent-definition-model (definition)
  (check-type definition agent-definition)
  (%content-value definition :model))

(defun agent-definition-tools (definition)
  (check-type definition agent-definition)
  (%content-value definition :tools))

(defun agent-definition-memory (definition)
  (check-type definition agent-definition)
  (%content-value definition :memory))

(defun agent-definition-policy (definition)
  (check-type definition agent-definition)
  (%content-value definition :policy))

(defun agent-definition-workflow (definition)
  (check-type definition agent-definition)
  (%content-value definition :workflow))

(defun agent-definition-limits (definition)
  (check-type definition agent-definition)
  (%content-value definition :limits))

(defun agent-definition-extends (definition)
  (check-type definition agent-definition)
  (%content-value definition :extends))

(defun tool-definition-input-schema (definition)
  (check-type definition tool-definition)
  (%content-value definition :input-schema))

(defun tool-definition-output-schema (definition)
  (check-type definition tool-definition)
  (%content-value definition :output-schema))

(defun tool-definition-capabilities (definition)
  (check-type definition tool-definition)
  (%content-value definition :capabilities))

(defun tool-definition-execution-profile (definition)
  (check-type definition tool-definition)
  (%content-value definition :execution-profile))

(defun tool-definition-timeout (definition)
  (check-type definition tool-definition)
  (%content-value definition :timeout))

(defun tool-definition-idempotency (definition)
  (check-type definition tool-definition)
  (%content-value definition :idempotency))

(defun workflow-definition-steps (definition)
  (check-type definition workflow-definition)
  (%content-value definition :steps))

(defun workflow-definition-dependencies (definition)
  (check-type definition workflow-definition)
  (%content-value definition :dependencies-clause))

(defun workflow-definition-limits (definition)
  (check-type definition workflow-definition)
  (%content-value definition :limits))

(defun workflow-definition-failure-policy (definition)
  (check-type definition workflow-definition)
  (%content-value definition :failure-policy))

(defun policy-definition-rules (definition)
  (check-type definition policy-definition)
  (%content-value definition :rules))

(defun policy-definition-default-decision (definition)
  (check-type definition policy-definition)
  (%content-value definition :default))

(defun memory-definition-kind (definition)
  (check-type definition memory-definition)
  (or (%content-value definition :definition-kind)
      (definition-kind definition)))

(defun memory-definition-config (definition)
  (check-type definition memory-definition)
  (copy-tree (definition-content definition)))

(defun execution-profile-definition-isolation-level (definition)
  (check-type definition execution-profile-definition)
  (%content-value definition :isolation-level))

(defun execution-profile-definition-spec (definition)
  (check-type definition execution-profile-definition)
  (copy-tree (definition-content definition)))

(defun model-definition-provider (definition)
  (check-type definition model-definition)
  (%content-value definition :provider))

(defun model-definition-model (definition)
  (check-type definition model-definition)
  (%content-value definition :model))

(defun team-definition-agents (definition)
  (check-type definition team-definition)
  (%content-value definition :agents))

(defun team-definition-coordinator (definition)
  (check-type definition team-definition)
  (%content-value definition :coordinator))

(defun team-definition-workflow (definition)
  (check-type definition team-definition)
  (%content-value definition :workflow))

(defun team-definition-coordination-strategy (definition)
  (check-type definition team-definition)
  (%content-value definition :coordination-strategy))

(defun runtime-definition-configuration (definition)
  (check-type definition runtime-definition)
  (%content-value definition :configuration))

(defun runtime-definition-bundles (definition)
  (check-type definition runtime-definition)
  (%content-value definition :bundles))

(defun runtime-definition-plugins (definition)
  (check-type definition runtime-definition)
  (%content-value definition :plugins))

;;; Unified DSL registry facade over the shared definition registry

(defclass dsl-registry ()
  ((descriptor-registry :initarg :descriptor-registry
                        :initform (make-definition-registry)
                        :reader %dsl-registry-descriptors)
   (active :initform (make-hash-table :test #'equal)
           :reader %dsl-registry-active)
   (snapshots :initform (make-hash-table :test #'equal)
              :reader %dsl-registry-snapshots)
   (snapshot-store :initarg :snapshot-store
                   :initform nil
                   :reader dsl-registry-snapshot-store)
   (audit :initform nil
          :accessor %dsl-registry-audit)
   (lock :initform (make-lock :name "dsl-registry")
         :reader %dsl-registry-lock))
  (:documentation "Unified RFC-0014 definition registry facade.

The shared AILH-DEFINITION-REGISTRY remains the sole versioned descriptor
store; this object adds active-version tracking, immutable snapshot references,
and an audit trail without creating a parallel definition store."))

(defun dsl-registry-p (value)
  "Return true when VALUE is a DSL-REGISTRY."
  (typep value 'dsl-registry))

(defun make-dsl-registry (&key snapshot-store)
  "Create an empty DSL-REGISTRY optionally backed by SNAPSHOT-STORE."
  (when (and snapshot-store (not (typep snapshot-store 'definition-snapshot-store)))
    (error 'dsl-validation-error
           :reason (format nil "SNAPSHOT-STORE must be NIL or a DEFINITION-SNAPSHOT-STORE, got ~S."
                           snapshot-store)))
  (make-instance 'dsl-registry :snapshot-store snapshot-store))
