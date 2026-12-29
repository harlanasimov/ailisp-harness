(in-package #:ailh-skills)

;;; Skill model

(defparameter +skill-statuses+
  '(:draft :validating :validated :registered :active :deprecated :disabled
    :revoked :retired :validation-failed :registration-failed)
  "RFC-0022 skill definition lifecycle statuses.")

(defclass skill-definition ()
  ()
  (:documentation "Common RFC-0022 skill definition superclass."))

(defclass skill (skill-definition)
  ((id :initarg :id
       :reader skill-id)
   (name :initarg :name
         :reader skill-name)
   (description :initarg :description
                :reader skill-description)
   (instructions :initarg :instructions
                 :reader skill-instructions)
   (keywords :initarg :keywords
             :initform nil
             :reader %skill-keywords)
   (metadata :initarg :metadata
             :initform nil
             :reader %skill-metadata)
   (version :initarg :version
            :initform "1.0.0"
            :reader skill-version)
   (status :initarg :status
           :initform :active
           :reader %skill-status)
   (status-reason :initarg :status-reason
                  :initform nil
                  :reader skill-status-reason)
   (categories :initarg :categories
               :initform nil
               :reader %skill-categories)
   (tags :initarg :tags
         :initform nil
         :reader %skill-tags)
   (input-schema :initarg :input-schema
                 :initform nil
                 :reader %skill-input-schema)
   (output-schema :initarg :output-schema
                  :initform nil
                  :reader %skill-output-schema)
   (tool-references :initarg :tool-references
                    :initform nil
                    :reader %skill-tool-references)
   (workflow-references :initarg :workflow-references
                        :initform nil
                        :reader %skill-workflow-references)
   (dependencies :initarg :dependencies
                 :initform nil
                 :reader %skill-dependencies)
   (requirements :initarg :requirements
                 :initform nil
                 :reader %skill-requirements)
   (constraints :initarg :constraints
                :initform nil
                :reader %skill-constraints)
   (quality-criteria :initarg :quality-criteria
                     :initform nil
                     :reader %skill-quality-criteria)
   (failure-handling :initarg :failure-handling
                     :initform nil
                     :reader %skill-failure-handling)
   (security-requirements :initarg :security-requirements
                          :initform nil
                          :reader %skill-security-requirements)
   (package-id :initarg :package-id
               :initform nil
               :reader skill-package-id)
   (package-version :initarg :package-version
                    :initform nil
                    :reader skill-package-version)
   (content-hash :initarg :content-hash
                 :initform nil
                 :reader skill-content-hash)
   (provenance :initarg :provenance
               :initform nil
               :reader %skill-provenance))
  (:documentation "Reusable instruction bundle with keywords, version, status, and RFC-0022 metadata."))

(defun %normalize-category-list (category)
  (cond ((null category) nil)
        ((and (listp category)
              (every (lambda (item) (and item (symbolp item))) category))
         (copy-list category))
        ((and category (symbolp category)) (list category))
        (t (error 'invalid-skill
                  :reason (format nil "Skill category must be a symbol or list of symbols, got ~S."
                                  category)))))

(defun %validate-optional-plist (value description)
  (cond ((null value) nil)
        ((and (listp value)
              (handler-case (evenp (length value)) (type-error () nil)))
         (copy-list value))
        (t (error 'invalid-skill
                  :reason (format nil "~A must be a property list, got ~S."
                                  description value)))))

(defun %validate-optional-schema (value description)
  (cond ((null value) nil)
        ((listp value) (copy-tree value))
        (t (error 'invalid-skill
                  :reason (format nil "~A must be NIL or a list, got ~S."
                                  description value)))))

(defun %validate-optional-symbol-list (value description)
  (cond ((null value) nil)
        ((and (listp value)
              (every (lambda (item) (and item (symbolp item))) value))
         (copy-list value))
        (t (error 'invalid-skill
                  :reason (format nil "~A must be a list of non-nil symbols, got ~S."
                                  description value)))))

