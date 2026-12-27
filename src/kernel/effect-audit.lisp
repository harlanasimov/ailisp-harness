(in-package #:ailh-kernel)

(defun effect-pipeline-audit-dropped-count (pipeline)
  "Return the number of audit records dropped due to AUDIT-LIMIT."
  (check-type pipeline effect-pipeline)
  (with-lock ((%effect-pipeline-lock pipeline))
    (%effect-pipeline-audit-dropped-count pipeline)))

(defun effect-pipeline-audit-sink-errors (pipeline)
  "Return audit-sink failure records in chronological order."
  (check-type pipeline effect-pipeline)
  (with-lock ((%effect-pipeline-lock pipeline))
    (reverse (copy-list (%effect-pipeline-audit-sink-errors pipeline)))))

(defun effect-pipeline-clear-audit (pipeline)
  "Clear retained audit records, sink errors, and dropped count; return PIPELINE."
  (check-type pipeline effect-pipeline)
  (with-lock ((%effect-pipeline-lock pipeline))
    (setf (%effect-pipeline-audit-records pipeline) '()
          (%effect-pipeline-audit-sink-errors pipeline) '()
          (%effect-pipeline-audit-dropped-count pipeline) 0))
  pipeline)
(defun effect-pipeline-audit-records (pipeline)
  "Return detached audit records recorded by PIPELINE in chronological order."
  (check-type pipeline effect-pipeline)
  (with-lock ((%effect-pipeline-lock pipeline))
    (mapcar #'copy-list (reverse (copy-list (%effect-pipeline-audit-records pipeline))))))
(defun %effect-audit-record (effect context scope handler plugin-id status condition reason
                             started-at finished-at)
  (list :effect-id (effect-id effect)
        :effect-type (effect-type effect)
        :status status
        :reason reason
        :condition condition
        :handler-type (and handler (effect-handler-type handler))
        :handler-id (and handler (effect-handler-id handler))
        :handler-owner (and handler (effect-handler-owner handler))
        :context-id (context-id context)
        :runtime-id (context-runtime-id context)
        :execution-id (context-execution-id context)
        :plugin-id (or plugin-id (context-plugin-id context))
        :trace-id (context-trace-id context)
        :correlation-id (context-correlation-id context)
        :scope-id (and scope (scope-id scope))
        :metadata (copy-tree (effect-metadata effect))
        :started-at started-at
        :finished-at finished-at))

(defun %record-effect-result (pipeline effect context scope handler plugin-id status
                              &key value condition reason started-at)
  (let* ((finished-at (ailh-platform:platform-universal-time))
         (audit-record (%effect-audit-record effect context scope handler plugin-id status
                                            condition reason started-at finished-at))
         (result (make-instance 'effect-result
                                :effect effect
                                :status status
                                :value value
                                :condition condition
                                :handler handler
                                :context context
                                :audit-record audit-record)))
    (with-lock ((%effect-pipeline-lock pipeline))
      (let* ((records (cons audit-record
                            (%effect-pipeline-audit-records pipeline)))
             (limit (effect-pipeline-audit-limit pipeline)))
        (when (and limit (> (length records) limit))
          (incf (%effect-pipeline-audit-dropped-count pipeline)
                (- (length records) limit))
          (setf records (subseq records 0 limit)))
        (setf (%effect-pipeline-audit-records pipeline) records)))
    (let ((sink (effect-pipeline-audit-sink pipeline)))
      (when sink
        (handler-case
            (funcall sink audit-record)
          (error (condition)
            (with-lock ((%effect-pipeline-lock pipeline))
              (let ((errors
                      (cons (list :audit-record audit-record
                                  :condition condition
                                  :timestamp (ailh-platform:platform-universal-time))
                            (%effect-pipeline-audit-sink-errors pipeline))))
                (setf (%effect-pipeline-audit-sink-errors pipeline)
                      (if (> (length errors)
                             +default-effect-audit-sink-error-limit+)
                          (subseq errors 0
                                  +default-effect-audit-sink-error-limit+)
                          errors))))
            (diagnostics-emit
             context :error
             (format nil "Effect audit sink failed for effect ~S: ~A"
                     (effect-id effect) condition)
             :data (list :effect-id (effect-id effect)
                         :condition condition))))))
    result))
