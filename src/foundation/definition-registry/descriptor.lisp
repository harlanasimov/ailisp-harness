(in-package #:ailh-definition-registry)

;;; Shared status and version rules

(defparameter +definition-default-version+ "0.1.0"
  "Default SemVer-style version for definitions without a native version.")

(defparameter +definition-initial-status+ :draft
  "Default lifecycle status for a new definition descriptor.")

(defparameter +definition-statuses+
  '(:draft :expanded :validated :compiled :registered :active
    :deprecated :disabled :retired
    :expansion-failed :validation-failed :compilation-failed :registration-failed)
  "All lifecycle statuses recognized by the shared definition contract.")

(defparameter +definition-terminal-statuses+ '(:retired)
  "Definition lifecycle statuses that cannot transition further.")

(defparameter +definition-transitions+
  '((:draft :expanded :disabled :retired :expansion-failed)
    (:expanded :validated :draft :disabled :retired :validation-failed)
    (:validated :compiled :disabled :retired :compilation-failed)
    (:compiled :registered :disabled :retired :registration-failed)
    (:registered :active :disabled :retired)
    (:active :deprecated :disabled :retired)
    (:deprecated :disabled :retired)
    (:disabled :active :retired)
    (:retired)
    (:expansion-failed :draft :retired)
    (:validation-failed :draft :retired)
    (:compilation-failed :draft :retired)
    (:registration-failed :compiled :retired))
  "Allowed definition lifecycle status transitions.")

(defun valid-definition-id-p (value)
  "Return true when VALUE is a non-nil symbol or a non-empty string."
  (or (and (symbolp value) value)
      (and (stringp value) (plusp (length value)))))

