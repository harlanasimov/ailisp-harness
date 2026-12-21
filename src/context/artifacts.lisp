(in-package #:lisp-harness.context)

(defclass <artifact> ()
  ((id :initarg :id
       :reader artifact-id)
   (kind :initarg :kind
         :initform :artifact
         :reader artifact-kind)
   (locator :initarg :locator
            :reader artifact-locator)
   (media-type :initarg :media-type
               :initform "text/plain"
               :reader artifact-media-type)
   (size :initarg :size
         :reader artifact-size)
   (digest :initarg :digest
           :reader artifact-digest)
   (metadata :initarg :metadata
             :initform nil
             :reader %artifact-metadata))
  (:documentation "Immutable metadata record for content held in a <CONTENT-STORE>."))

(defmethod initialize-instance :after ((artifact <artifact>) &key)
  (let ((id (artifact-id artifact))
        (kind (artifact-kind artifact))
        (locator (artifact-locator artifact))
        (media-type (artifact-media-type artifact))
        (size (artifact-size artifact))
        (digest (artifact-digest artifact))
        (metadata (artifact-metadata artifact)))
    (unless (%non-empty-string-p id)
      (error 'invalid-artifact :reason "Artifact id must be a non-empty string."))
    (unless (and kind (symbolp kind))
      (error 'invalid-artifact :reason "Artifact kind must be a non-nil symbol."))
    (unless (%non-empty-string-p locator)
      (error 'invalid-artifact :reason "Artifact locator must be a non-empty string."))
    (unless (%non-empty-string-p media-type)
      (error 'invalid-artifact :reason "Artifact media type must be a non-empty string."))
    (unless (and (integerp size) (>= size 0))
      (error 'invalid-artifact
             :reason (format nil "Artifact size must be a non-negative integer, got ~S." size)))
    (unless (%non-empty-string-p digest)
      (error 'invalid-artifact :reason "Artifact digest must be a non-empty string."))
    (unless (%plist-p metadata)
      (error 'invalid-artifact :reason "Artifact metadata must be a property list."))
    (setf (slot-value artifact 'metadata) (copy-list metadata))))

(defun make-artifact (&key id kind locator (media-type "text/plain") size digest metadata)
  "Create a validated <ARTIFACT>."
  (make-instance '<artifact>
                 :id id
                 :kind kind
                 :locator locator
                 :media-type media-type
                 :size size
                 :digest digest
                 :metadata metadata))

(defun artifact-metadata (artifact)
  "Return a fresh copy of ARTIFACT's metadata plist."
  (check-type artifact <artifact>)
  (copy-list (%artifact-metadata artifact)))

(defun artifact-reference (artifact)
  "Return a serializable plist reference to ARTIFACT."
  (check-type artifact <artifact>)
  (list :artifact-id (artifact-id artifact)
        :kind (artifact-kind artifact)
        :locator (artifact-locator artifact)
        :media-type (artifact-media-type artifact)
        :size (artifact-size artifact)
        :digest (artifact-digest artifact)
        :metadata (artifact-metadata artifact)))

(defun artifact->plist (artifact)
  "Return the agent artifact-event payload plist for ARTIFACT."
  (check-type artifact <artifact>)
  (list :id (artifact-id artifact)
        :kind (artifact-kind artifact)
        :locator (artifact-locator artifact)
        :media-type (artifact-media-type artifact)
        :size (artifact-size artifact)
        :digest (artifact-digest artifact)
        :metadata (artifact-metadata artifact)))

(defun artifact->event (artifact &key source-sequence turn step metadata)
  "Create an <ARTIFACT-EVENT> referencing ARTIFACT."
  (check-type artifact <artifact>)
  (make-artifact-event
   :artifact-id (artifact-id artifact)
   :kind (artifact-kind artifact)
   :locator (artifact-locator artifact)
   :media-type (artifact-media-type artifact)
   :size (artifact-size artifact)
   :digest (artifact-digest artifact)
   :source-sequence source-sequence
   :metadata (or metadata
                 (when (artifact-metadata artifact)
                   (artifact-metadata artifact)))
   :turn turn
   :step step))

(defun %valid-artifact-id-p (id)
  (and (%non-empty-string-p id)
       (every (lambda (character)
                (or (alphanumericp character)
                    (member character '(#\- #\_))))
              id)))

(defun %artifact-locator-id (locator-or-artifact)
  (cond
    ((typep locator-or-artifact '<artifact>)
     (artifact-id locator-or-artifact))
    ((stringp locator-or-artifact)
     (if (%string-prefix-p "artifact://" locator-or-artifact)
         (subseq locator-or-artifact (length "artifact://"))
         locator-or-artifact))
    (t nil)))

(defun %artifact-id-for-content (content)
  (format nil "art-~A" (string-downcase (%context-digest (list :content content)))))

(defun %make-artifact-for-content (content &key kind media-type metadata)
  (let* ((id (%artifact-id-for-content content))
         (size (%utf8-octet-length content)))
    (make-artifact
     :id id
     :kind (or kind :artifact)
     :locator (format nil "artifact://~A" id)
     :media-type (or media-type "text/plain")
     :size size
     :digest (%context-digest (list :content content))
     :metadata metadata)))

(defclass <content-store> ()
  ()
  (:documentation "Base class for immutable content stores mapping artifacts to payloads."))

(defgeneric content-store-put (store content &key kind media-type metadata)
  (:documentation "Store immutable CONTENT in STORE and return its <ARTIFACT>."))

(defgeneric content-store-get (store artifact-or-locator)
  (:documentation "Return stored content as a string for an <ARTIFACT> or locator."))

(defgeneric content-store-exists-p (store artifact-or-locator)
  (:documentation "Return true when STORE contains the artifact."))

(defgeneric content-store-delete (store artifact-or-locator)
  (:documentation "Remove the artifact from STORE and return true when removed."))

(defun content-store-attach (store content &key (kind :attachment) media-type metadata)
  "Attach CONTENT to STORE and return its <ARTIFACT>."
  (content-store-put store content :kind kind :media-type media-type :metadata metadata))

(defclass <memory-content-store> (<content-store>)
  ((entries :initform (make-hash-table :test #'equal)
            :reader %memory-content-store-entries))
  (:documentation "In-memory immutable content store for tests and embedded runs."))

(defun make-memory-content-store ()
  "Create an empty <MEMORY-CONTENT-STORE>."
  (make-instance '<memory-content-store>))

(defmethod content-store-put ((store <memory-content-store>) content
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

(defmethod content-store-get ((store <memory-content-store>) artifact-or-locator)
  (let* ((id (%artifact-locator-id artifact-or-locator))
         (entry (and id (gethash id (%memory-content-store-entries store)))))
    (unless entry
      (error 'artifact-not-found
             :locator (if (typep artifact-or-locator '<artifact>)
                          (artifact-locator artifact-or-locator)
                          artifact-or-locator)))
    (cdr entry)))

(defmethod content-store-exists-p ((store <memory-content-store>) artifact-or-locator)
  (let ((id (%artifact-locator-id artifact-or-locator)))
    (and id (nth-value 1 (gethash id (%memory-content-store-entries store))))))

(defmethod content-store-delete ((store <memory-content-store>) artifact-or-locator)
  (let ((id (%artifact-locator-id artifact-or-locator)))
    (and id (remhash id (%memory-content-store-entries store)))))

(defclass <file-content-store> (<content-store>)
  ((directory :initarg :directory
              :reader file-content-store-directory))
  (:documentation "File-backed immutable content store with opaque content-addressed files."))

(defun make-file-content-store (&key directory)
  "Create a <FILE-CONTENT-STORE> rooted at DIRECTORY."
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
    (make-instance '<file-content-store> :directory canonical)))

(defun %file-content-path (store id)
  (merge-pathnames (format nil "~A.content" id)
                   (file-content-store-directory store)))

(defmethod content-store-put ((store <file-content-store>) content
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
                       (write-sequence (%utf8-octets content) stream)
                       (finish-output stream))
                     (uiop:rename-file-overwriting-target temporary path))
                (when (probe-file temporary)
                  (ignore-errors (delete-file temporary))))))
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
            (%octets->string (subseq octets 0 count)))))
    (error (condition)
      (error 'invalid-content-store
             :reason (format nil "Could not read artifact file ~A: ~A" path condition)))))

(defmethod content-store-get ((store <file-content-store>) artifact-or-locator)
  (let* ((id (%artifact-locator-id artifact-or-locator))
         (valid-p (%valid-artifact-id-p id))
         (path (and valid-p (%file-content-path store id))))
    (unless (and valid-p (probe-file path))
      (error 'artifact-not-found
             :locator (if (typep artifact-or-locator '<artifact>)
                          (artifact-locator artifact-or-locator)
                          artifact-or-locator)))
    (%read-file-content path)))

(defmethod content-store-exists-p ((store <file-content-store>) artifact-or-locator)
  (let ((id (%artifact-locator-id artifact-or-locator)))
    (and (%valid-artifact-id-p id)
         (not (null (probe-file (%file-content-path store id)))))))

(defmethod content-store-delete ((store <file-content-store>) artifact-or-locator)
  (let ((id (%artifact-locator-id artifact-or-locator)))
    (when (and (%valid-artifact-id-p id)
               (probe-file (%file-content-path store id)))
      (delete-file (%file-content-path store id))
      t)))

(defclass <spill-policy> ()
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
  "Create a validated <SPILL-POLICY>."
  (unless (and (integerp max-inline-bytes) (plusp max-inline-bytes))
    (error 'invalid-context-budget
           :reason (format nil "Max inline bytes must be a positive integer, got ~S."
                           max-inline-bytes)))
  (unless (and (integerp preview-bytes) (>= preview-bytes 0)
               (<= preview-bytes max-inline-bytes))
    (error 'invalid-context-budget
           :reason (format nil "Preview bytes must be between 0 and max inline bytes, got ~S."
                           preview-bytes)))
  (unless (member enabled-p '(t nil))
    (error 'invalid-context-budget
           :reason (format nil "Spill enabled flag must be T or NIL, got ~S." enabled-p)))
  (make-instance '<spill-policy>
                 :max-inline-bytes max-inline-bytes
                 :preview-bytes preview-bytes
                 :enabled-p enabled-p))

(defun artifact-retrieval-guidance (artifact &key preview)
  "Return deterministic retrieval guidance for an artifact."
  (check-type artifact <artifact>)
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
  (check-type policy <spill-policy>)
  (unless (typep store '<content-store>)
    (error 'invalid-content-store
           :reason (format nil "Store must be a <CONTENT-STORE>, got ~S." store)))
  (unless (stringp content)
    (error 'invalid-content-store
           :reason (format nil "Content must be a string, got ~S." content)))
  (let ((size (%utf8-octet-length content)))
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
