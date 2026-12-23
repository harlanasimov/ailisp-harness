(in-package #:ailh-observability)

;;; Execution provenance records and collection hooks

(defparameter +provenance-source-types+
  '(:agent-definition :model-definition :prompt :context-snapshot :memory-item
    :tool-definition :tool-result :execution-result :external-document
    :human-input :evaluation-record)
  "Recognized execution provenance source types from RFC-0011.")

(defclass provenance-record ()
  ((id :initarg :id :reader provenance-record-id)
   (run-id :initarg :run-id :reader provenance-record-run-id)
   (source-type :initarg :source-type :reader provenance-record-source-type)
   (source-id :initarg :source-id :reader provenance-record-source-id)
   (source-version :initarg :source-version :initform nil
                   :reader %provenance-record-source-version)
   (content-hash :initarg :content-hash :initform nil
                 :reader %provenance-record-content-hash)
   (parent-references :initarg :parent-references :initform nil
                      :reader %provenance-record-parent-references)
   (trust-level :initarg :trust-level :initform :untrusted
                :reader provenance-record-trust-level)
   (timestamp :initarg :timestamp :initform nil
              :reader provenance-record-timestamp)
   (metadata :initarg :metadata :initform nil
             :reader %provenance-record-metadata))
  (:documentation "Immutable RFC-0011 execution provenance record.

Provenance records link a run to the definitions, context snapshots, tool
results, external documents, and human/evaluation inputs that influenced it."))

(defun %provenance-invalid (reason)
  (error 'invalid-provenance-record :reason reason))

(defun %provenance-validate-id (value description)
  (unless (%observability-identifier-p value)
    (%provenance-invalid
     (format nil "~A must be a non-NIL symbol or non-empty string, got ~S."
             description value)))
  (if (stringp value) (copy-seq value) value))

(defun make-provenance-record (&key id run-id source-type source-id
                                    source-version content-hash parent-references
                                    (trust-level :untrusted) timestamp metadata)
  "Create a validated immutable PROVENANCE-RECORD."
  (let ((effective-id (or id (format nil "provenance-~A" (gensym "PROV-")))))
    (%provenance-validate-id effective-id "Provenance id")
    (%provenance-validate-id run-id "Provenance run-id")
    (unless (member source-type +provenance-source-types+ :test #'eq)
      (%provenance-invalid
       (format nil "Provenance source-type must be one of ~S, got ~S."
               +provenance-source-types+ source-type)))
    (%provenance-validate-id source-id "Provenance source-id")
    (when (and source-version
               (not (%observability-non-empty-string-p source-version)))
      (%provenance-invalid
       (format nil "Provenance source-version must be NIL or a non-empty string, got ~S."
               source-version)))
    (when (and content-hash
               (not (%observability-non-empty-string-p content-hash)))
      (%provenance-invalid
       (format nil "Provenance content-hash must be NIL or a non-empty string, got ~S."
               content-hash)))
    (unless (and (%observability-proper-list-p parent-references)
                 (every #'%observability-identifier-p parent-references))
      (%provenance-invalid
       (format nil "Provenance parent-references must be a list of identifiers, got ~S."
               parent-references)))
    (unless (and trust-level (symbolp trust-level))
      (%provenance-invalid
       (format nil "Provenance trust-level must be a non-NIL symbol, got ~S."
               trust-level)))
    (when (and timestamp (not (realp timestamp)))
      (%provenance-invalid
       (format nil "Provenance timestamp must be NIL or a real, got ~S." timestamp)))
    (let ((normalized-metadata
            (%observability-validate-safe-plist
             metadata "Provenance metadata" #'%provenance-invalid)))
      (make-instance 'provenance-record
                     :id (%provenance-validate-id effective-id "Provenance id")
                     :run-id (%provenance-validate-id run-id "Provenance run-id")
                     :source-type source-type
                     :source-id (%provenance-validate-id source-id "Provenance source-id")
                     :source-version (and source-version (copy-seq source-version))
                     :content-hash (and content-hash (copy-seq content-hash))
                     :parent-references (copy-list parent-references)
                     :trust-level trust-level
                     :timestamp (or timestamp (platform-universal-time))
                     :metadata normalized-metadata))))

(defun provenance-record-source-version (record)
  "Return RECORD's source version, or NIL."
  (check-type record provenance-record)
  (%provenance-record-source-version record))

(defun provenance-record-content-hash (record)
  "Return RECORD's content hash, or NIL."
  (check-type record provenance-record)
  (%provenance-record-content-hash record))

(defun provenance-record-parent-references (record)
  "Return a fresh copy of RECORD's parent provenance references."
  (check-type record provenance-record)
  (copy-list (%provenance-record-parent-references record)))

(defun provenance-record-metadata (record)
  "Return a fresh copy of RECORD's metadata plist."
  (check-type record provenance-record)
  (%observability-copy-data (%provenance-record-metadata record)))

(defun provenance-record-data (record)
  "Return a portable safe plist representation of RECORD."
  (check-type record provenance-record)
  (list :id (provenance-record-id record)
        :run-id (provenance-record-run-id record)
        :source-type (provenance-record-source-type record)
        :source-id (provenance-record-source-id record)
        :source-version (provenance-record-source-version record)
        :content-hash (provenance-record-content-hash record)
        :parent-references (provenance-record-parent-references record)
        :trust-level (provenance-record-trust-level record)
        :timestamp (provenance-record-timestamp record)
        :metadata (provenance-record-metadata record)))

(defun provenance-record-from-data (data)
  "Build a validated PROVENANCE-RECORD from portable plist DATA."
  (unless (%observability-plist-p data)
    (%provenance-invalid
     (format nil "Provenance record data must be a plist, got ~S." data)))
  (make-provenance-record
   :id (getf data :id)
   :run-id (getf data :run-id)
   :source-type (getf data :source-type)
   :source-id (getf data :source-id)
   :source-version (getf data :source-version nil)
   :content-hash (getf data :content-hash nil)
   :parent-references (getf data :parent-references nil)
   :trust-level (getf data :trust-level :untrusted)
   :timestamp (getf data :timestamp nil)
   :metadata (getf data :metadata nil)))

(defun provenance-record-attributes (record)
  "Return a deterministic plist of telemetry span attributes for RECORD."
  (check-type record provenance-record)
  (let ((source-type (provenance-record-source-type record))
        (trust-level (provenance-record-trust-level record)))
    (list :ailisp_harness.provenance.id (provenance-record-id record)
          :ailisp_harness.provenance.run_id (provenance-record-run-id record)
          :ailisp_harness.provenance.source_type
          (string-downcase (symbol-name source-type))
          :ailisp_harness.provenance.source_id (provenance-record-source-id record)
          :ailisp_harness.provenance.source_version
          (provenance-record-source-version record)
          :ailisp_harness.provenance.content_hash
          (provenance-record-content-hash record)
          :ailisp_harness.provenance.trust_level
          (string-downcase (symbol-name trust-level))
          :ailisp_harness.provenance.parent_count
          (length (provenance-record-parent-references record)))))

(defclass provenance-hook ()
  ((id :initarg :id :initform :provenance-hook :reader provenance-hook-id))
  (:documentation "Base protocol class for execution provenance collection hooks.

Hooks receive the info plist built by COLLECT-PROVENANCE-RECORDS and return
NIL, a PROVENANCE-RECORD or plist, or a list of them."))

(defmethod initialize-instance :after ((hook provenance-hook) &key)
  (unless (or (and (provenance-hook-id hook)
                   (symbolp (provenance-hook-id hook)))
              (%observability-non-empty-string-p (provenance-hook-id hook)))
    (%observability-hook-invalid
     (format nil "Provenance hook id must be a non-nil symbol or non-empty string, got ~S."
             (provenance-hook-id hook)))))

(defgeneric apply-provenance-hook (hook info)
  (:documentation "Apply PROVENANCE-HOOK to event INFO and return provenance record data."))

(defmethod apply-provenance-hook ((hook provenance-hook) info)
  (declare (ignore hook info))
  (%observability-hook-invalid
   "Provenance hook does not implement APPLY-PROVENANCE-HOOK."))

(defclass function-provenance-hook (provenance-hook)
  ((function :initarg :function :reader function-provenance-hook-function))
  (:documentation "Provenance hook delegating to a function of one event info plist."))

(defun make-function-provenance-hook (function &key (id :provenance-hook))
  "Create a function-backed PROVENANCE-HOOK."
  (make-instance 'function-provenance-hook
                 :id (%observability-normalize-hook-id id :provenance-hook)
                 :function (%observability-function
                            function "Provenance hook" #'%observability-hook-invalid)))

(defmethod apply-provenance-hook ((hook function-provenance-hook) info)
  (funcall (function-provenance-hook-function hook) info))

(defun normalize-provenance-hooks (hooks)
  "Validate HOOKS and return a list of provenance hook objects."
  (unless (%observability-proper-list-p hooks)
    (%observability-hook-invalid
     (format nil "Provenance hooks must be a proper list, got ~S." hooks)))
  (mapcar (lambda (hook)
            (cond
              ((typep hook 'provenance-hook) hook)
              ((%observability-callable-p hook)
               (make-function-provenance-hook hook))
              (t (%observability-hook-invalid
                  (format nil "Provenance hook must be a function, fbound symbol, or PROVENANCE-HOOK, got ~S."
                          hook)))))
          hooks))

(defun %coerce-provenance-result (value hook)
  (cond
    ((null value) nil)
    ((typep value 'provenance-record) (list value))
    ((%observability-plist-p value)
     (list (provenance-record-from-data value)))
    ((%observability-proper-list-p value)
     (mapcar (lambda (item)
               (cond
                 ((typep item 'provenance-record) item)
                 ((%observability-plist-p item)
                  (provenance-record-from-data item))
                 (t (%observability-hook-invalid
                     (format nil "Provenance hook ~S returned an invalid record entry ~S."
                             (if (typep hook 'provenance-hook)
                                 (provenance-hook-id hook)
                                 hook)
                             item)))))
             value))
    (t (%observability-hook-invalid
        (format nil "Provenance hook ~S returned an invalid result ~S."
                (if (typep hook 'provenance-hook)
                    (provenance-hook-id hook)
                    hook)
                value)))))

(defun collect-provenance-records (events &key hooks session-id)
  "Collect provenance records from session EVENTS using explicit HOOKS.

EVENTS is a proper list of session events; HOOKS is a list of
PROVENANCE-HOOK objects, functions, or fbound symbols. Returns records in
event order and hook order without global state."
  (unless (%observability-proper-list-p events)
    (error 'observability-error
           :reason (format nil "Provenance events must be a proper list, got ~S."
                           events)))
  (%observability-validate-session-id
   session-id (lambda (reason) (error 'observability-error :reason reason)))
  (let ((normalized-hooks (normalize-provenance-hooks hooks))
        (records '()))
    (dolist (event events (nreverse records))
      (let* ((encoded (encode-session-event event))
             (info (%observability-event-info event encoded session-id)))
        (dolist (hook normalized-hooks)
          (dolist (record (%coerce-provenance-result
                           (apply-provenance-hook hook info) hook))
            (push record records)))))))
