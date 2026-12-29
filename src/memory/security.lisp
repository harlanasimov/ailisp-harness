(in-package #:ailh-memory)

(defgeneric authorize-memory-access
    (service action resource
     &key context principal tenant-id capabilities admin-p store)
  (:documentation "Authorize ACTION on memory RESOURCE through scope, ACL, grant,
tenant, and optional external security policy checks. Signals a memory denial
condition when access is not permitted."))

(defgeneric memory-service-security-manager (service)
  (:documentation "Return the optional security manager collaborator for SERVICE."))
(defmethod memory-service-security-manager ((service t))
  (declare (ignore service))
  nil)

(defgeneric memory-service-security-pipeline (service)
  (:documentation "Return the optional security pipeline collaborator for SERVICE."))
(defmethod memory-service-security-pipeline ((service t))
  (declare (ignore service))
  nil)

(defun %memory-context-plist (context)
  (cond
    ((null context) nil)
    ((%plist-p context) context)
    ((typep context 'context)
     (let ((metadata (handler-case (context-metadata context)
                       (error () nil))))
       (if (%plist-p metadata) metadata nil)))
    (t nil)))

(defun %principal-looking-p (value)
  (or (typep value 'security-principal)
      (stringp value)
      (and (symbolp value) value (not (keywordp value)))
      (%plist-p value)))

(defun %context-principal-value (context-data)
  (or (getf context-data :principal)
      (getf context-data :actor)
      (getf context-data :agent-id)
      (getf context-data :user-id)
      (getf context-data :principal-id)))

(defun %principal-id (principal)
  (cond
    ((null principal) nil)
    ((typep principal 'security-principal)
     (security-principal-id principal))
    ((stringp principal) principal)
    ((symbolp principal) (symbol-name principal))
    ((%plist-p principal)
     (or (%principal-id (getf principal :principal-id))
         (%principal-id (getf principal :id))
         (%principal-id (getf principal :agent-id))
         (%principal-id (getf principal :user-id))))
    (t nil)))

(defun %principal-tenant-id (principal)
  (cond
    ((typep principal 'security-principal)
     (getf (security-principal-attributes principal) :tenant-id))
    ((%plist-p principal)
     (or (getf principal :tenant-id)
         (getf principal :tenant)))
    (t nil)))

(defun %principal-kind (principal)
  (cond
    ((typep principal 'security-principal) (security-principal-kind principal))
    ((%plist-p principal) (or (%keyword (getf principal :kind)) :agent))
    ((and (stringp principal) (search "user" (string-downcase principal))) :user)
    (t :agent)))

(defun %principal-attributes (principal auth tenant-id)
  (cond
    ((typep principal 'security-principal)
     (append (copy-tree (security-principal-attributes principal))
             (when tenant-id (list :tenant-id tenant-id))))
    ((%plist-p principal)
     (append (copy-tree principal)
             (when tenant-id (list :tenant-id tenant-id))))
    (t (append (list :tenant-id tenant-id
                     :capabilities (getf auth :capabilities))
               (when tenant-id nil)))))

(defun %normalize-principal-object (principal auth tenant-id)
  (cond
    ((typep principal 'security-principal)
     (if (and tenant-id (not (getf (security-principal-attributes principal)
                                   :tenant-id)))
         (make-security-principal
          :id (security-principal-id principal)
          :kind (security-principal-kind principal)
          :attributes (append (copy-tree (security-principal-attributes principal))
                              (list :tenant-id tenant-id)))
         principal))
    ((or (stringp principal)
         (and (symbolp principal) principal (not (keywordp principal))))
     (make-security-principal
      :id principal
      :kind (%principal-kind principal)
      :attributes (%principal-attributes principal auth tenant-id)))
    ((%plist-p principal)
     (let ((id (%principal-id principal)))
       (when id
         (make-security-principal
          :id id
          :kind (%principal-kind principal)
          :attributes (%principal-attributes principal auth tenant-id)))))
    (t nil)))

(defun %memory-capability-list (auth principal capabilities)
  (let* ((source (append (when (%proper-list-p capabilities) capabilities)
                         (when (%proper-list-p (getf auth :capabilities))
                           (getf auth :capabilities))
                         (when (typep principal 'security-principal)
                           (getf (security-principal-attributes principal)
                                 :capabilities))
                         (when (%plist-p principal)
                           (getf principal :capabilities)))))
    (mapcar #'%keyword source)))

(defun %admin-access-p (auth principal capabilities admin-p)
  (or admin-p
      (eq (getf auth :admin) t)
      (eq (getf auth :override) t)
      (eq (getf auth :owner-override) t)
      (member :memory-admin (%memory-capability-list auth principal capabilities)
              :test #'eq)
      (member :platform-admin (%memory-capability-list auth principal capabilities)
              :test #'eq)))

(defun %authorization-denial-condition (action)
  (case action
    ((:memory-delete) 'memory-delete-denied)
    ((:memory-write :memory-update :memory-consolidate :memory-share
      :graph-write)
     'memory-write-denied)
    ((:memory-policy-denied) 'memory-policy-denied)
    (otherwise 'memory-policy-denied)))

(defun %signal-memory-denial (action reason &key memory-id scope-id tenant-id
                                             principal-id condition)
  (error (or condition (%authorization-denial-condition action))
         :reason reason
         :action action
         :memory-id memory-id
         :scope-id scope-id
         :tenant-id tenant-id
         :principal-id principal-id))

(defun %coerce-auth-decision-allowed (value)
  (cond
    ((null value) nil)
    ((eq value t) t)
    ((member value '(:allow :allowed :permit :permitted) :test #'eq) t)
    ((and (consp value) (%plist-p value))
     (let ((decision (getf value :decision))
           (allowed (getf value :allowed))
           (allowed-p (getf value :allowed-p)))
       (cond
         ((member decision '(:deny :denied :reject :rejected :require-approval)
                  :test #'eq)
          nil)
         ((member decision '(:allow :allowed :allow-with-constraints)
                  :test #'eq)
          t)
         ((or (eq allowed t) (eq allowed-p t)) t)
         ((or (eq allowed :false) (eq allowed-p :false)) nil)
         (t t))))
    (t t)))

(defun %memory-resource-info (resource &key memory-id scope-id tenant-id owner-id)
  (let* ((record (and (typep resource 'memory-record) resource))
         (scope (cond
                  ((typep resource 'memory-scope) resource)
                  ((and record (typep (memory-scope record) 'memory-scope))
                   (memory-scope record))
                  ((%plist-p resource)
                   (let ((raw (getf resource :scope)))
                     (cond
                       ((typep raw 'memory-scope) raw)
                       ((%plist-p raw) (memory-scope-from-plist raw))
                       (t nil))))
                  (t nil)))
         (plist (and (%plist-p resource) resource)))
    (list
     :record record
     :scope scope
     :memory-id (or memory-id
                    (and record (memory-id record))
                    (and plist (getf plist :memory-id))
                    (and plist (getf plist :id)))
     :scope-id (or scope-id
                   (and scope (scope-id scope))
                   (and record (memory-scope-id record))
                   (and plist (getf plist :scope-id))
                   (and (%identifier-p resource) resource))
     :tenant-id (or tenant-id
                    (and record (memory-tenant-id record))
                    (and scope (scope-tenant-id scope))
                    (and plist (getf plist :tenant-id)))
     :owner-id (or owner-id
                   (and record (memory-owner-id record))
                   (and scope (scope-owner-id scope))
                   (and plist (getf plist :owner-id)))
     :scope-type (or (and scope (scope-type scope))
                     (and plist (%keyword (getf plist :scope-type)))))))

(defun %scope-allowed-principals (scope)
  (let* ((policy (and (typep scope 'memory-scope) (scope-access-policy scope)))
         (values (append (getf policy :allowed-principals)
                         (getf policy :allowed-principal-ids)
                         (getf policy :allowed-agents)
                         (getf policy :members))))
    (mapcar (lambda (value)
              (if (symbolp value) (symbol-name value) value))
            values)))

(defun %scope-denied-principals (scope)
  (let* ((policy (and (typep scope 'memory-scope) (scope-access-policy scope)))
         (values (append (getf policy :denied-principals)
                         (getf policy :denied-principal-ids)
                         (getf policy :denied-agents))))
    (mapcar (lambda (value)
              (if (symbolp value) (symbol-name value) value))
            values)))

(defun %principal-list-member-p (principal-id values)
  (and principal-id
       (some (lambda (value)
               (and value
                    (string= (princ-to-string principal-id)
                             (princ-to-string value))))
             values)))

(defun %capability-satisfies-p (required capabilities)
  (or (member required capabilities :test #'eq)
      (member :all capabilities :test #'eq)
      (member :memory-admin capabilities :test #'eq)
      (and (member required '(:memory-read :memory-query :graph-read) :test #'eq)
           (member :memory-read capabilities :test #'eq))
      (and (member required '(:memory-write :memory-update :memory-consolidate
                              :memory-delete :memory-share :graph-write)
                   :test #'eq)
           (member :memory-write capabilities :test #'eq))))

(defun %context-grant-list (auth)
  (let ((grants (or (getf auth :memory-grants)
                    (getf auth :grants)
                    (getf auth :memory-acls))))
    (cond
      ((null grants) nil)
      ((and (%plist-p grants) (or (getf grants :scope-id)
                                  (getf grants :principal-id)))
       (list grants))
      ((%proper-list-p grants) grants)
      (t nil))))

(defun %grant-plist-allows-p (grant action principal-info &key (now (%memory-now)))
  (when (%plist-p grant)
    (let* ((principal-id (or (getf grant :principal-id)
                             (getf grant :id)
                             (getf principal-info :principal-id)))
           (permissions (mapcar #'%keyword (or (getf grant :permissions)
                                               (getf grant :actions)
                                               (getf grant :permission))))
           (expires-at (getf grant :expires-at))
           (grant-scope (getf grant :scope-id))
           (tenant-id (getf grant :tenant-id)))
      (and (or (null grant-scope)
               (%identifier= grant-scope (getf principal-info :scope-id)))
           (or (null principal-id)
               (let ((caller (getf principal-info :principal-id)))
                 (and caller
                      (string= (princ-to-string caller)
                               (princ-to-string principal-id)))))
           (or (null tenant-id)
               (null (getf principal-info :tenant-id))
               (string= (princ-to-string tenant-id)
                        (princ-to-string (getf principal-info :tenant-id))))
           (or (null expires-at) (> expires-at now))
           (some (lambda (permission)
                   (%action-permission-match-p permission action))
                 permissions)))))

(defun %grant-expired-p (grant principal-info now)
  (and (%plist-p grant)
       (let ((expires-at (getf grant :expires-at))
             (caller (getf principal-info :principal-id))
             (grant-principal (or (getf grant :principal-id)
                                  (getf grant :id)))
             (grant-scope (getf grant :scope-id)))
         (and expires-at (<= expires-at now)
              (or (null grant-scope)
                  (%identifier= grant-scope (getf principal-info :scope-id)))
              (or (null grant-principal)
                  (null caller)
                  (string= (princ-to-string caller)
                           (princ-to-string grant-principal)))))))

(defun %store-grant-allows-p (store scope-id action principal-id now)
  (when (and store (%identifier-p principal-id))
    (let ((acls (memory-store-acl-list store :scope-id scope-id
                                            :principal-id principal-id)))
      (let ((valid (some (lambda (acl)
                           (memory-acl-allows-p acl action :now now))
                         acls))
            (expired (some (lambda (acl)
                             (memory-acl-expired-p acl :now now))
                           acls)))
        (cond
          (valid :allowed)
          (expired :expired)
          (t nil))))))

(defun %scope-allows-principal-p (scope action principal-id tenant-id capabilities
                                  auth now)
  (declare (ignore now))
  (let* ((scope-type (and (typep scope 'memory-scope) (scope-type scope)))
         (sharing (and (typep scope 'memory-scope) (scope-sharing-policy scope)))
         (owner (and (typep scope 'memory-scope) (scope-owner-id scope)))
         (scope-tenant (and (typep scope 'memory-scope) (scope-tenant-id scope)))
         (policy (and (typep scope 'memory-scope) (scope-access-policy scope)))
         (allowed-principals (%scope-allowed-principals scope))
         (denied-principals (%scope-denied-principals scope))
         (read-action-p (member action '(:memory-read :memory-query :graph-read)
                                :test #'eq))
         (required-capability (or (%keyword (getf policy :required-capability))
                                  (and (getf policy :require-capability) action)))
         (members (append (getf policy :members)
                          (getf policy :allowed-groups)
                          (let ((memberships (or (getf auth :memberships)
                                                 (getf auth :groups)
                                                 (getf auth :member-of))))
                            (when (%proper-list-p memberships) memberships))))
         (membership-p (or (getf auth :member-p)
                           (getf auth :shared-p)
                           (getf auth :shared-access-p)
                           (%principal-list-member-p principal-id members))))
    (cond
      ((%principal-list-member-p principal-id denied-principals) nil)
      ((null principal-id)
       (and (eq scope-type :global) (eq sharing :public) read-action-p))
      ((and owner (%identifier= owner principal-id))
       (if required-capability
           (%capability-satisfies-p required-capability capabilities)
           t))
      ((%principal-list-member-p principal-id allowed-principals)
       (if required-capability
           (%capability-satisfies-p required-capability capabilities)
           t))
      ((and (eq sharing :public) read-action-p) t)
      ((and (null owner)
            (not (eq scope-type :global))
            (or (null scope-tenant)
                (null tenant-id)
                (string= (princ-to-string tenant-id)
                         (princ-to-string scope-tenant))))
       (if required-capability
           (%capability-satisfies-p required-capability capabilities)
           t))
      ((and (eq sharing :shared)
            (or membership-p
                (%capability-satisfies-p (if read-action-p :memory-read action)
                                         capabilities)))
       t)
      ((and (eq sharing :tenant)
            read-action-p
            tenant-id scope-tenant
            (string= (princ-to-string tenant-id)
                     (princ-to-string scope-tenant)))
       t)
      ((and (null owner)
            (not (eq sharing :private))
            read-action-p
            (or (null scope-tenant)
                (null tenant-id)
                (string= (princ-to-string tenant-id)
                         (princ-to-string scope-tenant))))
       t)
      ((and (null owner) read-action-p (null scope-tenant) (null tenant-id))
       (if required-capability
           (%capability-satisfies-p required-capability capabilities)
           t))
      ((and required-capability
            (%capability-satisfies-p required-capability capabilities)
            (or (eq scope-type :project) (eq scope-type :team)
                (eq scope-type :runtime)))
       t)
      (t nil))))

(defun %security-request-for (action resource-info principal-object auth
                              tenant-id principal-id)
  (declare (ignore auth))
  (make-security-request
   :principal principal-object
   :action action
   :resource (list :memory-id (getf resource-info :memory-id)
                   :scope-id (getf resource-info :scope-id)
                   :tenant-id (getf resource-info :tenant-id)
                   :kind :memory)
   :context nil
   :metadata (list :memory-id (getf resource-info :memory-id)
                   :scope-id (getf resource-info :scope-id)
                   :tenant-id (or tenant-id (getf resource-info :tenant-id))
                   :principal-id principal-id
                   :action action)))

(defun %evaluate-external-security (security-manager security-pipeline
                                    action resource-info principal-object
                                    auth tenant-id principal-id)
  (cond
    (security-pipeline
     (let* ((request (%security-request-for action resource-info principal-object
                                            auth tenant-id principal-id))
            (result (authorize-security-request security-pipeline request)))
       (cond
         ((security-decision-result-denied-p result)
          (list :allowed-p nil
                :reason "Security pipeline denied memory operation."))
         ((not (security-decision-result-allowed-p result))
          (list :allowed-p nil
                :reason "Security pipeline did not allow memory operation."))
         (t (list :allowed-p t :reason nil)))))
    (security-manager
     (let* ((request (%security-request-for action resource-info principal-object
                                            auth tenant-id principal-id))
            (decision (evaluate-policy security-manager request)))
       (cond
         ((policy-decision-denied-p decision)
          (list :allowed-p nil
                :reason "Security policy denied memory operation."))
         ((not (policy-decision-allowed-p decision))
          (list :allowed-p nil
                :reason "Security policy did not allow memory operation."))
         (t (list :allowed-p t :reason nil)))))
    (t (list :allowed-p t :reason nil))))

(defun %authorize-memory-access-core
    (service action resource &key context principal tenant-id capabilities
                               admin-p store)
  (let* ((auth (%memory-context-plist context))
         (raw-principal (or principal (%context-principal-value auth)))
         (effective-capabilities (%memory-capability-list auth raw-principal
                                                         capabilities))
         (principal-id (%principal-id raw-principal))
         (principal-object (%normalize-principal-object raw-principal auth
                                                        tenant-id))
         (request-tenant (or tenant-id
                             (%principal-tenant-id raw-principal)
                             (getf auth :tenant-id)))
         (resource-info (%memory-resource-info resource))
         (resource-tenant (getf resource-info :tenant-id))
         (scope-id (getf resource-info :scope-id))
         (scope (getf resource-info :scope))
         (owner-id (getf resource-info :owner-id))
         (memory-id (getf resource-info :memory-id))
         (now (%memory-now))
         (effective-admin-p
           (%admin-access-p auth raw-principal effective-capabilities admin-p)))
    (flet ((deny (reason &key condition)
             (%signal-memory-denial action reason
                                    :memory-id memory-id
                                    :scope-id scope-id
                                    :tenant-id resource-tenant
                                    :principal-id principal-id
                                    :condition condition)))
      (when (and (or (eq (getf auth :denied) t) (getf auth :deny))
                 (not (getf auth :override)))
        (deny (or (getf auth :deny-reason)
                  "Operation explicitly denied by context policy.")))
      (let ((denied-actions (getf auth :denied-actions)))
        (when (and denied-actions (%proper-list-p denied-actions)
                   (member action (mapcar #'%keyword denied-actions) :test #'eq))
          (deny (format nil "Action ~S is denied by context policy." action))))
      (let ((allowed-actions (getf auth :allowed-actions)))
        (when (and allowed-actions (%proper-list-p allowed-actions)
                   (not (member action (mapcar #'%keyword allowed-actions)
                                :test #'eq)))
          (deny (format nil "Action ~S is not in allowed actions." action))))
      (when (and resource-tenant request-tenant
                 (not (string= (princ-to-string resource-tenant)
                               (princ-to-string request-tenant)))
                 (not (getf auth :platform-admin)))
        (deny (format nil "Tenant ~S cannot access resource tenant ~S."
                      request-tenant resource-tenant)
              :condition 'memory-tenant-isolation-violation))
      (when (or store scope)
        (let* ((grant-status
                 (or (and store
                          (%store-grant-allows-p store scope-id action
                                                 principal-id now))
                     (some (lambda (grant)
                             (cond
                               ((%grant-plist-allows-p
                                 grant action
                                 (list :scope-id scope-id
                                       :principal-id principal-id
                                       :tenant-id request-tenant)
                                 :now now)
                                :allowed)
                               ((%grant-expired-p
                                 grant
                                 (list :scope-id scope-id
                                       :principal-id principal-id
                                       :tenant-id request-tenant)
                                 now)
                                :expired)))
                           (%context-grant-list auth)))))
          (cond
            ((eq grant-status :allowed) nil)
            ((and (eq grant-status :expired) (not effective-admin-p))
             (deny "Memory grant is expired." :condition 'memory-grant-invalid))
            (t
             (unless (or effective-admin-p
                         (and scope
                              (%scope-allows-principal-p
                               scope action principal-id request-tenant
                               effective-capabilities auth now))
                         (and (null scope)
                              owner-id
                              (%identifier= owner-id principal-id))
                         (and (null scope) (null owner-id)
                              (getf auth :allow-unscoped-memory)))
               (deny "Principal is not authorized for this memory scope."))))))
      (let ((authorizer (getf auth :authorizer)))
        (when authorizer
          (let ((decision (handler-case
                              (funcall authorizer action resource context)
                            (error (condition)
                              (deny (format nil "Authorizer failed: ~A" condition))))))
            (unless (%coerce-auth-decision-allowed decision)
              (deny "Authorizer denied memory operation.")))))
      (let ((governance (getf auth :governance-hook)))
        (when governance
          (let ((decision (handler-case
                              (funcall governance action resource context)
                            (error (condition)
                              (deny (format nil "Governance hook failed: ~A"
                                            condition))))))
            (unless (%coerce-auth-decision-allowed decision)
              (deny "Governance hook denied memory operation.")))))
      (let* ((manager (or (getf auth :security-manager)
                          (and service
                               (memory-service-security-manager service))))
             (pipeline (or (getf auth :security-pipeline)
                           (and service
                                (memory-service-security-pipeline service)))))
        (when (or manager pipeline)
          (let ((decision
                  (handler-case
                      (%evaluate-external-security manager pipeline action
                                                   resource-info principal-object
                                                   auth request-tenant principal-id)
                    (error (condition)
                      (list :allowed-p nil
                            :reason (format nil
                                            "Security policy evaluation failed: ~A"
                                            condition))))))
            (unless (getf decision :allowed-p)
              (deny (getf decision :reason))))))
      t)))
