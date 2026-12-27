(in-package #:ailh-control)

(defun %control-run-for (host agent-id)
  "Resolve the active CONTROL-RUN for AGENT-ID on HOST.

Fiber execution does not inherit dynamic bindings, so hooks fall back to the
host's active run registry when *CONTROL-CURRENT-RUN* is unbound."
  (or *control-current-run*
      (%with-host-lock (host)
        (gethash agent-id (%host-active-runs host)))))

(defun %control-map-pre-step (host agent-id info)
  (let* ((run (%control-run-for host agent-id))
         (run-id (and run (control-run-id run)))
         (turn (getf info :turn))
         (step (getf info :step))
         (kind (getf info :kind))
         (tool-call (getf info :tool-call)))
    (when turn
      (let ((new-turn-p nil))
        (%with-host-lock (host)
          (let ((previous (gethash agent-id (%host-agent-turns host))))
            (unless (eql previous turn)
              (setf (gethash agent-id (%host-agent-turns host)) turn
                    new-turn-p t)
              (when new-turn-p
                (%host-emit-locked host :turn.started
                                   (list :agent-id agent-id
                                         :run-id run-id
                                         :turn turn))))))))
    (control-host-emit
     host :agent.pre-step
     (list :agent-id agent-id
           :run-id run-id
           :phase (getf info :phase)
           :turn turn
           :step step
           :kind kind
           :tool-call (%control-tool-call-data tool-call)))
    (control-host-emit
     host :step.started
     (list :agent-id agent-id
           :run-id run-id
           :turn turn
           :step step
           :kind kind
           :tool-call (%control-tool-call-data tool-call)))
    (when (and tool-call (eq kind :tool))
      (control-host-emit
       host :tool.requested
       (list :agent-id agent-id
             :run-id run-id
             :turn turn
             :step step
             :tool-call-id (tool-call-id tool-call)
             :tool-id (tool-call-name tool-call)
             :arguments (copy-tree (tool-call-arguments tool-call)))))))

(defun %control-map-turn-stopping (host agent-id info)
  (let* ((run (%control-run-for host agent-id))
         (condition (getf info :condition))
         (data (list :agent-id agent-id
                     :run-id (and run (control-run-id run))
                     :phase (getf info :phase)
                     :turn (getf info :turn)
                     :step (getf info :step)
                     :stop-reason (getf info :stop-reason)
                     :condition (%condition-text condition)
                     :condition-type (%condition-type condition))))
    (control-host-emit host :agent.turn-stopping data)
    (control-host-emit host :turn.finished
                       (list :agent-id agent-id
                             :run-id (and run (control-run-id run))
                             :turn (getf info :turn)
                             :stop-reason (getf info :stop-reason)
                             :condition (%condition-text condition)
                             :condition-type (%condition-type condition)))))

(defun %control-map-tool-event (host agent-id info)
  (let* ((run (%control-run-for host agent-id))
         (run-id (and run (control-run-id run)))
         (phase (getf info :phase))
         (tool-call (getf info :tool-call))
         (tool-call-id (or (getf info :tool-call-id)
                           (and tool-call (tool-call-id tool-call))))
         (tool-id (or (getf info :tool-id)
                      (and tool-call (tool-call-name tool-call))))
         (status (getf info :status))
         (outcome (getf info :outcome))
         (condition (getf info :condition))
         (turn (getf info :turn))
         (step (getf info :step)))
    (case phase
      (:started
       (control-host-emit
        host :tool.started
        (list :agent-id agent-id
              :run-id run-id
              :turn turn
              :step step
              :tool-call-id tool-call-id
              :tool-id tool-id
              :arguments (and tool-call (copy-tree (tool-call-arguments tool-call))))))
      (:finished
       (let* ((event-type (cond
                            ((eq outcome :denied) :tool.denied)
                            ((or (eq status :cancelled)
                                 (eq status :error)
                                 (eq status :unknown))
                             :tool.failed)
                            (t :tool.finished)))
              (data (list :agent-id agent-id
                          :run-id run-id
                          :turn turn
                          :step step
                          :tool-call-id tool-call-id
                          :tool-id tool-id
                          :status status
                          :outcome outcome
                          :condition (%condition-text condition)
                          :condition-type (%condition-type condition)
                          :output-preview (%control-bounded-text
                                           (getf info :observation) 512))))
         (control-host-emit host event-type data)
         (control-host-emit
          host :step.finished
          (list :agent-id agent-id
                :run-id run-id
                :turn turn
                :step step
                :kind :tool
                :status status
                :outcome outcome))
         (when (orchestration-tool-id-p tool-id)
           (handler-case
               (let ((agent (control-agent-find (control-host-plane host) agent-id)))
                 (when (and agent (agent-event-log agent))
                   (control-host-emit
                    host :orchestration.updated
                    (list :agent-id agent-id
                          :run-id run-id
                          :turn turn
                          :step step
                          :state (project-orchestration-state
                                  (agent-event-log agent))))))
             (error () nil)))))
      (t nil))))

(defun %control-map-assistant-stream (host agent-id info)
  (let* ((run (%control-run-for host agent-id))
         (run-id (and run (control-run-id run)))
         (event (getf info :stream-event))
         (turn (getf info :turn))
         (step (getf info :step))
         (attempt (getf info :attempt))
         (kind (stream-event-kind event))
         (base (list :agent-id agent-id
                     :run-id run-id
                     :turn turn
                     :step step
                     :attempt attempt)))
    (handler-case
        (cond
          ((typep event 'text-delta)
           (control-host-emit host :assistant.delta
                              (append base
                                      (list :kind :text-delta
                                            :text (text-delta-text event)
                                            :block-index (text-delta-block-index event)
                                            :index (stream-event-index event)
                                            :elapsed-seconds (stream-event-elapsed-seconds event)))))
          ((typep event 'reasoning-delta)
           (control-host-emit host :assistant.delta
                              (append base
                                      (list :kind :reasoning-delta
                                            :text (reasoning-delta-text event)
                                            :block-index (reasoning-delta-block-index event)
                                            :index (stream-event-index event)
                                            :elapsed-seconds (stream-event-elapsed-seconds event)))))
          ((typep event 'tool-call-delta)
           (control-host-emit host :assistant.tool-call-delta
                              (append base
                                      (list :block-index (tool-call-delta-block-index event)
                                            :tool-call-id (tool-call-delta-tool-call-id event)
                                            :tool-call-name (tool-call-delta-tool-call-name event)
                                            :arguments-delta (copy-tree (tool-call-delta-arguments-delta event))
                                            :index (stream-event-index event)
                                            :elapsed-seconds (stream-event-elapsed-seconds event)))))
          ((typep event 'usage-event)
           (let* ((usage (usage-event-usage event))
                  (usage-data (%control-usage-data usage)))
             (when run
               (%with-host-lock (host)
                 (%host-note-usage-locked run usage)))
             (control-host-emit host :assistant.usage
                                (append base (list :usage usage-data)))))
          ((typep event 'stream-finish)
           (let* ((usage (stream-finish-usage event))
                  (usage-data (%control-usage-data usage))
                  (error (stream-finish-error event)))
             (when usage
               (when run
                 (%with-host-lock (host)
                   (%host-note-usage-locked run usage)))
               (control-host-emit host :assistant.usage
                                  (append base (list :usage usage-data))))
             (control-host-emit host :assistant.stream-finished
                                (append base
                                        (list :finish-reason (stream-finish-finish-reason event)
                                              :usage usage-data
                                              :error (and error (%condition-text error))
                                              :error-type (and error (%condition-type error)))))
             (control-host-emit host :step.finished
                                (append base (list :kind :model
                                                   :finish-reason (stream-finish-finish-reason event))))))
          ((typep event 'block-start)
           (control-host-emit host :assistant.block
                              (append base (list :phase :start
                                                 :block-index (block-start-block-index event)
                                                 :block-type (block-start-block-type event)))))
          ((typep event 'block-end)
           (control-host-emit host :assistant.block
                              (append base (list :phase :end
                                                 :block-index (block-end-block-index event)
                                                 :block-type (block-end-block-type event)))))
          (t
           (control-host-emit host :assistant.stream
                              (append base (list :stream-kind kind)))))
      (error () nil))))

(defun %register-control-mappings (&optional (registry (current-event-catalog)))
  (register-event-handler registry :control :hook/pre-step
                          #'%control-map-pre-step :name :agent-event)
  (register-event-handler registry :control :hook/turn-stopping
                          #'%control-map-turn-stopping :name :agent-event)
  (register-event-handler registry :control :hook/tool-event
                          #'%control-map-tool-event :name :agent-event)
  (register-event-handler registry :control :hook/assistant-stream
                          #'%control-map-assistant-stream :name :agent-event)
  registry)

(%register-control-mappings)
