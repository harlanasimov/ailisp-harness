(in-package #:ailh-skills)

;;; Skill model

(defclass skill ()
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
             :reader %skill-metadata))
  (:documentation "Reusable instruction bundle with keywords for deterministic selection."))

(defun make-skill (&key id (name nil name-supplied-p) (description "") instructions
                        keywords metadata)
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
      (let ((validated-keywords
              (%validate-symbol-list keywords "Skill keywords"
                                     (lambda (reason) (invalid reason))))
            (validated-metadata
              (%validate-metadata metadata (lambda (reason) (invalid reason)))))
        (make-instance 'skill
                       :id id
                       :name effective-name
                       :description (or description "")
                       :instructions instructions
                       :keywords validated-keywords
                       :metadata validated-metadata)))))

(defun skill-keywords (skill)
  "Return a fresh copy of SKILL's keyword symbols."
  (check-type skill skill)
  (copy-list (%skill-keywords skill)))

(defun skill-metadata (skill)
  "Return a fresh copy of SKILL's metadata plist."
  (check-type skill skill)
  (copy-list (%skill-metadata skill)))

;;; Skill registry

(defclass skill-registry ()
  ((skills :initform (make-hash-table :test #'eq)
           :reader %skill-registry-table)
   (order :initform '()
          :accessor %skill-registry-order)
   (scope :initarg :scope
          :initform nil
          :accessor %skill-registry-scope-slot))
  (:documentation "Registry of skills keyed by skill id in registration order.

An optional scope layers :SKILL contributions over local skills."))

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

(defun skill-registry-register (registry skill &key scope replace)
  "Register SKILL in REGISTRY and return SKILL.

With :SCOPE supplied register a reversible :SKILL contribution in that scope
and return its EFFECT instead; :REPLACE controls replacement of an existing
same-id contribution. Local registrations made while a resource owner is active
attach a reversible removal resource to that owner. Signal DUPLICATE-SKILL when
the local id is already registered."
  (check-type registry skill-registry)
  (check-type skill skill)
  (let ((id (skill-id skill)))
    (if scope
        (progn
          (check-type scope scope)
          (scope-register scope :skill id skill :replace replace))
        (progn
          (when (nth-value 1 (gethash id (%skill-registry-table registry)))
            (error 'duplicate-skill :skill-id id))
          (setf (gethash id (%skill-registry-table registry)) skill)
          (setf (%skill-registry-order registry)
                (append (%skill-registry-order registry) (list skill)))
          (when (current-resource-owner)
            (own-resource-in-current-owner
             (make-scope-resource
              (lambda ()
                (when (eq (gethash id (%skill-registry-table registry)) skill)
                  (remhash id (%skill-registry-table registry))
                  (setf (%skill-registry-order registry)
                        (remove skill (%skill-registry-order registry)
                                :test #'eq))))
              :description (format nil "skill ~S" id))))
          skill))))

(defun %scoped-skill (value skill-id)
  (unless (typep value 'skill)
    (error 'invalid-skill
           :reason (format nil "Scoped :SKILL contribution ~S is not a SKILL."
                           skill-id)))
  value)

(defun skill-registry-find (registry skill-id)
  "Return the skill with SKILL-ID in REGISTRY, or NIL.

Scoped :SKILL contributions override local skills."
  (check-type registry skill-registry)
  (let ((scope (skill-registry-scope registry)))
    (if (and scope (not (scope-disposed-p scope)))
        (multiple-value-bind (value found-p)
            (scope-find scope :skill skill-id)
          (if found-p
              (%scoped-skill value skill-id)
              (gethash skill-id (%skill-registry-table registry))))
        (gethash skill-id (%skill-registry-table registry)))))

(defun skill-registry-remove (registry skill-id)
  "Remove SKILL-ID from REGISTRY's local skills.

Return true when a skill was removed, NIL otherwise."
  (check-type registry skill-registry)
  (when (nth-value 1 (gethash skill-id (%skill-registry-table registry)))
    (remhash skill-id (%skill-registry-table registry))
    (setf (%skill-registry-order registry)
          (remove-if (lambda (skill) (eq skill-id (skill-id skill)))
                     (%skill-registry-order registry)))
    t))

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

(defun select-skills (registry prompt &key limit)
  "Select skills from REGISTRY relevant to PROMPT in deterministic order.

Scores combine keyword matches (weight 2), id substring matches, and name
substring matches. Ties preserve registration order. LIMIT, when non-NIL, must
be a positive integer capping the returned list."
  (check-type registry skill-registry)
  (unless (stringp prompt)
    (error 'invalid-skill-selection
           :reason (format nil "Selection prompt must be a string, got ~S." prompt)))
  (when (and limit (not (and (integerp limit) (plusp limit))))
    (error 'invalid-skill-selection
           :reason (format nil "Selection limit must be NIL or a positive integer, got ~S."
                           limit)))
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
          matches))))

(defun select-skill (registry prompt)
  "Return the highest-scoring skill for PROMPT, or NIL when none matches."
  (first (select-skills registry prompt :limit 1)))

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

;;; Skill descriptor loading

(defun %invalid-descriptor (reason)
  (error 'invalid-skill-descriptor :reason reason))

(defun %descriptor-directory (pathname)
  (make-pathname :name nil :type nil :defaults pathname))

(defun %safe-instructions-filename-p (filename)
  (and (stringp filename)
       (plusp (length filename))
       (not (string= filename "."))
       (not (string= filename ".."))
       (not (find #\/ filename))
       (not (find #\\ filename))
       (not (find #\Null filename))))

(defun %read-skill-descriptor-form (pathname)
  (handler-case
      (with-open-file (stream pathname :direction :input :external-format :utf-8)
        (handler-case
            (let ((*read-eval* nil)
                  (*package* (find-package '#:ailh-skills))
                  (*readtable* (copy-readtable nil))
                  (eof (gensym "EOF")))
              (let ((form (read stream nil eof)))
                (when (eq form eof)
                  (%invalid-descriptor "Skill descriptor file is empty."))
                (let ((trailing (read stream nil eof)))
                  (unless (eq trailing eof)
                    (%invalid-descriptor "Skill descriptor contains trailing data.")))
                form))
          (invalid-skill-descriptor (condition)
            (error condition))
          (error (condition)
            (%invalid-descriptor
             (format nil "Could not parse skill descriptor ~A: ~A" pathname condition)))))
    (file-error (condition)
      (error 'skill-load-error
             :pathname pathname
             :reason (format nil "~A" condition)))))

(defun %read-skill-instructions-file (descriptor-pathname filename)
  (unless (%safe-instructions-filename-p filename)
    (%invalid-descriptor
     (format nil "Instructions file must be a safe relative filename, got ~S." filename)))
  (let ((path (merge-pathnames filename (%descriptor-directory descriptor-pathname))))
    (handler-case
        (%read-utf8-file path)
      (file-error (condition)
        (error 'skill-load-error
               :pathname path
               :reason (format nil "~A" condition))))))

(defun %skill-from-descriptor (form descriptor-pathname)
  (unless (%plist-p form)
    (%invalid-descriptor
     (format nil "Skill descriptor must be a property list, got ~S." form)))
  (let ((allowed-keys '(:id :name :description :keywords :instructions
                        :instructions-file :metadata))
        (seen '()))
    (loop for (key nil) on form by #'cddr
          do (unless (and key (symbolp key))
               (%invalid-descriptor
                (format nil "Skill descriptor key ~S must be a non-nil symbol." key)))
             (unless (member key allowed-keys :test #'eq)
               (%invalid-descriptor
                (format nil "Unknown skill descriptor key ~S." key)))
             (when (member key seen :test #'eq)
               (%invalid-descriptor
                (format nil "Duplicate skill descriptor key ~S." key)))
             (push key seen))
    (let ((id (getf form :id)))
      (unless (and id (symbolp id))
        (%invalid-descriptor
         (format nil "Skill descriptor :ID must be a non-nil symbol, got ~S." id)))
      (let ((instructions-supplied (%plist-has-key-p form :instructions))
            (file-supplied (%plist-has-key-p form :instructions-file)))
        (when (and instructions-supplied file-supplied)
          (%invalid-descriptor
           "Skill descriptor must specify either :INSTRUCTIONS or :INSTRUCTIONS-FILE, not both."))
        (unless (or instructions-supplied file-supplied)
          (%invalid-descriptor
           "Skill descriptor must specify :INSTRUCTIONS or :INSTRUCTIONS-FILE."))
        (let ((instructions
                (if instructions-supplied
                    (getf form :instructions)
                    (%read-skill-instructions-file descriptor-pathname
                                                   (getf form :instructions-file)))))
          (handler-case
              (make-skill
               :id id
               :name (if (%plist-has-key-p form :name)
                         (getf form :name)
                         (symbol-name id))
               :description (getf form :description "")
               :instructions instructions
               :keywords (getf form :keywords nil)
               :metadata (getf form :metadata nil))
            (invalid-skill (condition)
              (%invalid-descriptor
               (format nil "~A" (invalid-skill-reason condition))))))))))

(defun load-skill-file (pathname)
  "Load and validate one SKILL from a descriptor file.

Descriptors are property lists read with *READ-EVAL* disabled. They require
:ID and exactly one of :INSTRUCTIONS or :INSTRUCTIONS-FILE, plus optional
:NAME, :DESCRIPTION, :KEYWORDS, and :METADATA."
  (unless (or (stringp pathname) (pathnamep pathname))
    (error 'skill-load-error
           :pathname pathname
           :reason "Skill descriptor path must be a string or pathname."))
  (let ((path (handler-case (pathname pathname)
                (error (condition)
                  (error 'skill-load-error
                         :pathname pathname
                         :reason (format nil "~A" condition))))))
    (%skill-from-descriptor (%read-skill-descriptor-form path) path)))

(defun discover-skill-files (directory)
  "Discover skill.sexp files in immediate subdirectories of DIRECTORY.

Return descriptor pathnames sorted by namestring, or NIL when DIRECTORY does
not exist or has no descriptors."
  (unless (or (stringp directory) (pathnamep directory))
    (error 'skill-load-error
           :pathname directory
           :reason "Skill directory must be a string or pathname."))
  (handler-case
      (let ((root (uiop:ensure-directory-pathname directory)))
        (if (probe-file root)
            (let ((files
                    (loop for subdirectory in (uiop:subdirectories root)
                          for manifest = (merge-pathnames "skill.sexp" subdirectory)
                          when (probe-file manifest)
                            collect manifest)))
              (sort files #'string< :key #'namestring))
            '()))
    (skill-load-error (condition)
      (error condition))
    (error (condition)
      (error 'skill-load-error
             :pathname directory
             :reason (format nil "~A" condition)))))

(defun load-skill-registry (directory &key (registry (make-skill-registry)))
  "Discover and load skills under DIRECTORY into REGISTRY and return REGISTRY.

Skills are registered sorted by skill id for deterministic order."
  (check-type registry skill-registry)
  (let* ((files (discover-skill-files directory))
         (skills (sort (mapcar #'load-skill-file files) #'string<
                       :key (lambda (skill) (symbol-name (skill-id skill))))))
    (dolist (skill skills registry)
      (skill-registry-register registry skill))))

;;; Skill registry in kernel context

(defun context-skill-registry (context)
  "Return the skill registry resolved for CONTEXT.
Signal SKILL-REGISTRY-MISSING when no registry is available."
  (check-type context context)
  (multiple-value-bind (registry found-p)
      (context-resolve-service context :skill-registry)
    (if found-p registry (error 'skill-registry-missing))))

(defun install-skill-registry (context registry)
  "Install REGISTRY as CONTEXT's :SKILL-REGISTRY service and return REGISTRY."
  (check-type context context)
  (check-type registry skill-registry)
  (context-install-service context :skill-registry registry)
  registry)

(defun context-skill-catalog (context)
  "Return the skill catalog resolved for CONTEXT, or NIL when absent."
  (check-type context context)
  (multiple-value-bind (catalog found-p)
      (context-resolve-service context :skill-catalog)
    (and found-p (typep catalog 'skill-catalog) catalog)))

(defun install-skill-catalog (context catalog)
  "Install CATALOG as CONTEXT's :SKILL-CATALOG service and return CATALOG."
  (check-type context context)
  (check-type catalog skill-catalog)
  (context-install-service context :skill-catalog catalog)
  catalog)

(defmethod definition-descriptor-of ((skill skill))
  (let ((metadata (skill-metadata skill)))
    (make-definition-descriptor
     :id (skill-id skill)
     :kind :skill
     :version +definition-default-version+
     :schema :skill-v1
     :source (or (getf metadata :source) :builtin)
     :owner :skills
     :status :active
     :metadata metadata
     :content (list :id (skill-id skill)
                    :name (skill-name skill)
                    :description (skill-description skill)
                    :instructions (skill-instructions skill)
                    :keywords (skill-keywords skill)
                    :metadata metadata))))
