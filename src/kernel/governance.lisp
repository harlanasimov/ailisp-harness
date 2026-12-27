(in-package #:ailh-kernel)

(defun kernel-authorize (kernel operation &rest details)
  "Authorize OPERATION through KERNEL's governance hook.

DETAILS form the request context plist (for example :PLUGIN-ID, :SCOPE,
:SERVICE-ID, or :EVENT-TYPE). The hook defaults to allow-all and may return
(VALUES ALLOWED-P REASON). Returns true on success and signals
KERNEL-GOVERNANCE-DENIED when denied."
  (check-type kernel kernel)
  (let ((authorizer (kernel-governance-authorizer kernel)))
    (if (null authorizer)
        t
        (let ((request (append (list :operation operation
                                     :kernel kernel)
                               (copy-list details))))
          (multiple-value-bind (allowed reason)
              (funcall authorizer request)
            (if allowed
                t
                (let ((reason (or (and (stringp reason) reason)
                                  (and reason (princ-to-string reason))
                                  (getf details :reason)
                                  "Kernel governance denied the operation.")))
                  (error 'kernel-governance-denied
                         :operation operation
                         :plugin-id (getf details :plugin-id)
                         :reason reason
                         :request request))))))))

(defun kernel-failures (kernel)
  "Return fatal KERNEL-FAILURE conditions recorded by KERNEL in chronological order."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (reverse (copy-list (%kernel-failures kernel)))))

(defun kernel-clear-failures (kernel)
  "Clear recorded fatal failures from KERNEL and return KERNEL."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (setf (%kernel-failures kernel) '())
    kernel))

(defun kernel-report-failure (kernel operation cause &key reason)
  "Record a fatal Kernel consistency failure and notify the host callback.

Returns the structured KERNEL-FAILURE condition. The callback receives a report
plist; callback errors are isolated and reported through diagnostics. The
Kernel does not shut itself down; host/runtime orchestration performs shutdown."
  (check-type kernel kernel)
  (let* ((failure (make-condition 'kernel-failure
                                  :kernel kernel
                                  :operation operation
                                  :reason reason
                                  :cause cause))
         (report (list :kernel kernel
                       :condition failure
                       :operation operation
                       :reason reason
                       :cause cause
                       :timestamp (ailh-platform:platform-universal-time)))
         (callback (kernel-on-failure kernel)))
    (%with-kernel-operation-lock (kernel)
      (setf (%kernel-failures kernel)
            (%bounded-history-append
             (%kernel-failures kernel) failure
             (kernel-history-limit kernel))))
    (diagnostics-emit
     (kernel-context kernel) :error
     (format nil "Kernel fatal consistency failure during ~S~@[ (~A)~]: ~A."
             operation reason cause)
     :data (list :operation operation
                 :reason reason
                 :condition failure))
    (when callback
      (handler-case
          (funcall callback report)
        (error (callback-error)
          (diagnostics-emit (kernel-context kernel)
                            :error
                            (format nil "Kernel failure callback failed: ~A"
                                    callback-error)
                            :data (list :operation operation
                                        :condition callback-error)))))
    failure))
