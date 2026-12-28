(in-package #:ailh-identity)

;;; Trust service operations

(defun register-trust-policy (service policy &key (replace nil))
  "Register a TRUST-POLICY in SERVICE."
  (check-type service identity-service)
  (check-type policy trust-policy)
  (with-lock ((%identity-service-lock service))
    (setf (%identity-service-trust-policy-order service)
          (%store-entry (%identity-service-trust-policies service)
                        (trust-policy-id policy) policy
                        (%identity-service-trust-policy-order service)
                        replace 'identity-invalid "Trust policy")))
  policy)

(defun create-trust-policy (service &key id (domain :platform) (version 1)
                                      (minimum-level :identified)
                                      required-evidence-types
                                      max-evidence-age allow-cross-domain-p
                                      allowed-levels metadata)
  "Create and register a TRUST-POLICY in SERVICE."
  (register-trust-policy
   service
   (make-trust-policy :id id :domain domain :version version
                      :minimum-level minimum-level
                      :required-evidence-types required-evidence-types
                      :max-evidence-age max-evidence-age
                      :allow-cross-domain-p allow-cross-domain-p
                      :allowed-levels allowed-levels
                      :metadata metadata)))

(defun find-trust-policy (service id)
  "Return the registered trust policy with ID, or NIL."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (gethash id (%identity-service-trust-policies service))))

(defun %trust-policy-for-domain (service domain)
  (with-lock ((%identity-service-lock service))
    (dolist (id (%identity-service-trust-policy-order service))
      (let ((policy (gethash id (%identity-service-trust-policies service))))
        (when (and policy (eq domain (trust-policy-domain policy)))
          (return policy))))))

(defun register-trust-evidence (service evidence &key (replace nil))
  "Register TRUST-EVIDENCE in SERVICE."
  (check-type service identity-service)
  (check-type evidence trust-evidence)
  (with-lock ((%identity-service-lock service))
    (setf (%identity-service-trust-evidence-order service)
          (%store-entry (%identity-service-trust-evidence service)
                        (trust-evidence-id evidence) evidence
                        (%identity-service-trust-evidence-order service)
                        replace 'trust-evidence-invalid "Trust evidence")))
  evidence)

(defun create-trust-evidence (service &key id subject-id source method
                                        (type :identity-verification)
                                        issued-at valid-until verified-p payload
                                        (status :valid) metadata)
  "Create and register TRUST-EVIDENCE in SERVICE."
  (register-trust-evidence
   service
   (make-trust-evidence :id id :subject-id subject-id :source source
                        :method method :type type :issued-at issued-at
                        :valid-until valid-until :verified-p verified-p
                        :payload payload :status status :metadata metadata)))

(defun %trust-record-key (subject-id domain)
  (list subject-id domain))

(defun register-trust-record (service record &key (replace nil))
  "Register TRUST-RECORD in SERVICE, keyed by subject and domain."
  (check-type service identity-service)
  (check-type record trust-record)
  (let ((key (%trust-record-key (trust-record-subject-id record)
                                (trust-record-trust-domain record))))
    (with-lock ((%identity-service-lock service))
      (setf (%identity-service-trust-record-order service)
            (%store-entry (%identity-service-trust-records service)
                          key record
                          (%identity-service-trust-record-order service)
                          replace 'identity-invalid "Trust record")))
    record))

(defun find-trust-record (service subject-id &key domain)
  "Return the trust record for SUBJECT-ID (and optional DOMAIN)."
  (check-type service identity-service)
  (let ((subject (if (typep subject-id 'principal)
                     (principal-id subject-id)
                     subject-id)))
    (with-lock ((%identity-service-lock service))
      (if domain
          (gethash (%trust-record-key subject domain)
                   (%identity-service-trust-records service))
          (dolist (key (%identity-service-trust-record-order service))
            (let ((record (gethash key (%identity-service-trust-records service))))
              (when (and record
                         (equal subject (trust-record-subject-id record)))
                (return record))))))))

(defun list-trust-records (service &key subject-id domain)
  "Return registered trust records, optionally filtered."
  (check-type service identity-service)
  (let ((subject (if (typep subject-id 'principal)
                     (principal-id subject-id)
                     subject-id)))
    (with-lock ((%identity-service-lock service))
      (%ordered-values
       (%identity-service-trust-records service)
       (%identity-service-trust-record-order service)
       (lambda (record)
         (and (or (null subject)
                  (equal subject (trust-record-subject-id record)))
              (or (null domain)
                  (eq domain (trust-record-trust-domain record)))))))))

(defun collect-trust-evidence (service subject-or-principal
                               &key domain policy now)
  "Collect registered evidence for SUBJECT-OR-PRINCIPAL, optionally filtered by
domain or verified against POLICY."
  (declare (ignore domain policy now))
  (check-type service identity-service)
  (let ((subject-id (cond
                      ((typep subject-or-principal 'principal)
                       (principal-id subject-or-principal))
                      ((typep subject-or-principal 'identity)
                       (identity-id subject-or-principal))
                      (t subject-or-principal)))
        (evidence '()))
    (with-lock ((%identity-service-lock service))
      (dolist (id (%identity-service-trust-evidence-order service))
        (let ((item (gethash id (%identity-service-trust-evidence service))))
          (when (and item
                     (equal subject-id (trust-evidence-subject-id item)))
            (setf evidence (append evidence (list item)))))))
    evidence))

(defun update-trust-record (service subject-or-principal
                            &key evidence trust-domain trust-level
                              risk-attributes policy-version expires-at metadata
                              (now (platform-universal-time)))
  "Create or replace a TRUST-RECORD from verified EVIDENCE.

Evidence without source, method, issue time, and validity fails closed.
Trust level is a trust attribute only and never grants authorization."
  (check-type service identity-service)
  (let* ((subject-id (cond
                       ((typep subject-or-principal 'principal)
                        (principal-id subject-or-principal))
                       ((typep subject-or-principal 'identity)
                        (identity-id subject-or-principal))
                       (t subject-or-principal)))
         (domain (or trust-domain :platform))
         (items (cond
                  ((null evidence) nil)
                  ((typep evidence 'trust-evidence) (list evidence))
                  ((and (%proper-list-p evidence)
                        (every (lambda (item)
                                 (typep item 'trust-evidence))
                               evidence))
                   evidence)
                  (t (error 'trust-evidence-invalid
                            :reason "TRUST-RECORD evidence must be TRUST-EVIDENCE object(s)."))))
         (policy (and (%identifier-p policy-version)
                      (find-trust-policy service policy-version))))
    (unless items
      (error 'trust-evidence-invalid
             :reason "Updating a trust record requires verified evidence."))
    (dolist (item items)
      (verify-trust-evidence item :policy policy :now now))
    (when (and risk-attributes (not (%proper-plist-p risk-attributes)))
      (error 'identity-invalid
             :reason "Trust record risk-attributes must be NIL or a property list."))
    (let* ((level (or trust-level
                      (if (some #'trust-evidence-verified-p items)
                          :verified
                          :identified)))
           (record
             (make-trust-record
              :subject-id subject-id
              :trust-domain domain
              :trust-level level
              :evidence items
              :risk-attributes risk-attributes
              :policy-version policy-version
              :evaluated-at now
              :expires-at expires-at
              :status :active
              :metadata metadata)))
      (register-trust-record service record :replace t)
      (%emit-domain-event service :trust/updated
                          (list :subject-id subject-id
                                :trust-domain domain
                                :trust-level level
                                :policy-version policy-version))
      record)))

(defun %trust-evaluation-reasons (record policy valid-evidence action now)
  (let ((reasons '())
        (level (trust-record-trust-level record))
        (domain (trust-record-trust-domain record)))
    (when (null valid-evidence)
      (setf reasons (append reasons (list :no-valid-evidence))))
    (when (and (trust-record-expires-at record)
               (>= now (trust-record-expires-at record)))
      (setf reasons (append reasons (list :trust-record-expired))))
    (when policy
      (when (not (%trust-level-at-least-p level
                                           (trust-policy-minimum-level policy)))
        (setf reasons (append reasons (list :below-minimum-trust-level))))
      (let ((allowed (trust-policy-allowed-levels policy)))
        (when (and allowed (not (member level allowed :test #'eq)))
          (setf reasons (append reasons (list :level-not-allowed)))))
      (dolist (type (trust-policy-required-evidence-types policy))
        (unless (some (lambda (evidence)
                        (eq type (trust-evidence-type evidence)))
                      valid-evidence)
          (setf reasons (append reasons (list :missing-required-evidence))))))
    (when (and (member action '(:cross-tenant-access :external-execution
                                :network :process-execute) :test #'eq)
               (not (%trust-level-at-least-p level :approved)))
      (setf reasons (append reasons (list :sensitive-action-requires-higher-trust))))
    (values (remove-duplicates reasons :test #'eq)
            domain)))

(defun evaluate-trust (service subject-or-principal resource action
                       &key context trust-domain policy
                         (now (platform-universal-time)))
  "Evaluate contextual trust for SUBJECT-OR-PRINCIPAL/RESOURCE/ACTION.

Trust evaluation is independent from authorization: the resulting decision is
never a permission grant and cannot bypass AUTHORIZE-SECURITY-REQUEST."
  (declare (ignore resource context))
  (check-type service identity-service)
  (let* ((subject-id (cond
                       ((typep subject-or-principal 'principal)
                        (principal-id subject-or-principal))
                       ((typep subject-or-principal 'identity)
                        (identity-id subject-or-principal))
                       (t subject-or-principal)))
         (record (find-trust-record service subject-id :domain trust-domain))
         (domain (or trust-domain
                     (and record (trust-record-trust-domain record))
                     :platform))
         (policy (cond
                   ((typep policy 'trust-policy) policy)
                   ((and policy (%identifier-p policy))
                    (find-trust-policy service policy))
                   (t (%trust-policy-for-domain service domain))))
         (evidence (cond
                     (record (copy-list (trust-record-evidence record)))
                     (t (collect-trust-evidence service subject-id))))
         (valid-evidence '())
         (invalid-reasons '()))
    (dolist (item evidence)
      (handler-case
          (progn
            (verify-trust-evidence item :policy policy :now now)
            (setf valid-evidence (append valid-evidence (list item))))
        (trust-evidence-invalid ()
          (setf invalid-reasons
                (append invalid-reasons (list :invalid-evidence))))))
    (let* ((decision
             (cond
               ((null record) :unknown)
               ((or (eq :revoked (trust-record-status record))
                    (trust-record-revoked-at record))
                :revoked)
               ((and (trust-record-expires-at record)
                     (>= now (trust-record-expires-at record)))
                :untrusted)
               ((null valid-evidence)
                (if invalid-reasons :indeterminate :unknown))
               (t
                (multiple-value-bind (reasons domain)
                    (%trust-evaluation-reasons record policy valid-evidence
                                               action now)
                  (declare (ignore domain))
                  (cond
                    ((or (member :trust-record-expired reasons :test #'eq)
                         (member :below-minimum-trust-level reasons :test #'eq))
                     :untrusted)
                    ((member :level-not-allowed reasons :test #'eq)
                     :conditionally-trusted)
                    ((member :missing-required-evidence reasons :test #'eq)
                     :conditionally-trusted)
                    ((member :sensitive-action-requires-higher-trust reasons
                             :test #'eq)
                     :conditionally-trusted)
                    (t :trusted))))))
           (level (cond
                    (record (trust-record-trust-level record))
                    (t :unknown)))
           (reasons
             (cond
               ((null record) '(:no-trust-record))
               ((eq decision :revoked) '(:trust-revoked))
               ((eq decision :unknown) (or invalid-reasons '(:no-valid-evidence)))
               ((eq decision :indeterminate)
                (remove-duplicates (append invalid-reasons '(:invalid-evidence))
                                   :test #'eq))
               (t
                (multiple-value-bind (policy-reasons domain)
                    (%trust-evaluation-reasons record policy valid-evidence
                                               action now)
                  (declare (ignore domain))
                  (remove-duplicates (append invalid-reasons policy-reasons)
                                     :test #'eq))))
             )
           (result (make-trust-evaluation-result
                    :decision decision
                    :trust-level level
                    :reasons reasons
                    :record record
                    :policy policy
                    :evaluated-at now)))
      (%emit-domain-event service :trust/evaluated
                          (list :subject-id subject-id
                                :decision decision
                                :trust-level level
                                :reasons reasons))
      result)))

(defun revoke-trust (service subject-id &key domain reason
                                             (now (platform-universal-time)))
  "Revoke trust records for SUBJECT-ID in DOMAIN (or all domains)."
  (check-type service identity-service)
  (let ((subject (if (typep subject-id 'principal)
                     (principal-id subject-id)
                     subject-id))
        (records '()))
    (with-lock ((%identity-service-lock service))
      (dolist (key (%identity-service-trust-record-order service))
        (let ((record (gethash key (%identity-service-trust-records service))))
          (when (and record
                     (equal subject (trust-record-subject-id record))
                     (or (null domain)
                         (eq domain (trust-record-trust-domain record))))
            (setf (trust-record-status record) :revoked
                  (trust-record-revoked-at record) now
                  (trust-record-revocation-reason record)
                  (or reason "trust-revoked"))
            (setf records (append records (list record)))))))
    (unless records
      (error 'trust-evaluation-failed
             :reason (format nil "No trust record found for subject ~S." subject)))
    (%identity-service-bump-revocation-epoch service)
    (%emit-domain-event service :trust/revoked
                        (list :subject-id subject
                              :trust-domain domain
                              :reason reason))
    (if (= 1 (length records)) (first records) records)))
