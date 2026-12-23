(in-package #:ailh-control)

;;; Human command registration/dispatch kept separate from query services

(defun %host-append-extension-event (host agent-id kind data)
  (let ((agent (ailh-kernel:with-best-effort-value (nil)
       (control-agent-find (control-host-plane host) agent-id))))
    (when agent
      (session-log-append (agent-event-log agent)
                          (make-extension-event
                           :kind kind
                           :data (%control-data data)
                           :source "control-human-command"))
      (%host-flush-agent-handle host agent-id))))

(defun control-host-register-human-command (host name &key description usage handler source)
  "Register a plugin/CLI human command on HOST's command registry."
  (check-type host control-host)
  (register-human-command (control-host-human-command-registry host)
                          name
                          :description description
                          :usage usage
                          :handler handler
                          :source source))

(defun control-host-dispatch-human-command (host name arguments &key agent-id context)
  "Dispatch slash command NAME with ARGUMENTS on HOST without touching model messages.

Emits :HUMAN-COMMAND.STARTED/:HUMAN-COMMAND.FINISHED/:HUMAN-COMMAND.FAILED
events and records matching extension events in the attached agent session log."
  (check-type host control-host)
  (unless (and (stringp name) (plusp (length name)))
    (error 'invalid-control-request
           :reason "Human command name must be a non-empty string."))
  (unless (or (null arguments) (stringp arguments))
    (error 'invalid-control-request
           :reason "Human command arguments must be a string or NIL."))
  (unless (or (null context) (control-message-safe-p context))
    (error 'invalid-control-request
           :reason "Human command context must be safe wire data."))
  (let* ((command-name (string-downcase (string-left-trim "/" name)))
         (arguments (or arguments ""))
         (base (list :command command-name
                     :arguments arguments
                     :agent-id agent-id)))
    (control-host-emit host :human-command.started base)
    (%host-append-extension-event host agent-id :human-command
                                  (append (list :phase :started) base))
    (handler-case
        (let* ((result
                 (dispatch-human-command
                  (control-host-human-command-registry host)
                  command-name
                  arguments
                  (append (list :host host
                                :agent-id agent-id)
                          (copy-list context))))
               (output (getf result :output))
               (finished (append base
                                 (list :ok-p t
                                       :action (getf result :action)
                                       :output (and output (%control-bounded-text output 4096))))))
          (control-host-emit host :human-command.finished finished)
          (%host-append-extension-event host agent-id :human-command
                                        (append (list :phase :finished) finished))
          result)
      (error (condition)
        (let ((failed (append base
                              (list :ok-p nil
                                    :condition (%condition-text condition)
                                    :condition-type (%condition-type condition)))))
          (control-host-emit host :human-command.failed failed)
          (%host-append-extension-event host agent-id :human-command
                                        (append (list :phase :failed) failed))
          (error condition))))))
