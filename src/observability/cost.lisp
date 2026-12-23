(in-package #:ailh-observability)

;;; Execution cost records, collection hooks, and run-level aggregation

(defparameter +cost-types+
  '(:model-input :model-output :model-cache :tool :external-api :execution
    :storage :infrastructure)
  "Recognized RFC-0011 cost record types.")

(defparameter +cost-calculation-sources+
  '(:provider-reported :pricing-table :estimated :allocated)
  "Recognized RFC-0011 cost calculation sources.")

(defclass cost-record ()
  ((id :initarg :id :reader cost-record-id)
   (run-id :initarg :run-id :reader cost-record-run-id)
   (operation-id :initarg :operation-id :initform nil
                 :reader %cost-record-operation-id)
   (cost-type :initarg :cost-type :reader cost-record-type)
   (provider :initarg :provider :initform nil
             :reader %cost-record-provider)
   (quantity :initarg :quantity :reader cost-record-quantity)
   (unit :initarg :unit :reader cost-record-unit)
   (amount :initarg :amount :initform nil
           :reader %cost-record-amount)
   (currency :initarg :currency :initform nil
             :reader %cost-record-currency)
   (pricing-version :initarg :pricing-version :initform nil
                    :reader %cost-record-pricing-version)
   (calculation-source :initarg :calculation-source
                       :reader cost-record-calculation-source)
   (timestamp :initarg :timestamp :initform nil
              :reader cost-record-timestamp)
   (metadata :initarg :metadata :initform nil
             :reader %cost-record-metadata))
  (:documentation "Immutable RFC-0011 cost/resource accounting record.

Cost types and calculation sources stay separate so estimated model costs,
provider-reported charges, tool/external API costs, execution resources, and
storage costs can be aggregated without pretending estimates are invoices."))

(defun %cost-invalid (reason)
  (error 'invalid-cost-record :reason reason))

(defun %cost-validate-id (value description)
  (unless (%observability-identifier-p value)
    (%cost-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun %cost-non-negative-real (value description)
  (unless (and (realp value) (>= value 0))
    (%cost-invalid
     (format nil "~A must be a non-negative real, got ~S." description value)))
  value)

(defun make-cost-record (&key id run-id operation-id cost-type provider
                              quantity unit amount currency pricing-version
                              calculation-source timestamp metadata)
  "Create a validated immutable COST-RECORD."
  (let ((effective-id (or id (format nil "cost-~A" (gensym "COST-")))))
    (%cost-validate-id effective-id "Cost id")
    (%cost-validate-id run-id "Cost run-id")
    (when (and operation-id (not (%observability-identifier-p operation-id)))
      (%cost-invalid
       (format nil "Cost operation-id must be NIL, a non-NIL symbol, or a non-empty string, got ~S."
               operation-id)))
    (unless (member cost-type +cost-types+ :test #'eq)
      (%cost-invalid
       (format nil "Cost type must be one of ~S, got ~S."
               +cost-types+ cost-type)))
    (when (and provider
               (not (or (and (symbolp provider) provider)
                        (%observability-non-empty-string-p provider))))
      (%cost-invalid
       (format nil "Cost provider must be NIL, a non-NIL symbol, or a non-empty string, got ~S."
               provider)))
    (%cost-non-negative-real quantity "Cost quantity")
    (unless (%observability-non-empty-string-p unit)
      (%cost-invalid
       (format nil "Cost unit must be a non-empty string, got ~S." unit)))
    (when (and amount (not (and (realp amount) (>= amount 0))))
      (%cost-invalid
       (format nil "Cost amount must be NIL or a non-negative real, got ~S." amount)))
    (when (and currency (not (%observability-non-empty-string-p currency)))
      (%cost-invalid
       (format nil "Cost currency must be NIL or a non-empty string, got ~S."
               currency)))
    (when (and pricing-version
               (not (%observability-non-empty-string-p pricing-version)))
      (%cost-invalid
       (format nil "Cost pricing-version must be NIL or a non-empty string, got ~S."
               pricing-version)))
    (unless (member calculation-source +cost-calculation-sources+ :test #'eq)
      (%cost-invalid
       (format nil "Cost calculation-source must be one of ~S, got ~S."
               +cost-calculation-sources+ calculation-source)))
    (when (and timestamp (not (realp timestamp)))
      (%cost-invalid
       (format nil "Cost timestamp must be NIL or a real, got ~S." timestamp)))
    (let ((normalized-metadata
            (%observability-validate-safe-plist
             metadata "Cost metadata" #'%cost-invalid)))
      (make-instance 'cost-record
                     :id (%cost-validate-id effective-id "Cost id")
                     :run-id (%cost-validate-id run-id "Cost run-id")
                     :operation-id (if (and operation-id (stringp operation-id))
                                       (copy-seq operation-id)
                                       operation-id)
                     :cost-type cost-type
                     :provider (if (stringp provider) (copy-seq provider) provider)
                     :quantity quantity
                     :unit (copy-seq unit)
                     :amount amount
                     :currency (and currency (copy-seq currency))
                     :pricing-version (and pricing-version (copy-seq pricing-version))
                     :calculation-source calculation-source
                     :timestamp (or timestamp (platform-universal-time))
                     :metadata normalized-metadata))))

(defun cost-record-operation-id (record)
  "Return RECORD's operation id, or NIL."
  (check-type record cost-record)
  (let ((value (%cost-record-operation-id record)))
    (if (stringp value) (copy-seq value) value)))

(defun cost-record-provider (record)
  "Return RECORD's provider, or NIL."
  (check-type record cost-record)
  (let ((value (%cost-record-provider record)))
    (if (stringp value) (copy-seq value) value)))

(defun cost-record-amount (record)
  "Return RECORD's amount, or NIL when unavailable."
  (check-type record cost-record)
  (%cost-record-amount record))

(defun cost-record-currency (record)
  "Return RECORD's currency, or NIL."
  (check-type record cost-record)
  (let ((value (%cost-record-currency record)))
    (and value (copy-seq value))))

(defun cost-record-pricing-version (record)
  "Return RECORD's pricing version, or NIL."
  (check-type record cost-record)
  (let ((value (%cost-record-pricing-version record)))
    (and value (copy-seq value))))

(defun cost-record-metadata (record)
  "Return a fresh copy of RECORD's metadata plist."
  (check-type record cost-record)
  (%observability-copy-data (%cost-record-metadata record)))

(defun cost-record-data (record)
  "Return a portable safe plist representation of RECORD."
  (check-type record cost-record)
  (list :id (cost-record-id record)
        :run-id (cost-record-run-id record)
        :operation-id (cost-record-operation-id record)
        :cost-type (cost-record-type record)
        :provider (cost-record-provider record)
        :quantity (cost-record-quantity record)
        :unit (cost-record-unit record)
        :amount (cost-record-amount record)
        :currency (cost-record-currency record)
        :pricing-version (cost-record-pricing-version record)
        :calculation-source (cost-record-calculation-source record)
        :timestamp (cost-record-timestamp record)
        :metadata (cost-record-metadata record)))

(defun cost-record-from-data (data)
  "Build a validated COST-RECORD from portable plist DATA."
  (unless (%observability-plist-p data)
    (%cost-invalid
     (format nil "Cost record data must be a plist, got ~S." data)))
  (make-cost-record
   :id (getf data :id)
   :run-id (getf data :run-id)
   :operation-id (getf data :operation-id nil)
   :cost-type (getf data :cost-type)
   :provider (getf data :provider nil)
   :quantity (getf data :quantity)
   :unit (getf data :unit)
   :amount (getf data :amount nil)
   :currency (getf data :currency nil)
   :pricing-version (getf data :pricing-version nil)
   :calculation-source (getf data :calculation-source)
   :timestamp (getf data :timestamp nil)
   :metadata (getf data :metadata nil)))

(defun cost-record-attributes (record)
  "Return a deterministic plist of telemetry span attributes for RECORD."
  (check-type record cost-record)
  (let ((cost-type (cost-record-type record))
        (source (cost-record-calculation-source record)))
    (list :ailisp_harness.cost.id (cost-record-id record)
          :ailisp_harness.cost.run_id (cost-record-run-id record)
          :ailisp_harness.cost.operation_id (cost-record-operation-id record)
          :ailisp_harness.cost.type (string-downcase (symbol-name cost-type))
          :ailisp_harness.cost.provider (cost-record-provider record)
          :ailisp_harness.cost.quantity (cost-record-quantity record)
          :ailisp_harness.cost.unit (cost-record-unit record)
          :ailisp_harness.cost.amount (cost-record-amount record)
          :ailisp_harness.cost.currency (cost-record-currency record)
          :ailisp_harness.cost.pricing_version
          (cost-record-pricing-version record)
          :ailisp_harness.cost.calculation_source
          (string-downcase (symbol-name source)))))

(defclass cost-hook ()
  ((id :initarg :id :initform :cost-hook :reader cost-hook-id))
  (:documentation "Base protocol class for execution cost collection hooks.

Hooks receive the info plist built by COLLECT-COST-RECORDS and return NIL, a
COST-RECORD or plist, or a list of them."))

(defmethod initialize-instance :after ((hook cost-hook) &key)
  (unless (or (and (cost-hook-id hook) (symbolp (cost-hook-id hook)))
              (%observability-non-empty-string-p (cost-hook-id hook)))
    (%observability-hook-invalid
     (format nil "Cost hook id must be a non-nil symbol or non-empty string, got ~S."
             (cost-hook-id hook)))))

(defgeneric apply-cost-hook (hook info)
  (:documentation "Apply COST-HOOK to event INFO and return cost record data."))

(defmethod apply-cost-hook ((hook cost-hook) info)
  (declare (ignore hook info))
  (%observability-hook-invalid
   "Cost hook does not implement APPLY-COST-HOOK."))

(defclass function-cost-hook (cost-hook)
  ((function :initarg :function :reader function-cost-hook-function))
  (:documentation "Cost hook delegating to a function of one event info plist."))

(defun make-function-cost-hook (function &key (id :cost-hook))
  "Create a function-backed COST-HOOK."
  (make-instance 'function-cost-hook
                 :id (%observability-normalize-hook-id id :cost-hook)
                 :function (%observability-function
                            function "Cost hook" #'%observability-hook-invalid)))

(defmethod apply-cost-hook ((hook function-cost-hook) info)
  (funcall (function-cost-hook-function hook) info))

(defun normalize-cost-hooks (hooks)
  "Validate HOOKS and return a list of cost hook objects."
  (unless (%observability-proper-list-p hooks)
    (%observability-hook-invalid
     (format nil "Cost hooks must be a proper list, got ~S." hooks)))
  (mapcar (lambda (hook)
            (cond
              ((typep hook 'cost-hook) hook)
              ((%observability-callable-p hook)
               (make-function-cost-hook hook))
              (t (%observability-hook-invalid
                  (format nil "Cost hook must be a function, fbound symbol, or COST-HOOK, got ~S."
                          hook)))))
          hooks))

(defun %coerce-cost-result (value hook)
  (cond
    ((null value) nil)
    ((typep value 'cost-record) (list value))
    ((%observability-plist-p value)
     (list (cost-record-from-data value)))
    ((%observability-proper-list-p value)
     (mapcar (lambda (item)
               (cond
                 ((typep item 'cost-record) item)
                 ((%observability-plist-p item)
                  (cost-record-from-data item))
                 (t (%observability-hook-invalid
                     (format nil "Cost hook ~S returned an invalid record entry ~S."
                             (if (typep hook 'cost-hook)
                                 (cost-hook-id hook)
                                 hook)
                             item)))))
             value))
    (t (%observability-hook-invalid
        (format nil "Cost hook ~S returned an invalid result ~S."
                (if (typep hook 'cost-hook)
                    (cost-hook-id hook)
                    hook)
                value)))))

(defun collect-cost-records (events &key hooks session-id)
  "Collect cost records from session EVENTS using explicit HOOKS.

EVENTS is a proper list of session events; HOOKS is a list of COST-HOOK
objects, functions, or fbound symbols. Returns records in event order and
hook order without global state."
  (unless (%observability-proper-list-p events)
    (error 'observability-error
           :reason (format nil "Cost events must be a proper list, got ~S."
                           events)))
  (%observability-validate-session-id
   session-id (lambda (reason) (error 'observability-error :reason reason)))
  (let ((normalized-hooks (normalize-cost-hooks hooks))
        (records '()))
    (dolist (event events (nreverse records))
      (let* ((encoded (encode-session-event event))
             (info (%observability-event-info event encoded session-id)))
        (dolist (hook normalized-hooks)
          (dolist (record (%coerce-cost-result
                           (apply-cost-hook hook info) hook))
            (push record records)))))))

(defun aggregate-cost-records (records &key run-id)
  "Aggregate validated COST-RECORDs, optionally filtered to RUN-ID.

Returns a deterministic plist with record count, amount totals by currency,
and record counts by cost type. Records with NIL amount still count but do not
contribute to totals; an empty currency key groups uncategorized amounts."
  (unless (%observability-proper-list-p records)
    (error 'observability-error
           :reason (format nil "Cost records must be a proper list, got ~S."
                           records)))
  (let ((selected (if run-id
                      (remove-if-not (lambda (record)
                                       (equal run-id (cost-record-run-id record)))
                                     records)
                      records))
        (amounts (make-hash-table :test #'equal))
        (counts (make-hash-table :test #'eq))
        (count 0))
    (dolist (record selected)
      (unless (typep record 'cost-record)
        (%cost-invalid
         (format nil "Expected COST-RECORD, got ~S." record)))
      (incf count)
      (let ((type (cost-record-type record)))
        (setf (gethash type counts) (1+ (gethash type counts 0))))
      (let ((amount (cost-record-amount record)))
        (when amount
          (let ((currency (or (cost-record-currency record) "")))
            (setf (gethash currency amounts)
                  (+ (gethash currency amounts 0) amount))))))
    (list :run-id run-id
          :record-count count
          :amount-by-currency
          (sort (loop for currency being the hash-keys of amounts
                        using (hash-value total)
                      collect (cons currency total))
                #'string< :key #'car)
          :count-by-type
          (sort (loop for type being the hash-keys of counts
                        using (hash-value total)
                      collect (cons type total))
                #'string< :key (lambda (entry) (symbol-name (car entry)))))))
