(in-package #:ailh-memory)

;;; Service construction and reporting

(defclass memory-service ()
  ((store :initarg :store :reader memory-service-store)
   (vector-store :initarg :vector-store :initform nil
                 :accessor %memory-service-vector-store)
   (embedder :initarg :embedder :initform nil
             :accessor memory-service-embedder)
   (token-counter :initarg :token-counter :initform nil
                  :accessor %memory-service-token-counter)
   (security-manager :initarg :security-manager :initform nil
                     :accessor %memory-service-security-manager-slot)
   (security-pipeline :initarg :security-pipeline :initform nil
                      :accessor %memory-service-security-pipeline-slot)
   (event-kernel :initarg :event-kernel :initform nil
                 :accessor %memory-service-event-kernel)
   (event-sink :initarg :event-sink :initform nil
               :accessor memory-service-event-sink)
   (lock :initform (make-lock :name "memory-service") :reader %memory-service-lock)
   (id-counter :initform 0 :accessor %memory-service-id-counter)
   (default-mode :initarg :default-mode :initform :hybrid
                 :accessor %memory-service-default-mode)
   (max-results :initarg :max-results :initform 20
                :accessor %memory-service-max-results)
   (default-token-budget :initarg :default-token-budget :initform 1024
                         :accessor %memory-service-default-token-budget)
   (require-provenance :initarg :require-provenance :initform t
                       :accessor %memory-service-require-provenance)
   (respect-tenant-isolation :initarg :respect-tenant-isolation :initform t
                             :accessor %memory-service-respect-tenant-isolation))
  (:documentation "RFC-0013 memory service implementing scoped writes, retrieval,
consolidation, graph operations, policy checks, and context projection."))

(defmethod memory-service-security-manager ((service memory-service))
  (%memory-service-security-manager-slot service))

(defmethod memory-service-security-pipeline ((service memory-service))
  (%memory-service-security-pipeline-slot service))

(defmethod memory-service-vector-store ((service memory-service))
  (%memory-service-vector-store service))

(defun make-memory-service (&key (store nil store-supplied-p)
                                 (vector-store nil vector-store-supplied-p)
                                 embedder embedding-provider token-counter
                                 security-manager security-pipeline event-kernel
                                 event-sink
                                 (default-mode :hybrid)
                                 (max-results 20)
                                 (default-token-budget 1024)
                                 (require-provenance t)
                                 (respect-tenant-isolation t))
  "Create a MEMORY-SERVICE with replaceable storage, vector, embedding, and security collaborators."
  (let* ((effective-store
           (cond
             (store-supplied-p
              (unless (typep store 'memory-store)
                (error 'memory-validation-failed
                       :reason "Memory service store must be a MEMORY-STORE."))
              store)
             (t (make-memory-store))))
         (effective-vector
           (if vector-store-supplied-p
               vector-store
               (make-memory-vector-store)))
         (effective-embedder (or embedder embedding-provider)))
    (when (and effective-vector (not (typep effective-vector 'vector-store)))
      (error 'memory-validation-failed
             :reason "Memory service vector-store must be a VECTOR-STORE or NIL."))
    (when (and token-counter (not (functionp token-counter)))
      (error 'memory-validation-failed
             :reason "Memory service token-counter must be a function or NIL."))
    (unless (memory-retrieval-mode-p default-mode)
      (error 'memory-validation-failed
             :reason (format nil "Unsupported default memory retrieval mode ~S."
                             default-mode)))
    (unless (and (integerp max-results) (plusp max-results))
      (error 'memory-validation-failed
             :reason "Memory service max-results must be a positive integer."))
    (unless (and (integerp default-token-budget) (plusp default-token-budget))
      (error 'memory-validation-failed
             :reason "Memory service default-token-budget must be a positive integer."))
    (make-instance 'memory-service
                   :store effective-store
                   :vector-store effective-vector
                   :embedder effective-embedder
                   :token-counter token-counter
                   :security-manager security-manager
                   :security-pipeline security-pipeline
                   :event-kernel event-kernel
                   :event-sink event-sink
                   :default-mode default-mode
                   :max-results max-results
                   :default-token-budget default-token-budget
                   :require-provenance (and require-provenance t)
                   :respect-tenant-isolation (and respect-tenant-isolation t))))

(defun memory-service-report (service)
  "Return a safe diagnostic report for SERVICE."
  (check-type service memory-service)
  (let ((vector-store (memory-service-vector-store service))
        (store (memory-service-store service)))
    (list :service :memory-service
          :store-type (type-of store)
          :record-count (memory-store-count store)
          :scope-count (length (memory-store-scope-list store))
          :vector-store-type (and vector-store (type-of vector-store))
          :vector-count (and vector-store (vector-store-count vector-store))
          :vector-health (and vector-store (vector-store-health vector-store))
          :embedder-p (not (null (memory-service-embedder service)))
          :default-mode (%memory-service-default-mode service)
          :max-results (%memory-service-max-results service)
          :default-token-budget (%memory-service-default-token-budget service)
          :require-provenance-p (%memory-service-require-provenance service)
          :respect-tenant-isolation-p
          (%memory-service-respect-tenant-isolation service)
          :security-manager-p (not (null (memory-service-security-manager service)))
          :security-pipeline-p (not (null (memory-service-security-pipeline service))))))

(defun memory-service-health (service)
  "Return :HEALTHY or :DEGRADED for SERVICE."
  (check-type service memory-service)
  (let* ((store (memory-service-store service))
         (vector (memory-service-vector-store service)))
    (if (and (typep store 'memory-store)
             (or (null vector)
                 (eq (vector-store-health vector) :healthy)))
        :healthy
        :degraded)))

;;; Event emission and shared helpers

(defun %emit-memory-event (service event-type payload context)
  (let* ((kernel (or (and (typep context 'context) (context-kernel context))
                     (%memory-service-event-kernel service)
                     (current-kernel)))
         (safe-payload (%require-safe-data payload :what "Memory event payload")))
    (let ((sink (memory-service-event-sink service)))
      (when sink
        (funcall sink event-type safe-payload)))
    (when kernel
      (handler-case
          (kernel-emit-event kernel event-type
                             :data safe-payload
                             :source :memory-service
                             :correlation-id (or (getf safe-payload :memory-id)
                                                 (getf safe-payload :scope-id)))
        (error () nil)))
    safe-payload))

(defun %generate-memory-id (service)
  (with-lock ((%memory-service-lock service))
    (incf (%memory-service-id-counter service))
    (format nil "mem-~D-~D" (platform-universal-time)
            (%memory-service-id-counter service))))

(defun %issue-memory-id (service &optional supplied-id)
  (if supplied-id
      (progn (%validate-identifier supplied-id :what "Memory id")
             supplied-id)
      (%generate-memory-id service)))

(defun %resolve-scope (service scope &key (store-new-p t))
  (cond
    ((typep scope 'memory-scope)
     (validate-memory-scope scope)
     (let ((store (memory-service-store service)))
       (when (and store-new-p
                  (not (memory-store-scope-exists-p store (scope-id scope))))
         (memory-store-scope-put store scope)))
     scope)
    ((%identifier-p scope)
     (or (memory-store-scope-get (memory-service-store service) scope)
         (error 'memory-scope-invalid
                :scope-id scope
                :reason (format nil "Unknown memory scope ~S." scope))))
    (t
     (error 'memory-scope-invalid
            :scope-id (and (%identifier-p scope) scope)
            :reason (format nil "Expected a memory scope or scope id, got ~S."
                            scope)))))

(defun %memory-record-event-payload (record &key context reason extra)
  (append
   (list :memory-id (memory-id record)
         :memory-type (memory-type record)
         :scope-id (memory-scope-id record)
         :tenant-id (memory-tenant-id record)
         :owner-id (memory-owner-id record)
         :status (memory-status record)
         :version (memory-version record)
         :actor-id (or (%principal-id (getf (%memory-context-plist context)
                                             :principal))
                       (%principal-id (getf (%memory-context-plist context)
                                             :actor))
                       (memory-owner-id record))
         :reason reason)
   extra))

(defun %advance-memory-status (service record to-status context
                              &key reason extra)
  (let* ((from (memory-status record))
         (reason-message (memory-transition-reason from to-status)))
    (when reason-message
      (error 'memory-validation-failed
             :reason reason-message
             :action :memory-transition
             :memory-id (memory-id record)
             :scope-id (memory-scope-id record)
             :tenant-id (memory-tenant-id record)))
    (setf (memory-status record) to-status
          (memory-updated-at record) (%memory-now))
    (%emit-memory-event service
                        (case to-status
                          (:validated :memory/validated)
                          (:persisted :memory/persisted)
                          (:active :memory/activated)
                          (:indexing :memory/indexing-started)
                          (:index-failed :memory/indexing-failed)
                          (:superseded :memory/superseded)
                          (:expired :memory/expired)
                          (:deleted :memory/deleted)
                          (otherwise :memory/updated))
                        (%memory-record-event-payload record
                                                      :context context
                                                      :reason reason
                                                      :extra extra)
                        context)
    record))

(defun %memory-provenance-from-input (provenance)
  (cond
    ((null provenance) nil)
    ((typep provenance 'memory-provenance)
     (validate-memory-provenance provenance)
     provenance)
    ((%plist-p provenance)
     (memory-provenance-from-plist provenance))
    (t (error 'memory-provenance-invalid
              :reason (format nil "Expected MEMORY-PROVENANCE or plist, got ~S."
                              provenance)))))

(defun %redacted-provenance (provenance)
  (when provenance
    (let ((plist (memory-provenance-to-plist provenance)))
      (setf (getf plist :transformation)
            (append (let ((transform (getf plist :transformation)))
                      (cond
                        ((null transform) nil)
                        ((%proper-list-p transform) transform)
                        (t (list transform))))
                    (list :redacted)))
      (memory-provenance-from-plist plist))))

(defun %prepare-memory-content (content title metadata sensitivity redaction)
  (let* ((text-content (%memory-content-text content))
         (secret-p (or (memory-secret-content-p content)
                       (memory-sensitive-content-p content)
                       (getf metadata :contains-secret-p)
                       (getf metadata :secret-p))))
    (when secret-p
      (unless (eq (%keyword redaction) :redact)
        (error 'memory-sensitivity-violation
               :action :memory-write
               :reason "Memory content contains sensitive secret material; explicit redaction is required."))
      (setf content (redact-memory-content content)
            title (when title (redact-memory-content title))
            metadata (append (list :redacted-p t) metadata)))
    (let ((level (%keyword (or sensitivity
                               (if secret-p :restricted :internal)))))
      (unless (memory-sensitivity-level-p level)
        (error 'memory-validation-failed
               :reason (format nil "Unsupported memory sensitivity level ~S."
                               sensitivity)))
      (list :content (%require-safe-data content :what "Memory content")
            :title (when title
                     (%validate-string title :what "Memory title"))
            :metadata (when metadata
                        (%ensure-proper-plist metadata :what "Memory metadata"))
            :sensitivity level
            :redacted-p (and secret-p t)
            :text text-content))))

(defun %build-memory-record
    (service &key (memory-type :semantic) content scope owner-id tenant-id
               title (content-format :text) metadata provenance confidence
               status version created-at updated-at expires-at valid-from
               valid-until importance sensitivity tags source-references
               subject predicate object fact-value fact-unit fact-status
               contradicts source-memory-ids summary-level compression-version
               coverage omitted-information episode-type participants
               started-at ended-at events outcome episode-summary
               related-memory-ids id)
  (let* ((scope scope)
         (class (cond
                  ((or source-memory-ids summary-level compression-version
                       coverage omitted-information)
                   'memory-summary)
                  ((eq memory-type :episodic) 'episode)
                  ((and (eq memory-type :semantic)
                        (or subject predicate object fact-value))
                   'memory-fact)
                  (t 'memory-item)))
         (now (%memory-now))
         (initargs
           (list
            :id (or id (%generate-memory-id service))
            :memory-type memory-type
            :scope scope
            :owner-id (or owner-id (scope-owner-id scope))
            :tenant-id (or tenant-id (scope-tenant-id scope))
            :title title
            :content content
            :content-format content-format
            :metadata metadata
            :provenance provenance
            :confidence (or confidence 0.5)
            :status (or status :candidate)
            :version (or version 1)
            :created-at (or created-at now)
            :updated-at (or updated-at now)
            :expires-at expires-at
            :valid-from valid-from
            :valid-until valid-until
            :importance (or importance 0.5)
            :sensitivity (or sensitivity :internal)
            :tags tags
            :source-references source-references)))
    (when (subtypep class 'episode)
      (setf initargs
            (append initargs
                    (list :episode-type (or episode-type :conversation)
                          :participants participants
                          :started-at started-at
                          :ended-at ended-at
                          :events (mapcar #'episode-event-from-plist events)
                          :outcome outcome
                          :episode-summary episode-summary
                          :related-memory-ids related-memory-ids))))
    (when (subtypep class 'memory-fact)
      (setf initargs
            (append initargs
                    (list :subject subject
                          :predicate predicate
                          :object object
                          :fact-value fact-value
                          :fact-unit fact-unit
                          :fact-status (or fact-status :unverified)
                          :contradicts contradicts))))
    (when (subtypep class 'memory-summary)
      (setf initargs
            (append initargs
                    (list :source-memory-ids source-memory-ids
                          :summary-level (or summary-level :episode)
                          :compression-version compression-version
                          :coverage coverage
                          :omitted-information omitted-information))))
    (apply #'make-instance class initargs)))

(defun %store-memory-version (service record &key change-reason (store-p t))
  (let ((version-object
          (make-memory-version
           :id (format nil "~A@v~D" (memory-id record) (memory-version record))
           :memory-id (memory-id record)
           :version-number (memory-version record)
           :content (memory-content record)
           :metadata (memory-metadata record)
           :provenance (memory-provenance record)
           :change-reason change-reason
           :created-at (%memory-now))))
    (when (and store-p
               (null (memory-store-version-get
                      (memory-service-store service)
                      (memory-id record)
                      (memory-version record))))
      (memory-store-version-put (memory-service-store service) version-object))
    version-object))

(defun %memory-service-embedding (service text)
  (let ((embedder (memory-service-embedder service)))
    (cond
      ((null embedder) nil)
      ((typep embedder 'embedding-provider)
       (embed-text embedder text))
      ((functionp embedder)
       (validate-embedding-vector (funcall embedder text)))
      (t (error 'memory-embedding-failed
                :reason (format nil "Unsupported memory embedder ~S." embedder))))))

(defun %memory-service-embedder-model-id (service)
  (let ((embedder (memory-service-embedder service)))
    (cond
      ((typep embedder 'embedding-provider)
       (embedding-provider-model-id embedder))
      (t "function-embedding"))))

(defun %index-memory-record (service record context)
  (let ((vector-store (memory-service-vector-store service))
        (embedder (memory-service-embedder service)))
    (if (and vector-store embedder)
        (progn
          (%advance-memory-status service record :indexing context
                                  :reason "indexing memory embedding")
          (memory-store-put (memory-service-store service) record)
          (handler-case
              (let* ((text (memory-record-normalized-text record))
                     (vector (%memory-service-embedding service text))
                     (model-id (%memory-service-embedder-model-id service))
                     (embedding-id (format nil "emb-~A" (memory-id record))))
                (upsert-vector vector-store (memory-id record) vector
                               :metadata (list :memory-id (memory-id record)
                                               :scope-id (memory-scope-id record)
                                               :tenant-id (memory-tenant-id record)
                                               :memory-type (memory-type record)
                                               :model-id model-id)
                               :model-id model-id)
                (memory-store-embedding-put
                 (memory-service-store service)
                 (make-embedding-reference
                  :embedding-id embedding-id
                  :memory-id (memory-id record)
                  :model-id model-id
                  :vector-id (memory-id record)
                  :dimensions (length vector)
                  :created-at (%memory-now)
                  :provider-id (if (typep embedder 'embedding-provider)
                                   (princ-to-string (type-of embedder))
                                   "function")
                  :metadata (list :model-id model-id)))
                (setf (memory-status record) :active
                      (memory-updated-at record) (%memory-now))
                (memory-store-put (memory-service-store service) record)
                (%emit-memory-event service :memory/indexing-completed
                                    (%memory-record-event-payload
                                     record :context context
                                     :extra (list :dimensions (length vector)))
                                    context)
                record)
            (error (condition)
              (setf (memory-status record) :index-failed
                    (memory-updated-at record) (%memory-now))
              (memory-store-put (memory-service-store service) record)
              (%emit-memory-event
               service :memory/indexing-failed
               (%memory-record-event-payload
                record :context context
                :reason (format nil "~A" condition)
                :extra (list :index-error (princ-to-string (type-of condition))))
               context)
              record)))
        (progn
          (%advance-memory-status service record :active context
                                  :reason "memory active without vector indexing")
          (memory-store-put (memory-service-store service) record)
          record))))

(defun %persist-record-with-lifecycle
    (service record context &key (create-version-p t) (index-p t) reason)
  (let ((auth (%memory-context-plist context)))
    (authorize-memory-access service :memory-write record
                             :context context
                             :principal (or (%context-principal-value auth)
                                            (memory-owner-id record))
                             :tenant-id (getf auth :tenant-id)
                             :store (memory-service-store service)))
  (%emit-memory-event service :memory/created
                      (%memory-record-event-payload record :context context
                                                    :reason reason)
                      context)
  (%advance-memory-status service record :validating context
                          :reason reason)
  (validate-memory-record record)
  (%advance-memory-status service record :validated context
                          :reason reason)
  (%advance-memory-status service record :persisted context
                          :reason (or reason "memory persisted"))
  (memory-store-put (memory-service-store service) record)
  (when create-version-p
    (%store-memory-version service record :change-reason (or reason "created")))
  (if index-p
      (%index-memory-record service record context)
      (progn
        (%advance-memory-status service record :active context
                                :reason "memory activated")
        (memory-store-put (memory-service-store service) record)
        record)))

;;; Service authorization

(defmethod authorize-memory-access ((service memory-service) action resource
                                    &key context principal tenant-id capabilities
                                         admin-p store)
  (let* ((auth (%memory-context-plist context))
         (resource-tenant
           (or tenant-id
               (getf auth :tenant-id)
               (and (typep resource 'memory-record)
                    (memory-tenant-id resource))
               (and (typep resource 'memory-scope)
                    (scope-tenant-id resource))
               (and (%plist-p resource)
                    (or (getf resource :tenant-id)
                        (getf resource :scope-tenant-id))))))
    (%authorize-memory-access-core service action resource
                                   :context context
                                   :principal principal
                                   :tenant-id resource-tenant
                                   :capabilities capabilities
                                   :admin-p admin-p
                                   :store (or store (memory-service-store service)))))

;;; Remember and recall

(defgeneric remember (service &key content memory-type scope scope-id owner-id
                                       tenant-id title content-format metadata
                                       provenance confidence status
                                       source-references tags importance
                                       valid-from valid-until expires-at
                                       sensitivity redaction id index-p context
                                       principal capabilities subject predicate
                                       object fact-value fact-unit fact-status
                                       contradicts episode-type participants
                                       started-at ended-at events outcome
                                       episode-summary related-memory-ids
                                       source-memory-ids summary-level
                                       compression-version coverage
                                       omitted-information allow-duplicate))

(defmethod remember ((service memory-service)
                     &key content memory-type scope scope-id owner-id tenant-id
                          title content-format metadata provenance confidence status
                          source-references tags importance valid-from valid-until
                          expires-at sensitivity redaction id (index-p t) context
                          principal capabilities subject predicate object
                          fact-value fact-unit fact-status contradicts episode-type
                          participants started-at ended-at events outcome
                          episode-summary related-memory-ids source-memory-ids
                          summary-level compression-version coverage
                          omitted-information allow-duplicate)
  (declare (ignore status))
  (let* ((scope-object (%resolve-scope service (or scope scope-id)))
         (auth (%memory-context-plist context))
         (effective-memory-type
           (or (and memory-type (%validate-keyword memory-type +memory-types+
                                                   :what "Memory type"))
               (classify-memory service content
                                :title title :metadata metadata)))
         (effective-content
           (cond
             ((null content)
              (cond
                ((or subject predicate object fact-value)
                 (format nil "~A ~A ~A"
                         (or subject "") (or predicate "") (or object fact-value "")))
                ((eq effective-memory-type :episodic)
                 (or episode-summary outcome "episode"))
                (t nil)))
             (t content)))
         (prepared (%prepare-memory-content effective-content title metadata
                                            sensitivity redaction))
         (provenance-object (%memory-provenance-from-input provenance))
         (redact-p (getf prepared :redacted-p)))
    (when redact-p
      (setf provenance-object (%redacted-provenance provenance-object)))
    (unless (and effective-memory-type (memory-type-p effective-memory-type))
      (error 'memory-validation-failed
             :action :memory-write
             :reason (format nil "Unsupported memory type ~S." effective-memory-type)))
    (when (and (null provenance-object)
               (%memory-service-require-provenance service)
               (memory-provenance-required-p effective-memory-type))
      (error 'memory-provenance-missing
             :action :memory-write
             :memory-id id
             :scope-id (scope-id scope-object)
             :tenant-id (or tenant-id (scope-tenant-id scope-object))
             :reason "Long-term memory records require provenance metadata."))
    (let* ((record
             (%build-memory-record
              service
              :id id
              :memory-type effective-memory-type
              :content (getf prepared :content)
              :scope scope-object
              :owner-id (or owner-id (getf auth :owner-id))
              :tenant-id (or tenant-id
                             (%principal-tenant-id (or principal
                                                       (%context-principal-value auth)))
                             (getf auth :tenant-id))
              :title (getf prepared :title)
              :content-format (or (%keyword content-format) :text)
              :metadata (getf prepared :metadata)
              :provenance provenance-object
              :confidence (or confidence 0.5)
              :status :candidate
              :version 1
              :expires-at expires-at
              :valid-from valid-from
              :valid-until valid-until
              :importance (or importance 0.5)
              :sensitivity (getf prepared :sensitivity)
              :tags (or tags nil)
              :source-references source-references
              :subject subject
              :predicate predicate
              :object object
              :fact-value fact-value
              :fact-unit fact-unit
              :fact-status fact-status
              :contradicts contradicts
              :episode-type episode-type
              :participants participants
              :started-at started-at
              :ended-at ended-at
              :events events
              :outcome outcome
              :episode-summary episode-summary
              :related-memory-ids related-memory-ids
              :source-memory-ids source-memory-ids
              :summary-level summary-level
              :compression-version compression-version
              :coverage coverage
              :omitted-information omitted-information))
           (normalized (normalize-memory service record :context context)))
      (validate-memory service normalized)
      (authorize-memory-access service :memory-write normalized
                               :context context
                               :principal principal
                               :tenant-id tenant-id
                               :capabilities capabilities
                               :store (memory-service-store service))
      (let ((duplicate (unless (or allow-duplicate (getf metadata :allow-duplicate))
                         (deduplicate-memory service normalized :context context))))
        (if duplicate
            duplicate
            (%persist-record-with-lifecycle
             service normalized context
             :create-version-p t
             :index-p index-p
             :reason "remember"))))))

(defgeneric recall (service memory-id &key principal tenant-id context
                                      include-expired include-deleted))

(defmethod recall ((service memory-service) memory-id
                   &key principal tenant-id context include-expired include-deleted)
  (let ((record (memory-store-get (memory-service-store service) memory-id)))
    (unless record
      (error 'memory-not-found
             :memory-id memory-id
             :action :memory-read
             :reason (format nil "Memory ~S does not exist." memory-id)))
    (authorize-memory-access service :memory-read record
                             :context context
                             :principal principal
                             :tenant-id tenant-id
                             :store (memory-service-store service))
    (when (and (eq (memory-status record) :deleted) (not include-deleted))
      (error 'memory-not-found
             :memory-id memory-id
             :action :memory-read
             :reason "Memory has been deleted."))
    (when (and (not include-expired)
               (or (memory-record-expired-p record)
                   (eq (memory-status record) :expired)))
      (error 'memory-not-found
             :memory-id memory-id
             :action :memory-read
             :reason "Memory has expired."))
    (%emit-memory-event service :memory/accessed
                        (%memory-record-event-payload record :context context
                                                      :reason "recall")
                        context)
    record))

;;; Update, forget, expire

(defgeneric update-memory (service memory-id &key expected-version content title
                                                metadata provenance reason
                                                confidence expires-at importance
                                                tags sensitivity valid-from
                                                valid-until status context
                                                principal tenant-id capabilities
                                                redaction index-p))

(defmethod update-memory ((service memory-service) memory-id
                          &key expected-version content title metadata provenance
                               reason confidence expires-at importance tags
                               sensitivity valid-from valid-until status context
                               principal tenant-id capabilities
                               (redaction nil redaction-supplied-p)
                               (index-p t))
  (let ((current (memory-store-get (memory-service-store service) memory-id)))
    (unless current
      (error 'memory-not-found
             :memory-id memory-id :action :memory-update
             :reason (format nil "Memory ~S does not exist." memory-id)))
    (authorize-memory-access service :memory-update current
                             :context context
                             :principal principal
                             :tenant-id tenant-id
                             :capabilities capabilities
                             :store (memory-service-store service))
    (when (and expected-version
               (/= expected-version (memory-version current)))
      (error 'memory-version-conflict
             :memory-id memory-id
             :action :memory-update
             :reason (format nil "Expected version ~D but found version ~D."
                             expected-version (memory-version current))))
    (let* ((prepared
             (when (or content title metadata)
               (%prepare-memory-content
                (or content (memory-content current))
                (if (or title (null content)) (or title (memory-title current)) title)
                (or metadata (memory-metadata current))
                (or sensitivity (memory-record-sensitivity current))
                (if redaction-supplied-p redaction :error))))
           (provenance-object
             (if provenance
                 (%memory-provenance-from-input provenance)
                 (memory-provenance current)))
           (updated (copy-memory-record current)))
      (when (and (getf prepared :redacted-p) provenance-object)
        (setf provenance-object (%redacted-provenance provenance-object)))
      (when prepared
        (setf (memory-content updated) (getf prepared :content)
              (memory-title updated) (getf prepared :title)
              (memory-metadata updated) (getf prepared :metadata)
              (memory-record-sensitivity updated) (getf prepared :sensitivity)))
      (when provenance
        (setf (memory-provenance updated) provenance-object))
      (when confidence (setf (memory-confidence updated) confidence))
      (when expires-at (setf (memory-expires-at updated) expires-at))
      (when valid-from (setf (memory-valid-from updated) valid-from))
      (when valid-until (setf (memory-valid-until updated) valid-until))
      (when importance (setf (memory-importance updated) importance))
      (when tags (setf (memory-tags updated) tags))
      (when metadata (setf (memory-metadata updated) metadata))
      (when status
        (let* ((new-status (%keyword status))
               (transition-reason (memory-transition-reason
                                   (memory-status current) new-status)))
          (when transition-reason
            (error 'memory-validation-failed
                   :memory-id memory-id
                   :action :memory-update
                   :reason transition-reason))
          (setf (memory-status updated) new-status)))
      (setf (memory-version updated) (1+ (memory-version current))
            (memory-updated-at updated) (%memory-now))
      (validate-memory service updated)
      (%store-memory-version service current
                             :change-reason (or reason "superseded before update")
                             :store-p t)
      (when (null (memory-store-version-get (memory-service-store service)
                                            memory-id
                                            (memory-version updated)))
        (%store-memory-version service updated
                               :change-reason (or reason "update")
                               :store-p t))
      (memory-store-put (memory-service-store service) updated)
      (%emit-memory-event service :memory/updated
                          (%memory-record-event-payload
                           updated :context context :reason reason
                           :extra (list :previous-version
                                        (memory-version current)))
                          context)
      (if (and index-p
               (or content title metadata tags)
               (memory-service-vector-store service)
               (memory-service-embedder service)
               (not (member (memory-status updated)
                            '(:deleted :deletion-pending :superseded :expired)
                            :test #'eq)))
          (let ((reindex-base (copy-memory-record updated)))
            (setf (memory-status reindex-base) :persisted)
            (%index-memory-record service reindex-base context))
          (memory-store-get (memory-service-store service) memory-id)))))

(defgeneric forget-memory (service memory-id &key principal tenant-id context
                                           reason purge-history))

(defmethod forget-memory ((service memory-service) memory-id
                          &key principal tenant-id context reason
                               (purge-history t))
  (let ((current (memory-store-get (memory-service-store service) memory-id)))
    (unless current
      (return-from forget-memory
        (list :memory-id memory-id :deleted-p nil :already-absent-p t)))
    (authorize-memory-access service :memory-delete current
                             :context context
                             :principal principal
                             :tenant-id tenant-id
                             :store (memory-service-store service))
    (let* ((store (memory-service-store service))
           (versions (length (memory-store-versions store memory-id)))
           (embeddings (length (memory-store-embedding-list store memory-id)))
           (vector-deleted-p nil)
           (vector-store (memory-service-vector-store service))
           (derived-count 0))
      (when vector-store
        (setf vector-deleted-p (delete-vector vector-store memory-id)))
      (dolist (reference (memory-store-embedding-list store memory-id))
        (memory-store-embedding-delete
         store memory-id :embedding-id (or (embedding-id reference)
                                          (embedding-model-id reference))))
      (when purge-history
        (memory-store-version-delete-list store memory-id))
      (dolist (candidate (memory-store-list store))
        (let ((references (memory-source-references candidate)))
          (when (and (or (some (lambda (reference)
                                 (or (%identifier= reference memory-id)
                                     (and (%plist-p reference)
                                          (%identifier= (getf reference :memory-id)
                                                        memory-id))))
                               references)
                         (and (typep candidate 'memory-summary)
                              (some (lambda (source-id)
                                      (%identifier= source-id memory-id))
                                    (memory-summary-source-memory-ids candidate))))
                     (not (%identifier= (memory-id candidate) memory-id)))
            (incf derived-count)
            (let* ((copy (copy-memory-record candidate))
                   (remaining-summary-ids
                     (when (typep candidate 'memory-summary)
                       (remove memory-id
                               (memory-summary-source-memory-ids candidate)
                               :test #'%identifier=)))
                   (remaining-references
                     (remove-if (lambda (reference)
                                  (or (%identifier= reference memory-id)
                                      (and (%plist-p reference)
                                           (%identifier= (getf reference :memory-id)
                                                         memory-id))))
                                (memory-source-references copy))))
              (if (and (typep candidate 'memory-summary)
                       (null remaining-summary-ids)
                       (or (null (memory-summary-source-memory-ids candidate))
                           t))
                  (progn
                    (memory-store-delete store (memory-id candidate))
                    (memory-store-version-delete-list store (memory-id candidate))
                    (memory-store-embedding-delete store (memory-id candidate))
                    (when vector-store
                      (delete-vector vector-store (memory-id candidate)))
                    (setf derived-count (1- derived-count)))
                  (progn
                    (setf (memory-source-references copy) remaining-references)
                    (when (typep copy 'memory-summary)
                      (setf (slot-value copy 'source-memory-ids)
                            remaining-summary-ids))
                    (setf (memory-metadata copy)
                          (append (list :forgotten-source-ids
                                        (adjoin memory-id
                                                (getf (memory-metadata copy)
                                                      :forgotten-source-ids)
                                                :test #'equal))
                                  (memory-metadata copy)))
                    (memory-store-put store copy)))))))
      (let ((deleting (copy-memory-record current)))
        (when (valid-memory-transition-p (memory-status deleting) :deletion-pending)
          (setf (memory-status deleting) :deletion-pending))
        (when (valid-memory-transition-p (memory-status deleting) :deleted)
          (setf (memory-status deleting) :deleted))
        (setf (memory-updated-at deleting) (%memory-now))
        (memory-store-put store deleting)
        (%emit-memory-event service :memory/deleted
                            (%memory-record-event-payload
                             deleting :context context :reason reason)
                            context))
      (memory-store-delete store memory-id)
      (list :memory-id memory-id
            :deleted-p t
            :purged-versions versions
            :purged-embeddings embeddings
            :purged-vector-p vector-deleted-p
            :purged-derived-references derived-count
            :reason reason))))

(defgeneric expire-memory (service &key now scope tenant-id context principal
                                      limit))

(defmethod expire-memory ((service memory-service)
                          &key (now (%memory-now)) scope tenant-id context
                               principal (limit nil))
  (let* ((store (memory-service-store service))
         (scope-id (cond
                     ((typep scope 'memory-scope) (scope-id scope))
                     (scope scope)
                     (t nil)))
         (candidates
           (remove-if-not
            (lambda (record)
              (and (not (member (memory-status record)
                                '(:expired :deleted :deletion-pending :superseded
                                  :rejected)
                                :test #'eq))
                   (or (null scope-id)
                       (%identifier= (memory-scope-id record) scope-id))
                   (or (null tenant-id)
                       (%identifier= (memory-tenant-id record) tenant-id))
                   (memory-record-expired-p record :now now)))
            (memory-store-list store :scope-id scope-id :tenant-id tenant-id)))
         (bounded (if (and limit (integerp limit) (>= limit 0))
                      (subseq candidates 0 (min limit (length candidates)))
                      candidates))
         (expired '()))
    (dolist (record bounded)
      (when context
        (authorize-memory-access service :memory-write record
                                 :context context
                                 :principal principal
                                 :tenant-id tenant-id
                                 :store store))
      (let ((copy (copy-memory-record record)))
        (when (valid-memory-transition-p (memory-status copy) :expired)
          (setf (memory-status copy) :expired
                (memory-updated-at copy) now)
          (memory-store-put store copy)
          (%emit-memory-event service :memory/expired
                              (%memory-record-event-payload
                               copy :context context :reason "retention expiry")
                              context)
          (push copy expired))))
    (nreverse expired)))
