(in-package #:lisp-harness.integrations)

(defparameter +integration-max-message-bytes+ (* 8 1024 1024)
  "Hard bound for one external JSON-RPC message/frame.")

(defun start-integration-process (&key command arguments working-directory environment)
  "Launch an interactive external process and return a shared transport process.

COMMAND must be an absolute existing file; no shell is invoked. ARGUMENTS are
explicit strings. WORKING-DIRECTORY must be an existing absolute directory.
ENVIRONMENT is an alist of (KEYWORD . STRING) entries; when omitted it defaults
to LANG=C. The child's stderr is captured to a private temporary file."
  (handler-case
      (start-transport-process :command command
                               :arguments arguments
                               :working-directory working-directory
                               :environment environment)
    (transport-invalid-config (condition)
      (error 'invalid-integration-config
             :reason (transport-error-reason condition)))
    (transport-error (condition)
      (error 'integration-error
             :reason (transport-error-reason condition)))))

(defun %process-read-line (process &key deadline cancellation-token
                                     (timeout-condition 'integration-timeout)
                                     (cancel-condition 'integration-cancelled)
                                     (max-bytes +integration-max-message-bytes+))
  "Read one LF-delimited UTF-8 line from PROCESS.

Return NIL at clean EOF; signal conditions for timeout/cancel or malformed
oversized data."
  (transport-read-line process
                       :deadline deadline
                       :cancellation-token cancellation-token
                       :cancellation-predicate #'%cancellation-requested-p
                       :timeout-condition timeout-condition
                       :cancel-condition cancel-condition
                       :protocol-condition 'data-validation-error
                       :transport-condition 'integration-error
                       :payload-condition 'integration-payload-too-large
                       :max-bytes max-bytes))

(defun %process-write-line (process text &key deadline cancellation-token
                                          (timeout-condition 'integration-timeout)
                                          (cancel-condition 'integration-cancelled))
  (transport-write-line process text
                        :deadline deadline
                        :cancellation-token cancellation-token
                        :cancellation-predicate #'%cancellation-requested-p
                        :timeout-condition timeout-condition
                        :cancel-condition cancel-condition
                        :transport-condition 'integration-error))

(defun %process-read-lsp-message (process &key deadline cancellation-token
                                             (timeout-condition 'integration-timeout)
                                             (cancel-condition 'integration-cancelled))
  "Read one Content-Length framed UTF-8 JSON message from PROCESS.

Return NIL at clean EOF before headers."
  (transport-read-content-length-message
   process
   :deadline deadline
   :cancellation-token cancellation-token
   :cancellation-predicate #'%cancellation-requested-p
   :timeout-condition timeout-condition
   :cancel-condition cancel-condition
   :protocol-condition 'data-validation-error
   :transport-condition 'integration-error
   :payload-condition 'integration-payload-too-large
   :max-message-bytes +integration-max-message-bytes+))

(defun %process-write-lsp-message (process text &key deadline cancellation-token
                                             (timeout-condition 'integration-timeout)
                                             (cancel-condition 'integration-cancelled))
  (transport-write-content-length-message
   process text
   :deadline deadline
   :cancellation-token cancellation-token
   :cancellation-predicate #'%cancellation-requested-p
   :timeout-condition timeout-condition
   :cancel-condition cancel-condition
   :transport-condition 'integration-error))

(defun integration-process-stderr (process &key (limit 4096))
  "Return up to LIMIT characters from PROCESS's captured stderr file."
  (transport-process-stderr process :limit limit))

(defun integration-process-alive-p (process)
  (transport-process-alive-p process))

(defun integration-process-close (process)
  "Close PROCESS streams and terminate the child if still alive."
  (transport-process-close process))