(defun valid-definition-version-p (value)
  "Return true when VALUE is a three-part numeric version string such as 1.2.0."
  (and (stringp value)
       (plusp (length value))
       (let ((parts '())
             (start 0)
             (length (length value)))
         (loop for index from 0 below length
               when (char= (char value index) #\.)
                 do (push (subseq value start index) parts)
                    (setf start (1+ index)))
         (push (subseq value start) parts)
         (and (= (length parts) 3)
              (every (lambda (part)
                       (and (plusp (length part))
                            (every #'digit-char-p part)))
                     parts)))))

(defun definition-status-p (value)
  "Return true when VALUE is a recognized definition lifecycle status."
  (member value +definition-statuses+ :test #'eq))

(defun definition-terminal-status-p (value)
  "Return true when VALUE is a terminal definition lifecycle status."
  (member value +definition-terminal-statuses+ :test #'eq))

(defun definition-transition-allowed-p (from-status to-status)
  "Return true when a definition may transition FROM-STATUS to TO-STATUS."
  (and (definition-status-p from-status)
       (definition-status-p to-status)
       (or (eq from-status to-status)
           (let ((allowed (cdr (assoc from-status +definition-transitions+
                                      :test #'eq))))
             (member to-status allowed :test #'eq)))))

;;; Safe data and canonicalization helpers

(defun %proper-list-p (value)
  (let ((slow value)
        (fast value))
    (loop
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond
        ((null fast) (return t))
        ((not (consp fast)) (return nil)))
      (setf fast (cdr fast)
            slow (cdr slow))
      (when (eq slow fast)
        (return nil)))))

(defun %proper-plist-p (value)
  (and (%proper-list-p value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (and key (symbolp key)))))

(defun %safe-data-p (value)
  (cond
    ((null value) t)
    ((or (keywordp value) (eq value t)) t)
    ((and (symbolp value) value) t)
    ((stringp value) t)
    ((realp value) t)
    ((consp value)
     (and (%proper-list-p value)
          (every #'%safe-data-p value)))
    (t nil)))

(defun %copy-data (value)
  (cond
    ((stringp value) (copy-seq value))
    ((consp value) (cons (%copy-data (car value)) (%copy-data (cdr value))))
    (t value)))

(defun %invalid-definition (control &rest arguments)
  (error 'invalid-definition-descriptor
         :reason (apply #'format nil control arguments)))

(defun %valid-definition-label-p (value)
  (or (and (keywordp value) value)
      (and (symbolp value) value)
      (and (stringp value) (plusp (length value)))))

(defun %valid-definition-source-p (value)
  (or (null value)
      (and (stringp value) (plusp (length value)))
      (and (symbolp value) value)
      (%proper-plist-p value)))

(defun %validate-metadata (metadata)
  (unless (%proper-plist-p metadata)
    (%invalid-definition "Metadata must be a property list, got ~S." metadata))
  (loop for (key value) on metadata by #'cddr
        do (unless (and key (symbolp key))
             (%invalid-definition "Metadata key ~S must be a non-nil symbol." key))
           (unless (%safe-data-p value)
             (%invalid-definition "Metadata value for ~S must be safe Lisp data, got ~S."
                                  key value)))
  metadata)

(defun %validate-lifecycle (lifecycle status)
  (unless (and (%proper-list-p lifecycle) lifecycle)
    (%invalid-definition "Lifecycle must be a non-empty list of statuses, got ~S."
                         lifecycle))
  (dolist (entry lifecycle)
    (unless (definition-status-p entry)
      (%invalid-definition "Lifecycle entry ~S is not a recognized status." entry)))
  (unless (eq (car (last lifecycle)) status)
    (%invalid-definition "Lifecycle must end with the current status ~S, got ~S."
                         status lifecycle))
  lifecycle)

(defun definition-digest (value)
  "Return a deterministic 64-bit FNV-1a hexadecimal digest for VALUE."
  (let ((*print-readably* t)
        (*print-pretty* nil)
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil)
        (hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for character across (prin1-to-string value)
          do (setf hash (logand mask (logxor hash (char-code character)))
                   hash (logand mask (* hash prime))))
    (format nil "~16,'0X" hash)))

;;; Definition descriptor

(defclass definition-descriptor ()
  ((id :initarg :id
       :reader definition-descriptor-id)
   (kind :initarg :kind
         :reader definition-descriptor-kind)
   (version :initarg :version
            :initform +definition-default-version+
            :reader definition-descriptor-version)
   (schema :initarg :schema
           :reader definition-descriptor-schema)
   (source :initarg :source
           :initform nil
           :accessor %definition-descriptor-source-slot)
   (owner :initarg :owner
          :reader definition-descriptor-owner)
   (status :initarg :status
           :initform +definition-initial-status+
           :reader definition-descriptor-status)
   (lifecycle :initarg :lifecycle
              :initform nil
              :accessor %definition-descriptor-lifecycle-slot)
   (metadata :initarg :metadata
             :initform nil
             :accessor %definition-descriptor-metadata-slot)
   (content :initarg :content
            :initform nil
            :accessor %definition-descriptor-content-slot)
   (content-hash :initarg :content-hash
                 :initform nil
                 :reader definition-descriptor-content-hash))
  (:documentation "Provider-, session-, and control-independent definition descriptor.

The descriptor carries identity (ID, KIND), VERSION, SCHEMA, SOURCE, OWNER,
lifecycle STATUS/LIFECYCLE, portable METADATA, and domain CONTENT used to
compute a stable CONTENT-HASH. Status and lifecycle changes do not alter the
content hash."))

(defun definition-descriptor-p (value)
  "Return true when VALUE is a DEFINITION-DESCRIPTOR."
  (typep value 'definition-descriptor))

(defun definition-descriptor-source (descriptor)
  "Return a copy of DESCRIPTOR's source value."
  (check-type descriptor definition-descriptor)
  (%copy-data (%definition-descriptor-source-slot descriptor)))

(defun definition-descriptor-lifecycle (descriptor)
  "Return a fresh copy of DESCRIPTOR's lifecycle status history."
  (check-type descriptor definition-descriptor)
  (copy-list (%definition-descriptor-lifecycle-slot descriptor)))

(defun definition-descriptor-metadata (descriptor)
  "Return a fresh copy of DESCRIPTOR's metadata plist."
  (check-type descriptor definition-descriptor)
  (%copy-data (%definition-descriptor-metadata-slot descriptor)))

(defun definition-descriptor-content (descriptor)
  "Return a fresh copy of DESCRIPTOR's canonical domain content."
  (check-type descriptor definition-descriptor)
  (%copy-data (%definition-descriptor-content-slot descriptor)))

(defmethod initialize-instance :after ((descriptor definition-descriptor) &key)
  (let ((id (definition-descriptor-id descriptor))
        (kind (definition-descriptor-kind descriptor))
        (version (definition-descriptor-version descriptor))
        (schema (definition-descriptor-schema descriptor))
        (source (%definition-descriptor-source-slot descriptor))
        (owner (definition-descriptor-owner descriptor))
        (status (definition-descriptor-status descriptor))
        (lifecycle (%definition-descriptor-lifecycle-slot descriptor))
        (metadata (%definition-descriptor-metadata-slot descriptor))
        (content (%definition-descriptor-content-slot descriptor))
        (supplied-hash (definition-descriptor-content-hash descriptor)))
    (unless (valid-definition-id-p id)
      (%invalid-definition "Id must be a non-nil symbol or non-empty string, got ~S." id))
    (unless (and (keywordp kind) kind)
      (%invalid-definition "Kind must be a non-nil keyword, got ~S." kind))
    (unless (valid-definition-version-p version)
      (%invalid-definition "Version must be a dotted numeric string, got ~S." version))
    (unless (%valid-definition-label-p schema)
      (%invalid-definition "Schema must be a non-nil symbol, keyword, or non-empty string, got ~S."
                           schema))
    (unless (%valid-definition-source-p source)
      (%invalid-definition "Source must be NIL, a non-empty string, symbol, or plist, got ~S."
                           source))
    (unless (%valid-definition-label-p owner)
      (%invalid-definition "Owner must be a non-nil symbol, keyword, or non-empty string, got ~S."
                           owner))
    (unless (definition-status-p status)
      (%invalid-definition "Status must be a recognized definition status, got ~S." status))
    (%validate-metadata metadata)
    (unless (%safe-data-p content)
      (%invalid-definition "Content must contain only safe Lisp data, got ~S." content))
    (let ((effective-lifecycle (or lifecycle (list status))))
      (%validate-lifecycle effective-lifecycle status)
      (setf (%definition-descriptor-lifecycle-slot descriptor)
            (copy-list effective-lifecycle)))
    (setf (%definition-descriptor-source-slot descriptor) (%copy-data source)
          (%definition-descriptor-metadata-slot descriptor) (%copy-data metadata)
          (%definition-descriptor-content-slot descriptor) (%copy-data content))
    (let ((computed (definition-digest (definition-descriptor-canonical-data descriptor))))
      (when supplied-hash
        (unless (and (stringp supplied-hash) (plusp (length supplied-hash)))
          (%invalid-definition "Content hash must be NIL or a non-empty string, got ~S."
                               supplied-hash))
        (unless (string= supplied-hash computed)
          (%invalid-definition "Content hash ~S does not match canonical content hash ~S."
                               supplied-hash computed)))
      (setf (slot-value descriptor 'content-hash) computed))))

(defun make-definition-descriptor (&key id kind (version +definition-default-version+)
                                        schema source owner
                                        (status +definition-initial-status+)
                                        lifecycle metadata content content-hash)
  "Create and validate a DEFINITION-DESCRIPTOR."
  (make-instance 'definition-descriptor
                 :id id
                 :kind kind
                 :version version
                 :schema schema
                 :source source
                 :owner owner
                 :status status
                 :lifecycle lifecycle
                 :metadata metadata
                 :content content
                 :content-hash content-hash))

(defun definition-descriptor-canonical-data (descriptor)
  "Return the canonical content plist hashed for DESCRIPTOR.

Status, lifecycle history, and the cached hash are excluded so lifecycle
transitions preserve definition identity."
  (check-type descriptor definition-descriptor)
  (list :id (definition-descriptor-id descriptor)
        :kind (definition-descriptor-kind descriptor)
        :version (definition-descriptor-version descriptor)
        :schema (definition-descriptor-schema descriptor)
        :source (definition-descriptor-source descriptor)
        :owner (definition-descriptor-owner descriptor)
        :metadata (definition-descriptor-metadata descriptor)
        :content (definition-descriptor-content descriptor)))

(defun definition-descriptor-data (descriptor)
  "Return a portable plist representation of DESCRIPTOR."
  (check-type descriptor definition-descriptor)
  (append (definition-descriptor-canonical-data descriptor)
          (list :status (definition-descriptor-status descriptor)
                :lifecycle (definition-descriptor-lifecycle descriptor)
                :content-hash (definition-descriptor-content-hash descriptor))))

(defun definition-descriptor-from-data (data)
  "Reconstruct and validate a DEFINITION-DESCRIPTOR from portable plist DATA."
  (unless (%proper-plist-p data)
    (%invalid-definition "Definition descriptor data must be a property list, got ~S." data))
  (make-definition-descriptor
   :id (getf data :id)
   :kind (getf data :kind)
   :version (or (getf data :version) +definition-default-version+)
   :schema (getf data :schema)
   :source (getf data :source)
   :owner (getf data :owner)
   :status (or (getf data :status) +definition-initial-status+)
   :lifecycle (getf data :lifecycle)
   :metadata (getf data :metadata)
   :content (getf data :content)
   :content-hash (getf data :content-hash)))

(defun definition-descriptor-valid-p (descriptor)
  "Return true when DESCRIPTOR has a valid identity and matching content hash."
  (and (typep descriptor 'definition-descriptor)
       (valid-definition-id-p (definition-descriptor-id descriptor))
       (and (keywordp (definition-descriptor-kind descriptor))
            (definition-descriptor-kind descriptor))
       (valid-definition-version-p (definition-descriptor-version descriptor))
       (definition-status-p (definition-descriptor-status descriptor))
       (string= (definition-descriptor-content-hash descriptor)
                (definition-digest
                 (definition-descriptor-canonical-data descriptor)))))

(defun definition-descriptor-with-status (descriptor new-status)
  "Return DESCRIPTOR with NEW-STATUS applied if the lifecycle transition is valid."
  (check-type descriptor definition-descriptor)
  (unless (definition-status-p new-status)
    (%invalid-definition "New status must be a recognized definition status, got ~S."
                         new-status))
  (let ((current (definition-descriptor-status descriptor)))
    (when (eq current new-status)
      (return-from definition-descriptor-with-status descriptor))
    (unless (definition-transition-allowed-p current new-status)
      (error 'invalid-definition-transition
             :kind (definition-descriptor-kind descriptor)
             :id (definition-descriptor-id descriptor)
             :version (definition-descriptor-version descriptor)
             :from current
             :to new-status))
    (make-definition-descriptor
     :id (definition-descriptor-id descriptor)
     :kind (definition-descriptor-kind descriptor)
     :version (definition-descriptor-version descriptor)
     :schema (definition-descriptor-schema descriptor)
     :source (definition-descriptor-source descriptor)
     :owner (definition-descriptor-owner descriptor)
     :status new-status
     :lifecycle (append (definition-descriptor-lifecycle descriptor)
                        (list new-status))
     :metadata (definition-descriptor-metadata descriptor)
     :content (definition-descriptor-content descriptor)
     :content-hash (definition-descriptor-content-hash descriptor))))

;;; Domain definition adaptation protocol

(defgeneric definition-descriptor-of (definition)
  (:documentation "Return the shared DEFINITION-DESCRIPTOR for DEFINITION.

Domains specialize this generic function on their concrete definition classes;
the descriptor carries shared identity, version, schema, source, owner,
status, lifecycle, and canonical content without making the foundation package
depend on domain implementations."))

(defmethod definition-descriptor-of ((definition definition-descriptor))
  definition)

(defmethod definition-descriptor-of ((definition t))
  (error 'invalid-definition-descriptor
         :reason (format nil "No definition descriptor adapter is registered for ~S."
                         definition)))
