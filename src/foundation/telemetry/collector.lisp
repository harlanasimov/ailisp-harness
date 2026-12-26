(in-package #:ailh-telemetry)

(defvar *telemetry-collector* nil
  "Dynamically bindable default telemetry collector used by instrumentation helper calls.")

(defgeneric initialize-telemetry-exporter (exporter collector)
  (:documentation "Initialize EXPORTER for COLLECTOR and return EXPORTER."))
(defgeneric export-telemetry-spans (exporter spans &key collector)
  (:documentation "Export SPANS through EXPORTER; return an exporter-specific summary."))
(defgeneric export-telemetry-metrics (exporter metrics &key collector)
  (:documentation "Export METRICS through EXPORTER; return an exporter-specific summary."))
(defgeneric export-telemetry-logs (exporter logs &key collector)
  (:documentation "Export LOGS through EXPORTER; return an exporter-specific summary."))
(defgeneric telemetry-exporter-health (exporter)
  (:documentation "Return a safe health plist for EXPORTER."))
(defgeneric dispose-telemetry-exporter (exporter)
  (:documentation "Dispose resources held by EXPORTER."))

(defclass telemetry-exporter ()
  ((id :initarg :id :reader telemetry-exporter-id)
   (type :initarg :type :initform :custom :reader telemetry-exporter-type)
   (configuration :initarg :configuration :initform nil
                  :reader telemetry-exporter-configuration))
  (:documentation "Optional telemetry exporter base class; exporters may also be plain objects implementing the generic protocol."))

(defclass telemetry-collector ()
  ((id :initarg :id :initform "telemetry-collector" :reader telemetry-collector-id)
   (max-spans :initarg :max-spans :initform 1024 :reader telemetry-collector-max-spans)
   (max-metrics :initarg :max-metrics :initform 4096 :reader telemetry-collector-max-metrics)
   (max-logs :initarg :max-logs :initform 1024 :reader telemetry-collector-max-logs)
   (exporters :initarg :exporters :initform nil :accessor telemetry-collector-exporters)
   (spans :initform nil :accessor %telemetry-collector-spans)
   (metrics :initform nil :accessor %telemetry-collector-metrics)
   (logs :initform nil :accessor %telemetry-collector-logs)
   (dropped-spans :initform 0 :accessor %telemetry-collector-dropped-spans)
   (dropped-metrics :initform 0 :accessor %telemetry-collector-dropped-metrics)
   (dropped-logs :initform 0 :accessor %telemetry-collector-dropped-logs)
   (export-errors :initform 0 :accessor %telemetry-collector-export-errors)
   (last-export-summary :initform nil :accessor %telemetry-collector-last-export-summary)
   (closed-p :initform nil :accessor telemetry-collector-closed-p)
   (lock :initform (make-lock :name "telemetry-collector")
         :reader %telemetry-collector-lock))
  (:documentation "Bounded in-process telemetry collector with optional exporters."))

(defun %positive-count (value description)
  (unless (and (integerp value) (plusp value))
    (%invalid (format nil "~A must be a positive integer, got ~S." description value)))
  value)

(defun make-telemetry-collector (&key (id "telemetry-collector")
                                      (max-spans 1024)
                                      (max-metrics 4096)
                                      (max-logs 1024)
                                      exporters)
  "Create a bounded telemetry collector. EXPORTERS are optional objects implementing the exporter generic protocol."
  (unless (and (stringp id) (plusp (length id)))
    (%invalid "Telemetry collector id must be a non-empty string."))
  (%positive-count max-spans "Collector max-spans")
  (%positive-count max-metrics "Collector max-metrics")
  (%positive-count max-logs "Collector max-logs")
  (let ((collector (make-instance 'telemetry-collector
                                  :id id
                                  :max-spans max-spans
                                  :max-metrics max-metrics
                                  :max-logs max-logs
                                  :exporters (copy-list exporters))))
    (dolist (exporter exporters)
      (initialize-telemetry-exporter exporter collector))
    collector))

(defun telemetry-collector-spans (collector)
  "Return a snapshot list of collected spans in chronological order."
  (check-type collector telemetry-collector)
  (with-lock ((%telemetry-collector-lock collector))
    (mapcar #'telemetry-span-data (reverse (%telemetry-collector-spans collector)))))

(defun telemetry-collector-metrics (collector)
  "Return a snapshot list of collected metric samples in chronological order."
  (check-type collector telemetry-collector)
  (with-lock ((%telemetry-collector-lock collector))
    (mapcar #'telemetry-metric-data (reverse (%telemetry-collector-metrics collector)))))

(defun telemetry-collector-logs (collector)
  "Return a snapshot list of collected log records in chronological order."
  (check-type collector telemetry-collector)
  (with-lock ((%telemetry-collector-lock collector))
    (mapcar #'telemetry-log-data (reverse (%telemetry-collector-logs collector)))))

(defun telemetry-collector-record-span (collector span)
  "Record SPAN if the bounded span buffer has capacity; return SPAN or NIL."
  (check-type collector telemetry-collector)
  (check-type span telemetry-span)
  (with-lock ((%telemetry-collector-lock collector))
    (cond
      ((telemetry-collector-closed-p collector) nil)
      ((>= (length (%telemetry-collector-spans collector))
           (telemetry-collector-max-spans collector))
       (incf (%telemetry-collector-dropped-spans collector))
       nil)
      (t
       (push span (%telemetry-collector-spans collector))
       span))))

(defun telemetry-collector-record-metric (collector metric)
  "Record METRIC if the bounded metric buffer has capacity; return METRIC or NIL."
  (check-type collector telemetry-collector)
  (check-type metric telemetry-metric)
  (with-lock ((%telemetry-collector-lock collector))
    (cond
      ((telemetry-collector-closed-p collector) nil)
      ((>= (length (%telemetry-collector-metrics collector))
           (telemetry-collector-max-metrics collector))
       (incf (%telemetry-collector-dropped-metrics collector))
       nil)
      (t
       (push metric (%telemetry-collector-metrics collector))
       metric))))

(defun telemetry-collector-record-log (collector record)
  "Record LOG RECORD if the bounded log buffer has capacity; return RECORD or NIL."
  (check-type collector telemetry-collector)
  (check-type record telemetry-log)
  (with-lock ((%telemetry-collector-lock collector))
    (cond
      ((telemetry-collector-closed-p collector) nil)
      ((>= (length (%telemetry-collector-logs collector))
           (telemetry-collector-max-logs collector))
       (incf (%telemetry-collector-dropped-logs collector))
       nil)
      (t
       (push record (%telemetry-collector-logs collector))
       record))))

(defun telemetry-collector-clear (collector)
  "Clear buffered records and return COLLECTOR."
  (check-type collector telemetry-collector)
  (with-lock ((%telemetry-collector-lock collector))
    (setf (%telemetry-collector-spans collector) nil
          (%telemetry-collector-metrics collector) nil
          (%telemetry-collector-logs collector) nil))
  collector)

(defun telemetry-collector-drop-counts (collector)
  "Return a plist of dropped record counters."
  (check-type collector telemetry-collector)
  (with-lock ((%telemetry-collector-lock collector))
    (list :spans (%telemetry-collector-dropped-spans collector)
          :metrics (%telemetry-collector-dropped-metrics collector)
          :logs (%telemetry-collector-dropped-logs collector))))

(defun telemetry-collector-health (collector)
  "Return a safe health plist for COLLECTOR."
  (check-type collector telemetry-collector)
  (with-lock ((%telemetry-collector-lock collector))
    (list :ok (not (telemetry-collector-closed-p collector))
          :id (telemetry-collector-id collector)
          :closed-p (telemetry-collector-closed-p collector)
          :span-count (length (%telemetry-collector-spans collector))
          :metric-count (length (%telemetry-collector-metrics collector))
          :log-count (length (%telemetry-collector-logs collector))
          :max-spans (telemetry-collector-max-spans collector)
          :max-metrics (telemetry-collector-max-metrics collector)
          :max-logs (telemetry-collector-max-logs collector)
          :dropped (list :spans (%telemetry-collector-dropped-spans collector)
                         :metrics (%telemetry-collector-dropped-metrics collector)
                         :logs (%telemetry-collector-dropped-logs collector))
          :export-errors (%telemetry-collector-export-errors collector)
          :exporter-count (length (telemetry-collector-exporters collector)))))

(defun telemetry-collector-flush (collector)
  "Flush buffered telemetry to configured exporters, catching exporter errors."
  (check-type collector telemetry-collector)
  (let (spans metrics logs exporters)
    (with-lock ((%telemetry-collector-lock collector))
      (when (telemetry-collector-closed-p collector)
        (return-from telemetry-collector-flush
          (list :ok nil :flushed-p nil :reason :collector-closed)))
      (setf spans (reverse (%telemetry-collector-spans collector))
            metrics (reverse (%telemetry-collector-metrics collector))
            logs (reverse (%telemetry-collector-logs collector))
            exporters (copy-list (telemetry-collector-exporters collector))))
    (let ((results '())
          (errors 0))
      (dolist (exporter exporters)
        (handler-case
            (let ((span-result (when spans
                                 (export-telemetry-spans exporter spans
                                                         :collector collector)))
                  (metric-result (when metrics
                                   (export-telemetry-metrics exporter metrics
                                                             :collector collector)))
                  (log-result (when logs
                                (export-telemetry-logs exporter logs
                                                      :collector collector))))
              (push (list :exporter exporter
                          :ok t
                          :spans span-result
                          :metrics metric-result
                          :logs log-result)
                    results))
          (error (condition)
            (incf errors)
            (with-lock ((%telemetry-collector-lock collector))
              (incf (%telemetry-collector-export-errors collector)))
            (push (list :exporter exporter
                        :ok nil
                        :condition (princ-to-string condition))
                  results))))
      (let ((summary (list :ok (zerop errors)
                           :flushed-p t
                           :span-count (length spans)
                           :metric-count (length metrics)
                           :log-count (length logs)
                           :export-errors errors
                           :results (nreverse results))))
        (with-lock ((%telemetry-collector-lock collector))
          (setf (%telemetry-collector-last-export-summary collector) summary))
        summary))))

(defun telemetry-collector-shutdown (collector)
  "Dispose exporters, mark COLLECTOR closed, and return its final health plist."
  (check-type collector telemetry-collector)
  (let ((exporters (progn
                     (with-lock ((%telemetry-collector-lock collector))
                       (setf (telemetry-collector-closed-p collector) t))
                     (telemetry-collector-exporters collector))))
    (dolist (exporter exporters)
      (ailh-kernel:with-cleanup-errors-ignored
       (dispose-telemetry-exporter exporter)))
    (telemetry-collector-health collector)))

(defun current-telemetry-collector ()
  "Return the dynamically bound telemetry collector, or NIL."
  *telemetry-collector*)

(defmacro with-telemetry-collector ((collector) &body body)
  "Evaluate BODY with COLLECTOR bound as the current telemetry collector."
  `(let ((*telemetry-collector* ,collector))
     ,@body))

(defun record-telemetry-span (span &optional collector)
  "Record SPAN to COLLECTOR (or the dynamically bound collector) and return SPAN."
  (check-type span telemetry-span)
  (let ((target (or collector (current-telemetry-collector))))
    (when target
      (telemetry-collector-record-span target span)))
  span)

(defun record-telemetry-metric (metric &optional collector)
  "Record METRIC to COLLECTOR (or the dynamically bound collector) and return METRIC."
  (check-type metric telemetry-metric)
  (let ((target (or collector (current-telemetry-collector))))
    (when target
      (telemetry-collector-record-metric target metric)))
  metric)

(defun record-telemetry-log (record &optional collector)
  "Record LOG RECORD to COLLECTOR (or the dynamically bound collector) and return RECORD."
  (check-type record telemetry-log)
  (let ((target (or collector (current-telemetry-collector))))
    (when target
      (telemetry-collector-record-log target record)))
  record)

(defun call-with-telemetry-span (name kind function
                                 &key attributes context collector status error)
  "Call FUNCTION inside a telemetry span, propagating a child correlation context.

Records the finished span to COLLECTOR or the current collector. Re-signals
errors after marking the span :ERROR. Preserves multiple return values."
  (check-type function function)
  (let* ((base-context (or context (current-telemetry-context)
                           (make-telemetry-context)))
         (child-metadata (list :span-name name))
         (child-context (telemetry-context-child
                         base-context
                         :metadata child-metadata
                         :span-id (make-span-id
                                   (list (telemetry-context-trace-id base-context)
                                         (telemetry-context-span-id base-context)
                                         name (platform-now)
                                         attributes (gensym "SPAN")))))
         (span (make-telemetry-span :context child-context
                                    :name name
                                    :kind kind
                                    :attributes attributes
                                    :started-at (platform-now)
                                    :start-universal-time (platform-universal-time)))
         (values nil)
         (failure nil)
         (target (or collector (current-telemetry-collector))))
    (unwind-protect
         (handler-case
             (let ((*telemetry-context* child-context))
               (setf values (multiple-value-list (funcall function))))
           (error (condition)
             (setf failure condition)))
      (finish-telemetry-span
       span
       :status (cond
                 (failure (if (typep failure 'platform-cancelled) :cancelled :error))
                 (status status)
                 (t :ok))
       :error (or error failure))
      (let ((*telemetry-context* child-context))
        (record-telemetry-span span target)))
    (when failure
      (error failure))
    (values-list values)))

(defmacro with-telemetry-span ((name kind &rest options) &body body)
  "Evaluate BODY inside a telemetry span NAME of KIND."
  `(call-with-telemetry-span ,name ,kind (lambda () ,@body) ,@options))
