(in-package #:ailh-memory)

;;; Scope, provenance, ACL, and lifecycle metadata

(defclass memory-scope ()
  ((scope-id :initarg :scope-id :initarg :id :reader scope-id)
   (scope-type :initarg :scope-type :initform :project :reader scope-type)
   (parent-scope-id :initarg :parent-scope-id :initform nil
                    :reader parent-scope-id)
   (scope-owner-id :initarg :owner-id :initarg :owner :initarg :scope-owner-id :initform nil
                   :reader scope-owner-id)
   (scope-tenant-id :initarg :tenant-id :initarg :scope-tenant-id :initform nil
                    :reader scope-tenant-id)
   (scope-sharing-policy :initarg :sharing-policy :initarg :scope-sharing-policy
                         :initform :private :reader scope-sharing-policy)
   (scope-access-policy :initarg :access-policy :initarg :scope-access-policy
                        :initform nil :reader scope-access-policy)
   (scope-retention-policy :initarg :retention-policy
                           :initarg :scope-retention-policy
                           :initform nil :reader scope-retention-policy)
   (scope-description :initarg :description :initform nil :reader scope-description)
   (scope-created-at :initarg :created-at :initform nil :reader scope-created-at)
   (scope-updated-at :initarg :updated-at :initform nil :reader scope-updated-at)
   (scope-metadata :initarg :metadata :initform nil :reader scope-metadata))
  (:documentation "RFC-0013 memory scope with ownership, tenant, sharing, and retention policy."))

(defun make-memory-scope (&key (scope-id nil scope-id-supplied-p) id
                               (scope-type :project)
                               parent-scope-id owner-id owner scope-owner-id
                               tenant-id scope-tenant-id
                               (sharing-policy :private) scope-sharing-policy
                               access-policy scope-access-policy
                               retention-policy scope-retention-policy
                               description
                               (created-at nil created-at-supplied-p)
                               updated-at metadata)
  "Create and validate a MEMORY-SCOPE."
  (declare (ignore scope-id-supplied-p))
  (let ((scope (make-instance
                'memory-scope
                :scope-id (or scope-id id)
                :scope-type (%keyword scope-type :project)
                :parent-scope-id parent-scope-id
                :owner-id (or scope-owner-id owner-id owner)
                :tenant-id (or scope-tenant-id tenant-id)
                :sharing-policy (%keyword (or scope-sharing-policy sharing-policy) :private)
                :access-policy (or scope-access-policy access-policy)
                :retention-policy (or scope-retention-policy retention-policy)
                :description description
                :created-at (if created-at-supplied-p created-at (%memory-now))
                :updated-at (or updated-at (if created-at-supplied-p created-at (%memory-now)))
                :metadata metadata)))
    (validate-memory-scope scope)
    scope))

(defun validate-memory-scope (scope)
  "Validate SCOPE and return it; signal MEMORY-SCOPE-INVALID on failure."
  (unless (typep scope 'memory-scope)
    (error 'memory-scope-invalid
           :reason (format nil "Expected a MEMORY-SCOPE, got ~S." scope)))
  (%validate-identifier (scope-id scope) :what "Memory scope id"
                        :condition 'memory-scope-invalid)
  (%validate-keyword (scope-type scope) +memory-scope-types+
                     :what "Memory scope type" :condition 'memory-scope-invalid
                     :scope-id (scope-id scope))
  (when (parent-scope-id scope)
    (%validate-identifier (parent-scope-id scope) :what "Parent scope id"
                          :condition 'memory-scope-invalid
                          :scope-id (scope-id scope)))
  (when (scope-owner-id scope)
    (%validate-identifier (scope-owner-id scope) :what "Scope owner id"
                          :condition 'memory-scope-invalid
                          :scope-id (scope-id scope)))
  (when (scope-tenant-id scope)
    (%validate-identifier (scope-tenant-id scope) :what "Scope tenant id"
                          :condition 'memory-scope-invalid
                          :scope-id (scope-id scope)))
  (%validate-keyword (scope-sharing-policy scope)
                     '(:private :explicit :shared :tenant :public)
                     :what "Scope sharing policy" :condition 'memory-scope-invalid
                     :scope-id (scope-id scope))
  (when (scope-access-policy scope)
    (%ensure-proper-plist (scope-access-policy scope) :what "Scope access policy"))
  (when (scope-retention-policy scope)
    (%ensure-proper-plist (scope-retention-policy scope)
                          :what "Scope retention policy"))
  (when (scope-metadata scope)
    (%ensure-proper-plist (scope-metadata scope) :what "Scope metadata"))
  scope)

(defun copy-memory-scope (scope)
  (memory-scope-from-plist (memory-scope-to-plist scope)))

(defun memory-scope-to-plist (scope)
  (check-type scope memory-scope)
  (list :scope-id (scope-id scope)
        :scope-type (scope-type scope)
        :parent-scope-id (parent-scope-id scope)
        :owner-id (scope-owner-id scope)
        :tenant-id (scope-tenant-id scope)
        :sharing-policy (scope-sharing-policy scope)
        :access-policy (%copy-safe-data (scope-access-policy scope))
        :retention-policy (%copy-safe-data (scope-retention-policy scope))
        :description (%copy-safe-data (scope-description scope))
        :created-at (scope-created-at scope)
        :updated-at (scope-updated-at scope)
        :metadata (%copy-safe-data (scope-metadata scope))))

(defun memory-scope-from-plist (plist)
  (check-type plist list)
  (let ((scope (make-instance 'memory-scope
                              :scope-id (getf plist :scope-id)
                              :scope-type (or (getf plist :scope-type)
                                              (getf plist :type) :project)
                              :parent-scope-id (getf plist :parent-scope-id)
                              :owner-id (or (getf plist :owner-id)
                                            (getf plist :scope-owner-id))
                              :tenant-id (or (getf plist :tenant-id)
                                             (getf plist :scope-tenant-id))
                              :sharing-policy (or (getf plist :sharing-policy)
                                                  (getf plist :scope-sharing-policy)
                                                  :private)
                              :access-policy (or (getf plist :access-policy)
                                                 (getf plist :scope-access-policy))
                              :retention-policy (or (getf plist :retention-policy)
                                                    (getf plist :scope-retention-policy))
                              :description (getf plist :description)
                              :created-at (getf plist :created-at)
                              :updated-at (getf plist :updated-at)
                              :metadata (getf plist :metadata))))
    (validate-memory-scope scope)))

(defclass memory-provenance ()
  ((source-type :initarg :source-type :initform nil :reader provenance-source-type)
   (source-id :initarg :source-id :initform nil :reader provenance-source-id)
   (source-agent-id :initarg :source-agent-id :initform nil
                    :reader provenance-source-agent-id)
   (source-user-id :initarg :source-user-id :initform nil
                   :reader provenance-source-user-id)
   (observed-at :initarg :observed-at :initform nil :reader provenance-observed-at)
   (recorded-at :initarg :recorded-at :initform nil :reader provenance-recorded-at)
   (transformation :initarg :transformation :initform nil
                   :reader provenance-transformation)
   (verification-status :initarg :verification-status :initform :unverified
                        :reader provenance-verification-status)
   (evidence-references :initarg :evidence-references :initform nil
                        :reader provenance-evidence-references)
   (metadata :initarg :metadata :initform nil :reader provenance-metadata))
  (:documentation "RFC-0013 memory provenance record."))

(defun make-memory-provenance (&key source-type source-id source-agent-id
                                    source-user-id observed-at recorded-at
                                    transformation (verification-status :unverified)
                                    evidence-references metadata)
  "Create and validate a MEMORY-PROVENANCE object."
  (let ((provenance
         (make-instance 'memory-provenance
                        :source-type (%keyword source-type)
                        :source-id source-id
                        :source-agent-id source-agent-id
                        :source-user-id source-user-id
                        :observed-at (or observed-at recorded-at (%memory-now))
                        :recorded-at (or recorded-at (%memory-now))
                        :transformation transformation
                        :verification-status (%keyword verification-status :unverified)
                        :evidence-references evidence-references
                        :metadata metadata)))
    (validate-memory-provenance provenance)
    provenance))

(defun validate-memory-provenance (provenance &key (required-p t))
  "Validate PROVENANCE; when REQUIRED-P is true, missing provenance is an error."
  (when (null provenance)
    (if required-p
        (error 'memory-provenance-missing
               :reason "Long-term memory records require provenance metadata.")
        (return-from validate-memory-provenance nil)))
  (unless (typep provenance 'memory-provenance)
    (error 'memory-provenance-invalid
           :reason (format nil "Expected MEMORY-PROVENANCE, got ~S." provenance)))
  (let ((source-type (provenance-source-type provenance))
        (verification (provenance-verification-status provenance)))
    (unless (memory-source-type-p source-type)
      (error 'memory-provenance-invalid
             :reason (format nil "Unsupported provenance source type ~S." source-type)))
    (unless (memory-verification-status-p verification)
      (error 'memory-provenance-invalid
             :reason (format nil "Unsupported verification status ~S." verification)))
    (when (and (eq source-type :model-inference) (eq verification :verified))
      (error 'memory-provenance-invalid
             :reason "Model-inferred memory cannot be marked verified without human verification."))
    (when (and (eq verification :verified)
               (not (member source-type '(:human-verified :user-statement
                                          :tool-result :database-record :external-document)
                            :test #'eq)))
      (error 'memory-provenance-invalid
             :reason (format nil "Source type ~S cannot claim verified status." source-type)))
    (dolist (slot-value (list (provenance-source-id provenance)
                              (provenance-source-agent-id provenance)
                              (provenance-source-user-id provenance)))
      (when slot-value
        (%validate-identifier slot-value :what "Provenance source identifier"
                              :condition 'memory-provenance-invalid)))
    (dolist (time-value (list (provenance-observed-at provenance)
                              (provenance-recorded-at provenance)))
      (when time-value
        (%validate-non-negative time-value :what "Provenance timestamp")))
    (when (provenance-evidence-references provenance)
      (%require-safe-data (provenance-evidence-references provenance)
                          :what "Provenance evidence references"))
    (when (provenance-metadata provenance)
      (%ensure-proper-plist (provenance-metadata provenance)
                            :what "Provenance metadata"))
    provenance))

(defun memory-provenance-valid-p (provenance)
  (handler-case (progn (validate-memory-provenance provenance) t)
    (error () nil)))

(defun memory-provenance-required-p (memory-type)
  (not (eq memory-type :working)))

(defun memory-provenance-verified-p (provenance)
  (and (typep provenance 'memory-provenance)
       (eq (provenance-verification-status provenance) :verified)))

(defun memory-provenance-describe (provenance)
  (when provenance
    (list :source-type (provenance-source-type provenance)
          :source-id (provenance-source-id provenance)
          :source-agent-id (provenance-source-agent-id provenance)
          :source-user-id (provenance-source-user-id provenance)
          :observed-at (provenance-observed-at provenance)
          :recorded-at (provenance-recorded-at provenance)
          :transformation (provenance-transformation provenance)
          :verification-status (provenance-verification-status provenance)
          :evidence-references (length (provenance-evidence-references provenance)))))

(defun copy-memory-provenance (provenance)
  (memory-provenance-from-plist (memory-provenance-to-plist provenance)))

(defun memory-provenance-to-plist (provenance)
  (when provenance
    (check-type provenance memory-provenance)
    (list :source-type (provenance-source-type provenance)
          :source-id (provenance-source-id provenance)
          :source-agent-id (provenance-source-agent-id provenance)
          :source-user-id (provenance-source-user-id provenance)
          :observed-at (provenance-observed-at provenance)
          :recorded-at (provenance-recorded-at provenance)
          :transformation (%copy-safe-data (provenance-transformation provenance))
          :verification-status (provenance-verification-status provenance)
          :evidence-references (%copy-safe-data
                               (provenance-evidence-references provenance))
          :metadata (%copy-safe-data (provenance-metadata provenance)))))

(defun memory-provenance-from-plist (plist)
  (when plist
    (unless (%plist-p plist)
      (error 'memory-provenance-invalid
             :reason (format nil "Provenance plist is malformed: ~S." plist)))
    (let ((provenance
           (make-instance 'memory-provenance
                          :source-type (getf plist :source-type)
                          :source-id (getf plist :source-id)
                          :source-agent-id (or (getf plist :source-agent-id)
                                               (getf plist :agent-id))
                          :source-user-id (or (getf plist :source-user-id)
                                              (getf plist :user-id))
                          :observed-at (getf plist :observed-at)
                          :recorded-at (getf plist :recorded-at)
                          :transformation (getf plist :transformation)
                          :verification-status (or (getf plist :verification-status)
                                                   :unverified)
                          :evidence-references (getf plist :evidence-references)
                          :metadata (getf plist :metadata))))
      (validate-memory-provenance provenance))))

(defun make-memory-provenance-from-plist (plist)
  (memory-provenance-from-plist plist))

(defclass memory-acl ()
  ((acl-id :initarg :id :initform nil :reader memory-acl-id)
   (scope-id :initarg :scope-id :reader memory-acl-scope-id)
   (principal-id :initarg :principal-id :reader memory-acl-principal-id)
   (permissions :initarg :permissions :initform nil :reader memory-acl-permissions)
   (constraints :initarg :constraints :initform nil :reader memory-acl-constraints)
   (granted-by :initarg :granted-by :initform nil :reader memory-acl-granted-by)
   (granted-at :initarg :granted-at :initform nil :reader memory-acl-granted-at)
   (expires-at :initarg :expires-at :initform nil :reader memory-acl-expires-at))
  (:documentation "Memory access grant binding a principal, scope, and actions."))

(defun make-memory-acl (&key id scope-id principal-id permissions constraints
                             granted-by (granted-at nil granted-at-supplied-p)
                             expires-at)
  "Create and validate a MEMORY-ACL grant."
  (let ((acl (make-instance 'memory-acl
                            :id (or id (format nil "acl-~A-~A"
                                               scope-id principal-id))
                            :scope-id scope-id
                            :principal-id principal-id
                            :permissions permissions
                            :constraints constraints
                            :granted-by granted-by
                            :granted-at (if granted-at-supplied-p
                                            granted-at (%memory-now))
                            :expires-at expires-at)))
    (validate-memory-acl acl)
    acl))

(defun validate-memory-acl (acl)
  (unless (typep acl 'memory-acl)
    (error 'memory-validation-failed
           :reason "Expected a MEMORY-ACL object."))
  (%validate-identifier (memory-acl-scope-id acl) :what "ACL scope id")
  (%validate-identifier (memory-acl-principal-id acl) :what "ACL principal id")
  (unless (and (%proper-list-p (memory-acl-permissions acl))
               (every #'memory-access-action-p (memory-acl-permissions acl)))
    (error 'memory-validation-failed
           :reason (format nil "ACL permissions must be memory access actions, got ~S."
                           (memory-acl-permissions acl))))
  (when (memory-acl-constraints acl)
    (%ensure-proper-plist (memory-acl-constraints acl) :what "ACL constraints"))
  (when (memory-acl-expires-at acl)
    (%validate-non-negative (memory-acl-expires-at acl) :what "ACL expiry"))
  acl)

(defun copy-memory-acl (acl)
  (memory-acl-from-plist (memory-acl-to-plist acl)))

(defun memory-acl-to-plist (acl)
  (list :id (memory-acl-id acl)
        :scope-id (memory-acl-scope-id acl)
        :principal-id (memory-acl-principal-id acl)
        :permissions (copy-list (memory-acl-permissions acl))
        :constraints (%copy-safe-data (memory-acl-constraints acl))
        :granted-by (memory-acl-granted-by acl)
        :granted-at (memory-acl-granted-at acl)
        :expires-at (memory-acl-expires-at acl)))

(defun memory-acl-from-plist (plist)
  (let ((acl (make-instance 'memory-acl
                            :id (getf plist :id)
                            :scope-id (getf plist :scope-id)
                            :principal-id (getf plist :principal-id)
                            :permissions (mapcar #'%keyword (getf plist :permissions))
                            :constraints (getf plist :constraints)
                            :granted-by (getf plist :granted-by)
                            :granted-at (getf plist :granted-at)
                            :expires-at (getf plist :expires-at))))
    (validate-memory-acl acl)))

(defun memory-acl-expired-p (acl &key (now (%memory-now)))
  (let ((expires (memory-acl-expires-at acl)))
    (and expires (<= expires now))))

(defun %action-permission-match-p (granted requested)
  (or (eq granted requested)
      (eq granted :all)
      (eq granted :memory-admin)
      (and (eq requested :memory-read) (member granted '(:read :memory-query) :test #'eq))
      (and (eq requested :memory-query) (member granted '(:query :memory-read) :test #'eq))
      (and (eq requested :memory-write) (member granted '(:write :memory-update) :test #'eq))
      (and (eq requested :memory-update) (member granted '(:update :memory-write) :test #'eq))
      (and (eq requested :graph-read) (member granted '(:memory-read :read) :test #'eq))
      (and (eq requested :graph-write) (member granted '(:memory-write :write) :test #'eq))))

(defun memory-acl-allows-p (acl action &key (now (%memory-now)))
  (and (typep acl 'memory-acl)
       (not (memory-acl-expired-p acl :now now))
       (some (lambda (permission)
               (%action-permission-match-p permission action))
             (memory-acl-permissions acl))
       t))

;;; Core record classes

(defclass memory-record ()
  ((id :initarg :id :initform nil :reader memory-id)
   (memory-type :initarg :memory-type :initform :semantic :reader memory-type)
   (scope :initarg :scope :initform nil :reader memory-scope)
   (owner-id :initarg :owner-id :initform nil :reader memory-owner-id)
   (tenant-id :initarg :tenant-id :initform nil :reader memory-tenant-id)
   (title :initarg :title :initform nil :accessor memory-title)
   (content :initarg :content :initform nil :accessor memory-content)
   (content-format :initarg :content-format :initform :text
                   :accessor memory-content-format)
   (metadata :initarg :metadata :initform nil :accessor memory-metadata)
   (provenance :initarg :provenance :initform nil :accessor memory-provenance)
   (confidence :initarg :confidence :initform 0.5 :accessor memory-confidence)
   (status :initarg :status :initform :candidate :accessor memory-status)
   (version :initarg :version :initform 1 :accessor memory-version)
   (created-at :initarg :created-at :initform nil :reader memory-created-at)
   (updated-at :initarg :updated-at :initform nil :accessor memory-updated-at)
   (expires-at :initarg :expires-at :initform nil :accessor memory-expires-at)
   (valid-from :initarg :valid-from :initform nil :accessor memory-valid-from)
   (valid-until :initarg :valid-until :initform nil :accessor memory-valid-until)
   (importance :initarg :importance :initform 0.5 :accessor memory-importance)
   (sensitivity :initarg :sensitivity :initform :internal
                :reader %memory-record-sensitivity)
   (tags :initarg :tags :initform nil :accessor memory-tags)
   (source-references :initarg :source-references :initform nil
                      :accessor memory-source-references))
  (:documentation "Base RFC-0013 memory record."))

(defclass memory-item (memory-record) ()
  (:documentation "Atomic memory item."))

(defclass memory-fact (memory-item)
  ((subject :initarg :subject :initform nil :reader memory-fact-subject)
   (predicate :initarg :predicate :initform nil :reader memory-fact-predicate)
   (object :initarg :object :initform nil :reader memory-fact-object)
   (fact-value :initarg :fact-value :initform nil :reader memory-fact-value)
   (fact-unit :initarg :fact-unit :initform nil :reader memory-fact-unit)
   (fact-status :initarg :fact-status :initform :unverified
                :accessor memory-fact-status)
   (contradicts :initarg :contradicts :initform nil :accessor memory-fact-contradicts))
  (:documentation "Structured memory fact (subject, predicate, object/value)."))

(defclass memory-summary (memory-item)
  ((source-memory-ids :initarg :source-memory-ids :initform nil
                      :reader memory-summary-source-memory-ids)
   (summary-level :initarg :summary-level :initform :episode
                  :reader memory-summary-level)
   (compression-version :initarg :compression-version :initform nil
                        :reader memory-summary-compression-version)
   (coverage :initarg :coverage :initform nil :reader memory-summary-coverage)
   (omitted-information :initarg :omitted-information :initform nil
                        :reader memory-summary-omitted-information))
  (:documentation "Memory summary retaining source memory references."))

(defclass episode-event ()
  ((event-id :initarg :event-id :initarg :id :initform nil :reader episode-event-id)
   (event-type :initarg :event-type :initarg :type :initform nil
               :reader episode-event-type)
   (timestamp :initarg :timestamp :initform nil :reader episode-event-timestamp)
   (actor :initarg :actor :initform nil :reader episode-event-actor)
   (input-reference :initarg :input-reference :initform nil
                    :reader episode-event-input-reference)
   (output-reference :initarg :output-reference :initform nil
                     :reader episode-event-output-reference)
   (result :initarg :result :initform nil :reader episode-event-result)
   (metadata :initarg :metadata :initform nil :reader episode-event-metadata))
  (:documentation "Event belonging to an episodic memory."))

(defclass episode (memory-item)
  ((episode-type :initarg :episode-type :initform :conversation
                 :reader episode-type)
   (participants :initarg :participants :initform nil :reader episode-participants)
   (started-at :initarg :started-at :initform nil :reader episode-started-at)
   (ended-at :initarg :ended-at :initform nil :reader episode-ended-at)
   (events :initarg :events :initform nil :reader episode-events)
   (outcome :initarg :outcome :initform nil :reader episode-outcome)
   (episode-summary :initarg :episode-summary :initform nil
                    :reader episode-summary)
   (related-memory-ids :initarg :related-memory-ids :initform nil
                       :reader episode-related-memory-ids))
  (:documentation "Episodic memory capturing events, participants, and outcome."))

(defclass embedding-reference ()
  ((embedding-id :initarg :embedding-id :initarg :id :initform nil
                 :reader embedding-id)
   (memory-id :initarg :memory-id :reader embedding-memory-id)
   (model-id :initarg :model-id :initform nil :reader embedding-model-id)
   (vector-id :initarg :vector-id :initform nil :reader embedding-vector-id)
   (dimensions :initarg :dimensions :initform nil :reader embedding-dimensions)
   (created-at :initarg :created-at :initform nil :reader embedding-created-at)
   (provider-id :initarg :provider-id :initform nil :reader embedding-provider-id)
   (metadata :initarg :metadata :initform nil :reader embedding-metadata))
  (:documentation "Reference from a memory record to an external embedding vector."))

(defclass knowledge-entity ()
  ((entity-id :initarg :entity-id :initarg :id :initform nil
              :reader knowledge-entity-id)
   (entity-type :initarg :entity-type :initform :generic :reader entity-type)
   (canonical-name :initarg :canonical-name :reader canonical-name)
   (aliases :initarg :aliases :initform nil :reader entity-aliases)
   (scope-id :initarg :scope-id :reader entity-scope-id)
   (tenant-id :initarg :tenant-id :initform nil :accessor entity-tenant-id)
   (attributes :initarg :attributes :initform nil :reader entity-attributes)
   (provenance :initarg :provenance :initform nil :reader entity-provenance)
   (confidence :initarg :confidence :initform 1.0 :reader entity-confidence)
   (created-at :initarg :created-at :initform nil :accessor entity-created-at)
   (updated-at :initarg :updated-at :initform nil :accessor entity-updated-at))
  (:documentation "Knowledge graph entity."))

(defclass knowledge-relation ()
  ((relation-id :initarg :relation-id :initarg :id :initform nil
                :reader knowledge-relation-id)
   (subject-id :initarg :subject-id :reader relation-subject-id)
   (predicate :initarg :predicate :reader relation-predicate)
   (object-id :initarg :object-id :reader relation-object-id)
   (scope-id :initarg :scope-id :reader relation-scope-id)
   (tenant-id :initarg :tenant-id :initform nil :accessor relation-tenant-id)
   (attributes :initarg :attributes :initform nil :reader relation-attributes)
   (provenance :initarg :provenance :initform nil :reader relation-provenance)
   (confidence :initarg :confidence :initform 1.0 :reader relation-confidence)
   (created-at :initarg :created-at :initform nil :accessor relation-created-at)
   (updated-at :initarg :updated-at :initform nil :accessor relation-updated-at))
  (:documentation "Directed typed relation between two knowledge entities."))

(defclass memory-artifact-reference ()
  ((reference-id :initarg :reference-id :initarg :id :initform nil
                 :reader memory-artifact-reference-id)
   (memory-id :initarg :memory-id :reader memory-artifact-reference-memory-id)
   (artifact-id :initarg :artifact-id :reader memory-artifact-reference-artifact-id)
   (locator :initarg :locator :initform nil
            :reader memory-artifact-reference-locator)
   (media-type :initarg :media-type :initform nil
               :reader memory-artifact-reference-media-type)
   (digest :initarg :digest :initform nil
           :reader memory-artifact-reference-digest)
   (size :initarg :size :initform nil
         :reader memory-artifact-reference-size)
   (metadata :initarg :metadata :initform nil
             :reader memory-artifact-reference-metadata))
  (:documentation "Reference from memory to an artifact owned by ailh-content."))

(defclass memory-version ()
  ((id :initarg :id :initform nil :reader memory-version-id)
   (memory-id :initarg :memory-id :reader memory-version-memory-id)
   (version-number :initarg :version-number :initform 1
                   :reader memory-version-number)
   (content :initarg :content :initform nil :reader memory-version-content)
   (metadata :initarg :metadata :initform nil :reader memory-version-metadata)
   (provenance :initarg :provenance :initform nil :reader memory-version-provenance)
   (change-reason :initarg :change-reason :initform nil
                  :reader memory-version-change-reason)
   (created-at :initarg :created-at :initform nil :reader memory-version-created-at))
  (:documentation "Immutable historical version of a memory record."))

(defclass memory-search-result ()
  ((memory :initarg :memory :initform nil :reader memory-search-result-memory)
   (memory-id :initarg :memory-id :initform nil
              :reader memory-search-result-memory-id)
   (score :initarg :score :initform 0.0 :reader memory-search-result-score)
   (matched-by :initarg :matched-by :initform nil
               :reader memory-search-result-matched-by)
   (ranking-features :initarg :ranking-features :initform nil
                     :reader memory-search-result-ranking-features)
   (temporal-filter :initarg :temporal-filter :initform nil
                    :reader memory-search-result-temporal-filter)
   (reason :initarg :reason :initform nil :reader memory-search-result-reason))
  (:documentation "Search result with explainability metadata."))

(defclass memory-context-item ()
  ((memory-id :initarg :memory-id :reader memory-context-item-memory-id)
   (memory-type :initarg :memory-type :initform :semantic
                :reader memory-context-item-memory-type)
   (content :initarg :content :initform nil :reader memory-context-item-content)
   (source-reference :initarg :source-reference :initform nil
                     :reader memory-context-item-source-reference)
   (confidence :initarg :confidence :initform 0.5
               :reader memory-context-item-confidence)
   (verification-status :initarg :verification-status :initform :unverified
                        :reader memory-context-item-verification-status)
   (observed-at :initarg :observed-at :initform nil
                :reader memory-context-item-observed-at)
   (valid-from :initarg :valid-from :initform nil
               :reader memory-context-item-valid-from)
   (valid-until :initarg :valid-until :initform nil
                :reader memory-context-item-valid-until)
   (scope-id :initarg :scope-id :initform nil
             :reader memory-context-item-scope-id)
   (tenant-id :initarg :tenant-id :initform nil
              :reader memory-context-item-tenant-id)
   (trust-level :initarg :trust-level :initform :untrusted
                :reader memory-context-item-trust-level)
   (untrusted-p :initarg :untrusted-p :initform t
                :reader memory-context-item-untrusted-p)
   (instruction-authority-p :initarg :instruction-authority-p :initform nil
                            :reader memory-context-item-instruction-authority-p)
   (provenance :initarg :provenance :initform nil
               :reader memory-context-item-provenance)
   (token-count :initarg :token-count :initform nil
                :reader memory-context-item-token-count))
  (:documentation "Token-bounded projected memory item supplied as untrusted context data."))

(defun memory-record-p (value) (typep value 'memory-record))
(defun memory-item-p (value) (typep value 'memory-item))
(defun memory-fact-p (value) (typep value 'memory-fact))
(defun memory-summary-p (value) (typep value 'memory-summary))
(defun episode-p (value) (typep value 'episode))
(defun knowledge-entity-p (value) (typep value 'knowledge-entity))
(defun knowledge-relation-p (value) (typep value 'knowledge-relation))

(defun memory-scope-id (record)
  (and (typep record 'memory-record)
       (let ((scope (memory-scope record)))
         (cond
           ((typep scope 'memory-scope) (scope-id scope))
           (t scope)))))

(defun memory-source-references-of (record)
  (memory-source-references record))

(defun memory-record-sensitivity (record)
  (and (typep record 'memory-record)
       (slot-value record 'sensitivity)))

(defun (setf memory-record-sensitivity) (value record)
  (check-type record memory-record)
  (%validate-keyword value +memory-sensitivity-levels+
                     :what "Memory sensitivity level"
                     :action :memory-write :memory-id (memory-id record))
  (setf (slot-value record 'sensitivity) value))

(defun memory-record-set-sensitivity (record value)
  (setf (memory-record-sensitivity record) value))

(defun %record-class-keyword (record)
  (cond
    ((typep record 'episode) :episode)
    ((typep record 'memory-fact) :memory-fact)
    ((typep record 'memory-summary) :memory-summary)
    ((typep record 'memory-item) :memory-item)
    (t :memory-record)))

(defun make-memory-record (&rest args)
  "Create a memory record, choosing a subclass when the memory type requires it."
  (let* ((memory-type (%keyword (getf args :memory-type :semantic) :semantic))
         (class (case memory-type
                  (:episodic 'episode)
                  (:semantic (if (or (getf args :subject)
                                     (getf args :predicate))
                                 'memory-fact
                                 'memory-item))
                  (otherwise 'memory-item))))
    (apply #'make-instance class args)))

(defun make-memory-item (&rest args)
  (apply #'make-instance 'memory-item args))

(defun make-memory-fact (&rest args)
  (apply #'make-instance 'memory-fact args))

(defun make-memory-summary (&rest args)
  (apply #'make-instance 'memory-summary args))

(defun make-episode (&rest args)
  (apply #'make-instance 'episode :memory-type :episodic args))

(defun make-episode-event (&rest args)
  (apply #'make-instance 'episode-event args))

(defun make-embedding-reference (&rest args)
  (apply #'make-instance 'embedding-reference args))

(defun make-knowledge-entity (&rest args)
  (apply #'make-instance 'knowledge-entity args))

(defun make-knowledge-relation (&rest args)
  (apply #'make-instance 'knowledge-relation args))

(defun make-memory-artifact-reference (&rest args)
  (apply #'make-instance 'memory-artifact-reference args))

(defun make-memory-version (&rest args)
  (apply #'make-instance 'memory-version args))

(defun make-memory-search-result (&rest args)
  (apply #'make-instance 'memory-search-result args))

(defun make-memory-context-item (&rest args)
  (apply #'make-instance 'memory-context-item args))

(defun %normalize-scope (scope)
  (cond
    ((typep scope 'memory-scope) (validate-memory-scope scope))
    ((memory-scope-id-p scope) (validate-memory-scope (make-memory-scope :scope-id scope)))
    (t (error 'memory-scope-invalid
              :reason (format nil "Expected MEMORY-SCOPE or scope id, got ~S." scope)))))

(defun memory-scope-id-p (value)
  (or (typep value 'memory-scope)
      (%identifier-p value)))

(defun validate-memory-content (content &key (memory-type :semantic))
  (when (and (not (eq memory-type :artifact)) (null content))
    (error 'memory-content-invalid
           :reason "Memory content is required."))
  (unless (%safe-memory-content-p content)
    (error 'memory-unsafe-data
           :reason (format nil "Unsupported memory content value: ~S." content)))
  content)

(defun validate-memory-record (record &key (require-provenance t)
                                             (require-scope t))
  "Validate RECORD's structural model, lifecycle, scope, and provenance."
  (unless (typep record 'memory-record)
    (error 'memory-validation-failed
           :reason (format nil "Expected a MEMORY-RECORD, got ~S." record)))
  (%validate-identifier (memory-id record) :what "Memory id"
                        :condition 'memory-validation-failed)
  (unless (memory-type-p (memory-type record))
    (error 'memory-validation-failed
           :reason (format nil "Unsupported memory type ~S." (memory-type record))
           :memory-id (memory-id record)))
  (when (or require-scope (memory-scope record))
    (validate-memory-scope (%normalize-scope (memory-scope record))))
  (when (memory-owner-id record)
    (%validate-identifier (memory-owner-id record) :what "Memory owner id"
                          :condition 'memory-validation-failed
                          :memory-id (memory-id record)))
  (when (memory-tenant-id record)
    (%validate-identifier (memory-tenant-id record) :what "Memory tenant id"
                          :condition 'memory-validation-failed
                          :memory-id (memory-id record)))
  (validate-memory-content (memory-content record) :memory-type (memory-type record))
  (when (memory-title record)
    (%validate-string (memory-title record) :what "Memory title"
                      :condition 'memory-validation-failed
                      :memory-id (memory-id record)))
  (unless (%memory-content-format-p (memory-content-format record))
    (error 'memory-validation-failed
           :reason (format nil "Unsupported memory content format ~S."
                           (memory-content-format record))
           :memory-id (memory-id record)))
  (when (memory-metadata record)
    (%ensure-proper-plist (memory-metadata record) :what "Memory metadata"))
  (%validate-confidence (memory-confidence record) :what "Memory confidence")
  (%validate-non-negative (memory-importance record) :what "Memory importance")
  (unless (memory-status-p (memory-status record))
    (error 'memory-validation-failed
           :reason (format nil "Unsupported memory status ~S." (memory-status record))
           :memory-id (memory-id record)))
  (unless (and (integerp (memory-version record)) (plusp (memory-version record)))
    (error 'memory-validation-failed
           :reason (format nil "Memory version must be a positive integer, got ~S."
                           (memory-version record))
           :memory-id (memory-id record)))
  (when (memory-expires-at record)
    (%validate-non-negative (memory-expires-at record) :what "Memory expiry timestamp"))
  (when (memory-valid-from record)
    (%validate-non-negative (memory-valid-from record) :what "Memory valid-from timestamp"))
  (when (memory-valid-until record)
    (%validate-non-negative (memory-valid-until record) :what "Memory valid-until timestamp"))
  (when (and (memory-valid-from record) (memory-valid-until record)
             (> (memory-valid-from record) (memory-valid-until record)))
    (error 'memory-validation-failed
           :reason "Memory valid-from cannot be after valid-until."
           :memory-id (memory-id record)))
  (%validate-keyword (memory-record-sensitivity record) +memory-sensitivity-levels+
                     :what "Memory sensitivity level" :memory-id (memory-id record))
  (when (memory-tags record)
    (unless (and (%proper-list-p (memory-tags record))
                 (every #'stringp (memory-tags record)))
      (error 'memory-validation-failed
             :reason (format nil "Memory tags must be a list of strings, got ~S."
                             (memory-tags record))
             :memory-id (memory-id record))))
  (when (memory-source-references record)
    (%require-safe-data (memory-source-references record)
                        :what "Memory source references"))
  (if (and require-provenance
           (or (memory-provenance-required-p (memory-type record))
               (memory-provenance record)))
      (validate-memory-provenance (memory-provenance record)
                                  :required-p require-provenance)
      (when (memory-provenance record)
        (validate-memory-provenance (memory-provenance record) :required-p nil)))
  (when (typep record 'memory-fact)
    (when (or (memory-fact-subject record)
              (memory-fact-predicate record)
              (memory-fact-object record)
              (memory-fact-value record))
      (when (and (null (memory-fact-subject record))
                 (null (memory-fact-predicate record))
                 (null (memory-fact-object record)))
        (error 'memory-validation-failed
               :reason "A memory fact requires a subject and predicate or object."
               :memory-id (memory-id record))))
    (unless (memory-verification-status-p (memory-fact-status record))
      (error 'memory-validation-failed
             :reason (format nil "Unsupported fact status ~S."
                             (memory-fact-status record))
             :memory-id (memory-id record))))
  (when (typep record 'memory-summary)
    (when (memory-summary-source-memory-ids record)
      (%require-safe-data (memory-summary-source-memory-ids record)
                          :what "Summary source memory ids")))
  (when (typep record 'episode)
    (dolist (event (episode-events record))
      (unless (typep event 'episode-event)
        (error 'memory-validation-failed
               :reason (format nil "Episode events must be EPISODE-EVENT objects, got ~S."
                               event)
               :memory-id (memory-id record)))))
  record)


(defun memory-record-expired-p (record &key (now (%memory-now)))
  (or (eq (memory-status record) :expired)
      (let ((expires (memory-expires-at record))
            (until (memory-valid-until record)))
        (or (and expires (<= expires now))
            (and until (<= until now))))))

(defun memory-record-visible-p (record &key (now (%memory-now)) (include-expired nil))
  (and (typep record 'memory-record)
       (not (member (memory-status record)
                    '(:deleted :deletion-pending :superseded :rejected) :test #'eq))
       (or include-expired
           (and (not (memory-record-expired-p record :now now))
                (not (eq (memory-status record) :expired))))))

(defun memory-record-authority-p (record)
  "Memory data never carries instruction authority."
  (declare (ignore record))
  nil)

(defun memory-record-content-hash (record)
  (let ((fact-part
         (when (typep record 'memory-fact)
           (list (memory-fact-subject record)
                 (memory-fact-predicate record)
                 (memory-fact-object record)
                 (memory-fact-value record)))))
    (%memory-digest (memory-type record)
                    (memory-scope-id record)
                    (memory-record-normalized-text record)
                    fact-part)))

(defun memory-record-normalized-text (record)
  (let ((parts
         (append
          (list (%normalize-text (or (memory-title record) ""))
                (%normalize-text (memory-content record)))
          (when (typep record 'memory-fact)
            (list (%normalize-text (memory-fact-subject record))
                  (%normalize-text (memory-fact-predicate record))
                  (%normalize-text (memory-fact-object record))
                  (%normalize-text (memory-fact-value record))))
          (when (typep record 'episode)
            (list (%normalize-text (episode-summary record))
                  (%normalize-text (episode-outcome record))))
          (mapcar #'%normalize-text (memory-tags record)))))
    (string-trim '(#\Space) (format nil "~{~A~^ ~}" (remove-if #'string-empty-p parts)))))

(defun string-empty-p (value)
  (or (null value) (zerop (length value))))

(defun memory-record-describe (record &key (include-content-p nil))
  (append
   (list :id (memory-id record)
         :memory-type (memory-type record)
         :scope-id (memory-scope-id record)
         :owner-id (memory-owner-id record)
         :tenant-id (memory-tenant-id record)
         :status (memory-status record)
         :version (memory-version record)
         :confidence (memory-confidence record)
         :importance (memory-importance record)
         :sensitivity (memory-record-sensitivity record)
         :created-at (memory-created-at record)
         :updated-at (memory-updated-at record)
         :expires-at (memory-expires-at record)
         :provenance (memory-provenance-describe (memory-provenance record)))
   (when include-content-p
     (list :title (memory-title record)
           :content (memory-content record)
           :metadata (memory-metadata record)))))

