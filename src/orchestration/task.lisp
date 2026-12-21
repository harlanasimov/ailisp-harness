(in-package #:lisp-harness.orchestration)

;;; Durable task DAG records

(defparameter +task-statuses+ '(:pending :in_progress :completed :blocked :cancelled))

(defclass <task-record> ()
  ((id :initarg :id :reader task-id)
   (title :initarg :title :reader task-title)
   (description :initarg :description :initform "" :reader task-description)
   (status :initarg :status :initform :pending :reader task-status)
   (blocked-by :initarg :blocked-by :initform nil)
   (owner :initarg :owner :initform nil :reader task-owner)
   (write-scopes :initarg :write-scopes :initform nil)
   (revision :initarg :revision :initform 1 :reader task-revision)
   (metadata :initarg :metadata :initform nil))
  (:documentation "Durable task DAG record with status, blockers, owner, and advisory write scopes."))

(defun %task-invalid (reason)
  (error 'invalid-task :reason reason))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %validate-task-id (id description)
  (unless (%non-empty-string-p id)
    (%task-invalid (format nil "~A must be a non-empty string, got ~S." description id)))
  (copy-seq id))

(defun %validate-task-string-list (values description &key allow-nil)
  (unless (or (and allow-nil (null values))
              (and (%proper-list-p values) (every #'%non-empty-string-p values)))
    (%task-invalid (format nil "~A must be a list of non-empty strings, got ~S."
                           description values)))
  (copy-list values))

(defun %validate-task-status (status)
  (unless (member status +task-statuses+ :test #'eq)
    (%task-invalid (format nil "Task status must be one of ~S, got ~S."
                           +task-statuses+ status)))
  status)

(defun %validate-task-metadata (metadata)
  (let ((result (%validate-metadata metadata
                                    (lambda (reason) (%task-invalid reason)))))
    (unless (or (null result)
                (and (listp result)
                     (every (lambda (value)
                              (or (null value) (symbolp value) (stringp value)
                                  (integerp value)))
                            (loop for (nil value) on result by #'cddr collect value))))
      (%task-invalid "Task metadata values must be NIL, symbols, strings, or integers."))
    (copy-list result)))

(defun make-task-record (&key id title (description "") (status :pending)
                              blocked-by owner write-scopes (revision 1) metadata)
  "Create and validate a <TASK-RECORD>."
  (%validate-task-id id "Task id")
  (unless (stringp title)
    (%task-invalid (format nil "Task title must be a string, got ~S." title)))
  (unless (or (null description) (stringp description))
    (%task-invalid (format nil "Task description must be NIL or a string, got ~S." description)))
  (%validate-task-status status)
  (let ((blockers (%validate-task-string-list blocked-by "Task blockedBy" :allow-nil t))
        (scopes (%validate-task-string-list write-scopes "Task write scopes" :allow-nil t)))
    (when (member id blockers :test #'string=)
      (error 'task-dependency-cycle :task-id id :task-ids (list id id)))
    (unless (or (null owner) (%non-empty-string-p owner))
      (%task-invalid (format nil "Task owner must be NIL or a non-empty string, got ~S."
                             owner)))
    (unless (and (integerp revision) (plusp revision))
      (%task-invalid (format nil "Task revision must be a positive integer, got ~S."
                             revision)))
    (make-instance '<task-record>
                   :id (copy-seq id)
                   :title title
                   :description (or description "")
                   :status status
                   :blocked-by blockers
                   :owner (when owner (copy-seq owner))
                   :write-scopes scopes
                   :revision revision
                   :metadata (%validate-task-metadata metadata))))

(defun task-blocked-by (task)
  "Return a fresh copy of TASK's blockedBy task ids."
  (check-type task <task-record>)
  (copy-list (slot-value task 'blocked-by)))

(defun task-write-scopes (task)
  "Return a fresh copy of TASK's advisory write scopes."
  (check-type task <task-record>)
  (copy-list (slot-value task 'write-scopes)))

(defun task-metadata (task)
  "Return a fresh copy of TASK's metadata plist."
  (check-type task <task-record>)
  (copy-list (slot-value task 'metadata)))

(defun task-record-to-plist (task)
  "Serialize TASK to a safe plist."
  (check-type task <task-record>)
  (list :id (task-id task)
        :title (task-title task)
        :description (task-description task)
        :status (task-status task)
        :blocked-by (task-blocked-by task)
        :owner (task-owner task)
        :write-scopes (task-write-scopes task)
        :revision (task-revision task)
        :metadata (task-metadata task)))

(defun task-record-from-plist (plist)
  "Deserialize a task record plist."
  (unless (%plist-p plist)
    (%task-invalid (format nil "Task record must be a property list, got ~S." plist)))
  (make-task-record
   :id (getf plist :id)
   :title (getf plist :title)
   :description (getf plist :description "")
   :status (getf plist :status :pending)
   :blocked-by (getf plist :blocked-by nil)
   :owner (getf plist :owner nil)
   :write-scopes (getf plist :write-scopes nil)
   :revision (getf plist :revision 1)
   :metadata (getf plist :metadata nil)))

;;; Projection

(defun %task-cycle-path (records candidate-id)
  (let ((by-id (make-hash-table :test #'equal))
        (state (make-hash-table :test #'equal))
        (found nil))
    (dolist (record records)
      (setf (gethash (task-id record) by-id) record))
    (labels ((visit (id stack)
               (when (or found (not (nth-value 1 (gethash id by-id)))) (return-from visit nil))
               (case (gethash id state)
                 (:done nil)
                 (:visiting
                  (let* ((tail (member id stack :test #'string=))
                         (cycle (reverse (cons id tail))))
                    (setf found cycle)))
                 (otherwise
                  (setf (gethash id state) :visiting)
                  (dolist (dependency (task-blocked-by (gethash id by-id)))
                    (visit dependency (cons id stack)))
                  (setf (gethash id state) :done)))))
      (visit candidate-id nil))
    found))

(defun %project-task-records (target)
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :task))
      (let* ((data (%copy-extension-data event))
             (plist (getf data :task))
             (record (task-record-from-plist plist))
             (id (task-id record)))
        (unless (nth-value 1 (gethash id by-id))
          (setf order (append order (list id))))
        (setf (gethash id by-id) record)))
    (mapcar (lambda (id) (gethash id by-id)) order)))

(defun project-tasks (target)
  "Project TARGET (<SESSION-LOG> or <SESSION-HANDLE>) into current task records."
  (unless (or (typep target '<session-log>) (typep target '<session-handle>))
    (error 'invalid-orchestration-target
           :reason (format nil "Expected a <SESSION-LOG> or <SESSION-HANDLE>, got ~S."
                           target)))
  (%project-task-records target))

(defun task-projection (target)
  "Return a deterministic list of task record plists from TARGET."
  (mapcar #'task-record-to-plist (project-tasks target)))

;;; Task store operations

(defclass <task-store> ()
  ((target :initarg :target
           :reader task-store-target))
  (:documentation "Event-sourced task DAG store over a session log or write handle."))

(defun make-task-store (&key log handle)
  "Create a <TASK-STORE> over exactly one of LOG or HANDLE."
  (unless (or (and log (not handle)) (and handle (not log)))
    (error 'invalid-task :reason "Specify exactly one of :LOG or :HANDLE."))
  (let ((target (or log handle)))
    (unless (or (typep target '<session-log>) (typep target '<session-handle>))
      (error 'invalid-task
             :reason (format nil "Task store target must be a log or handle, got ~S."
                             target)))
    (make-instance '<task-store> :target target)))

(defun task-store-log (store)
  "Return STORE's underlying session log or write handle."
  (check-type store <task-store>)
  (task-store-target store))

(defun %task-validate-references (records candidate)
  (let ((known (make-hash-table :test #'equal)))
    (dolist (record records)
      (setf (gethash (task-id record) known) record))
    (setf (gethash (task-id candidate) known) candidate)
    (dolist (dependency (task-blocked-by candidate))
      (unless (nth-value 1 (gethash dependency known))
        (error 'unknown-task :task-id dependency)))))

(defun %task-append-record (store action record)
  (%append-extension (task-store-log store)
                     :task
                     (list :action action :task (task-record-to-plist record))
                     :source "task-store"
                     :flush t)
  record)

(defun task-store-create (store &key id title (description "") (status :pending)
                                    blocked-by owner write-scopes metadata)
  "Create and durably append a task record, returning the new record."
  (check-type store <task-store>)
  (let ((records (%project-task-records (task-store-log store))))
    (when (find id records :key #'task-id :test #'string=)
      (error 'duplicate-task :task-id id))
    (let* ((candidate (make-task-record :id id :title title
                                        :description description :status status
                                        :blocked-by blocked-by :owner owner
                                        :write-scopes write-scopes :metadata metadata))
           (all (append records (list candidate))))
      (%task-validate-references all candidate)
      (let ((cycle (%task-cycle-path all (task-id candidate))))
        (when cycle
          (error 'task-dependency-cycle
                 :task-id (task-id candidate)
                 :task-ids cycle)))
      (%task-append-record store :created candidate))))

(defun task-store-find (store task-id)
  "Return the current task record for TASK-ID, or NIL."
  (check-type store <task-store>)
  (find task-id (%project-task-records (task-store-log store))
        :key #'task-id :test #'string=))

(defun task-store-tasks (store)
  "Return all current task records for STORE in creation order."
  (check-type store <task-store>)
  (%project-task-records (task-store-log store)))

(defun %task-ready-p (record records)
  (and (member (task-status record) '(:pending :in_progress) :test #'eq)
       (every (lambda (dependency-id)
                (let ((dependency (find dependency-id records
                                        :key #'task-id :test #'string=)))
                  (and dependency (eq (task-status dependency) :completed))))
              (task-blocked-by record))))

(defun task-store-query (store &key status owner ready-only)
  "Query current tasks by STATUS, OWNER, and optional READY-ONLY predicate."
  (check-type store <task-store>)
  (when (and status (not (member status +task-statuses+ :test #'eq)))
    (%task-invalid (format nil "Unknown task status ~S." status)))
  (when (and owner (not (%non-empty-string-p owner)))
    (%task-invalid (format nil "Task owner filter must be NIL or a non-empty string, got ~S."
                           owner)))
  (let ((records (%project-task-records (task-store-log store))))
    (remove-if-not
     (lambda (record)
       (and (or (null status) (eq status (task-status record)))
            (or (null owner) (equal owner (task-owner record)))
            (or (not ready-only) (%task-ready-p record records))))
     records)))

(defun task-store-update (store task-id &key expected-revision
                                             (title nil title-supplied-p)
                                             (description nil description-supplied-p)
                                             (status nil status-supplied-p)
                                             (blocked-by nil blocked-by-supplied-p)
                                             (owner nil owner-supplied-p)
                                             (write-scopes nil write-scopes-supplied-p)
                                             (metadata nil metadata-supplied-p))
  "Compare-and-set update TASK-ID using EXPECTED-REVISION and return the new record."
  (check-type store <task-store>)
  (let* ((records (%project-task-records (task-store-log store)))
         (current (find task-id records :key #'task-id :test #'string=)))
    (unless current
      (error 'unknown-task :task-id task-id))
    (unless (and (integerp expected-revision) (plusp expected-revision))
      (%task-invalid (format nil "Expected revision must be a positive integer, got ~S."
                             expected-revision)))
    (unless (= expected-revision (task-revision current))
      (error 'task-revision-conflict
             :task-id task-id
             :expected expected-revision
             :current (task-revision current)))
    (let* ((candidate
             (make-task-record
              :id task-id
              :title (if title-supplied-p title (task-title current))
              :description (if description-supplied-p description (task-description current))
              :status (if status-supplied-p status (task-status current))
              :blocked-by (if blocked-by-supplied-p blocked-by (task-blocked-by current))
              :owner (if owner-supplied-p owner (task-owner current))
              :write-scopes (if write-scopes-supplied-p
                                write-scopes (task-write-scopes current))
              :revision (1+ (task-revision current))
              :metadata (if metadata-supplied-p metadata (task-metadata current))))
           (replaced (mapcar (lambda (record)
                               (if (string= task-id (task-id record)) candidate record))
                             records)))
      (%task-validate-references replaced candidate)
      (let ((cycle (%task-cycle-path replaced task-id)))
        (when cycle
          (error 'task-dependency-cycle :task-id task-id :task-ids cycle)))
      (%task-append-record store :updated candidate))))

;;; Model-facing task tools

(defun %parse-task-status-string (value)
  (when value
    (let* ((normalized (substitute #\_ #\- (string-upcase value)))
           (keyword (intern normalized :keyword)))
      (unless (member keyword +task-statuses+ :test #'eq)
        (%task-invalid (format nil "Unknown task status string ~S." value)))
      keyword)))

(defun task-tool-definitions ()
  "Return model tool definitions for creating, updating, and querying tasks."
  (list
   (make-tool-definition
    :id :task_create
    :description "Create a durable task record in the task DAG."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :title :type 'string :required-p t)
          (make-tool-parameter :name :description :type 'string :default "")
          (make-tool-parameter :name :blocked_by :type 'list :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :write_scopes :type 'list :default nil)))
   (make-tool-definition
    :id :task_update
    :description "Compare-and-set update a durable task record."
    :parameters
    (list (make-tool-parameter :name :id :type 'string :required-p t)
          (make-tool-parameter :name :expected_revision :type 'integer :required-p t)
          (make-tool-parameter :name :title :type '(or null string) :default nil)
          (make-tool-parameter :name :description :type '(or null string) :default nil)
          (make-tool-parameter :name :status :type '(or null string) :default nil)
          (make-tool-parameter :name :blocked_by :type 'list :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :write_scopes :type 'list :default nil)))
   (make-tool-definition
    :id :task_query
    :description "Query durable task records and readiness."
    :parameters
    (list (make-tool-parameter :name :status :type '(or null string) :default nil)
          (make-tool-parameter :name :owner :type '(or null string) :default nil)
          (make-tool-parameter :name :ready_only :type 'boolean :default nil)))))

(defun %render-task-line (record)
  (format nil "~A [~A] rev=~D owner=~A blockedBy=~{~A~^,~} scopes=~{~A~^,~} title=~A"
          (task-id record)
          (task-status record)
          (task-revision record)
          (or (task-owner record) "-")
          (task-blocked-by record)
          (task-write-scopes record)
          (task-title record)))

(defun task-tool-handlers (store)
  "Return a tool-handler plist for task create/update/query over STORE."
  (check-type store <task-store>)
  (list
   :task_create
   (lambda (arguments execution-context)
     (declare (ignore execution-context))
     (let ((record
             (task-store-create
              store
              :id (getf arguments :id)
              :title (getf arguments :title)
              :description (or (getf arguments :description) "")
              :blocked-by (getf arguments :blocked_by nil)
              :owner (getf arguments :owner nil)
              :write-scopes (getf arguments :write_scopes nil))))
       (%render-task-line record)))
   :task_update
   (lambda (arguments execution-context)
     (declare (ignore execution-context))
     (let ((update-args
             (list :expected-revision (getf arguments :expected_revision))))
       (when (getf arguments :title nil)
         (setf update-args (append update-args (list :title (getf arguments :title)))))
       (when (getf arguments :description nil)
         (setf update-args (append update-args
                                   (list :description (getf arguments :description)))))
       (when (getf arguments :status nil)
         (setf update-args (append update-args
                                   (list :status
                                         (%parse-task-status-string
                                          (getf arguments :status))))))
       (when (getf arguments :blocked_by nil)
         (setf update-args (append update-args
                                   (list :blocked-by (getf arguments :blocked_by)))))
       (when (getf arguments :owner nil)
         (setf update-args (append update-args
                                   (list :owner (getf arguments :owner)))))
       (when (getf arguments :write_scopes nil)
         (setf update-args (append update-args
                                   (list :write-scopes
                                         (getf arguments :write_scopes)))))
       (%render-task-line
        (apply #'task-store-update store (getf arguments :id) update-args))))
   :task_query
   (lambda (arguments execution-context)
     (declare (ignore execution-context))
     (let ((records
             (task-store-query
              store
              :status (%parse-task-status-string (getf arguments :status nil))
              :owner (getf arguments :owner nil)
              :ready-only (getf arguments :ready_only nil))))
       (if (null records)
           "(no tasks)"
           (with-output-to-string (stream)
             (dolist (record records)
               (write-string (%render-task-line record) stream)
               (terpri stream))))))))

(defun make-task-tool-executor (store)
  "Create a <TOOL-EXECUTOR> with the model task tools bound to STORE."
  (make-tool-executor :handlers (task-tool-handlers store)))
