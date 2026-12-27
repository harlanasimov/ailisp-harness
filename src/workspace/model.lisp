(in-package #:ailh-workspace)

(defparameter +workspace-states+
  '(:created :active :suspended :archived :deleted)
  "RFC-0010 Workspace lifecycle states.")

(defparameter +workspace-terminal-states+
  '(:deleted)
  "Workspace states with no outgoing transitions.")

(defparameter +workspace-transition-table+
  '((:created :active :archived)
    (:active :suspended :archived)
    (:suspended :active :archived)
    (:archived :deleted))
  "Allowed RFC-0010 Workspace transitions.")

(defun %proper-list-p (object)
  (let ((slow object) (fast object))
    (loop
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast))
      (cond ((null fast) (return t))
            ((not (consp fast)) (return nil)))
      (setf fast (cdr fast) slow (cdr slow))
      (when (eq slow fast) (return nil)))))

(defun %plist-p (object)
  (and (%proper-list-p object) (evenp (length object))))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %valid-workspace-id-p (value)
  (and (%non-empty-string-p value)
       (<= (length value) 256)
       (every (lambda (character)
                (or (graphic-char-p character)
                    (not (member character '(#\Newline #\Return #\Tab) :test #'char=))))
              value)
       (not (member value '("." "..") :test #'string=))))

