(in-package #:ailh-identity)

;;; Trust evidence, trust policy, trust records, and evaluation results

(defparameter +trust-evidence-statuses+
  '(:valid :expired :revoked :invalid))

(defun %trust-level-rank (level)
  (or (position level +trust-levels+ :test #'eq)
      (error 'trust-evaluation-failed
             :reason (format nil "Unknown trust level ~S." level))))

(defun %trust-level-at-least-p (actual minimum)
  (>= (%trust-level-rank actual) (%trust-level-rank minimum)))

(defclass trust-evidence ()
  ((id :initarg :id :reader trust-evidence-id)
   (subject-id :initarg :subject-id :reader trust-evidence-subject-id)
   (source :initarg :source :reader trust-evidence-source)
   (method :initarg :method :reader trust-evidence-method)
   (type :initarg :type :initform :identity-verification
         :reader trust-evidence-type)
   (issued-at :initarg :issued-at :reader trust-evidence-issued-at)
   (valid-until :initarg :valid-until :initform nil
                :reader trust-evidence-valid-until)
   (verified-p :initarg :verified-p :initform nil
               :reader trust-evidence-verified-p)
   (payload :initarg :payload :initform nil :reader trust-evidence-payload)
   (status :initarg :status :initform :valid
           :accessor trust-evidence-status)
   (metadata :initarg :metadata :initform nil
             :accessor trust-evidence-metadata))
  (:documentation "RFC-0023 trust evidence with explicit source, verification
method, issue time, validity period, and safe payload."))

(defmethod initialize-instance :after ((evidence trust-evidence) &key)
  (let ((id (trust-evidence-id evidence))
        (subject-id (trust-evidence-subject-id evidence))
        (source (trust-evidence-source evidence))
        (method (trust-evidence-method evidence))
        (issued-at (trust-evidence-issued-at evidence))
        (valid-until (trust-evidence-valid-until evidence))
        (payload (trust-evidence-payload evidence))
        (status (trust-evidence-status evidence))
        (metadata (trust-evidence-metadata evidence)))
    (unless (%identifier-p id)
      (error 'trust-evidence-invalid
             :evidence-id id
             :reason "Trust evidence id must be an identifier."))
    (unless (%identifier-p subject-id)
      (error 'trust-evidence-invalid
             :evidence-id id
             :reason "Trust evidence subject-id must be an identifier."))
    (unless (and (or (%identifier-p source) (%non-empty-string-p source))
                 (or (%identifier-p method) (%non-empty-string-p method)))
      (error 'trust-evidence-invalid
             :evidence-id id
             :reason "Trust evidence requires an explicit source and verification method."))
    (unless (%time-value-p issued-at)
      (error 'trust-evidence-invalid
             :evidence-id id
             :reason "Trust evidence issued-at must be a non-negative real."))
    (when (and valid-until
               (or (not (%time-value-p valid-until))
                   (< valid-until issued-at)))
      (error 'trust-evidence-invalid
             :evidence-id id
             :reason "Trust evidence valid-until must not precede issued-at."))
    (unless (member (trust-evidence-verified-p evidence) '(t nil) :test #'eq)
      (error 'trust-evidence-invalid
             :evidence-id id
             :reason "Trust evidence verified-p must be T or NIL."))
    (unless (or (null payload) (%proper-plist-p payload))
      (error 'trust-evidence-invalid
             :evidence-id id
             :reason "Trust evidence payload must be NIL or a property list."))
    (%ensure-member status +trust-evidence-statuses+ 'trust-evidence-invalid
                    "Trust evidence status")
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'trust-evidence-invalid
             :evidence-id id
             :reason "Trust evidence metadata must be NIL or a property list."))
    (setf (slot-value evidence 'payload) (%redact-plist (or payload '()))
          (slot-value evidence 'metadata) (%redact-plist (or metadata '())))))

(defun make-trust-evidence
    (&key id subject-id source method (type :identity-verification) issued-at
          valid-until verified-p payload (status :valid) metadata)
  "Create validated TRUST-EVIDENCE."
  (make-instance 'trust-evidence
                 :id id
                 :subject-id subject-id
                 :source source
                 :method method
                 :type type
                 :issued-at (or issued-at (platform-universal-time))
                 :valid-until valid-until
                 :verified-p verified-p
                 :payload payload
                 :status status
                 :metadata metadata))

(defun trust-evidence-data (evidence)
  "Return a safe plist representation of TRUST-EVIDENCE."
  (check-type evidence trust-evidence)
  (list :id (trust-evidence-id evidence)
        :subject-id (trust-evidence-subject-id evidence)
        :source (trust-evidence-source evidence)
        :method (trust-evidence-method evidence)
        :type (trust-evidence-type evidence)
        :issued-at (trust-evidence-issued-at evidence)
        :valid-until (trust-evidence-valid-until evidence)
        :verified-p (trust-evidence-verified-p evidence)
        :payload (%redact-plist (trust-evidence-payload evidence))
        :status (trust-evidence-status evidence)
        :metadata (%redact-plist (trust-evidence-metadata evidence))))

(defun trust-evidence-to-plist (evidence)
  "Return a persistence-safe plist representation of TRUST-EVIDENCE."
  (trust-evidence-data evidence))

(defclass trust-policy ()
  ((id :initarg :id :reader trust-policy-id)
   (domain :initarg :domain :initform :platform :reader trust-policy-domain)
   (version :initarg :version :initform 1 :reader trust-policy-version)
   (minimum-level :initarg :minimum-level
                  :initform :identified
                  :reader trust-policy-minimum-level)
   (required-evidence-types :initarg :required-evidence-types
                            :initform nil
                            :reader trust-policy-required-evidence-types)
   (max-evidence-age :initarg :max-evidence-age
                      :initform nil
                      :reader trust-policy-max-evidence-age)
   (allow-cross-domain-p :initarg :allow-cross-domain-p
                         :initform nil
                         :reader trust-policy-allow-cross-domain-p)
   (allowed-levels :initarg :allowed-levels
                   :initform nil
                   :reader trust-policy-allowed-levels)
   (metadata :initarg :metadata :initform nil
             :accessor trust-policy-metadata))
  (:documentation "RFC-0023 contextual trust policy. Trust levels are trust
attributes, never permission levels; authorization remains in AILH-SECURITY."))

(defmethod initialize-instance :after ((policy trust-policy) &key)
  (let ((id (trust-policy-id policy))
        (domain (trust-policy-domain policy))
        (version (trust-policy-version policy))
        (minimum (trust-policy-minimum-level policy))
        (required (trust-policy-required-evidence-types policy))
        (max-age (trust-policy-max-evidence-age policy))
        (allowed (trust-policy-allowed-levels policy))
        (cross (trust-policy-allow-cross-domain-p policy))
        (metadata (trust-policy-metadata policy)))
    (unless (%identifier-p id)
      (error 'identity-invalid
             :reason "Trust policy id must be an identifier."))
    (%ensure-member domain +trust-domains+ 'identity-invalid
                    "Trust policy domain")
    (unless (and (integerp version) (plusp version))
      (error 'identity-invalid
             :reason "Trust policy version must be a positive integer."))
    (%ensure-member minimum +trust-levels+ 'identity-invalid
                    "Trust policy minimum-level")
    (dolist (type required)
      (unless (%identifier-p type)
        (error 'identity-invalid
               :reason "Trust policy required evidence types must be identifiers.")))
    (when (and max-age (or (not (%time-value-p max-age)) (zerop max-age)))
      (error 'identity-invalid
             :reason "Trust policy max-evidence-age must be NIL or a positive real."))
    (dolist (level allowed)
      (unless (member level +trust-levels+ :test #'eq)
        (error 'identity-invalid
               :reason (format nil "Unknown trust policy allowed level ~S." level))))
    (unless (member cross '(t nil) :test #'eq)
      (error 'identity-invalid
             :reason "Trust policy allow-cross-domain-p must be T or NIL."))
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'identity-invalid
             :reason "Trust policy metadata must be NIL or a property list."))
    (setf (slot-value policy 'required-evidence-types) (copy-list required)
          (slot-value policy 'allowed-levels) (copy-list allowed)
          (slot-value policy 'metadata) (%redact-plist (or metadata '())))))

(defun make-trust-policy
    (&key id (domain :platform) (version 1) (minimum-level :identified)
          required-evidence-types max-evidence-age allow-cross-domain-p
          allowed-levels metadata)
  "Create a validated TRUST-POLICY."
  (make-instance 'trust-policy
                 :id id
                 :domain domain
                 :version version
                 :minimum-level minimum-level
                 :required-evidence-types required-evidence-types
                 :max-evidence-age max-evidence-age
                 :allow-cross-domain-p allow-cross-domain-p
                 :allowed-levels allowed-levels
                 :metadata metadata))

(defun trust-policy-data (policy)
  "Return a safe plist representation of TRUST-POLICY."
  (check-type policy trust-policy)
  (list :id (trust-policy-id policy)
        :domain (trust-policy-domain policy)
        :version (trust-policy-version policy)
        :minimum-level (trust-policy-minimum-level policy)
        :required-evidence-types
        (copy-list (trust-policy-required-evidence-types policy))
        :max-evidence-age (trust-policy-max-evidence-age policy)
        :allow-cross-domain-p (trust-policy-allow-cross-domain-p policy)
        :allowed-levels (copy-list (trust-policy-allowed-levels policy))
        :metadata (%redact-plist (trust-policy-metadata policy))))

(defun trust-policy-to-plist (policy)
  "Return a persistence-safe plist representation of TRUST-POLICY."
  (trust-policy-data policy))

(defun trust-policy-from-plist (data)
  "Reconstruct a TRUST-POLICY from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data)
               (%safe-data-p data)
               (%identifier-p (getf data :id)))
    (error 'identity-invalid
           :reason (format nil "Trust policy snapshot must be a safe plist with an id, got ~S."
                           data)))
  (make-trust-policy
   :id (getf data :id)
   :domain (or (getf data :domain) :platform)
   :version (or (getf data :version) 1)
   :minimum-level (or (getf data :minimum-level) :identified)
   :required-evidence-types (getf data :required-evidence-types)
   :max-evidence-age (getf data :max-evidence-age)
   :allow-cross-domain-p (getf data :allow-cross-domain-p)
   :allowed-levels (getf data :allowed-levels)
   :metadata (getf data :metadata)))

(defun verify-trust-evidence (evidence &key policy (now (platform-universal-time)))
  "Validate EVIDENCE against POLICY and NOW, signaling TRUST-EVIDENCE-INVALID
for missing source/method, unverified, expired, revoked, or stale evidence."
  (check-type evidence trust-evidence)
  (when (and policy (not (typep policy 'trust-policy)))
    (error 'trust-evidence-invalid
           :evidence-id (trust-evidence-id evidence)
           :reason "Policy must be NIL or a TRUST-POLICY."))
  (let ((status (trust-evidence-status evidence))
        (valid-until (trust-evidence-valid-until evidence))
        (issued-at (trust-evidence-issued-at evidence)))
    (when (eq status :revoked)
      (error 'trust-evidence-invalid
             :evidence-id (trust-evidence-id evidence)
             :reason "Trust evidence has been revoked."))
    (unless (trust-evidence-verified-p evidence)
      (error 'trust-evidence-invalid
             :evidence-id (trust-evidence-id evidence)
             :reason "Trust evidence is not verified."))
    (when (and valid-until (>= now valid-until))
      (error 'trust-evidence-invalid
             :evidence-id (trust-evidence-id evidence)
             :reason "Trust evidence is expired."))
    (when (and policy
               (trust-policy-max-evidence-age policy)
               (> (- now issued-at) (trust-policy-max-evidence-age policy)))
      (error 'trust-evidence-invalid
             :evidence-id (trust-evidence-id evidence)
             :reason "Trust evidence exceeds policy max-evidence-age."))
    (when policy
      (let ((required (trust-policy-required-evidence-types policy))
            (type (trust-evidence-type evidence)))
        (when (and required
                   (not (member type required :test #'eq)))
          (error 'trust-evidence-invalid
                 :evidence-id (trust-evidence-id evidence)
                 :reason (format nil "Trust evidence type ~S is not allowed by policy ~S."
                                 type (trust-policy-id policy))))))
    t))

(defclass trust-record ()
  ((subject-id :initarg :subject-id :reader trust-record-subject-id)
   (trust-domain :initarg :trust-domain :reader trust-record-trust-domain)
   (trust-level :initarg :trust-level :reader trust-record-trust-level)
   (evidence :initarg :evidence :initform nil :reader trust-record-evidence)
   (risk-attributes :initarg :risk-attributes
                    :initform nil :reader trust-record-risk-attributes)
   (policy-version :initarg :policy-version
                   :initform nil :reader trust-record-policy-version)
   (evaluated-at :initarg :evaluated-at
                 :reader trust-record-evaluated-at)
   (expires-at :initarg :expires-at
               :initform nil :reader trust-record-expires-at)
   (status :initarg :status :initform :active :accessor trust-record-status)
   (revoked-at :initarg :revoked-at :initform nil
               :accessor trust-record-revoked-at)
   (revocation-reason :initarg :revocation-reason :initform nil
                      :accessor trust-record-revocation-reason)
   (metadata :initarg :metadata :initform nil
             :accessor trust-record-metadata))
  (:documentation "RFC-0023 trust record for a subject in a trust domain, with
evidence, risk attributes, policy version, evaluation time, and validity."))

(defmethod initialize-instance :after ((record trust-record) &key)
  (let ((subject-id (trust-record-subject-id record))
        (domain (trust-record-trust-domain record))
        (level (trust-record-trust-level record))
        (evidence (trust-record-evidence record))
        (risk (trust-record-risk-attributes record))
        (policy-version (trust-record-policy-version record))
        (evaluated-at (trust-record-evaluated-at record))
        (expires-at (trust-record-expires-at record))
        (status (trust-record-status record))
        (metadata (trust-record-metadata record)))
    (unless (%identifier-p subject-id)
      (error 'identity-invalid
             :reason "Trust record subject-id must be an identifier."))
    (%ensure-member domain +trust-domains+ 'identity-invalid
                    "Trust record domain")
    (%ensure-member level +trust-levels+ 'identity-invalid
                    "Trust record trust-level")
    (dolist (item evidence)
      (unless (typep item 'trust-evidence)
        (error 'trust-evidence-invalid
               :reason "Trust record evidence must contain TRUST-EVIDENCE objects.")))
    (unless (or (null risk) (%proper-plist-p risk))
      (error 'identity-invalid
             :reason "Trust record risk-attributes must be NIL or a property list."))
    (when (and policy-version (not (%identifier-p policy-version)))
      (error 'identity-invalid
             :reason "Trust record policy-version must be NIL or an identifier."))
    (unless (%time-value-p evaluated-at)
      (error 'identity-invalid
             :reason "Trust record evaluated-at must be a non-negative real."))
    (%normalize-optional-time expires-at "Trust record expires-at")
    (%ensure-member status '(:active :revoked :expired) 'identity-invalid
                    "Trust record status")
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'identity-invalid
             :reason "Trust record metadata must be NIL or a property list."))
    (setf (slot-value record 'evidence) (copy-list evidence)
          (slot-value record 'risk-attributes)
          (%redact-plist (or risk '()))
          (slot-value record 'metadata) (%redact-plist (or metadata '())))))

(defun make-trust-record
    (&key subject-id trust-domain trust-level evidence risk-attributes
          policy-version evaluated-at expires-at (status :active)
          revoked-at revocation-reason metadata)
  "Create a validated TRUST-RECORD."
  (make-instance 'trust-record
                 :subject-id subject-id
                 :trust-domain trust-domain
                 :trust-level trust-level
                 :evidence evidence
                 :risk-attributes risk-attributes
                 :policy-version policy-version
                 :evaluated-at (or evaluated-at (platform-universal-time))
                 :expires-at expires-at
                 :status status
                 :revoked-at revoked-at
                 :revocation-reason revocation-reason
                 :metadata metadata))

(defun trust-record-data (record)
  "Return a safe plist representation of TRUST-RECORD."
  (check-type record trust-record)
  (list :subject-id (trust-record-subject-id record)
        :trust-domain (trust-record-trust-domain record)
        :trust-level (trust-record-trust-level record)
        :evidence (mapcar #'trust-evidence-data
                          (trust-record-evidence record))
        :risk-attributes (%redact-plist (trust-record-risk-attributes record))
        :policy-version (trust-record-policy-version record)
        :evaluated-at (trust-record-evaluated-at record)
        :expires-at (trust-record-expires-at record)
        :status (trust-record-status record)
        :revoked-at (trust-record-revoked-at record)
        :revocation-reason (trust-record-revocation-reason record)
        :metadata (%redact-plist (trust-record-metadata record))))

(defun trust-record-to-plist (record)
  "Return a persistence-safe plist representation of TRUST-RECORD."
  (trust-record-data record))

(defun %trust-evidence-from-plist (data)
  (unless (and (%proper-plist-p data) (%safe-data-p data)
               (%identifier-p (getf data :id))
               (%identifier-p (getf data :subject-id)))
    (error 'trust-evidence-invalid
           :evidence-id (and (%proper-plist-p data) (getf data :id))
           :reason "Stored trust evidence must be a safe plist with ids."))
  (make-trust-evidence
   :id (getf data :id)
   :subject-id (getf data :subject-id)
   :source (getf data :source)
   :method (getf data :method)
   :type (or (getf data :type) :identity-verification)
   :issued-at (or (getf data :issued-at) 0)
   :valid-until (getf data :valid-until)
   :verified-p (getf data :verified-p)
   :payload (getf data :payload)
   :status (or (getf data :status) :valid)
   :metadata (getf data :metadata)))

(defun trust-evidence-from-plist (data)
  "Reconstruct a TRUST-EVIDENCE from DATA, failing closed on malformed data."
  (%trust-evidence-from-plist data))

(defun trust-record-from-plist (data)
  "Reconstruct a TRUST-RECORD from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data) (%safe-data-p data)
               (%identifier-p (getf data :subject-id)))
    (error 'identity-invalid
           :reason (format nil "Trust record snapshot must be a safe plist with subject-id, got ~S."
                           data)))
  (make-trust-record
   :subject-id (getf data :subject-id)
   :trust-domain (or (getf data :trust-domain) :platform)
   :trust-level (or (getf data :trust-level) :unknown)
   :evidence (mapcar #'%trust-evidence-from-plist (getf data :evidence))
   :risk-attributes (getf data :risk-attributes)
   :policy-version (getf data :policy-version)
   :evaluated-at (or (getf data :evaluated-at) 0)
   :expires-at (getf data :expires-at)
   :status (or (getf data :status) :active)
   :revoked-at (getf data :revoked-at)
   :revocation-reason (getf data :revocation-reason)
   :metadata (getf data :metadata)))

(defclass trust-evaluation-result ()
  ((decision :initarg :decision
             :reader trust-evaluation-result-decision)
   (trust-level :initarg :trust-level
                :reader trust-evaluation-result-trust-level)
   (reasons :initarg :reasons
            :initform nil
            :reader trust-evaluation-result-reasons)
   (record :initarg :record
           :initform nil
           :reader trust-evaluation-result-record)
   (policy :initarg :policy
           :initform nil
           :reader trust-evaluation-result-policy)
   (evaluated-at :initarg :evaluated-at
                 :reader trust-evaluation-result-evaluated-at))
  (:documentation "Result of contextual trust evaluation; never an
authorization decision and never a permission grant."))

(defmethod initialize-instance :after ((result trust-evaluation-result) &key)
  (%ensure-member (trust-evaluation-result-decision result)
                  +trust-decisions+ 'trust-evaluation-failed
                  "Trust evaluation decision")
  (%ensure-member (trust-evaluation-result-trust-level result)
                  +trust-levels+ 'trust-evaluation-failed
                  "Trust evaluation level")
  (let ((reasons (trust-evaluation-result-reasons result)))
    (unless (and (%proper-list-p reasons)
                 (every #'%identifier-p reasons))
      (error 'trust-evaluation-failed
             :reason "Trust evaluation reasons must be a proper list of identifiers.")))
  (unless (and (trust-evaluation-result-evaluated-at result)
               (%time-value-p (trust-evaluation-result-evaluated-at result)))
    (error 'trust-evaluation-failed
           :reason "Trust evaluation timestamp must be a non-negative real.")))

(defun make-trust-evaluation-result
    (&key decision trust-level reasons record policy
          (evaluated-at (platform-universal-time)))
  "Create a validated TRUST-EVALUATION-RESULT."
  (make-instance 'trust-evaluation-result
                 :decision decision
                 :trust-level trust-level
                 :reasons reasons
                 :record record
                 :policy policy
                 :evaluated-at evaluated-at))

(defun trust-evaluation-result-data (result)
  "Return a safe plist representation of TRUST-EVALUATION-RESULT."
  (check-type result trust-evaluation-result)
  (list :decision (trust-evaluation-result-decision result)
        :trust-level (trust-evaluation-result-trust-level result)
        :reasons (copy-list (trust-evaluation-result-reasons result))
        :record (let ((record (trust-evaluation-result-record result)))
                  (and record (trust-record-data record)))
        :policy (let ((policy (trust-evaluation-result-policy result)))
                  (and policy (trust-policy-data policy)))
        :evaluated-at (trust-evaluation-result-evaluated-at result)))
