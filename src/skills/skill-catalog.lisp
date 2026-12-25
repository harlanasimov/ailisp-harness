(in-package #:ailh-skills)

;;; Layered skill discovery and durable catalog

(defun %default-skill-layer-priority (name)
  (let ((key (cond
               ((keywordp name) name)
               ((symbolp name) (intern (string-upcase (symbol-name name)) :keyword))
               ((stringp name) (intern (string-upcase name) :keyword))
               (t nil))))
    (case key
      (:bundled 0)
      (:user 10)
      (:local 20)
      (:project 30)
      (otherwise 100))))

(defclass skill-layer ()
  ((name :initarg :name
         :reader skill-layer-name)
   (directory :initarg :directory
              :reader skill-layer-directory)
   (priority :initarg :priority
             :reader skill-layer-priority))
  (:documentation "One named skill discovery layer with deterministic override priority."))

(defun make-skill-layer (&key name directory (priority nil priority-supplied-p))
  "Create a validated SKILL-LAYER.

Standard layer priorities are :BUNDLED 0, :USER 10, :LOCAL 20, :PROJECT 30;
unknown names default to 100 unless PRIORITY is supplied."
  (flet ((invalid (reason)
           (error 'invalid-skill-layer :reason reason)))
    (unless (or (and name (symbolp name))
                (and (stringp name) (plusp (length name))))
      (invalid (format nil "Skill layer name must be a non-nil symbol or non-empty string, got ~S."
                       name)))
    (unless (or (and (stringp directory) (plusp (length directory)))
                (pathnamep directory))
      (invalid (format nil "Skill layer directory must be a non-empty string or pathname, got ~S."
                       directory)))
    (let ((effective-directory
            (handler-case (uiop:ensure-directory-pathname directory)
              (error (condition)
                (invalid (format nil "Invalid skill layer directory ~S: ~A"
                                 directory condition)))))
          (effective-priority
            (if priority-supplied-p
                priority
                (%default-skill-layer-priority name))))
      (unless (integerp effective-priority)
        (invalid (format nil "Skill layer priority must be an integer, got ~S."
                         effective-priority)))
      (make-instance 'skill-layer
                     :name name
                     :directory effective-directory
                     :priority effective-priority))))

(defclass skill-catalog ()
  ((layers :initform '()
           :accessor %skill-catalog-layers)
   (registry :initarg :registry
             :reader %skill-catalog-registry)
   (scope :initarg :scope
          :initform nil
          :reader skill-catalog-scope)
   (revision :initform 1
             :accessor %skill-catalog-revision)
   (provenance :initform (make-hash-table :test #'eq)
               :reader %skill-catalog-provenance))
  (:documentation "Layered, scoped skill catalog with revisioned visibility.

Layers are scanned from highest priority to lowest when resolving duplicate
skill ids. The catalog owns a SKILL-REGISTRY attached to its optional scope
and records the winning layer provenance per skill."))

(defun make-skill-catalog (&key layers scope)
  "Create an empty SKILL-CATALOG, optionally adding LAYERS and reloading."
  (when (and scope (not (typep scope 'scope)))
    (error 'invalid-skill-layer
           :reason (format nil "Skill catalog scope must be NIL or a SCOPE, got ~S."
                           scope)))
  (let ((catalog (make-instance 'skill-catalog
                                :scope scope
                                :registry (make-skill-registry :scope scope))))
    (dolist (layer layers catalog)
      (check-type layer skill-layer)
      (setf (%skill-catalog-layers catalog)
            (append (%skill-catalog-layers catalog) (list layer))))
    (setf (%skill-catalog-layers catalog)
          (stable-sort (%skill-catalog-layers catalog) #'<
                       :key #'skill-layer-priority))
    (when layers
      (skill-catalog-reload catalog))
    catalog))

(defun skill-catalog-layers (catalog)
  "Return CATALOG's layers from lowest to highest priority."
  (check-type catalog skill-catalog)
  (copy-list (%skill-catalog-layers catalog)))

(defgeneric skill-catalog-for-scope (catalog scope)
  (:documentation "Return a skill catalog view for SCOPE.

The default method copies CATALOG's layers and materializes scoped :SKILL
contributions from CATALOG's scope that SCOPE cannot already see through its
lookup chain. When SCOPE is NIL, effective skills are copied locally. When
CATALOG is NIL, create an empty scoped catalog. Custom catalogs may specialize
this generic to preserve their implementation behavior."))

(defmethod skill-catalog-for-scope ((catalog skill-catalog) scope)
  (when scope
    (check-type scope scope))
  (if scope
      (progn
        (scope-copy-view-entries (skill-catalog-scope catalog) scope :skill)
        (make-skill-catalog
         :layers (skill-catalog-layers catalog)
         :scope scope))
      (let* ((result (make-skill-catalog :layers (skill-catalog-layers catalog)))
             (registry (skill-catalog-registry result)))
        (dolist (skill (skill-catalog-skills catalog) result)
          (when (skill-registry-find registry (skill-id skill))
            (skill-registry-remove registry (skill-id skill)))
          (skill-registry-register registry skill)))))

(defmethod skill-catalog-for-scope ((catalog null) scope)
  (when scope
    (check-type scope scope))
  (make-skill-catalog :scope scope))

(defun skill-catalog-registry (catalog)
  "Return CATALOG's current SKILL-REGISTRY."
  (check-type catalog skill-catalog)
  (%skill-catalog-registry catalog))

(defun skill-catalog-revision (catalog)
  "Return CATALOG's monotonic visibility revision."
  (check-type catalog skill-catalog)
  (%skill-catalog-revision catalog))

(defun skill-catalog-add-layer (catalog layer)
  "Add or replace LAYER by name, sort layers by priority, and return CATALOG."
  (check-type catalog skill-catalog)
  (check-type layer skill-layer)
  (setf (%skill-catalog-layers catalog)
        (remove (skill-layer-name layer) (%skill-catalog-layers catalog)
                :key #'skill-layer-name :test #'equal))
  (setf (%skill-catalog-layers catalog)
        (stable-sort (append (%skill-catalog-layers catalog) (list layer)) #'<
                     :key #'skill-layer-priority))
  (incf (%skill-catalog-revision catalog))
  catalog)

(defun skill-catalog-remove-layer (catalog name)
  "Remove layer NAME from CATALOG, increment revision, and return CATALOG."
  (check-type catalog skill-catalog)
  (let ((before (length (%skill-catalog-layers catalog))))
    (setf (%skill-catalog-layers catalog)
          (remove name (%skill-catalog-layers catalog)
                  :key #'skill-layer-name :test #'equal))
    (when (/= before (length (%skill-catalog-layers catalog)))
      (incf (%skill-catalog-revision catalog))))
  catalog)

(defun skill-catalog-reload (catalog)
  "Rescan all layers, rebuild the local registry, and return CATALOG.

Higher-priority layers override lower-priority layers for the same skill id.
Duplicate skill ids within a single layer signal DUPLICATE-SKILL."
  (check-type catalog skill-catalog)
  (let ((winners (make-hash-table :test #'eq))
        (provenance (make-hash-table :test #'eq)))
    (dolist (layer (%skill-catalog-layers catalog))
      (let ((seen-in-layer (make-hash-table :test #'eq)))
        (dolist (file (discover-skill-files (skill-layer-directory layer)))
          (let* ((skill (load-skill-file file))
                 (id (skill-id skill)))
            (when (nth-value 1 (gethash id seen-in-layer))
              (error 'duplicate-skill :skill-id id))
            (setf (gethash id seen-in-layer) t
                  (gethash id winners) skill
                  (gethash id provenance) (skill-layer-name layer))))))
    (let* ((ids (sort (loop for id being the hash-keys of winners collect id)
                      #'string< :key #'symbol-name))
           (registry (make-skill-registry :scope (skill-catalog-scope catalog))))
      (dolist (id ids)
        (skill-registry-register registry (gethash id winners)))
      (setf (slot-value catalog 'registry) registry
            (slot-value catalog 'provenance) provenance)
      (incf (%skill-catalog-revision catalog))
      catalog)))

(defun skill-catalog-invalidate (catalog)
  "Invalidate CATALOG visibility state by incrementing its revision."
  (check-type catalog skill-catalog)
  (incf (%skill-catalog-revision catalog))
  catalog)

(defun skill-catalog-skills (catalog)
  "Return effective skills in CATALOG's registry, including scoped contributions."
  (skill-registry-skills (skill-catalog-registry catalog)))

(defun skill-catalog-ids (catalog)
  "Return effective skill ids in CATALOG."
  (mapcar #'skill-id (skill-catalog-skills catalog)))

(defun skill-catalog-find (catalog skill-id)
  "Return SKILL-ID from CATALOG's effective registry, or NIL."
  (skill-registry-find (skill-catalog-registry catalog) skill-id))

(defun skill-catalog-layer-of (catalog skill-id)
  "Return the winning layer name for SKILL-ID, or NIL."
  (check-type catalog skill-catalog)
  (values (gethash skill-id (%skill-catalog-provenance catalog))))

(defun render-skill-catalog (catalog)
  "Render the model-facing skill catalog summary (metadata only, lazy loading)."
  (check-type catalog skill-catalog)
  (let ((skills (skill-catalog-skills catalog)))
    (with-output-to-string (stream)
      (format stream "Available skills (load full instructions with the skill tool):~%")
      (if (null skills)
          (format stream "  (none)~%")
          (dolist (skill skills)
            (format stream "- ~A: ~A~@[ — ~A~]~@[ [keywords: ~{~A~^, ~}]~]~%"
                    (skill-id skill)
                    (skill-name skill)
                    (let ((description (skill-description skill)))
                      (and (plusp (length description)) description))
                    (mapcar (lambda (keyword) (string-downcase (symbol-name keyword)))
                            (skill-keywords skill))))))))

(defun skill-catalog-message (catalog)
  "Return a system MESSAGE containing the model-facing catalog summary."
  (check-type catalog skill-catalog)
  (make-system-message (render-skill-catalog catalog)))

(defun %skill-catalog-digest (catalog)
  (let ((ids (mapcar #'symbol-name (skill-catalog-ids catalog))))
    (format nil "skill-catalog-rev-~D-~{~A~^,~}"
            (skill-catalog-revision catalog)
            ids)))

(defun %latest-skill-catalog-instruction (target)
  (let ((found nil))
    (dolist (event (%skill-log-events target) found)
      (when (and (typep event 'instruction-event)
                 (equal "skill-catalog" (instruction-event-source event)))
        (setf found event)))))

(defun skill-catalog-injected-p (catalog target)
  "Return true when TARGET's latest catalog instruction matches CATALOG's revision."
  (let ((event (%latest-skill-catalog-instruction target)))
    (and event
         (eql (getf (instruction-event-metadata event) :skill-catalog-revision)
              (skill-catalog-revision catalog))
         (equal (getf (instruction-event-metadata event) :skill-catalog-digest)
                (%skill-catalog-digest catalog)))))

(defun inject-skill-catalog (catalog target &key force)
  "Ensure TARGET (session log or handle) has the current model-facing catalog logged.

Appends an INSTRUCTION-EVENT when missing/stale or FORCE is true, superseding
the previous catalog instruction. Returns the current or newly appended event."
  (check-type catalog skill-catalog)
  (let* ((latest (%latest-skill-catalog-instruction target))
         (digest (%skill-catalog-digest catalog))
         (current-p
           (and latest
                (eql (getf (instruction-event-metadata latest)
                           :skill-catalog-revision)
                     (skill-catalog-revision catalog))
                (equal (getf (instruction-event-metadata latest)
                             :skill-catalog-digest)
                       digest))))
    (if (and current-p (not force))
        latest
        (let ((event
                (make-instruction-event
                 :source "skill-catalog"
                 :digest digest
                 :message (skill-catalog-message catalog)
                 :supersedes (when latest
                               (list (session-event-sequence latest)))
                 :metadata (list :skill-catalog-revision
                                 (skill-catalog-revision catalog)
                                 :skill-catalog-digest digest
                                 :skill-ids (copy-list (skill-catalog-ids catalog))))))
          (%append-skill-event target event :flush t)))))

(defun invalidate-skill-catalog-visibility (catalog target)
  "Invalidate CATALOG visibility and inject a fresh superseding catalog message."
  (skill-catalog-invalidate catalog)
  (inject-skill-catalog catalog target :force t))

;;; Lazy skill loader tool

(defun skill-loader-tool-definition ()
  "Return the TOOL-DEFINITION for the lazy :SKILL loader tool."
  (make-tool-definition
   :id :skill
   :description "Load skill instructions."
   :parameters (list (make-tool-parameter
                      :name :id
                      :type 'string
                      :required-p t))
   :side-effect-p nil))

(defun skill-loader-handler (catalog)
  "Return a tool handler that lazily resolves a skill id from CATALOG."
  (check-type catalog skill-catalog)
  (lambda (arguments execution-context)
    (declare (ignore execution-context))
    (let ((raw (getf arguments :id)))
      (unless (stringp raw)
        (error 'invalid-skill-selection
               :reason (format nil "Skill loader id must be a string, got ~S." raw)))
      (let ((skill (find raw (skill-catalog-skills catalog)
                         :key (lambda (candidate)
                                (symbol-name (skill-id candidate)))
                         :test #'string-equal)))
        (unless skill
          (error 'unknown-skill :skill-id raw))
        (format nil "Skill: ~A~%~A"
                (skill-name skill)
                (skill-instructions skill))))))

(defun install-skill-loader (catalog registry &key scope)
  "Register the lazy :SKILL loader definition in REGISTRY and return the result."
  (check-type catalog skill-catalog)
  (tool-registry-register registry (skill-loader-tool-definition) :scope scope))
