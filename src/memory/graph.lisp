(in-package #:ailh-memory)

;;; Knowledge graph API

(defgeneric add-entity (service entity &key context principal tenant-id capabilities))
(defgeneric update-entity (service entity-id patch &key context principal
                                                         tenant-id capabilities))
(defgeneric find-entity (service entity-id &key context principal tenant-id))
(defgeneric resolve-entity (service name &key scope scope-id context principal
                                          tenant-id))
(defgeneric remove-entity (service entity-id &key context principal tenant-id))
(defgeneric add-relation (service relation &key context principal tenant-id
                                                   capabilities))
(defgeneric remove-relation (service relation-id &key context principal tenant-id))
(defgeneric find-relations (service entity-id &key direction predicate scope-id
                                              context principal tenant-id))
(defgeneric traverse-graph (service start-id &key max-depth max-nodes max-edges
                                              max-time predicate direction
                                              context principal tenant-id))
(defgeneric query-graph (service query &key context principal tenant-id))
(defgeneric extract-entities (service source &key scope provenance context
                                             extractor dry-run principal tenant-id))

(defun %graph-scope-resource (service scope-id &optional tenant-id)
  (let ((scope (memory-store-scope-get (memory-service-store service) scope-id)))
    (unless scope
      (error 'memory-scope-invalid
             :scope-id scope-id
             :reason (format nil "Unknown memory scope ~S." scope-id)))
    (list :scope scope
          :scope-id (scope-id scope)
          :tenant-id (or tenant-id (scope-tenant-id scope))
          :owner-id (scope-owner-id scope))))

(defun %authorize-graph (service action scope-id tenant-id context principal
                         capabilities)
  (authorize-memory-access service action
                           (%graph-scope-resource service scope-id tenant-id)
                           :context context
                           :principal principal
                           :tenant-id tenant-id
                           :capabilities capabilities
                           :store (memory-service-store service)))

(defun %graph-event (service type payload context)
  (%emit-memory-event service type payload context))

(defun %entity-to-safe-plist (entity)
  (list :entity-id (knowledge-entity-id entity)
        :entity-type (entity-type entity)
        :canonical-name (canonical-name entity)
        :scope-id (entity-scope-id entity)
        :tenant-id (entity-tenant-id entity)
        :confidence (entity-confidence entity)))

(defun %relation-to-safe-plist (relation)
  (list :relation-id (knowledge-relation-id relation)
        :subject-id (relation-subject-id relation)
        :predicate (relation-predicate relation)
        :object-id (relation-object-id relation)
        :scope-id (relation-scope-id relation)
        :tenant-id (relation-tenant-id relation)
        :confidence (relation-confidence relation)))

(defun %ensure-entity-object (service entity)
  (let ((value
          (cond
            ((typep entity 'knowledge-entity) entity)
            ((%plist-p entity)
             (let* ((scope-id (or (getf entity :scope-id)
                                  (getf entity :scope)))
                    (scope (memory-store-scope-get
                            (memory-service-store service) scope-id)))
               (when (and scope-id (null scope))
                 (error 'memory-scope-invalid
                        :scope-id scope-id
                        :reason (format nil "Unknown memory scope ~S." scope-id)))
               (make-instance
                'knowledge-entity
                :entity-id (or (getf entity :entity-id) (getf entity :id)
                               (format nil "ent-~D-~D"
                                       (platform-universal-time)
                                       (random 1000000)))
                :entity-type (or (%keyword (getf entity :entity-type)) :generic)
                :canonical-name (or (getf entity :canonical-name)
                                    (getf entity :name))
                :aliases (copy-list (getf entity :aliases))
                :scope-id scope-id
                :tenant-id (or (getf entity :tenant-id)
                               (and scope (scope-tenant-id scope)))
                :attributes (getf entity :attributes)
                :provenance (memory-provenance-from-plist
                             (getf entity :provenance))
                :confidence (or (getf entity :confidence) 1.0)
                :created-at (%memory-now)
                :updated-at (%memory-now))))
            (t (error 'memory-graph-invalid
                      :reason (format nil "Expected KNOWLEDGE-ENTITY or plist, got ~S."
                                      entity))))))
    (validate-knowledge-entity value)
    value))

(defmethod add-entity ((service memory-service) entity
                       &key context principal tenant-id capabilities)
  (let* ((object (%ensure-entity-object service entity))
         (scope-id (entity-scope-id object))
         (effective-tenant (or (entity-tenant-id object) tenant-id)))
    (%authorize-graph service :graph-write scope-id effective-tenant
                      context principal capabilities)
    (let* ((store (memory-service-store service))
           (existing (memory-store-entity-get store (knowledge-entity-id object))))
      (when existing
        (error 'memory-graph-invalid
               :scope-id scope-id
               :reason (format nil "Knowledge entity ~S already exists."
                               (knowledge-entity-id object))))
      (let ((copy (knowledge-entity-from-plist
                   (knowledge-entity-to-plist object))))
        (setf (entity-created-at copy) (or (entity-created-at copy) (%memory-now))
              (entity-updated-at copy) (%memory-now))
        (setf (entity-tenant-id copy) effective-tenant)
        (memory-store-entity-put store copy)
        (%graph-event service :entity/created
                      (%entity-to-safe-plist copy) context)
        copy))))

(defmethod update-entity ((service memory-service) entity-id patch
                          &key context principal tenant-id capabilities)
  (let ((entity (memory-store-entity-get (memory-service-store service) entity-id)))
    (unless entity
      (error 'memory-entity-not-found
             :reason (format nil "Knowledge entity ~S does not exist." entity-id)))
    (unless (%plist-p patch)
      (error 'memory-graph-invalid
             :reason "Entity update patch must be a property list."))
    (%authorize-graph service :graph-write (entity-scope-id entity)
                      (or (entity-tenant-id entity) tenant-id)
                      context principal capabilities)
    (let ((updated
            (knowledge-entity-from-plist
             (append
              (list
               :entity-id (knowledge-entity-id entity)
               :entity-type (or (%keyword (getf patch :entity-type))
                                (entity-type entity))
               :canonical-name (or (getf patch :canonical-name)
                                   (canonical-name entity))
               :aliases (or (getf patch :aliases)
                            (entity-aliases entity))
               :scope-id (entity-scope-id entity)
               :tenant-id (or (getf patch :tenant-id)
                              (entity-tenant-id entity))
               :attributes (or (getf patch :attributes)
                               (entity-attributes entity))
               :provenance (memory-provenance-to-plist
                            (memory-provenance entity))
               :confidence (or (getf patch :confidence)
                               (entity-confidence entity))
               :created-at (entity-created-at entity)
               :updated-at (%memory-now))))))
      (memory-store-entity-put (memory-service-store service) updated)
      (%graph-event service :entity/updated (%entity-to-safe-plist updated)
                    context)
      updated)))

(defmethod find-entity ((service memory-service) entity-id
                        &key context principal tenant-id)
  (let ((entity (memory-store-entity-get (memory-service-store service) entity-id)))
    (when entity
      (%authorize-graph service :graph-read (entity-scope-id entity)
                        (or (entity-tenant-id entity) tenant-id)
                        context principal nil))
    entity))

(defmethod resolve-entity ((service memory-service) name
                           &key scope scope-id context principal tenant-id)
  (let* ((effective-scope-id
           (cond
             (scope (scope-id (%resolve-scope service scope :store-new-p nil)))
             (scope-id scope-id)
             (t nil)))
         (entities (memory-store-entity-list (memory-service-store service)
                                             :scope-id effective-scope-id
                                             :tenant-id tenant-id))
         (wanted (string-downcase (princ-to-string name)))
         (match
           (find-if
            (lambda (entity)
              (or (string= wanted
                           (string-downcase
                            (princ-to-string (knowledge-entity-id entity))))
                  (string= wanted
                           (string-downcase (canonical-name entity)))
                  (some (lambda (alias)
                          (string= wanted
                                   (string-downcase (princ-to-string alias))))
                        (entity-aliases entity))))
            entities)))
    (unless match
      (error 'memory-entity-not-found
             :scope-id effective-scope-id
             :tenant-id tenant-id
             :reason (format nil "Knowledge entity ~S was not found." name)))
    (%authorize-graph service :graph-read (entity-scope-id match)
                      (or (entity-tenant-id match) tenant-id)
                      context principal nil)
    match))

(defmethod remove-entity ((service memory-service) entity-id
                          &key context principal tenant-id)
  (let ((entity (memory-store-entity-get (memory-service-store service) entity-id)))
    (unless entity
      (error 'memory-entity-not-found
             :reason (format nil "Knowledge entity ~S does not exist." entity-id)))
    (%authorize-graph service :graph-write (entity-scope-id entity)
                      (or (entity-tenant-id entity) tenant-id)
                      context principal nil)
    (let ((store (memory-service-store service))
          (removed-relations 0))
      (dolist (relation (memory-store-relation-list store))
        (when (or (%identifier= (relation-subject-id relation) entity-id)
                  (%identifier= (relation-object-id relation) entity-id))
          (memory-store-relation-delete store (knowledge-relation-id relation))
          (incf removed-relations)
          (%graph-event service :relation/deleted
                        (%relation-to-safe-plist relation) context)))
      (memory-store-entity-delete store entity-id)
      (%graph-event service :entity/deleted
                    (%entity-to-safe-plist entity) context)
      (list :entity-id entity-id :deleted-p t
            :removed-relations removed-relations))))

(defun %resolve-relation-endpoint (service value scope-id tenant-id context
                                   principal)
  (let ((entity (memory-store-entity-get (memory-service-store service) value)))
    (if entity
        entity
        (handler-case
            (resolve-entity service value :scope-id scope-id :context context
                            :principal principal :tenant-id tenant-id)
          (memory-entity-not-found ()
            (error 'memory-relation-invalid
                   :scope-id scope-id
                   :tenant-id tenant-id
                   :reason (format nil "Relation endpoint ~S does not exist." value)))))))

(defun %ensure-relation-object (service relation)
  (cond
    ((typep relation 'knowledge-relation) relation)
    ((%plist-p relation)
     (let* ((scope-id (or (getf relation :scope-id) (getf relation :scope)))
            (scope (memory-store-scope-get (memory-service-store service) scope-id)))
       (when (and scope-id (null scope))
         (error 'memory-scope-invalid
                :scope-id scope-id
                :reason (format nil "Unknown memory scope ~S." scope-id)))
       (make-instance
        'knowledge-relation
        :relation-id (or (getf relation :relation-id) (getf relation :id)
                         (format nil "rel-~D-~D" (platform-universal-time)
                                 (random 1000000)))
        :subject-id (or (getf relation :subject-id) (getf relation :subject))
        :predicate (%keyword (or (getf relation :predicate) :related-to))
        :object-id (or (getf relation :object-id) (getf relation :object))
        :scope-id scope-id
        :tenant-id (or (getf relation :tenant-id)
                       (and scope (scope-tenant-id scope)))
        :attributes (getf relation :attributes)
        :provenance (memory-provenance-from-plist (getf relation :provenance))
        :confidence (or (getf relation :confidence) 1.0)
        :created-at (%memory-now)
        :updated-at (%memory-now))))
    (t (error 'memory-relation-invalid
              :reason (format nil "Expected KNOWLEDGE-RELATION or plist, got ~S."
                              relation)))))

(defmethod add-relation ((service memory-service) relation
                         &key context principal tenant-id capabilities)
  (let* ((object (%ensure-relation-object service relation))
         (scope-id (relation-scope-id object))
         (effective-tenant (or (relation-tenant-id object) tenant-id)))
    (validate-knowledge-relation object)
    (%authorize-graph service :graph-write scope-id effective-tenant
                      context principal capabilities)
    (let* ((subject (%resolve-relation-endpoint
                     service (relation-subject-id object) scope-id
                     effective-tenant context principal))
           (object-entity (%resolve-relation-endpoint
                           service (relation-object-id object) scope-id
                           effective-tenant context principal))
           (relation-id (or (knowledge-relation-id object)
                            (format nil "rel-~D-~D"
                                    (platform-universal-time)
                                    (random 1000000))))
           (copy (knowledge-relation-from-plist
                  (knowledge-relation-to-plist object))))
      (when (memory-store-relation-get (memory-service-store service) relation-id)
        (error 'memory-relation-invalid
               :scope-id scope-id
               :reason (format nil "Knowledge relation ~S already exists." relation-id)))
      (when (not (%identifier= (knowledge-relation-id copy) relation-id))
        (setf (slot-value copy 'relation-id) relation-id))
      (setf (slot-value copy 'subject-id) (knowledge-entity-id subject)
            (slot-value copy 'object-id) (knowledge-entity-id object-entity)
            (relation-tenant-id copy) effective-tenant)
      (memory-store-relation-put (memory-service-store service) copy)
      (%graph-event service :relation/created (%relation-to-safe-plist copy)
                    context)
      copy)))

(defmethod remove-relation ((service memory-service) relation-id
                            &key context principal tenant-id)
  (let ((relation (memory-store-relation-get (memory-service-store service)
                                             relation-id)))
    (unless relation
      (error 'memory-relation-invalid
             :reason (format nil "Knowledge relation ~S does not exist." relation-id)))
    (%authorize-graph service :graph-write (relation-scope-id relation)
                      (or (relation-tenant-id relation) tenant-id)
                      context principal nil)
    (memory-store-relation-delete (memory-service-store service) relation-id)
    (%graph-event service :relation/deleted
                  (%relation-to-safe-plist relation) context)
    t))

(defmethod find-relations ((service memory-service) entity-id
                           &key (direction :both) predicate scope-id context
                                principal tenant-id)
  (let* ((scope (when scope-id
                  (memory-store-scope-get (memory-service-store service)
                                          scope-id)))
         (direction (%keyword direction :both))
         (predicate (when predicate (%keyword predicate))))
    (when (and scope-id (null scope))
      (error 'memory-scope-invalid :scope-id scope-id))
    (when scope
      (%authorize-graph service :graph-read scope-id
                        (or tenant-id (scope-tenant-id scope))
                        context principal nil))
    (let ((relations
            (remove-if-not
             (lambda (relation)
               (and (or (null scope-id)
                        (%identifier= (relation-scope-id relation) scope-id))
                    (or (null predicate)
                        (eq (relation-predicate relation) predicate))
                    (case direction
                      (:outgoing (%identifier= (relation-subject-id relation)
                                               entity-id))
                      (:incoming (%identifier= (relation-object-id relation)
                                               entity-id))
                      (otherwise (or (%identifier= (relation-subject-id relation)
                                                   entity-id)
                                     (%identifier= (relation-object-id relation)
                                                   entity-id))))))
             (memory-store-relation-list (memory-service-store service)
                                          :scope-id scope-id
                                          :tenant-id tenant-id))))
      (remove-if-not
       (lambda (relation)
         (handler-case
             (progn
               (%authorize-graph service :graph-read
                                 (relation-scope-id relation)
                                 (or (relation-tenant-id relation) tenant-id)
                                 context principal nil)
               t)
           (memory-error () nil)))
       relations))))

(defun %graph-effective-mono-time ()
  (platform-monotonic-seconds))

(defun %graph-relation-neighbor-id (relation entity-id direction)
  (let ((outgoing (%identifier= (relation-subject-id relation) entity-id))
        (incoming (%identifier= (relation-object-id relation) entity-id)))
    (when (case direction
            (:outgoing outgoing)
            (:incoming incoming)
            (otherwise (or outgoing incoming)))
      (if outgoing
          (relation-object-id relation)
          (relation-subject-id relation)))))

(defmethod traverse-graph ((service memory-service) start-id
                           &key (max-depth 2) (max-nodes 100) (max-edges 200)
                                (max-time 2.0) predicate (direction :both)
                                context principal tenant-id)
  (unless (and (integerp max-depth) (<= 0 max-depth))
    (error 'memory-graph-invalid
           :reason "Graph max-depth must be a non-negative integer."))
  (when (> max-depth 16)
    (error 'memory-graph-limit-exceeded
           :reason (format nil "Requested graph depth ~D exceeds hard limit 16."
                           max-depth)))
  (unless (and (integerp max-nodes) (plusp max-nodes))
    (error 'memory-graph-invalid
           :reason "Graph max-nodes must be a positive integer."))
  (unless (and (integerp max-edges) (plusp max-edges))
    (error 'memory-graph-invalid
           :reason "Graph max-edges must be a positive integer."))
  (when (and max-time (or (not (realp max-time)) (<= max-time 0)))
    (error 'memory-graph-invalid
           :reason "Graph max-time must be a positive number."))
  (let* ((store (memory-service-store service))
         (start (memory-store-entity-get store start-id))
         (predicate (when predicate (%keyword predicate)))
         (direction (%keyword direction :both))
         (deadline (and max-time (+ (%graph-effective-mono-time) max-time)))
         (queue (list (cons start-id 0)))
         (visited (make-hash-table :test #'equal))
         (seen-edges (make-hash-table :test #'equal))
         (entities '())
         (relations '())
         (truncated-p nil)
         (depth-reached 0))
    (unless start
      (error 'memory-entity-not-found
             :reason (format nil "Knowledge entity ~S does not exist." start-id)))
    (%authorize-graph service :graph-read (entity-scope-id start)
                      (or (entity-tenant-id start) tenant-id)
                      context principal nil)
    (setf (gethash (%memory-key start-id) visited) t)
    (labels
        ((expand-relation (relation entity depth)
           (let* ((neighbor-id (%graph-relation-neighbor-id
                                relation (knowledge-entity-id entity) direction))
                  (edge-key (format nil "~A" (knowledge-relation-id relation))))
             (when (and neighbor-id
                        (or (null predicate)
                            (eq (relation-predicate relation) predicate))
                        (not (gethash edge-key seen-edges)))
               (cond
                 ((>= (length relations) max-edges)
                  (setf truncated-p t))
                 ((handler-case
                      (progn
                        (%authorize-graph service :graph-read
                                          (relation-scope-id relation)
                                          (or (relation-tenant-id relation)
                                              tenant-id)
                                          context principal nil)
                        nil)
                    (memory-error () t))
                  nil)
                 (t
                  (setf (gethash edge-key seen-edges) t)
                  (push relation relations)
                  (let ((neighbor-key (%memory-key neighbor-id))
                        (neighbor (memory-store-entity-get store neighbor-id)))
                    (when (and neighbor
                               (not (gethash neighbor-key visited)))
                      (cond
                        ((>= (1+ (hash-table-count visited)) max-nodes)
                         (setf truncated-p t))
                        ((handler-case
                             (progn
                               (%authorize-graph
                                service :graph-read
                                (entity-scope-id neighbor)
                                (or (entity-tenant-id neighbor) tenant-id)
                                context principal nil)
                               nil)
                           (memory-error () t))
                         nil)
                        (t
                         (setf (gethash neighbor-key visited) t)
                         (setf queue
                               (append queue
                                       (list (cons neighbor-id (1+ depth)))))))))))))))
      (loop while (and queue (not truncated-p))
            do (when (and deadline
                          (> (%graph-effective-mono-time) deadline))
                 (setf truncated-p t))
               (let* ((entry (pop queue))
                      (entity-id (car entry))
                      (depth (cdr entry))
                      (entity (and (not truncated-p)
                                   (memory-store-entity-get store entity-id))))
                 (cond
                   ((null entity) nil)
                   ((>= (length entities) max-nodes)
                    (setf truncated-p t))
                   (t
                    (setf depth-reached (max depth-reached depth))
                    (push entity entities)
                    (when (< depth max-depth)
                      (dolist (relation
                               (memory-store-relation-list
                                store
                                :scope-id (entity-scope-id entity)
                                :tenant-id (entity-tenant-id entity)))
                        (when truncated-p
                          (return))
                        (expand-relation relation entity depth)))))))
    (list :start-id start-id
          :entities (mapcar #'knowledge-entity-from-plist
                            (mapcar #'knowledge-entity-to-plist
                                    (reverse entities)))
          :relations (mapcar #'knowledge-relation-from-plist
                             (mapcar #'knowledge-relation-to-plist
                                     (reverse relations)))
          :max-depth max-depth
          :depth-reached depth-reached
          :node-count (length entities)
          :edge-count (length relations)
          :truncated-p truncated-p))))

(defmethod query-graph ((service memory-service) query
                        &key context principal tenant-id)
  (unless (%plist-p query)
    (error 'memory-graph-invalid
           :reason "Graph query must be a property list."))
  (let* ((scope-id (or (getf query :scope-id)
                       (and (typep (getf query :scope) 'memory-scope)
                            (scope-id (getf query :scope)))))
         (effective-tenant (or (getf query :tenant-id) tenant-id))
         (entity-type (when (getf query :entity-type)
                        (%keyword (getf query :entity-type))))
         (canonical (getf query :canonical-name))
         (predicate (when (getf query :predicate)
                      (%keyword (getf query :predicate))))
         (subject-id (getf query :subject-id))
         (object-id (getf query :object-id))
         (limit (or (getf query :limit) 50)))
    (when scope-id
      (%authorize-graph service :graph-read scope-id effective-tenant
                        context principal nil))
    (let ((entities
            (remove-if-not
             (lambda (entity)
               (and (or (null scope-id)
                        (%identifier= (entity-scope-id entity) scope-id))
                    (or (null effective-tenant)
                        (%identifier= (entity-tenant-id entity) effective-tenant))
                    (or (null entity-type) (eq (entity-type entity) entity-type))
                    (or (null canonical)
                        (string-equal (princ-to-string canonical)
                                      (princ-to-string (canonical-name entity))))
                    (handler-case
                        (progn
                          (%authorize-graph service :graph-read
                                            (entity-scope-id entity)
                                            (or (entity-tenant-id entity)
                                                effective-tenant)
                                            context principal nil)
                          t)
                      (memory-error () nil))))
             (memory-store-entity-list (memory-service-store service))))
          (relations
            (remove-if-not
             (lambda (relation)
               (and (or (null scope-id)
                        (%identifier= (relation-scope-id relation) scope-id))
                    (or (null effective-tenant)
                        (%identifier= (relation-tenant-id relation)
                                      effective-tenant))
                    (or (null predicate)
                        (eq (relation-predicate relation) predicate))
                    (or (null subject-id)
                        (%identifier= (relation-subject-id relation) subject-id))
                    (or (null object-id)
                        (%identifier= (relation-object-id relation) object-id))
                    (handler-case
                        (progn
                          (%authorize-graph service :graph-read
                                            (relation-scope-id relation)
                                            (or (relation-tenant-id relation)
                                                effective-tenant)
                                            context principal nil)
                          t)
                      (memory-error () nil))))
             (memory-store-relation-list (memory-service-store service)))))
      (list :entities (if (< limit (length entities))
                          (subseq entities 0 limit)
                          entities)
            :relations (if (< limit (length relations))
                           (subseq relations 0 limit)
                           relations)
            :limit limit))))

(defun %extract-record-entity-names (record)
  (append
   (when (typep record 'memory-fact)
     (remove nil
             (list (memory-fact-subject record)
                   (memory-fact-object record))))
   (when (typep record 'episode)
     (mapcar #'princ-to-string (episode-participants record)))
   (let ((metadata-entities (getf (memory-metadata record) :entities)))
     (if (%proper-list-p metadata-entities)
         metadata-entities
         nil))))

(defmethod extract-entities ((service memory-service) source
                             &key scope provenance context extractor dry-run
                                  principal tenant-id)
  (let* ((records
           (cond
             ((typep source 'memory-record) (list source))
             ((%proper-list-p source)
              (mapcar (lambda (item)
                        (if (typep item 'memory-record)
                            item
                            (or (memory-store-get (memory-service-store service)
                                                  item)
                                (error 'memory-not-found :memory-id item))))
                      source))
             ((or (stringp source) (symbolp source))
              (or (memory-store-get (memory-service-store service) source)
                  (error 'memory-not-found :memory-id source)))
             (t nil))))
    (when records
      (dolist (record records)
        (authorize-memory-access service :memory-read record
                                 :context context
                                 :principal principal
                                 :tenant-id tenant-id
                                 :store (memory-service-store service))))
    (let* ((scope-object
             (or (and scope (%resolve-scope service scope))
                 (and records (memory-scope (first records)))))
           (raw
             (cond
               ((functionp extractor)
                (funcall extractor records))
               ((functionp (getf (%memory-context-plist context) :entity-extractor))
                (funcall (getf (%memory-context-plist context) :entity-extractor)
                         records))
               (t
                (let ((names '()))
                  (dolist (record records)
                    (dolist (name (%extract-record-entity-names record))
                      (pushnew name names :test #'string-equal)))
                  (mapcar (lambda (name)
                            (list :canonical-name (princ-to-string name)))
                          (nreverse names))))))
           (entities
             (mapcar
              (lambda (entry)
                (let ((plist (if (%plist-p entry)
                                 entry
                                 (list :canonical-name (princ-to-string entry)))))
                  (make-instance
                   'knowledge-entity
                   :entity-id (or (getf plist :entity-id)
                                  (getf plist :id)
                                  (format nil "ent-~D-~D"
                                          (platform-universal-time)
                                          (random 1000000)))
                   :entity-type (or (%keyword (getf plist :entity-type)) :generic)
                   :canonical-name (or (getf plist :canonical-name)
                                       (getf plist :name))
                   :aliases (copy-list (getf plist :aliases))
                   :scope-id (or (getf plist :scope-id)
                                 (and scope-object (scope-id scope-object)))
                   :tenant-id (or (getf plist :tenant-id) tenant-id
                                  (and scope-object (scope-tenant-id scope-object)))
                   :attributes (getf plist :attributes)
                   :provenance (or (%memory-provenance-from-input provenance)
                                   (make-memory-provenance
                                    :source-type :system-generated
                                    :source-id (and records (memory-id (first records)))
                                    :transformation :entity-extraction
                                    :verification-status :unverified))
                   :confidence (or (getf plist :confidence) 0.5)
                   :created-at (%memory-now)
                   :updated-at (%memory-now))))
              raw)))
      (unless dry-run
        (dolist (entity entities)
          (handler-case
              (add-entity service entity :context context :principal principal
                          :tenant-id tenant-id)
            (memory-graph-invalid ()
              nil))))
      entities)))

(defgeneric link-entities (service &rest args))

(defun %link-ensure-entity (service value entity-type scope-object scope-id
                            context principal tenant-id provenance dry-run)
  (let ((existing
          (or (and (or (stringp value) (symbolp value))
                   (memory-store-entity-get (memory-service-store service) value))
              (handler-case
                  (resolve-entity service value
                                  :scope-id scope-id
                                  :context context
                                  :principal principal
                                  :tenant-id tenant-id)
                (memory-entity-not-found () nil)))))
    (if existing
        existing
        (let ((entity
                (make-instance
                 'knowledge-entity
                 :entity-id (format nil "ent-~D-~D"
                                    (platform-universal-time)
                                    (random 1000000))
                 :entity-type (or entity-type :generic)
                 :canonical-name (princ-to-string value)
                 :aliases nil
                 :scope-id scope-id
                 :tenant-id (or tenant-id (scope-tenant-id scope-object))
                 :attributes nil
                 :provenance (or (%memory-provenance-from-input provenance)
                                 (make-memory-provenance
                                  :source-type :system-generated
                                  :source-id (princ-to-string value)
                                  :transformation :entity-link
                                  :verification-status :unverified))
                 :confidence 0.75
                 :created-at (%memory-now)
                 :updated-at (%memory-now))))
          (if dry-run
              entity
              (add-entity service entity
                          :context context
                          :principal principal
                          :tenant-id tenant-id))))))

(defmethod link-entities ((service memory-service) &rest args)
  (let* ((plist (if (keywordp (first args))
                    args
                    (list :subject (first args)
                          :predicate (second args)
                          :object (third args)
                          :scope (fourth args)
                          :context (fifth args))))
         (subject (getf plist :subject))
         (predicate (getf plist :predicate))
         (object (getf plist :object))
         (scope (getf plist :scope))
         (context (getf plist :context))
         (principal (getf plist :principal))
         (tenant-id (getf plist :tenant-id))
         (provenance (getf plist :provenance))
         (dry-run (getf plist :dry-run))
         (subject-type (getf plist :subject-type))
         (object-type (getf plist :object-type))
         (scope-object
           (or (and scope (%resolve-scope service scope))
               (error 'memory-scope-invalid
                      :reason "link-entities requires a scope.")))
         (scope-id (scope-id scope-object))
         (subject-entity
           (%link-ensure-entity service subject subject-type scope-object scope-id
                                context principal tenant-id provenance dry-run))
         (object-entity
           (%link-ensure-entity service object object-type scope-object scope-id
                                context principal tenant-id provenance dry-run))
         (relation
           (make-instance
            'knowledge-relation
            :relation-id (format nil "rel-~D-~D"
                                 (platform-universal-time)
                                 (random 1000000))
            :subject-id (knowledge-entity-id subject-entity)
            :predicate (%keyword (or predicate :related-to))
            :object-id (knowledge-entity-id object-entity)
            :scope-id scope-id
            :tenant-id (or tenant-id (scope-tenant-id scope-object))
            :attributes nil
            :provenance (or (%memory-provenance-from-input provenance)
                            (make-memory-provenance
                             :source-type :system-generated
                             :source-id (princ-to-string predicate)
                             :transformation :entity-link
                             :verification-status :unverified))
            :confidence 0.75
            :created-at (%memory-now)
            :updated-at (%memory-now))))
    (if dry-run
        (list :subject subject-entity :relation relation
              :object object-entity)
        (let ((stored (add-relation service relation
                                    :context context
                                    :principal principal
                                    :tenant-id tenant-id)))
          (list :subject subject-entity :relation stored
                :object object-entity)))))
