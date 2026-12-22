(in-package #:ailh-context)

(defparameter *context-overflow-message-patterns*
  '("context length" "context window" "context_length_exceeded"
    "maximum context" "too many tokens" "token limit" "prompt is too long")
  "Case-insensitive provider message patterns classified as context overflow.")

(defun context-overflow-kind (condition)
  "Classify CONDITION's context-overflow kind, or NIL when it is unrelated."
  (cond
    ((and (typep condition 'provider-error)
          (eql (provider-error-status-code condition) 413))
     :status-413)
    ((typep condition 'provider-context-overflow-error)
     :provider-context-overflow)
    ((typep condition 'provider-error)
     (let ((message (string-downcase (or (provider-error-message condition) ""))))
       (when (some (lambda (pattern)
                     (not (null (search pattern message))))
                   *context-overflow-message-patterns*)
         :message-pattern)))
    (t nil)))

(defun context-overflow-condition-p (condition)
  "Return true when CONDITION represents a model context-window overflow."
  (not (null (context-overflow-kind condition))))
