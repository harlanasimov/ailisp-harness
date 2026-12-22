(in-package #:lisp-harness.telemetry)

(defun %span-status-p (status)
  (member status '(:ok :error :cancelled :unset) :test #'eq))

(defun %metric-kind-p (kind)
  (member kind '(:counter :gauge :histogram) :test #'eq))

(defun %level-p (level)
  (member level '(:debug :info :warn :error :fatal) :test #'eq))

(defclass <telemetry-span> ()
  ((context :initarg :context :reader telemetry-span-context)
   (name :initarg :name :reader telemetry-span-name)
   (kind :initarg :kind :initform :internal :reader telemetry-span-kind)
   (status :initarg :status :initform :ok :accessor telemetry-span-status)
   (started-at :initarg :started-at :initform nil :reader telemetry-span-started-at)
   (ended-at :initarg :ended-at :initform nil :accessor telemetry-span-ended-at)
   (start-universal-time :initarg :start-universal-time :initform nil
                         :reader telemetry-span-start-universal-time)
   (end-universal-time :initarg :end-universal-time :initform nil
                       :accessor telemetry-span-end-universal-time)
   (duration-seconds :initarg :duration-seconds :initform nil
                     :accessor telemetry-span-duration-seconds)
   (attributes :initarg :attributes :initform nil :accessor telemetry-span-attributes)
   (events :initarg :events :initform nil :accessor telemetry-span-events)
   (error :initarg :error :initform nil :accessor telemetry-span-error)
   (finished-p :initform nil :accessor telemetry-span-finished-p))
  (:documentation "One trace span recorded by runtime instrumentation."))

(defmethod initialize-instance :after ((span <telemetry-span>) &key)
  (let ((name (telemetry-span-name span))
        (kind (telemetry-span-kind span))
        (context (telemetry-span-context span))
        (attributes (telemetry-span-attributes span)))
    (unless (%non-empty-string-p name)
      (%invalid "Telemetry span name must be a non-empty string."))
    (unless (and (symbolp kind) kind)
      (%invalid "Telemetry span kind must be a non-nil symbol."))
    (check-type context <telemetry-context>)
    (unless (%metadata-p attributes)
      (%invalid "Telemetry span attributes must be a property list."))
    (unless (%span-status-p (telemetry-span-status span))
      (%invalid "Telemetry span status must be :OK, :ERROR, :CANCELLED, or :UNSET."))
    (setf (slot-value span 'attributes) (copy-tree attributes))))

(defun make-telemetry-span (&key context name (kind :internal) (status :ok)
                                   attributes events error started-at ended-at
                                   start-universal-time end-universal-time
                                   duration-seconds)
  "Create a validated telemetry span."
  (make-instance '<telemetry-span>
                 :context (or context (make-telemetry-context))
                 :name name
                 :kind kind
                 :status status
                 :attributes attributes
                 :events (copy-list events)
                 :error error
                 :started-at (or started-at (platform-now))
                 :ended-at ended-at
                 :start-universal-time (or start-universal-time
                                           (platform-universal-time))
                 :end-universal-time end-universal-time
                 :duration-seconds duration-seconds))

(defun finish-telemetry-span (span &key (status nil status-supplied-p)
                                       error ended-at end-universal-time)
  "Mark SPAN finished, recording duration/status/error, and return SPAN."
  (check-type span <telemetry-span>)
  (unless (telemetry-span-finished-p span)
    (let* ((start (telemetry-span-started-at span))
           (end (or ended-at (platform-now))))
      (setf (telemetry-span-ended-at span) end
            (telemetry-span-duration-seconds span)
            (max 0 (- end start))
            (telemetry-span-end-universal-time span)
            (or end-universal-time (platform-universal-time))
            (telemetry-span-finished-p span) t)))
  (when status-supplied-p
    (unless (%span-status-p status)
      (%invalid "Telemetry span status must be :OK, :ERROR, :CANCELLED, or :UNSET."))
    (setf (telemetry-span-status span) status))
  (when error
    (setf (telemetry-span-error span)
          (if (stringp error) error (prin1-to-string (type-of error)))))
  span)

(defun telemetry-span-data (span)
  "Return a safe plist representation of SPAN."
  (check-type span <telemetry-span>)
  (append
   (list :trace-id (telemetry-context-trace-id (telemetry-span-context span))
         :span-id (telemetry-context-span-id (telemetry-span-context span))
         :parent-span-id (telemetry-context-parent-span-id
                          (telemetry-span-context span))
         :name (telemetry-span-name span)
         :kind (telemetry-span-kind span)
         :status (telemetry-span-status span)
         :started-at (telemetry-span-started-at span)
         :ended-at (telemetry-span-ended-at span)
         :duration-seconds (telemetry-span-duration-seconds span)
         :start-universal-time (telemetry-span-start-universal-time span)
         :end-universal-time (telemetry-span-end-universal-time span)
         :attributes (copy-tree (telemetry-span-attributes span))
         :events (copy-tree (telemetry-span-events span))
         :finished-p (telemetry-span-finished-p span))
   (let ((context (telemetry-span-context span)))
     (list :correlation-id (telemetry-context-correlation-id context)
           :session-id (telemetry-context-session-id context)
           :agent-id (telemetry-context-agent-id context)
           :run-id (telemetry-context-run-id context)
           :task-id (telemetry-context-task-id context)
           :runtime-id (telemetry-context-runtime-id context)
           :request-id (telemetry-context-request-id context)))
   (when (telemetry-span-error span)
     (list :error (telemetry-span-error span)))))

(defclass <telemetry-metric> ()
  ((context :initarg :context :initform nil :reader telemetry-metric-context)
   (name :initarg :name :reader telemetry-metric-name)
   (kind :initarg :kind :initform :counter :reader telemetry-metric-kind)
   (value :initarg :value :reader telemetry-metric-value)
   (unit :initarg :unit :initform nil :reader telemetry-metric-unit)
   (attributes :initarg :attributes :initform nil :reader telemetry-metric-attributes)
   (timestamp :initarg :timestamp :initform nil :reader telemetry-metric-timestamp)
   (timestamp-universal-time :initarg :timestamp-universal-time :initform nil
                             :reader telemetry-metric-timestamp-universal-time))
  (:documentation "One metric sample recorded by runtime instrumentation."))

(defmethod initialize-instance :after ((metric <telemetry-metric>) &key)
  (let ((name (telemetry-metric-name metric))
        (kind (telemetry-metric-kind metric))
        (value (telemetry-metric-value metric))
        (attributes (telemetry-metric-attributes metric))
        (context (telemetry-metric-context metric)))
    (unless (%non-empty-string-p name)
      (%invalid "Telemetry metric name must be a non-empty string."))
    (unless (%metric-kind-p kind)
      (%invalid "Telemetry metric kind must be :COUNTER, :GAUGE, or :HISTOGRAM."))
    (unless (realp value)
      (%invalid (format nil "Telemetry metric value must be a real number, got ~S." value)))
    (unless (or (null context) (typep context '<telemetry-context>))
      (%invalid "Telemetry metric context must be NIL or a <TELEMETRY-CONTEXT>."))
    (unless (%metadata-p attributes)
      (%invalid "Telemetry metric attributes must be a property list."))
    (setf (slot-value metric 'attributes) (copy-tree attributes))))

(defun make-telemetry-metric (&key context name (kind :counter) value unit
                                   attributes timestamp timestamp-universal-time)
  "Create a validated metric sample."
  (make-instance '<telemetry-metric>
                 :context (or context (current-telemetry-context))
                 :name name
                 :kind kind
                 :value value
                 :unit unit
                 :attributes attributes
                 :timestamp (or timestamp (platform-now))
                 :timestamp-universal-time
                 (or timestamp-universal-time (platform-universal-time))))

(defun telemetry-metric-data (metric)
  "Return a safe plist representation of METRIC."
  (check-type metric <telemetry-metric>)
  (append (list :name (telemetry-metric-name metric)
                :kind (telemetry-metric-kind metric)
                :value (telemetry-metric-value metric)
                :unit (telemetry-metric-unit metric)
                :timestamp (telemetry-metric-timestamp metric)
                :timestamp-universal-time
                (telemetry-metric-timestamp-universal-time metric)
                :attributes (copy-tree (telemetry-metric-attributes metric)))
          (when (telemetry-metric-context metric)
            (list :context (telemetry-context-data (telemetry-metric-context metric))))))

(defclass <telemetry-log> ()
  ((context :initarg :context :initform nil :reader telemetry-log-context)
   (level :initarg :level :initform :info :reader telemetry-log-level)
   (message :initarg :message :reader telemetry-log-message)
   (attributes :initarg :attributes :initform nil :reader telemetry-log-attributes)
   (timestamp :initarg :timestamp :initform nil :reader telemetry-log-timestamp)
   (timestamp-universal-time :initarg :timestamp-universal-time :initform nil
                             :reader telemetry-log-timestamp-universal-time))
  (:documentation "One structured telemetry log record."))

(defmethod initialize-instance :after ((record <telemetry-log>) &key)
  (let ((level (telemetry-log-level record))
        (message (telemetry-log-message record))
        (attributes (telemetry-log-attributes record))
        (context (telemetry-log-context record)))
    (unless (%level-p level)
      (%invalid "Telemetry log level must be :DEBUG, :INFO, :WARN, :ERROR, or :FATAL."))
    (unless (stringp message)
      (%invalid "Telemetry log message must be a string."))
    (unless (%metadata-p attributes)
      (%invalid "Telemetry log attributes must be a property list."))
    (unless (or (null context) (typep context '<telemetry-context>))
      (%invalid "Telemetry log context must be NIL or a <TELEMETRY-CONTEXT>."))
    (setf (slot-value record 'attributes) (copy-tree attributes))))

(defun make-telemetry-log (&key context (level :info) message attributes timestamp
                                timestamp-universal-time)
  "Create a validated telemetry log record."
  (make-instance '<telemetry-log>
                 :context (or context (current-telemetry-context))
                 :level level
                 :message message
                 :attributes attributes
                 :timestamp (or timestamp (platform-now))
                 :timestamp-universal-time
                 (or timestamp-universal-time (platform-universal-time))))

(defun telemetry-log-data (record)
  "Return a safe plist representation of LOG RECORD."
  (check-type record <telemetry-log>)
  (append (list :level (telemetry-log-level record)
                :message (telemetry-log-message record)
                :timestamp (telemetry-log-timestamp record)
                :timestamp-universal-time
                (telemetry-log-timestamp-universal-time record)
                :attributes (copy-tree (telemetry-log-attributes record)))
          (when (telemetry-log-context record)
            (list :context (telemetry-context-data (telemetry-log-context record))))))
