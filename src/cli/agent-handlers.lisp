(in-package #:ailh-cli)

;;; Run/chat/context/model command handlers and interactive session setup

(defun %cli-latest-session-id (service)
  (let ((summaries (application-service-session-summaries service)))
    (when summaries
      (getf (first (sort (copy-list summaries)
                         (lambda (left right)
                           (let ((left-time (or (getf left :updated-at) 0))
                                 (right-time (or (getf right :updated-at) 0)))
                             (if (= left-time right-time)
                                 (string> (getf left :id) (getf right :id))
                                 (> left-time right-time))))))
            :id))))

(defun %cli-continue-session-id (service)
  (or (%cli-latest-session-id service)
      (error 'cli-error
             :reason "No durable session is available to continue."
             :exit-code +exit-not-found+)))

(defun %cli-session-id-from-options (service options)
  (if (getf options :continue)
      (%cli-continue-session-id service)
      (getf options :session)))

(defun %cli-present-runtime-diagnostics (service renderer)
  "Show degraded-component diagnostics before a run/chat begins."
  (let* ((diagnostics (application-service-runtime-diagnostics service))
         (issues (getf diagnostics :issues)))
    (when issues
      (dolist (issue issues)
        (cli-ui-write-line
         renderer
         (format nil "[diagnostic] ~A" (cli-format-diagnostic-issue issue))
         :kind :diagnostic))
      (cli-ui-write-line
       renderer
       "[diagnostic] Degraded components may cause tool failures; run `diagnostics summary` for details."
       :kind :diagnostic))))

(defun %run-prompt (context service profile session-id prompt &key attachments content-blocks)
  (let* ((options (cli-context-options context))
         (provider-id (or (%symbol-from-option (getf options :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf options :model)
                    (headless-profile-model profile)))
         (system-prompt (or (getf options :system-prompt)
                            (headless-profile-system-prompt profile)))
         (max-turns (or (getf options :max-turns)
                        (headless-profile-max-turns profile)))
         (streaming-p (%cli-streaming-enabled-p context)))
    (unless provider-id
      (error 'invalid-headless-profile
             :reason "Profile or --provider-id must specify a provider id for run/chat."))
    (unless (and model (stringp model) (plusp (length model)))
      (error 'invalid-headless-profile
             :reason "Profile or --model must specify a model for run/chat."))
    (let* ((agent-id "cli-agent")
           (effective-session-id
             (or session-id
                 (application-service-new-id "cli")))
           (renderer (%make-cli-renderer context streaming-p))
           (cancel-state (make-cli-cancel-state))
           (session (make-cli-session :context context
                                      :profile profile
                                      :service service
                                      :agent-id agent-id
                                      :session-id effective-session-id
                                      :renderer renderer
                                      :cancel-state cancel-state)))
      (%cli-present-runtime-diagnostics service renderer)
      (application-service-create-agent
       service
       :id (cli-session-agent-id session)
       :provider-id provider-id
       :model model
       :session-id (cli-session-session-id session)
       :title (getf options :title)
       :system-prompt system-prompt
       :max-turns max-turns
       :streaming-p streaming-p)
      (when attachments
        (%cli-emit-attachment-events service renderer attachments))
      (when (getf options :compact)
        (%cli-compact-with-events service agent-id renderer "CLI --compact option."))
      (unwind-protect
           (call-with-cli-sigint-handler
            (lambda ()
              (let ((summary
                      (run-cli-agent-prompt service
                                            (cli-session-agent-id session)
                                            prompt
                                            (cli-session-renderer session)
                                            :max-turns max-turns
                                            :cancel-state (cli-session-cancel-state session)
                                            :content-blocks content-blocks)))
                (case (getf summary :status)
                  (:completed
                   (let ((final-message (or (getf summary :final-message) "")))
                     (cli-ui-present-final renderer final-message)
                     (values final-message effective-session-id)))
                  (:cancelled
                   (error 'cli-error
                          :reason "Agent run was cancelled."
                          :exit-code +exit-error+))
                  (otherwise
                   (error 'cli-error
                          :reason (format nil "Agent run failed: ~A"
                                          (or (getf summary :condition)
                                              (getf summary :status)))
                          :exit-code +exit-error+)))))
            :enabled (cli-context-tty-p context)
            :cancel-state cancel-state)
        (cli-ui-stop renderer)
        (handler-case
            (application-service-unregister-agent
             service (cli-session-agent-id session))
          (error () nil))))))

(defun %create-chat-agent (service agent-id provider-id model session-id
                          system-prompt max-turns streaming-p &key title)
  (application-service-create-agent
   service
   :id agent-id
   :provider-id provider-id
   :model model
   :session-id session-id
   :title title
   :system-prompt system-prompt
   :max-turns max-turns
   :streaming-p streaming-p))

(defun %replace-chat-agent (service agent-id state provider-id model session-id
                            system-prompt max-turns streaming-p)
  (handler-case
      (application-service-unregister-agent service agent-id)
    (error () nil))
  (%create-chat-agent service agent-id provider-id model session-id
                      system-prompt max-turns streaming-p)
  (setf (cli-command-state-agent-id state) agent-id
        (cli-command-state-session-id state) session-id
        (cli-command-state-provider-id state) provider-id
        (cli-command-state-model state) model)
  state)

(defun %dispatch-chat-command (context service agent-id renderer state trimmed
                                provider-id system-prompt max-turns streaming-p)
  (let* ((parsed (application-service-parse-human-command trimmed))
         (name (getf parsed :name))
         (arguments (getf parsed :arguments)))
    (if (not (application-service-find-human-command service name))
        (progn
          (%present-command-output context renderer
                                   (format nil "Unknown command /~A. Use /help." name))
          :continue)
        (let* ((result (application-service-dispatch-human-command
                        service name arguments
                        :agent-id agent-id
                        :context (list :session-id (cli-command-state-session-id state)
                                       :model (cli-command-state-model state)
                                       :permission-mode
                                       (cli-command-state-permission-mode state)
                                       :approval-policy
                                       (cli-command-state-approval-policy state))))
               (output (getf result :output)))
          (when (and output (plusp (length output)))
            (%present-command-output context renderer output))
          (case (getf result :action)
            (:quit :quit)
            ((:resume :model)
             (let ((new-session (or (getf result :session-id)
                                    (cli-command-state-session-id state)))
                   (new-model (or (getf result :model)
                                  (cli-command-state-model state))))
               (handler-case
                   (progn
                     (%replace-chat-agent
                      service agent-id state provider-id new-model
                      new-session system-prompt max-turns streaming-p)
                     (when (typep renderer 'cli-tui)
                       (cli-tui-set-status-field renderer :session new-session)
                       (cli-tui-set-status-field renderer :model new-model)))
                 (error (condition)
                   (cli-ui-write-line
                    renderer
                    (format nil "[error] Could not switch agent: ~A" condition)
                    :kind :error)))
               :continue))
            (otherwise :continue))))))

(defun %handle-chat-prompt (context service agent-id renderer trimmed
                            max-turns cancel-state &key content-blocks)
  (when (typep renderer 'cli-tui)
    (cli-ui-write-line renderer (format nil "> ~A" trimmed) :kind :user))
  (let ((summary (run-cli-agent-prompt service agent-id trimmed renderer
                                       :max-turns max-turns
                                       :cancel-state cancel-state
                                       :content-blocks content-blocks)))
    (case (getf summary :status)
      (:completed
       (cli-ui-present-final renderer (or (getf summary :final-message) "")))
      (:cancelled
       (cli-ui-write-line renderer
                          "[cancelled] run cancelled; session preserved."
                          :kind :cancelled))
      (otherwise
       (cli-ui-write-line
        renderer
        (format nil "[error] agent run failed: ~A"
                (or (getf summary :condition) (getf summary :status)))
        :kind :error)
       (unless (cli-context-interactive-p context)
         (error 'cli-error
                :reason (format nil "Agent run failed: ~A"
                                (or (getf summary :condition)
                                    (getf summary :status)))
                :exit-code +exit-error+))))))

(defun %handle-chat-body (context service profile options)
  (let* ((session-id (getf options :session))
         (provider-id (or (%symbol-from-option (getf options :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf options :model)
                    (headless-profile-model profile)))
         (system-prompt (or (getf options :system-prompt)
                            (headless-profile-system-prompt profile)))
         (max-turns (or (getf options :max-turns)
                        (headless-profile-max-turns profile)))
         (streaming-p (%cli-streaming-enabled-p context))
         (tui-p (%cli-tui-enabled-p context))
         (agent-id "cli-agent")
         (effective-session-id nil)
         (cancel-state (make-cli-cancel-state))
         (picker-used-p (not (null (getf options :pick-session))))
         (state nil)
         (renderer nil))
    (unless provider-id
      (error 'invalid-headless-profile
             :reason "Profile or --provider-id must specify a provider id for chat."))
    (unless (and model (stringp model) (plusp (length model)))
      (error 'invalid-headless-profile
             :reason "Profile or --model must specify a model for chat."))
    (when (getf options :continue)
      (setf session-id (%cli-continue-session-id service)))
    (when picker-used-p
      (setf session-id (getf (%cli-pick-session context service) :id)))
    (setf effective-session-id
          (or session-id
              (application-service-new-id "cli")))
    (setf state (make-cli-command-state
                 :service service
                 :profile profile
                 :agent-id agent-id
                 :session-id effective-session-id
                 :provider-id provider-id
                 :model model
                 :permission-mode (getf options :permission-mode)
                 :approval-policy (getf options :approval-policy)
                 :attachments (getf options :attach)
                 :images (getf options :image)
                 :files (getf options :file)))
    (install-cli-human-commands service state)
    (%create-chat-agent service agent-id provider-id model effective-session-id
                        system-prompt max-turns streaming-p
                        :title (getf options :title))
    (let* ((effective (application-service-runtime-effective-config service))
           (workspace-root (application-service-runtime-workspace-root service)))
      (when workspace-root
        (setf (cli-context-workspace-root context) workspace-root))
      (setf renderer
            (%make-cli-renderer
             context
             streaming-p
             :tui tui-p
             :command-names (application-service-human-command-names service)))
      (when (typep renderer 'cli-tui)
        (cli-tui-set-status-field renderer :session effective-session-id)
        (cli-tui-set-status-field renderer :model model)
        (cli-tui-set-status-field renderer :permission-mode
                                  (or (getf options :permission-mode)
                                      (and effective (getf effective :sandbox-mode))))
        (cli-tui-set-status-field renderer :approval-policy
                                  (or (getf options :approval-policy)
                                      (and effective (getf effective :approval-policy))))
        (cli-tui-enter renderer))
      (when (getf options :compact)
        (%cli-compact-with-events service agent-id renderer "CLI --compact option."))
      (%cli-present-runtime-diagnostics service renderer))
    (unwind-protect
         (call-with-cli-sigint-handler
          (lambda ()
            (block chat-loop
              (loop
                (let* ((line (%chat-prompt-read context renderer))
                       (trimmed (and (not (eq line :eof))
                                     (string-trim '(#\Space #\Tab #\Return) line))))
                  (when (eq line :eof)
                    (return-from chat-loop nil))
                  (when (and (typep renderer 'cli-tui) (stringp line))
                    (cli-tui-record-input renderer line))
                  (cond
                    ((zerop (length trimmed)) nil)
                    ((or (string-equal trimmed ":quit")
                         (string-equal trimmed ":exit")
                         (string-equal trimmed "quit"))
                     (return-from chat-loop nil))
                    ((application-service-parse-human-command trimmed)
                     (when (eq (%dispatch-chat-command
                                context service agent-id renderer state trimmed
                                provider-id system-prompt max-turns streaming-p)
                               :quit)
                       (return-from chat-loop nil)))
                    (t
                     (handler-case
                         (multiple-value-bind (annotated attachments)
                             (application-service-ingest-attachments
                              service
                              trimmed
                              (cli-command-state-attachments state))
                           (multiple-value-bind (content-blocks media-records)
                               (application-service-ingest-media-attachments
                                service
                                (cli-command-state-images state)
                                (cli-command-state-files state))
                             (setf (cli-command-state-attachments state) nil
                                   (cli-command-state-images state) nil
                                   (cli-command-state-files state) nil)
                             (when (or attachments media-records)
                               (%cli-emit-attachment-events
                                service renderer
                                (append attachments media-records)))
                             (%handle-chat-prompt context service agent-id renderer
                                                  annotated max-turns cancel-state
                                                  :content-blocks content-blocks)))
                       (invalid-cli-arguments (condition)
                         (cli-ui-write-line
                          renderer
                          (format nil "[error] ~A" (cli-error-reason condition))
                          :kind :error)
                         (when (cli-context-json-mode-p context)
                           (%cli-json-write (cli-context-output context)
                                            (cli-json-error-envelope condition :code :usage)))))))))))
          :enabled (cli-context-tty-p context)
          :cancel-state cancel-state)
      (when renderer
        (cli-ui-stop renderer))
      (handler-case
          (application-service-unregister-agent service agent-id)
        (error () nil)))))

(defun %handle-run-body (context service profile options positional)
  (let* ((args (cdr positional))
         (prompt-text
           (cond
             ((and args (null (cdr args)) (string= (first args) "-"))
              (%cli-read-stdin-all (cli-context-input context)))
             (t (format nil "~{~A~^ ~}" args)))))
    (when (zerop (length prompt-text))
      (%usage-error "run requires a prompt (or - to read from standard input)."))
    (multiple-value-bind (prompt attachments)
        (application-service-ingest-attachments
         service prompt-text (getf options :attach))
      (multiple-value-bind (content-blocks media-records)
          (application-service-ingest-media-attachments
           service
           (getf options :image)
           (getf options :file))
        (let ((session-id (%cli-session-id-from-options service options)))
          (%run-prompt context service profile session-id prompt
                       :attachments (append attachments media-records)
                       :content-blocks content-blocks)))))
  nil)

(defun %handle-context (context service profile options positional)
  (let* ((provider-id (or (%symbol-from-option (getf options :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf options :model)
                    (headless-profile-model profile)))
         (session-id (or (second positional) (getf options :session))))
    (when (getf options :compact)
      (%usage-error "--compact is only supported for run and chat."))
    (let ((report (application-service-context-report
                   service
                   :provider-id provider-id
                   :model model
                   :session-id session-id
                   :include-prompt (not (null (getf options :with-prompt)))
                   :include-instructions (not (null (getf options :with-instructions)))
                   :refresh t)))
      (let ((model-report (getf report :model))
            (prompt-report (getf report :prompt))
            (session-report (getf report :session)))
        (if (cli-context-json-mode-p context)
            (%cli-json-write
             (cli-context-output context)
             (cli-json-value (list :model model-report
                                   :prompt prompt-report
                                   :session session-report)))
            (%print-text
             (cli-context-output context)
             (cli-format-context-report nil
                                        :model-report model-report
                                        :prompt-report prompt-report
                                        :session-report session-report))))))
  nil)

(defun %handle-model (context service profile options positional)
  (let* ((provider-id (or (%symbol-from-option (second positional))
                          (%symbol-from-option (getf options :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf options :model)
                    (headless-profile-model profile)))
         (report (application-service-runtime-model-report
                  service :provider-id provider-id :model model)))
    (if (cli-context-json-mode-p context)
        (%cli-json-write (cli-context-output context) (cli-json-value report))
        (%print-text (cli-context-output context) (cli-format-model-report report))))
  nil)

(defun %handle-models (context service profile options positional)
  (let* ((provider-id (or (%symbol-from-option (second positional))
                          (%symbol-from-option (getf options :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf options :model)
                    (headless-profile-model profile)))
         (base (application-service-runtime-model-report
                service :provider-id provider-id :model model))
         (refresh-p (not (null (getf options :refresh))))
         (auto-refresh-p (and (not refresh-p)
                              (not (getf options :offline))
                              (getf base :provider-found-p)
                              (getf base :credential-available-p)))
         (report
           (cond
             ((not (getf base :provider-found-p)) base)
             ((or refresh-p auto-refresh-p)
              (handler-case
                  (application-service-runtime-model-report
                   service :provider-id provider-id :model model
                   :refresh-models t)
                (error (condition)
                  (if refresh-p
                      (error condition)
                      (append (copy-list base)
                              (list :remote-error (princ-to-string condition)))))))
             (t base)))
         (resolved-provider-id (or (getf report :provider-id) provider-id))
         (catalog (getf report :provider-catalog))
         (models (or (getf report :models)
                     (getf catalog :models)
                     '()))
         (result
           (list :provider-id resolved-provider-id
                 :provider-found-p (getf report :provider-found-p)
                 :registered-providers (getf report :registered-providers)
                 :default-model (or (getf report :model)
                                    (getf catalog :default-model))
                 :credential-available-p (getf report :credential-available-p)
                 :source (string-downcase
                          (string (or (getf report :model-list-source)
                                      (if models :catalog :none))))
                 :remote-p (getf report :model-list-remote-p)
                 :model-count (length models)
                 :available-models (mapcar (lambda (entry)
                                             (or (getf entry :id)
                                                 (getf entry :model)))
                                           models)
                 :models models)))
    (cond
      ((and resolved-provider-id (not (getf report :provider-found-p)))
       (error 'cli-error
              :reason (format nil "No provider with id ~A is registered."
                              resolved-provider-id)
              :exit-code +exit-not-found+))
      ((null resolved-provider-id)
       (error 'invalid-cli-arguments
              :reason "No provider is configured for `models`."))
      (t
       (when (getf report :remote-error)
         (setf result (append result
                              (list :remote-error (getf report :remote-error)))))
       (%cli-write-json-or-text context result #'cli-format-model-list))))
  nil)

(defun %format-reload-result (result)
  (with-output-to-string (stream)
    (format stream "Reload: ok=~A~%" (getf result :ok))
    (dolist (entry (getf result :results))
      (format stream "  ~A: reloaded=~A~@[ reason=~A~]~@[ error=~A~]~%"
              (getf entry :kind)
              (getf entry :reloaded-p)
              (getf entry :reason)
              (getf entry :error)))))

(defun %handle-reload (context service options positional)
  (declare (ignore options))
  (let* ((target (string-downcase (or (second positional) "all")))
         (result (application-service-reload service target)))
    (%cli-write-json-or-text context result #'%format-reload-result)))

(defun %handle-chat (context service profile options)
  (application-service-launch-mode
   service
   (if (%cli-tui-enabled-p context) :tui :headless)
   :launcher (lambda (host arguments)
               (declare (ignore host arguments))
               (%handle-chat-body context service profile options))))

(defun %handle-run (context service profile options positional)
  (application-service-launch-mode
   service :headless
   :launcher (lambda (host arguments)
               (declare (ignore host arguments))
               (%handle-run-body context service profile options positional))))
