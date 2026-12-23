(in-package #:ailh-observability)

;;; OTLP/HTTP JSON traces and metrics derived from session logs

(defparameter +telemetry-fnv-offset+ #xcbf29ce484222325)
(defparameter +telemetry-fnv-prime+ #x100000001b3)
(defparameter +telemetry-64-bit-mask+ #xffffffffffffffff)

(defun %telemetry-fnv64 (text &optional (seed +telemetry-fnv-offset+))
  (let ((hash (logand +telemetry-64-bit-mask+ seed)))
    (loop for char across text
          do (setf hash (logand +telemetry-64-bit-mask+
                                (logxor hash (char-code char))))
             (setf hash (logand +telemetry-64-bit-mask+
                                (* hash +telemetry-fnv-prime+))))
    hash))

(defun %telemetry-hex (value width)
  (let* ((text (format nil "~X" value))
         (trimmed (if (> (length text) width)
                      (subseq text (- (length text) width))
                      text)))
    (concatenate 'string
                 (make-string (max 0 (- width (length trimmed)))
                              :initial-element #\0)
                 trimmed)))

(defun %telemetry-trace-id (session-id)
  (let ((seed (or session-id "ailisp-harness-session")))
    (concatenate 'string
                 (%telemetry-hex
                  (%telemetry-fnv64 (format nil "trace|~A|0" seed))
                  16)
                 (%telemetry-hex
                  (%telemetry-fnv64 (format nil "trace|~A|1" seed))
                  16))))

(defun %telemetry-span-id (session-id kind turn step)
  (let* ((seed (or session-id "ailisp-harness-session"))
         (value (%telemetry-fnv64
                 (format nil "span|~A|~A|~A|~A" seed kind turn step))))
    (if (zerop value)
        "0000000000000001"
        (%telemetry-hex value 16))))

(defun %telemetry-time-ns (exporter event)
  (let ((value (let ((timestamp-function (%otlp-exporter-timestamp-function exporter)))
                 (and timestamp-function (funcall timestamp-function event)))))
    (if (and (integerp value) (>= value 0))
        value
        (* (max 1 (session-event-sequence event)) 1000000))))

(defun %telemetry-event-payload (encoded)
  (getf (rest encoded) :payload))

(defun %telemetry-payload-value (encoded key &optional default)
  (let ((payload (%telemetry-event-payload encoded)))
    (and (consp payload)
         (let ((rest (rest payload)))
           (if (loop for (candidate nil) on rest by #'cddr
                     thereis (eq candidate key))
               (getf rest key)
               default)))))

(defun %telemetry-token-count (encoded key)
  (let* ((response (%telemetry-payload-value encoded :response))
         (usage (and (consp response) (getf (rest response) :usage))))
    (when (consp usage)
      (let ((value (getf (rest usage) key)))
        (and (integerp value) value)))))

(defun %telemetry-event-rows (events)
  (mapcar (lambda (event)
            (cons event (encode-session-event event)))
          events))

(defun %telemetry-event-list-p (events)
  (and (listp events)
       (handler-case (progn (length events) t)
         (type-error () nil))))

(defun %telemetry-validate-session-id (session-id)
  (when (and session-id
             (not (and (stringp session-id) (plusp (length session-id)))))
    (%invalid "OTLP session id must be NIL or a non-empty string."))
  session-id)

(defun %telemetry-scope-object (exporter suffix)
  (make-json-object
   (list (cons "name" (format nil "~A.~A" (otlp-exporter-scope-name exporter) suffix))
         (cons "version" (otlp-exporter-service-version exporter)))))

(defun %telemetry-new-entry ()
  (list :start-ts nil :end-ts nil
        :start-seq nil :end-seq nil
        :status :ok :kind nil
        :stop-reason nil
        :prompt-tokens 0 :completion-tokens 0
        :total-tokens 0
        :usage-p nil))

(defun %telemetry-span-turn-start (event encoded entry ts sequence)
  (declare (ignore event encoded))
  (setf (getf entry :start-ts) ts
        (getf entry :start-seq) sequence))

(defun %telemetry-span-turn-end (event encoded entry ts sequence)
  (declare (ignore event))
  (setf (getf entry :end-ts) ts
        (getf entry :end-seq) sequence
        (getf entry :status)
        (or (%telemetry-payload-value encoded :status) :ok))
  (let ((stop-reason (%telemetry-payload-value encoded :stop-reason)))
    (when stop-reason
      (setf (getf entry :stop-reason) stop-reason))))

(defun %telemetry-span-step-start (event encoded entry ts sequence)
  (declare (ignore event))
  (setf (getf entry :start-ts) ts
        (getf entry :start-seq) sequence)
  (let ((kind (%telemetry-payload-value encoded :kind)))
    (when kind
      (setf (getf entry :kind) kind))))

(defun %telemetry-span-step-end (event encoded entry ts sequence)
  (declare (ignore event))
  (let ((kind (%telemetry-payload-value encoded :kind))
        (status (%telemetry-payload-value encoded :status)))
    (setf (getf entry :end-ts) ts
          (getf entry :end-seq) sequence
          (getf entry :status) (or status :ok))
    (when kind
      (setf (getf entry :kind) kind))))

(defun %telemetry-span-attempt-end (event encoded entry ts sequence)
  (declare (ignore event ts sequence))
  (let ((prompt (%telemetry-token-count encoded :prompt-tokens))
        (completion (%telemetry-token-count encoded :completion-tokens))
        (total (%telemetry-token-count encoded :total-tokens)))
    (when (or prompt completion total)
      (setf (getf entry :usage-p) t
            (getf entry :prompt-tokens)
            (+ (getf entry :prompt-tokens) (or prompt 0))
            (getf entry :completion-tokens)
            (+ (getf entry :completion-tokens) (or completion 0))
            (getf entry :total-tokens)
            (+ (getf entry :total-tokens)
               (or total (+ (or prompt 0) (or completion 0))))))))

(defun %telemetry-summarize-rows (rows)
  (let ((counts (make-hash-table :test #'eq))
        (registry (current-event-registry)))
    (dolist (key '(:turns :model-steps :tool-calls :tool-errors
                   :prompt-tokens :completion-tokens :total-tokens))
      (setf (gethash key counts) 0))
    (dolist (row rows)
      (let* ((event (car row))
             (contribution
               (call-event-handler registry
                                   :telemetry
                                   (session-event-type event)
                                   (list event (cdr row))
                                   :name :summary
                                   :default nil)))
        (loop for (key value) on contribution by #'cddr
              do (incf (gethash key counts 0) (or value 0)))))
    (list :events (length rows)
          :turns (gethash :turns counts)
          :model-steps (gethash :model-steps counts)
          :tool-calls (gethash :tool-calls counts)
          :tool-errors (gethash :tool-errors counts)
          :prompt-tokens (gethash :prompt-tokens counts)
          :completion-tokens (gethash :completion-tokens counts)
          :total-tokens (gethash :total-tokens counts))))

(defun %telemetry-turn-end-summary (event encoded)
  (declare (ignore event encoded))
  (list :turns 1))

(defun %telemetry-tool-call-summary (event encoded)
  (declare (ignore event encoded))
  (list :tool-calls 1))

(defun %telemetry-step-end-summary (event encoded)
  (declare (ignore event))
  (when (eq (%telemetry-payload-value encoded :kind) :model)
    (list :model-steps 1)))

(defun %telemetry-tool-result-summary (event encoded)
  (declare (ignore event))
  (unless (eq (or (%telemetry-payload-value encoded :status :ok) :ok) :ok)
    (list :tool-errors 1)))

(defun %telemetry-attempt-end-summary (event encoded)
  (declare (ignore event))
  (list :prompt-tokens (or (%telemetry-token-count encoded :prompt-tokens) 0)
        :completion-tokens (or (%telemetry-token-count encoded :completion-tokens) 0)
        :total-tokens (or (%telemetry-token-count encoded :total-tokens) 0)))

(defun %register-telemetry-handlers (&optional (registry (current-event-registry)))
  (dolist (spec (list (list :turn-end #'%telemetry-turn-end-summary)
                      (list :tool-call #'%telemetry-tool-call-summary)
                      (list :step-end #'%telemetry-step-end-summary)
                      (list :tool-result #'%telemetry-tool-result-summary)
                      (list :assistant-attempt-end #'%telemetry-attempt-end-summary)))
    (register-event-handler registry :telemetry (first spec) (second spec)
                            :name :summary))
  (dolist (spec (list (list :turn-start #'%telemetry-span-turn-start)
                      (list :turn-end #'%telemetry-span-turn-end)))
    (register-event-handler registry :telemetry (first spec) (second spec)
                            :name :span))
  (dolist (spec (list (list :step-start #'%telemetry-span-step-start)
                      (list :step-end #'%telemetry-span-step-end)
                      (list :assistant-attempt-end #'%telemetry-span-attempt-end)))
    (register-event-handler registry :telemetry (first spec) (second spec)
                            :name :span-step))
  registry)

(%register-telemetry-handlers)

(defun %telemetry-span-data (exporter rows session-id)
  (let ((turns (make-hash-table :test #'eql))
        (turn-order '())
        (steps (make-hash-table :test #'equal))
        (step-order '())
        (registry (current-event-registry)))
    (flet ((ensure-entry (table key)
             (or (gethash key table)
                 (let ((entry (%telemetry-new-entry)))
                   (setf (gethash key table) entry)
                   entry))))
      (dolist (row rows)
        (let* ((event (car row))
               (encoded (cdr row))
               (type (session-event-type event))
               (turn (session-event-turn event))
               (step (session-event-step event))
               (sequence (session-event-sequence event))
               (ts (%telemetry-time-ns exporter event)))
          (when turn
            (let ((entry (ensure-entry turns turn)))
              (unless (member turn turn-order :test #'eql)
                (setf turn-order (append turn-order (list turn))))
              (unless (getf entry :start-ts)
                (setf (getf entry :start-ts) ts
                      (getf entry :start-seq) sequence))
              (when (> ts (or (getf entry :end-ts) 0))
                (setf (getf entry :end-ts) ts
                      (getf entry :end-seq) sequence))
              (when (find-event-handler registry :telemetry type
                                        :name :span :fallback-p nil)
                (dispatch-event-handlers
                 registry :telemetry type
                 (list event encoded entry ts sequence)
                 :name :span))
              (setf (gethash turn turns) entry)))
          (when (and turn step
                     (find-event-handler registry :telemetry type
                                         :name :span-step :fallback-p nil))
            (let* ((key (list turn step))
                   (entry (ensure-entry steps key)))
              (unless (member key step-order :test #'equal)
                (setf step-order (append step-order (list key))))
              (unless (getf entry :start-ts)
                (setf (getf entry :start-ts) ts
                      (getf entry :start-seq) sequence))
              (when (> ts (or (getf entry :end-ts) 0))
                (setf (getf entry :end-ts) ts
                      (getf entry :end-seq) sequence))
              (dispatch-event-handlers
               registry :telemetry type
               (list event encoded entry ts sequence)
               :name :span-step)
              (setf (gethash key steps) entry)))))
      (let ((spans '()))
        (dolist (turn turn-order)
          (let* ((entry (gethash turn turns))
                 (start (or (getf entry :start-ts) 0))
                 (end (max start (or (getf entry :end-ts) start)))
                 (span-id (%telemetry-span-id session-id "turn" turn 0))
                 (status (getf entry :status :ok)))
            (setf spans
                  (append spans
                          (list
                           (make-json-object
                            (append
                             (list
                              (cons "traceId" (%telemetry-trace-id session-id))
                              (cons "spanId" span-id)
                              (cons "name" (format nil "turn ~D" turn))
                              (cons "kind" 1)
                              (cons "startTimeUnixNano" (format nil "~D" start))
                              (cons "endTimeUnixNano" (format nil "~D" end))
                              (cons "attributes"
                                    (make-json-array
                                     (append
                                      (list (%attribute "ailisp_harness.turn" turn)
                                            (%attribute "ailisp_harness.status"
                                                        (string-downcase
                                                         (symbol-name status)))
                                            (%attribute "ailisp_harness.event.start_sequence"
                                                        (or (getf entry :start-seq) 0))
                                            (%attribute "ailisp_harness.event.end_sequence"
                                                        (or (getf entry :end-seq) 0)))
                                      (when (getf entry :stop-reason)
                                        (list (%attribute "ailisp_harness.turn.stop_reason"
                                                          (string-downcase
                                                           (symbol-name
                                                            (getf entry :stop-reason))))))))))
                             (list (cons "status"
                                         (make-json-object
                                          (if (eq status :ok)
                                              (list (cons "code" 1))
                                              (list (cons "code" 2)
                                                    (cons "message"
                                                          (string-downcase
                                                           (symbol-name status)))))))))))))))
        (dolist (key step-order)
          (let* ((turn (first key))
                 (step (second key))
                 (entry (gethash key steps))
                 (parent-id (%telemetry-span-id session-id "turn" turn 0))
                 (span-id (%telemetry-span-id session-id "step" turn step))
                 (kind (or (getf entry :kind) :step))
                 (start (or (getf entry :start-ts) 0))
                 (end (max start (or (getf entry :end-ts) start)))
                 (status (getf entry :status :ok)))
            (setf spans
                  (append spans
                          (list
                           (make-json-object
                            (append
                             (list
                              (cons "traceId" (%telemetry-trace-id session-id))
                              (cons "spanId" span-id)
                              (cons "parentSpanId" parent-id)
                              (cons "name" (format nil "~A step ~D/~D"
                                                   (string-downcase (symbol-name kind))
                                                   turn step))
                              (cons "kind" 1)
                              (cons "startTimeUnixNano" (format nil "~D" start))
                              (cons "endTimeUnixNano" (format nil "~D" end))
                              (cons "attributes"
                                    (make-json-array
                                     (append
                                      (list (%attribute "ailisp_harness.turn" turn)
                                            (%attribute "ailisp_harness.step" step)
                                            (%attribute "ailisp_harness.step.kind"
                                                        (string-downcase
                                                         (symbol-name kind)))
                                            (%attribute "ailisp_harness.status"
                                                        (string-downcase
                                                         (symbol-name status)))
                                            (%attribute "ailisp_harness.event.start_sequence"
                                                        (or (getf entry :start-seq) 0))
                                            (%attribute "ailisp_harness.event.end_sequence"
                                                        (or (getf entry :end-seq) 0)))
                                      (when (getf entry :usage-p)
                                        (list
                                         (%attribute "ailisp_harness.tokens.prompt"
                                                     (getf entry :prompt-tokens))
                                         (%attribute "ailisp_harness.tokens.completion"
                                                     (getf entry :completion-tokens))
                                         (%attribute "ailisp_harness.tokens.total"
                                                     (getf entry :total-tokens))))))))
                             (list (cons "status"
                                         (make-json-object
                                          (if (eq status :ok)
                                              (list (cons "code" 1))
                                              (list (cons "code" 2)
                                                    (cons "message"
                                                          (string-downcase
                                                           (symbol-name status)))))))))))))))
        spans))))

(defun otlp-trace-payload (exporter events &key session-id)
  "Return an OTLP/HTTP JSON trace payload (JSON-OBJECT) for EVENTS."
  (check-type exporter otlp-exporter)
  (unless (%telemetry-event-list-p events)
    (%invalid "OTLP events must be a proper list."))
  (%telemetry-validate-session-id session-id)
  (let* ((rows (%telemetry-event-rows events))
         (spans (%telemetry-span-data exporter rows session-id)))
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
                          (cons "scope" (%telemetry-scope-object exporter "traces"))
                          (cons "spans" (make-json-array spans))))))))))))))))

(defun %session-telemetry-metrics (exporter rows session-id)
  (let* ((summary (%telemetry-summarize-rows rows))
         (first-ts (if rows
                       (%telemetry-time-ns exporter (car (first rows)))
                       0))
         (last-ts (if rows
                      (%telemetry-time-ns exporter (car (car (last rows))))
                      first-ts))
         (end-ts (max first-ts last-ts))
         (attributes
           (make-json-array
            (when session-id
              (list (%attribute "ailisp_harness.session.id" session-id)))))
         (values-list
           (list
             (list "ailisp_harness.session.events" "Total session events" "1"
                   (getf summary :events))
             (list "ailisp_harness.session.turns" "Completed turns" "1"
                   (getf summary :turns))
             (list "ailisp_harness.session.model_steps" "Completed model steps" "1"
                   (getf summary :model-steps))
             (list "ailisp_harness.session.tool_calls" "Tool calls" "1"
                   (getf summary :tool-calls))
             (list "ailisp_harness.session.tool_errors" "Tool result errors" "1"
                   (getf summary :tool-errors))
             (list "ailisp_harness.provider.prompt_tokens" "Prompt tokens" "1"
                   (getf summary :prompt-tokens))
             (list "ailisp_harness.provider.completion_tokens" "Completion tokens" "1"
                   (getf summary :completion-tokens))
             (list "ailisp_harness.provider.total_tokens" "Total tokens" "1"
                   (getf summary :total-tokens)))))
    (mapcar
     (lambda (spec)
       (destructuring-bind (name description unit value) spec
         (make-json-object
          (list
           (cons "name" name)
           (cons "description" description)
           (cons "unit" unit)
           (cons "sum"
                 (make-json-object
                  (list
                   (cons "dataPoints"
                         (make-json-array
                          (list
                           (make-json-object
                            (list
                             (cons "attributes" attributes)
                             (cons "startTimeUnixNano" (format nil "~D" first-ts))
                             (cons "timeUnixNano" (format nil "~D" end-ts))
                             (cons "asInt" (format nil "~D" value)))))))
                   (cons "aggregationTemporality" 2)
                   (cons "isMonotonic" :true))))))))
     values-list)))

(defun otlp-metrics-payload (exporter events &key session-id)
  "Return an OTLP/HTTP JSON metrics payload (JSON-OBJECT) for EVENTS."
  (check-type exporter otlp-exporter)
  (unless (%telemetry-event-list-p events)
    (%invalid "OTLP events must be a proper list."))
  (%telemetry-validate-session-id session-id)
  (let* ((rows (%telemetry-event-rows events))
         (metrics (%session-telemetry-metrics exporter rows session-id)))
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
                          (cons "scope" (%telemetry-scope-object exporter "metrics"))
                          (cons "metrics" (make-json-array metrics))))))))))))))))

(defun session-telemetry-summary (events)
  "Return a deterministic plist of session telemetry counts and token sums."
  (unless (%telemetry-event-list-p events)
    (%invalid "Telemetry events must be a proper list."))
  (%telemetry-summarize-rows (%telemetry-event-rows events)))

(defun otlp-export-traces (exporter events &key session-id)
  "Export OTLP traces derived from EVENTS to EXPORTER's traces endpoint."
  (check-type exporter otlp-exporter)
  (unless (%telemetry-event-list-p events)
    (%invalid "OTLP events must be a proper list."))
  (%telemetry-validate-session-id session-id)
  (let* ((rows (%telemetry-event-rows events))
         (spans (%telemetry-span-data exporter rows session-id))
         (endpoint (otlp-exporter-traces-endpoint exporter))
         (payload (otlp-trace-payload exporter events :session-id session-id)))
    (%otlp-post exporter (json-encode payload) :endpoint endpoint)
    (list :exported-spans (length spans)
          :requests 1
          :endpoint endpoint)))

(defun otlp-export-metrics (exporter events &key session-id)
  "Export OTLP metrics derived from EVENTS to EXPORTER's metrics endpoint."
  (check-type exporter otlp-exporter)
  (unless (%telemetry-event-list-p events)
    (%invalid "OTLP events must be a proper list."))
  (%telemetry-validate-session-id session-id)
  (let* ((rows (%telemetry-event-rows events))
         (metrics (%session-telemetry-metrics exporter rows session-id))
         (endpoint (otlp-exporter-metrics-endpoint exporter))
         (payload (otlp-metrics-payload exporter events :session-id session-id)))
    (%otlp-post exporter (json-encode payload) :endpoint endpoint)
    (list :exported-metrics (length metrics)
          :requests 1
          :endpoint endpoint)))

(defun otlp-export-session-traces (exporter log &key session-id)
  "Export all events from SESSION-LOG LOG as OTLP traces."
  (check-type exporter otlp-exporter)
  (check-type log session-log)
  (otlp-export-traces exporter (session-log-events log) :session-id session-id))

(defun otlp-export-session-metrics (exporter log &key session-id)
  "Export all events from SESSION-LOG LOG as OTLP metrics."
  (check-type exporter otlp-exporter)
  (check-type log session-log)
  (otlp-export-metrics exporter (session-log-events log) :session-id session-id))

(defun otlp-export-session-handle-traces (exporter handle)
  "Export all events from SESSION-HANDLE HANDLE as OTLP traces."
  (check-type exporter otlp-exporter)
  (check-type handle session-handle)
  (otlp-export-session-traces exporter
                              (session-handle-log handle)
                              :session-id (session-handle-id handle)))

(defun otlp-export-session-handle-metrics (exporter handle)
  "Export all events from SESSION-HANDLE HANDLE as OTLP metrics."
  (check-type exporter otlp-exporter)
  (check-type handle session-handle)
  (otlp-export-session-metrics exporter
                               (session-handle-log handle)
                               :session-id (session-handle-id handle)))
