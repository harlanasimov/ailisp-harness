(in-package #:ailh-recovery)

;;; Reconciliation decision semantics (RFC-0028/RFC-0012) over RFC-0015 storage

(defgeneric reconcile-side-effect (service id evidence)
  (:documentation "Reconcile side effect ID using EVIDENCE; return (values record decision)."))

(defgeneric reconciliation-decision (service id &key evidence)
  (:documentation "Return the recovery decision keyword for side effect ID using evidence."))

(defgeneric reconcile-external-execution (manager execution-id)
  (:documentation "Reconcile an external execution through MANAGER's reconciliation service."))

(defun %evidence-observed-status (evidence)
  (when (%proper-plist-p evidence)
    (or (getf evidence :observed-status)
        (getf evidence :status)
        (getf evidence :external-status))))

(defun %decision-for-observed-status (observed)
  (case observed
    ((:completed :succeeded :success) :resume)
    ((:not-executed :not-started :absent) :retry)
    ((:failed :error :cancelled) :retry)
    ((:running :pending :unknown :indeterminate) :reconcile)
    ((:manual) :manual)
    (otherwise :reconcile)))

(defmethod reconciliation-decision ((service reconciliation-service) id
                                    &key evidence)
  (let* ((record (or (find-side-effect-record service id)
                     (error 'invalid-persistent-entity
                            :reason (format nil "Unknown side-effect record ~S." id))))
         (effective-evidence (or evidence (side-effect-record-evidence record))))
    (%decision-for-observed-status (%evidence-observed-status effective-evidence))))

(defmethod reconcile-side-effect ((service reconciliation-service) id evidence)
  (when (and evidence (not (%proper-plist-p evidence)))
    (error 'invalid-persistent-entity
           :reason "Reconciliation evidence must be a property list."))
  (let* ((decision (%decision-for-observed-status (%evidence-observed-status evidence)))
         (record (or (find-side-effect-record service id)
                     (error 'invalid-persistent-entity
                            :reason (format nil "Unknown side-effect record ~S." id))))
         (status (case decision
                   (:resume :completed)
                   (:retry :retry-safe)
                   (:manual :manual)
                   (otherwise :indeterminate)))
         (result (when (eq decision :resume)
                   (getf evidence :result))))
    (values (record-side-effect-result service
                                       (side-effect-record-id record)
                                       :status status
                                       :result result
                                       :evidence evidence)
            decision)))
