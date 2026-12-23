(in-package #:ailh-orchestration)

;;; RFC-0005 shared context artifact model and access policy

(defparameter +blackboard-access-modes+
  '(:public :group :private)
  "Recognized blackboard access policy modes.")

(defun %blackboard-invalid (reason)
  (error 'invalid-blackboard :reason reason))

(defun %blackboard-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %validate-blackboard-id (value description)
  (unless (%blackboard-id-p value)
    (%blackboard-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun %validate-blackboard-access-policy (policy)
  (cond
    ((null policy) :group)
    ((member policy +blackboard-access-modes+ :test #'eq) policy)
    ((%plist-p policy)
     (%validate-metadata policy
                         (lambda (reason) (%blackboard-invalid reason)))
     (let ((mode (getf policy :mode)))
       (when (and mode (not (member mode +blackboard-access-modes+ :test #'eq)))
         (%blackboard-invalid
          (format nil "Unknown blackboard access mode ~S." mode))))
     (dolist (key '(:readers :writers))
       (let ((value (getf policy key)))
         (when value
           (unless (and (%proper-list-p value)
                        (every #'%blackboard-id-p value))
             (%blackboard-invalid
              (format nil "Blackboard access policy ~S must be a proper list of ids."
                      key))))))
     (%copy-data policy))
    (t
     (%blackboard-invalid
      (format nil "Blackboard access policy must be an access mode or plist, got ~S."
              policy)))))

(defclass shared-artifact ()
  ((id :initarg :id :reader shared-artifact-id)
   (version :initarg :version :initform 1 :reader shared-artifact-version)
   (owner :initarg :owner :reader shared-artifact-owner)
   (access-policy :initarg :access-policy :initform :group
                  :reader %shared-artifact-access-policy)
   (schema :initarg :schema :initform nil :reader %shared-artifact-schema)
   (provenance :initarg :provenance :initform nil
               :reader %shared-artifact-provenance)
   (trust-level :initarg :trust-level :initform :untrusted
                :reader shared-artifact-trust-level)
   (created-at :initarg :created-at :reader shared-artifact-created-at)
   (updated-at :initarg :updated-at :reader shared-artifact-updated-at)
   (content :initarg :content :initform nil :reader %shared-artifact-content)
   (metadata :initarg :metadata :initform nil :reader %shared-artifact-metadata))
  (:documentation "Immutable versioned artifact in an RFC-0005 shared blackboard."))

(defun make-shared-artifact (&key id (version 1) owner (access-policy :group)
                                  schema provenance (trust-level :untrusted)
                                  created-at updated-at content metadata)
  "Create a validated immutable SHARED-ARTIFACT."
  (%validate-blackboard-id id "Shared artifact id")
  (unless (and (integerp version) (plusp version))
    (%blackboard-invalid
     (format nil "Shared artifact version must be a positive integer, got ~S." version)))
  (%validate-blackboard-id owner "Shared artifact owner")
  (let ((normalized-policy (%validate-blackboard-access-policy access-policy)))
    (%validate-metadata provenance (lambda (reason) (%blackboard-invalid reason)))
    (%require-safe-data provenance "Shared artifact provenance"
                        (lambda (reason) (%blackboard-invalid reason)))
    (unless (and trust-level (symbolp trust-level))
      (%blackboard-invalid
       (format nil "Shared artifact trust level must be a non-NIL symbol, got ~S."
               trust-level)))
    (unless (or (null created-at) (realp created-at))
      (%blackboard-invalid
       (format nil "Shared artifact created-at must be NIL or a real, got ~S."
               created-at)))
    (unless (or (null updated-at) (realp updated-at))
      (%blackboard-invalid
       (format nil "Shared artifact updated-at must be NIL or a real, got ~S."
               updated-at)))
    (%require-safe-data content "Shared artifact content"
                        (lambda (reason) (%blackboard-invalid reason)))
    (%validate-value-schema content schema
                            (lambda (reason) (%blackboard-invalid reason))
                            "Shared artifact content")
    (%validate-metadata metadata (lambda (reason) (%blackboard-invalid reason)))
    (%require-safe-data metadata "Shared artifact metadata"
                        (lambda (reason) (%blackboard-invalid reason)))
    (let ((now (or updated-at created-at (platform-monotonic-seconds))))
      (make-instance 'shared-artifact
                     :id (%validate-blackboard-id id "Shared artifact id")
                     :version version
                     :owner (%validate-blackboard-id owner "Shared artifact owner")
                     :access-policy normalized-policy
                     :schema schema
                     :provenance (%copy-data provenance)
                     :trust-level trust-level
                     :created-at (or created-at now)
                     :updated-at now
                     :content (%copy-data content)
                     :metadata (%copy-data metadata)))))

(defun shared-artifact-access-policy (artifact)
  "Return a fresh copy of ARTIFACT's access policy."
  (check-type artifact shared-artifact)
  (%copy-data (%shared-artifact-access-policy artifact)))

(defun shared-artifact-schema (artifact)
  "Return ARTIFACT's validation schema."
  (check-type artifact shared-artifact)
  (%shared-artifact-schema artifact))

(defun shared-artifact-provenance (artifact)
  "Return a fresh copy of ARTIFACT's provenance plist."
  (check-type artifact shared-artifact)
  (%copy-data (%shared-artifact-provenance artifact)))

(defun shared-artifact-content (artifact)
  "Return a fresh copy of ARTIFACT's content."
  (check-type artifact shared-artifact)
  (%copy-data (%shared-artifact-content artifact)))

(defun shared-artifact-metadata (artifact)
  "Return a fresh copy of ARTIFACT's metadata plist."
  (check-type artifact shared-artifact)
  (%copy-data (%shared-artifact-metadata artifact)))

(defun shared-artifact-to-plist (artifact)
  "Serialize ARTIFACT to a portable safe plist for durable projection."
  (check-type artifact shared-artifact)
  (let ((schema (%shared-artifact-schema artifact)))
    (list :id (shared-artifact-id artifact)
          :version (shared-artifact-version artifact)
          :owner (shared-artifact-owner artifact)
          :access-policy (shared-artifact-access-policy artifact)
          :schema (when (%safe-data-p schema) (%copy-data schema))
          :provenance (shared-artifact-provenance artifact)
          :trust-level (shared-artifact-trust-level artifact)
          :created-at (shared-artifact-created-at artifact)
          :updated-at (shared-artifact-updated-at artifact)
          :content (shared-artifact-content artifact)
          :metadata (shared-artifact-metadata artifact))))

(defun shared-artifact-from-plist (plist)
  "Restore a SHARED-ARTIFACT from a portable plist."
  (unless (%plist-p plist)
    (%blackboard-invalid
     (format nil "Shared artifact data must be a plist, got ~S." plist)))
  (make-shared-artifact
   :id (getf plist :id)
   :version (getf plist :version 1)
   :owner (getf plist :owner)
   :access-policy (getf plist :access-policy :group)
   :schema (getf plist :schema nil)
   :provenance (getf plist :provenance nil)
   :trust-level (getf plist :trust-level :untrusted)
   :created-at (getf plist :created-at nil)
   :updated-at (getf plist :updated-at nil)
   :content (getf plist :content nil)
   :metadata (getf plist :metadata nil)))

(defun %shared-artifact-read-allowed-p (artifact reader)
  (let ((policy (%shared-artifact-access-policy artifact))
        (owner (shared-artifact-owner artifact)))
    (cond
      ((equal reader owner) t)
      ((member policy +blackboard-access-modes+ :test #'eq)
       (not (eq policy :private)))
      ((%plist-p policy)
       (let ((readers (getf policy :readers))
             (mode (getf policy :mode :group)))
         (cond
           ((and readers reader (member reader readers :test #'equal)) t)
           (readers nil)
           (t (not (eq mode :private))))))
      (t nil))))

(defun %shared-artifact-write-allowed-p (artifact writer)
  (let ((policy (%shared-artifact-access-policy artifact))
        (owner (shared-artifact-owner artifact)))
    (or (null writer)
        (equal writer owner)
        (and (%plist-p policy)
             (let ((writers (getf policy :writers)))
               (and writers writer (member writer writers :test #'equal)))))))
