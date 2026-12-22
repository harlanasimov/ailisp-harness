(in-package #:ailh-orchestration)

;;; RFC-0005 shared context and versioned blackboard artifacts

(defparameter +blackboard-access-modes+
  '(:public :group :private)
  "Recognized blackboard access policy modes.")

(defun %blackboard-invalid (reason)
  (error 'invalid-blackboard :reason reason))

(defun %blackboard-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %validate-blackboard-id (value description)
  (unless (%blackboard-id-p value)
    (%blackboard-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun %validate-blackboard-access-policy (policy)
  (cond
    ((null policy) :group)
    ((member policy +blackboard-access-modes+ :test #'eq) policy)
    ((%plist-p policy)
     (%validate-metadata policy
                         (lambda (reason) (%blackboard-invalid reason)))
     (let ((mode (getf policy :mode)))
       (when (and mode (not (member mode +blackboard-access-modes+ :test #'eq)))
         (%blackboard-invalid
          (format nil "Unknown blackboard access mode ~S." mode))))
     (dolist (key '(:readers :writers))
       (let ((value (getf policy key)))
         (when value
           (unless (and (%proper-list-p value)
                        (every #'%blackboard-id-p value))
             (%blackboard-invalid
              (format nil "Blackboard access policy ~S must be a proper list of ids."
                      key))))))
     (%copy-data policy))
    (t
     (%blackboard-invalid
      (format nil "Blackboard access policy must be an access mode or plist, got ~S."
              policy)))))

(defclass shared-artifact ()
  ((id :initarg :id :reader shared-artifact-id)
   (version :initarg :version :initform 1 :reader shared-artifact-version)
   (owner :initarg :owner :reader shared-artifact-owner)
   (access-policy :initarg :access-policy :initform :group
                  :reader %shared-artifact-access-policy)
   (schema :initarg :schema :initform nil :reader %shared-artifact-schema)
   (provenance :initarg :provenance :initform nil
               :reader %shared-artifact-provenance)
   (trust-level :initarg :trust-level :initform :untrusted
                :reader shared-artifact-trust-level)
   (created-at :initarg :created-at :reader shared-artifact-created-at)
   (updated-at :initarg :updated-at :reader shared-artifact-updated-at)
   (content :initarg :content :initform nil :reader %shared-artifact-content)
   (metadata :initarg :metadata :initform nil :reader %shared-artifact-metadata))
  (:documentation "Immutable versioned artifact in an RFC-0005 shared blackboard."))

(defun make-shared-artifact (&key id (version 1) owner (access-policy :group)
                                  schema provenance (trust-level :untrusted)
                                  created-at updated-at content metadata)
  "Create a validated immutable SHARED-ARTIFACT."
  (%validate-blackboard-id id "Shared artifact id")
  (unless (and (integerp version) (plusp version))
    (%blackboard-invalid
     (format nil "Shared artifact version must be a positive integer, got ~S." version)))
  (%validate-blackboard-id owner "Shared artifact owner")
  (let ((normalized-policy (%validate-blackboard-access-policy access-policy)))
    (%validate-metadata provenance (lambda (reason) (%blackboard-invalid reason)))
    (%require-safe-data provenance "Shared artifact provenance"
                        (lambda (reason) (%blackboard-invalid reason)))
    (unless (and trust-level (symbolp trust-level))
      (%blackboard-invalid
       (format nil "Shared artifact trust level must be a non-NIL symbol, got ~S."
               trust-level)))
    (unless (or (null created-at) (realp created-at))
      (%blackboard-invalid
       (format nil "Shared artifact created-at must be NIL or a real, got ~S."
               created-at)))
    (unless (or (null updated-at) (realp updated-at))
      (%blackboard-invalid
       (format nil "Shared artifact updated-at must be NIL or a real, got ~S."
               updated-at)))
    (%require-safe-data content "Shared artifact content"
                        (lambda (reason) (%blackboard-invalid reason)))
    (%validate-value-schema content schema
                            (lambda (reason) (%blackboard-invalid reason))
                            "Shared artifact content")
    (%validate-metadata metadata (lambda (reason) (%blackboard-invalid reason)))
    (%require-safe-data metadata "Shared artifact metadata"
                        (lambda (reason) (%blackboard-invalid reason)))
    (let ((now (or updated-at created-at (platform-monotonic-seconds))))
      (make-instance 'shared-artifact
                     :id (%validate-blackboard-id id "Shared artifact id")
                     :version version
                     :owner (%validate-blackboard-id owner "Shared artifact owner")
                     :access-policy normalized-policy
                     :schema schema
                     :provenance (%copy-data provenance)
                     :trust-level trust-level
                     :created-at (or created-at now)
                     :updated-at now
                     :content (%copy-data content)
                     :metadata (%copy-data metadata)))))

(defun shared-artifact-access-policy (artifact)
  "Return a fresh copy of ARTIFACT's access policy."
  (check-type artifact shared-artifact)
  (%copy-data (%shared-artifact-access-policy artifact)))

(defun shared-artifact-schema (artifact)
  "Return ARTIFACT's validation schema."
  (check-type artifact shared-artifact)
  (%shared-artifact-schema artifact))

(defun shared-artifact-provenance (artifact)
  "Return a fresh copy of ARTIFACT's provenance plist."
  (check-type artifact shared-artifact)
  (%copy-data (%shared-artifact-provenance artifact)))

(defun shared-artifact-content (artifact)
  "Return a fresh copy of ARTIFACT's content."
  (check-type artifact shared-artifact)
  (%copy-data (%shared-artifact-content artifact)))

(defun shared-artifact-metadata (artifact)
  "Return a fresh copy of ARTIFACT's metadata plist."
  (check-type artifact shared-artifact)
  (%copy-data (%shared-artifact-metadata artifact)))

(defun shared-artifact-to-plist (artifact)
  "Serialize ARTIFACT to a portable safe plist for durable projection."
  (check-type artifact shared-artifact)
  (let ((schema (%shared-artifact-schema artifact)))
    (list :id (shared-artifact-id artifact)
          :version (shared-artifact-version artifact)
          :owner (shared-artifact-owner artifact)
          :access-policy (shared-artifact-access-policy artifact)
          :schema (when (%safe-data-p schema) (%copy-data schema))
          :provenance (shared-artifact-provenance artifact)
          :trust-level (shared-artifact-trust-level artifact)
          :created-at (shared-artifact-created-at artifact)
          :updated-at (shared-artifact-updated-at artifact)
          :content (shared-artifact-content artifact)
          :metadata (shared-artifact-metadata artifact))))

(defun shared-artifact-from-plist (plist)
  "Restore a SHARED-ARTIFACT from a portable plist."
  (unless (%plist-p plist)
    (%blackboard-invalid
     (format nil "Shared artifact data must be a plist, got ~S." plist)))
  (make-shared-artifact
   :id (getf plist :id)
   :version (getf plist :version 1)
   :owner (getf plist :owner)
   :access-policy (getf plist :access-policy :group)
   :schema (getf plist :schema nil)
   :provenance (getf plist :provenance nil)
   :trust-level (getf plist :trust-level :untrusted)
   :created-at (getf plist :created-at nil)
   :updated-at (getf plist :updated-at nil)
   :content (getf plist :content nil)
   :metadata (getf plist :metadata nil)))

(defun %shared-artifact-read-allowed-p (artifact reader)
  (let ((policy (%shared-artifact-access-policy artifact))
        (owner (shared-artifact-owner artifact)))
    (cond
      ((equal reader owner) t)
      ((member policy +blackboard-access-modes+ :test #'eq)
       (not (eq policy :private)))
      ((%plist-p policy)
       (let ((readers (getf policy :readers))
             (mode (getf policy :mode :group)))
         (cond
           ((and readers reader (member reader readers :test #'equal)) t)
           (readers nil)
           (t (not (eq mode :private))))))
      (t nil))))

(defun %shared-artifact-write-allowed-p (artifact writer)
  (let ((policy (%shared-artifact-access-policy artifact))
        (owner (shared-artifact-owner artifact)))
    (or (null writer)
        (equal writer owner)
        (and (%plist-p policy)
             (let ((writers (getf policy :writers)))
               (and writers writer (member writer writers :test #'equal)))))))

(defclass blackboard ()
  ((id :initarg :id :reader blackboard-id)
   (default-access-policy :initarg :default-access-policy :initform :group
                          :reader %blackboard-default-access-policy)
   (metadata :initarg :metadata :initform nil :reader %blackboard-metadata)
   (artifacts :initform (make-hash-table :test #'equal)
              :reader %blackboard-artifact-table)
   (history :initform (make-hash-table :test #'equal)
            :reader %blackboard-history-table)
   (order :initform '() :accessor %blackboard-order)
   (target :initarg :target :initform nil :accessor %blackboard-target)
   (lock :initform (make-lock :name "blackboard")
         :reader %blackboard-lock))
  (:documentation "Thread-safe versioned shared workspace for RFC-0005 blackboard collaboration."))

(defun make-blackboard (&key id (default-access-policy :group) metadata
                             target log handle)
  "Create an empty versioned BLACKBOARD, optionally auditing to a session target."
  (when (and log handle)
    (%blackboard-invalid "Specify at most one of :LOG or :HANDLE."))
  (let ((effective-target (or target log handle)))
    (when (and effective-target
               (not (or (typep effective-target 'session-log)
                        (typep effective-target 'session-handle))))
      (%blackboard-invalid
       (format nil "Blackboard target must be NIL, a SESSION-LOG, or SESSION-HANDLE, got ~S."
               effective-target)))
    (let ((effective-id (or id (format nil "blackboard-~A" (gensym "BB-")))))
      (%validate-blackboard-id effective-id "Blackboard id")
      (let ((policy (%validate-blackboard-access-policy default-access-policy)))
        (%validate-metadata metadata (lambda (reason) (%blackboard-invalid reason)))
        (%require-safe-data metadata "Blackboard metadata"
                            (lambda (reason) (%blackboard-invalid reason)))
        (make-instance 'blackboard
                       :id (%validate-blackboard-id effective-id "Blackboard id")
                       :default-access-policy policy
                       :metadata (%copy-data metadata)
                       :target effective-target)))))

(defun blackboard-default-access-policy (blackboard)
  "Return a copy of BLACKBOARD's default access policy."
  (check-type blackboard blackboard)
  (%copy-data (%blackboard-default-access-policy blackboard)))

(defun blackboard-metadata (blackboard)
  "Return a fresh copy of BLACKBOARD's metadata plist."
  (check-type blackboard blackboard)
  (%copy-data (%blackboard-metadata blackboard)))

(defun %blackboard-find-version (board artifact-id version)
  (let* ((history (gethash artifact-id (%blackboard-history-table board)))
         (candidates (if version
                         (remove-if-not (lambda (artifact)
                                          (= (shared-artifact-version artifact) version))
                                        history)
                         (last history))))
    (first candidates)))

(defun blackboard-artifact (board artifact-id &key reader version)
  "Return the immutable artifact ARTIFACT-ID from BOARD, optionally at VERSION."
  (check-type board blackboard)
  (%validate-blackboard-id artifact-id "Blackboard artifact id")
  (when (and version (not (and (integerp version) (plusp version))))
    (%blackboard-invalid
     (format nil "Artifact version must be NIL or a positive integer, got ~S." version)))
  (when (and reader (not (%blackboard-id-p reader)))
    (%blackboard-invalid
     (format nil "Reader must be NIL or a valid id, got ~S." reader)))
  (let ((artifact
          (with-lock ((%blackboard-lock board))
            (%blackboard-find-version board artifact-id version))))
    (unless artifact
      (error 'unknown-blackboard-artifact :artifact-id artifact-id))
    (unless (%shared-artifact-read-allowed-p artifact reader)
      (error 'blackboard-access-denied
             :artifact-id artifact-id :reader reader))
    artifact))

(defun blackboard-artifacts (board &key reader)
  "Return current artifacts in creation order, filtered by READER access when supplied."
  (check-type board blackboard)
  (with-lock ((%blackboard-lock board))
    (let ((artifacts
            (mapcar (lambda (id) (gethash id (%blackboard-artifact-table board)))
                    (%blackboard-order board))))
      (if reader
          (remove-if-not (lambda (artifact)
                           (%shared-artifact-read-allowed-p artifact reader))
                         artifacts)
          artifacts))))

(defun blackboard-snapshot (board &key reader)
  "Return an immutable snapshot list of current artifacts readable by READER."
  (blackboard-artifacts board :reader reader))

(defun blackboard-artifact-history (board artifact-id &key reader)
  "Return all versions of ARTIFACT-ID in order."
  (check-type board blackboard)
  (blackboard-artifact board artifact-id :reader reader)
  (with-lock ((%blackboard-lock board))
    (copy-list (gethash artifact-id (%blackboard-history-table board)))))

(defun %blackboard-audit (board action artifact)
  (let ((target (%blackboard-target board)))
    (when target
      (%append-extension
       target :blackboard
       (list :board-id (blackboard-id board)
             :action action
             :artifact (shared-artifact-to-plist artifact)
             :board (list :id (blackboard-id board)
                          :default-access-policy
                          (blackboard-default-access-policy board)
                          :metadata (blackboard-metadata board))))))
  board)

(defun blackboard-publish (board &key id owner content (access-policy nil access-policy-supplied-p)
                                     schema provenance (trust-level :untrusted) metadata)
  "Publish a new version-1 artifact to BOARD."
  (check-type board blackboard)
  (let* ((effective-id (or id (format nil "artifact-~A" (gensym "ART-"))))
         (effective-policy
           (if access-policy-supplied-p
               access-policy
               (%blackboard-default-access-policy board)))
         (artifact
           (make-shared-artifact
            :id effective-id :version 1 :owner owner
            :access-policy effective-policy :schema schema
            :provenance provenance :trust-level trust-level
            :content content :metadata metadata)))
    (with-lock ((%blackboard-lock board))
      (when (nth-value 1 (gethash effective-id (%blackboard-artifact-table board)))
        (%blackboard-invalid
         (format nil "Blackboard artifact ~S already exists." effective-id)))
      (setf (gethash effective-id (%blackboard-artifact-table board)) artifact)
      (setf (gethash effective-id (%blackboard-history-table board)) (list artifact))
      (setf (%blackboard-order board)
            (append (%blackboard-order board) (list effective-id))))
    (%blackboard-audit board :published artifact)
    artifact))

(defun blackboard-update (board artifact-id &key expected-version content
                                               owner provenance schema access-policy
                                               trust-level metadata writer)
  "Update ARTIFACT-ID using optimistic concurrency control on EXPECTED-VERSION."
  (check-type board blackboard)
  (%validate-blackboard-id artifact-id "Blackboard artifact id")
  (unless (and (integerp expected-version) (plusp expected-version))
    (%blackboard-invalid
     (format nil "Expected version must be a positive integer, got ~S." expected-version)))
  (let ((artifact
          (with-lock ((%blackboard-lock board))
            (let* ((history (gethash artifact-id (%blackboard-history-table board)))
                   (current (last history)))
              (unless current
                (error 'unknown-blackboard-artifact :artifact-id artifact-id))
              (let ((current-artifact (first current)))
                (unless (= expected-version (shared-artifact-version current-artifact))
                  (error 'blackboard-version-conflict
                         :artifact-id artifact-id
                         :expected expected-version
                         :current (shared-artifact-version current-artifact)))
                (unless (%shared-artifact-write-allowed-p current-artifact writer)
                  (error 'blackboard-access-denied
                         :artifact-id artifact-id :reader writer))
                (let ((next (make-shared-artifact
                             :id artifact-id
                             :version (1+ (shared-artifact-version current-artifact))
                             :owner (or owner (shared-artifact-owner current-artifact))
                             :access-policy (or access-policy
                                                (%shared-artifact-access-policy current-artifact))
                             :schema (or schema (%shared-artifact-schema current-artifact))
                             :provenance (or provenance
                                             (%shared-artifact-provenance current-artifact))
                             :trust-level (or trust-level
                                              (shared-artifact-trust-level current-artifact))
                             :created-at (shared-artifact-created-at current-artifact)
                             :updated-at (platform-monotonic-seconds)
                             :content content
                             :metadata (or metadata
                                           (%shared-artifact-metadata current-artifact)))))
                  (setf (gethash artifact-id (%blackboard-artifact-table board)) next)
                  (setf (gethash artifact-id (%blackboard-history-table board))
                        (append history (list next)))
                  next))))))
    (%blackboard-audit board :updated artifact)
    artifact))

(defgeneric create-shared-context (group-id &key default-access-policy metadata
                                            target log handle)
  (:documentation "Create a shared blackboard context for GROUP-ID."))

(defmethod create-shared-context (group-id &key (default-access-policy :group) metadata
                                            target log handle)
  (make-blackboard :id group-id
                   :default-access-policy default-access-policy
                   :metadata metadata
                   :target target :log log :handle handle))

(defgeneric publish-task-artifact (store task-id artifact
                                   &key artifact-id owner schema provenance
                                        trust-level access-policy)
  (:documentation "Publish ARTIFACT for TASK-ID into a shared context STORE."))

(defmethod publish-task-artifact (store task-id artifact
                                  &key artifact-id owner schema provenance
                                       (trust-level :untrusted) access-policy)
  (check-type store blackboard)
  (%validate-blackboard-id task-id "Task id")
  (let ((effective-id
          (or artifact-id
              (format nil "task-~A-artifact-~A" task-id (gensym "ART-")))))
    (blackboard-publish
     store
     :id effective-id
     :owner (or owner task-id)
     :content artifact
     :access-policy access-policy
     :schema schema
     :provenance (append (list :source :task :task-id task-id :trust-level trust-level)
                         provenance)
     :trust-level trust-level
     :metadata (list :task-id task-id))))

(defgeneric retrieve-task-artifact (store task-id artifact-id &key reader)
  (:documentation "Retrieve ARTIFACT-ID associated with TASK-ID from shared context STORE."))

(defmethod retrieve-task-artifact (store task-id artifact-id &key reader)
  (check-type store blackboard)
  (%validate-blackboard-id task-id "Task id")
  (let ((artifact (blackboard-artifact store artifact-id :reader reader)))
    (unless (equal task-id (getf (shared-artifact-metadata artifact) :task-id))
      (%blackboard-invalid
       (format nil "Artifact ~S is not associated with task ~S."
               artifact-id task-id)))
    artifact))

(defgeneric share-agent-context (source target policy
                                 &key artifact-id owner metadata)
  (:documentation "Share a versioned snapshot from SOURCE blackboard into TARGET."))

(defgeneric update-shared-context (context artifact
                                   &key expected-version writer owner provenance
                                        schema access-policy trust-level metadata
                                        content)
  (:documentation "Update a shared context artifact using optimistic version checks."))

(defmethod share-agent-context (source target policy
                                &key artifact-id owner metadata)
  (check-type source blackboard)
  (check-type target blackboard)
  (let* ((access-policy (%validate-blackboard-access-policy policy))
         (snapshot
           (mapcar (lambda (artifact)
                     (list :id (shared-artifact-id artifact)
                           :version (shared-artifact-version artifact)
                           :owner (shared-artifact-owner artifact)
                           :trust-level (shared-artifact-trust-level artifact)
                           :provenance (shared-artifact-provenance artifact)
                           :content (shared-artifact-content artifact)))
                   (blackboard-snapshot source))))
    (blackboard-publish
     target
     :id (or artifact-id (format nil "shared-~A" (gensym "SHARED-")))
     :owner (or owner :shared-context)
     :content snapshot
     :access-policy access-policy
     :provenance (list :source :shared-context
                       :source-blackboard (blackboard-id source)
                       :trust-level :untrusted)
     :trust-level :untrusted
     :metadata metadata)))

(defmethod update-shared-context (context artifact
                                  &key expected-version writer owner provenance
                                       schema access-policy trust-level metadata
                                       content)
  (check-type context blackboard)
  (cond
    ((typep artifact 'shared-artifact)
     (blackboard-update
      context
      (shared-artifact-id artifact)
      :expected-version (or expected-version (shared-artifact-version artifact))
      :writer writer
      :owner (or owner (shared-artifact-owner artifact))
      :provenance (or provenance (shared-artifact-provenance artifact))
      :schema (or schema (shared-artifact-schema artifact))
      :access-policy (or access-policy (shared-artifact-access-policy artifact))
      :trust-level (or trust-level (shared-artifact-trust-level artifact))
      :metadata (or metadata (shared-artifact-metadata artifact))
      :content (if content content (shared-artifact-content artifact))))
    ((%plist-p artifact)
     (blackboard-update
      context
      (or (getf artifact :id) (getf artifact :artifact-id))
      :expected-version (or expected-version (getf artifact :expected-version))
      :writer writer
      :owner (or owner (getf artifact :owner))
      :provenance (or provenance (getf artifact :provenance))
      :schema (or schema (getf artifact :schema))
      :access-policy (or access-policy (getf artifact :access-policy))
      :trust-level (or trust-level (getf artifact :trust-level))
      :metadata (or metadata (getf artifact :metadata))
      :content (if content content (getf artifact :content))))
    (t
     (blackboard-update
      context artifact
      :expected-version expected-version
      :writer writer
      :owner owner
      :provenance provenance
      :schema schema
      :access-policy access-policy
      :trust-level trust-level
      :metadata metadata
      :content content))))

;;; Durable projection and restore

(defun blackboard-to-plist (board)
  "Serialize BOARD into a portable plist including current artifacts and version history."
  (check-type board blackboard)
  (with-lock ((%blackboard-lock board))
    (let ((artifacts
            (mapcar (lambda (id)
                      (shared-artifact-to-plist
                       (gethash id (%blackboard-artifact-table board))))
                    (%blackboard-order board)))
          (history
            (loop for id in (%blackboard-order board)
                  append (mapcar #'shared-artifact-to-plist
                                 (gethash id (%blackboard-history-table board))))))
      (list :id (blackboard-id board)
            :default-access-policy (%copy-data (%blackboard-default-access-policy board))
            :metadata (%copy-data (%blackboard-metadata board))
            :artifacts artifacts
            :history history))))

(defun blackboard-from-plist (plist &key target)
  "Restore a BLACKBOARD from portable PLIST, preserving artifact version history."
  (unless (%plist-p plist)
    (%blackboard-invalid
     (format nil "Blackboard data must be a plist, got ~S." plist)))
  (let* ((board (make-blackboard
                 :id (getf plist :id)
                 :default-access-policy (getf plist :default-access-policy :group)
                 :metadata (getf plist :metadata nil)
                 :target target))
         (history-data (or (getf plist :history)
                           (getf plist :artifacts)
                           nil))
         (current-data (or (getf plist :artifacts) nil)))
    (unless (%proper-list-p history-data)
      (%blackboard-invalid "Blackboard data :history must be a proper list."))
    (let ((history-table (make-hash-table :test #'equal))
          (current-table (make-hash-table :test #'equal))
          (order '()))
      (dolist (artifact-plist history-data)
        (let ((artifact (shared-artifact-from-plist artifact-plist))
              (id (getf artifact-plist :id)))
          (unless (member id order :test #'equal)
            (setf order (append order (list id))))
          (setf (gethash id history-table)
                (append (gethash id history-table)
                        (list artifact)))))
      (dolist (history (loop for id in order
                             collect (stable-sort (copy-list (gethash id history-table))
                                                  #'< :key #'shared-artifact-version)))
        (let ((id (shared-artifact-id (first history))))
          (setf (gethash id history-table) history)
          (setf (gethash id current-table) (first (last history)))))
      (dolist (artifact-plist current-data)
        (let* ((artifact (shared-artifact-from-plist artifact-plist))
               (id (shared-artifact-id artifact)))
          (unless (member id order :test #'equal)
            (setf order (append order (list id))))
          (setf (gethash id current-table) artifact)
          (unless (gethash id history-table)
            (setf (gethash id history-table) (list artifact)))))
      (with-lock ((%blackboard-lock board))
        (setf (slot-value board 'artifacts) current-table
              (slot-value board 'history) history-table
              (%blackboard-order board) order)))
    board))

(defun project-blackboards (target)
  "Project durable blackboards and version histories from TARGET extension events."
  (let ((boards (make-hash-table :test #'equal))
        (board-order '()))
    (dolist (event (%extension-events target :kind :blackboard))
      (let* ((data (%copy-extension-data event))
             (board-id (getf data :board-id))
             (action (getf data :action))
             (artifact-data (getf data :artifact))
             (board-meta (getf data :board)))
        (when board-id
          (unless (nth-value 1 (gethash board-id boards))
            (setf board-order (append board-order (list board-id)))
            (setf (gethash board-id boards)
                  (list :id board-id
                        :default-access-policy
                        (or (getf board-meta :default-access-policy) :group)
                        :metadata (or (getf board-meta :metadata) nil)
                        :artifact-order '()
                        :artifacts (make-hash-table :test #'equal)
                        :history '())))
          (let ((state (gethash board-id boards)))
            (when board-meta
              (setf (getf state :default-access-policy)
                    (or (getf board-meta :default-access-policy)
                        (getf state :default-access-policy))
                    (getf state :metadata)
                    (or (getf board-meta :metadata)
                        (getf state :metadata))))
            (when (and (%plist-p artifact-data) (getf artifact-data :id))
              (let* ((artifact-id (getf artifact-data :id))
                     (snapshot (%copy-data artifact-data)))
                (unless (member artifact-id (getf state :artifact-order)
                                :test #'equal)
                  (setf (getf state :artifact-order)
                        (append (getf state :artifact-order)
                                (list artifact-id))))
                (setf (gethash artifact-id (getf state :artifacts)) snapshot)
                (setf (getf state :history)
                      (append (getf state :history) (list snapshot)))))
            (when action
              (setf (getf state :last-action) action))
            (setf (gethash board-id boards) state)))))
    (mapcar
     (lambda (board-id)
       (let* ((state (gethash board-id boards))
              (artifacts
                (mapcar (lambda (artifact-id)
                          (gethash artifact-id (getf state :artifacts)))
                        (getf state :artifact-order))))
         (list :id board-id
               :default-access-policy (getf state :default-access-policy)
               :metadata (%copy-data (getf state :metadata))
               :artifacts artifacts
               :history (getf state :history))))
     board-order)))

(defun project-blackboard (target board-id)
  "Project a durable blackboard plist for BOARD-ID, or NIL."
  (%validate-blackboard-id board-id "Blackboard id")
  (find board-id (project-blackboards target)
        :key (lambda (board) (getf board :id))
        :test #'equal))

(defun restore-blackboard (target board-id)
  "Restore BOARD-ID from TARGET extension events, retaining the audit target for future updates."
  (let ((data (project-blackboard target board-id)))
    (unless data
      (%blackboard-invalid
       (format nil "No durable blackboard data for ~S." board-id)))
    (blackboard-from-plist data :target target)))

(defun restore-blackboards (target)
  "Restore all projected blackboards from TARGET."
  (mapcar (lambda (data)
            (blackboard-from-plist data :target target))
          (project-blackboards target)))
