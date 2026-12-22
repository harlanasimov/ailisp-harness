(in-package #:lisp-harness.observability)

;;; Optional OTLP/HTTP exporter bridge for the generic telemetry collector model

(defclass <otlp-telemetry-exporter> ()
  ((exporter :initarg :exporter :reader otlp-telemetry-exporter-exporter))
  (:documentation "Optional telemetry exporter bridge that posts collector spans, metrics, and logs using OTLP/HTTP JSON."))

(defun make-otlp-telemetry-exporter (&rest options &key exporter &allow-other-keys)
  "Create an <OTLP-TELEMETRY-EXPORTER> wrapping EXPORTER or a new OTLP exporter.

When EXPORTER is NIL, remaining OTLP keyword options are passed to MAKE-OTLP-EXPORTER."
  (let* ((otlp-options (copy-list options))
         (_ (remf otlp-options :exporter))
         (effective (or exporter
                        (apply #'make-otlp-exporter otlp-options))))
    (declare (ignore _))
    (check-type effective <otlp-exporter>)
    (make-instance '<otlp-telemetry-exporter> :exporter effective)))

(defun %otlp-telemetry-universal-time-ns (universal-time)
  (let ((ut (or universal-time 0)))
    (format nil "~D"
            (max 0 (* (+ (- ut 2208988800) 0) 1000000000)))))

(defun %otlp-telemetry-attribute-key (key)
  (string-downcase
   (cond
     ((symbolp key) (symbol-name key))
     ((stringp key) key)
     (t (princ-to-string key)))))

(defun %otlp-telemetry-attribute-array (attributes)
  (let ((entries '()))
    (loop for (key value) on attributes by #'cddr
          when (not (null value))
            do (push (%attribute (%otlp-telemetry-attribute-key key) value)
                     entries))
    (make-json-array (nreverse entries))))

(defun %otlp-telemetry-status (status)
  (case status
    (:ok (make-json-object (list (cons "code" 1))))
    (:unset (make-json-object (list (cons "code" 0))))
    (otherwise
     (make-json-object
      (list (cons "code" 2)
            (cons "message"
                  (string-downcase (symbol-name (or status :error)))))))))

(defun %otlp-telemetry-span-kind (kind)
  (case kind
    (:client 3)
    (:server 2)
    (:producer 4)
    (:consumer 5)
    (otherwise 1)))

(defun %otlp-telemetry-span-object (span)
  (let* ((context (getf span :context))
         (trace-id (or (getf span :trace-id)
                       (and context (getf context :trace-id))
                       "00000000000000000000000000000000"))
         (span-id (or (getf span :span-id)
                      (and context (getf context :span-id))
                      "0000000000000001"))
         (parent-span-id (or (getf span :parent-span-id)
                             (and context (getf context :parent-span-id))))
         (attributes (getf span :attributes))
         (start-ut (getf span :start-universal-time))
         (end-ut (or (getf span :end-universal-time) start-ut)))
    (make-json-object
     (append
      (list (cons "traceId" trace-id)
            (cons "spanId" span-id))
      (when parent-span-id
        (list (cons "parentSpanId" parent-span-id)))
      (list (cons "name" (or (getf span :name) "unknown"))
            (cons "kind" (%otlp-telemetry-span-kind (getf span :kind)))
            (cons "startTimeUnixNano"
                  (%otlp-telemetry-universal-time-ns start-ut))
            (cons "endTimeUnixNano"
                  (%otlp-telemetry-universal-time-ns end-ut))
            (cons "attributes"
                  (%otlp-telemetry-attribute-array attributes))
            (cons "status" (%otlp-telemetry-status (getf span :status :unset))))))))

(defun otlp-telemetry-span-payload (exporter spans)
  "Return an OTLP/HTTP JSON trace payload for collected SPAN plists."
  (check-type exporter <otlp-exporter>)
  (unless (and (listp spans) (handler-case (progn (length spans) t)
                               (type-error () nil)))
    (%invalid "OTLP telemetry spans must be a proper list."))
  (let ((spans (mapcar (lambda (span)
                         (if (typep span '<telemetry-span>)
                             (telemetry-span-data span)
                             span))
                       spans)))
    (make-json-object
     (list
      (cons "resourceSpans"
            (make-json-array
             (list
              (make-json-object
               (list
                (cons "resource" (%otlp-resource exporter))
                (cons "scopeSpans"
                      (make-json-array
                       (list
                        (make-json-object
                         (list
                          (cons "scope"
                                (%telemetry-scope-object exporter "telemetry.traces"))
                          (cons "spans"
                                (make-json-array
                                 (mapcar #'%otlp-telemetry-span-object spans)))))))))))))))))

(defun %otlp-telemetry-metric-object (metric)
  (let* ((name (or (getf metric :name) "unknown"))
         (kind (getf metric :kind :counter))
         (value (or (getf metric :value) 0))
         (unit (or (getf metric :unit) ""))
         (timestamp (or (getf metric :timestamp-universal-time) 0))
         (point (make-json-object
                 (append
                  (list (cons "timeUnixNano"
                              (%otlp-telemetry-universal-time-ns timestamp))
                        (cons "attributes"
                              (%otlp-telemetry-attribute-array
                               (getf metric :attributes))))
                  (if (integerp value)
                      (list (cons "asInt" (format nil "~D" value)))
                      (list (cons "asDouble" value)))))))
    (make-json-object
     (list
      (cons "name" name)
      (cons "unit" unit)
      (if (eq kind :counter)
          (cons "sum"
                (make-json-object
                 (list (cons "dataPoints" (make-json-array (list point)))
                       (cons "aggregationTemporality" 1)
                       (cons "isMonotonic" t))))
          (cons "gauge"
                (make-json-object
                 (list (cons "dataPoints" (make-json-array (list point)))))))))))

(defun otlp-telemetry-metrics-payload (exporter metrics)
  "Return an OTLP/HTTP JSON metrics payload for collected METRIC plists."
  (check-type exporter <otlp-exporter>)
  (unless (and (listp metrics) (handler-case (progn (length metrics) t)
                                 (type-error () nil)))
    (%invalid "OTLP telemetry metrics must be a proper list."))
  (let ((metrics (mapcar (lambda (metric)
                           (if (typep metric '<telemetry-metric>)
                               (telemetry-metric-data metric)
                               metric))
                         metrics)))
    (make-json-object
     (list
      (cons "resourceMetrics"
            (make-json-array
             (list
              (make-json-object
               (list
                (cons "resource" (%otlp-resource exporter))
                (cons "scopeMetrics"
                      (make-json-array
                       (list
                        (make-json-object
                         (list
                          (cons "scope"
                                (%telemetry-scope-object exporter "telemetry.metrics"))
                          (cons "metrics"
                                (make-json-array
                                 (mapcar #'%otlp-telemetry-metric-object metrics)))))))))))))))))

(defun %otlp-telemetry-log-object (record)
  (let* ((context (getf record :context))
         (level (string-upcase (symbol-name (or (getf record :level) :info))))
         (attributes (getf record :attributes))
         (context-attributes
           (when context
             (list :trace.id (getf context :trace-id)
                   :trace.span.id (getf context :span-id)
                   :correlation.id (getf context :correlation-id)
                   :session.id (getf context :session-id)))))
    (make-json-object
     (list
      (cons "timeUnixNano"
            (%otlp-telemetry-universal-time-ns
             (getf record :timestamp-universal-time)))
      (cons "severityText" level)
      (cons "body"
            (make-json-object
             (list (cons "stringValue" (or (getf record :message) "")))))
      (cons "attributes"
            (%otlp-telemetry-attribute-array
             (append attributes context-attributes)))))))

(defun otlp-telemetry-logs-payload (exporter logs)
  "Return an OTLP/HTTP JSON log payload for collected telemetry LOG plists."
  (check-type exporter <otlp-exporter>)
  (unless (and (listp logs) (handler-case (progn (length logs) t)
                              (type-error () nil)))
    (%invalid "OTLP telemetry logs must be a proper list."))
  (let ((logs (mapcar (lambda (record)
                        (if (typep record '<telemetry-log>)
                            (telemetry-log-data record)
                            record))
                      logs)))
    (make-json-object
     (list
      (cons "resourceLogs"
            (make-json-array
             (list
              (make-json-object
               (list
                (cons "resource" (%otlp-resource exporter))
                (cons "scopeLogs"
                      (make-json-array
                       (list
                        (make-json-object
                         (list
                          (cons "scope"
                                (%telemetry-scope-object exporter "telemetry.logs"))
                          (cons "logRecords"
                                (make-json-array
                                 (mapcar #'%otlp-telemetry-log-object logs)))))))))))))))))

(defun %otlp-telemetry-logs-endpoint (exporter)
  (let ((endpoint (otlp-exporter-endpoint exporter)))
    (let ((position (search "/v1/" endpoint)))
      (if position
          (concatenate 'string (subseq endpoint 0 position) "/v1/logs")
          (%derive-signal-endpoint endpoint "logs")))))

(defun %otlp-telemetry-export-batches (exporter records payload-builder endpoint signal)
  (let* ((effective-exporter (otlp-telemetry-exporter-exporter exporter))
         (batch-size (otlp-exporter-max-records-per-request effective-exporter))
         (batches (%batches records batch-size))
         (requests 0))
    (dolist (batch batches)
      (%otlp-post effective-exporter
                  (json-encode (funcall payload-builder effective-exporter batch))
                  :endpoint endpoint)
      (incf requests))
    (list :ok t
          :signal signal
          :exported-records (length records)
          :requests requests
          :endpoint endpoint)))

(defun otlp-export-collected-spans (exporter spans)
  "Export collected telemetry SPAN plists through EXPORTER."
  (check-type exporter <otlp-exporter>)
  (%otlp-telemetry-export-batches
   (make-otlp-telemetry-exporter :exporter exporter)
   spans #'otlp-telemetry-span-payload
   (otlp-exporter-traces-endpoint exporter)
   :traces))

(defun otlp-export-collected-metrics (exporter metrics)
  "Export collected telemetry METRIC plists through EXPORTER."
  (check-type exporter <otlp-exporter>)
  (%otlp-telemetry-export-batches
   (make-otlp-telemetry-exporter :exporter exporter)
   metrics #'otlp-telemetry-metrics-payload
   (otlp-exporter-metrics-endpoint exporter)
   :metrics))

(defun otlp-export-collected-logs (exporter logs)
  "Export collected telemetry LOG plists through EXPORTER."
  (check-type exporter <otlp-exporter>)
  (%otlp-telemetry-export-batches
   (make-otlp-telemetry-exporter :exporter exporter)
   logs #'otlp-telemetry-logs-payload
   (%otlp-telemetry-logs-endpoint exporter)
   :logs))

(defmethod initialize-telemetry-exporter ((exporter <otlp-telemetry-exporter>) collector)
  (declare (ignore collector))
  exporter)

(defmethod export-telemetry-spans ((exporter <otlp-telemetry-exporter>) spans
                                   &key collector)
  (declare (ignore collector))
  (%otlp-telemetry-export-batches
   exporter spans #'otlp-telemetry-span-payload
   (otlp-exporter-traces-endpoint (otlp-telemetry-exporter-exporter exporter))
   :traces))

(defmethod export-telemetry-metrics ((exporter <otlp-telemetry-exporter>) metrics
                                     &key collector)
  (declare (ignore collector))
  (%otlp-telemetry-export-batches
   exporter metrics #'otlp-telemetry-metrics-payload
   (otlp-exporter-metrics-endpoint (otlp-telemetry-exporter-exporter exporter))
   :metrics))

(defmethod export-telemetry-logs ((exporter <otlp-telemetry-exporter>) logs
                                  &key collector)
  (declare (ignore collector))
  (%otlp-telemetry-export-batches
   exporter logs #'otlp-telemetry-logs-payload
   (%otlp-telemetry-logs-endpoint (otlp-telemetry-exporter-exporter exporter))
   :logs))

(defmethod telemetry-exporter-health ((exporter <otlp-telemetry-exporter>))
  (let ((wrapped (otlp-telemetry-exporter-exporter exporter)))
    (list :ok t
          :type :otlp-telemetry-exporter
          :transport (type-of (otlp-exporter-transport wrapped))
          :endpoint (otlp-exporter-endpoint wrapped)
          :traces-endpoint (otlp-exporter-traces-endpoint wrapped)
          :metrics-endpoint (otlp-exporter-metrics-endpoint wrapped))))

(defmethod dispose-telemetry-exporter ((exporter <otlp-telemetry-exporter>))
  (declare (ignore exporter))
  t)
