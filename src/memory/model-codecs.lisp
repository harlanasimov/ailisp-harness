(in-package #:ailh-memory)

(defun copy-memory-record (record)
  (memory-record-from-plist (memory-record-to-plist record)))

(defun memory-record-to-plist (record)
  (check-type record memory-record)
  (let ((base
         (list :record-class (%record-class-keyword record)
               :id (memory-id record)
               :memory-type (memory-type record)
               :scope-id (memory-scope-id record)
               :scope (let ((scope (memory-scope record)))
                        (if (typep scope 'memory-scope)
                            (memory-scope-to-plist scope)
                            scope))
               :owner-id (memory-owner-id record)
               :tenant-id (memory-tenant-id record)
               :title (%copy-safe-data (memory-title record))
               :content (%copy-safe-data (memory-content record))
               :content-format (memory-content-format record)
               :metadata (%copy-safe-data (memory-metadata record))
               :provenance (memory-provenance-to-plist (memory-provenance record))
               :confidence (memory-confidence record)
               :status (memory-status record)
               :version (memory-version record)
               :created-at (memory-created-at record)
               :updated-at (memory-updated-at record)
               :expires-at (memory-expires-at record)
               :valid-from (memory-valid-from record)
               :valid-until (memory-valid-until record)
               :importance (memory-importance record)
               :sensitivity (memory-record-sensitivity record)
               :tags (copy-list (memory-tags record))
               :source-references (%copy-safe-data (memory-source-references record)))))
    (append
     base
     (cond
       ((typep record 'episode)
        (list :episode-type (episode-type record)
              :participants (%copy-safe-data (episode-participants record))
              :started-at (episode-started-at record)
              :ended-at (episode-ended-at record)
              :events (mapcar #'episode-event-to-plist (episode-events record))
              :outcome (%copy-safe-data (episode-outcome record))
              :episode-summary (%copy-safe-data (episode-summary record))
              :related-memory-ids (%copy-safe-data
                                   (episode-related-memory-ids record))))
       ((typep record 'memory-fact)
        (list :subject (%copy-safe-data (memory-fact-subject record))
              :predicate (%copy-safe-data (memory-fact-predicate record))
              :object (%copy-safe-data (memory-fact-object record))
              :fact-value (%copy-safe-data (memory-fact-value record))
              :fact-unit (%copy-safe-data (memory-fact-unit record))
              :fact-status (memory-fact-status record)
              :contradicts (%copy-safe-data (memory-fact-contradicts record))))
       ((typep record 'memory-summary)
        (list :source-memory-ids (%copy-safe-data
                                  (memory-summary-source-memory-ids record))
              :summary-level (memory-summary-level record)
              :compression-version (memory-summary-compression-version record)
              :coverage (%copy-safe-data (memory-summary-coverage record))
              :omitted-information
              (%copy-safe-data (memory-summary-omitted-information record))))
       (t nil)))))

(defun memory-record-from-plist (plist)
  (unless (%plist-p plist)
    (error 'memory-validation-failed
           :reason (format nil "Memory record plist is malformed: ~S." plist)))
  (let* ((class-key (or (%keyword (getf plist :record-class)) :memory-item))
         (scope-value (let ((scope (getf plist :scope)))
                        (cond
                          ((typep scope 'memory-scope) scope)
                          ((%plist-p scope) (memory-scope-from-plist scope))
                          (t (make-memory-scope
                              :scope-id (or (getf plist :scope-id)
                                            (getf plist :id))
                              :owner-id (getf plist :owner-id)
                              :tenant-id (getf plist :tenant-id))))))
         (memory-type (or (%keyword (getf plist :memory-type)) :semantic))
         (class (case class-key
                  (:episode 'episode)
                  (:memory-fact 'memory-fact)
                  (:memory-summary 'memory-summary)
                  (:memory-item 'memory-item)
                  (otherwise (case memory-type
                               (:episodic 'episode)
                               (:semantic (if (or (getf plist :subject)
                                                  (getf plist :predicate))
                                              'memory-fact
                                              'memory-item))
                               (otherwise 'memory-item)))))
         (initargs
           (list
            :id (getf plist :id)
            :memory-type memory-type
            :scope scope-value
            :owner-id (getf plist :owner-id)
            :tenant-id (getf plist :tenant-id)
            :title (getf plist :title)
            :content (getf plist :content)
            :content-format (or (%keyword (getf plist :content-format)) :text)
            :metadata (getf plist :metadata)
            :provenance (memory-provenance-from-plist (getf plist :provenance))
            :confidence (or (getf plist :confidence) 0.5)
            :status (or (%keyword (getf plist :status)) :candidate)
            :version (or (getf plist :version) 1)
            :created-at (getf plist :created-at)
            :updated-at (getf plist :updated-at)
            :expires-at (getf plist :expires-at)
            :valid-from (getf plist :valid-from)
            :valid-until (getf plist :valid-until)
            :importance (or (getf plist :importance) 0.5)
            :sensitivity (or (%keyword (getf plist :sensitivity)) :internal)
            :tags (copy-list (getf plist :tags))
            :source-references (getf plist :source-references))))
    (when (subtypep class 'episode)
      (setf initargs
            (append initargs
                    (list
                     :episode-type (or (%keyword (getf plist :episode-type)) :conversation)
                     :participants (getf plist :participants)
                     :started-at (getf plist :started-at)
                     :ended-at (getf plist :ended-at)
                     :events (mapcar #'episode-event-from-plist (getf plist :events))
                     :outcome (getf plist :outcome)
                     :episode-summary (getf plist :episode-summary)
                     :related-memory-ids (getf plist :related-memory-ids)))))
    (when (subtypep class 'memory-fact)
      (setf initargs
            (append initargs
                    (list
                     :subject (getf plist :subject)
                     :predicate (getf plist :predicate)
                     :object (getf plist :object)
                     :fact-value (getf plist :fact-value)
                     :fact-unit (getf plist :fact-unit)
                     :fact-status (or (%keyword (getf plist :fact-status)) :unverified)
                     :contradicts (getf plist :contradicts)))))
    (when (subtypep class 'memory-summary)
      (setf initargs
            (append initargs
                    (list
                     :source-memory-ids (getf plist :source-memory-ids)
                     :summary-level (or (%keyword (getf plist :summary-level)) :episode)
                     :compression-version (getf plist :compression-version)
                     :coverage (getf plist :coverage)
                     :omitted-information (getf plist :omitted-information)))))
    (let ((record (apply #'make-instance class initargs)))
      (validate-memory-record record))))

(defun memory-record-object-keywords ()
  '(:id :memory-type :scope :owner-id :tenant-id :title :content
    :content-format :metadata :provenance :confidence :status :version
    :created-at :updated-at :expires-at :valid-from :valid-until :importance
    :sensitivity :tags :source-references :subject :predicate :object
    :fact-value :fact-unit :fact-status :contradicts :source-memory-ids
    :summary-level :compression-version :coverage :omitted-information
    :episode-type :participants :started-at :ended-at :events :outcome
    :episode-summary :related-memory-ids))

(defun episode-event-to-plist (event)
  (check-type event episode-event)
  (list :event-id (episode-event-id event)
        :event-type (episode-event-type event)
        :timestamp (episode-event-timestamp event)
        :actor (episode-event-actor event)
        :input-reference (%copy-safe-data (episode-event-input-reference event))
        :output-reference (%copy-safe-data (episode-event-output-reference event))
        :result (%copy-safe-data (episode-event-result event))
        :metadata (%copy-safe-data (episode-event-metadata event))))

(defun episode-event-from-plist (plist)
  (when plist
    (when (typep plist 'episode-event) (return-from episode-event-from-plist plist))
    (unless (%plist-p plist)
      (error 'memory-validation-failed
             :reason (format nil "Episode event plist is malformed: ~S." plist)))
    (let ((event (make-instance 'episode-event
                                :event-id (or (getf plist :event-id) (getf plist :id))
                                :event-type (getf plist :event-type)
                                :timestamp (getf plist :timestamp)
                                :actor (getf plist :actor)
                                :input-reference (getf plist :input-reference)
                                :output-reference (getf plist :output-reference)
                                :result (getf plist :result)
                                :metadata (getf plist :metadata))))
      (when (episode-event-metadata event)
        (%ensure-proper-plist (episode-event-metadata event) :what "Episode event metadata"))
      event)))

(defun embedding-reference-to-plist (reference)
  (list :embedding-id (embedding-id reference)
        :memory-id (embedding-memory-id reference)
        :model-id (embedding-model-id reference)
        :vector-id (embedding-vector-id reference)
        :dimensions (embedding-dimensions reference)
        :created-at (embedding-created-at reference)
        :provider-id (embedding-provider-id reference)
        :metadata (%copy-safe-data (embedding-metadata reference))))

(defun embedding-reference-from-plist (plist)
  (let ((reference (make-instance 'embedding-reference
                                  :embedding-id (or (getf plist :embedding-id)
                                                    (getf plist :id))
                                  :memory-id (getf plist :memory-id)
                                  :model-id (getf plist :model-id)
                                  :vector-id (getf plist :vector-id)
                                  :dimensions (getf plist :dimensions)
                                  :created-at (getf plist :created-at)
                                  :provider-id (getf plist :provider-id)
                                  :metadata (getf plist :metadata))))
    (%validate-identifier (embedding-memory-id reference) :what "Embedding memory id")
    reference))

(defun validate-knowledge-entity (entity)
  (unless (typep entity 'knowledge-entity)
    (error 'memory-graph-invalid
           :reason (format nil "Expected KNOWLEDGE-ENTITY, got ~S." entity)))
  (%validate-identifier (knowledge-entity-id entity) :what "Entity id"
                        :condition 'memory-graph-invalid)
  (%validate-identifier (canonical-name entity) :what "Entity canonical name"
                        :condition 'memory-graph-invalid)
  (%validate-identifier (entity-scope-id entity) :what "Entity scope id"
                        :condition 'memory-graph-invalid)
  (when (entity-tenant-id entity)
    (%validate-identifier (entity-tenant-id entity) :what "Entity tenant id"
                          :condition 'memory-graph-invalid))
  (when (entity-attributes entity)
    (%ensure-proper-plist (entity-attributes entity) :what "Entity attributes"))
  (when (entity-provenance entity)
    (validate-memory-provenance
     (if (typep (entity-provenance entity) 'memory-provenance)
         (entity-provenance entity)
         (memory-provenance-from-plist (entity-provenance entity)))
     :required-p nil))
  entity)

(defun knowledge-entity-to-plist (entity)
  (check-type entity knowledge-entity)
  (list :entity-id (knowledge-entity-id entity)
        :entity-type (entity-type entity)
        :canonical-name (canonical-name entity)
        :aliases (copy-list (entity-aliases entity))
        :scope-id (entity-scope-id entity)
        :tenant-id (entity-tenant-id entity)
        :attributes (%copy-safe-data (entity-attributes entity))
        :provenance (memory-provenance-to-plist
                     (let ((p (entity-provenance entity)))
                       (if (typep p 'memory-provenance) p nil)))
        :confidence (entity-confidence entity)
        :created-at (entity-created-at entity)
        :updated-at (entity-updated-at entity)))

(defun knowledge-entity-from-plist (plist)
  (let ((entity (make-instance 'knowledge-entity
                               :entity-id (or (getf plist :entity-id)
                                              (getf plist :id))
                               :entity-type (or (%keyword (getf plist :entity-type))
                                                :generic)
                               :canonical-name (getf plist :canonical-name)
                               :aliases (copy-list (getf plist :aliases))
                               :scope-id (getf plist :scope-id)
                               :tenant-id (getf plist :tenant-id)
                               :attributes (getf plist :attributes)
                               :provenance (memory-provenance-from-plist
                                            (getf plist :provenance))
                               :confidence (or (getf plist :confidence) 1.0)
                               :created-at (getf plist :created-at)
                               :updated-at (getf plist :updated-at))))
    (validate-knowledge-entity entity)))

(defun validate-knowledge-relation (relation)
  (unless (typep relation 'knowledge-relation)
    (error 'memory-relation-invalid
           :reason (format nil "Expected KNOWLEDGE-RELATION, got ~S." relation)))
  (%validate-identifier (knowledge-relation-id relation) :what "Relation id"
                        :condition 'memory-relation-invalid)
  (%validate-identifier (relation-subject-id relation) :what "Relation subject id"
                        :condition 'memory-relation-invalid)
  (%validate-identifier (relation-object-id relation) :what "Relation object id"
                        :condition 'memory-relation-invalid)
  (unless (memory-relation-type-p (relation-predicate relation))
    (error 'memory-relation-invalid
           :reason (format nil "Unsupported relation predicate ~S."
                           (relation-predicate relation))))
  (%validate-identifier (relation-scope-id relation) :what "Relation scope id"
                        :condition 'memory-relation-invalid)
  (when (relation-attributes relation)
    (%ensure-proper-plist (relation-attributes relation) :what "Relation attributes"))
  relation)

(defun knowledge-relation-to-plist (relation)
  (check-type relation knowledge-relation)
  (list :relation-id (knowledge-relation-id relation)
        :subject-id (relation-subject-id relation)
        :predicate (relation-predicate relation)
        :object-id (relation-object-id relation)
        :scope-id (relation-scope-id relation)
        :tenant-id (relation-tenant-id relation)
        :attributes (%copy-safe-data (relation-attributes relation))
        :provenance (memory-provenance-to-plist
                     (let ((p (relation-provenance relation)))
                       (if (typep p 'memory-provenance) p nil)))
        :confidence (relation-confidence relation)
        :created-at (relation-created-at relation)
        :updated-at (relation-updated-at relation)))

(defun knowledge-relation-from-plist (plist)
  (let ((relation (make-instance 'knowledge-relation
                                 :relation-id (or (getf plist :relation-id)
                                                  (getf plist :id))
                                 :subject-id (getf plist :subject-id)
                                 :predicate (%keyword (getf plist :predicate))
                                 :object-id (getf plist :object-id)
                                 :scope-id (getf plist :scope-id)
                                 :tenant-id (getf plist :tenant-id)
                                 :attributes (getf plist :attributes)
                                 :provenance (memory-provenance-from-plist
                                              (getf plist :provenance))
                                 :confidence (or (getf plist :confidence) 1.0)
                                 :created-at (getf plist :created-at)
                                 :updated-at (getf plist :updated-at))))
    (validate-knowledge-relation relation)))

(defun memory-artifact-reference-to-plist (reference)
  (check-type reference memory-artifact-reference)
  (list :reference-id (memory-artifact-reference-id reference)
        :memory-id (memory-artifact-reference-memory-id reference)
        :artifact-id (memory-artifact-reference-artifact-id reference)
        :locator (%copy-safe-data (memory-artifact-reference-locator reference))
        :media-type (memory-artifact-reference-media-type reference)
        :digest (memory-artifact-reference-digest reference)
        :size (memory-artifact-reference-size reference)
        :metadata (%copy-safe-data (memory-artifact-reference-metadata reference))))

(defun memory-artifact-reference-from-plist (plist)
  (let* ((locator-value (getf plist :locator))
         (locator (if (and locator-value (%plist-p locator-value))
                      (apply #'make-artifact-locator locator-value)
                      locator-value))
         (reference (make-instance 'memory-artifact-reference
                                   :reference-id (or (getf plist :reference-id)
                                                     (getf plist :id))
                                   :memory-id (getf plist :memory-id)
                                   :artifact-id (getf plist :artifact-id)
                                   :locator locator
                                   :media-type (getf plist :media-type)
                                   :digest (getf plist :digest)
                                   :size (getf plist :size)
                                   :metadata (getf plist :metadata))))
    (%validate-identifier (memory-artifact-reference-id reference)
                          :what "Artifact reference id")
    (%validate-identifier (memory-artifact-reference-memory-id reference)
                          :what "Artifact reference memory id")
    (when (memory-artifact-reference-artifact-id reference)
      (unless (artifact-id-p (memory-artifact-reference-artifact-id reference))
        (error 'memory-validation-failed
               :reason "Artifact reference contains an invalid artifact id.")))
    (when (memory-artifact-reference-media-type reference)
      (unless (artifact-media-type-p (memory-artifact-reference-media-type reference))
        (error 'memory-validation-failed
               :reason "Artifact reference contains an invalid media type.")))
    (when (memory-artifact-reference-digest reference)
      (unless (artifact-digest-p (memory-artifact-reference-digest reference))
        (error 'memory-validation-failed
               :reason "Artifact reference contains an invalid digest.")))
    reference))

(defun memory-version-to-plist (version)
  (check-type version memory-version)
  (list :id (memory-version-id version)
        :memory-id (memory-version-memory-id version)
        :version-number (memory-version-number version)
        :content (%copy-safe-data (memory-version-content version))
        :metadata (%copy-safe-data (memory-version-metadata version))
        :provenance (memory-provenance-to-plist
                     (let ((p (memory-version-provenance version)))
                       (if (typep p 'memory-provenance) p nil)))
        :change-reason (memory-version-change-reason version)
        :created-at (memory-version-created-at version)))

(defun memory-version-from-plist (plist)
  (make-instance 'memory-version
                 :id (getf plist :id)
                 :memory-id (getf plist :memory-id)
                 :version-number (getf plist :version-number)
                 :content (getf plist :content)
                 :metadata (getf plist :metadata)
                 :provenance (memory-provenance-from-plist (getf plist :provenance))
                 :change-reason (getf plist :change-reason)
                 :created-at (getf plist :created-at)))

(defun memory-search-result-to-plist (result)
  (list :memory-id (or (memory-search-result-memory-id result)
                       (memory-id (memory-search-result-memory result)))
        :memory (when (memory-search-result-memory result)
                  (memory-record-to-plist (memory-search-result-memory result)))
        :score (memory-search-result-score result)
        :matched-by (memory-search-result-matched-by result)
        :ranking-features (%copy-safe-data
                           (memory-search-result-ranking-features result))
        :temporal-filter (%copy-safe-data
                          (memory-search-result-temporal-filter result))
        :reason (memory-search-result-reason result)))

(defun memory-context-item-to-plist (item)
  (list :memory-id (memory-context-item-memory-id item)
        :memory-type (memory-context-item-memory-type item)
        :content (%copy-safe-data (memory-context-item-content item))
        :source-reference (%copy-safe-data
                           (memory-context-item-source-reference item))
        :confidence (memory-context-item-confidence item)
        :verification-status (memory-context-item-verification-status item)
        :observed-at (memory-context-item-observed-at item)
        :valid-from (memory-context-item-valid-from item)
        :valid-until (memory-context-item-valid-until item)
        :scope-id (memory-context-item-scope-id item)
        :tenant-id (memory-context-item-tenant-id item)
        :trust-level (memory-context-item-trust-level item)
        :untrusted-p (memory-context-item-untrusted-p item)
        :instruction-authority-p nil
        :provenance (memory-provenance-describe
                     (memory-context-item-provenance item))
        :token-count (memory-context-item-token-count item)))

(defun %string-empty (value)
  (or (null value) (zerop (length value))))
