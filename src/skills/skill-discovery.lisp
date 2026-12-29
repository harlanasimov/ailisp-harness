(in-package #:ailh-skills)

;;; RFC-0022 skill discovery, selection, compatibility, and context building

(defparameter +skill-default-instruction-budget+ 32768
  "Default maximum character budget for loaded skill instructions.")

(defparameter +skill-discovery-modes+
  '(:metadata :lexical :contextual :hybrid :semantic)
  "Supported RFC-0022 skill discovery modes.")

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (evenp (length value)) (type-error () nil))))

(defun %skill-context-value (context key &optional default)
  (cond ((null context) default)
        ((and (listp context) (%proper-plist-p context))
         (if (member key context) (getf context key) default))
        ((typep context 'skill-selection-request)
         (case key
           (:query (skill-selection-request-query context))
           (:required-tools (skill-selection-request-required-tools context))
           (:required-workflows (skill-selection-request-required-workflows context))
           (:capabilities (skill-selection-request-capabilities context))
           (:category (skill-selection-request-category context))
           (:tags (skill-selection-request-tags context))
           (:available-tools (skill-selection-request-available-tools context))
           (:available-workflows (skill-selection-request-available-workflows context))
           (:runtime-version (skill-selection-request-runtime-version context))
           (:max-instructions-chars
            (skill-selection-request-max-instructions-chars context))
           (otherwise default)))
        (t default)))

(defun %skill-context-key-supplied-p (context key)
  (and (listp context)
       (%proper-plist-p context)
       (not (null (member key context)))))

(defclass skill-selection-request ()
  ((query :initarg :query :initform nil :reader skill-selection-request-query)
   (required-tools :initarg :required-tools :initform nil
                   :reader skill-selection-request-required-tools)
   (required-workflows :initarg :required-workflows :initform nil
                       :reader skill-selection-request-required-workflows)
   (capabilities :initarg :capabilities :initform nil
                 :reader skill-selection-request-capabilities)
   (category :initarg :category :initform nil
             :reader skill-selection-request-category)
   (tags :initarg :tags :initform nil
         :reader skill-selection-request-tags)
   (max-results :initarg :max-results :initform nil
                :reader skill-selection-request-max-results)
   (mode :initarg :mode :initform :hybrid
         :reader skill-selection-request-mode)
   (policy :initarg :policy :initform nil
           :reader skill-selection-request-policy)
   (available-tools :initarg :available-tools :initform nil
                    :reader skill-selection-request-available-tools)
   (available-workflows :initarg :available-workflows :initform nil
                        :reader skill-selection-request-available-workflows)
   (available-capabilities :initarg :available-capabilities :initform nil
                           :reader skill-selection-request-available-capabilities)
   (runtime-version :initarg :runtime-version :initform nil
                    :reader skill-selection-request-runtime-version)
   (allow-non-active-p :initarg :allow-non-active-p :initform nil
                       :reader skill-selection-request-allow-non-active-p)
   (max-instructions-chars :initarg :max-instructions-chars :initform nil
                           :reader skill-selection-request-max-instructions-chars)
   (metadata :initarg :metadata :initform nil
             :reader skill-selection-request-metadata))
  (:documentation "Task context and constraints for RFC-0022 skill selection."))

(defun %validate-symbol-list-or-nil (value description)
  (unless (and (listp value)
               (every (lambda (item) (and item (symbolp item))) value))
    (error 'invalid-skill-selection
           :reason (format nil "~A must be a list of non-nil symbols, got ~S."
                           description value)))
  (copy-list value))

(defun make-skill-selection-request
    (&key query required-tools required-workflows capabilities category tags
          max-results (mode :hybrid) policy available-tools available-workflows
          available-capabilities runtime-version allow-non-active-p
          max-instructions-chars metadata)
  "Create and validate a SKILL-SELECTION-REQUEST."
  (unless (or (null query) (stringp query))
    (error 'invalid-skill-selection
           :reason "Skill selection query must be NIL or a string."))
  (unless (member mode +skill-discovery-modes+ :test #'eq)
    (error 'invalid-skill-selection
           :reason (format nil "Unsupported discovery mode ~S." mode)))
  (unless (or (null max-results)
              (and (integerp max-results) (plusp max-results)))
    (error 'invalid-skill-selection
           :reason "Selection max-results must be NIL or a positive integer."))
  (unless (or (null max-instructions-chars)
              (and (integerp max-instructions-chars)
                   (plusp max-instructions-chars)))
    (error 'invalid-skill-selection
           :reason "Instruction budget must be NIL or a positive integer."))
  (make-instance 'skill-selection-request
                 :query query
                 :required-tools
                 (%validate-symbol-list-or-nil required-tools "Required tools")
                 :required-workflows
                 (%validate-symbol-list-or-nil required-workflows
                                               "Required workflows")
                 :capabilities
                 (%validate-symbol-list-or-nil capabilities "Capabilities")
                 :category category
                 :tags (%validate-symbol-list-or-nil tags "Tags")
                 :max-results max-results
                 :mode mode
                 :policy (if policy (copy-list policy) nil)
                 :available-tools
                 (when available-tools
                   (%validate-symbol-list-or-nil available-tools "Available tools"))
                 :available-workflows
                 (when available-workflows
                   (%validate-symbol-list-or-nil available-workflows
                                                 "Available workflows"))
                 :available-capabilities
                 (when available-capabilities
                   (%validate-symbol-list-or-nil available-capabilities
                                                 "Available capabilities"))
                 :runtime-version runtime-version
                 :allow-non-active-p (not (null allow-non-active-p))
                 :max-instructions-chars max-instructions-chars
                 :metadata (if metadata (copy-list metadata) nil)))

(defun coerce-skill-selection-request (request)
  "Coerce REQUEST into a SKILL-SELECTION-REQUEST."
  (cond ((typep request 'skill-selection-request) request)
        ((null request) (make-skill-selection-request))
        ((stringp request) (make-skill-selection-request :query request))
        ((%proper-plist-p request)
         (apply #'make-skill-selection-request request))
        (t (error 'invalid-skill-selection
                  :reason (format nil "Cannot coerce skill selection request ~S."
                                  request)))))

(defclass skill-selection-result ()
  ((skill :initarg :skill :reader skill-selection-result-skill)
   (skill-id :initarg :skill-id :reader skill-selection-result-skill-id)
   (version :initarg :version :reader skill-selection-result-version)
   (score :initarg :score :initform 0 :reader skill-selection-result-score)
   (reasons :initarg :reasons :initform nil
            :reader skill-selection-result-reasons)
   (compatible-p :initarg :compatible-p :initform t
                 :reader skill-selection-result-compatible-p)
   (requirements-met-p :initarg :requirements-met-p :initform t
                       :reader skill-selection-result-requirements-met-p)
   (provenance :initarg :provenance :initform nil
               :reader skill-selection-result-provenance)
   (required-tools :initarg :required-tools :initform nil
                   :reader skill-selection-result-required-tools)
   (missing-tools :initarg :missing-tools :initform nil
                  :reader skill-selection-result-missing-tools)
   (required-workflows :initarg :required-workflows :initform nil
                       :reader skill-selection-result-required-workflows)
   (missing-workflows :initarg :missing-workflows :initform nil
                      :reader skill-selection-result-missing-workflows)
   (required-capabilities :initarg :required-capabilities :initform nil
                          :reader skill-selection-result-required-capabilities)
   (missing-capabilities :initarg :missing-capabilities :initform nil
                         :reader skill-selection-result-missing-capabilities)
   (metadata :initarg :metadata :initform nil
             :reader skill-selection-result-metadata))
  (:documentation "Ranked skill selection result with provenance and fit evidence."))

(defun skill-selection-result-plist (result)
  "Return a fresh plist representation of RESULT."
  (list :skill (skill-selection-result-skill result)
        :skill-id (skill-selection-result-skill-id result)
        :version (skill-selection-result-version result)
        :score (skill-selection-result-score result)
        :reasons (copy-list (skill-selection-result-reasons result))
        :compatible-p (skill-selection-result-compatible-p result)
        :requirements-met-p (skill-selection-result-requirements-met-p result)
        :provenance (skill-selection-result-provenance result)
        :missing-tools (copy-list (skill-selection-result-missing-tools result))
        :missing-workflows
        (copy-list (skill-selection-result-missing-workflows result))
        :missing-capabilities
        (copy-list (skill-selection-result-missing-capabilities result))))

(defclass skill-discovery-request (skill-selection-request)
  ((include-inactive-p :initarg :include-inactive-p :initform nil
                       :reader skill-discovery-request-include-inactive-p)
   (include-incompatible-p :initarg :include-incompatible-p :initform nil
                           :reader skill-discovery-request-include-incompatible-p)
   (discovery-mode :initarg :discovery-mode :initform :metadata
                   :reader skill-discovery-request-discovery-mode))
  (:documentation "RFC-0022 skill discovery request."))

(defun make-skill-discovery-request
    (&key query required-tools required-workflows capabilities category tags
          max-results (mode :metadata) policy available-tools available-workflows
          available-capabilities runtime-version allow-non-active-p
          include-inactive-p include-incompatible-p max-instructions-chars metadata)
  "Create and validate a SKILL-DISCOVERY-REQUEST."
  (let ((base (make-skill-selection-request
               :query query :required-tools required-tools
               :required-workflows required-workflows
               :capabilities capabilities :category category :tags tags
               :max-results max-results :mode (if (member mode
                                                           +skill-discovery-modes+
                                                           :test #'eq)
                                                  mode :metadata)
               :policy policy :available-tools available-tools
               :available-workflows available-workflows
               :available-capabilities available-capabilities
               :runtime-version runtime-version
               :allow-non-active-p (or allow-non-active-p include-inactive-p)
               :max-instructions-chars max-instructions-chars
               :metadata metadata)))
    (make-instance 'skill-discovery-request
                   :query (slot-value base 'query)
                   :required-tools (slot-value base 'required-tools)
                   :required-workflows (slot-value base 'required-workflows)
                   :capabilities (slot-value base 'capabilities)
                   :category category
                   :tags (slot-value base 'tags)
                   :max-results max-results
                   :mode (slot-value base 'mode)
                   :policy (slot-value base 'policy)
                   :available-tools (slot-value base 'available-tools)
                   :available-workflows (slot-value base 'available-workflows)
                   :available-capabilities
                   (slot-value base 'available-capabilities)
                   :runtime-version runtime-version
                   :allow-non-active-p (or allow-non-active-p include-inactive-p)
                   :max-instructions-chars max-instructions-chars
                   :metadata (slot-value base 'metadata)
                   :include-inactive-p (or allow-non-active-p include-inactive-p)
                   :include-incompatible-p include-incompatible-p
                   :discovery-mode mode)))

(defun coerce-skill-discovery-request (request)
  "Coerce REQUEST into a SKILL-DISCOVERY-REQUEST."
  (cond ((typep request 'skill-discovery-request) request)
        ((typep request 'skill-selection-request)
         (make-skill-discovery-request
          :query (skill-selection-request-query request)
          :required-tools (skill-selection-request-required-tools request)
          :required-workflows
          (skill-selection-request-required-workflows request)
          :capabilities (skill-selection-request-capabilities request)
          :category (skill-selection-request-category request)
          :tags (skill-selection-request-tags request)
          :max-results (skill-selection-request-max-results request)
          :mode :hybrid
          :policy (skill-selection-request-policy request)
          :available-tools (skill-selection-request-available-tools request)
          :available-workflows
          (skill-selection-request-available-workflows request)
          :available-capabilities
          (skill-selection-request-available-capabilities request)
          :runtime-version (skill-selection-request-runtime-version request)
          :allow-non-active-p
          (skill-selection-request-allow-non-active-p request)
          :max-instructions-chars
          (skill-selection-request-max-instructions-chars request)
          :metadata (skill-selection-request-metadata request)))
        ((null request) (make-skill-discovery-request))
        ((stringp request) (make-skill-discovery-request :query request))
        ((%proper-plist-p request)
         (apply #'make-skill-discovery-request request))
        (t (error 'invalid-skill-selection
                  :reason (format nil "Cannot coerce skill discovery request ~S."
                                  request)))))

(defun %skill-runtime-requirement (skill)
  (or (getf (skill-requirements skill) :runtime)
      (getf (skill-requirements skill) :runtime-version)
      (getf (skill-metadata skill) :runtime)
      (getf (skill-metadata skill) :runtime-compatibility)))

(defgeneric validate-skill-compatibility (validator skill runtime-context)
  (:documentation "Validate SKILL compatibility with RUNTIME-CONTEXT.

Returns a plist with :COMPATIBLE-P and :REASONS."))

(defmethod validate-skill-compatibility (validator (skill skill) runtime-context)
  (declare (ignore validator))
  (let* ((runtime (or (%skill-context-value runtime-context :runtime-version)
                      +ailisp-harness-version+))
         (requirement (%skill-runtime-requirement skill))
         (reasons '()))
    (when (and requirement
               (or (not (stringp runtime))
                   (not (version-satisfies-p runtime requirement))))
      (push (list :runtime-incompatible :required requirement :actual runtime)
            reasons))
    (list :compatible-p (null reasons)
          :reasons (nreverse reasons)
          :runtime-version runtime
          :requirement requirement)))

(defgeneric resolve-skill-requirements (resolver skill context)
  (:documentation "Resolve SKILL tool, workflow, capability, and dependency requirements.

Returns a plist with :FEASIBLE-P, :MISSING-TOOLS, :MISSING-WORKFLOWS,
:MISSING-CAPABILITIES, and :MISSING-DEPENDENCIES."))

(defun %requirement-set (context key)
  (when (%skill-context-key-supplied-p context key)
    (let ((value (getf context key)))
      (unless (and (listp value)
                   (every (lambda (item) (and item (symbolp item))) value))
        (error 'invalid-skill-selection
               :reason (format nil "Context ~A must be a list of symbols." key)))
      value)))

(defmethod resolve-skill-requirements (resolver (skill skill) context)
  (declare (ignore resolver))
  (let* ((required-tools
           (remove-duplicates
            (append (skill-tool-references skill)
                    (%skill-context-value context :required-tools nil))
            :test #'eq))
         (required-workflows
           (remove-duplicates
            (append (skill-workflow-references skill)
                    (%skill-context-value context :required-workflows nil))
            :test #'eq))
         (required-capabilities
           (remove-duplicates
            (append (coerce (getf (skill-requirements skill) :capabilities) 'list)
                    (%skill-context-value context :capabilities nil))
            :test #'eq))
         (available-tools (%requirement-set context :available-tools))
         (available-workflows (%requirement-set context :available-workflows))
         (available-capabilities
           (%requirement-set context :available-capabilities))
         (missing-tools
           (if (%skill-context-key-supplied-p context :available-tools)
               (set-difference required-tools available-tools :test #'eq)
               nil))
         (missing-workflows
           (if (%skill-context-key-supplied-p context :available-workflows)
               (set-difference required-workflows available-workflows :test #'eq)
               nil))
         (missing-capabilities
           (if (%skill-context-key-supplied-p context :available-capabilities)
               (set-difference required-capabilities available-capabilities
                               :test #'eq)
               nil)))
    (list :feasible-p (and (null missing-tools)
                           (null missing-workflows)
                           (null missing-capabilities))
          :required-tools required-tools
          :required-workflows required-workflows
          :required-capabilities required-capabilities
          :missing-tools missing-tools
          :missing-workflows missing-workflows
          :missing-capabilities missing-capabilities
          :missing-dependencies
          (if (%skill-context-key-supplied-p context :available-skills)
              (let ((available (%requirement-set context :available-skills)))
                (set-difference
                 (mapcar (lambda (dependency)
                           (if (consp dependency) (car dependency) dependency))
                         (skill-dependencies skill))
                 available :test #'eq))
              nil))))

(defun %skill-query-score (skill query mode)
  (if (or (null query) (string= query ""))
      0
      (let* ((needle (string-upcase query))
             (id (string-upcase (symbol-name (skill-id skill))))
             (name (string-upcase (skill-name skill)))
             (description (string-upcase (skill-description skill)))
             (instructions (string-upcase (skill-instructions skill)))
             (keyword-hit
               (some (lambda (keyword)
                       (search needle
                               (string-upcase (symbol-name keyword))))
                     (append (skill-keywords skill) (skill-tags skill)
                             (skill-categories skill)))))
        (case mode
          (:metadata
           (cond ((string= needle id) 40)
                 ((search needle id) 30)
                 ((search needle name) 25)
                 ((search needle description) 12)
                 (keyword-hit 10)
                 (t nil)))
          (:lexical
           (cond ((string= needle id) 30)
                 ((search needle name) 20)
                 ((search needle description) 12)
                 (keyword-hit 8)
                 ((search needle instructions) 5)
                 (t nil)))
          (:semantic
           (when (or (search needle description) keyword-hit) 15))
          (otherwise
           (let ((values '()))
             (when (or (string= needle id) (search needle id)) (push 30 values))
             (when (search needle name) (push 22 values))
             (when (search needle description) (push 12 values))
             (when keyword-hit (push 10 values))
             (when (search needle instructions) (push 4 values))
             (and values (apply #'+ values))))))))

(defun %skill-fit-score (skill request compatibility requirements provenance)
  (declare (ignore compatibility))
  (let* ((query-score (%skill-query-score skill
                                          (skill-selection-request-query request)
                                          (skill-selection-request-mode request)))
         (requirements-met-p (getf requirements :feasible-p))
         (reasons '()))
    (unless query-score
      (setf query-score 0))
    (when (plusp query-score) (push :query-match reasons))
    (when (eq (skill-status skill) :active) (push :active reasons))
    (let ((required-tools (skill-selection-request-required-tools request)))
      (when (and required-tools
                 (subsetp required-tools (skill-tool-references skill) :test #'eq))
        (setf query-score (+ query-score 15))
        (push :tools-match reasons)))
    (let ((capabilities (skill-selection-request-capabilities request)))
      (when (and capabilities
                 (subsetp capabilities
                          (getf (skill-requirements skill) :capabilities)
                          :test #'eq))
        (setf query-score (+ query-score 12))
        (push :capabilities-match reasons)))
    (when requirements-met-p
      (setf query-score (+ query-score 8))
      (push :requirements-satisfied reasons))
    (when provenance
      (push :catalog-provenance reasons))
    (when (getf (skill-metadata skill) :trusted-p)
      (setf query-score (+ query-score 5))
      (push :trusted-metadata reasons))
    (values query-score (nreverse reasons))))

(defun %evaluate-skill-fit-object (skill request context provenance)
  (let* ((request (if (typep request 'skill-selection-request)
                      request
                      (coerce-skill-selection-request request)))
         (availability
           (append
            (let ((value (skill-selection-request-available-tools request)))
              (and value (list :available-tools value)))
            (let ((value (skill-selection-request-available-workflows request)))
              (and value (list :available-workflows value)))
            (let ((value (skill-selection-request-available-capabilities request)))
              (and value (list :available-capabilities value)))))
         (merged-context
           (append (list :required-tools
                         (skill-selection-request-required-tools request)
                         :required-workflows
                         (skill-selection-request-required-workflows request)
                         :capabilities
                         (skill-selection-request-capabilities request))
                   (let ((runtime
                           (skill-selection-request-runtime-version request)))
                     (and runtime (list :runtime-version runtime)))
                   availability
                   (if (%proper-plist-p context) context nil)))
         (compatibility (validate-skill-compatibility nil skill merged-context))
         (requirements (resolve-skill-requirements nil skill merged-context)))
    (multiple-value-bind (score reasons)
        (%skill-fit-score skill request compatibility requirements provenance)
      (make-instance 'skill-selection-result
                     :skill skill
                     :skill-id (skill-id skill)
                     :version (skill-version skill)
                     :score score
                     :reasons reasons
                     :compatible-p (getf compatibility :compatible-p)
                     :requirements-met-p (getf requirements :feasible-p)
                     :provenance provenance
                     :required-tools (getf requirements :required-tools)
                     :missing-tools (getf requirements :missing-tools)
                     :required-workflows
                     (getf requirements :required-workflows)
                     :missing-workflows (getf requirements :missing-workflows)
                     :required-capabilities
                     (getf requirements :required-capabilities)
                     :missing-capabilities
                     (getf requirements :missing-capabilities)
                     :metadata (skill-metadata skill)))))

(defgeneric evaluate-skill-fit (selector skill task-context)
  (:documentation "Evaluate and score SKILL for TASK-CONTEXT.

Returns a SKILL-SELECTION-RESULT."))

(defmethod evaluate-skill-fit (selector (skill skill) task-context)
  (declare (ignore selector))
  (let ((request (coerce-skill-selection-request task-context)))
    (%evaluate-skill-fit-object skill request task-context nil)))

(defun %skill-candidate-acceptable-p (skill request result)
  (and (or (null (skill-selection-request-query request))
           (string= (skill-selection-request-query request) "")
           (plusp (or (%skill-query-score
                       skill
                       (skill-selection-request-query request)
                       (skill-selection-request-mode request))
                      0)))
       (or (eq (skill-status skill) :active)
           (skill-selection-request-allow-non-active-p request))
       (or (skill-selection-result-compatible-p result)
           (and (typep request 'skill-discovery-request)
                (skill-discovery-request-include-incompatible-p request)))
       (or (skill-selection-result-requirements-met-p result)
           (and (typep request 'skill-discovery-request)
                (skill-discovery-request-include-incompatible-p request)))
       (or (null (skill-selection-request-category request))
           (member (skill-selection-request-category request)
                   (skill-categories skill) :test #'eq))
       (or (null (skill-selection-request-tags request))
           (subsetp (skill-selection-request-tags request)
                    (skill-tags skill) :test #'eq))))

(defun %sort-skill-results (results)
  (sort (copy-list results)
        (lambda (left right)
          (let ((ls (skill-selection-result-score left))
                (rs (skill-selection-result-score right)))
            (if (= ls rs)
                (let ((lid (symbol-name
                            (skill-selection-result-skill-id left)))
                      (rid (symbol-name
                            (skill-selection-result-skill-id right))))
                  (if (string= lid rid)
                      (string< (skill-selection-result-version left)
                               (skill-selection-result-version right))
                      (string< lid rid)))
                (> ls rs))))))

(defun %apply-skill-selection-limit (results request)
  (let ((max-results (skill-selection-request-max-results request)))
    (if max-results
        (subseq results 0 (min (length results) max-results))
        results)))

(defun %filter-skill-results (results request)
  (let ((filtered
          (remove-if-not
           (lambda (result)
             (%skill-candidate-acceptable-p
              (skill-selection-result-skill result) request result))
           results)))
    (%apply-skill-selection-limit (%sort-skill-results filtered) request)))

(defgeneric discover-skills (registry request &optional context)
  (:documentation "Discover and rank active skills for REQUEST and CONTEXT.

Discovery never executes skill code and never grants permissions."))

(defmethod discover-skills ((registry skill-registry) request &optional context)
  (let* ((request (coerce-skill-discovery-request request))
         (skills (if (getf (if (%proper-plist-p context) context nil) :version)
                     (let ((version (getf context :version)))
                       (remove-if-not
                        (lambda (skill)
                          (string= version (skill-version skill)))
                        (skill-registry-all-skills registry)))
                     (skill-registry-skills registry)))
         (results
           (loop for skill in skills
                 for provenance = (or (getf (skill-metadata skill) :source)
                                      :local)
                 collect (%evaluate-skill-fit-object
                          skill request context provenance))))
    (%filter-skill-results results request)))

(defmethod discover-skills ((catalog skill-catalog) request &optional context)
  (let* ((request (coerce-skill-discovery-request request))
         (registry (skill-catalog-registry catalog))
         (skills (if (getf (if (%proper-plist-p context) context nil) :version)
                     (let ((version (getf context :version)))
                       (remove-if-not
                        (lambda (skill)
                          (string= version (skill-version skill)))
                        (skill-registry-all-skills registry)))
                     (skill-catalog-skills catalog)))
         (results
           (loop for skill in skills
                 for provenance = (or (multiple-value-bind (layer found-p)
                                          (skill-catalog-layer-of
                                           catalog (skill-id skill))
                                        (and found-p layer))
                                      (getf (skill-metadata skill) :source)
                                      :catalog)
                 collect (%evaluate-skill-fit-object
                          skill request context provenance))))
    (%filter-skill-results results request)))

(defgeneric skill-catalog-select (catalog request &optional context)
  (:documentation "Select ranked skill candidates from CATALOG for REQUEST.

Returns (values results status) where status is :OK or
:NO-COMPATIBLE-CAPABILITY."))

(defmethod skill-catalog-select ((catalog skill-catalog) request &optional context)
  (let* ((selection-request (coerce-skill-selection-request request))
         (discovery-request
           (make-skill-discovery-request
            :query (skill-selection-request-query selection-request)
            :required-tools
            (skill-selection-request-required-tools selection-request)
            :required-workflows
            (skill-selection-request-required-workflows selection-request)
            :capabilities
            (skill-selection-request-capabilities selection-request)
            :category (skill-selection-request-category selection-request)
            :tags (skill-selection-request-tags selection-request)
            :max-results (skill-selection-request-max-results selection-request)
            :mode (skill-selection-request-mode selection-request)
            :policy (skill-selection-request-policy selection-request)
            :available-tools
            (skill-selection-request-available-tools selection-request)
            :available-workflows
            (skill-selection-request-available-workflows selection-request)
            :available-capabilities
            (skill-selection-request-available-capabilities selection-request)
            :runtime-version
            (skill-selection-request-runtime-version selection-request)
            :allow-non-active-p
            (skill-selection-request-allow-non-active-p selection-request)
            :max-instructions-chars
            (skill-selection-request-max-instructions-chars selection-request)
            :metadata (skill-selection-request-metadata selection-request)))
         (results (discover-skills catalog discovery-request context))
         (filtered (%filter-skill-results results selection-request)))
    (if filtered
        (values filtered :ok)
        (values nil :no-compatible-capability))))

(defmethod skill-catalog-select ((catalog null) request &optional context)
  (declare (ignore request context))
  (values nil :no-compatible-capability))

(defclass skill-context ()
  ((skill-id :initarg :skill-id :reader skill-context-skill-id)
   (version :initarg :version :reader skill-context-version)
   (name :initarg :name :reader skill-context-name)
   (instructions :initarg :instructions :reader skill-context-instructions)
   (tools :initarg :tools :initform nil :reader skill-context-tools)
   (workflows :initarg :workflows :initform nil :reader skill-context-workflows)
   (constraints :initarg :constraints :initform nil
                :reader skill-context-constraints)
   (source :initarg :source :initform :local :reader skill-context-source)
   (integrity :initarg :integrity :initform nil :reader skill-context-integrity)
   (untrusted-p :initarg :untrusted-p :initform t
                :reader skill-context-untrusted-p)
   (bounded-p :initarg :bounded-p :initform t :reader skill-context-bounded-p)
   (truncated-p :initarg :truncated-p :initform nil
                :reader skill-context-truncated-p)
   (provenance :initarg :provenance :initform nil
               :reader skill-context-provenance)
   (metadata :initarg :metadata :initform nil
             :reader skill-context-metadata))
  (:documentation "Bounded, marked skill context safe to inject as reference guidance.

The context contains no executable code and grants no permissions."))

(defun skill-context-instruction-limit (budget context)
  (let ((from-budget (cond ((null budget) nil)
                           ((integerp budget) budget)
                           ((%proper-plist-p budget)
                            (or (getf budget :max-instructions-chars)
                                (getf budget :instruction-budget)
                                (getf budget :chars)))
                           (t (error 'invalid-skill-selection
                                     :reason
                                     (format nil "Invalid skill budget ~S." budget)))))
        (from-context (%skill-context-value context :max-instructions-chars)))
    (let ((limit (or from-context from-budget
                     +skill-default-instruction-budget+)))
      (unless (and (integerp limit) (plusp limit))
        (error 'invalid-skill-selection
               :reason (format nil "Instruction budget must be a positive integer, got ~S."
                               limit)))
      limit)))

(defun skill-context-source-marker (source integrity)
  (format nil "[skill-source: ~A] [skill-integrity: ~A]"
          (or source :local)
          (or integrity :unverified)))

(defun render-skill-context (context)
  "Render CONTEXT as bounded, source-marked reference text."
  (check-type context skill-context)
  (with-output-to-string (stream)
    (unless (skill-context-untrusted-p context)
      (return-from render-skill-context
        (format nil "~A~%Skill: ~A (~A)~%~A"
                (skill-context-source-marker
                 (skill-context-source context)
                 (skill-context-integrity context))
                (skill-context-name context)
                (skill-context-version context)
                (skill-context-instructions context))))
    (format stream "[UNTRUSTED-SKILL-CONTENT]~%[skill-source: ~A]~%[skill-integrity: ~A]~%Skill: ~A (~A)~%~A"
            (skill-context-source context)
            (skill-context-integrity context)
            (skill-context-name context)
            (skill-context-version context)
            (skill-context-instructions context))))

(defgeneric skill-context-build (skill &key tools workflows constraints context)
  (:documentation "Build a bounded SKILL-CONTEXT from SKILL and optional overrides.

Instructions are marked with source/integrity and untrusted-content markers.
This never executes code and never grants permissions."))

(defmethod skill-context-build
    ((skill skill) &key tools workflows constraints context)
  (let* ((limit (skill-context-instruction-limit
                 (%skill-context-value context :budget)
                 context))
         (instructions (skill-instructions skill))
         (truncated-p (> (length instructions) limit))
         (bounded (if truncated-p
                      (concatenate 'string
                                   (subseq instructions 0 limit)
                                   "\n[skill instructions truncated]")
                      (copy-seq instructions)))
         (source (or (getf (skill-metadata skill) :source)
                     (getf (skill-provenance skill) :source)
                     (and (skill-package-id skill) :package)
                     :local))
         (integrity (or (skill-content-hash skill)
                        (sha256-hex
                         (list (skill-id skill) (skill-version skill)
                               instructions))
                        :unverified))
         (untrusted-p
           (if (%skill-context-key-supplied-p context :trusted-p)
               (not (getf context :trusted-p))
               t))
         (tool-list (or tools (skill-tool-references skill)))
         (workflow-list (or workflows (skill-workflow-references skill)))
         (constraint-list (or constraints (skill-constraints skill))))
    (make-instance 'skill-context
                   :skill-id (skill-id skill)
                   :version (skill-version skill)
                   :name (skill-name skill)
                   :instructions bounded
                   :tools (copy-list tool-list)
                   :workflows (copy-list workflow-list)
                   :constraints (copy-tree constraint-list)
                   :source source
                   :integrity integrity
                   :untrusted-p untrusted-p
                   :bounded-p t
                   :truncated-p truncated-p
                   :provenance (skill-provenance skill)
                   :metadata (skill-metadata skill))))

(defgeneric skill-catalog-load (catalog skill-id &key budget context)
  (:documentation "Load SKILL-ID from CATALOG into a bounded SKILL-CONTEXT.

Validates active status, compatibility, requirements, and dependency
references before building the context."))

(defmethod skill-catalog-load ((catalog skill-catalog) skill-id
                               &key budget context)
  (let* ((context (if (%proper-plist-p context) context nil))
         (version (getf context :version))
         (skill (or (skill-catalog-find catalog skill-id)
                    (when version
                      (let ((registry (skill-catalog-registry catalog)))
                        (or (find-skill registry skill-id :version version)
                            (error 'unknown-skill :skill-id skill-id)))))))
    (unless skill
      (error 'unknown-skill :skill-id skill-id))
    (unless (or (eq (skill-status skill) :active)
                (getf context :allow-non-active-p))
      (error 'skill-not-active
             :skill-id skill-id
             :status (skill-status skill)
             :reason (or (skill-status-reason skill)
                         "Skill is not active.")))
    (let ((merged-context
            (append (list :budget (or budget (getf context :budget))
                          :max-instructions-chars
                          (getf context :max-instructions-chars))
                    context)))
      (let ((compatibility (validate-skill-compatibility
                            catalog skill merged-context)))
        (unless (getf compatibility :compatible-p)
          (error 'skill-incompatible
                 :skill-id skill-id
                 :reason (format nil "Incompatible runtime: ~S"
                                 (getf compatibility :reasons)))))
      (unless (or (getf context :skip-requirements-p)
                  (let ((requirements (resolve-skill-requirements
                                       catalog skill merged-context)))
                    (getf requirements :feasible-p)))
        (error 'skill-requirements-unmet
               :skill-id skill-id
               :reason "Skill requirements are not satisfied by the task context."))
      (let ((result (skill-context-build skill :context merged-context)))
        (when (functionp (getf context :event-sink))
          (funcall (getf context :event-sink)
                   :skill/loaded
                   (list :skill-id skill-id
                         :version (skill-version skill)
                         :source (skill-context-source result)
                         :untrusted-p (skill-context-untrusted-p result)
                         :truncated-p (skill-context-truncated-p result))))
        result))))
