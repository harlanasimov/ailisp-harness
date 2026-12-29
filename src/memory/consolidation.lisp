(in-package #:ailh-memory)

;;; Summaries, fact extraction, conflicts, and consolidation

(defun %resolve-memory-sources (service source context principal tenant-id
                                &key authorize-read-p)
  (let* ((items
           (cond
             ((null source) nil)
             ((typep source 'memory-record) (list source))
             ((or (stringp source) (symbolp source)) (list source))
             ((%proper-list-p source) source)
             (t (error 'memory-validation-failed
                       :reason (format nil "Unsupported memory source ~S." source)))))
         (records
           (mapcar
            (lambda (item)
              (if (typep item 'memory-record)
                  item
                  (or (memory-store-get (memory-service-store service) item)
                      (error 'memory-not-found
                             :memory-id item
                             :reason (format nil "Memory ~S does not exist." item)))))
            items)))
    (when authorize-read-p
      (dolist (record records)
        (authorize-memory-access service :memory-read record
                                 :context context
                                 :principal principal
                                 :tenant-id tenant-id
                                 :store (memory-service-store service))))
    records))

(defun %summary-text (records max-chars)
  (let ((parts '())
        (length 0)
        (omitted-p nil))
    (dolist (record records)
      (let ((text (format nil "~@[~A: ~]~A"
                          (memory-title record)
                          (%memory-content-text (memory-content record)))))
        (if (and max-chars (> (+ length (length text)) max-chars))
            (setf omitted-p t)
            (progn
              (push text parts)
              (incf length (1+ (length text)))))))
    (values (format nil "Summary of ~D memories: ~{~A~^ | ~}"
                    (length records) (nreverse parts))
            omitted-p)))

(defgeneric summarize-memory (service source &key scope provenance context
                                                 dry-run title content
                                                 summarizer max-source-items
                                                 verification-status principal
                                                 tenant-id))

(defmethod summarize-memory ((service memory-service) source
                             &key scope provenance context (dry-run nil) title content
                                  summarizer (max-source-items 100)
                                  verification-status principal tenant-id)
  (declare (ignore verification-status))
  (let* ((records (%resolve-memory-sources service source context principal
                                           tenant-id :authorize-read-p t))
         (records (if (and (integerp max-source-items)
                           (< max-source-items (length records)))
                      (subseq records 0 max-source-items)
                      records)))
    (unless records
      (error 'memory-consolidation-failed
             :reason "Cannot summarize an empty memory source set."))
    (let* ((scope-object
             (or (and scope (%resolve-scope service scope))
                 (memory-scope (first records))))
           (source-ids (mapcar #'memory-id records))
           (all-episodic-p (every (lambda (record)
                                    (or (typep record 'episode)
                                        (eq (memory-type record) :episodic)))
                                  records))
           (summary-text
             (cond
               (content (%memory-content-text content))
               ((functionp summarizer)
                (%memory-content-text
                 (funcall summarizer records)))
               (t
                (multiple-value-bind (text omitted-p)
                    (%summary-text records 4000)
                  (declare (ignore omitted-p))
                  text))))
           (omitted-p (multiple-value-bind (text omitted)
                          (%summary-text records 4000)
                        (declare (ignore text))
                        omitted))
           (provenance-object
             (if provenance
                 (%memory-provenance-from-input provenance)
                 (make-memory-provenance
                  :source-type :system-generated
                  :source-id (first source-ids)
                  :source-agent-id
                  (and (memory-provenance (first records))
                       (provenance-source-agent-id
                        (memory-provenance (first records))))
                  :source-user-id
                  (and (memory-provenance (first records))
                       (provenance-source-user-id
                        (memory-provenance (first records))))
                  :transformation :summarization
                  :verification-status :unverified
                  :evidence-references source-ids)))
           (summary
             (%build-memory-record
              service
              :memory-type (if all-episodic-p :episodic :semantic)
              :content summary-text
              :scope scope-object
              :title (or title
                         (format nil "Summary of ~D memories" (length records)))
              :content-format :text
              :metadata (list :summary-p t
                              :source-count (length records)
                              :compression-version "1"
                              :omitted-information-p (and omitted-p t))
              :provenance provenance-object
              :confidence (if records
                              (/ (reduce #'+ (mapcar #'memory-confidence records))
                                 (float (length records) 1.0d0))
                              0.5d0)
              :status :candidate
              :version 1
              :importance (reduce #'max (mapcar #'memory-importance records)
                                  :initial-value 0.5)
              :sensitivity :internal
              :tags (list "summary")
              :source-references source-ids
              :source-memory-ids source-ids
              :summary-level (if all-episodic-p :episode :collection)
              :compression-version "1"
              :coverage (list :source-count (length records)
                              :source-types
                              (remove-duplicates
                               (mapcar #'memory-type records) :test #'eq))
              :omitted-information (when omitted-p
                                     (list :truncated-p t)))))
      (validate-memory service summary)
      (if dry-run
          summary
          (let ((stored
                  (%persist-record-with-lifecycle
                   service summary context
                   :create-version-p t
                   :index-p (not (null (memory-service-embedder service)))
                   :reason "summarize-memory")))
            (%emit-memory-event service :memory/summary-created
                                (%memory-record-event-payload
                                 stored :context context
                                 :extra (list :source-memory-ids source-ids))
                                context)
            stored)))))

(defun %split-memory-text (text)
  (let ((segments '())
        (current '()))
    (flet ((flush ()
             (when current
               (push (coerce (nreverse current) 'string) segments)
               (setf current nil))))
      (loop for character across (%memory-content-text text)
            do (if (member character '(#\Newline #\.) :test #'char=)
                   (flush)
                   (push character current)))
      (flush))
    (nreverse segments)))

(defun %facts-from-text (text source-record)
  (let ((facts '()))
    (dolist (line (remove-if (lambda (line)
                               (zerop (length (string-trim '(#\Space #\Tab)
                                                          line))))
                             (%split-memory-text text)))
      (let ((marker (or (%find-substring " is " line)
                        (%find-substring " has " line)
                        (%find-substring " = " line))))
        (when marker
          (let* ((marker-text (cond
                                ((%find-substring " is " line) " is ")
                                ((%find-substring " has " line) " has ")
                                (t " = ")))
                 (subject (string-trim '(#\Space #\Tab)
                                       (subseq line 0 marker)))
                 (object (string-trim '(#\Space #\Tab)
                                      (subseq line (+ marker (length marker-text))))))
            (when (and (plusp (length subject)) (plusp (length object)))
              (push (list :subject subject
                          :predicate (if (string= marker-text " = ")
                                         :related-to
                                         (if (string= marker-text " is ")
                                             :related-to
                                             :contains))
                          :object object
                          :content line
                          :confidence 0.5d0
                          :source-id (memory-id source-record))
                    facts))))))
    (nreverse facts)))

(defun %facts-from-record (record extractor)
  (cond
    ((functionp extractor)
     (let ((result (funcall extractor record)))
       (cond
         ((null result) nil)
         ((%plist-p result) (list result))
         ((and (%proper-list-p result)
               (some #'%plist-p result))
          result)
         ((%proper-list-p result)
          (mapcar (lambda (item)
                    (if (%plist-p item)
                        item
                        (list :content (princ-to-string item))))
                  result))
         (t (list (list :content (princ-to-string result)))))))
    ((getf (memory-metadata record) :facts)
     (let ((facts (getf (memory-metadata record) :facts)))
       (if (%plist-p facts) (list facts) facts)))
    ((typep record 'episode)
     (let ((facts '()))
       (dolist (event (episode-events record))
         (let* ((predicate (or (and (memory-relation-type-p
                                     (%keyword (episode-event-type event)))
                                    (%keyword (episode-event-type event)))
                               :related-to))
                (subject (or (episode-event-actor event)
                             (first (episode-participants record))
                             (memory-id record)))
                (object (or (episode-event-result event)
                            (episode-event-output-reference event)
                            (episode-event-type event))))
           (when object
             (push (list :subject subject
                         :predicate predicate
                         :object object
                         :content (format nil "~A ~A ~A"
                                          subject predicate object)
                         :confidence 0.5d0
                         :source-id (memory-id record)
                         :metadata (list :episode-event-id
                                         (episode-event-id event)))
                   facts))))
       (nreverse facts)))
    (t (%facts-from-text (memory-content record) record))))

(defgeneric extract-facts (service source &key scope provenance context extractor
                                             dry-run verification-status
                                             principal tenant-id max-facts))

(defmethod extract-facts ((service memory-service) source
                          &key scope provenance context extractor (dry-run nil)
                               verification-status principal tenant-id
                               (max-facts 100))
  (declare (ignore verification-status))
  (let* ((records (%resolve-memory-sources service source context principal
                                           tenant-id :authorize-read-p t))
         (raw (mapcan (lambda (record)
                        (%facts-from-record record extractor))
                      records))
         (bounded (if (and (integerp max-facts)
                           (< max-facts (length raw)))
                      (subseq raw 0 max-facts)
                      raw))
         (scope-object (or (and scope (%resolve-scope service scope))
                           (and records (memory-scope (first records)))
                           (error 'memory-scope-invalid
                                  :reason "Fact extraction requires a scope.")))
         (facts '()))
    (dolist (fact-plist bounded)
      (let* ((subject (or (getf fact-plist :subject)
                          (getf fact-plist :entity)
                          (and records (memory-id (first records)))))
             (predicate (%keyword (or (getf fact-plist :predicate)
                                      (getf fact-plist :relation)
                                      :related-to)
                                  :related-to))
             (object (or (getf fact-plist :object)
                         (getf fact-plist :value)
                         (getf fact-plist :fact-value)))
             (source-id (or (getf fact-plist :source-id)
                            (and records (memory-id (first records)))))
             (fact-provenance
               (or (%memory-provenance-from-input provenance)
                   (make-memory-provenance
                    :source-type (if (functionp extractor)
                                     :model-inference
                                     :system-generated)
                    :source-id source-id
                    :transformation :fact-extraction
                    :verification-status :unverified
                    :evidence-references (remove nil (list source-id)))))
             (content (or (getf fact-plist :content)
                          (format nil "~A ~A ~A"
                                  (or subject "")
                                  (symbol-name predicate)
                                  (or object ""))))
             (metadata (append
                        (list :extracted-p t
                              :extraction-method (if (functionp extractor)
                                                     :custom-extractor
                                                     :deterministic)
                              :source-memory-id source-id)
                        (if (%plist-p (getf fact-plist :metadata))
                            (getf fact-plist :metadata)
                            nil))))
        (when (or subject predicate object)
          (let ((fact
                  (%build-memory-record
                   service
                   :memory-type :semantic
                   :content content
                   :scope scope-object
                   :title (format nil "Fact: ~A ~A ~A"
                                  (or subject "")
                                  (symbol-name predicate)
                                  (or object ""))
                   :content-format :text
                   :metadata metadata
                   :provenance fact-provenance
                   :confidence (or (getf fact-plist :confidence) 0.5d0)
                   :status :candidate
                   :version 1
                   :importance 0.5
                   :sensitivity :internal
                   :tags (list "extracted-fact")
                   :source-references (remove nil (list source-id))
                   :subject subject
                   :predicate predicate
                   :object object
                   :fact-value (or (getf fact-plist :fact-value)
                                   (getf fact-plist :value)
                                   object)
                   :fact-unit (getf fact-plist :unit)
                   :fact-status :unverified)))
            (validate-memory service fact)
            (if dry-run
                (push fact facts)
                (let ((stored
                        (%persist-record-with-lifecycle
                         service fact context
                         :create-version-p t
                         :index-p (not (null (memory-service-embedder service)))
                         :reason "extract-facts")))
                  (%emit-memory-event
                   service :memory/fact-extracted
                   (%memory-record-event-payload
                    stored :context context
                    :extra (list :source-memory-id source-id))
                   context)
                  (push stored facts)))))))
    (nreverse facts)))

(defun %fact-value-key (record)
  (string-downcase
   (format nil "~A" (or (memory-fact-object record)
                        (memory-fact-value record)
                        (memory-content record)))))

(defun %fact-group-key (record)
  (list (memory-scope-id record)
        (string-downcase (format nil "~A" (or (memory-fact-subject record) "")))
        (string-downcase (format nil "~A" (or (memory-fact-predicate record) "")))))

(defun %temporal-overlap-p (left right)
  (let ((left-start (or (memory-valid-from left) 0))
        (left-end (or (memory-valid-until left) most-positive-fixnum))
        (right-start (or (memory-valid-from right) 0))
        (right-end (or (memory-valid-until right) most-positive-fixnum)))
    (and (<= left-start right-end)
         (<= right-start left-end))))

(defgeneric detect-memory-conflicts (service &key scope records context))

(defmethod detect-memory-conflicts ((service memory-service)
                                    &key scope records context)
  (declare (ignore context))
  (let* ((scope-id (cond
                     ((typep scope 'memory-scope) (scope-id scope))
                     (scope scope)
                     (t nil)))
         (facts
           (remove-if-not (lambda (record) (typep record 'memory-fact))
                          (or records
                              (memory-store-list (memory-service-store service)
                                                 :scope-id scope-id)))))
    (let ((groups (make-hash-table :test #'equal))
          (conflicts '()))
      (dolist (fact facts)
        (when (memory-record-visible-p fact)
          (push fact (gethash (%fact-group-key fact) groups))))
      (maphash
       (lambda (key group)
         (let ((values (remove-duplicates
                        (mapcar #'%fact-value-key group) :test #'string=)))
           (when (> (length values) 1)
             (let ((overlap-p
                     (loop for left in group
                           thereis (loop for right in group
                                         when (and (not (eq left right))
                                                   (not (string=
                                                         (%fact-value-key left)
                                                         (%fact-value-key right)))
                                                   (%temporal-overlap-p left right))
                                           return t))))
               (push
                (list :scope-id (first key)
                      :subject (second key)
                      :predicate (third key)
                      :memory-ids (mapcar #'memory-id group)
                      :values values
                      :conflict-type (if overlap-p :true-conflict :temporal)
                      :temporal-overlap-p (and overlap-p t)
                      :reason (if overlap-p
                                  "Conflicting fact values overlap in validity time."
                                  "Conflicting fact values do not overlap in validity time."))
                conflicts)))))
       groups)
      (nreverse conflicts))))

(defgeneric mark-memory-conflicts (service &key conflicts scope records context
                                                 dry-run now))

(defmethod mark-memory-conflicts ((service memory-service)
                                  &key conflicts scope records context
                                       (dry-run nil) (now (%memory-now)))
  (let* ((conflicts (or conflicts
                        (detect-memory-conflicts service :scope scope
                                                          :records records
                                                          :context context)))
         (marked '()))
    (dolist (conflict conflicts)
      (let ((memory-ids (getf conflict :memory-ids)))
        (dolist (memory-id memory-ids)
          (let ((record (memory-store-get (memory-service-store service)
                                          memory-id)))
            (when (and record (typep record 'memory-fact))
              (authorize-memory-access service :memory-update record
                                       :context context
                                       :store (memory-service-store service))
              (let* ((others (remove memory-id memory-ids :test #'%identifier=))
                     (copy (copy-memory-record record)))
                (setf (memory-fact-status copy) :disputed
                      (memory-fact-contradicts copy)
                      (remove-duplicates
                       (append (memory-fact-contradicts copy) others)
                       :test #'equal)
                      (memory-version copy) (1+ (memory-version copy))
                      (memory-updated-at copy) now
                      (memory-metadata copy)
                      (append (list :conflict-ids others
                                    :conflict-type (getf conflict :conflict-type)
                                    :conflict-detected-at now)
                              (memory-metadata copy)))
                (unless dry-run
                  (memory-store-put (memory-service-store service) copy)
                  (%store-memory-version service copy
                                         :change-reason "conflict detected"
                                         :store-p t)
                  (%emit-memory-event
                   service :memory/conflict-detected
                   (%memory-record-event-payload
                    copy :context context
                    :reason (getf conflict :reason)
                    :extra (list :conflict-ids others
                                 :conflict-type
                                 (getf conflict :conflict-type)))
                   context))
                (push copy marked)))))))
    (nreverse marked)))

(defgeneric consolidate-memory (service &key scope memory-types strategy dry-run
                                                context principal tenant-id
                                                max-items))

(defun %record-newest-p (left right)
  (> (or (memory-updated-at left) 0)
     (or (memory-updated-at right) 0)))

(defmethod consolidate-memory ((service memory-service)
                               &key scope memory-types (strategy :conservative)
                                    (dry-run nil) context principal tenant-id
                                    (max-items 100))
  (let* ((strategy (%keyword strategy :conservative))
         (store (memory-service-store service))
         (scope-object (when scope (%resolve-scope service scope
                                                  :store-new-p nil)))
         (scope-id (and scope-object (scope-id scope-object))))
    (unless (memory-consolidation-strategy-p strategy)
      (error 'memory-consolidation-failed
             :reason (format nil "Unsupported consolidation strategy ~S." strategy)))
    (when scope-object
      (authorize-memory-access service :memory-query scope-object
                               :context context
                               :principal principal
                               :tenant-id tenant-id
                               :store store))
    (let* ((types (when memory-types
                    (mapcar #'%keyword
                            (if (%proper-list-p memory-types)
                                memory-types
                                (list memory-types)))))
           (started-at (%memory-now))
           (candidates
             (%authorized-candidates
              service
              (remove-if-not
               (lambda (record)
                 (or (null types)
                     (member (memory-type record) types :test #'eq)))
               (memory-store-list store :scope-id scope-id
                                        :memory-types types
                                        :tenant-id tenant-id))
              context principal tenant-id))
           (bounded (if (and (integerp max-items)
                             (< max-items (length candidates)))
                        (subseq candidates 0 max-items)
                        candidates))
           (summaries '())
           (facts '())
           (duplicates '())
           (expired-records '()))
      (unless dry-run
        (%emit-memory-event service :memory/consolidation-started
                            (list :scope-id scope-id
                                  :strategy strategy
                                  :candidate-count (length bounded))
                            context))
      (dolist (group (let ((groups (make-hash-table :test #'equal)))
                       (dolist (record bounded)
                         (when (or (typep record 'episode)
                                   (eq (memory-type record) :episodic))
                           (push record
                                 (gethash (memory-scope-id record) groups))))
                       (let (all)
                         (maphash (lambda (key value)
                                    (declare (ignore key))
                                    (when (>= (length value) 2)
                                      (push (nreverse value) all)))
                                  groups)
                         (nreverse all))))
        (let ((summary (summarize-memory
                        service group
                        :scope (memory-scope (first group))
                        :context context :dry-run dry-run
                        :principal principal :tenant-id tenant-id)))
          (push summary summaries))
        (when (member strategy '(:balanced :aggressive))
          (dolist (fact (extract-facts
                         service group
                         :scope (memory-scope (first group))
                         :context context :dry-run dry-run
                         :principal principal :tenant-id tenant-id
                         :max-facts 20))
            (push fact facts))))
      (when (member strategy '(:balanced :aggressive))
        (dolist (record bounded)
          (when (or (typep record 'episode)
                    (eq (memory-type record) :episodic))
            (handler-case
                (dolist (fact (extract-facts
                               service record
                               :scope (memory-scope record)
                               :context context :dry-run dry-run
                               :principal principal :tenant-id tenant-id
                               :max-facts 5))
                  (unless (member (memory-id fact) (mapcar #'memory-id facts)
                                  :test #'%identifier=)
                    (push fact facts)))
              (memory-error () nil)))))
      (let ((dup-groups (make-hash-table :test #'equal)))
        (dolist (record bounded)
          (when (memory-record-visible-p record)
            (push record
                  (gethash (list (memory-scope-id record)
                                 (memory-type record)
                                 (memory-record-content-hash record))
                           dup-groups))))
        (maphash
         (lambda (key group)
           (declare (ignore key))
           (when (> (length group) 1)
             (let* ((sorted (sort (copy-list group) #'%record-newest-p))
                    (keep (first sorted))
                    (duplicate-ids (mapcar #'memory-id (rest sorted))))
               (push (list :memory-ids (mapcar #'memory-id group)
                           :keep-id (memory-id keep)
                           :duplicate-ids duplicate-ids)
                     duplicates)
               (when (and (eq strategy :aggressive) (not dry-run))
                 (dolist (duplicate-id duplicate-ids)
                   (let ((duplicate (memory-store-get store duplicate-id)))
                     (when (and duplicate
                                (valid-memory-transition-p
                                 (memory-status duplicate) :superseded))
                       (authorize-memory-access service :memory-update duplicate
                                                :context context
                                                :principal principal
                                                :tenant-id tenant-id
                                                :store store)
                       (let ((copy (copy-memory-record duplicate)))
                         (setf (memory-status copy) :superseded
                               (memory-version copy) (1+ (memory-version copy))
                               (memory-updated-at copy) (%memory-now))
                         (memory-store-put store copy)
                         (%store-memory-version
                          service copy
                          :change-reason "consolidation duplicate supersede")
                         (%emit-memory-event
                          service :memory/superseded
                          (%memory-record-event-payload
                           copy :context context
                           :reason (format nil "Duplicate of ~A" (memory-id keep)))
                          context)))))))))
         dup-groups))
      (let ((conflicts (detect-memory-conflicts service :scope scope-id
                                                          :records bounded
                                                          :context context)))
        (when (and conflicts (not dry-run))
          (mark-memory-conflicts service :conflicts conflicts
                                         :scope scope-id
                                         :context context
                                         :dry-run nil))
        (dolist (record bounded)
          (when (memory-record-expired-p record)
            (push (memory-id record) expired-records)))
        (when (and expired-records (not dry-run))
          (setf expired-records
                (mapcar #'memory-id
                        (expire-memory service :scope scope-id
                                               :tenant-id tenant-id
                                               :context context
                                               :principal principal))))
        (let ((report
                (list :strategy strategy
                      :scope-id scope-id
                      :dry-run-p (and dry-run t)
                      :candidate-count (length bounded)
                      :summaries (nreverse summaries)
                      :facts (nreverse facts)
                      :duplicates (nreverse duplicates)
                      :conflicts conflicts
                      :expired expired-records
                      :started-at started-at
                      :completed-at (%memory-now)
                      :changed-p (and (not dry-run)
                                      (or (not (null summaries))
                                          (not (null facts))
                                          (not (null expired-records))
                                          (not (null duplicates))
                                          (not (null conflicts)))))))
          (unless dry-run
            (%emit-memory-event
             service :memory/consolidation-completed
             (list :scope-id scope-id
                   :strategy strategy
                   :candidate-count (length bounded)
                   :summary-count (length (getf report :summaries))
                   :fact-count (length (getf report :facts))
                   :conflict-count (length conflicts)
                   :duplicate-count (length duplicates))
             context))
          report)))))
