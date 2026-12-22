(in-package #:ailh-definition-registry)

;;; Versioned definition registry

(defclass definition-registry ()
  ((descriptors :initform (make-hash-table :test #'equal)
                :reader %definition-registry-descriptors)
   (versions :initform (make-hash-table :test #'equal)
             :reader %definition-registry-versions)
   (order :initform nil
          :accessor %definition-registry-order)
   (lock :initform (make-lock :name "definition-registry")
         :reader %definition-registry-lock))
  (:documentation "Thread-safe versioned registry of shared DEFINITION-DESCRIPTOR values.

Entries are keyed by (KIND ID VERSION). Identical content re-registration is
idempotent; different content for the same key signals DUPLICATE-DEFINITION.
Multiple versions of one kind/id may coexist and lookup defaults to the latest
version using COMPARE-VERSIONS."))

(defun make-definition-registry (&key descriptors)
  "Create a DEFINITION-REGISTRY optionally seeded with DESCRIPTORS."
  (unless (%proper-list-p descriptors)
    (%invalid-definition "Definition registry seed descriptors must be a proper list."))
  (let ((registry (make-instance 'definition-registry)))
    (dolist (descriptor descriptors registry)
      (definition-registry-register registry descriptor))))

(defun %definition-key (kind id version)
  (list kind id version))

(defun %definition-history-key (kind id)
  (list kind id))

(defun %definition-registry-key-of (descriptor)
  (%definition-key (definition-descriptor-kind descriptor)
                   (definition-descriptor-id descriptor)
                   (definition-descriptor-version descriptor)))

(defun %latest-definition-version (versions)
  (when versions
    (reduce (lambda (left right)
              (if (>= (compare-versions left right) 0) left right))
            versions)))

(defun %check-definition-lookup (kind id version)
  (unless (and (keywordp kind) kind)
    (%invalid-definition "Definition kind must be a non-nil keyword, got ~S." kind))
  (unless (valid-definition-id-p id)
    (%invalid-definition "Definition id must be a non-nil symbol or non-empty string, got ~S."
                         id))
  (when (and version (not (valid-definition-version-p version)))
    (%invalid-definition "Definition version must be a dotted numeric string, got ~S."
                         version)))

(defun definition-registry-register (registry descriptor)
  "Register DESCRIPTOR in REGISTRY and return the registered descriptor.

Registering identical content for the same kind/id/version is idempotent and
returns the existing descriptor. Registering different content for an existing
kind/id/version signals DUPLICATE-DEFINITION; new content requires a new
version."
  (check-type registry definition-registry)
  (check-type descriptor definition-descriptor)
  (let ((kind (definition-descriptor-kind descriptor))
        (id (definition-descriptor-id descriptor))
        (version (definition-descriptor-version descriptor))
        (hash (definition-descriptor-content-hash descriptor)))
    (with-lock ((%definition-registry-lock registry))
      (let* ((key (%definition-key kind id version))
             (existing (gethash key (%definition-registry-descriptors registry))))
        (when existing
          (if (string= (definition-descriptor-content-hash existing) hash)
              (return-from definition-registry-register existing)
              (error 'duplicate-definition
                     :kind kind
                     :id id
                     :version version
                     :existing-content-hash
                     (definition-descriptor-content-hash existing)
                     :content-hash hash)))
        (setf (gethash key (%definition-registry-descriptors registry)) descriptor)
        (setf (%definition-registry-order registry)
              (append (%definition-registry-order registry) (list key)))
        (let* ((history-key (%definition-history-key kind id))
               (versions (gethash history-key
                                  (%definition-registry-versions registry))))
          (unless (member version versions :test #'string=)
            (setf (gethash history-key (%definition-registry-versions registry))
                  (append versions (list version)))))
        descriptor))))

(defun definition-registry-find (registry kind id &key version)
  "Return the descriptor for KIND/ID at VERSION, or the latest version when omitted."
  (check-type registry definition-registry)
  (%check-definition-lookup kind id version)
  (with-lock ((%definition-registry-lock registry))
    (let ((effective-version
            (or version
                (%latest-definition-version
                 (gethash (%definition-history-key kind id)
                          (%definition-registry-versions registry))))))
      (and effective-version
           (gethash (%definition-key kind id effective-version)
                    (%definition-registry-descriptors registry))))))

(defun definition-registry-list (registry &key kind id status)
  "Return descriptors in registration order, optionally filtered by KIND, ID, or STATUS."
  (check-type registry definition-registry)
  (with-lock ((%definition-registry-lock registry))
    (loop for key in (%definition-registry-order registry)
          for descriptor = (gethash key (%definition-registry-descriptors registry))
          when (and descriptor
                    (or (null kind) (eq kind (definition-descriptor-kind descriptor)))
                    (or (null id) (equal id (definition-descriptor-id descriptor)))
                    (or (null status) (eq status (definition-descriptor-status descriptor))))
            collect descriptor)))

(defun definition-registry-ids (registry &key kind)
  "Return unique definition ids in first-registration order, optionally filtered by KIND."
  (check-type registry definition-registry)
  (let ((seen '()))
    (dolist (descriptor (definition-registry-list registry :kind kind)
                             (nreverse seen))
      (let ((id (definition-descriptor-id descriptor)))
        (unless (member id seen :test #'equal)
          (push id seen))))))

(defun definition-registry-versions (registry kind id)
  "Return registered versions for KIND/ID in registration order."
  (check-type registry definition-registry)
  (%check-definition-lookup kind id nil)
  (with-lock ((%definition-registry-lock registry))
    (copy-list (gethash (%definition-history-key kind id)
                        (%definition-registry-versions registry)))))

(defun definition-registry-count (registry &key kind id)
  "Return the number of registered descriptors, optionally filtered by KIND and ID."
  (check-type registry definition-registry)
  (length (definition-registry-list registry :kind kind :id id)))

(defun definition-registry-unregister (registry kind id &key version)
  "Unregister KIND/ID (or only VERSION) and return removed descriptors in registration order."
  (check-type registry definition-registry)
  (%check-definition-lookup kind id version)
  (with-lock ((%definition-registry-lock registry))
    (let ((removed '())
          (remaining '()))
      (dolist (key (%definition-registry-order registry))
        (if (and (eq kind (first key))
                 (equal id (second key))
                 (or (null version) (string= version (third key))))
            (let ((descriptor
                    (gethash key (%definition-registry-descriptors registry))))
              (when descriptor
                (remhash key (%definition-registry-descriptors registry))
                (push descriptor removed)))
            (push key remaining)))
      (setf (%definition-registry-order registry) (nreverse remaining))
      (clrhash (%definition-registry-versions registry))
      (dolist (key (%definition-registry-order registry))
        (let ((history-key (%definition-history-key (first key) (second key))))
          (setf (gethash history-key (%definition-registry-versions registry))
                (append (gethash history-key (%definition-registry-versions registry))
                        (list (third key))))))
      (nreverse removed))))

(defun definition-registry-set-status (registry descriptor new-status)
  "Apply NEW-STATUS to DESCRIPTOR in REGISTRY and return the updated descriptor."
  (check-type registry definition-registry)
  (check-type descriptor definition-descriptor)
  (let ((kind (definition-descriptor-kind descriptor))
        (id (definition-descriptor-id descriptor))
        (version (definition-descriptor-version descriptor)))
    (with-lock ((%definition-registry-lock registry))
      (let* ((key (%definition-key kind id version))
             (existing (gethash key (%definition-registry-descriptors registry))))
        (unless existing
          (error 'unknown-definition
                 :kind kind
                 :id id
                 :version version))
        (let ((updated (definition-descriptor-with-status existing new-status)))
          (setf (gethash key (%definition-registry-descriptors registry)) updated)
          updated)))))

(defun definition-registry-dump (registry)
  "Return portable descriptor data in registration order."
  (check-type registry definition-registry)
  (mapcar #'definition-descriptor-data (definition-registry-list registry)))
