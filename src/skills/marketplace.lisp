(in-package #:ailh-skills)

;;; RFC-0022 local/private marketplace, publisher trust, signing, and revocation

(defparameter +marketplace-trust-levels+
  '(:unverified :integrity-verified :publisher-verified :reviewed
    :organization-approved :revoked)
  "RFC-0022 trust levels, ordered from least to most trusted (with :revoked terminal).")

(defun %trust-level-rank (level)
  (case level
    (:unverified 0)
    (:integrity-verified 1)
    (:publisher-verified 2)
    (:reviewed 3)
    (:organization-approved 4)
    (:revoked 5)
    (otherwise -1)))

(defun %max-trust-level (left right)
  (if (>= (%trust-level-rank left) (%trust-level-rank right)) left right))

(defclass capability-publisher ()
  ((id :initarg :id :reader publisher-id)
   (name :initarg :name :initform nil :reader publisher-name)
   (keys :initarg :keys :initform nil :reader publisher-keys)
   (status :initarg :status :initform :active :reader publisher-status)
   (trust-level :initarg :trust-level :initform :unverified
                :reader publisher-trust-level)
   (metadata :initarg :metadata :initform nil :reader publisher-metadata))
  (:documentation "Marketplace publisher record with trusted signing keys."))

(defun make-capability-publisher (&key id name keys (status :active)
                                      (trust-level :unverified) metadata)
  "Create and validate a CAPABILITY-PUBLISHER."
  (unless (and (stringp id) (plusp (length id)))
    (error 'invalid-skill-package
           :reason "Publisher id must be a non-empty string."))
  (unless (member status '(:active :suspended :compromised :revoked) :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported publisher status ~S." status)))
  (unless (member trust-level +marketplace-trust-levels+ :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported publisher trust level ~S." trust-level)))
  (unless (and (listp keys) (every #'%proper-plist-p keys))
    (error 'invalid-skill-package
           :reason "Publisher keys must be a list of plists."))
  (make-instance 'capability-publisher
                 :id id
                 :name (or name id)
                 :keys (mapcar #'copy-tree keys)
                 :status status
                 :trust-level trust-level
                 :metadata (if metadata (copy-list metadata) nil)))

(defun publisher-key-record (publisher key-id)
  "Return the active key plist for PUBLISHER and KEY-ID, or NIL."
  (check-type publisher capability-publisher)
  (find key-id (publisher-keys publisher)
        :key (lambda (entry) (getf entry :key-id))
        :test (lambda (left right)
                (if (and (stringp left) (stringp right))
                    (string= left right)
                    (equal left right)))))

(defclass marketplace-package-entry ()
  ((package :initarg :package :initform nil :reader marketplace-entry-package)
   (package-id :initarg :package-id :reader marketplace-entry-package-id)
   (version :initarg :version :reader marketplace-entry-version)
   (publisher-id :initarg :publisher-id :initform nil
                 :reader marketplace-entry-publisher-id)
   (trust-level :initarg :trust-level :initform :unverified
                :reader marketplace-entry-trust-level)
   (quality-report :initarg :quality-report :initform nil
                   :reader marketplace-entry-quality-report)
   (revoked-p :initarg :revoked-p :initform nil
              :reader marketplace-entry-revoked-p)
   (revocation-reason :initarg :revocation-reason :initform nil
                      :reader marketplace-entry-revocation-reason)
   (metadata :initarg :metadata :initform nil
             :reader marketplace-entry-metadata))
  (:documentation "Marketplace catalog entry with metadata, trust, and quality evidence."))

(defclass package-quality-report ()
  ((package-id :initarg :package-id :reader quality-report-package-id)
   (version :initarg :version :reader quality-report-version)
   (test-status :initarg :test-status :initform :not-run
                :reader quality-report-test-status)
   (review-status :initarg :review-status :initform :unreviewed
                  :reader quality-report-review-status)
   (score :initarg :score :initform nil :reader quality-report-score)
   (findings :initarg :findings :initform nil :reader quality-report-findings)
   (metadata :initarg :metadata :initform nil :reader quality-report-metadata)))

(defun make-package-quality-report (&key package-id version
                                         (test-status :not-run)
                                         (review-status :unreviewed)
                                         score findings metadata)
  "Create a PACKAGE-QUALITY-REPORT for marketplace quality metadata."
  (unless (and (stringp package-id) (plusp (length package-id)))
    (error 'invalid-skill-package
           :reason "Quality report package id must be a non-empty string."))
  (unless (member test-status '(:not-run :passed :failed :partial) :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported test status ~S." test-status)))
  (unless (member review-status '(:unreviewed :pending :reviewed :rejected)
                  :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported review status ~S." review-status)))
  (unless (or (null score) (and (realp score) (<= 0 score 1)))
    (error 'invalid-skill-package
           :reason "Quality score must be NIL or a real number in [0,1]."))
  (make-instance 'package-quality-report
                 :package-id package-id
                 :version version
                 :test-status test-status
                 :review-status review-status
                 :score score
                 :findings (if findings (copy-tree findings) nil)
                 :metadata (if metadata (copy-list metadata) nil)))

(defclass marketplace-revocation ()
  ((package-id :initarg :package-id :reader marketplace-revocation-package-id)
   (version :initarg :version :initform nil
            :reader marketplace-revocation-version)
   (publisher-id :initarg :publisher-id :initform nil
                 :reader marketplace-revocation-publisher-id)
   (reason :initarg :reason :reader marketplace-revocation-reason)
   (revoked-at :initarg :revoked-at :initform nil
               :reader marketplace-revocation-time)))

(defclass marketplace ()
  ((name :initarg :name :initform "local-marketplace"
         :reader marketplace-name)
   (kind :initarg :kind :initform :local :reader marketplace-kind)
   (packages :initform '() :accessor %marketplace-packages)
   (publishers :initform (make-hash-table :test #'equal)
               :reader %marketplace-publishers)
   (revocations :initform '() :accessor %marketplace-revocations)
   (verifier :initarg :verifier :initform nil
             :reader marketplace-verifier)
   (directory :initarg :directory :initform nil
              :reader marketplace-directory)
   (metadata :initarg :metadata :initform nil
             :reader marketplace-metadata))
  (:documentation "Local or private RFC-0022 package catalog with publisher trust metadata.

This is an optional extension layer over the domain registries; it does not
create a second runtime service registry or execute package contents."))

(defun add-revocation (marketplace revocation)
  "Add REVOCATION metadata to MARKETPLACE and mark matching entries revoked."
  (check-type marketplace marketplace)
  (let ((record
          (if (typep revocation 'marketplace-revocation)
              revocation
              (and (%proper-plist-p revocation)
                   (make-instance 'marketplace-revocation
                                  :package-id (getf revocation :package-id)
                                  :version (getf revocation :version)
                                  :publisher-id (getf revocation :publisher-id)
                                  :reason (or (getf revocation :reason)
                                              "Revoked")
                                  :revoked-at (or (getf revocation :revoked-at)
                                                  (platform-universal-time)))))))
    (unless record
      (error 'invalid-skill-package
             :reason (format nil "Invalid revocation record ~S." revocation)))
    (push record (%marketplace-revocations marketplace))
    (let ((package-id (marketplace-revocation-package-id record))
          (version (marketplace-revocation-version record))
          (reason (marketplace-revocation-reason record)))
      (dolist (entry (%marketplace-packages marketplace))
        (when (and (string= package-id (marketplace-entry-package-id entry))
                   (or (null version)
                       (string= version (marketplace-entry-version entry))))
          (setf (skill-package-revoked-p
                 (marketplace-entry-package entry)) t
                (skill-package-revocation-reason
                 (marketplace-entry-package entry)) reason)
          (setf (slot-value entry 'revoked-p) t
                (slot-value entry 'revocation-reason) reason
                (slot-value entry 'trust-level) :revoked))))
    record))

(defun make-marketplace (&key (name "local-marketplace") (kind :local)
                              packages publishers revocations verifier
                              directory metadata)
  "Create a MARKETPLACE populated with PACKAGES, PUBLISHERS, and REVOCATIONS."
  (unless (member kind '(:local :private) :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported marketplace kind ~S." kind)))
  (unless (or (null verifier) (functionp verifier))
    (error 'invalid-skill-package
           :reason "Marketplace verifier must be a function or NIL."))
  (let ((marketplace (make-instance 'marketplace
                                    :name name :kind kind :verifier verifier
                                    :directory directory
                                    :metadata metadata)))
    (dolist (publisher publishers marketplace)
      (register-publisher marketplace publisher))
    (dolist (package packages marketplace)
      (publish-package marketplace package))
    (dolist (revocation revocations marketplace)
      (add-revocation marketplace revocation))))

(defun register-publisher (marketplace publisher)
  "Register or replace PUBLISHER in MARKETPLACE."
  (check-type marketplace marketplace)
  (check-type publisher capability-publisher)
  (setf (gethash (publisher-id publisher)
                 (%marketplace-publishers marketplace))
        publisher)
  publisher)

(defun find-publisher (marketplace publisher-id)
  "Return publisher PUBLISHER-ID from MARKETPLACE, or NIL."
  (check-type marketplace marketplace)
  (gethash publisher-id (%marketplace-publishers marketplace)))

(defun list-publishers (marketplace)
  (check-type marketplace marketplace)
  (let ((publishers '()))
    (maphash (lambda (id value)
               (declare (ignore id))
               (push value publishers))
             (%marketplace-publishers marketplace))
    (sort publishers #'string< :key #'publisher-id)))

(defun revoke-publisher (marketplace publisher-id &key reason)
  "Mark publisher PUBLISHER-ID as revoked with a reason."
  (check-type marketplace marketplace)
  (let ((publisher (or (find-publisher marketplace publisher-id)
                       (error 'invalid-skill-package
                              :reason (format nil "Unknown publisher ~S." publisher-id)))))
    (unless (and (stringp reason) (plusp (length reason)))
      (error 'invalid-skill-package
             :reason "Publisher revocation requires a non-empty reason."))
    (let ((updated (make-capability-publisher
                    :id (publisher-id publisher)
                    :name (publisher-name publisher)
                    :keys (mapcar #'copy-tree (publisher-keys publisher))
                    :status :revoked
                    :trust-level :revoked
                    :metadata (append (copy-list (publisher-metadata publisher))
                                      (list :revocation-reason reason)))))
      (register-publisher marketplace updated)
      updated)))

(defun marketplace-entries (marketplace)
  "Return all marketplace entries sorted by package id and version."
  (check-type marketplace marketplace)
  (sort (copy-list (%marketplace-packages marketplace))
        (lambda (left right)
          (let ((l (marketplace-entry-package-id left))
                (r (marketplace-entry-package-id right)))
            (if (string= l r)
                (eq (version-compare
                     (marketplace-entry-version left)
                     (marketplace-entry-version right))
                    :less)
                (string< l r))))))

(defun %marketplace-find-entry (marketplace package-id version)
  (find version (%marketplace-packages marketplace)
        :key (lambda (entry)
               (and (string= package-id
                             (marketplace-entry-package-id entry))
                    (marketplace-entry-version entry)))
        :test (lambda (left right)
                (and (stringp left)
                     (stringp right)
                     (string= left right)))))

(defun publish-package (marketplace package &key (trust-level nil)
                                                   quality-report context)
  "Publish PACKAGE into MARKETPLACE with metadata and trust assessment.

A package version is immutable: publishing a different content hash for an
existing package id/version signals INVALID-SKILL-PACKAGE. Publishing does not
install or execute anything."
  (declare (ignore context))
  (check-type marketplace marketplace)
  (check-type package skill-package)
  (verify-skill-package-integrity package)
  (let* ((manifest (skill-package-manifest package))
         (package-id (package-manifest-id manifest))
         (version (package-manifest-version-string manifest))
         (existing (%marketplace-find-entry marketplace package-id version)))
    (when (and existing
               (not (constant-time-string-equal-p
                     (skill-package-content-hash
                      (marketplace-entry-package existing))
                     (skill-package-content-hash package))))
      (error 'invalid-skill-package
             :reason
             (format nil "Package ~S version ~A is immutable and already published."
                     package-id version)))
    (when (skill-package-signature package)
      (verify-package-signature package marketplace))
    (let* ((publisher (find-publisher
                       marketplace
                       (or (skill-package-publisher-id package)
                           (package-manifest-publisher-id manifest))))
           (assessed (%assess-trust-level package publisher quality-report))
           (entry (make-instance 'marketplace-package-entry
                                 :package package
                                 :package-id package-id
                                 :version version
                                 :publisher-id (or (skill-package-publisher-id package)
                                                   (package-manifest-publisher-id manifest))
                                 :trust-level (or trust-level assessed)
                                 :quality-report quality-report
                                 :revoked-p (skill-package-revoked-p package)
                                 :revocation-reason
                                 (skill-package-revocation-reason package))))
      (setf (skill-package-trust-level package)
            (or trust-level assessed))
      (setf (%marketplace-packages marketplace)
            (remove existing (%marketplace-packages marketplace)
                    :test #'eq))
      (setf (%marketplace-packages marketplace)
            (append (%marketplace-packages marketplace) (list entry)))
      entry)))

(defun %assess-trust-level (package publisher quality-report)
  (cond ((or (skill-package-revoked-p package)
             (and publisher
                  (member (publisher-status publisher)
                          '(:compromised :revoked) :test #'eq)))
         :revoked)
        ((and quality-report
              (eq (quality-report-review-status quality-report) :reviewed))
         :reviewed)
        ((and publisher (skill-package-signature package))
         (%max-trust-level :publisher-verified
                           (publisher-trust-level publisher)))
        ((skill-package-integrity-valid-p package) :integrity-verified)
        (t :unverified)))

(defun search-marketplace (marketplace &key query publisher-id trust-levels
                                             package-type max-results
                                             include-revoked context)
  "Search MARKETPLACE entries deterministically without network access."
  (declare (ignore context))
  (check-type marketplace marketplace)
  (let* ((needle (and query (string-upcase query)))
         (matches
           (remove-if-not
            (lambda (entry)
              (and (or (null publisher-id)
                       (equal publisher-id
                              (marketplace-entry-publisher-id entry)))
                   (or (null trust-levels)
                       (member (marketplace-entry-trust-level entry)
                               trust-levels :test #'eq))
                   (or (null package-type)
                       (eq package-type
                           (package-manifest-type
                            (skill-package-manifest
                             (marketplace-entry-package entry)))))
                   (or include-revoked
                       (not (marketplace-entry-revoked-p entry)))
                   (or (null needle)
                       (search needle
                               (string-upcase
                                (marketplace-entry-package-id entry)))
                       (search needle
                               (string-upcase
                                (package-manifest-name
                                 (skill-package-manifest
                                  (marketplace-entry-package entry)))))
                       (search needle
                               (string-upcase
                                (package-manifest-description
                                 (skill-package-manifest
                                  (marketplace-entry-package entry))))))))
            (marketplace-entries marketplace))))
    (if max-results
        (subseq matches 0 (min (length matches) max-results))
        matches)))

(defun %entry-revoked-p (marketplace entry)
  (or (marketplace-entry-revoked-p entry)
      (some (lambda (revocation)
              (and (string= (marketplace-revocation-package-id revocation)
                            (marketplace-entry-package-id entry))
                   (or (null (marketplace-revocation-version revocation))
                       (string= (marketplace-revocation-version revocation)
                                (marketplace-entry-version entry)))))
            (%marketplace-revocations marketplace))))

(defun find-marketplace-package (marketplace package-reference
                                 &key version (context nil context-supplied-p))
  "Find a marketplace entry by package id or reference plist and version constraint."
  (declare (ignore context-supplied-p context))
  (check-type marketplace marketplace)
  (let* ((package-id (cond ((stringp package-reference) package-reference)
                           ((%proper-plist-p package-reference)
                            (or (getf package-reference :package-id)
                                (getf package-reference :id)))
                           (t (error 'invalid-skill-package
                                     :reason
                                     (format nil "Invalid package reference ~S."
                                             package-reference)))))
         (constraint (or version
                         (and (%proper-plist-p package-reference)
                              (or (getf package-reference :version)
                                  (getf package-reference :version-constraint)))))
         (candidates
           (remove-if-not
            (lambda (entry)
              (and (string= package-id
                            (marketplace-entry-package-id entry))
                   (or (null constraint)
                       (version-satisfies-p
                        (marketplace-entry-version entry) constraint))))
            (marketplace-entries marketplace))))
    (when candidates
      (car (last candidates)))))

(defgeneric discover-package (manager package-reference &key version context)
  (:documentation "Discover a package reference and return its marketplace entry or package."))

(defmethod discover-package ((marketplace marketplace) package-reference
                             &key version context)
  (or (find-marketplace-package marketplace package-reference
                                :version version :context context)
      (error 'package-not-found
             :package-id (if (stringp package-reference)
                             package-reference
                             (or (getf package-reference :package-id)
                                 (getf package-reference :id)
                                 "unknown"))
             :version version)))

(defgeneric download-package (manager package-reference &key version context)
  (:documentation "Download a package into the manager without installing it."))

(defmethod download-package ((marketplace marketplace) package-reference
                             &key version context)
  (let ((entry (discover-package marketplace package-reference
                                 :version version :context context)))
    (when (%entry-revoked-p marketplace entry)
      (error 'package-revoked
             :package-id (marketplace-entry-package-id entry)
             :reason (or (marketplace-entry-revocation-reason entry)
                         "Package is revoked in the marketplace.")))
    (let ((package (marketplace-entry-package entry)))
      (verify-skill-package-integrity package)
      package)))

(defgeneric verify-package-signature (package &optional marketplace))
(defmethod verify-package-integrity ((package skill-package) &optional marketplace)
  (declare (ignore marketplace))
  (verify-skill-package-integrity package))

(defun %publisher-key-string (publisher key-id)
  (let ((record (and publisher (publisher-key-record publisher key-id))))
    (and record (getf record :key))))

(defmethod verify-package-signature ((package skill-package) &optional marketplace)
  "Verify PACKAGE signature and bind it to its manifest/content hashes.

HMAC-SHA256 is verified against a publisher trusted key or a marketplace
verifier callback. External/Ed25519 signatures delegate to the injected
verifier and fail closed when no verifier is configured."
  (check-type package skill-package)
  (verify-skill-package-integrity package)
  (let ((signature (skill-package-signature package)))
    (unless signature
      (error 'package-signature-invalid
             :package-id (package-manifest-id
                          (skill-package-manifest package))
             :reason "Package is unsigned."))
    (unless (and (constant-time-string-equal-p
                  (package-signature-content-hash signature)
                  (skill-package-content-hash package))
                 (constant-time-string-equal-p
                  (package-signature-manifest-hash signature)
                  (skill-package-manifest-hash package)))
      (error 'package-signature-invalid
             :package-id (package-manifest-id
                          (skill-package-manifest package))
             :reason "Signature hashes do not bind the package content and manifest."))
    (let* ((publisher-id (or (skill-package-publisher-id package)
                             (package-manifest-publisher-id
                              (skill-package-manifest package))))
           (publisher (and marketplace
                           (find-publisher marketplace publisher-id)))
           (verifier (and marketplace (marketplace-verifier marketplace))))
      (when (and publisher
                 (member (publisher-status publisher)
                         '(:compromised :revoked) :test #'eq))
        (error 'package-signature-invalid
               :package-id (package-manifest-id
                            (skill-package-manifest package))
               :reason
               (format nil "Publisher ~S is ~S." publisher-id
                       (publisher-status publisher))))
      (let ((valid-p
              (case (package-signature-algorithm signature)
                (:hmac-sha256
                 (let* ((key (or (%publisher-key-string
                                  publisher
                                  (package-signature-key-id signature))
                                 (and verifier
                                      (funcall verifier package signature
                                               publisher))))
                        (payload (package-signing-payload
                                  (skill-package-manifest-hash package)
                                  (skill-package-content-hash package))))
                   (or (and key (functionp key)
                            (funcall key payload signature publisher))
                       (and (stringp key)
                            (constant-time-string-equal-p
                             (hmac-sha256-hex key payload)
                             (package-signature-value signature))))))
                ((:ed25519 :external)
                 (and verifier
                      (not (null (funcall verifier package signature
                                          publisher)))))
                (otherwise nil))))
        (unless valid-p
          (error 'package-signature-invalid
                 :package-id (package-manifest-id
                              (skill-package-manifest package))
                 :reason "Signature verification failed or no trusted key/verifier is configured."))
        (setf (skill-package-trust-level package)
              (if publisher
                  (%max-trust-level :publisher-verified
                                    (publisher-trust-level publisher))
                  (%max-trust-level :integrity-verified
                                    (skill-package-trust-level package))))
        t))))

(defun revoke-package (marketplace package-id &key version reason
                                                   publisher-id context)
  "Add a revocation record to MARKETPLACE and mark matching entries revoked."
  (declare (ignore context))
  (check-type marketplace marketplace)
  (unless (and (stringp reason) (plusp (length reason)))
    (error 'invalid-skill-package
           :reason "Package revocation requires a non-empty :REASON."))
  (let ((revocation
          (make-instance 'marketplace-revocation
                         :package-id package-id
                         :version version
                         :publisher-id publisher-id
                         :reason reason
                         :revoked-at (platform-universal-time))))
    (push revocation (%marketplace-revocations marketplace))
    (dolist (entry (%marketplace-packages marketplace))
      (when (and (string= package-id (marketplace-entry-package-id entry))
                 (or (null version)
                     (string= version (marketplace-entry-version entry))))
        (let ((package (marketplace-entry-package entry)))
          (setf (skill-package-revoked-p package) t
                (skill-package-revocation-reason package) reason)
          (setf (slot-value entry 'revoked-p) t
                (slot-value entry 'revocation-reason) reason
                (slot-value entry 'trust-level) :revoked))))
    revocation))

(defun marketplace-package-revoked-p (marketplace package-id &key version)
  "Return true when PACKAGE-ID (or VERSION) is revoked in MARKETPLACE."
  (check-type marketplace marketplace)
  (or (some (lambda (revocation)
              (and (string= package-id
                            (marketplace-revocation-package-id revocation))
                   (or (null (marketplace-revocation-version revocation))
                       (null version)
                       (string= version
                                (marketplace-revocation-version revocation)))))
            (%marketplace-revocations marketplace))
      (let ((entry (find-marketplace-package marketplace package-id
                                            :version version)))
        (and entry (%entry-revoked-p marketplace entry)))))

(defun %package-declares-executable-p (package)
  (let* ((manifest (skill-package-manifest package))
         (security (package-manifest-security manifest)))
    (or (getf security :executable-p)
        (getf security :contains-code-p)
        (some (lambda (entry)
                (let ((path (car entry)))
                  (or (search ".lisp" path :test #'char-equal)
                      (search ".py" path :test #'char-equal)
                      (search ".sh" path :test #'char-equal)
                      (search ".js" path :test #'char-equal)
                      (search ".bin" path :test #'char-equal))))
              (skill-package-files package)))))

(defun assess-package-security (package &key marketplace context)
  "Return security assessment metadata for PACKAGE without executing it.

Executable packages require RFC-0012 isolation at execution time and explicit
approval for installation; assessment never grants permissions."
  (declare (ignore context))
  (check-type package skill-package)
  (let* ((manifest (skill-package-manifest package))
         (security (package-manifest-security manifest))
         (executable-p (%package-declares-executable-p package))
         (signature-p (not (null (skill-package-signature package))))
         (trust-level
           (cond ((or (skill-package-revoked-p package)
                      (and marketplace
                           (marketplace-package-revoked-p
                            marketplace (package-manifest-id manifest)
                            :version (package-manifest-version-string manifest))))
                  :revoked)
                 ((and signature-p
                       (>= (%trust-level-rank
                            (skill-package-trust-level package)) 2))
                  (skill-package-trust-level package))
                 (t (or (skill-package-trust-level package)
                        (if (skill-package-integrity-valid-p package)
                            :integrity-verified :unverified)))))
         (findings '()))
    (unless signature-p (push :unsigned findings))
    (when executable-p
      (push :executable-content findings)
      (push :isolation-required findings))
    (when (getf security :permissions)
      (push :declares-permissions findings))
    (list :package-id (package-manifest-id manifest)
          :version (package-manifest-version-string manifest)
          :integrity-valid-p (skill-package-integrity-valid-p package)
          :signature-present-p signature-p
          :executable-p executable-p
          :isolation-required-p executable-p
          :isolation-level (or (getf security :isolation-level)
                               (and executable-p 2))
          :trust-level trust-level
          :declared-permissions (copy-list (getf security :permissions))
          :risk-level (cond ((eq trust-level :revoked) :critical)
                            (executable-p :high)
                            ((not signature-p) :medium)
                            (t :low))
          :requires-approval-p (or executable-p
                                   (not signature-p)
                                   (< (%trust-level-rank trust-level) 2))
          :findings (nreverse findings))))

(defun load-marketplace-directory (directory &key (kind :local) name verifier)
  "Load a local/private marketplace from immediate package subdirectories.

Optional marketplace.sexp manifest supports :publishers entries and :packages
relative directories. Unsafe paths are rejected; package content is hashed but
never executed."
  (let* ((root (handler-case (uiop:ensure-directory-pathname directory)
                 (error (condition)
                   (error 'invalid-skill-package
                          :reason (format nil "Invalid marketplace directory ~S: ~A"
                                          directory condition)))))
         (manifest-path (probe-file (merge-pathnames "marketplace.sexp" root)))
         (marketplace (make-marketplace :name (or name (namestring root))
                                        :kind kind :verifier verifier
                                        :directory root)))
    (flet ((load-publisher (plist)
             (register-publisher
              marketplace
              (make-capability-publisher
               :id (or (getf plist :id) (getf plist :publisher-id))
               :name (getf plist :name)
               :keys (getf plist :keys)
               :status (or (getf plist :status) :active)
               :trust-level (or (getf plist :trust-level) :unverified)
               :metadata (getf plist :metadata)))))
      (if manifest-path
          (let* ((form (%read-package-manifest-form manifest-path))
                 (publishers (getf form :publishers))
                 (packages (getf form :packages)))
            (dolist (publisher publishers)
              (load-publisher publisher))
            (dolist (entry packages)
              (let* ((relative (if (stringp entry)
                                   entry
                                   (or (getf entry :directory)
                                       (getf entry :path)))))
                (unless (and (stringp relative)
                             (%safe-relative-package-path-p
                              (string-right-trim "/" relative)))
                  (error 'invalid-skill-package
                         :reason (format nil "Unsafe marketplace package path ~S."
                                         relative)))
                (publish-package marketplace
                                 (load-skill-package-directory
                                  (merge-pathnames relative root))))))
          (dolist (subdirectory (sort (uiop:subdirectories root) #'string<
                                      :key #'namestring))
            (when (probe-file (merge-pathnames "package.sexp" subdirectory))
              (publish-package marketplace
                               (load-skill-package-directory subdirectory))))))
    marketplace))
