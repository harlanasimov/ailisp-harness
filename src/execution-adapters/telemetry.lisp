(in-package #:lisp-harness.execution.adapters)

(defun %execution-action-name (value)
  (cond
    ((symbolp value) (string-downcase (symbol-name value)))
    ((stringp value) (string-downcase value))
    (t (princ-to-string value))))

(defun %execution-record-metric (name attributes)
  (record-telemetry-metric
   (make-telemetry-metric :name name :kind :counter :value 1
                          :attributes attributes)))
