(in-package #:ailh-application)

;;; Session backend, context budget, and telemetry adapters

(defun application-make-session-backend (directory)
  "Create a file session backend for DIRECTORY, or a memory backend when NIL."
  (if directory
      (make-file-session-backend :directory directory)
      (make-memory-session-backend)))

(defun application-session-backend-p (value)
  "Return true when VALUE is a session backend."
  (typep value 'session-backend))

(defun application-unknown-session-p (condition)
  "Return true when CONDITION is a session-layer unknown-session condition."
  (typep condition 'unknown-session))

(defun application-context-session-metrics
    (backend session-id model budget-registry)
  "Return (values estimated-tokens pressure) for SESSION-ID."
  (let ((handle (open-session-handle backend session-id :mode :read)))
    (unwind-protect
         (let* ((full (project-session-handle handle
                                               :include-messages t
                                               :include-trace nil))
                (messages (getf full :messages))
                (meter (make-token-meter-for-model
                        budget-registry
                        (or model "default")))
                (request (make-completion-request
                          :model (or model "default")
                          :messages messages))
                (estimated (estimate-request-tokens meter request))
                (pressure (context-budget-pressure
                           (token-meter-budget meter) estimated)))
           (values estimated pressure))
      (session-handle-close handle))))

(defun application-export-session-otlp
    (backend session-id &key endpoint headers (signal :logs) (max-records 100))
  "Export collected telemetry for SESSION-ID through an OTLP exporter."
  (let ((handle (open-session-handle backend session-id :mode :read)))
    (unwind-protect
         (let ((exporter (make-otlp-exporter
                          :endpoint endpoint
                          :headers headers
                          :max-records-per-request max-records)))
           (ecase signal
             (:logs (otlp-export-session-handle exporter handle))
             (:traces (otlp-export-session-handle-traces exporter handle))
             (:metrics (otlp-export-session-handle-metrics exporter handle))))
      (session-handle-close handle))))
