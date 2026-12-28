(in-package #:ailh-execution-core)

;;; Isolation profile, isolation session, and provider contract (RFC-0030 seam)

(defclass isolation-profile ()
  ((profile-id :initarg :profile-id
               :reader isolation-profile-profile-id)
   (level :initarg :level
          :reader isolation-profile-level)
   (trust-level :initarg :trust-level
                :initform :untrusted
                :reader isolation-profile-trust-level)
   (tenant-id :initarg :tenant-id
              :initform nil
              :reader isolation-profile-tenant-id)
   (filesystem-policy :initarg :filesystem-policy
                      :initform nil
                      :reader isolation-profile-filesystem-policy)
   (process-policy :initarg :process-policy
                   :initform nil
                   :reader isolation-profile-process-policy)
   (network-policy :initarg :network-policy
                   :initform nil
                   :reader isolation-profile-network-policy)
   (resource-limits :initarg :resource-limits
                    :initform nil
                    :reader isolation-profile-resource-limits)
   (secret-policy :initarg :secret-policy
                  :initform nil
                  :reader isolation-profile-secret-policy)
   (audit-policy :initarg :audit-policy
                 :initform nil
                 :reader isolation-profile-audit-policy)
   (version :initarg :version
            :initform 1
            :reader isolation-profile-version))
  (:documentation "Isolation-profile constraints consumed by isolation providers.

Profiles describe required isolation level, trust/tenant boundary, and
filesystem/process/network/secret/resource/audit policies. They never grant
authorization; the RFC-0023 Security Manager owns authorization decisions."))

(defmethod initialize-instance :after ((profile isolation-profile) &key)
  (unless (%valid-id-p (isolation-profile-profile-id profile))
    (%execution-invalid-profile
     "Isolation profile id must be a keyword, symbol, or non-empty string."))
  (execution-isolation-level-rank (isolation-profile-level profile))
  (let ((trust (isolation-profile-trust-level profile)))
    (unless (member trust '(:trusted :restricted :untrusted :unverified)
                    :test #'eq)
      (%execution-invalid-profile
       (format nil "Isolation profile trust-level is invalid: ~S." trust))))
  (dolist (accessor (list #'isolation-profile-filesystem-policy
                          #'isolation-profile-process-policy
                          #'isolation-profile-network-policy
                          #'isolation-profile-resource-limits
                          #'isolation-profile-secret-policy
                          #'isolation-profile-audit-policy))
    (let ((value (funcall accessor profile)))
      (unless (or (null value) (%proper-plist-p value))
        (%execution-invalid-profile
         "Isolation profile policy/limit fields must be NIL or property lists."))))
  (let ((version (isolation-profile-version profile)))
    (unless (or (and (integerp version) (plusp version))
                (and (stringp version) (plusp (length version))))
      (%execution-invalid-profile
       "Isolation profile version must be a positive integer or non-empty string."))))

(defun make-isolation-profile (&key profile-id level (trust-level :untrusted)
                                    tenant-id filesystem-policy process-policy
                                    network-policy resource-limits secret-policy
                                    audit-policy (version 1))
  "Create a validated ISOLATION-PROFILE."
  (make-instance 'isolation-profile
                 :profile-id profile-id
                 :level level
                 :trust-level trust-level
                 :tenant-id tenant-id
                 :filesystem-policy filesystem-policy
                 :process-policy process-policy
                 :network-policy network-policy
                 :resource-limits resource-limits
                 :secret-policy secret-policy
                 :audit-policy audit-policy
                 :version version))

(defun execution-profile-to-isolation-profile (profile)
  "Return an ISOLATION-PROFILE derived from execution PROFILE."
  (check-type profile execution-profile)
  (make-isolation-profile
   :profile-id (execution-profile-id profile)
   :level (execution-profile-isolation-level profile)
   :trust-level (if (execution-isolation-level-at-least-p
                     (execution-profile-isolation-level profile) :l2)
                    :restricted
                    :untrusted)
   :filesystem-policy (copy-tree (execution-profile-filesystem-policy profile))
   :process-policy (copy-tree (execution-profile-process-policy profile))
   :network-policy (copy-tree (execution-profile-network-policy profile))
   :resource-limits (copy-tree (execution-profile-resource-limits profile))
   :secret-policy (copy-tree (execution-profile-secret-policy profile))
   :audit-policy (copy-tree (execution-profile-audit-policy profile))
   :version (execution-profile-version profile)))

(defclass isolation-session ()
  ((session-id :initarg :session-id
               :reader isolation-session-id)
   (provider-id :initarg :provider-id
                :reader isolation-session-provider-id)
   (level :initarg :level
          :reader isolation-session-level)
   (profile-id :initarg :profile-id
               :initform nil
               :reader isolation-session-profile-id)
   (state :initarg :state
          :initform :created
          :accessor isolation-session-state)
   (boundary-reference :initarg :boundary-reference
                       :initform nil
                       :reader isolation-session-boundary-reference)
   (scope-id :initarg :scope-id
             :initform nil
             :reader isolation-session-scope-id)
   (health :initarg :health
           :initform nil
           :accessor isolation-session-health)
   (metadata :initarg :metadata
             :initform nil
             :reader isolation-session-metadata))
  (:documentation "One isolation session prepared, enforced, verified, and released by an isolation provider.

Providers implement enforcement outside the Lisp runtime; missing or
unverified enforcement fails closed. Isolation sessions never grant
authorization."))

(defmethod initialize-instance :after ((session isolation-session) &key)
  (unless (%valid-id-p (isolation-session-id session))
    (%execution-invalid-backend
     "Isolation session id must be a keyword, symbol, or non-empty string."))
  (unless (%valid-id-p (isolation-session-provider-id session))
    (%execution-invalid-backend
     "Isolation session provider-id must be a keyword, symbol, or non-empty string."))
  (execution-isolation-level-rank (isolation-session-level session))
  (let ((profile-id (isolation-session-profile-id session)))
    (unless (or (null profile-id) (%valid-id-p profile-id))
      (%execution-invalid-backend
       "Isolation session profile-id must be NIL or a valid identifier.")))
  (let ((state (isolation-session-state session)))
    (unless (member state '(:created :prepared :enforced :verified :released
                            :failed :denied)
                    :test #'eq)
      (%execution-invalid-backend
       (format nil "Isolation session state is invalid: ~S." state))))
  (unless (or (null (isolation-session-metadata session))
              (%proper-plist-p (isolation-session-metadata session)))
    (%execution-invalid-backend
     "Isolation session metadata must be NIL or a property list.")))

(defun make-isolation-session (&key session-id provider-id level profile-id
                                    (state :created) boundary-reference scope-id
                                    health metadata)
  "Create a validated ISOLATION-SESSION."
  (make-instance 'isolation-session
                 :session-id (or session-id (gensym "ISOLATION-SESSION-"))
                 :provider-id provider-id
                 :level level
                 :profile-id profile-id
                 :state state
                 :boundary-reference boundary-reference
                 :scope-id scope-id
                 :health health
                 :metadata metadata))

(defun isolation-session-released-p (session)
  "Return true when SESSION was released or failed."
  (check-type session isolation-session)
  (member (isolation-session-state session) '(:released :failed) :test #'eq))

(defun isolation-session-data (session)
  "Return a safe plist representation of SESSION."
  (check-type session isolation-session)
  (list :session-id (isolation-session-id session)
        :provider-id (isolation-session-provider-id session)
        :level (isolation-session-level session)
        :profile-id (isolation-session-profile-id session)
        :state (isolation-session-state session)
        :boundary-reference (isolation-session-boundary-reference session)
        :scope-id (isolation-session-scope-id session)
        :health (copy-tree (isolation-session-health session))
        :metadata (copy-tree (isolation-session-metadata session))))

(defclass isolation-provider ()
  ((id :initarg :id
       :initform :unspecified
       :reader isolation-provider-id)
   (metadata :initarg :metadata
             :initform nil
             :reader isolation-provider-metadata))
  (:documentation "Replaceable isolation provider protocol.

Providers advertise enforceable isolation levels/capabilities, verify that a
profile can be enforced, prepare/enforce/verify/release isolation sessions,
and report health. Provider capabilities are not authorization."))

(defmethod initialize-instance :after ((provider isolation-provider) &key)
  (unless (%valid-id-p (isolation-provider-id provider))
    (%execution-invalid-backend
     "Isolation provider id must be a keyword, symbol, or non-empty string."))
  (unless (or (null (isolation-provider-metadata provider))
              (%proper-plist-p (isolation-provider-metadata provider)))
    (%execution-invalid-backend
     "Isolation provider metadata must be NIL or a property list.")))

(defgeneric isolation-provider-capabilities (provider)
  (:documentation "Return a capability plist describing enforceable isolation levels and features."))

(defmethod isolation-provider-capabilities ((provider isolation-provider))
  (list :provider-id (isolation-provider-id provider)
        :levels nil
        :verified-p nil))

(defgeneric isolation-provider-check-profile (provider profile)
  (:documentation "Check PROFILE against PROVIDER and return T or signal a fail-closed condition."))

(defmethod isolation-provider-check-profile ((provider isolation-provider) profile)
  (declare (ignore provider))
  (check-type profile isolation-profile)
  t)

(defgeneric isolation-provider-prepare (provider request profile &key scope)
  (:documentation "Prepare and return an ISOLATION-SESSION for REQUEST/PROFILE."))

(defmethod isolation-provider-prepare ((provider isolation-provider) request
                                       profile &key scope)
  (declare (ignore request))
  (check-type profile isolation-profile)
  (make-isolation-session
   :provider-id (isolation-provider-id provider)
   :level (isolation-profile-level profile)
   :profile-id (isolation-profile-profile-id profile)
   :scope-id (and scope (ailh-kernel:scope-id scope))))

(defgeneric isolation-provider-enforce (provider session)
  (:documentation "Enforce ISOLATION-SESSION boundaries and return the session."))

(defmethod isolation-provider-enforce ((provider isolation-provider) session)
  (declare (ignore provider))
  (check-type session isolation-session)
  (setf (isolation-session-state session) :enforced)
  session)

(defgeneric isolation-provider-verify (provider session)
  (:documentation "Verify enforced isolation for SESSION; return true when verified."))

(defmethod isolation-provider-verify ((provider isolation-provider) session)
  (check-type session isolation-session)
  (let ((capabilities (isolation-provider-capabilities provider)))
    (if (member (isolation-session-level session)
                (getf capabilities :levels)
                :test #'eq)
        (progn
          (setf (isolation-session-state session) :verified)
          t)
        nil)))

(defgeneric isolation-provider-release (provider session)
  (:documentation "Release ISOLATION-SESSION resources and return the session."))

(defmethod isolation-provider-release ((provider isolation-provider) session)
  (declare (ignore provider))
  (check-type session isolation-session)
  (setf (isolation-session-state session) :released)
  session)

(defgeneric isolation-provider-health (provider)
  (:documentation "Return a health plist for PROVIDER."))

(defmethod isolation-provider-health ((provider isolation-provider))
  (list :provider-id (isolation-provider-id provider)
        :healthy-p t
        :capabilities (isolation-provider-capabilities provider)))

(defclass local-isolation-provider (isolation-provider)
  ((backend :initarg :backend
            :initform nil
            :reader local-isolation-provider-backend)
   (levels :initarg :levels
           :initform nil
           :reader local-isolation-provider-levels)
   (verified-p :initarg :verified-p
               :initform t
               :reader local-isolation-provider-verified-p))
  (:documentation "Built-in isolation provider bound to a backend's declared isolation capabilities.

This is the M45A bridge until OS-enforced providers live in ailh-isolation
(M45B). It exposes the backend's declared isolation level as the enforceable
provider capability and verifies that the chosen backend meets the profile
requirement; verification failures fail closed."))

(defmethod initialize-instance :after ((provider local-isolation-provider) &key)
  (let ((backend (local-isolation-provider-backend provider)))
    (when backend
      (unless (typep backend 'execution-backend)
        (%execution-invalid-backend
         "Local isolation provider backend must be NIL or an EXECUTION-BACKEND.")))
    (let ((levels (or (local-isolation-provider-levels provider)
                      (and backend
                           (let ((best (backend-declared-isolation-level backend)))
                             (remove-if-not
                              (lambda (level)
                                (execution-isolation-level-at-least-p best level))
                              +execution-isolation-levels+))))))
      (dolist (level levels)
        (execution-isolation-level-rank level))
      (setf (slot-value provider 'levels) (copy-list levels)))))

(defun make-local-isolation-provider (&key (id :local) backend levels
                                                (verified-p t) metadata)
  "Create a LOCAL-ISOLATION-PROVIDER bound to BACKEND or explicit LEVELS."
  (make-instance 'local-isolation-provider
                 :id id
                 :backend backend
                 :levels levels
                 :verified-p verified-p
                 :metadata metadata))

(defmethod isolation-provider-capabilities ((provider local-isolation-provider))
  (let ((backend (local-isolation-provider-backend provider)))
    (list :provider-id (isolation-provider-id provider)
          :levels (copy-list (local-isolation-provider-levels provider))
          :verified-p (and (local-isolation-provider-verified-p provider) t)
          :backend-id (and backend (execution-backend-id backend))
          :backend-declared-level (and backend
                                       (backend-declared-isolation-level backend)))))

(defmethod isolation-provider-check-profile ((provider local-isolation-provider)
                                             profile)
  (check-type profile isolation-profile)
  (let ((levels (local-isolation-provider-levels provider))
        (level (isolation-profile-level profile)))
    (if (or (null levels)
            (member level levels :test #'eq))
        t
        (error 'execution-isolation-unsupported
               :backend-id (let ((backend (local-isolation-provider-backend provider)))
                             (and backend (execution-backend-id backend)))
               :required-level level
               :backend-level (car (last levels))
               :reason (format nil "Isolation provider ~S cannot enforce profile level ~S."
                               (isolation-provider-id provider) level)))))

(defmethod isolation-provider-prepare ((provider local-isolation-provider)
                                       request profile &key scope)
  (let* ((backend (local-isolation-provider-backend provider))
         (level (and backend (backend-declared-isolation-level backend)))
         (levels (local-isolation-provider-levels provider))
         (effective-level (or level
                              (and levels
                                   (reduce (lambda (left right)
                                             (if (execution-isolation-level-rank left)
                                                 (if (> (execution-isolation-level-rank left)
                                                        (execution-isolation-level-rank right))
                                                     left
                                                     right)
                                                 right))
                                           levels))
                              (isolation-profile-level profile))))
    (make-isolation-session
     :provider-id (isolation-provider-id provider)
     :level effective-level
     :profile-id (isolation-profile-profile-id profile)
     :state :created
     :boundary-reference (list :backend-id (and backend
                                                 (execution-backend-id backend))
                               :request-id (and request
                                                (execution-request-id request)))
     :scope-id (and scope (ailh-kernel:scope-id scope))
     :metadata (list :verified-p (and (local-isolation-provider-verified-p provider) t)
                     :backend-id (and backend (execution-backend-id backend))))))

(defmethod isolation-provider-verify ((provider local-isolation-provider)
                                      session)
  (check-type session isolation-session)
  (let ((backend (local-isolation-provider-backend provider))
        (levels (local-isolation-provider-levels provider))
        (verified-p (local-isolation-provider-verified-p provider)))
    (cond
      ((not verified-p)
       nil)
      ((and backend
            (not (backend-supports-isolation-level-p
                  backend (isolation-session-level session))))
       nil)
      ((and levels (not (member (isolation-session-level session)
                                levels :test #'eq)))
       nil)
      (t
       (setf (isolation-session-state session) :verified
             (isolation-session-health session)
             (list :healthy-p t
                   :verified-p t
                   :provider-id (isolation-provider-id provider)
                   :level (isolation-session-level session)))
       t))))
