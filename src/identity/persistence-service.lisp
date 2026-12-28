(in-package #:ailh-identity)

;;; Identity service durable record persistence and restoration

(defun %identity-service-require-store (service)
  (or (identity-service-store service)
      (error 'identity-invalid
             :reason "Identity service has no attached identity store.")))

(defun %identity-service-registered-values (service)
  "Return all persistable identity records registered in SERVICE."
  (with-lock ((%identity-service-lock service))
    (append
     (%ordered-values (%identity-service-identities service)
                      (%identity-service-identity-order service) nil)
     (%ordered-values (%identity-service-principals service)
                      (%identity-service-principal-order service) nil)
     (%ordered-values (%identity-service-credentials service)
                      (%identity-service-credential-order service) nil)
     (%ordered-values (%identity-service-tenants service)
                      (%identity-service-tenant-order service) nil)
     (%ordered-values (%identity-service-delegations service)
                      (%identity-service-delegation-order service) nil)
     (%ordered-values (%identity-service-trust-policies service)
                      (%identity-service-trust-policy-order service) nil)
     (%ordered-values (%identity-service-trust-evidence service)
                      (%identity-service-trust-evidence-order service) nil)
     (%ordered-values (%identity-service-trust-records service)
                      (%identity-service-trust-record-order service) nil)
     (%ordered-values (%identity-service-federations service)
                      (%identity-service-federation-order service) nil)
     (%ordered-values (%identity-service-mappings service)
                      (%identity-service-mapping-order service) nil))))

(defun persist-identity-service (service &key store)
  "Persist all registered records of SERVICE to STORE (or its attached store).

Records are encoded through identity-owned persistence snapshot codecs and
saved through AILH-PERSISTENCE state-repository protocols. Returns the list of
saved persistent records."
  (check-type service identity-service)
  (let ((effective-store (or store (%identity-service-require-store service))))
    (when store
      (check-type store identity-store))
    (let ((values (%identity-service-registered-values service))
          (saved '()))
      (dolist (value values)
        (push (identity-store-save effective-store value) saved))
      (nreverse saved))))

(defun %identity-service-clear-durable-registries (service)
  (with-lock ((%identity-service-lock service))
    (clrhash (%identity-service-identities service))
    (clrhash (%identity-service-principals service))
    (clrhash (%identity-service-credentials service))
    (clrhash (%identity-service-tenants service))
    (clrhash (%identity-service-delegations service))
    (clrhash (%identity-service-delegation-children service))
    (clrhash (%identity-service-trust-policies service))
    (clrhash (%identity-service-trust-evidence service))
    (clrhash (%identity-service-trust-records service))
    (clrhash (%identity-service-federations service))
    (clrhash (%identity-service-mappings service))
    (setf (%identity-service-identity-order service) '()
          (%identity-service-principal-order service) '()
          (%identity-service-credential-order service) '()
          (%identity-service-tenant-order service) '()
          (%identity-service-delegation-order service) '()
          (%identity-service-trust-policy-order service) '()
          (%identity-service-trust-evidence-order service) '()
          (%identity-service-trust-record-order service) '()
          (%identity-service-federation-order service) '()
          (%identity-service-mapping-order service) '())))

(defun %identity-service-restore-table (table values key-function)
  (let ((order '()))
    (dolist (value values)
      (let ((key (funcall key-function value)))
        (setf (gethash key table) value)
        (setf order (append order (list key)))))
    order))

(defun restore-identity-service (service &key store (replace t))
  "Restore identity/principal/credential/tenant/delegation/trust/federation/
mapping records of SERVICE from STORE (or its attached store).

When REPLACE is true (default), identity-owned registries are cleared before
records are loaded as the authoritative persistent state. No domain events are
emitted during restoration. Returns the number of restored records."
  (check-type service identity-service)
  (let ((effective-store (or store (%identity-service-require-store service))))
    (when store
      (check-type store identity-store))
    (when replace
      (%identity-service-clear-durable-registries service))
    (let* ((identities (identity-store-list effective-store :identity))
           (principals (identity-store-list effective-store :principal))
           (credentials (identity-store-list effective-store :credential))
           (tenants (identity-store-list effective-store :tenant))
           (delegations (identity-store-list effective-store :delegation))
           (trust-policies (identity-store-list effective-store :trust-policy))
           (trust-evidence (identity-store-list effective-store :trust-evidence))
           (trust-records (identity-store-list effective-store :trust-record))
           (federations (identity-store-list effective-store :federation))
           (mappings (identity-store-list effective-store :identity-mapping))
           (count 0))
      (with-lock ((%identity-service-lock service))
        (setf (%identity-service-identity-order service)
              (%identity-service-restore-table
               (%identity-service-identities service) identities #'identity-id))
        (setf (%identity-service-principal-order service)
              (%identity-service-restore-table
               (%identity-service-principals service) principals #'principal-id))
        (setf (%identity-service-credential-order service)
              (%identity-service-restore-table
               (%identity-service-credentials service) credentials #'credential-id))
        (setf (%identity-service-tenant-order service)
              (%identity-service-restore-table
               (%identity-service-tenants service) tenants #'tenant-id))
        (setf (%identity-service-delegation-order service)
              (%identity-service-restore-table
               (%identity-service-delegations service) delegations #'delegation-id))
        (clrhash (%identity-service-delegation-children service))
        (dolist (delegation delegations)
          (let ((parent-id (delegation-parent-id delegation)))
            (when parent-id
              (let ((children (gethash parent-id
                                       (%identity-service-delegation-children
                                        service))))
                (pushnew (delegation-id delegation) children :test #'equal)
                (setf (gethash parent-id
                               (%identity-service-delegation-children service))
                      children)))))
        (setf (%identity-service-trust-policy-order service)
              (%identity-service-restore-table
               (%identity-service-trust-policies service) trust-policies
               #'trust-policy-id))
        (setf (%identity-service-trust-evidence-order service)
              (%identity-service-restore-table
               (%identity-service-trust-evidence service) trust-evidence
               #'trust-evidence-id))
        (setf (%identity-service-trust-record-order service)
              (%identity-service-restore-table
               (%identity-service-trust-records service) trust-records
               (lambda (record)
                 (%trust-record-key (trust-record-subject-id record)
                                    (trust-record-trust-domain record)))))
        (setf (%identity-service-federation-order service)
              (%identity-service-restore-table
               (%identity-service-federations service) federations #'federation-id))
        (setf (%identity-service-mapping-order service)
              (%identity-service-restore-table
               (%identity-service-mappings service) mappings
               #'identity-mapping-id)))
      (setf count (+ (length identities) (length principals)
                     (length credentials) (length tenants)
                     (length delegations) (length trust-policies)
                     (length trust-evidence) (length trust-records)
                     (length federations) (length mappings)))
      count)))
