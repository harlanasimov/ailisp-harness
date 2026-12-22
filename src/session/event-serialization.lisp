(in-package #:ailh-session)

;;; Public session error boundary over owner-domain event codecs

(defun encode-session-event (event &key (registry (current-event-registry)))
  "Encode EVENT as a safe, readably printable S-expression datum."
  (handler-case
      (encode-session-event-form event :registry registry)
    (event-codec-error (condition)
      (%invalid-data (event-codec-error-reason condition)))))

(defun decode-session-event (form &key (registry (current-event-registry)))
  "Decode and validate a SESSION-EVENT from FORM.

Signals INVALID-SESSION-DATA when FORM is malformed or the event is invalid."
  (handler-case
      (decode-session-event-form form :registry registry)
    (event-codec-error (condition)
      (%invalid-data (event-codec-error-reason condition)))
    (invalid-session-data (condition)
      (error condition))
    (error (condition)
      (%invalid-data (format nil "Could not decode session event: ~A" condition)))))

(defun encode-session-log (log &key (registry (current-event-registry)))
  "Encode LOG as a safe S-expression datum preserving event order and freeze state."
  (handler-case
      (encode-session-log-form log :registry registry)
    (event-codec-error (condition)
      (%invalid-data (event-codec-error-reason condition)))))

(defun decode-session-log (form &key (registry (current-event-registry)))
  "Decode and validate a SESSION-LOG from FORM."
  (handler-case
      (decode-session-log-form form :registry registry)
    (event-codec-error (condition)
      (%invalid-data (event-codec-error-reason condition)))
    (invalid-session-data (condition)
      (error condition))
    (error (condition)
      (%invalid-data (format nil "Could not decode session log data: ~A" condition)))))