(defun make-skill (&key id (name nil name-supplied-p) (description "") instructions
                        keywords metadata
                        (version "1.0.0") (status :active) status-reason
                        category categories tags input-schema output-schema
                        tools workflows (tool-references nil tool-references-supplied-p)
                        (workflow-references nil workflow-references-supplied-p)
                        dependencies requirements constraints quality-criteria
                        failure-handling security-requirements
                        package-id package-version content-hash provenance)
  "Create and validate a SKILL."
  (flet ((invalid (reason)
           (error 'invalid-skill :reason reason)))
    (unless (and id (symbolp id))
      (invalid (format nil "Skill id must be a non-nil symbol, got ~S." id)))
    (unless (or (null description) (stringp description))
      (invalid (format nil "Skill description must be a string, got ~S." description)))
    (let ((effective-name (if name-supplied-p name (symbol-name id))))
      (unless (and (stringp effective-name) (plusp (length effective-name)))
        (invalid (format nil "Skill name must be a non-empty string, got ~S."
                         effective-name)))
      (unless (and (stringp instructions) (plusp (length instructions)))
        (invalid (format nil "Skill instructions must be a non-empty string, got ~S."
                         instructions)))
      (handler-case (%parse-version version)
        (skill-error (condition)
          (invalid (format nil "~A" (invalid-skill-reason condition)))))
      (unless (member status +skill-statuses+ :test #'eq)
        (invalid (format nil "Unsupported skill status ~S." status)))
      (when (and (eq status :revoked)
                 (or (null status-reason) (not (stringp status-reason))
                     (zerop (length status-reason))))
        (invalid "Revoked skills require a non-empty :STATUS-REASON."))
      (when (and status-reason
                 (not (stringp status-reason)))
        (invalid "Skill status reason must be a string."))
      (let ((validated-keywords
              (%validate-symbol-list keywords "Skill keywords"
                                     (lambda (reason) (invalid reason))))
            (validated-metadata
              (%validate-metadata metadata (lambda (reason) (invalid reason))))
            (validated-categories
              (%normalize-category-list (or categories category)))
            (validated-tags
              (%validate-optional-symbol-list tags "Skill tags"))
            (validated-tools
              (%validate-optional-symbol-list
               (if tool-references-supplied-p tool-references tools)
               "Skill tool references"))
            (validated-workflows
              (%validate-optional-symbol-list
               (if workflow-references-supplied-p
                   workflow-references workflows)
               "Skill workflow references")))
        (make-instance 'skill
                       :id id
                       :name effective-name
                       :description (or description "")
                       :instructions instructions
                       :keywords validated-keywords
                       :metadata validated-metadata
                       :version version
                       :status status
                       :status-reason status-reason
                       :categories validated-categories
                       :tags validated-tags
                       :input-schema (%validate-optional-schema
                                      input-schema "Skill input schema")
                       :output-schema (%validate-optional-schema
                                       output-schema "Skill output schema")
                       :tool-references validated-tools
                       :workflow-references validated-workflows
                       :dependencies (%validate-optional-schema
                                      dependencies "Skill dependencies")
                       :requirements (%validate-optional-plist
                                      requirements "Skill requirements")
                       :constraints (%validate-optional-schema
                                     constraints "Skill constraints")
                       :quality-criteria (%validate-optional-schema
                                          quality-criteria "Skill quality criteria")
                       :failure-handling (%validate-optional-plist
                                          failure-handling "Skill failure handling")
                       :security-requirements
                       (%validate-optional-plist security-requirements
                                                 "Skill security requirements")
                       :package-id package-id
                       :package-version package-version
                       :content-hash content-hash
                       :provenance (if provenance
                                       (%validate-optional-plist
                                        provenance "Skill provenance")
                                       nil))))))

(defun skill-keywords (skill)
  "Return a fresh copy of SKILL's keyword symbols."
  (check-type skill skill)
  (copy-list (%skill-keywords skill)))

(defun skill-metadata (skill)
  "Return a fresh copy of SKILL's metadata plist."
  (check-type skill skill)
  (copy-list (%skill-metadata skill)))

(defun skill-status (skill)
  "Return SKILL's lifecycle status."
  (check-type skill skill)
  (%skill-status skill))

(defun skill-categories (skill)
  "Return a fresh list of SKILL's category keywords."
  (check-type skill skill)
  (copy-list (%skill-categories skill)))

(defun skill-category (skill)
  "Return SKILL's primary category keyword, or NIL."
  (check-type skill skill)
  (first (%skill-categories skill)))

(defun skill-tags (skill)
  "Return a fresh list of SKILL's tags."
  (check-type skill skill)
  (copy-list (%skill-tags skill)))

(defun skill-input-schema (skill)
  (check-type skill skill)
  (copy-tree (%skill-input-schema skill)))

(defun skill-output-schema (skill)
  (check-type skill skill)
  (copy-tree (%skill-output-schema skill)))

(defun skill-tool-references (skill)
  (check-type skill skill)
  (copy-list (%skill-tool-references skill)))

(defun skill-workflow-references (skill)
  (check-type skill skill)
  (copy-list (%skill-workflow-references skill)))

(defun skill-dependencies (skill)
  (check-type skill skill)
  (copy-tree (%skill-dependencies skill)))

(defun skill-requirements (skill)
  (check-type skill skill)
  (copy-list (%skill-requirements skill)))

(defun skill-constraints (skill)
  (check-type skill skill)
  (copy-tree (%skill-constraints skill)))

(defun skill-quality-criteria (skill)
  (check-type skill skill)
  (copy-tree (%skill-quality-criteria skill)))

(defun skill-failure-handling (skill)
  (check-type skill skill)
  (copy-list (%skill-failure-handling skill)))

(defun skill-security-requirements (skill)
  (check-type skill skill)
  (copy-list (%skill-security-requirements skill)))

(defun skill-provenance (skill)
  (check-type skill skill)
  (copy-list (%skill-provenance skill)))

(defun valid-skill-status-p (status)
  "Return true when STATUS is a supported skill lifecycle status."
  (member status +skill-statuses+ :test #'eq))

(defun valid-skill-transition-p (from to)
  "Return true when a skill may transition from FROM to TO."
  (or (eq from to)
      (member (list from to)
              '((:draft :validating) (:validating :validated)
                (:validating :validation-failed)
                (:validated :registered) (:registered :registration-failed)
                (:registered :active) (:active :deprecated)
                (:active :disabled) (:active :revoked) (:active :retired)
                (:deprecated :active) (:deprecated :disabled)
                (:deprecated :retired) (:disabled :active)
                (:disabled :revoked) (:disabled :retired)
                (:revoked :retired) (:validation-failed :draft)
                (:validation-failed :validating)
                (:registration-failed :validated)
                (:registration-failed :registered))
              :test #'equal)))

(defun transition-skill-status (skill status &key reason)
  "Transition SKILL to STATUS, validating lifecycle rules and revocation reason."
  (check-type skill skill)
  (unless (valid-skill-status-p status)
    (error 'invalid-skill
           :reason (format nil "Unsupported skill status ~S." status)))
  (unless (valid-skill-transition-p (skill-status skill) status)
    (error 'invalid-skill
           :reason (format nil "Skill ~S cannot transition from ~S to ~S."
                           (skill-id skill) (skill-status skill) status)))
  (when (and (eq status :revoked)
             (or (null reason) (not (stringp reason)) (zerop (length reason))))
    (error 'invalid-skill
           :reason "Revoking a skill requires a non-empty reason."))
  (setf (slot-value skill 'status) status
        (slot-value skill 'status-reason) reason)
  skill)

;;; Skill registry

(defclass skill-registry ()
  ((skills :initform (make-hash-table :test #'eq)
           :reader %skill-registry-table)
   (versions :initform (make-hash-table :test #'equal)
             :reader %skill-registry-versions)
   (order :initform '()
          :accessor %skill-registry-order)
   (scope :initarg :scope
          :initform nil
          :accessor %skill-registry-scope-slot))
  (:documentation "Registry of skills keyed by skill id and version.

An optional scope layers :SKILL contributions over local skills. Every
published skill version is immutable and separately addressable."))

(defun skill-registry-scope (registry)
  "Return REGISTRY's attached SCOPE, or NIL."
  (check-type registry skill-registry)
  (%skill-registry-scope-slot registry))

(defun skill-registry-attach-scope (registry scope)
  "Attach SCOPE to REGISTRY (when still unattached) and return REGISTRY."
  (check-type registry skill-registry)
  (check-type scope scope)
  (when (skill-registry-scope registry)
    (error 'invalid-skill
           :reason "Skill registry already has an attached scope."))
  (setf (%skill-registry-scope-slot registry) scope)
  registry)

(defun make-skill-registry (&key skills scope)
  "Create a skill registry and register SKILLS in order.

SCOPE, when supplied, layers :SKILL contributions over local skills."
  (check-type skills list)
  (when (and scope (not (typep scope 'scope)))
    (error 'invalid-skill
           :reason (format nil "Skill registry scope must be NIL or a SCOPE, got ~S."
                           scope)))
  (let ((registry (make-instance 'skill-registry :scope scope)))
    (dolist (skill skills registry)
      (skill-registry-register registry skill))))

(defmethod plugin-contribution-validation-error
    ((namespace (eql :skill)) id value)
  (cond
    ((not (typep value 'skill))
     (format nil "Value for :SKILL contribution ~S must be a SKILL." id))
    ((not (equal id (skill-id value)))
     (format nil "Contribution id ~S does not match skill id ~S."
             id (skill-id value)))
    (t nil)))

(defun %skill-version-key (skill-id version)
  (cons skill-id version))

(defgeneric skill-registry-register (registry skill &key scope replace context)
  (:documentation "Register SKILL in REGISTRY and return SKILL.

With :SCOPE supplied register a reversible :SKILL contribution in that scope
and return its EFFECT instead; :REPLACE controls replacement of an existing
same-id contribution. Local registrations made while a resource owner is active
attach a reversible removal resource to that owner. Signal DUPLICATE-SKILL when
the same id and version is already registered."))

(defmethod skill-registry-register ((registry skill-registry) (skill skill)
                                    &key scope replace
                                      (context nil context-supplied-p))
  (declare (ignore context-supplied-p context))
  (let ((id (skill-id skill))
        (version (skill-version skill)))
    (if scope
        (progn
          (check-type scope scope)
          (scope-register scope :skill id skill :replace replace))
        (let* ((key (%skill-version-key id version))
               (existing (gethash id (%skill-registry-table registry))))
          (when (nth-value 1 (gethash key (%skill-registry-versions registry)))
            (error 'duplicate-skill :skill-id id))
          (when existing
            (when (and (eq version (skill-version existing))
                       (eq id (skill-id existing)))
              (error 'duplicate-skill :skill-id id)))
          (setf (gethash key (%skill-registry-versions registry)) skill)
          (when (or (null existing)
                    (member (version-compare version (skill-version existing))
                            '(:greater :equal) :test #'eq))
            (setf (gethash id (%skill-registry-table registry)) skill)
            (if existing
                (setf (%skill-registry-order registry)
                      (mapcar (lambda (item)
                                (if (eq item existing) skill item))
                              (%skill-registry-order registry)))
                (setf (%skill-registry-order registry)
                      (append (%skill-registry-order registry) (list skill)))))
          (when (current-resource-owner)
            (own-resource-in-current-owner
             (make-scope-resource
              (lambda ()
                (when (eq (gethash key (%skill-registry-versions registry)) skill)
                  (remhash key (%skill-registry-versions registry))
                  (when (eq (gethash id (%skill-registry-table registry)) skill)
                    (remhash id (%skill-registry-table registry))
                    (setf (%skill-registry-order registry)
                          (remove skill (%skill-registry-order registry)
                                  :test #'eq)))))
              :description (format nil "skill ~S ~A" id version))))
          skill))))

(defgeneric register-skill (registry skill &key context)
  (:documentation "Register SKILL in REGISTRY through the RFC-0022 registry API."))

(defmethod register-skill ((registry skill-registry) (skill skill) &key context)
  (when (member (skill-status skill) '(:revoked :retired) :test #'eq)
    (error 'invalid-skill
           :reason (format nil "Cannot register ~S skill ~S."
                           (skill-status skill) (skill-id skill))))
  (skill-registry-register registry skill :context context))

(defun skill-registry-versions-for (registry skill-id)
  "Return all registered versions of SKILL-ID in ascending semantic version order."
  (check-type registry skill-registry)
  (let ((skills '()))
    (maphash (lambda (key value)
               (when (eq (car key) skill-id)
                 (push value skills)))
             (%skill-registry-versions registry))
    (sort skills (lambda (left right)
                   (eq (version-compare (skill-version left)
                                        (skill-version right))
                       :less)))))

(defun skill-registry-all-skills (registry)
  "Return every effective registered skill version in deterministic order."
  (check-type registry skill-registry)
  (let ((seen (make-hash-table :test #'equal))
        (skills '()))
    (dolist (skill (skill-registry-skills registry))
      (let ((key (%skill-version-key (skill-id skill) (skill-version skill))))
        (unless (gethash key seen)
          (setf (gethash key seen) t)
          (push skill skills))))
    (maphash (lambda (key value)
               (unless (gethash key seen)
                 (setf (gethash key seen) t)
                 (push value skills)))
             (%skill-registry-versions registry))
    (sort skills (lambda (left right)
                   (let ((lid (symbol-name (skill-id left)))
                         (rid (symbol-name (skill-id right))))
                     (if (string= lid rid)
                         (eq (version-compare (skill-version left)
                                              (skill-version right))
                             :less)
                         (string< lid rid)))))))

(defun %scoped-skill (value skill-id)
  (unless (typep value 'skill)
    (error 'invalid-skill
           :reason (format nil "Scoped :SKILL contribution ~S is not a SKILL."
                           skill-id)))
  value)

(defgeneric skill-registry-find (registry skill-id &key version context)
  (:documentation "Return the skill with SKILL-ID in REGISTRY, or NIL.

Scoped :SKILL contributions override local skills. When :VERSION is supplied,
return the matching immutable skill version."))

(defmethod skill-registry-find ((registry skill-registry) skill-id
                                &key version (context nil context-supplied-p))
  (declare (ignore context-supplied-p context))
  (check-type registry skill-registry)
  (let ((scope (skill-registry-scope registry)))
    (if (and scope (not (scope-disposed-p scope)))
        (multiple-value-bind (value found-p)
            (scope-find scope :skill skill-id)
          (if found-p
              (let ((skill (%scoped-skill value skill-id)))
                (if (or (null version)
                        (string= version (skill-version skill)))
                    skill
                    (when version
                      (gethash (%skill-version-key skill-id version)
                               (%skill-registry-versions registry)))))
              (if version
                  (gethash (%skill-version-key skill-id version)
                           (%skill-registry-versions registry))
                  (gethash skill-id (%skill-registry-table registry)))))
        (if version
            (gethash (%skill-version-key skill-id version)
                     (%skill-registry-versions registry))
            (gethash skill-id (%skill-registry-table registry))))))

(defgeneric find-skill (registry skill-id &rest arguments)
  (:documentation "Alias generic for SKILL-REGISTRY-FIND."))

(defmethod find-skill ((registry skill-registry) skill-id &rest arguments)
  (let ((version (cond ((null arguments) nil)
                       ((and (= (length arguments) 1)
                             (or (null (first arguments))
                                 (stringp (first arguments))
                                 (and (listp (first arguments))
                                      (handler-case
                                          (evenp (length (first arguments)))
                                        (type-error () nil)))))
                        (if (stringp (first arguments))
                            (first arguments)
                            (getf (first arguments) :version)))
                       (t (getf arguments :version))))
        (context (cond ((and (= (length arguments) 1)
                             (listp (first arguments))
                             (handler-case (evenp (length (first arguments)))
                               (type-error () nil)))
                        (getf (first arguments) :context))
                       ((handler-case (evenp (length arguments))
                          (type-error () nil))
                        (getf arguments :context))
                       (t nil))))
    (skill-registry-find registry skill-id :version version
                                             :context context)))

(defun skill-registry-remove (registry skill-id &key version)
  "Remove SKILL-ID (or one VERSION) from REGISTRY's local skills.

Return true when a skill was removed, NIL otherwise."
  (check-type registry skill-registry)
  (if version
      (let ((key (%skill-version-key skill-id version)))
        (when (nth-value 1 (gethash key (%skill-registry-versions registry)))
          (remhash key (%skill-registry-versions registry))
          (let ((primary (gethash skill-id (%skill-registry-table registry)))
                (remaining (skill-registry-versions-for registry skill-id)))
            (when (and primary (string= version (skill-version primary)))
              (if remaining
                  (let ((replacement (car (last remaining))))
                    (setf (gethash skill-id (%skill-registry-table registry))
                          replacement)
                    (setf (%skill-registry-order registry)
                          (mapcar (lambda (item)
                                    (if (eq item primary) replacement item))
                                  (%skill-registry-order registry))))
                  (progn
                    (remhash skill-id (%skill-registry-table registry))
                    (setf (%skill-registry-order registry)
                          (remove primary (%skill-registry-order registry)
                                  :test #'eq))))))
          t))
      (when (nth-value 1 (gethash skill-id (%skill-registry-table registry)))
        (remhash skill-id (%skill-registry-table registry))
        (maphash (lambda (key value)
                   (declare (ignore value))
                   (when (eq (car key) skill-id)
                     (remhash key (%skill-registry-versions registry))))
                 (%skill-registry-versions registry))
        (setf (%skill-registry-order registry)
              (remove-if (lambda (skill) (eq skill-id (skill-id skill)))
                         (%skill-registry-order registry)))
        t)))

(defgeneric unregister-skill (registry skill-id version &key context)
  (:documentation "Unregister one skill version and return true when removed."))

(defmethod unregister-skill ((registry skill-registry) skill-id version
                             &key context)
  (declare (ignore context))
  (skill-registry-remove registry skill-id :version version))

(defun %merge-skills-with-scope (registry)
  (let ((skills (copy-list (%skill-registry-order registry)))
        (scope (skill-registry-scope registry)))
    (when (and scope (not (scope-disposed-p scope)))
      (dolist (entry (scope-effective-entries scope :skill) skills)
        (let* ((id (car entry))
               (skill (%scoped-skill (cdr entry) id))
               (existing (find id skills :key #'skill-id :test #'equal)))
          (if existing
              (setf (nth (position existing skills :test #'eq) skills) skill)
              (setf skills (append skills (list skill)))))))
    skills))

(defun skill-registry-skills (registry)
  "Return REGISTRY's effective skills in deterministic order as a fresh list."
  (check-type registry skill-registry)
  (%merge-skills-with-scope registry))

(defun skill-registry-ids (registry)
  "Return REGISTRY's effective skill ids in deterministic order."
  (mapcar #'skill-id (skill-registry-skills registry)))

(defgeneric list-skills (registry &rest arguments)
  (:documentation "List effective skills in REGISTRY filtered by metadata."))

(defmethod list-skills ((registry skill-registry) &rest arguments)
  (let* ((filters
           (cond ((null arguments) nil)
                 ((and (= (length arguments) 1)
                       (or (null (first arguments))
                           (and (listp (first arguments))
                                (handler-case (evenp (length (first arguments)))
                                  (type-error () nil)))))
                  (first arguments))
                 ((handler-case (evenp (length arguments)) (type-error () nil))
                  arguments)
                 (t (error 'invalid-skill-selection
                           :reason (format nil "Invalid skill list filters ~S."
                                           arguments)))))
         (status (getf filters :status))
         (category (getf filters :category))
         (tag (getf filters :tag))
         (version (getf filters :version))
         (context (getf filters :context)))
    (declare (ignore context))
    (let ((skills (if version
                      (remove-if-not (lambda (skill)
                                       (string= version (skill-version skill)))
                                     (skill-registry-all-skills registry))
                      (skill-registry-skills registry))))
      (remove-if-not
       (lambda (skill)
         (and (or (null status) (eq status (skill-status skill)))
              (or (null category)
                  (member category (%skill-categories skill) :test #'eq))
              (or (null tag) (member tag (%skill-tags skill) :test #'eq))))
       skills))))

(defgeneric activate-skill (registry skill &key context)
  (:documentation "Transition SKILL to :ACTIVE after verifying it is registered."))

(defmethod activate-skill ((registry skill-registry) (skill skill) &key context)
  (declare (ignore context))
  (let ((registered (skill-registry-find registry (skill-id skill)
                                        :version (skill-version skill))))
    (unless (eq registered skill)
      (error 'unknown-skill :skill-id (skill-id skill)))
    (unless (eq (skill-status skill) :active)
      (transition-skill-status skill :active))
    skill))

(defgeneric deactivate-skill (registry skill &key reason context)
  (:documentation "Transition SKILL to :DISABLED."))

(defmethod deactivate-skill ((registry skill-registry) (skill skill)
                             &key reason context)
  (declare (ignore context))
  (let ((registered (skill-registry-find registry (skill-id skill)
                                        :version (skill-version skill))))
    (unless (eq registered skill)
      (error 'unknown-skill :skill-id (skill-id skill)))
    (unless (eq (skill-status skill) :disabled)
      (transition-skill-status skill :disabled :reason reason))
    skill))

(defgeneric revoke-skill (registry skill-id &key version reason context)
  (:documentation "Revoke SKILL-ID (or VERSION) with an explicit audit reason."))

(defmethod revoke-skill ((registry skill-registry) skill-id
                         &key version reason context)
  (declare (ignore context))
  (unless (and (stringp reason) (plusp (length reason)))
    (error 'invalid-skill
           :reason "Revoking a skill requires a non-empty :REASON."))
  (let ((skill (or (skill-registry-find registry skill-id :version version)
                   (error 'unknown-skill :skill-id skill-id))))
    (transition-skill-status skill :revoked :reason reason)
    skill))

(defun resolve-skill (registry skill-id)
  "Return the skill named SKILL-ID in REGISTRY.

Signal UNKNOWN-SKILL when it is not registered."
  (check-type registry skill-registry)
  (unless (and skill-id (symbolp skill-id))
    (error 'invalid-skill-selection
           :reason (format nil "Skill id must be a non-nil symbol, got ~S." skill-id)))
  (or (skill-registry-find registry skill-id)
      (error 'unknown-skill :skill-id skill-id)))

;;; Skill selection and prompt rendering

(defun %skill-score (skill prompt-lower)
  (let ((score 0))
    (dolist (keyword (%skill-keywords skill))
      (when (search (string-downcase (symbol-name keyword)) prompt-lower)
        (incf score 2)))
    (when (search (string-downcase (symbol-name (skill-id skill))) prompt-lower)
      (incf score))
    (let ((name-lower (string-downcase (skill-name skill))))
      (when (and (plusp (length name-lower))
                 (search name-lower prompt-lower))
        (incf score)))
    score))

(defun %skill-selection-query (task-context)
  (cond ((stringp task-context) task-context)
        ((null task-context) "")
        ((and (listp task-context)
              (handler-case (evenp (length task-context)) (type-error () nil)))
         (or (getf task-context :query) ""))
        (t (format nil "~A" task-context))))

(defun select-skills (registry prompt &rest arguments)
  "Select skills from REGISTRY relevant to PROMPT or TASK-CONTEXT.

Existing two-argument callers receive deterministic keyword/id/name ranking
with optional :LIMIT keyword. RFC-0022 callers may pass an explicit CANDIDATES
list as the third positional argument."
  (check-type registry skill-registry)
  (let* ((candidates-supplied-p
           (and arguments
                (listp (first arguments))
                (not (keywordp (first arguments)))))
         (limit (cond (candidates-supplied-p (getf arguments :limit))
                      ((and arguments
                            (handler-case (evenp (length arguments))
                              (type-error () nil)))
                       (getf arguments :limit))
                      (t (getf arguments :limit)))))
    (when (and limit (not (and (integerp limit) (plusp limit))))
      (error 'invalid-skill-selection
             :reason (format nil "Selection limit must be NIL or a positive integer, got ~S."
                             limit)))
    (if candidates-supplied-p
        (let* ((query-lower (string-downcase
                             (%skill-selection-query prompt)))
               (skills
                 (loop for candidate in (first arguments)
                       for skill = (cond ((typep candidate 'skill) candidate)
                                         ((and (listp candidate)
                                               (symbolp (first candidate)))
                                          (skill-registry-find
                                           registry (first candidate)))
                                         (t nil))
                       when (and skill (eq (skill-status skill) :active))
                         collect skill))
               (entries
                 (loop for skill in skills
                       for index from 0
                       for score = (%skill-score skill query-lower)
                       when (or (zerop (length query-lower))
                                (plusp score))
                         collect (list score index skill))))
          (let* ((ordered (stable-sort (nreverse entries) #'> :key #'first))
                 (matches (mapcar #'third ordered)))
            (if limit
                (subseq matches 0 (min limit (length matches)))
                matches)))
        (progn
          (unless (stringp prompt)
            (error 'invalid-skill-selection
                   :reason (format nil "Selection prompt must be a string, got ~S."
                                   prompt)))
          (let ((prompt-lower (string-downcase prompt))
                (index 0)
                (entries '()))
            (dolist (skill (skill-registry-skills registry))
              (let ((score (%skill-score skill prompt-lower)))
                (when (plusp score)
                  (push (list score index skill) entries)))
              (incf index))
            (let* ((ordered (stable-sort (nreverse entries) #'> :key #'first))
                   (matches (mapcar #'third ordered)))
              (if limit
                  (subseq matches 0 (min limit (length matches)))
                  matches)))))))

(defgeneric select-skill (selector task-context &optional candidates)
  (:documentation "Select a skill for TASK-CONTEXT from SELECTOR or CANDIDATES."))

(defmethod select-skill ((selector skill-registry) task-context
                         &optional candidates)
  (if candidates
      (first (select-skills selector task-context candidates))
      (progn
        (unless (stringp task-context)
          (error 'invalid-skill-selection
                 :reason (format nil "Selection prompt must be a string, got ~S."
                                 task-context)))
        (first (select-skills selector task-context :limit 1)))))

(defmethod select-skill (selector task-context &optional candidates)
  (declare (ignore selector))
  (or (first (select-skills (make-skill-registry
                             :skills (remove-if-not
                                      (lambda (candidate)
                                        (typep candidate 'skill))
                                      candidates))
                            (%skill-selection-query task-context)
                            :limit 1))
      nil))

(defun render-skill-prompt (skill prompt)
  "Return PROMPT prefixed with SKILL's name and instructions."
  (check-type skill skill)
  (unless (stringp prompt)
    (error 'invalid-skill-selection
           :reason (format nil "Skill prompt must be a string, got ~S." prompt)))
  (format nil "Skill: ~A~%~A~%~%~A"
          (skill-name skill)
          (skill-instructions skill)
          prompt))
