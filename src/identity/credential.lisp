(in-package #:ailh-identity)

;;; Credential references, credential metadata, and authentication providers

(defparameter +credential-statuses+
  '(:active :rotated :revoked :expired :disabled))

(defclass credential-reference ()
  ((id :initarg :id :reader credential-reference-id)
   (provider-id :initarg :provider-id
                :initform :default
                :reader credential-reference-provider-id)
   (locator :initarg :locator :reader credential-reference-locator)
   (label :initarg :label
          :initform nil
          :reader credential-reference-label)
   (version :initarg :version
            :initform 1
            :reader credential-reference-version))
  (:documentation "Opaque credential reference. The locator is an opaque
provider-owned secret reference; it is never copied into prompts, logs, audit
records, event payloads, or diagnostic CREDENTIAL-DATA, and appears only in
the credential persistence record so the provider can resolve it after
restart."))

(defmethod initialize-instance :after ((reference credential-reference) &key)
  (unless (%identifier-p (credential-reference-id reference))
    (error 'identity-credential-invalid
           :credential-id (credential-reference-id reference)
           :reason "Credential reference id must be an identifier."))
  (unless (%identifier-p (credential-reference-provider-id reference))
    (error 'identity-credential-invalid
           :credential-id (credential-reference-id reference)
           :reason "Credential reference provider-id must be an identifier."))
  (unless (or (%non-empty-string-p (credential-reference-locator reference))
              (%identifier-p (credential-reference-locator reference)))
    (error 'identity-credential-invalid
           :credential-id (credential-reference-id reference)
           :reason "Credential reference locator must not be empty."))
  (when (and (credential-reference-label reference)
             (not (%non-empty-string-p (credential-reference-label reference))))
    (error 'identity-credential-invalid
           :credential-id (credential-reference-id reference)
           :reason "Credential reference label must be NIL or a non-empty string."))
  (unless (and (integerp (credential-reference-version reference))
               (plusp (credential-reference-version reference)))
    (error 'identity-credential-invalid
           :credential-id (credential-reference-id reference)
           :reason "Credential reference version must be a positive integer.")))

(defun make-credential-reference (&key id (provider-id :default) locator label
                                      (version 1))
  "Create a CREDENTIAL-REFERENCE pointing at a provider-owned secret."
  (make-instance 'credential-reference
                 :id id
                 :provider-id provider-id
                 :locator locator
                 :label label
                 :version version))

(defun credential-reference-data (reference)
  "Return safe metadata for REFERENCE without the secret locator."
  (check-type reference credential-reference)
  (list :id (credential-reference-id reference)
        :provider-id (credential-reference-provider-id reference)
        :label (credential-reference-label reference)
        :version (credential-reference-version reference)
        :credential-reference-p t))

(defclass identity-credential ()
  ((id :initarg :id :reader credential-id)
   (identity-id :initarg :identity-id :reader credential-identity-id)
   (credential-type :initarg :credential-type
                    :initform :api-key
                    :reader credential-type)
   (issuer :initarg :issuer
           :initform nil
           :reader credential-issuer)
   (reference :initarg :reference
              :reader %credential-reference)
   (provider-id :initarg :provider-id
                :initform :default
                :reader credential-provider-id)
   (status :initarg :status
           :initform :active
           :accessor credential-status)
   (issued-at :initarg :issued-at
              :initform nil
              :reader credential-issued-at)
   (expires-at :initarg :expires-at
               :initform nil
               :accessor credential-expires-at)
   (rotated-at :initarg :rotated-at
               :initform nil
               :accessor credential-rotated-at)
   (revoked-at :initarg :revoked-at
               :initform nil
               :accessor credential-revoked-at)
   (revocation-reason :initarg :revocation-reason
                      :initform nil
                      :accessor credential-revocation-reason)
   (scope :initarg :scope
          :initform nil
          :accessor credential-scope)
   (metadata :initarg :metadata
             :initform nil
             :accessor credential-metadata)
   (version :initarg :version
            :initform 1
            :accessor credential-version))
  (:documentation "Credential metadata record. Only a CREDENTIAL-REFERENCE is
stored; secret material stays with the injected authentication provider."))

(defmethod initialize-instance :after ((credential identity-credential) &key)
  (let ((id (credential-id credential))
        (identity-id (credential-identity-id credential))
        (credential-type (credential-type credential))
        (issuer (credential-issuer credential))
        (reference (%credential-reference credential))
        (provider-id (credential-provider-id credential))
        (status (credential-status credential))
        (issued-at (credential-issued-at credential))
        (expires-at (credential-expires-at credential))
        (scope (credential-scope credential))
        (metadata (credential-metadata credential)))
    (unless (%identifier-p id)
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential id must be an identifier."))
    (unless (%identifier-p identity-id)
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential identity-id must be an identifier."))
    (unless (%identifier-p credential-type)
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential type must be an identifier."))
    (when (and issuer (not (%identifier-p issuer)))
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential issuer must be NIL or an identifier."))
    (unless (typep reference 'credential-reference)
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential must carry a CREDENTIAL-REFERENCE, not a secret value."))
    (unless (%identifier-p provider-id)
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential provider-id must be an identifier."))
    (%ensure-member status +credential-statuses+ 'identity-credential-invalid
                    "Credential status")
    (when (and issued-at (not (%time-value-p issued-at)))
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential issued-at must be NIL or a non-negative real."))
    (%normalize-optional-time expires-at "Credential expires-at")
    (unless (or (null scope) (%proper-plist-p scope) (%proper-list-p scope))
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential scope must be NIL, a list, or a property list."))
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'identity-credential-invalid
             :credential-id id
             :reason "Credential metadata must be NIL or a property list."))
    (setf (slot-value credential 'scope)
          (%redact-value (copy-tree scope))
          (slot-value credential 'metadata)
          (%redact-plist (or metadata '()))
          (slot-value credential 'issued-at)
          (or issued-at (platform-universal-time)))))

(defun %normalize-credential-reference (reference credential-id provider-id)
  (cond
    ((typep reference 'credential-reference) reference)
    ((or (%non-empty-string-p reference) (%identifier-p reference))
     (make-credential-reference
      :id (or credential-id (%new-id "cred-ref"))
      :provider-id provider-id
      :locator reference
      :label (and (stringp reference) nil)))
    (t
     (error 'identity-credential-invalid
            :credential-id credential-id
            :reason "Credential requires a credential reference or provider locator."))))

(defun make-identity-credential
    (&key id credential-id identity-id (credential-type :api-key) issuer
          reference secret-reference provider-id (status :active) issued-at
          expires-at rotated-at revoked-at revocation-reason scope metadata
          (version 1))
  "Create a validated IDENTITY-CREDENTIAL. REFERENCE or SECRET-REFERENCE is a
provider locator or CREDENTIAL-REFERENCE, never a secret value."
  (let* ((effective-id (or id credential-id))
         (effective-provider (or provider-id
                                 (and (typep reference 'credential-reference)
                                      (credential-reference-provider-id reference))
                                 :default))
         (normalized-reference
           (%normalize-credential-reference (or reference secret-reference)
                                            effective-id effective-provider)))
    (make-instance 'identity-credential
                   :id effective-id
                   :identity-id identity-id
                   :credential-type credential-type
                   :issuer issuer
                   :reference normalized-reference
                   :provider-id effective-provider
                   :status status
                   :issued-at issued-at
                   :expires-at expires-at
                   :rotated-at rotated-at
                   :revoked-at revoked-at
                   :revocation-reason revocation-reason
                   :scope scope
                   :metadata metadata
                   :version version)))

(defun credential-reference-of (credential)
  "Return CREDENTIAL's CREDENTIAL-REFERENCE object."
  (check-type credential identity-credential)
  (%credential-reference credential))

(defun credential-secret-reference (credential)
  "Return the provider locator for CREDENTIAL.

Callers must treat this as an opaque provider reference and never include it in
prompts, logs, events, or audit payloads."
  (credential-reference-locator (credential-reference-of credential)))

(defun credential-active-p (credential &key (now (platform-universal-time)))
  "Return true when CREDENTIAL is active and not expired/revoked."
  (check-type credential identity-credential)
  (and (eq :active (credential-status credential))
       (or (null (credential-expires-at credential))
           (< now (credential-expires-at credential)))))

(defun credential-data (credential)
  "Return safe metadata for CREDENTIAL without exposing its secret locator."
  (check-type credential identity-credential)
  (list :id (credential-id credential)
        :identity-id (credential-identity-id credential)
        :credential-type (credential-type credential)
        :issuer (credential-issuer credential)
        :reference (credential-reference-data (credential-reference-of credential))
        :provider-id (credential-provider-id credential)
        :status (credential-status credential)
        :issued-at (credential-issued-at credential)
        :expires-at (credential-expires-at credential)
        :rotated-at (credential-rotated-at credential)
        :revoked-at (credential-revoked-at credential)
        :revocation-reason (credential-revocation-reason credential)
        :scope (%redact-value (credential-scope credential))
        :metadata (%redact-plist (credential-metadata credential))
        :version (credential-version credential)))

(defun identity-credential-to-plist (credential)
  "Return a persistence-safe plist representation of IDENTITY-CREDENTIAL.

The provider-owned credential reference locator is retained so restored
credential metadata remains usable; diagnostic CREDENTIAL-DATA continues to
omit it."
  (check-type credential identity-credential)
  (let* ((reference (credential-reference-of credential))
         (data
           (list :id (credential-id credential)
                 :identity-id (credential-identity-id credential)
                 :credential-type (credential-type credential)
                 :issuer (credential-issuer credential)
                 :reference
                 (list :id (credential-reference-id reference)
                       :provider-id (credential-reference-provider-id reference)
                       :locator (credential-reference-locator reference)
                       :label (credential-reference-label reference)
                       :version (credential-reference-version reference))
                 :provider-id (credential-provider-id credential)
                 :status (credential-status credential)
                 :issued-at (credential-issued-at credential)
                 :expires-at (credential-expires-at credential)
                 :rotated-at (credential-rotated-at credential)
                 :revoked-at (credential-revoked-at credential)
                 :revocation-reason (credential-revocation-reason credential)
                 :scope (%redact-value (credential-scope credential))
                 :metadata (%redact-plist (credential-metadata credential))
                 :version (credential-version credential))))
    (unless (%identity-safe-plist-p data)
      (error 'identity-credential-invalid
             :credential-id (credential-id credential)
             :reason "Credential snapshot contains non-portable data."))
    data))

(defun identity-credential-from-plist (data)
  "Reconstruct an IDENTITY-CREDENTIAL from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data)
               (%safe-data-p data)
               (%identifier-p (getf data :id))
               (%identifier-p (getf data :identity-id)))
    (error 'identity-credential-invalid
           :credential-id (and (%proper-plist-p data) (getf data :id))
           :reason "Credential snapshot must be a safe plist with ids."))
  (let ((reference-data (getf data :reference)))
    (unless (and (%proper-plist-p reference-data)
                 (%identifier-p (getf reference-data :id))
                 (%identifier-p (getf reference-data :provider-id))
                 (%non-empty-string-p (getf reference-data :locator)))
      (error 'identity-credential-invalid
             :credential-id (getf data :id)
             :reason "Credential snapshot requires a complete credential reference."))
    (make-identity-credential
     :id (getf data :id)
     :identity-id (getf data :identity-id)
     :credential-type (or (getf data :credential-type) :api-key)
     :issuer (getf data :issuer)
     :reference (make-credential-reference
                 :id (getf reference-data :id)
                 :provider-id (getf reference-data :provider-id)
                 :locator (getf reference-data :locator)
                 :label (getf reference-data :label)
                 :version (or (getf reference-data :version) 1))
     :provider-id (or (getf data :provider-id)
                      (getf reference-data :provider-id))
     :status (or (getf data :status) :active)
     :issued-at (getf data :issued-at)
     :expires-at (getf data :expires-at)
     :rotated-at (getf data :rotated-at)
     :revoked-at (getf data :revoked-at)
     :revocation-reason (getf data :revocation-reason)
     :scope (getf data :scope)
     :metadata (getf data :metadata)
     :version (or (getf data :version) 1))))

(defclass authentication-context ()
  ((issuer :initarg :issuer :initform nil :reader authentication-context-issuer)
   (audience :initarg :audience :initform nil :reader authentication-context-audience)
   (subject :initarg :subject :initform nil :reader authentication-context-subject)
   (tenant-id :initarg :tenant-id :initform nil :reader authentication-context-tenant-id)
   (method :initarg :method :initform :credential :reader authentication-context-method)
   (requested-resource :initarg :requested-resource
                       :initform nil
                       :reader authentication-context-requested-resource)
   (strength :initarg :strength
             :initform :standard
             :reader authentication-context-strength)
   (now :initarg :now :initform nil :reader authentication-context-now)
   (metadata :initarg :metadata :initform nil :reader authentication-context-metadata))
  (:documentation "RFC-0023 authentication context: issuer, audience, subject,
tenant, method, requested resource, strength, and evaluation time."))

(defmethod initialize-instance :after ((context authentication-context) &key)
  (dolist (spec (list (list (authentication-context-issuer context) "Issuer")
                      (list (authentication-context-audience context) "Audience")
                      (list (authentication-context-subject context) "Subject")
                      (list (authentication-context-tenant-id context) "Tenant id")
                      (list (authentication-context-method context) "Method")
                      (list (authentication-context-requested-resource context)
                            "Requested resource")))
    (when (and (first spec) (not (%identifier-p (first spec))))
      (error 'identity-credential-invalid
             :reason (format nil "Authentication context ~A must be NIL or an identifier."
                             (second spec)))))
  (when (and (authentication-context-now context)
             (not (%time-value-p (authentication-context-now context))))
    (error 'identity-credential-invalid
           :reason "Authentication context now must be NIL or a non-negative real."))
  (unless (or (null (authentication-context-metadata context))
              (%proper-plist-p (authentication-context-metadata context)))
    (error 'identity-credential-invalid
           :reason "Authentication context metadata must be NIL or a property list."))
  (setf (slot-value context 'metadata)
        (%redact-plist (or (authentication-context-metadata context) '()))))

(defun make-authentication-context (&key issuer audience subject tenant-id
                                        (method :credential) requested-resource
                                        (strength :standard) now metadata)
  "Create a validated AUTHENTICATION-CONTEXT."
  (make-instance 'authentication-context
                 :issuer issuer
                 :audience audience
                 :subject subject
                 :tenant-id tenant-id
                 :method method
                 :requested-resource requested-resource
                 :strength strength
                 :now now
                 :metadata metadata))

(defclass authentication-provider ()
  ((id :initarg :id :reader authentication-provider-id)
   (credential-types :initarg :credential-types
                     :initform nil
                     :reader authentication-provider-credential-types)
   (metadata :initarg :metadata
             :initform nil
             :reader authentication-provider-metadata)
   (authenticator :initarg :authenticator
                  :initform nil
                  :accessor %authentication-provider-authenticator)
   (rotator :initarg :rotator
            :initform nil
            :accessor %authentication-provider-rotator)
   (revoker :initarg :revoker
            :initform nil
            :accessor %authentication-provider-revoker))
  (:documentation "Replaceable authentication/credential provider protocol.
Providers verify credential references and return safe verification claims;
secret material never enters identity records, prompts, or logs."))

(defmethod initialize-instance :after ((provider authentication-provider) &key)
  (unless (%identifier-p (authentication-provider-id provider))
    (error 'identity-credential-invalid
           :reason "Authentication provider id must be an identifier."))
  (let ((types (authentication-provider-credential-types provider)))
    (when types
      (unless (and (%proper-list-p types) types)
        (error 'identity-credential-invalid
               :reason "Authentication provider credential-types must be NIL or a non-empty list."))
      (dolist (type types)
        (unless (%identifier-p type)
          (error 'identity-credential-invalid
                 :reason "Authentication provider credential-types must be identifiers.")))))
  (unless (or (null (authentication-provider-metadata provider))
              (%proper-plist-p (authentication-provider-metadata provider)))
    (error 'identity-credential-invalid
           :reason "Authentication provider metadata must be NIL or a property list."))
  (dolist (slot (list (%authentication-provider-authenticator provider)
                      (%authentication-provider-rotator provider)
                      (%authentication-provider-revoker provider)))
    (when (and slot (not (functionp slot)))
      (error 'identity-credential-invalid
             :reason "Authentication provider callbacks must be NIL or functions.")))
  (setf (slot-value provider 'metadata)
        (%redact-plist (or (authentication-provider-metadata provider) '()))))

(defun make-authentication-provider
    (&key id credential-types authenticator rotator revoker metadata)
  "Create an AUTHENTICATION-PROVIDER with optional injected callbacks."
  (make-instance 'authentication-provider
                 :id id
                 :credential-types credential-types
                 :authenticator authenticator
                 :rotator rotator
                 :revoker revoker
                 :metadata metadata))

(defun make-function-authentication-provider
    (&key id credential-types authenticate rotate revoke metadata)
  "Create a function-backed AUTHENTICATION-PROVIDER.

AUTHENTICATE receives (credential context) and returns a safe plist containing
at least :authenticated-p and :identity-id. ROTATE receives (credential
new-reference) and REVOKE receives (credential reason)."
  (make-authentication-provider :id id
                                :credential-types credential-types
                                :authenticator authenticate
                                :rotator rotate
                                :revoker revoke
                                :metadata metadata))

(defgeneric provider-authenticate (provider credential context)
  (:documentation "Verify CREDENTIAL with PROVIDER under CONTEXT and return a
safe verification plist. Must fail closed on rejected, expired, or unsupported
credentials."))

(defmethod provider-authenticate ((provider authentication-provider)
                                  (credential identity-credential)
                                  (context authentication-context))
  (let ((authenticator (%authentication-provider-authenticator provider)))
    (unless authenticator
      (error 'identity-authentication-failed
             :provider-id (authentication-provider-id provider)
             :reason "Authentication provider has no authenticator."))
    (let ((result (funcall authenticator credential context)))
      (unless (and (%proper-plist-p result)
                   (%safe-data-p result)
                   (getf result :authenticated-p))
        (error 'identity-authentication-failed
               :provider-id (authentication-provider-id provider)
               :reason "Authentication provider rejected the credential."))
      (%redact-plist result))))

(defgeneric provider-rotate-credential (provider credential new-reference)
  (:documentation "Ask PROVIDER to rotate CREDENTIAL's provider reference."))

(defmethod provider-rotate-credential ((provider authentication-provider)
                                       (credential identity-credential)
                                       new-reference)
  (let ((rotator (%authentication-provider-rotator provider)))
    (unless rotator
      (error 'identity-authentication-failed
             :provider-id (authentication-provider-id provider)
             :reason "Authentication provider does not support credential rotation."))
    (let ((result (funcall rotator credential new-reference)))
      (unless (or (null result) (stringp result) (%identifier-p result)
                  (%proper-plist-p result))
        (error 'identity-authentication-failed
               :provider-id (authentication-provider-id provider)
               :reason "Authentication provider returned an invalid rotation result."))
      result)))

(defgeneric provider-revoke-credential (provider credential reason)
  (:documentation "Notify PROVIDER that CREDENTIAL is revoked."))

(defmethod provider-revoke-credential ((provider authentication-provider)
                                       (credential identity-credential)
                                       reason)
  (let ((revoker (%authentication-provider-revoker provider)))
    (when revoker
      (funcall revoker credential reason))
    t))
