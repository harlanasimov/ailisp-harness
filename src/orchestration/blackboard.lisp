(in-package #:ailh-orchestration)

;;; RFC-0005 versioned blackboard operations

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
