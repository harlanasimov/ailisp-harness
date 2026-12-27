(in-package #:ailh-session)

;;; RFC-0010 Session aggregate lifecycle, relationship, and authorization service

(defun %session-auth-context-plist (context)
  (cond
    ((null context) nil)
    ((and (listp context)
          (handler-case (evenp (length context)) (type-error () nil))
          (loop for (key nil) on context by #'cddr always (keywordp key)))
     context)
    ((typep context 'context)
     (let ((metadata (handler-case (context-metadata context)
                       (error () nil))))
       (if (and (listp metadata)
                (loop for (key nil) on metadata by #'cddr always (keywordp key)))
           metadata
           nil)))
    (t nil)))

(defun %session-auth-principal (auth)
  (or (getf auth :principal) (getf auth :actor) (getf auth :agent-id)))

(defun %session-auth-decision-allowed-p (value)
  (cond
    ((null value) nil)
    ((eq value t) t)
    ((member value '(:allow :allowed) :test #'eq) t)
    ((and (consp value) (loop for (key nil) on value by #'cddr always (keywordp key)))
     (let ((decision (getf value :decision))
           (allowed (getf value :allowed))
           (allowed-p (getf value :allowed-p)))
       (cond
         ((member decision '(:deny :denied :require-approval :rejected) :test #'eq)
          nil)
         ((member decision '(:allow :allowed :allow-with-constraints) :test #'eq)
          t)
         ((or (eq allowed t) (eq allowed-p t)) t)
         ((or (eq allowed :false) (eq allowed nil)) nil)
         (t t))))
    (t t)))

(defun %session-evaluate-security-policy (auth action session-id)
  (let* ((manager (getf auth :security-manager))
         (principal (getf auth :principal))
         (principal-symbol (find-symbol "MAKE-SECURITY-PRINCIPAL" "AILH-SECURITY"))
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
                                   :action (or action :session-access)
                                   :resource (list :session-id session-id)
                                   :context auth))
                 (decision (funcall evaluate-symbol manager request)))
            (cond
              ((and denied-symbol (fboundp denied-symbol)
                    (funcall denied-symbol decision))
               (list :allowed-p nil :reason "Security policy denied session operation."))
              ((and allowed-symbol (fboundp allowed-symbol)
                    (not (funcall allowed-symbol decision)))
               (list :allowed-p nil
                     :reason "Security policy did not allow session operation."))
              (t (list :allowed-p t
                       :reason "Security policy allowed session operation."))))
        (error (condition)
          (list :allowed-p nil
                :reason (format nil "Security policy evaluation failed: ~A" condition)))))))

(defun %authorize-session (session-id action context &key session)
  (let* ((auth (%session-auth-context-plist context))
         (principal (%session-auth-principal auth))
         (owner (and session (getf (session-metadata session) :owner)))
         (request-tenant (getf auth :tenant-id))
         (tenant-id (and session (getf (session-metadata session) :tenant-id))))
    (when (and (or (eq (getf auth :denied) t) (getf auth :deny))
               (not (getf auth :override)))
      (error 'session-access-denied
             :session-id session-id :action action
             :reason (or (getf auth :deny-reason)
                         "Operation explicitly denied by context policy.")))
    (let ((denied-actions (getf auth :denied-actions)))
      (when (and denied-actions (member action denied-actions :test #'eq))
        (error 'session-access-denied
               :session-id session-id :action action
               :reason (format nil "Action ~S is denied by context policy." action))))
    (let ((allowed-actions (getf auth :allowed-actions)))
      (when (and allowed-actions (not (member action allowed-actions :test #'eq)))
        (error 'session-access-denied
               :session-id session-id :action action
               :reason (format nil "Action ~S is not in allowed actions." action))))
    (when (and owner principal
               (not (eq (getf auth :admin) t))
               (not (eq (getf auth :override) t)))
      (let ((principal-string (if (stringp principal) principal
                                  (princ-to-string principal))))
        (unless (string= principal-string (princ-to-string owner))
          (error 'session-access-denied
                 :session-id session-id :action action
                 :reason (format nil "Principal ~S is not owner ~S." principal owner)))))
    (when (and tenant-id request-tenant
               (not (string= (princ-to-string tenant-id)
                             (princ-to-string request-tenant)))
               (not (eq (getf auth :admin) t)))
      (error 'session-access-denied
             :session-id session-id :action action
             :reason "Principal tenant does not own this Session."))
    (let ((authorizer (getf auth :authorizer)))
      (when authorizer
        (let ((decision (handler-case
                            (funcall authorizer action (or session session-id) context)
                          (error (condition)
                            (error 'session-access-denied
                                   :session-id session-id :action action
                                   :reason (format nil "Authorizer failed: ~A" condition))))))
          (unless (%session-auth-decision-allowed-p decision)
            (error 'session-access-denied
                   :session-id session-id :action action
                   :reason "Authorizer denied session operation.")))))
    (let ((governance (getf auth :governance-hook)))
      (when governance
        (let ((decision (handler-case
                            (funcall governance action
                                     (or session session-id) context)
                          (error (condition)
                            (error 'session-access-denied
                                   :session-id session-id :action action
                                   :reason (format nil "Governance hook failed: ~A" condition))))))
          (unless (%session-auth-decision-allowed-p decision)
            (error 'session-access-denied
                   :session-id session-id :action action
                   :reason "Governance hook denied session operation.")))))
    (when (getf auth :security-manager)
      (let ((decision (%session-evaluate-security-policy auth action session-id)))
        (unless (getf decision :allowed-p)
          (error 'session-access-denied
                 :session-id session-id :action action
                 :reason (getf decision :reason)))))
    t))

(defun %session-emit-event (event-type payload context)
  (let ((kernel (or (and (typep context 'context) (context-kernel context))
                    (current-kernel))))
    (when kernel
      (handler-case
          (kernel-emit-event kernel event-type
                             :data payload
                             :source :session-service
                             :correlation-id (getf payload :session-id))
        (error () nil))))
  payload)

(defun %session-service-domain-store (service)
  (cond
    ((typep service 'session-service)
     (or (session-service-domain-store service)
         (let ((store (make-memory-session-domain-store)))
           (setf (slot-value service 'domain-store) store)
           store)))
    ((typep service 'session-domain-store) service)
    (t (error 'invalid-session-store
              :reason (format nil "Expected a SESSION-SERVICE or SESSION-DOMAIN-STORE, got ~S."
                              service)))))

(defun %generate-session-domain-id (service)
  (if (typep service 'session-service)
      (with-lock ((%session-service-domain-lock service))
        (incf (%session-service-domain-id-counter service))
        (format nil "session-~D-~D" (platform-universal-time)
                (%session-service-domain-id-counter service)))
      (format nil "session-~D" (platform-universal-time))))

(defun %validate-reference-list (values description)
  (unless (null values)
    (unless (and (listp values)
                 (handler-case (progn (length values) t) (type-error () nil)))
      (error 'invalid-session
             :reason (format nil "~A must be a proper list, got ~S." description values))))
  (dolist (value values)
    (unless (or (and (stringp value) (plusp (length value)))
                (and (symbolp value) value (not (eq value t)))
                (and (listp value)
                     (handler-case (evenp (length value)) (type-error () nil))))
      (error 'invalid-session
             :reason (format nil "~A entries must be stable identifiers, got ~S."
                             description value))))
  (copy-tree values))

(defun %session-history-entry (event &rest payload)
  (append (list :event event :at (platform-universal-time)) payload))

(defun %append-session-history (session entry)
  (append (session-history session) (list (copy-tree entry))))

(defun %require-session-domain (store session-id)
  (or (session-domain-store-get store session-id)
      (error 'unknown-session :session-id session-id)))

(defun %store-session-domain (store session)
  (session-domain-store-put store session))

(defun %transition-session-domain (store session-id new-state
                                   &key expected-version reason context
                                        event-type extra-payload closed-at)
  (let ((current (%require-session-domain store session-id)))
    (%authorize-session session-id :transition context :session current)
    (when (and expected-version
               (not (= expected-version (session-version current))))
      (error 'invalid-session
             :reason (format nil "Session ~S version conflict: expected ~S, actual ~S."
                             session-id expected-version (session-version current))))
    (unless (valid-session-transition-p (session-state current) new-state)
      (error 'invalid-session-transition
             :session-id session-id
             :from (session-state current)
             :to new-state
             :reason reason))
    (let* ((entry (%session-history-entry (or event-type :session/transition)
                                          :from (session-state current)
                                          :to new-state
                                          :reason reason))
           (updated
             (%copy-session-entity
              current
              :state new-state
              :version (1+ (session-version current))
              :updated-at (platform-universal-time)
              :closed-at (if (eq new-state :closed)
                             (or closed-at (platform-universal-time))
                             (session-closed-at current))
              :history (%append-session-history current entry)))
           (stored (%store-session-domain store updated)))
      (when event-type
        (%session-emit-event
         event-type
         (append (list :session-id session-id
                       :state new-state
                       :version (session-version stored)
                       :participants (session-participants stored)
                       :agent-ids (session-agent-ids stored)
                       :workspace-ids (session-workspace-ids stored)
                       :run-ids (session-run-ids stored)
                       :task-ids (session-task-ids stored)
                       :reason reason)
                 extra-payload)
         context))
      stored)))

(defgeneric create-session (service spec &optional context)
  (:documentation "Create an RFC-0010 Session aggregate from SPEC under CONTEXT."))
(defgeneric get-session (service session-id &optional context)
  (:documentation "Return the Session aggregate SESSION-ID."))
(defgeneric close-session (service session-id &key reason context)
  (:documentation "Close a Session without deleting its Runs, Tasks, or Artifacts."))
(defgeneric attach-session-run (service session-id run-id &optional context)
  (:documentation "Attach an opaque Run id reference to SESSION-ID."))
(defgeneric attach-session-task (service session-id task-id &optional context)
  (:documentation "Attach an opaque Task id reference to SESSION-ID."))
(defgeneric project-session-history (service session-id &key after limit context)
  (:documentation "Project a detached, bounded Session history view."))

(defmethod create-session ((service session-service) spec &optional context)
  (let ((store (%session-service-domain-store service)))
    (if (typep spec 'session)
        (let ((copy (%copy-session-entity spec)))
          (%store-session-domain store copy))
        (progn
          (unless (and (listp spec)
                       (handler-case (evenp (length spec)) (type-error () nil)))
            (error 'invalid-session
                   :reason (format nil "Session specification must be a plist, got ~S."
                                   spec)))
          (let* ((id (or (getf spec :session-id) (getf spec :id)
                         (%generate-session-domain-id service)))
                 (state (or (getf spec :state) :created))
                 (spec-metadata (or (getf spec :metadata) nil))
                 (auth-metadata
                   (append (when (getf spec :owner)
                             (list :owner (getf spec :owner)))
                           (when (getf spec :tenant-id)
                             (list :tenant-id (getf spec :tenant-id)))))
                 (metadata (append auth-metadata spec-metadata)))
            (%authorize-session id :create context)
            (when (session-domain-store-exists-p store id)
              (error 'session-already-exists :session-id id))
            (let* ((entry (%session-history-entry :session/created
                                                  :reason (getf spec :reason)))
                   (session
                     (make-session
                      :id id
                      :metadata metadata
                      :messages (getf spec :messages nil)
                      :steps (getf spec :steps nil)
                      :state state
                      :participants (%validate-reference-list
                                     (getf spec :participants nil)
                                     "Session participants")
                      :agent-ids (%validate-reference-list
                                  (or (getf spec :agent-ids)
                                      (getf spec :agents))
                                  "Session agent ids")
                      :run-ids (%validate-reference-list
                                (or (getf spec :run-ids)
                                    (getf spec :runs))
                                "Session run ids")
                      :task-ids (%validate-reference-list
                                 (or (getf spec :task-ids)
                                     (getf spec :tasks))
                                 "Session task ids")
                      :workspace-ids (%validate-reference-list
                                      (or (getf spec :workspace-ids)
                                          (getf spec :workspaces))
                                      "Session workspace ids")
                      :history-ref (getf spec :history-ref nil)
                      :history (list entry)
                      :version 1))
                   (stored (%store-session-domain store session)))
              (%session-emit-event
               :session/created
               (list :session-id id
                     :state (session-state stored)
                     :participants (session-participants stored)
                     :workspace-ids (session-workspace-ids stored))
               context)
              stored))))))

(defmethod create-session ((store session-domain-store) spec &optional context)
  (let ((service (make-session-service
                  :backend (make-memory-session-backend)
                  :domain-store store)))
    (create-session service spec context)))

(defmethod get-session ((service session-service) session-id &optional context)
  (let* ((store (%session-service-domain-store service))
         (session (%require-session-domain store session-id)))
    (%authorize-session session-id :read context :session session)
    session))

(defmethod get-session ((store session-domain-store) session-id &optional context)
  (let ((service (make-session-service
                  :backend (make-memory-session-backend)
                  :domain-store store)))
    (get-session service session-id context)))

(defun find-session (service session-id &optional context)
  "Return SESSION-ID or NIL; applies read authorization when present."
  (let* ((store (%session-service-domain-store service))
         (session (session-domain-store-get store session-id)))
    (when session
      (%authorize-session session-id :read context :session session))
    session))

(defun list-sessions (service &key state participant run-id task-id workspace-id
                                   limit context)
  "List Session aggregates with optional filters."
  (let* ((store (%session-service-domain-store service))
         (sessions (session-domain-store-list store))
         (filtered
           (remove-if-not
            (lambda (session)
              (and (or (null state) (eq state (session-state session)))
                   (or (null participant)
                       (member participant (session-participants session)
                               :test #'equal))
                   (or (null run-id) (member run-id (session-run-ids session)
                                             :test #'equal))
                   (or (null task-id) (member task-id (session-task-ids session)
                                              :test #'equal))
                   (or (null workspace-id)
                       (member workspace-id (session-workspace-ids session)
                               :test #'equal))))
            sessions)))
    (when (and limit (not (and (integerp limit) (>= limit 0))))
      (error 'invalid-session
             :reason (format nil "Session list limit must be a non-negative integer, got ~S."
                             limit)))
    (let ((limited (if limit
                       (subseq filtered 0 (min limit (length filtered)))
                       filtered)))
      (dolist (session limited)
        (%authorize-session (session-id session) :read context :session session))
      limited)))

(defgeneric activate-session (service session-id &optional context)
  (:documentation "Activate a created or idle Session."))
(defgeneric idle-session (service session-id &optional context)
  (:documentation "Mark an active Session idle."))
(defgeneric archive-session (service session-id &optional context)
  (:documentation "Archive a closed Session under retention."))

(defmethod activate-session ((service session-service) session-id &optional context)
  (let* ((store (%session-service-domain-store service))
         (current (%require-session-domain store session-id)))
    (when (eq (session-state current) :active)
      (return-from activate-session current))
    (%transition-session-domain store session-id :active
                                :context context
                                :reason "Session activated."
                                :event-type :session/activated)))

(defmethod activate-session ((store session-domain-store) session-id &optional context)
  (activate-session (make-session-service
                     :backend (make-memory-session-backend)
                     :domain-store store)
                    session-id context))

(defmethod idle-session ((service session-service) session-id &optional context)
  (let ((store (%session-service-domain-store service)))
    (%transition-session-domain store session-id :idle
                                :context context
                                :reason "Session idle."
                                :event-type :session/idle
                                :extra-payload (list :last-activity-at
                                                     (platform-universal-time)))))

(defmethod idle-session ((store session-domain-store) session-id &optional context)
  (idle-session (make-session-service
                 :backend (make-memory-session-backend)
                 :domain-store store)
                session-id context))

(defmethod close-session ((service session-service) session-id
                          &key reason context)
  (let ((store (%session-service-domain-store service))
        (reason-string (when reason
                         (if (stringp reason) (copy-seq reason)
                             (princ-to-string reason)))))
    (let ((current (%require-session-domain store session-id)))
      (%authorize-session session-id :close context :session current)
      (when (eq (session-state current) :closed)
        (return-from close-session current))
      (when (eq (session-state current) :archived)
        (error 'invalid-session-transition
               :session-id session-id
               :from :archived
               :to :closed
               :reason "Archived Sessions cannot be closed again."))
      (%transition-session-domain store session-id :closed
                                  :context context
                                  :reason reason-string
                                  :event-type :session/closed
                                  :extra-payload (list :reason reason-string)))))

(defmethod close-session ((store session-domain-store) session-id
                          &key reason context)
  (close-session (make-session-service
                  :backend (make-memory-session-backend)
                  :domain-store store)
                 session-id :reason reason :context context))

(defmethod archive-session ((service session-service) session-id &optional context)
  (let ((store (%session-service-domain-store service)))
    (%transition-session-domain store session-id :archived
                                :context context
                                :reason "Session archived under retention.")))

(defmethod archive-session ((store session-domain-store) session-id &optional context)
  (archive-session (make-session-service
                    :backend (make-memory-session-backend)
                    :domain-store store)
                   session-id context))

(defun %session-reference-allowed-p (context)
  (let ((auth (%session-auth-context-plist context)))
    (or (getf auth :allow-closed)
        (getf auth :allow-execution-reference)
        (getf auth :allow-archived))))

(defun %attach-session-reference (service session-id kind reference context)
  (let* ((store (%session-service-domain-store service))
         (current (%require-session-domain store session-id)))
    (%authorize-session session-id kind context :session current)
    (unless (or (and (stringp reference) (plusp (length reference)))
                (and (symbolp reference) reference (not (eq reference t))))
      (error 'invalid-session
             :reason (format nil "Session ~A reference must be a stable identifier, got ~S."
                             kind reference)))
    (when (and (session-terminal-state-p (session-state current))
               (not (%session-reference-allowed-p context)))
      (error 'invalid-session-transition
             :session-id session-id
             :from (session-state current)
             :to (session-state current)
             :reason "Closed or archived Sessions reject new execution references."))
    (let* ((accessor (case kind
                       (:run #'session-run-ids)
                       (:task #'session-task-ids)
                       (:agent #'session-agent-ids)
                       (:workspace #'session-workspace-ids)
                       (otherwise #'session-run-ids)))
           (existing (funcall accessor current)))
      (when (member reference existing :test #'equal)
        (return-from %attach-session-reference current))
      (let* ((entry (%session-history-entry :session/reference-attached
                                            :kind kind :reference reference))
             (updated
               (%copy-session-entity
                current
                :run-ids (if (eq kind :run)
                             (append (session-run-ids current) (list reference))
                             (session-run-ids current))
                :task-ids (if (eq kind :task)
                              (append (session-task-ids current) (list reference))
                              (session-task-ids current))
                :agent-ids (if (eq kind :agent)
                               (append (session-agent-ids current) (list reference))
                               (session-agent-ids current))
                :workspace-ids (if (eq kind :workspace)
                                   (append (session-workspace-ids current)
                                           (list reference))
                                   (session-workspace-ids current))
                :version (1+ (session-version current))
                :history (%append-session-history current entry))))
        (%store-session-domain store updated)))))

(defmethod attach-session-run ((service session-service) session-id run-id
                               &optional context)
  (%attach-session-reference service session-id :run run-id context))

(defmethod attach-session-run ((store session-domain-store) session-id run-id
                               &optional context)
  (attach-session-run (make-session-service
                       :backend (make-memory-session-backend)
                       :domain-store store)
                      session-id run-id context))

(defmethod attach-session-task ((service session-service) session-id task-id
                                &optional context)
  (%attach-session-reference service session-id :task task-id context))

(defmethod attach-session-task ((store session-domain-store) session-id task-id
                                &optional context)
  (attach-session-task (make-session-service
                        :backend (make-memory-session-backend)
                        :domain-store store)
                       session-id task-id context))

(defun attach-session-agent (service session-id agent-id &optional context)
  "Attach an agent id reference to SESSION-ID."
  (%attach-session-reference service session-id :agent agent-id context))

(defun attach-session-workspace (service session-id workspace-id &optional context)
  "Attach a Workspace id reference to SESSION-ID."
  (%attach-session-reference service session-id :workspace workspace-id context))

(defmethod project-session-history ((service session-service) session-id
                                    &key after limit context)
  (let* ((store (%session-service-domain-store service))
         (session (%require-session-domain store session-id)))
    (%authorize-session session-id :read context :session session)
    (let ((entries (session-history session)))
      (when after
        (setf entries
              (if (integerp after)
                  (subseq entries (min after (length entries)))
                  (remove-if-not (lambda (entry)
                                   (and (realp after)
                                        (numberp (getf entry :at))
                                        (> (getf entry :at) after)))
                                 entries))))
      (when limit
        (unless (and (integerp limit) (>= limit 0))
          (error 'invalid-session
                 :reason (format nil "Session history limit must be a non-negative integer, got ~S."
                                 limit)))
        (setf entries (subseq entries 0 (min limit (length entries)))))
      (list :session-id session-id
            :state (session-state session)
            :version (session-version session)
            :participants (session-participants session)
            :agent-ids (session-agent-ids session)
            :run-ids (session-run-ids session)
            :task-ids (session-task-ids session)
            :workspace-ids (session-workspace-ids session)
            :history-ref (session-history-ref session)
            :entries (copy-tree entries)
            :history (copy-tree entries)
            :count (length entries)
            :message-count (session-message-count session)
            :step-count (session-step-count session)))))

(defmethod project-session-history ((store session-domain-store) session-id
                                    &key after limit context)
  (project-session-history (make-session-service
                            :backend (make-memory-session-backend)
                            :domain-store store)
                           session-id :after after :limit limit :context context))

(defun session-domain-describe (service session-id &optional context)
  "Return a detached diagnostic plist for SESSION-ID."
  (let ((session (get-session service session-id context)))
    (list :session-id (session-id session)
          :state (session-state session)
          :version (session-version session)
          :participants (session-participants session)
          :agent-ids (session-agent-ids session)
          :run-ids (session-run-ids session)
          :task-ids (session-task-ids session)
          :workspace-ids (session-workspace-ids session)
          :history-ref (session-history-ref session)
          :history-count (length (session-history session)))))
