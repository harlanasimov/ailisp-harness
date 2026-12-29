(in-package #:ailh-skills)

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
                        :instructions-file :metadata :version :status
                        :status-reason :category :categories :tags :inputs
                        :outputs :tools :workflow :workflows :dependencies
                        :requirements :constraints :quality-criteria :quality
                        :failure-handling :security :security-requirements
                        :package-id :package-version :content-hash :provenance))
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
        (let* ((raw-instructions
                 (if instructions-supplied
                     (getf form :instructions)
                     (%read-skill-instructions-file descriptor-pathname
                                                    (getf form :instructions-file))))
               (instructions
                 (if (and (listp raw-instructions)
                          raw-instructions
                          (every #'stringp raw-instructions))
                     (with-output-to-string (stream)
                       (loop for line in raw-instructions
                             for first = t then nil
                             unless first do (terpri stream)
                             do (write-string line stream)))
                     raw-instructions)))
          (handler-case
              (make-skill
               :id id
               :name (if (%plist-has-key-p form :name)
                         (getf form :name)
                         (symbol-name id))
               :description (getf form :description "")
               :instructions instructions
               :keywords (getf form :keywords nil)
               :metadata (getf form :metadata nil)
               :version (or (getf form :version) "1.0.0")
               :status (or (getf form :status) :active)
               :status-reason (getf form :status-reason)
               :category (or (getf form :category) (getf form :categories))
               :tags (getf form :tags)
               :input-schema (getf form :inputs)
               :output-schema (getf form :outputs)
               :tools (getf form :tools)
               :workflows
               (let ((workflow (getf form :workflow)))
                 (if workflow
                     (if (listp workflow) workflow (list workflow))
                     (getf form :workflows)))
               :dependencies (getf form :dependencies)
               :requirements (getf form :requirements)
               :constraints (getf form :constraints)
               :quality-criteria (or (getf form :quality-criteria)
                                     (getf form :quality))
               :failure-handling (getf form :failure-handling)
               :security-requirements (or (getf form :security-requirements)
                                          (getf form :security))
               :package-id (getf form :package-id)
               :package-version (getf form :package-version)
               :content-hash (getf form :content-hash)
               :provenance (getf form :provenance))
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
     :version (if (string= (skill-version skill) "1.0.0")
                  +definition-default-version+
                  (skill-version skill))
     :schema :skill-v1
     :source (or (getf metadata :source) :builtin)
     :owner :skills
     :status :active
     :metadata metadata
     :content (list :id (skill-id skill)
                    :name (skill-name skill)
                    :version (skill-version skill)
                    :status (skill-status skill)
                    :description (skill-description skill)
                    :instructions (skill-instructions skill)
                    :keywords (skill-keywords skill)
                    :category (skill-category skill)
                    :tags (skill-tags skill)
                    :metadata metadata))))
