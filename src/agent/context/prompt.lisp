(in-package #:ailh-context)

(defun %invalid-prompt (reason)
  (error 'invalid-prompt-section :reason reason))

(defclass prompt-section ()
  ((name :initarg :name
         :reader prompt-section-name)
   (content :initarg :content
            :reader prompt-section-content)
   (cacheable-p :initarg :cacheable-p
                :initform t
                :reader prompt-section-cacheable-p)
   (metadata :initarg :metadata
             :initform nil
             :reader %prompt-section-metadata))
  (:documentation "Ordered prompt contribution with a stable name and static or context-resolved text."))

(defun %normalize-prompt-content (content)
  (cond
    ((stringp content) content)
    ((functionp content) content)
    ((and content (symbolp content) (fboundp content)) (symbol-function content))
    (t nil)))

(defmethod initialize-instance :after ((section prompt-section) &key)
  (let ((name (prompt-section-name section))
        (content (prompt-section-content section))
        (cacheable (prompt-section-cacheable-p section))
        (metadata (prompt-section-metadata section)))
    (unless (and name (symbolp name))
      (%invalid-prompt (format nil "Prompt section name must be a non-nil symbol, got ~S."
                               name)))
    (unless (%normalize-prompt-content content)
      (%invalid-prompt (format nil "Prompt section content must be a string, function, or fbound symbol, got ~S."
                               content)))
    (unless (member cacheable '(t nil))
      (%invalid-prompt (format nil "Prompt section cacheable flag must be T or NIL, got ~S."
                               cacheable)))
    (unless (%plist-p metadata)
      (%invalid-prompt (format nil "Prompt section metadata must be a property list, got ~S."
                               metadata)))
    (setf (slot-value section 'content) (%normalize-prompt-content content)
          (slot-value section 'metadata) (copy-list metadata))))

(defun make-prompt-section (&key name content (cacheable-p t) metadata)
  "Create a validated PROMPT-SECTION."
  (make-instance 'prompt-section
                 :name name
                 :content content
                 :cacheable-p cacheable-p
                 :metadata metadata))

(defun prompt-section-metadata (section)
  "Return a fresh copy of SECTION's metadata plist."
  (check-type section prompt-section)
  (copy-list (%prompt-section-metadata section)))

(defun prompt-section-resolve-text (section &optional context)
  "Resolve SECTION's text for CONTEXT, returning a string or NIL."
  (check-type section prompt-section)
  (let ((content (prompt-section-content section)))
    (cond
      ((stringp content) content)
      ((functionp content)
       (let ((value (funcall content context)))
         (unless (or (null value) (stringp value))
           (%invalid-prompt
            (format nil "Prompt section ~S resolver returned ~S, expected a string or NIL."
                    (prompt-section-name section) value)))
         value))
      (t
       (%invalid-prompt
        (format nil "Prompt section ~S has unresolved content." (prompt-section-name section)))))))

(defun %prompt-section-source-digest (section)
  (let ((content (prompt-section-content section)))
    (%context-digest
     (list :section (prompt-section-name section)
           :content (if (stringp content) content :dynamic)
           :cacheable-p (prompt-section-cacheable-p section)))))

(defclass prompt-section-registry ()
  ((sections :initform '()
             :accessor %prompt-registry-sections)
   (notices :initform '()
            :accessor %prompt-registry-notices-slot)
   (scope :initarg :scope
          :initform nil
          :accessor %prompt-registry-scope-slot))
  (:documentation "Ordered registry of prompt sections plus replacement/retirement notices.

An optional scope layers :PROMPT contributions over local sections."))

(defun prompt-registry-scope (registry)
  "Return REGISTRY's attached SCOPE, or NIL."
  (check-type registry prompt-section-registry)
  (%prompt-registry-scope-slot registry))

(defun prompt-registry-attach-scope (registry scope)
  "Attach SCOPE to REGISTRY (when still unattached) and return REGISTRY."
  (check-type registry prompt-section-registry)
  (check-type scope scope)
  (when (prompt-registry-scope registry)
    (error 'invalid-prompt-registry
           :reason "Prompt registry already has an attached scope."))
  (setf (%prompt-registry-scope-slot registry) scope)
  registry)

(defun %prompt-section-index (registry name)
  (position name (%prompt-registry-sections registry)
            :key #'prompt-section-name :test #'eq))

(defun make-prompt-section-registry (&key sections scope)
  "Create a PROMPT-SECTION-REGISTRY from optional ordered SECTIONS.

SCOPE, when supplied, layers :PROMPT contributions over local sections."
  (unless (%proper-list-p sections)
    (error 'invalid-prompt-registry
           :reason (format nil "Sections must be a proper list, got ~S." sections)))
  (when (and scope (not (typep scope 'scope)))
    (error 'invalid-prompt-registry
           :reason (format nil "Prompt registry scope must be NIL or a SCOPE, got ~S."
                           scope)))
  (let ((registry (make-instance 'prompt-section-registry :scope scope)))
    (dolist (section sections registry)
      (prompt-registry-register registry section))))

(defun %scoped-prompt-section (value name)
  (unless (typep value 'prompt-section)
    (error 'invalid-prompt-registry
           :reason (format nil "Scoped :PROMPT contribution ~S is not a PROMPT-SECTION."
                           name)))
  value)

(defun prompt-registry-sections (registry &key (include-scoped-p t))
  "Return REGISTRY's effective sections in order as a fresh list.

Scoped :PROMPT contributions override sections with the same name in place and
append new sections in registration order. When INCLUDE-SCOPED-P is NIL only
the registry's local sections are returned."
  (check-type registry prompt-section-registry)
  (let* ((sections (copy-list (%prompt-registry-sections registry)))
         (tail (last sections))
         (scope (and include-scoped-p (prompt-registry-scope registry))))
    (when (and scope (not (scope-disposed-p scope)))
      (dolist (entry (scope-effective-entries scope :prompt))
        (let* ((name (car entry))
               (section (%scoped-prompt-section (cdr entry) name))
               (index (position name sections
                                :key #'prompt-section-name :test #'equal)))
          (if index
              (setf (nth index sections) section)
              (let ((cell (list section)))
                (if tail
                    (setf (cdr tail) cell)
                    (setf sections cell))
                (setf tail cell))))))
    sections))

(defgeneric prompt-registry-for-scope (registry scope)
  (:documentation "Return a prompt registry view for SCOPE.

The default method copies REGISTRY's local sections and materializes scoped
:PROMPT contributions from REGISTRY's scope that SCOPE cannot already see
through its lookup chain. When SCOPE is NIL, effective sections are copied
locally. Custom registries may specialize this generic to preserve their
implementation behavior."))

(defmethod prompt-registry-for-scope ((registry prompt-section-registry) scope)
  (when scope
    (check-type scope scope))
  (if scope
      (progn
        (scope-copy-view-entries (prompt-registry-scope registry) scope :prompt)
        (make-prompt-section-registry
         :scope scope
         :sections (prompt-registry-sections registry :include-scoped-p nil)))
      (make-prompt-section-registry
       :sections (prompt-registry-sections registry :include-scoped-p t))))

(defun prompt-registry-notices (registry)
  "Return REGISTRY's section notices in chronological order as a fresh list."
  (check-type registry prompt-section-registry)
  (mapcar #'copy-list (%prompt-registry-notices-slot registry)))

(defun prompt-registry-clear-notices (registry)
  "Clear REGISTRY's notices and return REGISTRY."
  (check-type registry prompt-section-registry)
  (setf (%prompt-registry-notices-slot registry) '())
  registry)

(defun %record-prompt-notice (registry notice)
  (setf (%prompt-registry-notices-slot registry)
        (append (%prompt-registry-notices-slot registry) (list notice))))

(defmethod plugin-contribution-validation-error
    ((namespace (eql :prompt)) id value)
  (cond
    ((not (typep value 'prompt-section))
     (format nil "Value for :PROMPT contribution ~S must be a PROMPT-SECTION." id))
    ((not (equal id (prompt-section-name value)))
     (format nil "Contribution id ~S does not match prompt section name ~S."
             id (prompt-section-name value)))
    (t nil)))

(defun prompt-registry-register (registry section &key scope replace)
  "Append SECTION to REGISTRY and return SECTION.

With :SCOPE supplied register a reversible :PROMPT contribution in that scope
and return its EFFECT instead; :REPLACE controls replacement of an existing
same-name contribution. Local registrations made while a resource owner is
active attach a reversible removal resource to that owner. Signals
DUPLICATE-PROMPT-SECTION when the local name is already registered."
  (check-type registry prompt-section-registry)
  (check-type section prompt-section)
  (if scope
      (progn
        (check-type scope scope)
        (scope-register scope :prompt (prompt-section-name section) section
                        :replace replace))
      (let ((name (prompt-section-name section)))
        (when (%prompt-section-index registry name)
          (error 'duplicate-prompt-section :name name))
        (setf (%prompt-registry-sections registry)
              (append (%prompt-registry-sections registry) (list section)))
        (when (current-resource-owner)
          (own-resource-in-current-owner
           (make-scope-resource
            (lambda ()
              (let ((index (%prompt-section-index registry name))
                    (sections (%prompt-registry-sections registry)))
                (when (and index (eq (nth index sections) section))
                  (setf (%prompt-registry-sections registry)
                        (append (subseq sections 0 index)
                                (subseq sections (1+ index)))))))
            :description (format nil "prompt section ~S" name))))
        section)))

(defun prompt-registry-replace (registry section &key reason)
  "Replace an existing section with SECTION, preserving its order.

Records a :REPLACED notice. Signals UNKNOWN-PROMPT-SECTION when absent."
  (check-type registry prompt-section-registry)
  (check-type section prompt-section)
  (let* ((sections (%prompt-registry-sections registry))
         (index (%prompt-section-index registry (prompt-section-name section))))
    (unless index
      (error 'unknown-prompt-section :name (prompt-section-name section)))
    (let* ((old-section (nth index sections))
           (old-digest (%prompt-section-source-digest old-section))
           (new-digest (%prompt-section-source-digest section))
           (updated (copy-list sections)))
      (setf (nth index updated) section
            (%prompt-registry-sections registry) updated)
      (%record-prompt-notice
       registry
       (list :action :replaced
             :name (prompt-section-name section)
             :old-digest old-digest
             :new-digest new-digest
             :reason reason))
      section)))

(defun prompt-registry-retire (registry name &key reason)
  "Remove and return the section named NAME, recording a :RETIRED notice."
  (check-type registry prompt-section-registry)
  (let* ((sections (%prompt-registry-sections registry))
         (index (%prompt-section-index registry name)))
    (unless index
      (error 'unknown-prompt-section :name name))
    (let ((section (nth index sections)))
      (setf (%prompt-registry-sections registry)
            (append (subseq sections 0 index) (subseq sections (1+ index))))
      (%record-prompt-notice
       registry
       (list :action :retired
             :name name
             :previous-digest (%prompt-section-source-digest section)
             :reason reason))
      section)))

(defun prompt-registry-find (registry name)
  "Return the section named NAME, or NIL when absent.

Scoped :PROMPT contributions override local sections."
  (check-type registry prompt-section-registry)
  (let ((scope (prompt-registry-scope registry)))
    (if (and scope (not (scope-disposed-p scope)))
        (multiple-value-bind (value found-p)
            (scope-find scope :prompt name)
          (if found-p
              (%scoped-prompt-section value name)
              (let ((index (%prompt-section-index registry name)))
                (and index (nth index (%prompt-registry-sections registry))))))
        (let ((index (%prompt-section-index registry name)))
          (and index (nth index (%prompt-registry-sections registry)))))))

(defclass prompt-snapshot ()
  ((sections :initarg :sections
             :reader %prompt-snapshot-sections)
   (text :initarg :text
         :reader prompt-snapshot-text)
   (digest :initarg :digest
           :reader prompt-snapshot-digest)
   (notices :initarg :notices
            :reader %prompt-snapshot-notices))
  (:documentation "Immutable cache-safe prompt assembly snapshot.

The digest covers ordered section names, resolved texts, cacheability flags,
section metadata, and notices so dynamic content changes invalidate caches."))

(defun prompt-snapshot-sections (snapshot)
  "Return SNAPSHOT's section records as fresh plists."
  (check-type snapshot prompt-snapshot)
  (mapcar (lambda (entry)
            (let ((copy (copy-list entry)))
              (when (getf copy :metadata)
                (setf (getf copy :metadata)
                      (copy-list (getf copy :metadata))))
              copy))
          (%prompt-snapshot-sections snapshot)))

(defun prompt-snapshot-notices (snapshot)
  "Return SNAPSHOT's notices as fresh plists."
  (check-type snapshot prompt-snapshot)
  (mapcar #'copy-list (%prompt-snapshot-notices snapshot)))

(defun render-prompt-snapshot (registry &optional context)
  "Resolve REGISTRY for CONTEXT and return an immutable PROMPT-SNAPSHOT."
  (check-type registry prompt-section-registry)
  (let ((sections '())
        (texts '()))
    (dolist (section (prompt-registry-sections registry))
      (let ((text (prompt-section-resolve-text section context)))
        (when (and text (plusp (length text)))
          (let ((name (prompt-section-name section))
                (cacheable-p (prompt-section-cacheable-p section))
                (metadata (prompt-section-metadata section)))
            (push (list :name name
                        :text text
                        :digest (%context-digest
                                 (list :name name
                                       :text text
                                       :cacheable-p cacheable-p))
                        :cacheable-p cacheable-p
                        :metadata metadata)
                  sections)
            (push text texts)))))
    (setf sections (nreverse sections)
          texts (nreverse texts))
    (let* ((text (with-output-to-string (stream)
                   (loop for item in texts
                         for index from 0
                         do (when (plusp index)
                              (write-string (string #\Newline) stream)
                              (write-string (string #\Newline) stream))
                            (write-string item stream))))
           (notices (mapcar #'copy-list (%prompt-registry-notices-slot registry)))
           (digest (%context-digest
                    (list :sections (mapcar (lambda (entry)
                                              (list :name (getf entry :name)
                                                    :text (getf entry :text)
                                                    :cacheable-p (getf entry :cacheable-p)
                                                    :metadata (getf entry :metadata)))
                                            sections)
                          :notices notices))))
      (make-instance 'prompt-snapshot
                     :sections sections
                     :text text
                     :digest digest
                     :notices notices))))

(defun assemble-prompt (registry &optional context)
  "Render REGISTRY into a PROMPT-SNAPSHOT for CONTEXT."
  (render-prompt-snapshot registry context))

(defun prompt-snapshot-message (snapshot &key (role :system))
  "Build a MESSAGE carrying SNAPSHOT's assembled text, or NIL when empty."
  (check-type snapshot prompt-snapshot)
  (unless (member role '(:system :developer :user) :test #'eq)
    (error 'invalid-prompt-registry
           :reason (format nil "Prompt message role must be :SYSTEM, :DEVELOPER, or :USER, got ~S."
                           role)))
  (let ((text (prompt-snapshot-text snapshot)))
    (when (plusp (length text))
      (make-message role text))))

(defun install-prompt-registry (context registry)
  "Install REGISTRY as CONTEXT's :PROMPT-REGISTRY service and return REGISTRY."
  (check-type context context)
  (check-type registry prompt-section-registry)
  (context-install-service context :prompt-registry registry)
  registry)

(defun context-prompt-registry (context)
  "Return the prompt registry resolved for CONTEXT."
  (check-type context context)
  (multiple-value-bind (registry found-p)
      (context-resolve-service context :prompt-registry)
    (unless (and found-p (typep registry 'prompt-section-registry))
      (error 'invalid-prompt-registry
             :reason (format nil "Context :PROMPT-REGISTRY service is ~S, not a PROMPT-SECTION-REGISTRY."
                             registry)))
    registry))
