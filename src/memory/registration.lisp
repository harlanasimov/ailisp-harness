(in-package #:ailh-memory)

;;; Configuration schema registration

(defun register-memory-config-domain ()
  "Register the RFC-0013 :MEMORY configuration domain in the default schema."
  (register-default-config-domain
   :memory
   :description "RFC-0013 memory and knowledge service mode, bounds, and policy defaults."
   :fields
   (list
    (config-field-spec :memory-enabled :boolean :default t
                       :description "Enable the optional memory and knowledge service plugin.")
    (config-field-spec :memory-default-mode :enum
                       :choices '(:keyword :semantic :hybrid :episodic :graph
                                  :exact :auto)
                       :default :hybrid
                       :description "Default retrieval strategy when callers omit :mode.")
    (config-field-spec :memory-max-results :positive-integer :default 20
                       :description "Default maximum number of memory results returned.")
    (config-field-spec :memory-default-token-budget :positive-integer :default 1024
                       :description "Default token budget for retrieve-context projection.")
    (config-field-spec :memory-require-provenance :boolean :default t
                       :description "Require provenance metadata on non-working memory records.")
    (config-field-spec :memory-respect-tenant-isolation :boolean :default t
                       :description "Enforce tenant isolation for memory access and retrieval.")
    (config-field-spec :memory-storage-provider :keyword :default :memory
                       :description "Selected memory storage provider keyword.")
    (config-field-spec :memory-vector-store-provider :keyword :allow-nil t :default nil
                       :description "Optional selected vector store provider keyword.")
    (config-field-spec :memory-embedding-provider :keyword :allow-nil t :default nil
                       :description "Optional selected embedding provider keyword.")
    (config-field-spec :memory-consolidation-strategy :enum
                       :choices '(:conservative :balanced :aggressive)
                       :default :conservative
                       :description "Default memory consolidation strategy.")))
  :memory)

(register-memory-config-domain)

;;; Event contract registration

(defparameter +memory-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:memory-id :any :required-p nil)
             (:memory-type :any :required-p nil)
             (:scope-id :any :required-p nil)
             (:tenant-id :any :required-p nil)
             (:owner-id :any :required-p nil)
             (:entity-id :any :required-p nil)
             (:relation-id :any :required-p nil)
             (:status :any :required-p nil)
             (:version :any :required-p nil)
             (:actor-id :any :required-p nil)
             (:principal-id :any :required-p nil)
             (:mode :any :required-p nil)
             (:strategy :any :required-p nil)
             (:query-length :any :required-p nil)
             (:candidate-count :any :required-p nil)
             (:result-count :any :required-p nil)
             (:source-memory-ids :any :required-p nil)
             (:conflict-ids :any :required-p nil)
             (:conflict-type :any :required-p nil)
             (:reason :any :required-p nil)
             (:extra :any :required-p nil)
             (:metadata :any :required-p nil)))
  "Permissive payload schema for RFC-0013 memory domain events.")

(defun register-memory-event-contracts
    (&optional (registry (current-event-catalog)))
  "Register RFC-0013 memory, episode, entity, and relation event contracts in REGISTRY."
  (dolist (type +memory-event-types+)
    (register-event-type
     registry
     :type type
     :version 1
     :dispatch-mode :emit
     :payload-schema +memory-event-payload-schema+
     :metadata (list :category :memory-event
                     :owner :memory
                     :description
                     (format nil "RFC-0013 memory domain event ~S." type))
     :replace t))
  registry)

(register-memory-event-contracts)

;;; Definition descriptors

(defparameter +memory-definition-kinds+
  '(:memory-scope :memory-policy :memory-processor :memory-retrieval
    :memory-consolidation))

(defun register-memory-definition-kinds (&optional registry)
  "Return the supported RFC-0013 memory definition kinds, optionally in REGISTRY."
  (declare (ignore registry))
  (copy-list +memory-definition-kinds+))

(defun memory-definition-descriptor (definition &key kind (version "1.0.0"))
  "Return a shared DEFINITION-DESCRIPTOR for a memory DSL definition plist."
  (unless (%plist-p definition)
    (error 'memory-validation-failed
           :reason "Memory definition must be a property list."))
  (let* ((id (or (getf definition :id)
                 (error 'memory-validation-failed
                        :reason "Memory definition requires an :id.")))
         (definition-kind (or (%keyword kind)
                              (%keyword (getf definition :definition-kind))
                              :memory-scope)))
    (make-definition-descriptor
     :id id
     :kind definition-kind
     :version version
     :schema :memory-definition
     :source "memory-dsl"
     :owner :memory
     :metadata (list :domain :memory
                     :definition-kind definition-kind)
     :content definition)))
