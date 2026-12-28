(in-package #:ailh-recovery)

(define-condition recovery-error (persistence-error)
  ((reason :initarg :reason
           :reader recovery-error-reason))
  (:report (lambda (condition stream)
             (format stream "Recovery error: ~A" (recovery-error-reason condition))))
  (:documentation "Signaled when recovery configuration or candidate processing is invalid."))

(define-condition recovery-failed (recovery-error)
  ((reason :initarg :reason
           :reader recovery-failed-reason))
  (:report (lambda (condition stream)
             (format stream "Recovery failed: ~A" (recovery-failed-reason condition))))
  (:documentation "Signaled when a recovery operation cannot complete."))

(define-condition recovery-blocked (recovery-error)
  ((reason :initarg :reason
           :reader recovery-blocked-reason))
  (:report (lambda (condition stream)
             (format stream "Recovery blocked: ~A" (recovery-blocked-reason condition))))
  (:documentation "Signaled when recovery must stop for manual intervention or incompatible state."))

(define-condition external-outcome-unknown (recovery-error)
  ((reason :initarg :reason
           :reader external-outcome-unknown-reason))
  (:report (lambda (condition stream)
             (format stream "External execution outcome is unknown: ~A"
                     (external-outcome-unknown-reason condition))))
  (:documentation "Signaled when an external side effect needs reconciliation instead of speculative retry."))

;;; Local helpers mirroring persistence validation predicates without exposing internals

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %proper-list-p (value)
  (handler-case (progn (length value) t)
    (type-error () nil)))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %valid-id-p (value)
  (or (%non-empty-string-p value)
      (and (symbolp value) value)))

(defun %thread-lock (name)
  (make-lock :name name))

(defun %recovery-error (reason)
  (error 'recovery-error :reason reason))

(defun %invalid-config (reason)
  (error 'invalid-persistence-config :reason reason))
