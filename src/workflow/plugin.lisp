(in-package #:ailh-workflow)

;;; Workflow registry core plugin

(defparameter +workflow-registry-service-contract-version+ "1.0"
  "Contract version for the :WORKFLOW-REGISTRY service.")

(defparameter +workflow-service-contract-version+ "1.0"
  "Contract version for the :WORKFLOW-SERVICE service.")

(defparameter +workflow-plugin-max-descriptor-bytes+ (* 1024 1024)
  "Maximum size in bytes accepted for one workflow.sexp descriptor.")

(defun %workflow-plugin-invalid (reason)
  (error 'invalid-workflow :reason reason))

(defun %workflow-plugin-proper-list-p (value)
  (and (%proper-list-p value) (evenp (length value))))

(defun %workflow-plugin-descriptor-keys
    (plist allowed description)
  (unless (%workflow-plugin-proper-list-p plist)
    (%workflow-plugin-invalid
     (format nil "~A must be an even-length property list, got ~S."
             description plist)))
  (loop for (key nil) on plist by #'cddr
        do (unless (keywordp key)
             (%workflow-plugin-invalid
              (format nil "~A key ~S must be a keyword." description key)))
           (unless (member key allowed :test #'eq)
             (%workflow-plugin-invalid
              (format nil "Unknown ~A key ~S." description key))))
  plist)

(defun %workflow-plugin-descriptor-symbol (value description)
  (cond
    ((keywordp value) value)
    ((symbolp value)
     (intern (string-upcase (symbol-name value)) :keyword))
    ((stringp value)
     (let ((trimmed (string-left-trim ":" value)))
       (unless (plusp (length trimmed))
         (%workflow-plugin-invalid
          (format nil "~A must be a non-empty symbol or string, got ~S."
                  description value)))
       (intern (string-upcase trimmed) :keyword)))
    (t
     (%workflow-plugin-invalid
      (format nil "~A must be a symbol or string, got ~S." description value)))))

(defun %workflow-plugin-description (value description)
  (unless (stringp value)
    (%workflow-plugin-invalid
     (format nil "~A must be a string, got ~S." description value)))
  value)

(defun %workflow-plugin-step-from-descriptor (step)
  (%workflow-plugin-descriptor-keys
   step '(:id :description :prompt :skill-id :max-turns :metadata)
   "Workflow step descriptor")
  (let ((prompt (getf step :prompt)))
    (unless (and (stringp prompt) (plusp (length prompt)))
      (%workflow-plugin-invalid
       "Workflow step :PROMPT must be a non-empty string."))
    (make-workflow-step
     :id (let ((id (getf step :id)))
           (unless id
             (%workflow-plugin-invalid "Workflow step :ID is required."))
           (%workflow-plugin-descriptor-symbol id "Workflow step :ID"))
     :description (%workflow-plugin-description
                   (getf step :description "") "Workflow step description")
     :prompt prompt
     :skill-id (let ((skill-id (getf step :skill-id)))
                 (and skill-id
                      (%workflow-plugin-descriptor-symbol
                       skill-id "Workflow step :SKILL-ID")))
     :max-turns (getf step :max-turns)
     :metadata (let ((metadata (getf step :metadata)))
                 (unless (or (null metadata)
                             (%workflow-plugin-proper-list-p metadata))
                   (%workflow-plugin-invalid
                    "Workflow step :METADATA must be a property list."))
                 metadata))))

(defun %workflow-plugin-from-descriptor (descriptor)
  (%workflow-plugin-descriptor-keys
   descriptor '(:id :description :steps :metadata :max-turns)
   "Workflow descriptor")
  (let ((steps (getf descriptor :steps)))
    (unless (and (%proper-list-p steps) steps)
      (%workflow-plugin-invalid
       "Workflow :STEPS must be a non-empty list of step descriptors."))
    (make-workflow
     :id (let ((id (getf descriptor :id)))
           (unless id
             (%workflow-plugin-invalid "Workflow :ID is required."))
           (%workflow-plugin-descriptor-symbol id "Workflow :ID"))
     :description (%workflow-plugin-description
                   (getf descriptor :description "") "Workflow :DESCRIPTION")
     :steps (mapcar #'%workflow-plugin-step-from-descriptor steps)
     :metadata (let ((metadata (getf descriptor :metadata)))
                 (unless (or (null metadata)
                             (%workflow-plugin-proper-list-p metadata))
                   (%workflow-plugin-invalid
                    "Workflow :METADATA must be a property list."))
                 metadata)
     :max-turns (getf descriptor :max-turns))))

(defun %workflow-plugin-read-descriptor (pathname)
  (handler-case
      (with-open-file (stream pathname
                              :direction :input
                              :external-format :utf-8)
        (let ((file-length (file-length stream)))
          (when (> file-length +workflow-plugin-max-descriptor-bytes+)
            (%workflow-plugin-invalid
             (format nil "Workflow descriptor ~A exceeds ~D bytes."
                     (namestring pathname)
                     +workflow-plugin-max-descriptor-bytes+)))
          (with-standard-io-syntax
            (let ((*read-eval* nil)
                  (*package* (find-package '#:keyword))
                  (*readtable* (copy-readtable nil))
                  (eof (gensym "EOF")))
              (let ((form (read stream nil eof)))
                (when (eq form eof)
                  (%workflow-plugin-invalid
                   (format nil "Workflow descriptor ~A is empty."
                           (namestring pathname))))
                (unless (eq (read stream nil eof) eof)
                  (%workflow-plugin-invalid
                   (format nil "Workflow descriptor ~A has trailing data."
                           (namestring pathname))))
                (%workflow-plugin-from-descriptor form))))))
    (invalid-workflow (condition)
      (error condition))
    (error (condition)
      (%workflow-plugin-invalid
       (format nil "Could not read workflow descriptor ~A: ~A"
               (namestring pathname) condition)))))

(defun %workflow-plugin-discover-files (directory)
  (unless (or (stringp directory) (pathnamep directory))
    (%workflow-plugin-invalid
     (format nil "Workflow directory must be a string or pathname, got ~S."
             directory)))
  (handler-case
      (let ((root (uiop:ensure-directory-pathname directory)))
        (if (probe-file root)
            (sort (loop for subdirectory in (uiop:subdirectories root)
                        for manifest = (merge-pathnames "workflow.sexp"
                                                        subdirectory)
                        when (probe-file manifest)
                          collect manifest)
                  #'string< :key #'namestring)
            '()))
    (invalid-workflow (condition)
      (error condition))
    (error (condition)
      (%workflow-plugin-invalid
       (format nil "Could not scan workflow directory ~A: ~A"
               directory condition)))))

(defun %workflow-plugin-load-registry (directories registry)
  (check-type registry workflow-registry)
  (let ((normalized '()))
    (dolist (directory directories)
      (unless (or (stringp directory) (pathnamep directory))
        (%workflow-plugin-invalid
         (format nil "Workflow directory must be a string or pathname, got ~S."
                 directory)))
      (unless (member directory normalized :test #'equal)
        (setf normalized (append normalized (list directory)))))
    (dolist (directory normalized registry)
      (dolist (file (%workflow-plugin-discover-files directory))
        (let ((workflow (%workflow-plugin-read-descriptor file)))
          (ailh-kernel:with-cleanup-errors-ignored
             (workflow-registry-remove registry (workflow-id workflow)))
          (workflow-registry-register registry workflow))))))

(defclass workflow-registry-core-plugin (plugin)
  ((registry :initarg :registry :initform nil
             :accessor workflow-registry-plugin-registry)
   (created-p :initform nil
              :accessor %workflow-registry-plugin-created-p)
   (service :initarg :service :initform nil
            :accessor workflow-registry-plugin-service)
   (effect-pipeline :initform nil
                    :accessor %workflow-registry-plugin-effect-pipeline)
   (effect-handler :initform nil
                   :accessor %workflow-registry-plugin-effect-handler))
  (:documentation "Core plugin providing the :WORKFLOW-REGISTRY service.

The plugin reuses an injected or already-published WORKFLOW-REGISTRY, safely
loads configured workflow descriptor directories, publishes the service with
scope-owned cleanup, and reports descriptor counts in diagnostics."))

(defmethod plugin-config-spec ((plugin workflow-registry-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :workflow-directories
                          :type '(or null list)
                          :default nil)))

(defun %workflow-plugin-optional-service (context service-id)
  (handler-case
      (multiple-value-bind (value found-p)
          (context-resolve-service context service-id)
        (and found-p value))
    (error () nil)))

(defun make-workflow-registry-core-plugin
    (&key (id :core/workflow) (version +ailisp-harness-version+)
          registry service
          (workflow-directories nil workflow-directories-supplied-p))
  "Create the built-in core workflow registry and service plugin."
  (when (and registry (not (typep registry 'workflow-registry)))
    (%workflow-plugin-invalid
     (format nil "Workflow registry plugin requires a WORKFLOW-REGISTRY, got ~S."
             registry)))
  (when (and service (not (typep service 'workflow-service)))
    (%workflow-plugin-invalid
     (format nil "Workflow plugin requires a WORKFLOW-SERVICE, got ~S." service)))
  (make-instance 'workflow-registry-core-plugin
                 :id id
                 :name "Core workflow registry and service plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :registry registry
                 :service service
                 :config
                 (when workflow-directories-supplied-p
                   (list :workflow-directories
                         (copy-tree workflow-directories)))
                 :provided-services
                 (list (list :id :workflow-registry
                             :version
                             +workflow-registry-service-contract-version+)
                       (list :id :workflow-service
                             :version
                             +workflow-service-contract-version+))))

(defmethod plugin-initialize ((plugin workflow-registry-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-activate ((plugin workflow-registry-core-plugin) context)
  (let* ((directories (or (plugin-config-value plugin :workflow-directories)
                          '()))
         (registry (or (workflow-registry-plugin-registry plugin)
                       (make-workflow-registry))))
    (unless (typep registry 'workflow-registry)
      (%workflow-plugin-invalid
       (format nil "Workflow registry plugin requires a WORKFLOW-REGISTRY, got ~S."
               registry)))
    (%workflow-plugin-load-registry directories registry)
    (let* ((kernel (and (typep context 'context) (context-kernel context)))
           (pipeline (or (and kernel
                              (ailh-kernel:kernel-effect-pipeline kernel))
                         nil))
           (task-service (%workflow-plugin-optional-service context :task-service))
           (security-manager (%workflow-plugin-optional-service context :security-manager))
           (security-pipeline (%workflow-plugin-optional-service context :security-pipeline))
           (skill-registry (%workflow-plugin-optional-service context :skill-registry))
           (service
             (or (workflow-registry-plugin-service plugin)
                 (make-workflow-service
                  :legacy-registry registry
                  :event-log (getf (handler-case (context-metadata context)
                                     (error () nil)) :workflow-event-log)
                  :task-service (and (typep task-service 'task-service)
                                     task-service)
                  :security-manager (and (typep security-manager 'security-manager)
                                         security-manager)
                  :security-pipeline (and (typep security-pipeline
                                                 'security-pipeline-service)
                                          security-pipeline)
                  :skill-registry (and (typep skill-registry 'skill-registry)
                                       skill-registry)
                  :effect-pipeline pipeline))))
      (setf (workflow-registry-plugin-registry plugin) registry
            (workflow-registry-plugin-service plugin) service
            (%workflow-registry-plugin-created-p plugin) t)
      (plugin-provide-service :workflow-registry
                              :value registry
                              :scope :singleton
                              :contract-version
                              +workflow-registry-service-contract-version+)
      (plugin-provide-service :workflow-service
                              :value service
                              :scope :singleton
                              :contract-version
                              +workflow-service-contract-version+)
      (when (typep (workflow-service-effect-pipeline service) 'effect-pipeline)
        (setf (%workflow-registry-plugin-effect-pipeline plugin)
              (workflow-service-effect-pipeline service)
              (%workflow-registry-plugin-effect-handler plugin)
              (install-workflow-activity-effect-handler
               (workflow-service-effect-pipeline service)
               service
               :owner (plugin-id plugin))))
      (diagnostics-emit context :info
                        (format nil "Workflow core plugin ~S started."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :workflow-registry
                                    :service-ids '(:workflow-registry :workflow-service)
                                    :workflow-count
                                    (length (workflow-registry-ids registry))
                                    :workflow-ids
                                    (mapcar (lambda (id)
                                              (intern (string-upcase
                                                       (symbol-name id))
                                                      :keyword))
                                            (workflow-registry-ids registry))
                                    :directories
                                    (mapcar (lambda (directory)
                                              (if (stringp directory)
                                                  directory
                                                  (namestring directory)))
                                            directories))))
    plugin))

(defun %workflow-plugin-uninstall-effect-handler (plugin)
  (let ((pipeline (%workflow-registry-plugin-effect-pipeline plugin))
        (handler (%workflow-registry-plugin-effect-handler plugin)))
    (when (and pipeline handler)
      (uninstall-workflow-activity-effect-handler pipeline handler))
    (setf (%workflow-registry-plugin-effect-pipeline plugin) nil
          (%workflow-registry-plugin-effect-handler plugin) nil))
  plugin)

(defmethod plugin-stop ((plugin workflow-registry-core-plugin) context)
  (let ((registry (workflow-registry-plugin-registry plugin))
        (service (workflow-registry-plugin-service plugin)))
    (when (or registry service)
      (diagnostics-emit context :info
                        (format nil "Workflow core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :workflow-registry
                                    :service-ids '(:workflow-registry :workflow-service))))
    (%workflow-plugin-uninstall-effect-handler plugin)
    (setf (workflow-registry-plugin-registry plugin) nil
          (workflow-registry-plugin-service plugin) nil
          (%workflow-registry-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-unload ((plugin workflow-registry-core-plugin) context)
  (declare (ignore context))
  (%workflow-plugin-uninstall-effect-handler plugin)
  (setf (workflow-registry-plugin-registry plugin) nil
        (workflow-registry-plugin-service plugin) nil
        (%workflow-registry-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin workflow-registry-core-plugin) context)
  (let ((registry (workflow-registry-plugin-registry plugin))
        (service (workflow-registry-plugin-service plugin)))
    (if (and registry
             (typep registry 'workflow-registry)
             (eq (context-resolve-service context :workflow-registry) registry)
             service
             (typep service 'workflow-service)
             (eq (context-resolve-service context :workflow-service) service))
        :healthy
        :degraded)))
