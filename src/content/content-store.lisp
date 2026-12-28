(in-package #:ailh-content)

(defparameter +artifact-states+
  '(:created :available :superseded :archived :deleted)
  "RFC-0010 Artifact lifecycle states.")

(defparameter +artifact-terminal-states+
  '(:deleted)
  "Artifact states with no outgoing transitions.")

(defparameter +artifact-transition-table+
  '((:created :available :superseded :archived)
    (:available :superseded :archived)
    (:superseded :archived)
    (:archived :deleted))
  "Allowed RFC-0010 Artifact lifecycle transitions.")

(defun artifact-state-p (state)
  "Return true when STATE is a canonical Artifact lifecycle state."
  (member state +artifact-states+ :test #'eq))

(defun artifact-terminal-state-p (state)
  "Return true when STATE is terminal."
  (member state +artifact-terminal-states+ :test #'eq))

(defun valid-artifact-transition-p (artifact-or-from &optional (old-or-to nil old-or-to-supplied-p) new)
  "Return true when an Artifact may transition between states."
  (let* ((old (if (and old-or-to-supplied-p new) old-or-to artifact-or-from))
         (target (if (and old-or-to-supplied-p new) new old-or-to)))
    (cond
      ((or (not (artifact-state-p old)) (not (artifact-state-p target))) nil)
      ((eq old target) t)
      (t (member target (cdr (assoc old +artifact-transition-table+)) :test #'eq)))))

(defun %domain-artifact-id-p (value)
  (and (stringp value)
       (plusp (length value))
       (<= (length value) 256)
       (every (lambda (character)
                (or (graphic-char-p character)
                    (not (member character '(#\Newline #\Return #\Tab) :test #'char=))))
              value)
       (not (member value '("." "..") :test #'string=))))

(defun %artifact-safe-data-p (value)
  (cond
    ((null value) t)
    ((or (keywordp value) (eq value t)) t)
    ((and (symbolp value) value) t)
    ((or (stringp value) (realp value) (characterp value)) t)
    ((and (vectorp value) (not (stringp value))) (every #'%artifact-safe-data-p value))
    ((consp value) (and (%proper-list-p value) (every #'%artifact-safe-data-p value)))
    (t nil)))

(defun %copy-artifact-data (value)
  (cond
    ((null value) nil)
    ((stringp value) (copy-seq value))
    ((consp value) (cons (%copy-artifact-data (car value))
                         (%copy-artifact-data (cdr value))))
    ((and (vectorp value) (not (stringp value))) (copy-seq value))
    (t value)))

(defclass artifact ()
  ((id :initarg :id
       :initarg :artifact-id
       :reader artifact-id)
   (kind :initarg :kind
         :initarg :artifact-type
         :initform :artifact
         :reader artifact-kind)
   (locator :initarg :locator
            :initform nil
            :reader artifact-locator)
   (media-type :initarg :media-type
               :initform "text/plain"
               :reader artifact-media-type)
   (size :initarg :size
         :initform 0
         :reader artifact-size)
   (digest :initarg :digest
           :initform nil
           :reader artifact-digest)
   (metadata :initarg :metadata
             :initform nil
             :reader %artifact-metadata)
   (state :initarg :state
          :initform :created
          :reader %artifact-state)
   (name :initarg :name
         :initform nil
         :reader %artifact-name)
   (description :initarg :description
                :initform nil
                :reader %artifact-description)
   (content-reference :initarg :content-reference
                      :initform nil
                      :reader %artifact-content-reference)
   (version :initarg :version
            :initform 1
            :reader %artifact-version)
   (provenance :initarg :provenance
               :initform nil
               :reader %artifact-provenance)
   (integrity :initarg :integrity
              :initform nil
              :reader %artifact-integrity)
   (owner :initarg :owner
          :initform nil
          :reader %artifact-owner)
   (created-at :initarg :created-at
               :initform nil
               :reader %artifact-created-at)
   (updated-at :initarg :updated-at
               :initform nil
               :reader %artifact-updated-at)
   (archived-at :initarg :archived-at
                :initform nil
                :reader %artifact-archived-at)
   (retention :initarg :retention
              :initform nil
              :reader %artifact-retention)
   (supersedes :initarg :supersedes
               :initform nil
               :reader %artifact-supersedes)
   (superseded-by :initarg :superseded-by
                  :initform nil
                  :reader %artifact-superseded-by)
   (domain-record-p :initarg :domain-record-p
                    :initform nil
                    :reader %artifact-domain-record-p))
  (:documentation "Immutable metadata record for content held in a CONTENT-STORE,
extended with RFC-0010 artifact lifecycle, version, provenance, integrity, and
retention metadata."))

(defun artifact-state (artifact)
  "Return ARTIFACT's RFC-0010 lifecycle state."
  (check-type artifact artifact)
  (%artifact-state artifact))

(defun artifact-name (artifact)
  "Return ARTIFACT's name, or NIL."
  (check-type artifact artifact)
  (%artifact-name artifact))

(defun artifact-description (artifact)
  "Return ARTIFACT's description, or NIL."
  (check-type artifact artifact)
  (%artifact-description artifact))

(defun artifact-type (artifact)
  "Return ARTIFACT's logical type/kind."
  (check-type artifact artifact)
  (artifact-kind artifact))

(defun artifact-content-reference (artifact)
  "Return ARTIFACT's content reference."
  (check-type artifact artifact)
  (%copy-artifact-data (%artifact-content-reference artifact)))

(defun artifact-version (artifact)
  "Return ARTIFACT's version number."
  (check-type artifact artifact)
  (%artifact-version artifact))

(defun artifact-provenance (artifact)
  "Return a fresh copy of ARTIFACT's provenance metadata."
  (check-type artifact artifact)
  (%copy-artifact-data (%artifact-provenance artifact)))

(defun artifact-integrity (artifact)
  "Return a fresh copy of ARTIFACT's integrity metadata."
  (check-type artifact artifact)
  (%copy-artifact-data (%artifact-integrity artifact)))

(defun artifact-owner (artifact)
  "Return ARTIFACT's owner identifier, or NIL."
  (check-type artifact artifact)
  (let ((owner (%artifact-owner artifact)))
    (if (stringp owner) (copy-seq owner) owner)))

(defun artifact-created-at (artifact)
  "Return ARTIFACT's creation timestamp."
  (check-type artifact artifact)
  (%artifact-created-at artifact))

(defun artifact-updated-at (artifact)
  "Return ARTIFACT's update timestamp."
  (check-type artifact artifact)
  (%artifact-updated-at artifact))

(defun artifact-archived-at (artifact)
  "Return ARTIFACT's archive timestamp, or NIL."
  (check-type artifact artifact)
  (%artifact-archived-at artifact))

(defun artifact-retention (artifact)
  "Return a fresh copy of ARTIFACT's retention policy."
  (check-type artifact artifact)
  (%copy-artifact-data (%artifact-retention artifact)))

(defun artifact-supersedes (artifact)
  "Return the artifact id superseded by ARTIFACT, or NIL."
  (check-type artifact artifact)
  (%artifact-supersedes artifact))

(defun artifact-superseded-by (artifact)
  "Return the artifact id that supersedes ARTIFACT, or NIL."
  (check-type artifact artifact)
  (%artifact-superseded-by artifact))

(defun %copy-artifact (artifact &key id kind locator state name description
                                     content-reference version provenance
                                     integrity owner created-at updated-at
                                     archived-at retention supersedes
                                     superseded-by metadata domain-record-p)
  (make-instance 'artifact
                 :domain-record-p (if domain-record-p t t)
                 :id (copy-seq (or id (artifact-id artifact)))
                 :kind (or kind (artifact-kind artifact))
                 :locator (or locator (artifact-locator artifact))
                 :media-type (artifact-media-type artifact)
                 :size (artifact-size artifact)
                 :digest (artifact-digest artifact)
                 :metadata (or metadata (artifact-metadata artifact))
                 :state (or state (artifact-state artifact))
                 :name (or name (artifact-name artifact))
                 :description (or description (artifact-description artifact))
                 :content-reference (or content-reference
                                         (artifact-content-reference artifact))
                 :version (or version (artifact-version artifact))
                 :provenance (or provenance (artifact-provenance artifact))
                 :integrity (or integrity (artifact-integrity artifact))
                 :owner (or owner (artifact-owner artifact))
                 :created-at (or created-at (artifact-created-at artifact))
                 :updated-at (or updated-at (artifact-updated-at artifact))
                 :archived-at (or archived-at (artifact-archived-at artifact))
                 :retention (or retention (artifact-retention artifact))
                 :supersedes (or supersedes (artifact-supersedes artifact))
                 :superseded-by (or superseded-by
                                     (artifact-superseded-by artifact))))

(defun %artifact-domain-record-detected-p (artifact)
  (or (%artifact-domain-record-p artifact)
      (not (eq (artifact-state artifact) :available))
      (artifact-name artifact)
      (artifact-description artifact)
      (artifact-content-reference artifact)
      (artifact-provenance artifact)
      (artifact-integrity artifact)
      (artifact-owner artifact)
      (artifact-supersedes artifact)
      (artifact-superseded-by artifact)
      (> (artifact-version artifact) 1)))

(defmethod initialize-instance :after ((artifact artifact) &key)
  (let* ((id (artifact-id artifact))
         (kind (artifact-kind artifact))
         (locator (artifact-locator artifact))
         (media-type (artifact-media-type artifact))
         (size (artifact-size artifact))
         (digest (artifact-digest artifact))
         (metadata (artifact-metadata artifact))
         (state (artifact-state artifact))
         (version (artifact-version artifact))
         (domain-p (%artifact-domain-record-detected-p artifact)))
    (unless (artifact-id-p id)
      (if (and domain-p (%domain-artifact-id-p id))
          nil
          (error 'invalid-artifact
                 :reason (format nil "Artifact id must satisfy the content-id contract, got ~S." id))))
    (unless (and kind (or (symbolp kind) (and domain-p (stringp kind) (plusp (length kind)))))
      (error 'invalid-artifact :reason "Artifact kind/type must be a non-nil symbol or domain type string."))
    (unless (and locator (artifact-locator-p locator)
                 (string= (artifact-locator-id locator) id))
      (unless domain-p
        (error 'invalid-artifact
               :reason (format nil "Artifact locator ~S must match ~A." locator
                               (make-artifact-locator id)))))
    (unless (artifact-media-type-p media-type)
      (error 'invalid-artifact :reason "Artifact media type must be a non-empty media-type string."))
    (unless (and (integerp size) (>= size 0))
      (error 'invalid-artifact
             :reason (format nil "Artifact size must be a non-negative integer, got ~S." size)))
    (unless (or (artifact-digest-p digest)
                (and domain-p (null digest)))
      (error 'invalid-artifact :reason "Artifact digest must be a 16-character hexadecimal digest."))
    (unless (%plist-p metadata)
      (error 'invalid-artifact :reason "Artifact metadata must be a property list."))
    (unless (artifact-state-p state)
      (error 'invalid-artifact
             :reason (format nil "Artifact state must be one of ~S, got ~S."
                             +artifact-states+ state)))
    (unless (and (integerp version) (plusp version))
      (error 'invalid-artifact
             :reason (format nil "Artifact version must be a positive integer, got ~S."
                             version)))
    (unless (or (null (artifact-name artifact))
                (stringp (artifact-name artifact)))
      (error 'invalid-artifact :reason "Artifact name must be NIL or a string."))
    (unless (or (null (artifact-description artifact))
                (stringp (artifact-description artifact)))
      (error 'invalid-artifact :reason "Artifact description must be NIL or a string."))
    (unless (or (null (artifact-content-reference artifact))
                (%artifact-safe-data-p (artifact-content-reference artifact)))
      (error 'invalid-artifact :reason "Artifact content reference must be safe data."))
    (unless (or (null (artifact-provenance artifact))
                (%artifact-safe-data-p (artifact-provenance artifact)))
      (error 'invalid-artifact :reason "Artifact provenance must be safe data."))
    (unless (or (null (artifact-integrity artifact))
                (%artifact-safe-data-p (artifact-integrity artifact)))
      (error 'invalid-artifact :reason "Artifact integrity metadata must be safe data."))
    (unless (or (null (artifact-owner artifact))
                (and (stringp (artifact-owner artifact))
                     (plusp (length (artifact-owner artifact))))
                (and (symbolp (artifact-owner artifact))
                     (artifact-owner artifact) (not (eq (artifact-owner artifact) t))))
      (error 'invalid-artifact :reason "Artifact owner must be NIL, a non-empty string, or a symbol."))
    (unless (or (null (artifact-retention artifact))
                (%artifact-safe-data-p (artifact-retention artifact)))
      (error 'invalid-artifact :reason "Artifact retention policy must be safe data."))
    (unless (or (null (artifact-supersedes artifact))
                (%domain-artifact-id-p (artifact-supersedes artifact)))
      (error 'invalid-artifact :reason "Artifact supersedes must be NIL or a safe artifact id string."))
    (unless (or (null (artifact-superseded-by artifact))
                (%domain-artifact-id-p (artifact-superseded-by artifact)))
      (error 'invalid-artifact :reason "Artifact superseded-by must be NIL or a safe artifact id string."))
    (setf (slot-value artifact 'metadata) (copy-list metadata)
          (slot-value artifact 'content-reference)
          (%copy-artifact-data (artifact-content-reference artifact))
          (slot-value artifact 'provenance)
          (%copy-artifact-data (artifact-provenance artifact))
          (slot-value artifact 'integrity)
          (%copy-artifact-data (artifact-integrity artifact))
          (slot-value artifact 'retention)
          (%copy-artifact-data (artifact-retention artifact)))))

(defun make-artifact (&key (id nil id-supplied-p) artifact-id kind artifact-type
                           (locator nil locator-supplied-p)
                           (media-type "text/plain") (size nil size-supplied-p)
                           digest metadata (state nil state-supplied-p)
                           name description content-reference (version 1)
                           provenance integrity owner created-at updated-at archived-at
                           retention supersedes superseded-by domain-record-p)
  "Create a validated ARTIFACT entity or legacy content metadata record."
  (let* ((id (if id-supplied-p id artifact-id))
         (kind (or kind artifact-type :artifact))
         (domain-p (or domain-record-p state-supplied-p name description
                       content-reference provenance integrity owner
                       supersedes superseded-by))
         (locator (cond
                    (locator-supplied-p locator)
                    ((and id (artifact-id-p id)) (make-artifact-locator id))
                    (t nil)))
         (digest (or digest
                     (when domain-p
                       (content-digest (list :artifact-id id
                                             :kind kind
                                             :content-reference content-reference)))))
         (size (cond
                 (size-supplied-p size)
                 (domain-p 0)
                 (t nil))))
    (make-instance 'artifact
                   :id id
                   :kind kind
                   :locator locator
                   :media-type media-type
                   :size size
                   :digest digest
                   :metadata metadata
                   :state (if state-supplied-p state (if domain-p :created :available))
                   :name name
                   :description description
                   :content-reference content-reference
                   :version version
                   :provenance provenance
                   :integrity integrity
                   :owner owner
                   :created-at created-at
                   :updated-at updated-at
                   :archived-at archived-at
                   :retention retention
                   :supersedes supersedes
                   :superseded-by superseded-by
                   :domain-record-p domain-p)))

(defun artifact-metadata (artifact)
  "Return a fresh copy of ARTIFACT's metadata plist."
  (check-type artifact artifact)
  (copy-list (%artifact-metadata artifact)))

(defun artifact-reference (artifact)
  "Return a serializable plist reference to ARTIFACT."
  (check-type artifact artifact)
  (list :artifact-id (artifact-id artifact)
        :kind (artifact-kind artifact)
        :artifact-type (artifact-type artifact)
        :locator (artifact-locator artifact)
        :media-type (artifact-media-type artifact)
        :size (artifact-size artifact)
        :digest (artifact-digest artifact)
        :state (artifact-state artifact)
        :version (artifact-version artifact)
        :metadata (artifact-metadata artifact)))

(defun artifact-to-plist (artifact)
  "Return the artifact-event payload plist for ARTIFACT."
  (check-type artifact artifact)
  (list :id (artifact-id artifact)
        :artifact-id (artifact-id artifact)
        :kind (artifact-kind artifact)
        :artifact-type (artifact-type artifact)
        :locator (artifact-locator artifact)
        :media-type (artifact-media-type artifact)
        :size (artifact-size artifact)
        :digest (artifact-digest artifact)
        :state (artifact-state artifact)
        :name (artifact-name artifact)
        :description (artifact-description artifact)
        :content-reference (artifact-content-reference artifact)
        :version (artifact-version artifact)
        :provenance (artifact-provenance artifact)
        :integrity (artifact-integrity artifact)
        :owner (artifact-owner artifact)
        :created-at (artifact-created-at artifact)
        :updated-at (artifact-updated-at artifact)
        :archived-at (artifact-archived-at artifact)
        :retention (artifact-retention artifact)
        :supersedes (artifact-supersedes artifact)
        :superseded-by (artifact-superseded-by artifact)
        :metadata (artifact-metadata artifact)))

(defun %artifact-locator-id (locator-or-artifact)
  (artifact-locator-id locator-or-artifact))

(defun %artifact-id-for-content (content)
  (format nil "art-~A" (string-downcase (content-digest (list :content content)))))

(defun %make-artifact-for-content (content &key kind media-type metadata)
  (let* ((id (%artifact-id-for-content content))
         (size (utf8-octet-length content)))
    (make-artifact
     :id id
     :kind (or kind :artifact)
     :locator (make-artifact-locator id)
     :media-type (or media-type "text/plain")
     :size size
     :digest (content-digest (list :content content))
     :metadata metadata)))

(defclass content-store ()
  ()
  (:documentation "Base class for immutable content stores mapping artifacts to payloads."))

(defgeneric content-store-put (store content &key kind media-type metadata)
  (:documentation "Store immutable CONTENT in STORE and return its ARTIFACT."))

(defgeneric content-store-get (store artifact-or-locator)
  (:documentation "Return stored content as a string for an ARTIFACT or locator."))

(defgeneric content-store-exists-p (store artifact-or-locator)
  (:documentation "Return true when STORE contains the artifact."))

(defgeneric content-store-delete (store artifact-or-locator)
  (:documentation "Remove the artifact from STORE and return true when removed."))

(defun content-store-attach (store content &key (kind :attachment) media-type metadata)
  "Attach CONTENT to STORE and return its ARTIFACT."
  (content-store-put store content :kind kind :media-type media-type :metadata metadata))

(defclass memory-content-store (content-store)
  ((entries :initform (make-hash-table :test #'equal)
            :reader %memory-content-store-entries))
  (:documentation "In-memory immutable content store for tests and embedded runs."))

(defun make-memory-content-store ()
  "Create an empty MEMORY-CONTENT-STORE."
  (make-instance 'memory-content-store))

(defmethod content-store-put ((store memory-content-store) content
                              &key kind media-type metadata)
  (unless (stringp content)
    (error 'invalid-content-store
           :reason (format nil "Content must be a string, got ~S." content)))
  (let* ((artifact (%make-artifact-for-content content
                                               :kind kind
                                               :media-type media-type
                                               :metadata metadata))
         (entries (%memory-content-store-entries store)))
    (multiple-value-bind (existing present-p) (gethash (artifact-id artifact) entries)
      (if present-p
          (car existing)
          (progn
            (setf (gethash (artifact-id artifact) entries)
                  (cons artifact content))
            artifact)))))

(defmethod content-store-get ((store memory-content-store) artifact-or-locator)
  (let* ((id (%artifact-locator-id artifact-or-locator))
         (entry (and id (gethash id (%memory-content-store-entries store)))))
    (unless entry
      (error 'artifact-not-found
             :locator (if (typep artifact-or-locator 'artifact)
                          (artifact-locator artifact-or-locator)
                          artifact-or-locator)))
    (cdr entry)))

(defmethod content-store-exists-p ((store memory-content-store) artifact-or-locator)
  (let ((id (%artifact-locator-id artifact-or-locator)))
    (and id (nth-value 1 (gethash id (%memory-content-store-entries store))))))

(defmethod content-store-delete ((store memory-content-store) artifact-or-locator)
  (let ((id (%artifact-locator-id artifact-or-locator)))
    (and id (remhash id (%memory-content-store-entries store)))))

(defclass file-content-store (content-store)
  ((directory :initarg :directory
              :reader file-content-store-directory))
  (:documentation "File-backed immutable content store with opaque content-addressed files."))

(defun make-file-content-store (&key directory)
  "Create a FILE-CONTENT-STORE rooted at DIRECTORY."
  (unless directory
    (error 'invalid-content-store
           :reason "File content store requires a :DIRECTORY."))
  (let ((canonical
          (handler-case
              (let ((pathname (uiop:ensure-directory-pathname directory)))
                (ensure-directories-exist pathname)
                (uiop:ensure-directory-pathname (truename pathname)))
            (error (condition)
              (error 'invalid-content-store
                     :reason (format nil "Could not resolve content store directory ~S: ~A"
                                     directory condition))))))
    (make-instance 'file-content-store :directory canonical)))

(defun %file-content-path (store id)
  (merge-pathnames (format nil "~A.content" id)
                   (file-content-store-directory store)))

(defmethod content-store-put ((store file-content-store) content
                              &key kind media-type metadata)
  (unless (stringp content)
    (error 'invalid-content-store
           :reason (format nil "Content must be a string, got ~S." content)))
  (let* ((artifact (%make-artifact-for-content content
                                               :kind kind
                                               :media-type media-type
                                               :metadata metadata))
         (path (%file-content-path store (artifact-id artifact))))
    (unless (probe-file path)
      (handler-case
          (progn
            (ensure-directories-exist path)
            (let ((temporary
                    (make-pathname :name (format nil ".~A.tmp" (pathname-name path))
                                   :type nil
                                   :defaults path)))
              (unwind-protect
                   (progn
                     (with-open-file (stream temporary
                                             :direction :output
                                             :if-exists :supersede
                                             :if-does-not-exist :create
                                             :element-type '(unsigned-byte 8))
                       (write-sequence (utf8-string-to-octets content) stream)
                       (finish-output stream))
                     (uiop:rename-file-overwriting-target temporary path))
                (when (probe-file temporary)
                  (ailh-kernel:with-cleanup-errors-ignored
       (delete-file temporary))))))
        (error (condition)
          (error 'invalid-content-store
                 :reason (format nil "Could not store artifact ~A: ~A"
                                 (artifact-id artifact) condition)))))
    artifact))

(defun %read-file-content (path)
  (handler-case
      (with-open-file (stream path
                              :direction :input
                              :element-type '(unsigned-byte 8))
        (let ((octets (make-array (file-length stream)
                                  :element-type '(unsigned-byte 8))))
          (let ((count (read-sequence octets stream)))
            (utf8-octets-to-string (subseq octets 0 count)))))
    (error (condition)
      (error 'invalid-content-store
             :reason (format nil "Could not read artifact file ~A: ~A" path condition)))))

(defmethod content-store-get ((store file-content-store) artifact-or-locator)
  (let* ((id (%artifact-locator-id artifact-or-locator))
         (valid-p (artifact-id-p id))
         (path (and valid-p (%file-content-path store id)))
         (locator (if (typep artifact-or-locator 'artifact)
                      (artifact-locator artifact-or-locator)
                      artifact-or-locator)))
    (unless (and valid-p (probe-file path))
      (error 'artifact-not-found :locator locator))
    (let ((content (handler-case (%read-file-content path)
                     (invalid-content-store (condition)
                       (error 'artifact-corrupt
                              :locator locator
                              :reason (format nil "Could not read stored artifact ~A: ~A"
                                              id condition))))))
      (unless (string= id (%artifact-id-for-content content))
        (error 'artifact-corrupt
               :locator locator
               :reason (format nil "Stored content digest does not match artifact id ~A." id)))
      content)))

(defmethod content-store-exists-p ((store file-content-store) artifact-or-locator)
  (let ((id (%artifact-locator-id artifact-or-locator)))
    (and (artifact-id-p id)
         (not (null (probe-file (%file-content-path store id)))))))

(defmethod content-store-delete ((store file-content-store) artifact-or-locator)
  (let ((id (%artifact-locator-id artifact-or-locator)))
    (when (and (artifact-id-p id)
               (probe-file (%file-content-path store id)))
      (delete-file (%file-content-path store id))
      t)))

(defclass spill-policy ()
  ((max-inline-bytes :initarg :max-inline-bytes
                     :initform 2048
                     :reader spill-policy-max-inline-bytes)
   (preview-bytes :initarg :preview-bytes
                  :initform 256
                  :reader spill-policy-preview-bytes)
   (enabled-p :initarg :enabled-p
              :initform t
              :reader spill-policy-enabled-p))
  (:documentation "Policy controlling when oversized content is spilled to artifacts."))

(defun make-spill-policy (&key (max-inline-bytes 2048) (preview-bytes 256)
                               (enabled-p t))
  "Create a validated SPILL-POLICY."
  (unless (and (integerp max-inline-bytes) (plusp max-inline-bytes))
    (error 'invalid-spill-policy
           :reason (format nil "Max inline bytes must be a positive integer, got ~S."
                           max-inline-bytes)))
  (unless (and (integerp preview-bytes) (>= preview-bytes 0)
               (<= preview-bytes max-inline-bytes))
    (error 'invalid-spill-policy
           :reason (format nil "Preview bytes must be between 0 and max inline bytes, got ~S."
                           preview-bytes)))
  (unless (member enabled-p '(t nil))
    (error 'invalid-spill-policy
           :reason (format nil "Spill enabled flag must be T or NIL, got ~S." enabled-p)))
  (make-instance 'spill-policy
                 :max-inline-bytes max-inline-bytes
                 :preview-bytes preview-bytes
                 :enabled-p enabled-p))

(defun artifact-retrieval-guidance (artifact &key preview)
  "Return deterministic retrieval guidance for an artifact."
  (check-type artifact artifact)
  (format nil
          "[Oversized content spilled to artifact ~A (~D bytes, ~A); locator ~A. Retrieve with CONTENT-STORE-GET using the locator.~@[ Preview: ~A~]]"
          (artifact-id artifact)
          (artifact-size artifact)
          (artifact-media-type artifact)
          (artifact-locator artifact)
          preview))

(defun spill-content (store content &key (kind :spill) (media-type "text/plain")
                                      (policy (make-spill-policy)) metadata)
  "Store CONTENT as an artifact when POLICY requires spilling.

Returns (values artifact observation). When content fits inline, returns
(values NIL content)."
  (check-type policy spill-policy)
  (unless (typep store 'content-store)
    (error 'invalid-content-store
           :reason (format nil "Store must be a CONTENT-STORE, got ~S." store)))
  (unless (stringp content)
    (error 'invalid-content-store
           :reason (format nil "Content must be a string, got ~S." content)))
  (let ((size (utf8-octet-length content)))
    (if (and (spill-policy-enabled-p policy)
             (> size (spill-policy-max-inline-bytes policy)))
        (let* ((artifact (content-store-put store content
                                            :kind kind
                                            :media-type media-type
                                            :metadata metadata))
               (preview-length (min (spill-policy-preview-bytes policy)
                                    (length content)))
               (preview (subseq content 0 preview-length))
               (observation (artifact-retrieval-guidance artifact :preview preview)))
          (values artifact observation))
        (values nil content))))

(defun spill-tool-output (store observation &key (policy (make-spill-policy))
                                                tool-id tool-call-id)
  "Spill oversized tool OBSERVATION if needed and return (values artifact observation)."
  (spill-content store observation
                 :kind :tool-output
                 :policy policy
                 :metadata (list :tool-id tool-id :tool-call-id tool-call-id)))
