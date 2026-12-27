(in-package #:mini-harness)

(defun %mini-harness-session-events ()
  (list
   (make-turn-start-event :turn 1)
   (make-message-event :message (make-user-message "mini-harness session prompt")
                       :delivery :normal :turn 1)
   (make-message-event :message (make-assistant-message "mini-harness session answer")
                       :delivery :normal :turn 1 :step 1)
   (make-turn-end-event :turn 1 :status :ok :stop-reason :completed)))

(defun mini-harness-session-demo (harness &key (session-id "mini-harness-session"))
  "Exercise the resolved :SESSION-PERSISTENCE core service with a roundtrip.

Opens a durable session handle, appends turn/message events, flushes and
closes it, then queries, projects, and exports the durable session. Returns a
summary plist."
  (check-type harness mini-harness)
  (let* ((service (mini-harness-service harness :session-persistence))
         (report (session-service-report service))
         (handle (session-service-open-handle
                  service session-id
                  :mode :write
                  :metadata (list :title "Mini-harness session")
                  :recover nil)))
    (unwind-protect
         (progn
           (session-handle-append-events handle (%mini-harness-session-events))
           (session-handle-flush handle))
      (session-handle-close handle))
    (let* ((query (session-service-query service :id session-id))
           (projection (session-service-project service session-id))
           (export-data (session-service-export-data service session-id)))
      (unless query
        (error 'mini-harness-error
               :reason (format nil "Durable session ~S was not found after write."
                               session-id)))
      (list :backend-kind (getf report :backend-kind)
            :session-id session-id
            :query-count (length query)
            :message-count (getf projection :message-count)
            :event-count (getf export-data :event-count)))))

(defun mini-harness-context-demo (harness
                                 &key
                                   (model "mini-harness-model")
                                   (session-id "mini-harness-context"))
  "Exercise the resolved :CONTEXT-CONTROLLER core service for one run.

Builds a per-run controller, assembles a context snapshot from the request
messages, and returns a summary plist."
  (check-type harness mini-harness)
  (let* ((controller (mini-harness-service harness :context-controller))
         (run-controller (context-controller-for-run
                          controller nil :model model))
         (request (list :model model
                        :session-id session-id
                        :messages (list (make-user-message
                                         "mini-harness context prompt"))))
         (prepared (prepare-run-context
                    run-controller nil request (mini-harness-context harness)))
         (snapshot (getf prepared :snapshot)))
    (unless snapshot
      (error 'mini-harness-error
             :reason "Context controller did not produce a context snapshot."))
    (list :controller-type (type-of controller)
          :run-controller-type (type-of run-controller)
          :snapshot-id (getf snapshot :id)
          :snapshot-message-count (length (getf snapshot :messages))
          :snapshot-model (getf snapshot :model))))

(defun mini-harness-workflow-demo (harness &key (workflow-id :mini-harness/demo))
  "Register and look up a workflow in the resolved :WORKFLOW-REGISTRY service."
  (check-type harness mini-harness)
  (let* ((registry (mini-harness-service harness :workflow-registry))
         (workflow (make-workflow
                    :id workflow-id
                    :description "Mini-harness workflow registry demo."
                    :steps (list (make-workflow-step
                                  :id :echo
                                  :prompt "Echo the mini-harness workflow prompt.")))))
    (workflow-registry-register registry workflow)
    (let ((found (workflow-registry-find registry workflow-id)))
      (unless (eq found workflow)
        (error 'mini-harness-error
               :reason (format nil "Workflow ~S was not found after registration."
                               workflow-id)))
      (list :workflow-id (workflow-id found)
            :workflow-ids (workflow-registry-ids registry)))))

(defun mini-harness-mcp-config-demo (harness
                                    &key (server-id "mini-harness-demo"))
  "Register a safe MCP server configuration in the resolved :MCP-MANAGER.

The server is registered but not started, so no external process runs."
  (check-type harness mini-harness)
  (let* ((manager (mini-harness-service harness :mcp-manager))
         (found (progn
                  (mcp-manager-register-server
                   manager
                   (list :id server-id
                         :command "/bin/sh"
                         :arguments '("-c" "exit 0")))
                  (mcp-manager-config manager server-id))))
    (unless found
      (error 'mini-harness-error
             :reason (format nil "MCP server ~S was not found after registration."
                             server-id)))
    (list :server-id (ailh-integrations:mcp-server-config-id found)
          :transport (ailh-integrations:mcp-server-config-transport found)
          :command (ailh-integrations:mcp-server-config-command found))))
