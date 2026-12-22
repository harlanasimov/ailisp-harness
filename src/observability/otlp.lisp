(in-package #:lisp-harness.observability)

;;; OTLP/HTTP JSON log exporter

(defun %invalid (reason)
  (error 'invalid-otlp-config :reason reason))

(defun %validate-endpoint (endpoint)
  (unless (and (stringp endpoint)
               (plusp (length endpoint))
               (or (uiop:string-prefix-p "http://" endpoint)
                   (uiop:string-prefix-p "https://" endpoint))
               (not (position #\Space endpoint))
               (not (position #\Tab endpoint))
               (not (position #\Newline endpoint))
               (not (position #\Return endpoint))
               (not (position #\Null endpoint)))
    (%invalid (format nil "OTLP endpoint must be an absolute HTTP(S) URL, got ~S." endpoint)))
  endpoint)

(defun %validate-headers (headers)
  (let ((entries (or headers '())))
    (unless (and (listp entries)
                 (handler-case (progn (length entries) t)
                   (type-error () nil)))
      (%invalid "OTLP headers must be an alist of (STRING . STRING)."))
    (dolist (entry entries)
      (unless (and (consp entry)
                   (stringp (car entry))
                   (plusp (length (car entry)))
                   (stringp (cdr entry))
                   (not (position #\Newline (car entry)))
                   (not (position #\Return (car entry)))
                   (not (position #\Newline (cdr entry)))
                   (not (position #\Return (cdr entry))))
        (%invalid (format nil "Invalid OTLP header entry ~S." entry))))
    (mapcar (lambda (entry) (cons (copy-seq (car entry)) (copy-seq (cdr entry))))
            entries)))

(defun %derive-signal-endpoint (endpoint signal)
  (let* ((suffix "/v1/logs")
         (suffix-length (length suffix))
         (endpoint-length (length endpoint)))
    (if (and (>= endpoint-length suffix-length)
             (string= suffix (subseq endpoint (- endpoint-length suffix-length))))
        (concatenate 'string
                     (subseq endpoint 0 (- endpoint-length suffix-length))
                     "/v1/" signal)
        (concatenate 'string
                     (string-right-trim '(#\/) endpoint)
                     "/v1/" signal))))

(defclass <otlp-exporter> ()
  ((endpoint :initarg :endpoint :reader otlp-exporter-endpoint)
   (traces-endpoint :initarg :traces-endpoint
                    :reader %otlp-exporter-traces-endpoint-slot)
   (metrics-endpoint :initarg :metrics-endpoint
                     :reader %otlp-exporter-metrics-endpoint-slot)
   (headers :initarg :headers :initform nil :reader %otlp-exporter-headers)
   (transport :initarg :transport :reader otlp-exporter-transport)
   (service-name :initarg :service-name :reader otlp-exporter-service-name)
   (scope-name :initarg :scope-name :reader otlp-exporter-scope-name)
   (service-version :initarg :service-version :reader otlp-exporter-service-version)
   (timeout :initarg :timeout :reader otlp-exporter-timeout)
   (max-records-per-request :initarg :max-records-per-request
                            :reader otlp-exporter-max-records-per-request)
   (timestamp-function :initarg :timestamp-function
                       :initform nil
                       :reader %otlp-exporter-timestamp-function))
  (:documentation "OTLP/HTTP JSON log/trace/metric exporter configuration."))

(defun make-otlp-exporter (&key endpoint headers transport
                                 traces-endpoint metrics-endpoint
                                 (service-name "lisp-harness")
                                 (scope-name "lisp-harness.session")
                                 (service-version +lisp-harness-version+)
                                 (timeout 10)
                                 (max-records-per-request 100)
                                 timestamp-function)
  "Create and validate an <OTLP-EXPORTER>."
  (unless (and (stringp service-name) (plusp (length service-name)))
    (%invalid "OTLP service name must be a non-empty string."))
  (unless (and (stringp scope-name) (plusp (length scope-name)))
    (%invalid "OTLP scope name must be a non-empty string."))
  (unless (and (stringp service-version) (plusp (length service-version)))
    (%invalid "OTLP service version must be a non-empty string."))
  (unless (and (realp timeout) (plusp timeout))
    (%invalid (format nil "OTLP timeout must be a positive real, got ~S." timeout)))
  (unless (and (integerp max-records-per-request)
               (plusp max-records-per-request))
    (%invalid (format nil "OTLP max-records-per-request must be a positive integer, got ~S."
                      max-records-per-request)))
  (when (and timestamp-function (not (functionp timestamp-function)))
    (%invalid "OTLP timestamp-function must be NIL or a function."))
  (let* ((validated-endpoint (%validate-endpoint endpoint))
         (effective-transport
           (or transport
               (make-curl-http-transport)))
         (validated-traces
           (%validate-endpoint
            (if traces-endpoint
                traces-endpoint
                (%derive-signal-endpoint validated-endpoint "traces"))))
         (validated-metrics
           (%validate-endpoint
            (if metrics-endpoint
                metrics-endpoint
                (%derive-signal-endpoint validated-endpoint "metrics")))))
    (unless (typep effective-transport '<http-transport>)
      (%invalid "OTLP transport must be NIL or an <HTTP-TRANSPORT>."))
    (make-instance '<otlp-exporter>
                   :endpoint validated-endpoint
                   :traces-endpoint validated-traces
                   :metrics-endpoint validated-metrics
                   :headers (%validate-headers headers)
                   :transport effective-transport
                   :service-name service-name
                   :scope-name scope-name
                   :service-version service-version
                   :timeout timeout
                   :max-records-per-request max-records-per-request
                   :timestamp-function timestamp-function)))

(defun otlp-exporter-traces-endpoint (exporter)
  "Return the OTLP traces endpoint for EXPORTER."
  (check-type exporter <otlp-exporter>)
  (%otlp-exporter-traces-endpoint-slot exporter))

(defun otlp-exporter-metrics-endpoint (exporter)
  "Return the OTLP metrics endpoint for EXPORTER."
  (check-type exporter <otlp-exporter>)
  (%otlp-exporter-metrics-endpoint-slot exporter))

(defun %any-value (value)
  (cond
    ((eq value t) (make-json-object (list (cons "boolValue" t))))
    ((null value) (make-json-object (list (cons "boolValue" :false))))
    ((integerp value)
     (make-json-object (list (cons "intValue" (format nil "~D" value)))))
    ((realp value)
     (make-json-object (list (cons "doubleValue" value))))
    ((stringp value)
     (make-json-object (list (cons "stringValue" value))))
    (t
     (make-json-object (list (cons "stringValue" (princ-to-string value)))))))

(defun %attribute (key value)
  (make-json-object (list (cons "key" key)
                          (cons "value" (%any-value value)))))

(defun %canonical-event-string (event)
  (with-standard-io-syntax
    (let ((*print-readably* t)
          (*print-pretty* nil)
          (*print-circle* nil)
          (*package* (find-package '#:keyword)))
      (prin1-to-string (encode-session-event event)))))

(defun %event-attributes (event session-id)
  (append
   (list (%attribute "lisp_harness.event.type"
                     (string-downcase (symbol-name (session-event-type event))))
         (%attribute "lisp_harness.event.sequence"
                     (session-event-sequence event)))
   (when session-id
     (list (%attribute "lisp_harness.session.id" session-id)))
   (when (session-event-turn event)
     (list (%attribute "lisp_harness.event.turn" (session-event-turn event))))
   (when (session-event-step event)
     (list (%attribute "lisp_harness.event.step" (session-event-step event))))))

(defun %event-log-record (exporter event session-id)
  (let* ((timestamp-function (%otlp-exporter-timestamp-function exporter))
         (timestamp (and timestamp-function (funcall timestamp-function event))))
    (make-json-object
     (append
      (when timestamp
        (list (cons "timeUnixNano" (format nil "~D" timestamp))))
      (list (cons "severityText" "INFO")
            (cons "body"
                  (make-json-object
                   (list (cons "stringValue" (%canonical-event-string event)))))
            (cons "attributes"
                  (make-json-array (%event-attributes event session-id))))))))

(defun %otlp-resource (exporter)
  (make-json-object
   (list
    (cons "attributes"
          (make-json-array
           (list
            (%attribute "service.name" (otlp-exporter-service-name exporter))
            (%attribute "service.version" (otlp-exporter-service-version exporter))
            (%attribute "telemetry.sdk.name" "lisp-harness")
            (%attribute "telemetry.sdk.language" "common-lisp")))))))

(defun %otlp-scope (exporter)
  (make-json-object
   (list (cons "name" (otlp-exporter-scope-name exporter))
         (cons "version" (otlp-exporter-service-version exporter)))))

(defun %otlp-scope-logs (exporter events session-id)
  (make-json-object
   (list
    (cons "scope" (%otlp-scope exporter))
    (cons "logRecords"
          (make-json-array
           (mapcar (lambda (event)
                     (%event-log-record exporter event session-id))
                   events))))))

(defun otlp-log-payload (exporter events &key session-id)
  "Return an OTLP/HTTP JSON log payload (<JSON-OBJECT>) for EVENTS."
  (check-type exporter <otlp-exporter>)
  (unless (and (listp events)
               (handler-case (progn (length events) t)
                 (type-error () nil)))
    (%invalid "OTLP events must be a proper list."))
  (when session-id
    (unless (and (stringp session-id) (plusp (length session-id)))
      (%invalid "OTLP session id must be NIL or a non-empty string.")))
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
                     (list (%otlp-scope-logs exporter events session-id))))))))))))

(defun %otlp-post (exporter body &key (endpoint nil))
  (let* ((target-endpoint (or endpoint (otlp-exporter-endpoint exporter)))
         (headers (append (%otlp-exporter-headers exporter)
                          (list (cons "Content-Type" "application/json")
                                (cons "Accept" "application/json"))))
         (request (make-http-request
                   :method :post
                   :url target-endpoint
                   :headers headers
                   :body body
                   :timeout (otlp-exporter-timeout exporter)
                   :idle-timeout (otlp-exporter-timeout exporter)
                   :provider-id :lisp-harness))
         (response
           (handler-case
               (http-transport-send (otlp-exporter-transport exporter) request)
             (http-transport-error (condition)
               (error 'otlp-export-error
                      :reason (princ-to-string condition)))
             (error (condition)
               (error 'otlp-export-error
                      :reason (princ-to-string condition))))))
    (let ((status (http-response-status response)))
      (unless (<= 200 status 299)
        (error 'otlp-export-error
               :status status
               :reason (format nil "OTLP endpoint returned HTTP status ~D: ~A"
                               status
                               (let ((body (http-response-body response)))
                                 (subseq (or body "")
                                         0 (min 256 (length (or body ""))))))))))
  t)

(defun %batches (events size)
  (loop for rest on events by (lambda (list) (nthcdr size list))
        collect (subseq rest 0 (min size (length rest)))))

(defun otlp-export-events (exporter events &key session-id)
  "Export EVENTS to EXPORTER's endpoint in bounded batches.

Returns a plist (:exported-records N :requests N :endpoint URL). Signals
OTLP-EXPORT-ERROR on transport or non-2xx failures."
  (check-type exporter <otlp-exporter>)
  (let ((records (length events))
        (batches (%batches events (otlp-exporter-max-records-per-request exporter)))
        (requests 0))
    (dolist (batch batches)
      (let ((payload (otlp-log-payload exporter batch :session-id session-id)))
        (%otlp-post exporter (json-encode payload))
        (incf requests)))
    (list :exported-records records
          :requests requests
          :endpoint (otlp-exporter-endpoint exporter))))

(defun otlp-export-session-log (exporter log &key session-id)
  "Export all events from <SESSION-LOG> LOG."
  (check-type exporter <otlp-exporter>)
  (check-type log <session-log>)
  (otlp-export-events exporter (session-log-events log) :session-id session-id))

(defun otlp-export-session-handle (exporter handle)
  "Export all events from <SESSION-HANDLE> HANDLE."
  (check-type exporter <otlp-exporter>)
  (check-type handle <session-handle>)
  (otlp-export-session-log exporter
                           (session-handle-log handle)
                           :session-id (session-handle-id handle)))
