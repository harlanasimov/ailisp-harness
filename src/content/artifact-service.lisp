(in-package #:ailh-content)

;;; RFC-0010 Artifact metadata registry, lifecycle, versioning, and provenance

(defparameter +artifact-service-contract-version+ "1.0"
  "Contract version for the :ARTIFACT-SERVICE domain service.")

(defclass artifact-store ()
  ()
  (:documentation "Replaceable Artifact metadata repository protocol."))

(defclass memory-artifact-store (artifact-store)
  ((artifacts :initform (make-hash-table :test #'equal)
              :reader %memory-artifact-store-artifacts)
   (order :initform nil :accessor %memory-artifact-store-order)
   (lock :initform (make-lock :name "artifact-store")
         :reader %memory-artifact-store-lock))
  (:documentation "In-memory Artifact metadata repository."))

(defgeneric artifact-store-get (store artifact-id)
  (:documentation "Return the Artifact metadata record ARTIFACT-ID, or NIL."))
(defgeneric artifact-store-put (store artifact)
  (:documentation "Store ARTIFACT in STORE and return a detached copy."))
(defgeneric artifact-store-delete (store artifact-id)
  (:documentation "Remove ARTIFACT-ID from STORE and return true when removed."))
(defgeneric artifact-store-list (store)
  (:documentation "Return all Artifact records in stable creation order."))
(defgeneric artifact-store-exists-p (store artifact-id)
  (:documentation "Return true when ARTIFACT-ID exists in STORE."))

(defmethod artifact-store-get ((store memory-artifact-store) artifact-id)
  (with-lock ((%memory-artifact-store-lock store))
    (multiple-value-bind (artifact present-p)
        (gethash artifact-id (%memory-artifact-store-artifacts store))
      (when present-p
        (%copy-artifact artifact)))))

(defmethod artifact-store-put ((store memory-artifact-store) artifact)
  (check-type artifact artifact)
  (with-lock ((%memory-artifact-store-lock store))
    (let* ((table (%memory-artifact-store-artifacts store))
           (id (artifact-id artifact)))
      (multiple-value-bind (existing present-p) (gethash id table)
        (declare (ignore existing))
        (unless present-p
          (setf (%memory-artifact-store-order store)
                (append (%memory-artifact-store-order store) (list id)))))
      (setf (gethash id table) (%copy-artifact artifact))
      (%copy-artifact artifact))))

(defmethod artifact-store-delete ((store memory-artifact-store) artifact-id)
  (with-lock ((%memory-artifact-store-lock store))
    (let ((table (%memory-artifact-store-artifacts store)))
      (multiple-value-bind (existing present-p) (gethash artifact-id table)
        (declare (ignore existing))
        (when present-p
          (remhash artifact-id table)
          (setf (%memory-artifact-store-order store)
                (remove artifact-id (%memory-artifact-store-order store)
                        :test #'string=)))
        present-p))))

(defmethod artifact-store-list ((store memory-artifact-store))
  (with-lock ((%memory-artifact-store-lock store))
    (let ((table (%memory-artifact-store-artifacts store)))
      (loop for id in (%memory-artifact-store-order store)
            for artifact = (gethash id table)
            when artifact collect (%copy-artifact artifact)))))

(defmethod artifact-store-exists-p ((store memory-artifact-store) artifact-id)
  (with-lock ((%memory-artifact-store-lock store))
    (not (null (nth-value 1 (gethash artifact-id
                                     (%memory-artifact-store-artifacts store)))))))

(defun make-memory-artifact-store ()
  "Create an empty in-memory Artifact metadata store."
  (make-instance 'memory-artifact-store))

(defun make-artifact-store (&key (store nil store-supplied-p))
  "Create a replaceable Artifact store; defaults to an in-memory repository."
  (if store-supplied-p
      (progn
        (unless (typep store 'artifact-store)
          (error 'invalid-content-store
                 :reason (format nil "Artifact store must be an ARTIFACT-STORE, got ~S."
                                 store)))
        store)
      (make-memory-artifact-store)))

(defclass artifact-service ()
  ((store :initarg :store :initform nil :reader artifact-service-store)
   (content-store :initarg :content-store :initform nil
                  :reader %artifact-service-content-store)
   (event-kernel :initarg :event-kernel :initform nil
                 :reader %artifact-service-event-kernel)
   (event-sink :initarg :event-sink :initform nil
               :reader %artifact-service-event-sink)
   (lock :initform (make-lock :name "artifact-service")
         :reader %artifact-service-lock)
   (id-counter :initform 0 :accessor %artifact-service-id-counter))
  (:documentation "RFC-0010 Artifact domain service over a replaceable artifact
metadata store and optional CONTENT-STORE."))

(defun make-artifact-service (&key store content-store event-kernel event-sink)
  "Create an ARTIFACT-SERVICE over STORE and optional CONTENT-STORE."
  (let ((store (or store (make-memory-artifact-store))))
    (unless (typep store 'artifact-store)
      (error 'invalid-content-store
             :reason (format nil "Artifact service requires an ARTIFACT-STORE, got ~S."
                             store)))
    (when (and content-store (not (typep content-store 'content-store)))
      (error 'invalid-content-store
             :reason (format nil "Artifact service content store must be a CONTENT-STORE, got ~S."
                             content-store)))
    (make-instance 'artifact-service
                   :store store
                   :content-store content-store
                   :event-kernel event-kernel
                   :event-sink event-sink)))

(defun artifact-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service artifact-service)
  (let ((artifacts (artifact-store-list (artifact-service-store service))))
    (list :service-id :artifact-service
          :store-type (type-of (artifact-service-store service))
          :content-store-p (not (null (%artifact-service-content-store service)))
          :artifact-count (length artifacts)
          :state-counts
          (loop for state in +artifact-states+
                for count = (count state artifacts :key #'artifact-state)
                when (plusp count)
                  collect (cons state count)))))

(defun %artifact-auth-plist (context)
  (cond
    ((null context) nil)
    ((and (listp context)
          (handler-case (evenp (length context)) (type-error () nil))
          (loop for (key nil) on context by #'cddr always (keywordp key)))
     context)
    ((typep context 'context)
     (let ((metadata (handler-case (context-metadata context) (error () nil))))
       (if (and (listp metadata)
                (loop for (key nil) on metadata by #'cddr always (keywordp key)))
           metadata
           nil)))
    (t nil)))

(defun %artifact-auth-principal (auth)
  (or (getf auth :principal) (getf auth :actor) (getf auth :agent-id)))

(defun %artifact-auth-principal-id (principal)
  (cond
    ((null principal) nil)
    ((stringp principal) principal)
    ((symbolp principal) (symbol-name principal))
    (t (princ-to-string principal))))

(defun %artifact-auth-allowed-p (value)
  (cond
    ((null value) nil)
    ((eq value t) t)
    ((member value '(:allow :allowed) :test #'eq) t)
    ((and (consp value)
          (loop for (key nil) on value by #'cddr always (keywordp key)))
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

(defun %authorize-artifact (service artifact-id action context &key artifact)
  (declare (ignore service))
  (let* ((auth (%artifact-auth-plist context))
         (principal (%artifact-auth-principal auth))
         (owner (and artifact (artifact-owner artifact)))
         (request-tenant (getf auth :tenant-id))
         (tenant-id (and artifact
                         (artifact-provenance artifact)
                         (let ((provenance (artifact-provenance artifact)))
                           (and (listp provenance)
                                (evenp (length provenance))
                                (getf provenance :tenant-id))))))
    (when (and (or (eq (getf auth :denied) t) (getf auth :deny))
               (not (getf auth :override)))
      (error 'artifact-access-denied
             :artifact-id artifact-id :action action
             :reason (or (getf auth :deny-reason)
                         "Operation explicitly denied by context policy.")))
    (let ((denied-actions (getf auth :denied-actions)))
      (when (and denied-actions (member action denied-actions :test #'eq))
        (error 'artifact-access-denied
               :artifact-id artifact-id :action action
               :reason (format nil "Action ~S is denied by context policy." action))))
    (let ((allowed-actions (getf auth :allowed-actions)))
      (when (and allowed-actions (not (member action allowed-actions :test #'eq)))
        (error 'artifact-access-denied
               :artifact-id artifact-id :action action
               :reason (format nil "Action ~S is not in allowed actions." action))))
    (when (and owner principal
               (not (eq (getf auth :admin) t))
               (not (eq (getf auth :override) t)))
      (let ((principal-string (%artifact-auth-principal-id principal)))
        (unless (and principal-string
                     (string= principal-string (%artifact-auth-principal-id owner)))
          (error 'artifact-access-denied
                 :artifact-id artifact-id :action action
                 :reason (format nil "Principal ~S is not owner ~S." principal owner)))))
    (when (and tenant-id request-tenant
               (not (string= (princ-to-string tenant-id)
                             (princ-to-string request-tenant)))
               (not (eq (getf auth :admin) t)))
      (error 'artifact-access-denied
             :artifact-id artifact-id :action action
             :reason "Principal tenant does not own this Artifact."))
    (let ((authorizer (getf auth :authorizer)))
      (when authorizer
        (let ((decision (handler-case
                            (funcall authorizer action (or artifact artifact-id) context)
                          (error (condition)
                            (error 'artifact-access-denied
                                   :artifact-id artifact-id :action action
                                   :reason (format nil "Authorizer failed: ~A"
                                                   condition))))))
          (unless (%artifact-auth-allowed-p decision)
            (error 'artifact-access-denied
                   :artifact-id artifact-id :action action
                   :reason "Authorizer denied artifact operation.")))))
    (let ((governance (getf auth :governance-hook)))
      (when governance
        (let ((decision (handler-case
                            (funcall governance action (or artifact artifact-id) context)
                          (error (condition)
                            (error 'artifact-access-denied
                                   :artifact-id artifact-id :action action
                                   :reason (format nil "Governance hook failed: ~A"
                                                   condition))))))
          (unless (%artifact-auth-allowed-p decision)
            (error 'artifact-access-denied
                   :artifact-id artifact-id :action action
                   :reason "Governance hook denied artifact operation.")))))
    (when (getf auth :security-manager)
      (let* ((manager (getf auth :security-manager))
             (request-symbol (find-symbol "MAKE-SECURITY-REQUEST" "AILH-SECURITY"))
             (evaluate-symbol (find-symbol "EVALUATE-POLICY" "AILH-SECURITY"))
             (denied-symbol (find-symbol "POLICY-DECISION-DENIED-P" "AILH-SECURITY"))
             (allowed-symbol (find-symbol "POLICY-DECISION-ALLOWED-P" "AILH-SECURITY")))
        (when (and request-symbol evaluate-symbol
                   (fboundp request-symbol) (fboundp evaluate-symbol))
          (handler-case
              (let* ((request (funcall request-symbol
                                       :principal (and (symbolp principal) principal)
                                       :action (or action :artifact-access)
                                       :resource (list :artifact-id artifact-id)
                                       :context auth))
                     (decision (funcall evaluate-symbol manager request))
                     (denied (and denied-symbol (fboundp denied-symbol)
                                  (funcall denied-symbol decision)))
                     (allowed (and allowed-symbol (fboundp allowed-symbol)
                                   (funcall allowed-symbol decision))))
                (when (or denied (and allowed-symbol (fboundp allowed-symbol)
                                      (not allowed)))
                  (error 'artifact-access-denied
                         :artifact-id artifact-id :action action
                         :reason "Security policy denied artifact operation.")))
            (artifact-access-denied (condition) (error condition))
            (error (condition)
              (error 'artifact-access-denied
                     :artifact-id artifact-id :action action
                     :reason (format nil "Security policy evaluation failed: ~A"
                                     condition)))))))
    t))

(defun %artifact-emit-event (service event-type payload context)
  (let* ((kernel (or (and (typep context 'context) (context-kernel context))
                     (%artifact-service-event-kernel service)
                     (current-kernel)))
         (sink (%artifact-service-event-sink service)))
    (when sink
      (funcall sink event-type payload))
    (when kernel
      (handler-case
          (kernel-emit-event kernel event-type
                             :data payload
                             :source :artifact-service
                             :correlation-id (getf payload :artifact-id))
        (error () nil))))
  payload)

(defun %artifact-service-for-dispatch (service)
  (if (typep service 'artifact-service)
      service
      (make-artifact-service :store service)))

(defun %generate-artifact-id (service)
  (with-lock ((%artifact-service-lock service))
    (incf (%artifact-service-id-counter service))
    (format nil "art-~D-~D" (platform-universal-time)
            (%artifact-service-id-counter service))))

(defun %artifact-store-of (service)
  (artifact-service-store (%artifact-service-for-dispatch service)))

(defun %find-artifact-or-nil (service artifact-id)
  (artifact-store-get (%artifact-store-of service) artifact-id))

(defun %require-artifact (service artifact-id)
  (or (%find-artifact-or-nil service artifact-id)
      (error 'unknown-artifact :artifact-id artifact-id)))

(defun %store-artifact (service artifact)
  (artifact-store-put (%artifact-store-of service) artifact))

(defun %normalize-artifact-content-reference (service spec)
  (let ((content (getf spec :content))
        (content-reference (getf spec :content-reference nil))
        (content-store (%artifact-service-content-store
                        (%artifact-service-for-dispatch service))))
    (cond
      (content
       (if content-store
           (let ((stored (content-store-put
                          content-store content
                          :kind (or (getf spec :kind) (getf spec :artifact-type)
                                    :artifact)
                          :media-type (getf spec :media-type "text/plain")
                          :metadata (getf spec :metadata nil))))
             (list :content-store-artifact-id (artifact-id stored)
                   :locator (artifact-locator stored)
                   :digest (artifact-digest stored)
                   :size (artifact-size stored)))
           content))
      (t content-reference))))

(defun %artifact-content-integrity (content-reference integrity)
  (or integrity
      (when content-reference
        (list :algorithm :fnv1a-64
              :digest (content-digest (list :content-reference content-reference))
              :verified-p t))))

(defun %retention-key-present-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %artifact-retention-blocks-delete-p (artifact retention-policy)
  (let* ((artifact-policy (artifact-retention artifact))
         (policies (list retention-policy artifact-policy)))
    (some
     (lambda (policy)
       (cond
         ((null policy) nil)
         ((member policy '(:retain :keep :retain-only :permanent :hold)
                  :test #'eq) t)
         ((and (stringp policy)
               (member (string-downcase policy)
                       '("retain" "keep" "permanent" "hold") :test #'string=)) t)
         ((and (%proper-list-p policy) (evenp (length policy)))
          (or (and (%retention-key-present-p policy :delete-allowed-p)
                   (not (getf policy :delete-allowed-p)))
              (member (getf policy :policy) '(:retain :keep :permanent :hold)
                      :test #'eq)
              (eq (getf policy :retain) t)
              (eq (getf policy :deny-delete) t)))
         (t nil)))
     policies)))

(defgeneric create-artifact (service spec &optional context)
  (:documentation "Create an Artifact metadata record from SPEC under CONTEXT."))
(defgeneric get-artifact (service artifact-id &optional context)
  (:documentation "Return the Artifact record ARTIFACT-ID."))
(defgeneric list-artifacts (service &key workspace-id task-id run-id session-id
                                     type limit context)
  (:documentation "List Artifacts filtered by provenance stable references and type."))
(defgeneric version-artifact (service artifact-id content-reference &optional context)
  (:documentation "Create a new Artifact version superseding ARTIFACT-ID."))
(defgeneric archive-artifact (service artifact-id &key reason context)
  (:documentation "Archive an available or superseded Artifact."))
(defgeneric delete-artifact (service artifact-id &key retention-policy context)
  (:documentation "Delete an archived Artifact under retention policy."))
(defgeneric verify-artifact (service artifact-id &optional context)
  (:documentation "Verify Artifact integrity/content availability."))

(defmethod create-artifact ((service artifact-service) spec &optional context)
  (if (typep spec 'artifact)
      (let ((copy (%copy-artifact spec :domain-record-p t)))
        (%authorize-artifact service (artifact-id copy) :create context)
        (%store-artifact service copy))
      (progn
        (unless (and (listp spec)
                     (handler-case (evenp (length spec)) (type-error () nil)))
          (error 'invalid-artifact
                 :reason (format nil "Artifact specification must be a plist, got ~S."
                                 spec)))
        (let* ((id (or (getf spec :artifact-id) (getf spec :id)
                       (%generate-artifact-id service)))
               (type (or (getf spec :artifact-type) (getf spec :kind)
                         (getf spec :type) :artifact))
               (content-reference (%normalize-artifact-content-reference service spec))
               (owner (or (getf spec :owner)
                          (%artifact-auth-principal-id
                           (%artifact-auth-principal (%artifact-auth-plist context)))))
               (now (platform-universal-time))
               (state (or (getf spec :state)
                          (if content-reference :available :created)))
               (provenance (getf spec :provenance nil))
               (integrity (%artifact-content-integrity
                           content-reference (getf spec :integrity nil)))
               (media-type (or (getf spec :media-type)
                               (and (listp content-reference)
                                    (evenp (length content-reference))
                                    (getf content-reference :media-type))
                               "text/plain"))
               (size (or (getf spec :size)
                         (and (listp content-reference)
                              (evenp (length content-reference))
                              (getf content-reference :size))
                         0))
               (digest (or (getf spec :digest)
                           (and (listp content-reference)
                                (evenp (length content-reference))
                                (getf content-reference :digest))
                           (content-digest
                            (list :artifact-id id :content-reference content-reference))))
               (artifact
                 (make-artifact
                  :id id
                  :kind type
                  :artifact-type type
                  :media-type media-type
                  :size size
                  :digest digest
                  :state state
                  :name (getf spec :name nil)
                  :description (getf spec :description nil)
                  :content-reference content-reference
                  :version (or (getf spec :version) 1)
                  :provenance provenance
                  :integrity integrity
                  :owner owner
                  :created-at now
                  :updated-at now
                  :retention (getf spec :retention nil)
                  :supersedes (getf spec :supersedes nil)
                  :metadata (getf spec :metadata nil)
                  :domain-record-p t)))
          (%authorize-artifact service id :create context)
          (when (artifact-store-exists-p (%artifact-store-of service) id)
            (error 'duplicate-artifact :artifact-id id))
          (let ((stored (%store-artifact service artifact)))
            (%artifact-emit-event
             service :artifact/created
             (list :artifact-id id
                   :artifact-type (artifact-type stored)
                   :state (artifact-state stored)
                   :provenance (artifact-provenance stored))
             context)
            (when (eq (artifact-state stored) :available)
              (%artifact-emit-event
               service :artifact/available
               (list :artifact-id id
                     :content-reference (artifact-content-reference stored)
                     :integrity (artifact-integrity stored))
               context))
            stored)))))

(defmethod create-artifact ((store artifact-store) spec &optional context)
  (create-artifact (make-artifact-service :store store) spec context))

(defmethod get-artifact ((service artifact-service) artifact-id &optional context)
  (let ((artifact (%require-artifact service artifact-id)))
    (%authorize-artifact service artifact-id :read context :artifact artifact)
    artifact))

(defmethod get-artifact ((store artifact-store) artifact-id &optional context)
  (get-artifact (make-artifact-service :store store) artifact-id context))

(defun find-artifact (service artifact-id &optional context)
  "Return ARTIFACT-ID or NIL; applies read authorization when present."
  (let* ((service (%artifact-service-for-dispatch service))
         (artifact (%find-artifact-or-nil service artifact-id)))
    (when artifact
      (%authorize-artifact service artifact-id :read context :artifact artifact))
    artifact))

(defun %artifact-provenance-value (artifact key)
  (let ((provenance (artifact-provenance artifact)))
    (when (and (listp provenance) (evenp (length provenance)))
      (or (getf provenance key)
          (let ((metadata (artifact-metadata artifact)))
            (when (and (listp metadata) (evenp (length metadata)))
              (getf metadata key)))))))

(defmethod list-artifacts ((service artifact-service)
                           &key workspace-id task-id run-id session-id
                                type limit context)
  (let* ((artifacts (artifact-store-list (artifact-service-store service)))
         (filtered
           (remove-if-not
            (lambda (artifact)
              (and (or (null type)
                       (equal type (artifact-type artifact))
                       (equal type (artifact-kind artifact)))
                   (or (null workspace-id)
                       (equal workspace-id
                              (%artifact-provenance-value artifact :workspace-id)))
                   (or (null task-id)
                       (equal task-id
                              (%artifact-provenance-value artifact :task-id)))
                   (or (null run-id)
                       (equal run-id
                              (%artifact-provenance-value artifact :run-id)))
                   (or (null session-id)
                       (equal session-id
                              (%artifact-provenance-value artifact :session-id)))))
            artifacts)))
    (when (and limit (not (and (integerp limit) (>= limit 0))))
      (error 'invalid-artifact
             :reason (format nil "Artifact list limit must be a non-negative integer, got ~S."
                             limit)))
    (let ((limited (if limit
                       (subseq filtered 0 (min limit (length filtered)))
                       filtered)))
      (dolist (artifact limited)
        (%authorize-artifact service (artifact-id artifact) :read
                             context :artifact artifact))
      limited)))

(defmethod list-artifacts ((store artifact-store)
                           &key workspace-id task-id run-id session-id
                                type limit context)
  (list-artifacts (make-artifact-service :store store)
                  :workspace-id workspace-id :task-id task-id
                  :run-id run-id :session-id session-id
                  :type type :limit limit :context context))

(defun %artifact-valid-id-p (value)
  (and (stringp value) (plusp (length value))
       (<= (length value) 256)
       (every (lambda (character)
                (or (graphic-char-p character)
                    (not (member character '(#\Newline #\Return #\Tab)
                                 :test #'char=))))
              value)
       (not (member value '("." "..") :test #'string=))))

(defmethod version-artifact ((service artifact-service) artifact-id
                             content-reference &optional context)
  (let* ((old (%require-artifact service artifact-id))
         (spec (when (and (listp content-reference)
                          (evenp (length content-reference))
                          (or (member :content-reference content-reference)
                              (member :content content-reference)
                              (member :description content-reference)
                              (member :metadata content-reference)
                              (member :integrity content-reference)
                              (member :media-type content-reference)))
                 content-reference))
         (content (when spec (getf spec :content nil)))
         (reference (if spec
                        (or (getf spec :content-reference nil) content)
                        content-reference))
         (content-store (%artifact-service-content-store service))
         (reference (if (and content content-store)
                        (let ((stored (content-store-put
                                       content-store content
                                       :kind (artifact-kind old)
                                       :media-type (or (getf spec :media-type nil)
                                                       (artifact-media-type old))
                                       :metadata (getf spec :metadata nil))))
                          (list :content-store-artifact-id (artifact-id stored)
                                :locator (artifact-locator stored)
                                :digest (artifact-digest stored)
                                :size (artifact-size stored)))
                        reference))
         (new-version (1+ (artifact-version old)))
         (room-id (format nil "~A-v~D" artifact-id new-version))
         (new-id (if (artifact-store-exists-p (artifact-service-store service)
                                              room-id)
                     (format nil "~A-v~D-~A" artifact-id new-version
                             (with-lock ((%artifact-service-lock service))
                               (incf (%artifact-service-id-counter service))))
                     room-id)))
    (%authorize-artifact service artifact-id :version context :artifact old)
    (when (member (artifact-state old) '(:archived :deleted) :test #'eq)
      (error 'invalid-artifact-transition
             :artifact-id artifact-id
             :from (artifact-state old)
             :to :superseded
             :reason "Archived or deleted Artifacts cannot be versioned."))
    (unless (%artifact-valid-id-p new-id)
      (error 'invalid-artifact
             :reason (format nil "Derived artifact version id ~S is invalid." new-id)))
    (let* ((now (platform-universal-time))
           (new-integrity (%artifact-content-integrity
                           reference
                           (or (and spec (getf spec :integrity nil)) nil)))
           (new-state (if reference :available :created))
           (new-artifact
             (make-artifact
              :id new-id
              :kind (artifact-kind old)
              :artifact-type (artifact-type old)
              :locator (and (artifact-id-p new-id) (make-artifact-locator new-id))
              :media-type (or (and spec (getf spec :media-type nil))
                              (artifact-media-type old))
              :size (or (and (listp reference) (evenp (length reference))
                             (getf reference :size))
                        (artifact-size old))
              :digest (or (and (listp reference) (evenp (length reference))
                               (getf reference :digest))
                          (content-digest (list :artifact-id new-id
                                                :content-reference reference)))
              :state new-state
              :name (artifact-name old)
              :description (or (and spec (getf spec :description nil))
                               (artifact-description old))
              :content-reference reference
              :version new-version
              :provenance (or (and spec (getf spec :provenance nil))
                              (artifact-provenance old))
              :integrity new-integrity
              :owner (artifact-owner old)
              :created-at now
              :updated-at now
              :retention (artifact-retention old)
              :supersedes artifact-id
              :metadata (or (and spec (getf spec :metadata nil))
                            (artifact-metadata old))
              :domain-record-p t)))
      (%store-artifact
       service
       (%copy-artifact old
                       :state :superseded
                       :superseded-by new-id
                       :updated-at now))
      (let ((stored-new (%store-artifact service new-artifact)))
        (%artifact-emit-event
         service :artifact/created
         (list :artifact-id new-id
               :artifact-type (artifact-type stored-new)
               :state new-state
               :provenance (artifact-provenance stored-new)
               :supersedes artifact-id)
         context)
        (%artifact-emit-event
         service :artifact/superseded
         (list :artifact-id artifact-id :superseded-by new-id)
         context)
        (when (eq new-state :available)
          (%artifact-emit-event
           service :artifact/available
           (list :artifact-id new-id
                 :content-reference reference
                 :integrity new-integrity)
           context))
        stored-new))))

(defmethod version-artifact ((store artifact-store) artifact-id
                             content-reference &optional context)
  (version-artifact (make-artifact-service :store store)
                    artifact-id content-reference context))

(defun %transition-artifact (service artifact-id new-state
                             &key reason context event-type extra-payload)
  (let* ((service (%artifact-service-for-dispatch service))
         (current (%require-artifact service artifact-id)))
    (%authorize-artifact service artifact-id :transition context :artifact current)
    (unless (valid-artifact-transition-p (artifact-state current) new-state)
      (error 'invalid-artifact-transition
             :artifact-id artifact-id
             :from (artifact-state current)
             :to new-state
             :reason reason))
    (let* ((now (platform-universal-time))
           (updated (%copy-artifact
                     current
                     :state new-state
                     :updated-at now
                     :archived-at (if (eq new-state :archived)
                                      now
                                      (artifact-archived-at current))))
           (stored (%store-artifact service updated)))
      (when event-type
        (%artifact-emit-event
         service event-type
         (append (list :artifact-id artifact-id
                       :state new-state
                       :version (artifact-version stored))
                 extra-payload)
         context))
      stored)))

(defun transition-artifact (service artifact-id new-state
                            &key reason context)
  "Explicitly transition ARTIFACT-ID to NEW-STATE."
  (%transition-artifact service artifact-id new-state
                        :reason reason :context context
                        :event-type (case new-state
                                      (:available :artifact/available)
                                      (:archived :artifact/archived)
                                      (:superseded :artifact/superseded)
                                      (otherwise nil))
                        :extra-payload (list :content-reference
                                             (artifact-content-reference
                                              (%require-artifact service artifact-id))
                                             :integrity
                                             (artifact-integrity
                                              (%require-artifact service artifact-id)))))

(defun activate-artifact (service artifact-id &optional context)
  "Transition a created Artifact to :AVAILABLE."
  (let ((current (%require-artifact (%artifact-service-for-dispatch service)
                                    artifact-id)))
    (when (eq (artifact-state current) :available)
      (return-from activate-artifact current))
    (transition-artifact service artifact-id :available
                         :reason "Artifact content available."
                         :context context)))

(defmethod archive-artifact ((service artifact-service) artifact-id
                             &key reason context)
  (let ((current (%require-artifact service artifact-id)))
    (when (eq (artifact-state current) :archived)
      (return-from archive-artifact current))
    (when (member (artifact-state current) '(:deleted) :test #'eq)
      (error 'invalid-artifact-transition
             :artifact-id artifact-id
             :from (artifact-state current)
             :to :archived
             :reason "Deleted Artifacts are terminal."))
    (%transition-artifact service artifact-id :archived
                          :reason reason :context context
                          :event-type :artifact/archived)))

(defmethod archive-artifact ((store artifact-store) artifact-id
                             &key reason context)
  (archive-artifact (make-artifact-service :store store)
                    artifact-id :reason reason :context context))

(defmethod delete-artifact ((service artifact-service) artifact-id
                            &key retention-policy context)
  (let ((current (%require-artifact service artifact-id)))
    (%authorize-artifact service artifact-id :delete context :artifact current)
    (unless (eq (artifact-state current) :archived)
      (error 'invalid-artifact-transition
             :artifact-id artifact-id
             :from (artifact-state current)
             :to :deleted
             :reason "Artifact must be archived before deletion."))
    (when (%artifact-retention-blocks-delete-p current retention-policy)
      (error 'artifact-retention-conflict
             :artifact-id artifact-id
             :policy (or retention-policy (artifact-retention current))))
    (%transition-artifact service artifact-id :deleted
                          :reason "Artifact deleted under retention policy."
                          :context context
                          :event-type :artifact/deleted
                          :extra-payload (list :retention-policy retention-policy))))

(defmethod delete-artifact ((store artifact-store) artifact-id
                            &key retention-policy context)
  (delete-artifact (make-artifact-service :store store)
                   artifact-id :retention-policy retention-policy
                   :context context))

(defmethod verify-artifact ((service artifact-service) artifact-id &optional context)
  (let* ((artifact (%require-artifact service artifact-id))
         (content-store (%artifact-service-content-store service))
         (content-reference (artifact-content-reference artifact))
         (integrity (artifact-integrity artifact))
         (valid-p t)
         (reason nil))
    (%authorize-artifact service artifact-id :verify context :artifact artifact)
    (cond
      ((eq (artifact-state artifact) :deleted)
       (setf valid-p nil reason "Artifact is deleted."))
      (content-store
       (let ((locator (cond
                        ((and (listp content-reference)
                              (evenp (length content-reference)))
                         (getf content-reference :locator))
                        ((and (stringp content-reference)
                              (search "://" content-reference))
                         content-reference)
                        (t nil))))
         (when locator
           (unless (content-store-exists-p content-store locator)
             (setf valid-p nil reason "Referenced content is not available.")))))
      ((null content-reference)
       (setf valid-p nil reason "Artifact has no content reference.")))
    (when (and valid-p
               (listp integrity)
               (evenp (length integrity))
               (getf integrity :digest)
               content-reference
               (not (string= (getf integrity :digest)
                             (content-digest
                              (list :content-reference content-reference)))))
      (setf valid-p nil reason "Artifact integrity digest does not match content reference."))
    (when (and valid-p (eq (artifact-state artifact) :created))
      (setf artifact (%transition-artifact
                      service artifact-id :available
                      :reason "Artifact verified."
                      :context context
                      :event-type :artifact/available
                      :extra-payload (list :content-reference content-reference
                                           :integrity integrity))))
    (list :artifact-id artifact-id
          :valid-p valid-p
          :verified-p valid-p
          :state (artifact-state artifact)
          :integrity (artifact-integrity artifact)
          :content-reference content-reference
          :reason reason)))

(defmethod verify-artifact ((store artifact-store) artifact-id &optional context)
  (verify-artifact (make-artifact-service :store store) artifact-id context))

(defun update-artifact (service artifact-id patch &optional context)
  "Update Artifact metadata, description, owner, provenance, or retention."
  (let* ((service (%artifact-service-for-dispatch service))
         (current (%require-artifact service artifact-id)))
    (unless (and (listp patch)
                 (handler-case (evenp (length patch)) (type-error () nil)))
      (error 'invalid-artifact
             :reason (format nil "Artifact update patch must be a plist, got ~S."
                             patch)))
    (%authorize-artifact service artifact-id :update context :artifact current)
    (when (member (artifact-state current) '(:deleted :archived) :test #'eq)
      (error 'invalid-artifact-transition
             :artifact-id artifact-id
             :from (artifact-state current)
             :to (artifact-state current)
             :reason "Archived or deleted Artifacts cannot be updated."))
    (when (member :content-reference patch)
      (error 'invalid-artifact
             :reason "Content updates must create a new Artifact version with VERSION-ARTIFACT."))
    (%store-artifact
     service
     (%copy-artifact
      current
      :description (if (member :description patch)
                       (getf patch :description)
                       (artifact-description current))
      :name (if (member :name patch)
                (getf patch :name)
                (artifact-name current))
      :provenance (if (member :provenance patch)
                      (getf patch :provenance)
                      (artifact-provenance current))
      :integrity (if (member :integrity patch)
                     (getf patch :integrity)
                     (artifact-integrity current))
      :owner (if (member :owner patch)
                 (getf patch :owner)
                 (artifact-owner current))
      :retention (if (member :retention patch)
                     (getf patch :retention)
                     (artifact-retention current))
      :metadata (if (member :metadata patch)
                    (getf patch :metadata)
                    (artifact-metadata current))
      :updated-at (platform-universal-time)))))

(defun artifact-describe (service artifact-id &optional context)
  "Return a detached diagnostic plist for ARTIFACT-ID."
  (let ((artifact (get-artifact service artifact-id context)))
    (artifact-to-plist artifact)))
