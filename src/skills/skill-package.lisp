(in-package #:ailh-skills)

;;; RFC-0022 skill/tool package model, manifest, integrity, and local loading

(defparameter +skill-package-manifest-version+ 1)
(defparameter +skill-package-max-files+ 256)
(defparameter +skill-package-max-file-bytes+ 262144)
(defparameter +skill-package-max-total-bytes+ 2097152)

(defun %safe-package-id-p (value)
  (and (stringp value)
       (plusp (length value))
       (<= (length value) 256)
       (every (lambda (character)
                (or (alphanumericp character)
                    (member character '(#\. #\- #\_ #\/) :test #'char=)))
              value)
       (not (member value '("." "..") :test #'string=))
       (not (search ".." value))
       (not (member (char value 0) '(#\/ #\.) :test #'char=))))

(defun %safe-relative-package-path-p (path)
  (and (stringp path)
       (plusp (length path))
       (<= (length path) 1024)
       (not (member (char path 0) '(#\/ #\\) :test #'char=))
       (not (find #\\ path))
       (not (find #\Null path))
       (let ((parts (uiop:split-string path :separator "/")))
         (and parts
              (every (lambda (part)
                       (and (plusp (length part))
                            (not (string= part "."))
                            (not (string= part ".."))))
                     parts)))))

(defun %normalize-package-relative-path (path)
  (unless (%safe-relative-package-path-p path)
    (error 'invalid-skill-package
           :reason (format nil "Package path must be a safe relative path, got ~S."
                           path)))
  path)

(defclass skill-package-manifest ()
  ((manifest-version :initarg :manifest-version
                     :initform 1
                     :reader package-manifest-version)
   (package-id :initarg :package-id :reader package-manifest-id)
   (name :initarg :name :reader package-manifest-name)
   (version :initarg :version :initform "1.0.0"
            :reader package-manifest-version-string)
   (description :initarg :description :initform ""
                :reader package-manifest-description)
   (package-type :initarg :package-type :initform :skill-package
                 :reader package-manifest-type)
   (publisher-id :initarg :publisher-id :initform nil
                 :reader package-manifest-publisher-id)
   (publisher-name :initarg :publisher-name :initform nil
                   :reader package-manifest-publisher-name)
   (license :initarg :license :initform nil
            :reader package-manifest-license)
   (skills :initarg :skills :initform nil :reader package-manifest-skills)
   (tools :initarg :tools :initform nil :reader package-manifest-tools)
   (workflows :initarg :workflows :initform nil
              :reader package-manifest-workflows)
   (contents :initarg :contents :initform nil :reader package-manifest-contents)
   (dependencies :initarg :dependencies :initform nil
                 :reader package-manifest-dependencies)
   (compatibility :initarg :compatibility :initform nil
                  :reader package-manifest-compatibility)
   (security :initarg :security :initform nil :reader package-manifest-security)
   (tests :initarg :tests :initform nil :reader package-manifest-tests)
   (metadata :initarg :metadata :initform nil
             :reader package-manifest-metadata))
  (:documentation "Manifest for a distributable skill/tool package.

The manifest is declarative and never includes executable loading side effects."))

(defun make-skill-package-manifest
    (&key (manifest-version 1) package-id (name nil name-supplied-p)
          (version "1.0.0") (description "") (package-type :skill-package)
          publisher-id publisher-name license skills tools workflows contents
          dependencies compatibility security tests metadata)
  "Create and validate a SKILL-PACKAGE-MANIFEST."
  (unless (and (integerp manifest-version) (plusp manifest-version))
    (error 'invalid-skill-package
           :reason "Manifest version must be a positive integer."))
  (unless (%safe-package-id-p package-id)
    (error 'invalid-skill-package
           :reason (format nil "Invalid package id ~S." package-id)))
  (handler-case (%parse-version version)
    (skill-error (condition)
      (error 'invalid-skill-package
             :reason (format nil "Invalid package version: ~A" condition))))
  (unless (member package-type '(:skill-package :tool-package
                                 :capability-bundle :hybrid) :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported package type ~S." package-type)))
  (let ((effective-name (if name-supplied-p name package-id)))
    (unless (and (stringp effective-name) (plusp (length effective-name)))
      (error 'invalid-skill-package
             :reason "Package name must be a non-empty string."))
    (make-instance 'skill-package-manifest
                   :manifest-version manifest-version
                   :package-id package-id
                   :name effective-name
                   :version version
                   :description (or description "")
                   :package-type package-type
                   :publisher-id publisher-id
                   :publisher-name publisher-name
                   :license license
                   :skills (%validate-optional-symbol-list skills "Package skills")
                   :tools (%validate-optional-symbol-list tools "Package tools")
                   :workflows
                   (%validate-optional-symbol-list workflows "Package workflows")
                   :contents (mapcar (lambda (entry)
                                       (if (stringp entry)
                                           entry
                                           (copy-tree entry)))
                                     contents)
                   :dependencies (if dependencies (copy-tree dependencies) nil)
                   :compatibility (if compatibility (copy-tree compatibility) nil)
                   :security (if security (copy-tree security) nil)
                   :tests (if tests (copy-tree tests) nil)
                   :metadata (%validate-optional-plist metadata
                                                      "Package manifest metadata"))))

(defun package-manifest-data (manifest)
  "Return normalized plist data for MANIFEST."
  (check-type manifest skill-package-manifest)
  (list :manifest-version (package-manifest-version manifest)
        :package-id (package-manifest-id manifest)
        :name (package-manifest-name manifest)
        :version (package-manifest-version-string manifest)
        :description (package-manifest-description manifest)
        :package-type (package-manifest-type manifest)
        :publisher-id (package-manifest-publisher-id manifest)
        :publisher-name (package-manifest-publisher-name manifest)
        :license (package-manifest-license manifest)
        :skills (copy-list (package-manifest-skills manifest))
        :tools (copy-list (package-manifest-tools manifest))
        :workflows (copy-list (package-manifest-workflows manifest))
        :contents (copy-tree (package-manifest-contents manifest))
        :dependencies (copy-tree (package-manifest-dependencies manifest))
        :compatibility (copy-tree (package-manifest-compatibility manifest))
        :security (copy-tree (package-manifest-security manifest))
        :tests (copy-tree (package-manifest-tests manifest))
        :metadata (copy-list (package-manifest-metadata manifest))))

(defun package-manifest-from-data (data)
  (unless (%proper-plist-p data)
    (error 'invalid-skill-package
           :reason "Package manifest data must be a property list."))
  (make-skill-package-manifest
   :manifest-version (or (getf data :manifest-version) 1)
   :package-id (or (getf data :package-id) (getf data :id))
   :name (getf data :name)
   :version (or (getf data :version) "1.0.0")
   :description (or (getf data :description) "")
   :package-type (or (getf data :package-type) :skill-package)
   :publisher-id (or (getf data :publisher-id) (getf data :publisher))
   :publisher-name (getf data :publisher-name)
   :license (getf data :license)
   :skills (getf data :skills)
   :tools (getf data :tools)
   :workflows (getf data :workflows)
   :contents (getf data :contents)
   :dependencies (getf data :dependencies)
   :compatibility (getf data :compatibility)
   :security (getf data :security)
   :tests (getf data :tests)
   :metadata (getf data :metadata)))

(defun package-manifest-hash (manifest)
  "Return the deterministic SHA-256 hash of MANIFEST data."
  (sha256-hex (package-manifest-data manifest)))

(defclass skill-package-signature ()
  ((algorithm :initarg :algorithm :initform :hmac-sha256
              :reader package-signature-algorithm)
   (key-id :initarg :key-id :initform nil :reader package-signature-key-id)
   (signature :initarg :signature :reader package-signature-value)
   (content-hash :initarg :content-hash :reader package-signature-content-hash)
   (manifest-hash :initarg :manifest-hash :reader package-signature-manifest-hash)
   (signed-at :initarg :signed-at :initform nil
              :reader package-signature-signed-at)
   (metadata :initarg :metadata :initform nil
             :reader package-signature-metadata))
  (:documentation "Detached package signature binding manifest and content hashes."))

(defun make-skill-package-signature
    (&key (algorithm :hmac-sha256) key-id signature content-hash manifest-hash
          signed-at metadata)
  "Create and validate a SKILL-PACKAGE-SIGNATURE."
  (unless (member algorithm '(:hmac-sha256 :ed25519 :external) :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported signature algorithm ~S." algorithm)))
  (unless (and (stringp signature) (plusp (length signature)))
    (error 'invalid-skill-package
           :reason "Signature value must be a non-empty string."))
  (unless (and (stringp content-hash) (plusp (length content-hash)))
    (error 'invalid-skill-package
           :reason "Signature content hash must be a non-empty string."))
  (make-instance 'skill-package-signature
                 :algorithm algorithm
                 :key-id key-id
                 :signature signature
                 :content-hash content-hash
                 :manifest-hash manifest-hash
                 :signed-at signed-at
                 :metadata (if metadata (copy-list metadata) nil)))

(defun package-signature-data (signature)
  (check-type signature skill-package-signature)
  (list :algorithm (package-signature-algorithm signature)
        :key-id (package-signature-key-id signature)
        :signature (package-signature-value signature)
        :content-hash (package-signature-content-hash signature)
        :manifest-hash (package-signature-manifest-hash signature)
        :signed-at (package-signature-signed-at signature)
        :metadata (copy-list (package-signature-metadata signature))))

(defun package-signature-from-data (data)
  (unless (%proper-plist-p data)
    (error 'invalid-skill-package
           :reason "Signature data must be a property list."))
  (make-skill-package-signature
   :algorithm (or (getf data :algorithm) :hmac-sha256)
   :key-id (getf data :key-id)
   :signature (getf data :signature)
   :content-hash (getf data :content-hash)
   :manifest-hash (getf data :manifest-hash)
   :signed-at (getf data :signed-at)
   :metadata (getf data :metadata)))

(defun package-signing-payload (manifest-hash content-hash)
  "Return the canonical payload bound by package signatures."
  (format nil "manifest:~A~%content:~A" manifest-hash content-hash))

(defclass skill-package ()
  ((manifest :initarg :manifest :reader skill-package-manifest)
   (files :initarg :files :initform nil :reader skill-package-files)
   (content-hash :initarg :content-hash :initform nil
                 :reader %skill-package-content-hash-slot)
   (manifest-hash :initarg :manifest-hash :initform nil
                  :reader %skill-package-manifest-hash-slot)
   (signature :initarg :signature :initform nil
              :accessor skill-package-signature)
   (publisher-id :initarg :publisher-id :initform nil
                 :reader skill-package-publisher-id)
   (trust-level :initarg :trust-level :initform :unverified
                :accessor skill-package-trust-level)
   (revoked-p :initarg :revoked-p :initform nil
              :accessor skill-package-revoked-p)
   (revocation-reason :initarg :revocation-reason :initform nil
                      :accessor skill-package-revocation-reason)
   (artifact-reference :initarg :artifact-reference :initform nil
                       :accessor skill-package-artifact-reference)
   (source :initarg :source :initform nil :reader skill-package-source)
   (metadata :initarg :metadata :initform nil
             :reader skill-package-metadata))
  (:documentation "In-memory representation of a skill/tool package and its files."))

(defun %package-content-hash (manifest manifest-hash files)
  (let ((normalized-files
          (sort (mapcar (lambda (entry)
                          (let ((path (if (consp entry)
                                          (car entry)
                                          (getf entry :path)))
                                (content (if (consp entry)
                                             (cdr entry)
                                             (getf entry :content))))
                            (list :path (%normalize-package-relative-path path)
                                  :content (or content ""))))
                        files)
                #'string< :key (lambda (entry) (getf entry :path)))))
    (sha256-hex
     (list :package-id (package-manifest-id manifest)
           :version (package-manifest-version-string manifest)
           :manifest-hash manifest-hash
           :files normalized-files))))

(defun %normalize-package-files (files)
  (mapcar (lambda (entry)
            (cond ((consp entry)
                   (cons (%normalize-package-relative-path (car entry))
                         (or (cdr entry) "")))
                  ((%proper-plist-p entry)
                   (cons (%normalize-package-relative-path (getf entry :path))
                         (or (getf entry :content) "")))
                  (t (error 'invalid-skill-package
                            :reason (format nil "Invalid package file entry ~S."
                                            entry)))))
          files))

(defun make-skill-package (&key manifest files content-hash manifest-hash
                                signature publisher-id (trust-level :unverified)
                                revoked-p revocation-reason artifact-reference
                                source metadata)
  "Create and validate a SKILL-PACKAGE."
  (check-type manifest skill-package-manifest)
  (unless (member trust-level
                  '(:unverified :integrity-verified :publisher-verified
                    :reviewed :organization-approved :revoked)
                  :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported trust level ~S." trust-level)))
  (let* ((normalized-files (%normalize-package-files files))
         (effective-manifest-hash (or manifest-hash
                                      (package-manifest-hash manifest)))
         (effective-content-hash
           (or content-hash
               (%package-content-hash manifest effective-manifest-hash
                                      normalized-files))))
    (make-instance 'skill-package
                   :manifest manifest
                   :files normalized-files
                   :content-hash effective-content-hash
                   :manifest-hash effective-manifest-hash
                   :signature signature
                   :publisher-id (or publisher-id
                                     (package-manifest-publisher-id manifest))
                   :trust-level trust-level
                   :revoked-p (not (null revoked-p))
                   :revocation-reason revocation-reason
                   :artifact-reference artifact-reference
                   :source source
                   :metadata (if metadata (copy-list metadata) nil))))

(defun skill-package-content-hash (package)
  (check-type package skill-package)
  (%skill-package-content-hash-slot package))

(defun skill-package-manifest-hash (package)
  (check-type package skill-package)
  (%skill-package-manifest-hash-slot package))

(defun skill-package-file (package path)
  "Return package file content for safe relative PATH, or NIL."
  (check-type package skill-package)
  (%normalize-package-relative-path path)
  (let ((entry (assoc path (skill-package-files package) :test #'string=)))
    (and entry (cdr entry))))

(defun skill-package-expected-content-hash (package)
  "Recompute PACKAGE content hash from its current manifest and files."
  (check-type package skill-package)
  (let ((manifest-hash (package-manifest-hash
                        (skill-package-manifest package))))
    (unless (string= manifest-hash
                     (skill-package-manifest-hash package))
      (return-from skill-package-expected-content-hash nil))
    (%package-content-hash (skill-package-manifest package)
                           manifest-hash (skill-package-files package))))

(defun skill-package-integrity-valid-p (package)
  "Return true when PACKAGE manifest and files match its recorded hashes."
  (check-type package skill-package)
  (let ((expected (skill-package-expected-content-hash package)))
    (and expected
         (constant-time-string-equal-p
          expected (skill-package-content-hash package)))))

(defun verify-skill-package-integrity (package)
  "Verify PACKAGE hashes, signaling PACKAGE-INTEGRITY-FAILED on mismatch."
  (check-type package skill-package)
  (unless (skill-package-integrity-valid-p package)
    (error 'package-integrity-failed
           :package-id (package-manifest-id (skill-package-manifest package))
           :reason "Package manifest/content hash does not match recorded hash."))
  package)

(defun sign-skill-package (package key &key (algorithm :hmac-sha256)
                                            key-id (signed-at nil))
  "Return a copy of PACKAGE with a detached signature produced by KEY.

HMAC-SHA256 binds the manifest and content hashes. External signers may supply
:ALGORITHM :EXTERNAL with a signature computed outside this function."
  (check-type package skill-package)
  (verify-skill-package-integrity package)
  (let* ((payload (package-signing-payload
                   (skill-package-manifest-hash package)
                   (skill-package-content-hash package)))
         (signature (ecase algorithm
                      (:hmac-sha256 (hmac-sha256-hex key payload))
                      ((:ed25519 :external)
                       (error 'invalid-skill-package
                              :reason
                              "External signature algorithms require a caller-supplied signature.")))))
    (make-skill-package
     :manifest (skill-package-manifest package)
     :files (skill-package-files package)
     :manifest-hash (skill-package-manifest-hash package)
     :content-hash (skill-package-content-hash package)
     :signature (make-skill-package-signature
                 :algorithm algorithm :key-id key-id :signature signature
                 :content-hash (skill-package-content-hash package)
                 :manifest-hash (skill-package-manifest-hash package)
                 :signed-at (or signed-at (platform-universal-time)))
     :publisher-id (skill-package-publisher-id package)
     :trust-level (skill-package-trust-level package)
     :revoked-p (skill-package-revoked-p package)
     :revocation-reason (skill-package-revocation-reason package)
     :artifact-reference (skill-package-artifact-reference package)
     :source (skill-package-source package)
     :metadata (skill-package-metadata package))))

(defun skill-package-data (package)
  "Return normalized plist data for PACKAGE."
  (check-type package skill-package)
  (list :manifest (package-manifest-data (skill-package-manifest package))
        :files (mapcar (lambda (entry)
                         (list :path (car entry) :content (cdr entry)))
                       (skill-package-files package))
        :content-hash (skill-package-content-hash package)
        :manifest-hash (skill-package-manifest-hash package)
        :signature (and (skill-package-signature package)
                        (package-signature-data
                         (skill-package-signature package)))
        :publisher-id (skill-package-publisher-id package)
        :trust-level (skill-package-trust-level package)
        :revoked-p (skill-package-revoked-p package)
        :revocation-reason (skill-package-revocation-reason package)
        :artifact-reference (skill-package-artifact-reference package)
        :source (skill-package-source package)
        :metadata (copy-list (skill-package-metadata package))))

(defun skill-package-from-data (data)
  (unless (%proper-plist-p data)
    (error 'invalid-skill-package
           :reason "Package data must be a property list."))
  (let ((signature-data (getf data :signature)))
    (make-skill-package
     :manifest (package-manifest-from-data (getf data :manifest))
     :files (mapcar (lambda (entry)
                      (cons (getf entry :path) (getf entry :content)))
                    (getf data :files))
     :content-hash (getf data :content-hash)
     :manifest-hash (getf data :manifest-hash)
     :signature (and signature-data
                     (package-signature-from-data signature-data))
     :publisher-id (getf data :publisher-id)
     :trust-level (or (getf data :trust-level) :unverified)
     :revoked-p (getf data :revoked-p)
     :revocation-reason (getf data :revocation-reason)
     :artifact-reference (getf data :artifact-reference)
     :source (getf data :source)
     :metadata (getf data :metadata))))

(defun %read-package-manifest-form (pathname)
  (handler-case
      (with-open-file (stream pathname :direction :input :external-format :utf-8)
        (when (> (file-length stream) 1048576)
          (error 'invalid-skill-package
                 :reason "Package manifest exceeds the 1 MiB safety limit."))
        (let ((*read-eval* nil)
              (*package* (find-package '#:ailh-skills))
              (*readtable* (copy-readtable nil))
              (eof (gensym "EOF")))
          (let ((form (read stream nil eof)))
            (when (eq form eof)
              (error 'invalid-skill-package
                     :reason "Package manifest is empty."))
            (unless (eq (read stream nil eof) eof)
              (error 'invalid-skill-package
                     :reason "Package manifest contains trailing data."))
            form)))
    (invalid-skill-package (condition) (error condition))
    (file-error (condition)
      (error 'invalid-skill-package
             :reason (format nil "Could not read package manifest ~A: ~A"
                             pathname condition)))))

(defun %read-package-file-bounded (pathname max-bytes)
  (handler-case
      (with-open-file (stream pathname :direction :input :external-format :utf-8)
        (let ((length (file-length stream)))
          (when (> length max-bytes)
            (error 'invalid-skill-package
                   :reason (format nil "Package file ~A exceeds size limit."
                                   pathname))))
        (let ((content (make-string-output-stream)))
          (loop for line = (read-line stream nil nil)
                while line
                do (write-line line content))
          (get-output-stream-string content)))
    (invalid-skill-package (condition) (error condition))
    (file-error (condition)
      (error 'invalid-skill-package
             :reason (format nil "Could not read package file ~A: ~A"
                             pathname condition)))))

(defun %package-content-entries (manifest)
  (if (package-manifest-contents manifest)
      (mapcar (lambda (entry)
                (cond ((stringp entry) entry)
                      ((%proper-plist-p entry) (or (getf entry :path)
                                                   (getf entry :file)))
                      (t (error 'invalid-skill-package
                                :reason
                                (format nil "Invalid manifest content entry ~S."
                                        entry)))))
              (package-manifest-contents manifest))
      (append
       (mapcar (lambda (skill)
                 (format nil "skills/~A/skill.sexp"
                         (string-downcase (symbol-name skill))))
               (package-manifest-skills manifest))
       (mapcar (lambda (tool)
                 (format nil "tools/~A.sexp"
                         (string-downcase (symbol-name tool))))
               (package-manifest-tools manifest)))))

(defun %ensure-path-under-root (root pathname)
  (let* ((root-truename (uiop:ensure-directory-pathname
                         (handler-case (truename root)
                           (file-error (condition)
                             (error 'invalid-skill-package
                                    :reason (format nil "~A" condition))))))
         (target (handler-case (truename pathname)
                   (file-error (condition)
                     (error 'invalid-skill-package
                            :reason (format nil "Could not resolve package file ~A: ~A"
                                            pathname condition)))))
         (root-string (namestring root-truename))
         (target-string (namestring target)))
    (unless (and (>= (length target-string) (length root-string))
                 (string= root-string target-string
                          :end1 (length root-string)
                          :end2 (length root-string)))
      (error 'invalid-skill-package
             :reason (format nil "Package file escapes package root: ~S."
                             target-string)))
    target))

(defun %package-format-field (form key default)
  (if (%proper-plist-p form)
      (getf form key default)
      default))

(defun load-skill-package-directory (directory)
  "Load and validate a local skill package from DIRECTORY.

Reads package.sexp or manifest.sexp with *READ-EVAL* disabled and rejects path
traversal, symlink escapes, oversized files, and missing declared content."
  (let* ((root (handler-case (uiop:ensure-directory-pathname directory)
                 (error (condition)
                   (error 'invalid-skill-package
                          :reason (format nil "Invalid package directory ~S: ~A"
                                          directory condition)))))
         (manifest-path (or (probe-file (merge-pathnames "package.sexp" root))
                            (probe-file (merge-pathnames "manifest.sexp" root))
                            (error 'invalid-skill-package
                                   :reason (format nil "No package manifest in ~A."
                                                   root))))
         (form (%read-package-manifest-form manifest-path)))
    (unless (%proper-plist-p form)
      (error 'invalid-skill-package
             :reason "Package manifest form must be a property list."))
    (let* ((package-id (or (getf form :package-id) (getf form :id)))
           (manifest
             (apply #'make-skill-package-manifest
              (append
               (list :manifest-version (or (getf form :manifest-version) 1)
                     :package-id package-id
                     :version (or (getf form :version) "1.0.0")
              :description (or (getf form :description) "")
              :package-type (or (getf form :package-type) :skill-package)
              :publisher-id (or (getf form :publisher-id) (getf form :publisher))
              :publisher-name (getf form :publisher-name)
              :license (getf form :license)
              :skills (getf form :skills)
              :tools (getf form :tools)
              :workflows (getf form :workflows)
              :contents (getf form :contents)
              :dependencies (getf form :dependencies)
              :compatibility (getf form :compatibility)
              :security (getf form :security)
              :tests (getf form :tests)
              :metadata (getf form :metadata))
               (when (getf form :name)
                 (list :name (getf form :name))))))
           (entries (%package-content-entries manifest)))
      (when (> (length entries) +skill-package-max-files+)
        (error 'invalid-skill-package
               :reason "Package contains too many files."))
      (let ((files '())
            (total-bytes 0))
        (dolist (relative-path entries)
          (%normalize-package-relative-path relative-path)
          (let* ((path (merge-pathnames relative-path root))
                 (safe-path (%ensure-path-under-root root path))
                 (content (%read-package-file-bounded
                           safe-path +skill-package-max-file-bytes+)))
            (incf total-bytes (length content))
            (when (> total-bytes +skill-package-max-total-bytes+)
              (error 'invalid-skill-package
                     :reason "Package contents exceed total size limit."))
            (push (cons relative-path content) files)))
        (make-skill-package
         :manifest manifest
         :files (nreverse files)
         :publisher-id (package-manifest-publisher-id manifest)
         :trust-level :unverified
         :source :local-directory
         :metadata (list :directory (namestring root)
                         :manifest-path (namestring manifest-path)))))))

(defclass package-dependency-lock ()
  ((entries :initarg :entries :initform nil :reader package-dependency-lock-entries)
   (lock-hash :initarg :lock-hash :initform nil :reader package-dependency-lock-hash)
   (root-package-id :initarg :root-package-id :initform nil
                    :reader package-dependency-lock-root-id)
   (root-version :initarg :root-version :initform nil
                 :reader package-dependency-lock-root-version)
   (created-at :initarg :created-at :initform nil
               :reader package-dependency-lock-created-at)
   (metadata :initarg :metadata :initform nil
             :reader package-dependency-lock-metadata))
  (:documentation "Immutable lock of resolved package dependencies."))

(defun make-package-dependency-lock
    (&key entries lock-hash root-package-id root-version created-at metadata)
  "Create a PACKAGE-DEPENDENCY-LOCK."
  (let ((normalized (mapcar (lambda (entry)
                              (if (%proper-plist-p entry)
                                  (copy-tree entry)
                                  (error 'invalid-skill-package
                                         :reason
                                         (format nil "Invalid dependency lock entry ~S."
                                                 entry))))
                            entries)))
    (make-instance 'package-dependency-lock
                   :entries normalized
                   :lock-hash (or lock-hash
                                  (sha256-hex
                                   (list :root-package-id root-package-id
                                         :root-version root-version
                                         :entries normalized)))
                   :root-package-id root-package-id
                   :root-version root-version
                   :created-at created-at
                   :metadata (if metadata (copy-list metadata) nil))))

(defun package-dependency-lock-data (lock)
  (check-type lock package-dependency-lock)
  (list :entries (copy-tree (package-dependency-lock-entries lock))
        :lock-hash (package-dependency-lock-hash lock)
        :root-package-id (package-dependency-lock-root-id lock)
        :root-version (package-dependency-lock-root-version lock)
        :created-at (package-dependency-lock-created-at lock)
        :metadata (copy-list (package-dependency-lock-metadata lock))))

(defun package-dependency-lock-from-data (data)
  (unless (%proper-plist-p data)
    (error 'invalid-skill-package
           :reason "Package dependency lock data must be a property list."))
  (make-package-dependency-lock
   :entries (getf data :entries)
   :lock-hash (getf data :lock-hash)
   :root-package-id (getf data :root-package-id)
   :root-version (getf data :root-version)
   :created-at (getf data :created-at)
   :metadata (getf data :metadata)))

(defun package-manifest-dependency-entries (manifest)
  "Return normalized dependency declarations for MANIFEST."
  (let ((dependencies (package-manifest-dependencies manifest))
        (result '()))
    (labels ((add-entry (entry)
               (cond ((symbolp entry)
                      (push (list :kind :package :package-id
                                  (string-downcase (symbol-name entry))
                                  :version-constraint nil) result))
                     ((and (consp entry)
                           (or (stringp (first entry))
                               (symbolp (first entry))))
                      (push (list :kind :package :package-id
                                  (string-downcase
                                   (if (stringp (first entry))
                                       (first entry)
                                       (symbol-name (first entry))))
                                  :version-constraint (second entry))
                            result))
                     ((%proper-plist-p entry)
                      (push (list :kind (or (getf entry :kind) :package)
                                  :package-id
                                  (or (getf entry :package-id)
                                      (getf entry :id)
                                      (let ((name (getf entry :name)))
                                        (and name
                                             (if (stringp name)
                                                 name
                                                 (string-downcase
                                                  (symbol-name name))))))
                                  :version-constraint
                                  (or (getf entry :version-constraint)
                                      (getf entry :version)))
                            result))
                     (t (error 'invalid-skill-package
                               :reason
                               (format nil "Invalid dependency declaration ~S."
                                       entry))))))
      (flet ((add-group (value)
               (cond ((null value) nil)
                     ((or (stringp (first value))
                          (and (consp (first value))
                               (or (stringp (first (first value)))
                                   (symbolp (first (first value))))))
                      (if (and (listp (first value))
                               (or (stringp (first (first value)))
                                   (symbolp (first (first value)))))
                          ;; A list of dependency entries.
                          (dolist (entry value) (add-entry entry))
                          ;; A single (id constraint) entry.
                          (add-entry value)))
                     ((listp value)
                      (dolist (entry value) (add-entry entry)))
                     (t (add-entry value)))))
        (cond ((null dependencies) nil)
              ((%proper-plist-p dependencies)
               (loop for (key value) on dependencies by #'cddr
                     do (case key
                          ((:plugins :skills :tools :capabilities)
                           (add-group value))
                          (otherwise
                           (add-entry (list :package-id
                                           (string-downcase
                                            (symbol-name key))
                                           :version value))))))
              ((listp dependencies)
               (dolist (entry dependencies) (add-entry entry)))
              (t (error 'invalid-skill-package
                        :reason "Package dependencies must be a list or plist.")))))
    (nreverse result)))

(defclass package-installation ()
  ((id :initarg :id :reader installation-id)
   (package-id :initarg :package-id :reader installation-package-id)
   (version :initarg :version :reader installation-version)
   (content-hash :initarg :content-hash :reader installation-content-hash)
   (status :initarg :status :initform :downloaded
           :accessor installation-status)
   (dependency-lock :initarg :dependency-lock :initform nil
                    :reader installation-dependency-lock)
   (installed-at :initarg :installed-at :initform nil
                 :reader installation-installed-at)
   (activated-at :initarg :activated-at :initform nil
                 :accessor installation-activated-at)
   (installed-skills :initarg :installed-skills :initform nil
                     :accessor installation-skills)
   (installed-tools :initarg :installed-tools :initform nil
                    :accessor installation-tools)
   (artifact-reference :initarg :artifact-reference :initform nil
                       :accessor installation-artifact-reference)
   (metadata :initarg :metadata :initform nil
             :reader installation-metadata))
  (:documentation "Durable installation record for an RFC-0022 skill/tool package."))

(defparameter +installation-statuses+
  '(:downloaded :verified :installed :registered :activated :failed
    :uninstalled :superseded :revoked))

(defun make-package-installation
    (&key id package-id version content-hash (status :downloaded)
          dependency-lock installed-at activated-at installed-skills
          installed-tools artifact-reference metadata)
  "Create and validate a PACKAGE-INSTALLATION."
  (unless (and (stringp package-id) (plusp (length package-id)))
    (error 'invalid-skill-package
           :reason "Installation package id must be a non-empty string."))
  (unless (member status +installation-statuses+ :test #'eq)
    (error 'invalid-skill-package
           :reason (format nil "Unsupported installation status ~S." status)))
  (make-instance 'package-installation
                 :id (or id (format nil "install-~A-~A"
                                    package-id (or version "0.0.0")))
                 :package-id package-id
                 :version version
                 :content-hash content-hash
                 :status status
                 :dependency-lock dependency-lock
                 :installed-at installed-at
                 :activated-at activated-at
                 :installed-skills (%validate-optional-symbol-list
                                    installed-skills "Installed skills")
                 :installed-tools (%validate-optional-symbol-list
                                   installed-tools "Installed tools")
                 :artifact-reference artifact-reference
                 :metadata (%validate-optional-plist metadata
                                                    "Installation metadata")))

(defun package-installation-data (installation)
  (check-type installation package-installation)
  (list :id (installation-id installation)
        :package-id (installation-package-id installation)
        :version (installation-version installation)
        :content-hash (installation-content-hash installation)
        :status (installation-status installation)
        :dependency-lock (and (installation-dependency-lock installation)
                              (package-dependency-lock-data
                               (installation-dependency-lock installation)))
        :installed-at (installation-installed-at installation)
        :activated-at (installation-activated-at installation)
        :installed-skills (copy-list (installation-skills installation))
        :installed-tools (copy-list (installation-tools installation))
        :artifact-reference (installation-artifact-reference installation)
        :metadata (copy-list (installation-metadata installation))))

(defun package-installation-from-data (data)
  (unless (%proper-plist-p data)
    (error 'invalid-skill-package
           :reason "Installation data must be a property list."))
  (let ((lock-data (getf data :dependency-lock)))
    (make-package-installation
     :id (getf data :id)
     :package-id (getf data :package-id)
     :version (getf data :version)
     :content-hash (getf data :content-hash)
     :status (or (getf data :status) :downloaded)
     :dependency-lock (and lock-data
                           (package-dependency-lock-from-data lock-data))
     :installed-at (getf data :installed-at)
     :activated-at (getf data :activated-at)
     :installed-skills (getf data :installed-skills)
     :installed-tools (getf data :installed-tools)
     :artifact-reference (getf data :artifact-reference)
     :metadata (getf data :metadata))))
