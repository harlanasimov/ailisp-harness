(in-package #:ailh-cli)

;;; CLI rendering, protocol helpers, and stream plumbing

(defun %print-data (stream data)
  "Print DATA as a readable, pretty-printed S-expression."
  (with-standard-io-syntax
    (let ((*print-readably* t)
          (*print-pretty* t)
          (*print-circle* nil)
          (*package* (find-package '#:keyword)))
      (prin1 data stream)
      (terpri stream)
      (finish-output stream))))

(defun %print-text (stream text)
  (write-string text stream)
  (unless (and (plusp (length text))
               (char= (char text (1- (length text))) #\Newline))
    (terpri stream))
  (finish-output stream))

(defun %cli-protocol-result (response &key (error-exit +exit-error+))
  (unless (and (listp response) (getf response :ok))
    (let ((error (getf response :error)))
      (error 'cli-error
             :reason (format nil "~A (~A)"
                             (or (getf error :message) "Control request failed.")
                             (or (getf error :code) :failed))
             :exit-code (case (getf error :code)
                          (:not-found +exit-not-found+)
                          (:invalid-request +exit-usage+)
                          (otherwise error-exit)))))
  (getf response :result))

(defun %cli-request (service method params &key (error-exit +exit-error+))
  (%cli-protocol-result (application-service-request service method :params params)
                        :error-exit error-exit))

(defun %stream-tty-p (stream)
  (handler-case
      (and (streamp stream) (interactive-stream-p stream))
    (error () nil)))

(defun %cli-streaming-enabled-p (context)
  (let ((options (cli-context-options context)))
    (cond
      ((getf options :stream) t)
      ((getf options :no-stream) nil)
      (t (cli-context-tty-p context)))))

(defun %cli-tui-enabled-p (context)
  (and (cli-context-tty-p context)
       (let ((options (cli-context-options context)))
         (or (getf options :tui)
             (and (not (getf options :plain)) t)))))

(defun %chat-prompt-read (context renderer)
  (if (typep renderer 'cli-tui)
      (cli-ui-prompt-line renderer "> ")
      (read-line (cli-context-input context) nil :eof)))

(defun %present-command-output (context renderer text)
  (let ((output (or text "")))
    (if (typep renderer 'cli-tui)
        (when (plusp (length output))
          (cli-ui-write-line renderer output :kind :command))
        (%print-text (cli-context-output context) output))))

(defun %make-cli-renderer (context streaming-p &key tui command-names)
  (let ((input (cli-context-input context))
        (output (cli-context-output context))
        (error-output (cli-context-error-output context))
        (on-event (cli-context-on-event context)))
    (cond
      ((cli-context-json-mode-p context)
       (make-cli-json-renderer :input input
                               :output output
                               :error-output error-output
                               :on-event on-event))
      (tui
       (make-cli-tui :input input
                     :output output
                     :error-output error-output
                     :streaming-p streaming-p
                     :interactive-p (cli-context-interactive-p context)
                     :tty-p (cli-context-tty-p context)
                     :workspace-root (cli-context-workspace-root context)
                     :on-event on-event
                     :command-names command-names))
      (t
       (make-cli-event-renderer
        :input input
        :output output
        :error-output error-output
        :streaming-p streaming-p
        :interactive-p (cli-context-interactive-p context)
        :tty-p (cli-context-tty-p context)
        :on-event on-event)))))

(defun %cli-read-stdin-all (stream &key (limit 1048576))
  (let ((output (make-string-output-stream))
        (count 0))
    (loop for character = (read-char stream nil :eof)
          until (eq character :eof)
          do (incf count)
             (when (> count limit)
               (%usage-error (format nil "Standard input prompt exceeds the ~D-character limit." limit)))
             (write-char character output))
    (let ((text (string-trim '(#\Space #\Tab #\Newline #\Return)
                             (get-output-stream-string output))))
      (when (zerop (length text))
        (%usage-error "Standard input prompt is empty."))
      text)))

(defun %cli-cursor-before (service)
  (application-service-current-cursor service))

(defun %cli-render-pending-events (service renderer after)
  (let ((batch (application-service-follow service :after after :limit 128)))
    (dolist (event (getf batch :events))
      (%process-cli-event renderer service nil event))))

(defun %cli-emit-attachment-events (service renderer attachments)
  (dolist (attachment attachments)
    (let ((event (application-service-emit
                  service :attachment.ingested
                  (append (list :run-id nil)
                          (first (service-attachment-event-data (list attachment)))))))
      (cli-render-event renderer event))))

(defun %cli-compact-with-events (service agent-id renderer reason)
  (let ((before (%cli-cursor-before service)))
    (application-service-compact-agent service agent-id :reason reason)
    (%cli-render-pending-events service renderer before)))

(defun %cli-write-json-or-text (context value formatter)
  (if (cli-context-json-mode-p context)
      (%cli-json-write (cli-context-output context) (cli-json-value value))
      (%print-text (cli-context-output context) (funcall formatter value))))

(defun %cli-format-workflow-result (result)
  (with-output-to-string (stream)
    (format stream "Workflow ~A run ~A status=~A steps=~D~@[ condition=~A~]~%"
            (getf result :workflow-id) (getf result :run-id)
            (getf result :status) (length (getf result :steps))
            (getf result :condition-text))
    (when (getf result :session-id)
      (format stream "Session: ~A~%" (getf result :session-id)))
    (dolist (step (getf result :steps))
      (format stream "  - ~A [~A]~@[ output=~A~]~%"
              (getf step :step-id) (getf step :status)
              (let ((output (getf step :output-preview)))
                (and output (plusp (length output)) output))))
    (when (getf result :final-output-preview)
      (format stream "Final: ~A~%" (getf result :final-output-preview)))))
