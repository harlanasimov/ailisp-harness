(in-package #:ailh-skills)

(defun %string-suffix-p (suffix string)
  (and (stringp string)
       (>= (length string) (length suffix))
       (let ((offset (- (length string) (length suffix))))
         (string= suffix string
                  :end1 (length suffix)
                  :start2 offset
                  :end2 (length string)))))

;;; RFC-0022 package manager: verification, dependency resolution, install,
;;; activation, update, uninstall, events, artifact and persistence hooks

(defun %package-skill-files (package)
  (remove-if-not
   (lambda (entry)
     (let ((path (car entry)))
       (or (string= path "skill.sexp")
           (%string-suffix-p "/skill.sexp" path))))
   (skill-package-files package)))

(defun %package-tool-files (package)
  (remove-if-not
   (lambda (entry)
     (let ((path (car entry)))
       (and (%string-suffix-p ".sexp" path)
            (or (search "tools/" path :test #'char-equal)
                (some (lambda (tool-id)
                        (let ((expected
                                (format nil "tools/~A.sexp"
                                        (string-downcase
                                         (symbol-name tool-id)))))
                          (string= path expected)))
                      (package-manifest-tools
                       (skill-package-manifest package)))))))
   (skill-package-files package)))

(defun %read-package-sexp (text description)
  (handler-case
      (with-input-from-string (stream text)
        (let ((*read-eval* nil)
              (*package* (find-package '#:ailh-skills))
              (*readtable* (copy-readtable nil))
              (eof (gensym "EOF")))
          (let ((form (read stream nil eof)))
            (when (eq form eof)
              (error 'invalid-skill-package
                     :reason (format nil "~A is empty." description)))
            (unless (eq (read stream nil eof) eof)
              (error 'invalid-skill-package
                     :reason (format nil "~A contains trailing data." description)))
            form)))
    (invalid-skill-package (condition) (error condition))
    (error (condition)
      (error 'invalid-skill-package
             :reason (format nil "Could not parse ~A: ~A" description condition)))))

(defun %skill-from-package-file (package path)
  (let* ((form (%read-package-sexp (skill-package-file package path)
                                   (format nil "skill file ~A" path)))
         (instructions-file (and (%proper-plist-p form)
                                 (getf form :instructions-file))))
    (when instructions-file
      (let ((content (or (skill-package-file package instructions-file)
                         (error 'invalid-skill-package
                                :reason
                                (format nil "Missing skill instructions file ~A."
                                        instructions-file)))))
        (setf form (copy-list form))
        (remf form :instructions-file)
        (setf (getf form :instructions) content)))
    (%skill-from-descriptor form (make-pathname :name "skill" :type "sexp"))))

(defun %tools-from-package-file (package path)
  (let ((form (%read-package-sexp (skill-package-file package path)
                                  (format nil "tool file ~A" path))))
    (list (ailh-tools:normalize-tool-definition form))))

(defun %package-parsed-definitions (package)
  (let ((skills (mapcar (lambda (entry)
                          (%skill-from-package-file package (car entry)))
                        (%package-skill-files package)))
        (tools (mapcan (lambda (entry)
                         (%tools-from-package-file package (car entry)))
                       (%package-tool-files package))))
    (values skills tools)))

(defun %package-installation-lookup (packager package-id &key version)
  (let* ((installations (gethash package-id
                                 (%skill-packager-installations packager)))
         (matching
           (if version
               (remove-if-not (lambda (installation)
                                (string= version
                                         (installation-version installation)))
                              installations)
               installations)))
    (find-if (lambda (installation)
               (not (member (installation-status installation)
                            '(:failed :uninstalled :revoked) :test #'eq)))
             matching)))

(defclass skill-packager ()
  ((marketplace :initarg :marketplace :initform nil
                :reader skill-packager-marketplace)
   (registry :initarg :registry :initform nil
             :reader skill-packager-registry)
   (catalog :initarg :catalog :initform nil
            :reader skill-packager-catalog)
   (tool-registry :initarg :tool-registry :initform nil
                  :reader skill-packager-tool-registry)
   (tool-provider-registry :initarg :tool-provider-registry :initform nil
                           :reader skill-packager-tool-provider-registry)
   (security-pipeline :initarg :security-pipeline :initform nil
                      :reader skill-packager-security-pipeline)
   (artifact-service :initarg :artifact-service :initform nil
                     :reader skill-packager-artifact-service)
   (artifact-owner :initarg :artifact-owner :initform "skill-packager"
                   :reader skill-packager-artifact-owner)
   (approval-hook :initarg :approval-hook :initform nil
                  :reader skill-packager-approval-hook)
   (authorization-hook :initarg :authorization-hook :initform nil
                       :reader skill-packager-authorization-hook)
   (event-sink :initarg :event-sink :initform nil
               :reader skill-packager-event-sink)
   (policy :initarg :policy :initform nil :reader skill-packager-policy)
   (installations :initform (make-hash-table :test #'equal)
                  :reader %skill-packager-installations)
   (pending-downloads :initform (make-hash-table :test #'equal)
                      :reader %skill-packager-downloads)
   (metadata :initarg :metadata :initform nil
             :reader skill-packager-metadata))
  (:documentation "Guarded package lifecycle manager for RFC-0022 skill/tool packages.

Installation verifies integrity/signature/trust, resolves dependencies, checks
authorization and approval, registers declarations through existing domain
registries, and never executes package code. Executable packages require an
explicit approval and RFC-0012 isolation at execution time."))

(defun make-skill-packager (&key marketplace registry catalog tool-registry
                                tool-provider-registry security-pipeline
                                artifact-service (artifact-owner "skill-packager")
                                approval-hook authorization-hook event-sink
                                policy metadata)
  "Create and validate a SKILL-PACKAGER."
  (dolist (hook (list approval-hook authorization-hook event-sink))
    (unless (or (null hook) (functionp hook))
      (error 'invalid-skill-package
             :reason "Packager hooks must be functions or NIL.")))
  (let* ((effective-registry
           (or registry (and catalog (skill-catalog-registry catalog))
               (make-skill-registry)))
         (packager
           (make-instance 'skill-packager
                          :marketplace marketplace
                          :registry effective-registry
                          :catalog catalog
                          :tool-registry tool-registry
                          :tool-provider-registry tool-provider-registry
                          :security-pipeline security-pipeline
                          :artifact-service artifact-service
                          :artifact-owner artifact-owner
                          :approval-hook approval-hook
                          :authorization-hook authorization-hook
                          :event-sink event-sink
                          :policy (if policy (copy-list policy) nil)
                          :metadata (if metadata (copy-list metadata) nil))))
    (when (and registry catalog
               (not (eq registry (skill-catalog-registry catalog))))
      (error 'invalid-skill-package
             :reason "Packager registry must be the catalog registry when both are supplied."))
    packager))

(defun %packager-emit (packager event-type data context)
  (let ((sink (or (and (%proper-plist-p context)
                       (getf context :event-sink))
                  (skill-packager-event-sink packager))))
    (when (functionp sink)
      (funcall sink event-type data)))
  data)

(defun %packager-policy-value (packager key &optional default)
  (let ((policy (skill-packager-policy packager)))
    (if (and (%proper-plist-p policy) (member key policy))
        (getf policy key)
        default)))

(defun %package-executable-p (package)
  (getf (assess-package-security package) :executable-p))

(defun %package-authorization-request (packager operation package assessment)
  (declare (ignore packager))
  (list :operation operation
        :package-id (package-manifest-id (skill-package-manifest package))
        :version (package-manifest-version-string
                  (skill-package-manifest package))
        :content-hash (skill-package-content-hash package)
        :trust-level (getf assessment :trust-level)
        :risk-level (getf assessment :risk-level)
        :executable-p (getf assessment :executable-p)
        :isolation-required-p (getf assessment :isolation-required-p)
        :requires-approval-p (getf assessment :requires-approval-p)
        :declared-permissions (getf assessment :declared-permissions)))

(defun %call-approval (approval request context packager)
  (cond ((eq approval t) t)
        ((functionp approval) (not (null (funcall approval request context))))
        ((and (null approval)
              (skill-packager-approval-hook packager))
         (not (null (funcall (skill-packager-approval-hook packager)
                             request context))))
        ((and (%proper-plist-p approval)
              (getf approval :approved-p))
         t)
        (t nil)))

(defun %authorize-package-operation (packager operation package assessment
                                                   approval context)
  (let* ((request (%package-authorization-request
                   packager operation package assessment))
         (requires-approval-p
           (or (getf request :requires-approval-p)
               (%packager-policy-value packager :require-approval-p nil)))
         (auth-hook (or (and (%proper-plist-p context)
                             (getf context :authorization-function))
                        (skill-packager-authorization-hook packager)))
         (authorized-p
           (if (functionp auth-hook)
               (not (null (funcall auth-hook request context)))
               t)))
    (unless authorized-p
      (error 'package-authorization-denied
             :package-id (getf request :package-id)
             :reason "Authorization hook denied package operation."))
    (let* ((pipeline (or (and (%proper-plist-p context)
                              (getf context :security-pipeline))
                         (skill-packager-security-pipeline packager)))
           (security-request
             (make-security-request
              :action operation
              :resource (list :package (getf request :package-id)
                              :version (getf request :version)
                              :content-hash (getf request :content-hash))
              :context context
              :risk-level (getf request :risk-level)
              :requires-approval-p requires-approval-p
              :metadata request)))
      (when pipeline
        (let* ((result (authorize-security-request
                        pipeline security-request
                        :force-approval-p requires-approval-p))
               (allowed-p (security-decision-result-allowed-p result))
               (denied-p (security-decision-result-denied-p result))
               (approval-required-p
                 (security-decision-result-approval-required-p result))
               (approval-approved-p
                 (security-decision-result-approval-approved-p result)))
          (when (or denied-p
                    (and (not allowed-p)
                         (not (and approval-required-p
                                   (or approval-approved-p
                                       (%call-approval approval request context
                                                       packager))))))
            (error 'package-authorization-denied
                   :package-id (getf request :package-id)
                   :reason "Security pipeline denied package operation."))))
      (when (and requires-approval-p
                 (not (%call-approval approval request context packager)))
        (error 'package-authorization-denied
               :package-id (getf request :package-id)
               :reason "Package operation requires explicit approval."))
      (unless (or (not requires-approval-p)
                  (%call-approval approval request context packager)
                  (getf request :executable-p))
        (error 'package-authorization-denied
               :package-id (getf request :package-id)
               :reason "Package operation approval missing.")))
    request))

(defgeneric verify-package (manager package &key context)
  (:documentation "Verify package integrity, revocation, and signature through MANAGER."))

(defgeneric resolve-package-dependencies (manager manifest &key context)
  (:documentation "Resolve and lock package dependencies for MANIFEST."))

(defgeneric install-package (manager package &key approval context)
  (:documentation "Install a verified package through MANAGER without executing it."))

(defgeneric activate-package (manager installation &key context)
  (:documentation "Activate an installed package and its registered skills/tools."))

(defgeneric update-package (manager package-reference &key version approval context)
  (:documentation "Install and activate a newer package version retaining the old version."))

(defgeneric uninstall-package (manager package-id &key version context)
  (:documentation "Deactivate, unregister, and clean up a package installation."))

(defmethod verify-package ((packager skill-packager) (package skill-package)
                           &key context)
  (let ((context (if (%proper-plist-p context) context nil)))
    (verify-skill-package-integrity package)
    (let ((marketplace (or (and context (getf context :marketplace))
                           (skill-packager-marketplace packager))))
      (when (or (skill-package-revoked-p package)
                (and marketplace
                     (marketplace-package-revoked-p
                      marketplace
                      (package-manifest-id (skill-package-manifest package))
                      :version (package-manifest-version-string
                                (skill-package-manifest package)))))
        (error 'package-revoked
               :package-id (package-manifest-id (skill-package-manifest package))
               :reason (or (skill-package-revocation-reason package)
                           "Package is revoked.")))
      (if (skill-package-signature package)
          (verify-package-signature package marketplace)
          (unless (or (getf context :allow-unsigned-p)
                      (%packager-policy-value packager :allow-unsigned-p nil))
            (error 'package-signature-invalid
                   :package-id (package-manifest-id
                                (skill-package-manifest package))
                   :reason "Unsigned package is not allowed by default policy."))))
    package))

(defun %available-package-entries (packager manifest)
  (declare (ignore manifest))
  (let ((entries (make-hash-table :test #'equal)))
    (when (skill-packager-marketplace packager)
      (dolist (entry (marketplace-entries (skill-packager-marketplace packager)))
        (unless (%entry-revoked-p (skill-packager-marketplace packager) entry)
          (push entry (gethash (marketplace-entry-package-id entry) entries)))))
    (maphash (lambda (package-id installations)
               (dolist (installation installations)
                 (unless (member (installation-status installation)
                                 '(:failed :uninstalled :revoked) :test #'eq)
                   (push (list :id package-id
                               :version (installation-version installation)
                               :content-hash
                               (installation-content-hash installation))
                         (gethash package-id entries)))))
             (%skill-packager-installations packager))
    entries))

(defun %select-dependency-version (candidates constraint)
  (let ((matching
          (remove-if-not
           (lambda (candidate)
             (let ((version (if (typep candidate 'marketplace-package-entry)
                                (marketplace-entry-version candidate)
                                (getf candidate :version))))
               (and version
                    (or (null constraint)
                        (version-satisfies-p version constraint)))))
           candidates)))
    (when matching
      (car (last
            (sort matching
                  (lambda (left right)
                    (let ((lv (if (typep left 'marketplace-package-entry)
                                  (marketplace-entry-version left)
                                  (getf left :version)))
                          (rv (if (typep right 'marketplace-package-entry)
                                  (marketplace-entry-version right)
                                  (getf right :version))))
                      (eq (version-compare lv rv) :less)))))))))

(defmethod resolve-package-dependencies
    ((packager skill-packager) (manifest skill-package-manifest) &key context)
  (declare (ignore context))
  (let* ((entries (package-manifest-dependency-entries manifest))
         (available (%available-package-entries packager manifest))
         (locked '()))
    (dolist (entry entries)
      (let* ((package-id (getf entry :package-id))
             (constraint (getf entry :version-constraint))
             (candidates (gethash package-id available))
             (selected (%select-dependency-version candidates constraint)))
        (unless selected
          (error 'package-dependency-conflict
                 :package-id (package-manifest-id manifest)
                 :dependency-id package-id
                 :reason
                 (format nil "Dependency ~A~@[ ~A~] is not available."
                         package-id constraint)))
        (let ((version (if (typep selected 'marketplace-package-entry)
                           (marketplace-entry-version selected)
                           (getf selected :version)))
              (hash (if (typep selected 'marketplace-package-entry)
                        (skill-package-content-hash
                         (marketplace-entry-package selected))
                        (getf selected :content-hash))))
          (when (and constraint
                     (not (version-satisfies-p version constraint)))
            (error 'package-dependency-conflict
                   :package-id (package-manifest-id manifest)
                   :dependency-id package-id
                   :reason (format nil "Resolved version ~A does not satisfy ~A."
                                   version constraint)))
          (push (list :package-id package-id
                      :version version
                      :content-hash hash
                      :kind (getf entry :kind)
                      :version-constraint constraint)
                locked))))
    (make-package-dependency-lock
     :root-package-id (package-manifest-id manifest)
     :root-version (package-manifest-version-string manifest)
     :entries (sort locked #'string< :key (lambda (entry)
                                            (getf entry :package-id))))))

(defun %package-compatible-p (manifest context)
  (let* ((compatibility (package-manifest-compatibility manifest))
         (runtime-requirement (and (%proper-plist-p compatibility)
                                   (getf compatibility :runtime)))
         (runtime (or (and (%proper-plist-p context)
                           (getf context :runtime-version))
                      +ailisp-harness-version+)))
    (or (null runtime-requirement)
        (and (stringp runtime)
             (version-satisfies-p runtime runtime-requirement)))))

(defun %package-artifact-create (packager package installation context)
  (let ((service (or (and (%proper-plist-p context)
                          (getf context :artifact-service))
                     (skill-packager-artifact-service packager))))
    (when (and service (not (getf (if (%proper-plist-p context) context nil)
                                  :skip-artifact-p)))
      (let* ((manifest (skill-package-manifest package))
             (spec (list :artifact-id nil
                         :artifact-type :skill-package
                         :name (package-manifest-id manifest)
                         :description (package-manifest-description manifest)
                         :owner (or (getf (if (%proper-plist-p context)
                                              context nil)
                                          :principal-id)
                                    (skill-packager-artifact-owner packager))
                         :content (format nil "package ~A ~A ~A"
                                          (package-manifest-id manifest)
                                          (package-manifest-version-string manifest)
                                          (skill-package-content-hash package))
                         :version 1
                         :provenance
                         (list :package-id (package-manifest-id manifest)
                               :package-version
                               (package-manifest-version-string manifest)
                               :content-hash (skill-package-content-hash package)
                               :publisher-id (skill-package-publisher-id package))
                         :metadata
                         (list :trust-level (skill-package-trust-level package)
                               :installation-id (installation-id installation))))
             (artifact (create-artifact service spec context)))
        (artifact-id artifact)))))

(defun %register-package-definitions (packager package skills tools)
  (let ((registered-skills '())
        (registered-tools '())
        (done-p nil))
    (unwind-protect
         (progn
           (let ((registry (skill-packager-registry packager)))
             (dolist (skill skills)
               (skill-registry-register
                registry
                (make-skill
                 :id (skill-id skill)
                 :name (skill-name skill)
                 :description (skill-description skill)
                 :instructions (skill-instructions skill)
                 :keywords (skill-keywords skill)
                 :metadata (append (skill-metadata skill)
                                   (list :package-id
                                         (package-manifest-id
                                          (skill-package-manifest package))
                                         :package-version
                                         (package-manifest-version-string
                                          (skill-package-manifest package))))
                 :version (skill-version skill)
                 :status (skill-status skill)
                 :status-reason (skill-status-reason skill)
                 :category (skill-categories skill)
                 :tags (skill-tags skill)
                 :input-schema (skill-input-schema skill)
                 :output-schema (skill-output-schema skill)
                 :tools (skill-tool-references skill)
                 :workflows (skill-workflow-references skill)
                 :dependencies (skill-dependencies skill)
                 :requirements (skill-requirements skill)
                 :constraints (skill-constraints skill)
                 :quality-criteria (skill-quality-criteria skill)
                 :failure-handling (skill-failure-handling skill)
                 :security-requirements (skill-security-requirements skill)
                 :package-id (package-manifest-id
                              (skill-package-manifest package))
                 :package-version (package-manifest-version-string
                                   (skill-package-manifest package))
                 :content-hash (skill-package-content-hash package)
                 :provenance (list :package-id
                                   (package-manifest-id
                                    (skill-package-manifest package))
                                   :version
                                   (package-manifest-version-string
                                    (skill-package-manifest package))
                                   :source :package)))
               (push (list (skill-id skill) (skill-version skill))
                     registered-skills)))
           (when (skill-packager-tool-registry packager)
             (dolist (tool tools)
               (ailh-tools:tool-registry-register
                (skill-packager-tool-registry packager) tool)
               (push (list (ailh-tools:tool-definition-id tool)
                           (ailh-tools:tool-definition-version tool))
                     registered-tools)))
           (when (skill-packager-catalog packager)
             (skill-catalog-invalidate (skill-packager-catalog packager)))
           (setf done-p t)
           (values registered-skills registered-tools))
      (unless done-p
        (let ((registry (skill-packager-registry packager)))
          (dolist (entry registered-skills)
            (skill-registry-remove registry (first entry) :version (second entry))))
        (when (skill-packager-tool-registry packager)
          (dolist (entry registered-tools)
            (ailh-tools:tool-registry-remove
             (skill-packager-tool-registry packager)
             (first entry) :version (second entry))))))))

(defun %cleanup-package-definitions (packager installation)
  (let ((registry (skill-packager-registry packager)))
    (dolist (skill-id (installation-skills installation))
      (let ((skill (skill-registry-find registry skill-id)))
        (when (and skill
                   (string= (or (skill-package-id skill) "")
                            (installation-package-id installation)))
          (skill-registry-remove registry skill-id
                                 :version (skill-version skill)))))
    (when (skill-packager-tool-registry packager)
      (dolist (tool-id (installation-tools installation))
        (ailh-tools:tool-registry-remove
         (skill-packager-tool-registry packager) tool-id))))
  (when (skill-packager-catalog packager)
    (skill-catalog-invalidate (skill-packager-catalog packager)))
  t)

(defun %package-from-input (packager package)
  (cond ((typep package 'skill-package) package)
        ((typep package 'marketplace-package-entry)
         (marketplace-entry-package package))
        ((or (stringp package) (%proper-plist-p package))
         (let ((marketplace (skill-packager-marketplace packager)))
           (unless marketplace
             (error 'package-not-found
                    :package-id (if (stringp package)
                                    package
                                    (or (getf package :package-id)
                                        (getf package :id)))
                    :version (and (%proper-plist-p package)
                                  (getf package :version))))
           (download-package marketplace package)))
        (t (error 'invalid-skill-package
                  :reason (format nil "Unsupported package input ~S." package)))))

(defmethod install-package ((packager skill-packager) package
                            &key approval context)
  (let* ((context (if (%proper-plist-p context) context nil))
         (package (%package-from-input packager package))
         (manifest (skill-package-manifest package))
         (package-id (package-manifest-id manifest))
         (version (package-manifest-version-string manifest))
         (existing (%package-installation-lookup packager package-id
                                                 :version version)))
    (when existing
      (unless (constant-time-string-equal-p
               (installation-content-hash existing)
               (skill-package-content-hash package))
        (error 'invalid-skill-package
               :reason "Published package version is immutable."))
      (return-from install-package existing))
    (verify-package packager package :context context)
    (unless (%package-compatible-p manifest context)
      (error 'package-incompatible
             :package-id package-id
             :reason "Package runtime compatibility constraint is not satisfied."))
    (let* ((dependency-lock
             (resolve-package-dependencies packager manifest :context context))
           (assessment (assess-package-security
                        package
                        :marketplace (skill-packager-marketplace packager)
                        :context context)))
      (when (eq (getf assessment :trust-level) :revoked)
        (error 'package-revoked
               :package-id package-id
               :reason "Package or publisher is revoked."))
      (%authorize-package-operation packager :package-install package assessment
                                    approval context)
      (multiple-value-bind (skills tools)
          (%package-parsed-definitions package)
        (let ((installation
                (make-package-installation
                 :package-id package-id
                 :version version
                 :content-hash (skill-package-content-hash package)
                 :status :installed
                 :dependency-lock dependency-lock
                 :installed-at (platform-universal-time)
                 :installed-skills (mapcar #'skill-id skills)
                 :installed-tools
                 (mapcar #'ailh-tools:tool-definition-id tools)
                 :metadata (list :manifest-hash
                                 (skill-package-manifest-hash package)
                                 :trust-level (getf assessment :trust-level)
                                 :security-assessment assessment))))
          (multiple-value-bind (registered-skills registered-tools)
              (%register-package-definitions packager package skills tools)
            (declare (ignore registered-skills registered-tools))
            (let ((artifact-id
                    (%package-artifact-create packager package installation
                                              context)))
              (when artifact-id
                (setf (installation-artifact-reference installation)
                      artifact-id)))
            (setf (installation-status installation) :registered)
            (push installation (gethash package-id
                                        (%skill-packager-installations packager)))
            (let ((data (package-installation-data installation)))
              (when (functionp (and context
                                    (getf context :persistence-hook)))
                (funcall (getf context :persistence-hook)
                         :package-installed data))
              (%packager-emit packager :skill/package-installed
                              (list :package-id package-id
                                    :version version
                                    :installation-id (installation-id installation)
                                    :content-hash
                                    (skill-package-content-hash package)
                                    :trust-level (skill-package-trust-level
                                                  package))
                              context))
            installation))))))

(defmethod activate-package ((packager skill-packager) installation
                             &key context)
  (let* ((context (if (%proper-plist-p context) context nil))
         (record
           (cond ((typep installation 'package-installation) installation)
                 ((stringp installation)
                  (or (%package-installation-lookup packager installation)
                      (error 'package-not-found :package-id installation)))
                 (t (error 'invalid-skill-package
                           :reason (format nil "Invalid installation ~S."
                                           installation))))))
    (when (eq (installation-status record) :revoked)
      (error 'package-revoked
             :package-id (installation-package-id record)
             :reason "Revoked installation cannot be activated."))
    (when (and (skill-packager-marketplace packager)
               (marketplace-package-revoked-p
                (skill-packager-marketplace packager)
                (installation-package-id record)
                :version (installation-version record)))
      (error 'package-revoked
             :package-id (installation-package-id record)
             :reason "Package is revoked in the marketplace."))
    (let ((registry (skill-packager-registry packager)))
      (dolist (skill-id (installation-skills record))
        (let ((skill (skill-registry-find registry skill-id)))
          (when skill
            (case (skill-status skill)
              (:active nil)
              (:registered (transition-skill-status skill :active))
              ((:draft :validated)
               (unless (eq (skill-status skill) :registered)
                 (transition-skill-status skill :registered))
               (transition-skill-status skill :active))
              (otherwise
               (error 'skill-not-active
                      :skill-id skill-id
                      :status (skill-status skill)
                      :reason "Installed skill cannot be activated.")))))))
    (setf (installation-status record) :activated
          (installation-activated-at record) (platform-universal-time))
    (%packager-emit packager :skill/package-activated
                    (list :package-id (installation-package-id record)
                          :version (installation-version record)
                          :installation-id (installation-id record))
                    context)
    record))

(defun %dependency-references-package-p (installation package-id version)
  (let ((lock (installation-dependency-lock installation)))
    (and lock
         (some (lambda (entry)
                 (and (string= (getf entry :package-id) package-id)
                      (or (null version)
                          (string= (getf entry :version) version))))
               (package-dependency-lock-entries lock)))))

(defmethod uninstall-package ((packager skill-packager) package-id
                              &key version context)
  (let* ((context (if (%proper-plist-p context) context nil))
         (record (%package-installation-lookup packager package-id
                                               :version version)))
    (unless record
      (error 'package-not-found :package-id package-id :version version))
    (dolist (installations
             (loop for value being the hash-values of
                   (%skill-packager-installations packager)
                   append value))
      (unless (eq installations record)
        (when (and (not (member (installation-status installations)
                                '(:uninstalled :failed :revoked) :test #'eq))
                   (%dependency-references-package-p
                    installations package-id (installation-version record)))
          (error 'package-dependency-conflict
                 :package-id (installation-package-id installations)
                 :dependency-id package-id
                 :reason "Another active installation depends on this package."))))
    (dolist (key '(:active-workflows :active-agents :active-tool-bindings))
      (let ((active (and context (getf context key))))
        (when (and active
                   (intersection active
                                 (append (installation-skills record)
                                         (installation-tools record))
                                 :test #'eq))
          (error 'package-dependency-conflict
                 :package-id package-id
                 :dependency-id package-id
                 :reason
                 (format nil "Installed package resources are referenced by ~A."
                         key)))))
    (setf (installation-status record) :uninstalled)
    (%cleanup-package-definitions packager record)
    (%packager-emit packager :skill/package-removed
                    (list :package-id package-id
                          :version (installation-version record)
                          :installation-id (installation-id record))
                    context)
    package-id))

(defmethod update-package ((packager skill-packager) package-reference
                           &key version approval context)
  (let* ((context (if (%proper-plist-p context) context nil))
         (installed (if (stringp package-reference)
                        (%package-installation-lookup packager package-reference)
                        nil))
         (package (%package-from-input
                   packager
                   (if installed
                       (list :package-id (installation-package-id installed)
                             :version version)
                       package-reference))))
    (when (and installed
               (not (eq (version-compare (package-manifest-version-string
                                          (skill-package-manifest package))
                                         (installation-version installed))
                        :greater)))
      (error 'invalid-skill-package
             :reason "Update version must be greater than the installed version."))
    (let ((new-installation
            (install-package packager package :approval approval
                                            :context context)))
      (when installed
        (when (eq (installation-status installed) :activated)
          (activate-package packager new-installation :context context))
        (setf (installation-status installed) :superseded))
      new-installation)))

(defgeneric skill-packager-install (packager package &key approval context)
  (:documentation "RFC-0022 Phase 2 wrapper for INSTALL-PACKAGE."))

(defmethod skill-packager-install ((packager skill-packager) package
                                   &key approval context)
  (install-package packager package :approval approval :context context))

(defgeneric skill-packager-uninstall (packager package-id &key context)
  (:documentation "RFC-0022 Phase 2 wrapper for UNINSTALL-PACKAGE."))

(defmethod skill-packager-uninstall ((packager skill-packager) package-id
                                     &key context)
  (uninstall-package packager package-id :context context))

(defun package-status (packager package-id &key version)
  "Return latest installation for PACKAGE-ID, or the specific VERSION."
  (when version
    (or (find version (gethash package-id
                               (%skill-packager-installations packager))
              :key #'installation-version :test #'string=)
        (return-from package-status nil)))
  (let ((installations (gethash package-id
                                (%skill-packager-installations packager))))
    (find-if (lambda (installation)
               (not (member (installation-status installation)
                            '(:uninstalled :failed :revoked) :test #'eq)))
             installations)))

(defun list-installations (packager &key package-id)
  "Return all installation records, optionally filtered by PACKAGE-ID."
  (if package-id
      (copy-list (gethash package-id (%skill-packager-installations packager)))
      (loop for installations being the hash-values of
            (%skill-packager-installations packager)
            append installations)))