(defun %safe-data-p (value)
  (cond
    ((null value) t)
    ((or (keywordp value) (eq value t)) t)
    ((and (symbolp value) value) t)
    ((or (stringp value) (realp value) (characterp value)) t)
    ((and (vectorp value) (not (stringp value)))
     (every #'%safe-data-p value))
    ((consp value)
     (and (%proper-list-p value) (every #'%safe-data-p value)))
    (t nil)))

(defun %copy-data (value)
  (cond
    ((null value) nil)
    ((stringp value) (copy-seq value))
    ((consp value) (cons (%copy-data (car value)) (%copy-data (cdr value))))
    ((and (vectorp value) (not (stringp value))) (copy-seq value))
    (t value)))

(defun %validate-plist (value description)
  (unless (%plist-p value)
    (error 'invalid-workspace
           :reason (format nil "~A must be a property list, got ~S."
                           description value)))
  (loop for (key nil) on value by #'cddr
        do (unless (and key (symbolp key))
             (error 'invalid-workspace
                    :reason (format nil "~A key ~S must be a non-nil symbol."
                                    description key))))
  (copy-tree value))

(defun %validate-identifier-or-nil (value description)
  (cond
    ((null value) nil)
    ((%valid-workspace-id-p value) (copy-seq value))
    ((and (symbolp value) value (not (eq value t))) value)
    (t (error 'invalid-workspace
              :reason (format nil "~A must be NIL, a safe string, or a symbol, got ~S."
                              description value)))))

(defun %validate-workspace-policy (value description)
  (cond
    ((null value) nil)
    ((%plist-p value) (%validate-plist value description))
    ((or (symbolp value) (stringp value)) (if (stringp value) (copy-seq value) value))
    ((and (%proper-list-p value) (every #'%safe-data-p value)) (%copy-data value))
    (t (error 'invalid-workspace
              :reason (format nil "~A must be NIL, a plist, symbol, string, or safe list, got ~S."
                              description value)))))

(defun %validate-resource-ref (reference)
  (unless (%safe-data-p reference)
    (error 'workspace-resource-error
           :reason (format nil "Workspace resource reference must be safe data, got ~S."
                           reference)))
  (when (and (stringp reference) (not (plusp (length reference))))
    (error 'workspace-resource-error
           :reason "Workspace resource reference string must be non-empty."))
  (%copy-data reference))

(defun %validate-resource-refs (references)
  (unless (null references)
    (unless (%proper-list-p references)
      (error 'workspace-resource-error
             :reason (format nil "Workspace resource references must be a proper list, got ~S."
                             references))))
  (remove-duplicates (mapcar #'%validate-resource-ref references)
                     :test #'equal))

(defun workspace-state-p (state)
  "Return true when STATE is a canonical RFC-0010 Workspace state."
  (member state +workspace-states+ :test #'eq))

(defun workspace-terminal-state-p (state)
  "Return true when STATE is terminal."
  (member state +workspace-terminal-states+ :test #'eq))

(defun valid-workspace-transition-p (workspace-or-from &optional (old-or-to nil old-or-to-supplied-p) new)
  "Return true when a Workspace may transition between states.

Supports both (valid-workspace-transition-p workspace old new) and
(valid-workspace-transition-p old new)."
  (let* ((old (if (and old-or-to-supplied-p new) old-or-to workspace-or-from))
         (target (if (and old-or-to-supplied-p new) new old-or-to)))
    (cond
      ((or (not (workspace-state-p old)) (not (workspace-state-p target))) nil)
      ((eq old target) t)
      (t (member target (cdr (assoc old +workspace-transition-table+)) :test #'eq)))))

(defun workspace-transition-reason (from to)
  "Return a human-readable reason when FROM -> TO is invalid, or NIL."
  (unless (valid-workspace-transition-p from to)
    (format nil "Workspace cannot transition from ~S to ~S." from to)))

(defclass workspace ()
  ((workspace-id :initarg :workspace-id :initarg :id :reader %workspace-id)
   (state :initarg :state :initform :created :reader %workspace-state)
   (owner :initarg :owner :initform nil :reader %workspace-owner)
   (tenant-id :initarg :tenant-id :initform nil :reader %workspace-tenant-id)
   (resource-refs :initarg :resource-refs :initform nil
                  :reader %workspace-resource-refs)
   (root-reference :initarg :root-reference :initform nil
                   :reader %workspace-root-reference)
   (retention :initarg :retention :initform nil :reader %workspace-retention)
   (access-policy :initarg :access-policy :initform nil
                  :reader %workspace-access-policy)
   (created-at :initarg :created-at :reader %workspace-created-at)
   (updated-at :initarg :updated-at :reader %workspace-updated-at)
   (archived-at :initarg :archived-at :initform nil
                :reader %workspace-archived-at)
   (version :initarg :version :initform 1 :reader %workspace-version)
   (metadata :initarg :metadata :initform nil :reader %workspace-metadata))
  (:documentation "RFC-0010 Workspace entity. Owns identity, lifecycle,
ownership/tenant metadata, resource references, access-policy metadata, and
retention/archive rules; performs no filesystem or execution operations."))

(defun make-workspace (&key (workspace-id nil workspace-id-supplied-p) id
                            state owner tenant-id resource-refs root-reference
                            retention access-policy created-at updated-at
                            archived-at (version 1) metadata)
  "Create and validate a WORKSPACE entity."
  (let* ((id (if workspace-id-supplied-p workspace-id id))
         (state (or state :created))
         (now (platform-universal-time))
         (created (or created-at now))
         (updated (or updated-at created)))
    (unless (%valid-workspace-id-p id)
      (error 'invalid-workspace
             :reason (format nil "Workspace id must be a non-empty safe string, got ~S."
                             id)))
    (unless (workspace-state-p state)
      (error 'invalid-workspace
             :reason (format nil "Workspace state must be one of ~S, got ~S."
                             +workspace-states+ state)))
    (unless (or (null owner) (%valid-workspace-id-p owner))
      (error 'invalid-workspace
             :reason (format nil "Workspace owner must be NIL or a non-empty safe string, got ~S."
                             owner)))
    (unless (and (integerp version) (plusp version))
      (error 'invalid-workspace
             :reason (format nil "Workspace version must be a positive integer, got ~S."
                             version)))
    (make-instance 'workspace
                   :workspace-id (copy-seq id)
                   :state state
                   :owner (when owner (copy-seq owner))
                   :tenant-id (%validate-identifier-or-nil tenant-id "Workspace tenant id")
                   :resource-refs (%validate-resource-refs resource-refs)
                   :root-reference (let ((root (%validate-workspace-policy
                                                root-reference "Workspace root reference")))
                                     root)
                   :retention (%validate-workspace-policy retention "Workspace retention")
                   :access-policy (%validate-workspace-policy
                                   access-policy "Workspace access policy")
                   :created-at created
                   :updated-at updated
                   :archived-at archived-at
                   :version version
                   :metadata (%validate-plist metadata "Workspace metadata"))))

(defun workspace-id (workspace)
  "Return WORKSPACE's stable identifier."
  (check-type workspace workspace)
  (%workspace-id workspace))

(defun workspace-state (workspace)
  "Return WORKSPACE's lifecycle state."
  (check-type workspace workspace)
  (%workspace-state workspace))

(defun workspace-owner (workspace)
  "Return WORKSPACE's owner identifier."
  (check-type workspace workspace)
  (let ((owner (%workspace-owner workspace)))
    (if (stringp owner) (copy-seq owner) owner)))

(defun workspace-tenant-id (workspace)
  "Return WORKSPACE's tenant identifier."
  (check-type workspace workspace)
  (let ((tenant (%workspace-tenant-id workspace)))
    (if (stringp tenant) (copy-seq tenant) tenant)))

(defun workspace-resource-refs (workspace)
  "Return a fresh copy of WORKSPACE's resource references."
  (check-type workspace workspace)
  (%copy-data (%workspace-resource-refs workspace)))

(defun workspace-root-reference (workspace)
  "Return WORKSPACE's root reference."
  (check-type workspace workspace)
  (%copy-data (%workspace-root-reference workspace)))

(defun workspace-retention (workspace)
  "Return WORKSPACE's retention policy metadata."
  (check-type workspace workspace)
  (%copy-data (%workspace-retention workspace)))

(defun workspace-access-policy (workspace)
  "Return WORKSPACE's access policy metadata."
  (check-type workspace workspace)
  (%copy-data (%workspace-access-policy workspace)))

(defun workspace-created-at (workspace)
  "Return WORKSPACE creation timestamp."
  (check-type workspace workspace)
  (%workspace-created-at workspace))

(defun workspace-updated-at (workspace)
  "Return WORKSPACE update timestamp."
  (check-type workspace workspace)
  (%workspace-updated-at workspace))

(defun workspace-archived-at (workspace)
  "Return WORKSPACE archive timestamp, or NIL."
  (check-type workspace workspace)
  (%workspace-archived-at workspace))

(defun workspace-version (workspace)
  "Return WORKSPACE optimistic concurrency version."
  (check-type workspace workspace)
  (%workspace-version workspace))

(defun workspace-metadata (workspace)
  "Return a fresh copy of WORKSPACE metadata."
  (check-type workspace workspace)
  (copy-tree (%workspace-metadata workspace)))

(defun %workspace-ref-kind (reference)
  (cond
    ((and (%plist-p reference) (getf reference :kind)) (getf reference :kind))
    ((and (%plist-p reference) (getf reference :type)) (getf reference :type))
    (t nil)))

(defun %workspace-ref-id (reference)
  (cond
    ((stringp reference) reference)
    ((symbolp reference) (symbol-name reference))
    ((%plist-p reference)
     (or (getf reference :task-id)
         (getf reference :artifact-id)
         (getf reference :session-id)
         (getf reference :workspace-id)
         (getf reference :id)
         (getf reference :reference)))
    (t nil)))

(defun workspace-task-ids (workspace)
  "Return Task ids organized by WORKSPACE."
  (check-type workspace workspace)
  (let ((from-meta (getf (%workspace-metadata workspace) :task-ids)))
    (remove-duplicates
     (append (copy-list from-meta)
             (loop for ref in (%workspace-resource-refs workspace)
                   when (and (eq (%workspace-ref-kind ref) :task)
                             (%workspace-ref-id ref))
                     collect (%workspace-ref-id ref)))
     :test #'equal)))

(defun workspace-artifact-ids (workspace)
  "Return Artifact ids organized by WORKSPACE."
  (check-type workspace workspace)
  (let ((from-meta (getf (%workspace-metadata workspace) :artifact-ids)))
    (remove-duplicates
     (append (copy-list from-meta)
             (loop for ref in (%workspace-resource-refs workspace)
                   when (and (eq (%workspace-ref-kind ref) :artifact)
                             (%workspace-ref-id ref))
                     collect (%workspace-ref-id ref)))
     :test #'equal)))

(defun workspace-session-ids (workspace)
  "Return Session ids organized by WORKSPACE."
  (check-type workspace workspace)
  (let ((from-meta (getf (%workspace-metadata workspace) :session-ids)))
    (remove-duplicates
     (append (copy-list from-meta)
             (loop for ref in (%workspace-resource-refs workspace)
                   when (and (eq (%workspace-ref-kind ref) :session)
                             (%workspace-ref-id ref))
                     collect (%workspace-ref-id ref)))
     :test #'equal)))

(defun %copy-workspace (workspace &key state owner tenant-id resource-refs
                                   root-reference retention access-policy
                                   created-at updated-at archived-at version
                                   metadata)
  (make-instance 'workspace
                 :workspace-id (copy-seq (workspace-id workspace))
                 :state (or state (workspace-state workspace))
                 :owner (or owner (workspace-owner workspace))
                 :tenant-id (or tenant-id (workspace-tenant-id workspace))
                 :resource-refs (%validate-resource-refs
                                 (or resource-refs (workspace-resource-refs workspace)))
                 :root-reference (or root-reference
                                     (workspace-root-reference workspace))
                 :retention (or retention (workspace-retention workspace))
                 :access-policy (or access-policy (workspace-access-policy workspace))
                 :created-at (or created-at (workspace-created-at workspace))
                 :updated-at (or updated-at (platform-universal-time))
                 :archived-at (or archived-at (workspace-archived-at workspace))
                 :version (or version (workspace-version workspace))
                 :metadata (or metadata (workspace-metadata workspace))))

(defun workspace-to-plist (workspace)
  "Serialize WORKSPACE to a detached safe plist."
  (check-type workspace workspace)
  (list :workspace-id (workspace-id workspace)
        :state (workspace-state workspace)
        :owner (workspace-owner workspace)
        :tenant-id (workspace-tenant-id workspace)
        :resource-refs (workspace-resource-refs workspace)
        :root-reference (workspace-root-reference workspace)
        :retention (workspace-retention workspace)
        :access-policy (workspace-access-policy workspace)
        :created-at (workspace-created-at workspace)
        :updated-at (workspace-updated-at workspace)
        :archived-at (workspace-archived-at workspace)
        :version (workspace-version workspace)
        :metadata (workspace-metadata workspace)))

(defun workspace-from-plist (plist)
  "Deserialize a Workspace plist."
  (unless (%plist-p plist)
    (error 'invalid-workspace
           :reason (format nil "Workspace plist must be a property list, got ~S."
                           plist)))
  (make-workspace :workspace-id (or (getf plist :workspace-id) (getf plist :id))
                  :state (getf plist :state :created)
                  :owner (getf plist :owner nil)
                  :tenant-id (getf plist :tenant-id nil)
                  :resource-refs (getf plist :resource-refs nil)
                  :root-reference (getf plist :root-reference nil)
                  :retention (getf plist :retention nil)
                  :access-policy (getf plist :access-policy nil)
                  :created-at (getf plist :created-at nil)
                  :updated-at (getf plist :updated-at nil)
                  :archived-at (getf plist :archived-at nil)
                  :version (getf plist :version 1)
                  :metadata (getf plist :metadata nil)))

(defun workspace-describe (workspace)
  "Return a detached diagnostic plist for WORKSPACE."
  (workspace-to-plist workspace))
