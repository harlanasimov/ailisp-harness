(in-package #:ailh-workspace)

(defparameter +workspace-service-contract-version+ "1.0"
  "Contract version for the :WORKSPACE-SERVICE domain service.")

(defclass workspace-service ()
  ((store :initarg :store :initform nil :reader workspace-service-store)
   (event-kernel :initarg :event-kernel :initform nil
                 :reader %workspace-service-event-kernel)
   (event-sink :initarg :event-sink :initform nil
               :reader %workspace-service-event-sink)
   (lock :initform (make-lock :name "workspace-service")
         :reader %workspace-service-lock)
   (id-counter :initform 0 :accessor %workspace-service-id-counter))
  (:documentation "RFC-0010 Workspace domain service over a replaceable WORKSPACE-STORE."))

(defun make-workspace-service (&key store event-kernel event-sink)
  "Create a WORKSPACE-SERVICE over STORE (in-memory when omitted)."
  (let ((store (or store (make-memory-workspace-store))))
    (unless (typep store 'workspace-store)
      (error 'invalid-workspace
             :reason (format nil "Workspace service requires a WORKSPACE-STORE, got ~S."
                             store)))
    (make-instance 'workspace-service
                   :store store
                   :event-kernel event-kernel
                   :event-sink event-sink)))

(defun workspace-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service workspace-service)
  (let ((workspaces (workspace-store-list (workspace-service-store service))))
    (list :service-id :workspace-service
          :store-type (type-of (workspace-service-store service))
          :workspace-count (length workspaces)
          :state-counts
          (loop for state in +workspace-states+
                for count = (count state workspaces :key #'workspace-state)
                when (plusp count)
                  collect (cons state count)))))

(defun %auth-context-plist (context)
  (cond
    ((null context) nil)
    ((%plist-p context) context)
    ((typep context 'context)
     (let ((metadata (handler-case (context-metadata context)
                       (error () nil))))
       (if (%plist-p metadata) metadata nil)))
    (t nil)))

(defun %auth-principal (auth)
  (or (getf auth :principal) (getf auth :actor) (getf auth :agent-id)))

(defun %auth-principal-id (principal)
  (cond
    ((null principal) nil)
    ((stringp principal) principal)
    ((symbolp principal) (symbol-name principal))
    (t (princ-to-string principal))))

(defun %coerce-auth-decision-allowed (value)
  (cond
    ((null value) nil)
    ((eq value t) t)
    ((member value '(:allow :allowed) :test #'eq) t)
    ((and (consp value) (%plist-p value))
     (let ((decision (getf value :decision))
           (allowed (getf value :allowed))
           (allowed-p (getf value :allowed-p)))
       (cond
         ((member decision '(:deny :denied :require-approval :rejected)
                  :test #'eq)
          nil)
         ((member decision '(:allow :allowed :allow-with-constraints)
                  :test #'eq)
          t)
         ((or (eq allowed t) (eq allowed-p t)) t)
         ((or (eq allowed :false) (eq allowed nil)) nil)
         (t t))))
    (t t)))

(defun %evaluate-security-manager-policy (auth action workspace-id)
  (let* ((manager (getf auth :security-manager))
         (principal (getf auth :principal))
         (principal-symbol (and (null principal)
                                (find-symbol "MAKE-SECURITY-PRINCIPAL" "AILH-SECURITY")))
         (request-symbol (find-symbol "MAKE-SECURITY-REQUEST" "AILH-SECURITY"))
         (evaluate-symbol (find-symbol "EVALUATE-POLICY" "AILH-SECURITY"))
         (denied-symbol (find-symbol "POLICY-DECISION-DENIED-P" "AILH-SECURITY"))
         (allowed-symbol (find-symbol "POLICY-DECISION-ALLOWED-P" "AILH-SECURITY")))
    (when (and manager request-symbol evaluate-symbol
               (fboundp request-symbol) (fboundp evaluate-symbol))
      (handler-case
          (let* ((principal-object
                   (cond
                     ((and (symbolp principal) principal) principal)
                     ((and principal-symbol (fboundp principal-symbol)
                           (stringp principal))
                      (funcall principal-symbol :id principal :kind :user))
                     (t nil)))
                 (request (funcall request-symbol
                                   :principal principal-object
                                   :action (or action :workspace-access)
                                   :resource (list :workspace-id workspace-id)
                                   :context auth))
                 (decision (funcall evaluate-symbol manager request)))
            (cond
              ((and denied-symbol (fboundp denied-symbol)
                    (funcall denied-symbol decision))
               (list :allowed-p nil :reason "Security policy denied workspace operation."))
              ((and allowed-symbol (fboundp allowed-symbol)
                    (not (funcall allowed-symbol decision)))
               (list :allowed-p nil
                     :reason "Security policy did not allow workspace operation."))
              (t (list :allowed-p t
                       :reason "Security policy allowed workspace operation."))))
        (error (condition)
          (list :allowed-p nil
                :reason (format nil "Security policy evaluation failed: ~A" condition)))))))

(defun %authorize-workspace (service workspace-id action context &key workspace)
  (declare (ignore service))
  (let* ((auth (%auth-context-plist context))
         (principal (%auth-principal auth))
         (owner (and workspace (workspace-owner workspace)))
         (tenant-id (and workspace (workspace-tenant-id workspace)))
         (request-tenant (getf auth :tenant-id)))
    (when (and (or (eq (getf auth :denied) t) (getf auth :deny))
               (not (getf auth :override)))
      (error 'workspace-access-denied
             :workspace-id workspace-id :action action
             :reason (or (getf auth :deny-reason)
                         "Operation explicitly denied by context policy.")))
    (let ((denied-actions (getf auth :denied-actions)))
      (when (and denied-actions (member action denied-actions :test #'eq))
        (error 'workspace-access-denied
               :workspace-id workspace-id :action action
               :reason (format nil "Action ~S is denied by context policy." action))))
    (let ((allowed-actions (getf auth :allowed-actions)))
      (when (and allowed-actions (not (member action allowed-actions :test #'eq)))
        (error 'workspace-access-denied
               :workspace-id workspace-id :action action
               :reason (format nil "Action ~S is not in allowed actions." action))))
    (when (and owner principal
               (not (eq (getf auth :admin) t))
               (not (eq (getf auth :override) t)))
      (let ((principal-string (%auth-principal-id principal)))
        (unless (and principal-string (string= principal-string owner))
          (error 'workspace-access-denied
                 :workspace-id workspace-id :action action
                 :reason (format nil "Principal ~S is not owner ~S."
                                 principal owner)))))
    (when (and tenant-id request-tenant
               (not (string= (princ-to-string tenant-id)
                             (princ-to-string request-tenant)))
               (not (eq (getf auth :admin) t)))
      (error 'workspace-access-denied
             :workspace-id workspace-id :action action
             :reason "Principal tenant does not own this Workspace."))
    (let ((policy (and workspace (workspace-access-policy workspace))))
      (when (%plist-p policy)
        (let ((policy-denied (getf policy :denied))
              (policy-actions (getf policy :denied-actions)))
          (when (or (eq policy-denied t)
                    (and policy-actions (member action policy-actions :test #'eq)))
            (error 'workspace-access-denied
                   :workspace-id workspace-id :action action
                   :reason "Workspace access policy denies the operation.")))))
    (let ((authorizer (getf auth :authorizer)))
      (when authorizer
        (let ((decision (handler-case
                            (funcall authorizer action
                                     (or workspace workspace-id) context)
                          (error (condition)
                            (error 'workspace-access-denied
                                   :workspace-id workspace-id :action action
                                   :reason (format nil "Authorizer failed: ~A"
                                                   condition))))))
          (unless (%coerce-auth-decision-allowed decision)
            (error 'workspace-access-denied
                   :workspace-id workspace-id :action action
                   :reason "Authorizer denied workspace operation.")))))
    (let ((governance (getf auth :governance-hook)))
      (when governance
        (let ((decision (handler-case
                            (funcall governance action
                                     (or workspace workspace-id) context)
                          (error (condition)
                            (error 'workspace-access-denied
                                   :workspace-id workspace-id :action action
                                   :reason (format nil "Governance hook failed: ~A"
                                                   condition))))))
          (unless (%coerce-auth-decision-allowed decision)
            (error 'workspace-access-denied
                   :workspace-id workspace-id :action action
                   :reason "Governance hook denied workspace operation.")))))
    (when (getf auth :security-manager)
      (let ((decision (%evaluate-security-manager-policy auth action workspace-id)))
        (unless (getf decision :allowed-p)
          (error 'workspace-access-denied
                 :workspace-id workspace-id :action action
                 :reason (getf decision :reason)))))
    t))

(defun %emit-workspace-event (service event-type payload context)
  (let* ((kernel (or (and (typep context 'context) (context-kernel context))
                     (%workspace-service-event-kernel service)
                     (current-kernel)))
         (sink (%workspace-service-event-sink service)))
    (when sink
      (funcall sink event-type payload))
    (when kernel
      (handler-case
          (kernel-emit-event kernel event-type
                             :data payload
                             :source :workspace-service
                             :correlation-id (getf payload :workspace-id))
        (error () nil))))
  payload)

(defun %workspace-service-for-dispatch (service)
  (if (typep service 'workspace-service)
      service
      (make-workspace-service :store service)))

(defun %generate-workspace-id (service)
  (with-lock ((%workspace-service-lock service))
    (incf (%workspace-service-id-counter service))
    (format nil "workspace-~D-~D" (platform-universal-time)
            (%workspace-service-id-counter service))))

(defun %find-workspace-or-nil (service workspace-id)
  (workspace-store-get (workspace-service-store
                        (if (typep service 'workspace-service)
                            service
                            (%workspace-service-for-dispatch service)))
                       workspace-id))

(defun %require-workspace (service workspace-id)
  (or (%find-workspace-or-nil service workspace-id)
      (error 'unknown-workspace :workspace-id workspace-id)))

(defun %store-workspace (service workspace)
  (workspace-store-put (workspace-service-store service) workspace))

(defun %transition-workspace (service workspace-id new-state
                              &key expected-version reason context
                                   event-type extra-payload)
  (let* ((service (%workspace-service-for-dispatch service))
         (current (%require-workspace service workspace-id)))
    (%authorize-workspace service workspace-id :transition context :workspace current)
    (when (and expected-version
               (not (= expected-version (workspace-version current))))
      (error 'workspace-version-conflict
             :workspace-id workspace-id
             :expected-version expected-version
             :actual-version (workspace-version current)))
    (unless (valid-workspace-transition-p (workspace-state current) new-state)
      (error 'invalid-workspace-transition
             :workspace-id workspace-id
             :from (workspace-state current)
             :to new-state
             :reason reason))
    (let* ((updated (%copy-workspace
                     current
                     :state new-state
                     :version (1+ (workspace-version current))
                     :archived-at (if (eq new-state :archived)
                                      (platform-universal-time)
                                      (workspace-archived-at current))))
           (stored (%store-workspace service updated)))
      (when event-type
        (%emit-workspace-event
         service event-type
         (append (list :workspace-id workspace-id
                       :state new-state
                       :version (workspace-version stored)
                       :owner (workspace-owner stored)
                       :tenant-id (workspace-tenant-id stored)
                       :retention (workspace-retention stored))
                 extra-payload)
         context))
      stored)))

(defgeneric create-workspace (service spec &optional context)
  (:documentation "Create a Workspace from SPEC under CONTEXT authorization."))
(defgeneric get-workspace (service workspace-id &optional context)
  (:documentation "Return the Workspace entity WORKSPACE-ID."))
(defgeneric suspend-workspace (service workspace-id &key reason context)
  (:documentation "Suspend an active Workspace."))
(defgeneric resume-workspace (service workspace-id &optional context)
  (:documentation "Resume a suspended Workspace."))
(defgeneric archive-workspace (service workspace-id &key reason context)
  (:documentation "Archive an active or suspended Workspace."))
(defgeneric delete-workspace (service workspace-id &key retention-policy context)
  (:documentation "Delete an archived Workspace respecting retention policy."))
(defgeneric add-workspace-resource (service workspace-id resource-reference &optional context)
  (:documentation "Associate an explicit resource reference with a Workspace."))

(defmethod create-workspace ((service workspace-service) spec &optional context)
  (if (typep spec 'workspace)
      (create-workspace service (workspace-to-plist spec) context)
      (progn
        (unless (%plist-p spec)
          (error 'invalid-workspace
                 :reason (format nil "Workspace specification must be a plist, got ~S."
                                 spec)))
        (let* ((id (or (getf spec :workspace-id) (getf spec :id)
                       (%generate-workspace-id service)))
               (owner (or (getf spec :owner)
                          (%auth-principal-id (%auth-principal
                                               (%auth-context-plist context)))
                          "system"))
               (workspace
                 (make-workspace
                  :workspace-id id
                  :state (or (getf spec :state) :created)
                  :owner owner
                  :tenant-id (getf spec :tenant-id nil)
                  :resource-refs (getf spec :resource-refs nil)
                  :root-reference (getf spec :root-reference nil)
                  :retention (getf spec :retention nil)
                  :access-policy (getf spec :access-policy nil)
                  :metadata (getf spec :metadata nil))))
          (%authorize-workspace service (workspace-id workspace) :create context)
          (when (workspace-store-exists-p (workspace-service-store service)
                                          (workspace-id workspace))
            (error 'duplicate-workspace :workspace-id (workspace-id workspace)))
          (let ((stored (%store-workspace service workspace)))
            (%emit-workspace-event
             service :workspace/created
             (list :workspace-id (workspace-id stored)
                   :owner (workspace-owner stored)
                   :tenant-id (workspace-tenant-id stored)
                   :state (workspace-state stored)
                   :resource-refs (workspace-resource-refs stored))
             context)
            stored)))))

(defmethod create-workspace ((store workspace-store) spec &optional context)
  (create-workspace (make-workspace-service :store store) spec context))

(defmethod get-workspace ((service workspace-service) workspace-id &optional context)
  (let ((workspace (%require-workspace service workspace-id)))
    (%authorize-workspace service workspace-id :read context :workspace workspace)
    workspace))

(defmethod get-workspace ((store workspace-store) workspace-id &optional context)
  (get-workspace (make-workspace-service :store store) workspace-id context))

(defun find-workspace (service workspace-id &optional context)
  "Return WORKSPACE-ID or NIL; applies read authorization when present."
  (let* ((service (%workspace-service-for-dispatch service))
         (workspace (%find-workspace-or-nil service workspace-id)))
    (when workspace
      (%authorize-workspace service workspace-id :read context :workspace workspace))
    workspace))

(defun list-workspaces (service &key owner tenant-id state limit context)
  "List Workspaces with optional filters."
  (let* ((service (%workspace-service-for-dispatch service))
         (workspaces (workspace-store-list (workspace-service-store service)))
         (filtered
           (remove-if-not
            (lambda (workspace)
              (and (or (null owner) (equal owner (workspace-owner workspace)))
                   (or (null tenant-id)
                       (equal tenant-id (workspace-tenant-id workspace)))
                   (or (null state) (eq state (workspace-state workspace)))))
            workspaces)))
    (when (and limit (not (and (integerp limit) (>= limit 0))))
      (error 'invalid-workspace
             :reason (format nil "Workspace list limit must be a non-negative integer, got ~S."
                             limit)))
    (let ((limited (if limit
                       (subseq filtered 0 (min limit (length filtered)))
                       filtered)))
      (dolist (workspace limited)
        (%authorize-workspace service (workspace-id workspace) :read
                              context :workspace workspace))
      limited)))

(defun update-workspace (service workspace-id patch &optional context)
  "Update Workspace owner/tenant/root/resource/retention/access/metadata fields."
  (let* ((service (%workspace-service-for-dispatch service))
         (current (%require-workspace service workspace-id)))
    (unless (%plist-p patch)
      (error 'invalid-workspace
             :reason (format nil "Workspace update patch must be a plist, got ~S."
                             patch)))
    (%authorize-workspace service workspace-id :update context :workspace current)
    (when (workspace-terminal-state-p (workspace-state current))
      (error 'invalid-workspace-transition
             :workspace-id workspace-id
             :from (workspace-state current)
             :to (workspace-state current)
             :reason "Deleted Workspaces are terminal and cannot be updated."))
    (let ((expected-version (getf patch :expected-version)))
      (when (and expected-version
                 (not (= expected-version (workspace-version current))))
        (error 'workspace-version-conflict
               :workspace-id workspace-id
               :expected-version expected-version
               :actual-version (workspace-version current))))
    (%store-workspace
     service
     (%copy-workspace
      current
      :owner (if (member :owner patch)
                 (getf patch :owner)
                 (workspace-owner current))
      :tenant-id (if (member :tenant-id patch)
                     (getf patch :tenant-id)
                     (workspace-tenant-id current))
      :resource-refs (if (member :resource-refs patch)
                         (getf patch :resource-refs)
                         (workspace-resource-refs current))
      :root-reference (if (member :root-reference patch)
                          (getf patch :root-reference)
                          (workspace-root-reference current))
      :retention (if (member :retention patch)
                     (getf patch :retention)
                     (workspace-retention current))
      :access-policy (if (member :access-policy patch)
                         (getf patch :access-policy)
                         (workspace-access-policy current))
      :metadata (if (member :metadata patch)
                    (getf patch :metadata)
                    (workspace-metadata current))
      :version (1+ (workspace-version current))))))

(defgeneric activate-workspace (service workspace-id &optional context)
  (:documentation "Activate a created Workspace."))

(defmethod activate-workspace ((service workspace-service) workspace-id &optional context)
  (let ((current (%require-workspace service workspace-id)))
    (when (eq (workspace-state current) :active)
      (return-from activate-workspace current))
    (%transition-workspace service workspace-id :active
                           :context context
                           :reason "Workspace activated."
                           :event-type :workspace/activated)))

(defmethod activate-workspace ((store workspace-store) workspace-id &optional context)
  (activate-workspace (make-workspace-service :store store) workspace-id context))

(defmethod suspend-workspace ((service workspace-service) workspace-id
                             &key reason context)
  (let* ((reason-string (if (null reason) nil
                            (if (stringp reason) (copy-seq reason)
                                (princ-to-string reason)))))
    (%transition-workspace service workspace-id :suspended
                           :context context
                           :reason (or reason-string "Workspace suspended.")
                           :event-type :workspace/suspended
                           :extra-payload (list :reason reason-string))))

(defmethod suspend-workspace ((store workspace-store) workspace-id
                             &key reason context)
  (suspend-workspace (make-workspace-service :store store) workspace-id
                     :reason reason :context context))

(defmethod resume-workspace ((service workspace-service) workspace-id &optional context)
  (let ((current (%require-workspace service workspace-id)))
    (unless (eq (workspace-state current) :suspended)
      (error 'invalid-workspace-transition
             :workspace-id workspace-id
             :from (workspace-state current)
             :to :active
             :reason "Only a suspended Workspace may be resumed."))
    (%transition-workspace service workspace-id :active
                           :context context
                           :reason "Workspace resumed."
                           :event-type :workspace/activated)))

(defmethod resume-workspace ((store workspace-store) workspace-id &optional context)
  (resume-workspace (make-workspace-service :store store) workspace-id context))

(defmethod archive-workspace ((service workspace-service) workspace-id
                             &key reason context)
  (let* ((reason-string (if (null reason) nil
                            (if (stringp reason) (copy-seq reason)
                                (princ-to-string reason)))))
    (%transition-workspace service workspace-id :archived
                           :context context
                           :reason (or reason-string "Workspace archived.")
                           :event-type :workspace/archived
                           :extra-payload (list :reason reason-string
                                                :retention
                                                (workspace-retention
                                                 (%require-workspace service workspace-id))))))

(defmethod archive-workspace ((store workspace-store) workspace-id
                             &key reason context)
  (archive-workspace (make-workspace-service :store store) workspace-id
                     :reason reason :context context))

(defun %plist-key-present-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %retention-blocks-delete-p (workspace retention-policy)
  (let* ((workspace-policy (workspace-retention workspace))
         (policies (list retention-policy workspace-policy)))
    (some
     (lambda (policy)
       (cond
         ((null policy) nil)
         ((member policy '(:retain :keep :retain-only :permanent :hold)
                  :test #'eq) t)
         ((and (stringp policy)
               (member (string-downcase policy)
                       '("retain" "keep" "permanent" "hold") :test #'string=)) t)
         ((%plist-p policy)
          (or (and (%plist-key-present-p policy :delete-allowed-p)
                   (not (getf policy :delete-allowed-p)))
              (member (getf policy :policy) '(:retain :keep :permanent :hold)
                      :test #'eq)
              (eq (getf policy :retain) t)
              (eq (getf policy :deny-delete) t)))
         (t nil)))
     policies)))

(defmethod delete-workspace ((service workspace-service) workspace-id
                             &key retention-policy context)
  (let ((current (%require-workspace service workspace-id)))
    (%authorize-workspace service workspace-id :delete context :workspace current)
    (unless (eq (workspace-state current) :archived)
      (error 'invalid-workspace-transition
             :workspace-id workspace-id
             :from (workspace-state current)
             :to :deleted
             :reason "Workspace must be archived before deletion."))
    (when (%retention-blocks-delete-p current retention-policy)
      (error 'workspace-retention-conflict
             :workspace-id workspace-id
             :policy (or retention-policy (workspace-retention current))))
    (%transition-workspace service workspace-id :deleted
                           :context context
                           :reason "Workspace deleted under retention policy."
                           :event-type :workspace/deleted
                           :extra-payload (list :retention-policy retention-policy))))

(defmethod delete-workspace ((store workspace-store) workspace-id
                             &key retention-policy context)
  (delete-workspace (make-workspace-service :store store) workspace-id
                    :retention-policy retention-policy :context context))

(defmethod add-workspace-resource ((service workspace-service) workspace-id
                                   resource-reference &optional context)
  (let* ((current (%require-workspace service workspace-id))
         (reference (%validate-resource-ref resource-reference)))
    (%authorize-workspace service workspace-id :write context :workspace current)
    (when (workspace-terminal-state-p (workspace-state current))
      (error 'invalid-workspace-transition
             :workspace-id workspace-id
             :from (workspace-state current)
             :to (workspace-state current)
             :reason "Deleted Workspaces cannot accept resources."))
    (when (member reference (workspace-resource-refs current) :test #'equal)
      (return-from add-workspace-resource current))
    (%store-workspace service
                      (%copy-workspace
                       current
                       :resource-refs (append (workspace-resource-refs current)
                                              (list reference))
                       :version (1+ (workspace-version current))))))

(defmethod add-workspace-resource ((store workspace-store) workspace-id
                                   resource-reference &optional context)
  (add-workspace-resource (make-workspace-service :store store)
                          workspace-id resource-reference context))

(defun remove-workspace-resource (service workspace-id resource-reference
                                  &optional context)
  "Remove an explicit resource reference from WORKSPACE-ID."
  (let* ((service (%workspace-service-for-dispatch service))
         (current (%require-workspace service workspace-id)))
    (%authorize-workspace service workspace-id :write context :workspace current)
    (when (workspace-terminal-state-p (workspace-state current))
      (error 'invalid-workspace-transition
             :workspace-id workspace-id
             :from (workspace-state current)
             :to (workspace-state current)
             :reason "Deleted Workspaces cannot update resources."))
    (%store-workspace
     service
     (%copy-workspace
      current
      :resource-refs (remove resource-reference (workspace-resource-refs current)
                             :test #'equal)
      :version (1+ (workspace-version current))))))

(defun %associate-workspace-named-resource (service workspace-id kind id context)
  (add-workspace-resource
   service workspace-id
   (list :kind kind
         (case kind
           (:task :task-id)
           (:artifact :artifact-id)
           (:session :session-id)
           (otherwise :id))
         id)
   context))

(defun workspace-associate-task (service workspace-id task-id &optional context)
  "Organize TASK-ID under WORKSPACE-ID using a stable reference."
  (unless (%valid-workspace-id-p task-id)
    (error 'workspace-resource-error
           :workspace-id workspace-id
           :reason (format nil "Task reference must be a safe string, got ~S."
                           task-id)))
  (%associate-workspace-named-resource service workspace-id :task task-id context))

(defun workspace-associate-artifact (service workspace-id artifact-id &optional context)
  "Organize ARTIFACT-ID under WORKSPACE-ID using a stable reference."
  (unless (%valid-workspace-id-p artifact-id)
    (error 'workspace-resource-error
           :workspace-id workspace-id
           :reason (format nil "Artifact reference must be a safe string, got ~S."
                           artifact-id)))
  (%associate-workspace-named-resource service workspace-id :artifact
                                        artifact-id context))

(defun workspace-associate-session (service workspace-id session-id &optional context)
  "Associate SESSION-ID under WORKSPACE-ID using a stable reference."
  (unless (%valid-workspace-id-p session-id)
    (error 'workspace-resource-error
           :workspace-id workspace-id
           :reason (format nil "Session reference must be a safe string, got ~S."
                           session-id)))
  (%associate-workspace-named-resource service workspace-id :session
                                        session-id context))
