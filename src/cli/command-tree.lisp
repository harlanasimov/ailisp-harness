(in-package #:ailh-cli)

;;; Clingon command tree for the headless CLI

(defclass cli-clingon-command (command)
  ()
  (:documentation "Clingon command specialization for AILisp Harness CLI help and version output."))

(defun %cli-clingon-command (name description &key sub-commands version long-description)
  (make-instance 'cli-clingon-command
                 :name name
                 :description description
                 :version version
                 :long-description long-description
                 :options (%cli-clingon-options)
                 :sub-commands sub-commands))

(defun %cli-leaf-command (name description)
  (%cli-clingon-command name description))

(defun %cli-group-command (name description &rest sub-commands)
  (%cli-clingon-command name description :sub-commands sub-commands))

(defun %cli-root-command ()
  "Build the clingon command tree for one CLI parsing pass."
  (%cli-clingon-command
   "ailisp-harness"
   "Headless control and session CLI."
   :version +cli-version+
   :long-description "Run `ailisp-harness <command> --help` for subcommand usage.

Exit codes: 0 ok, 1 runtime error, 2 usage, 3 not found, 4 profile/config error."
   :sub-commands
   (list
    (%cli-leaf-command "help" "Print the CLI usage text.")
    (%cli-leaf-command "version" "Print the product version and commit.")
    (%cli-group-command
     "serve" "Serve control, socket, ACP, or SDK transports."
     (%cli-leaf-command "control" "Serve the newline-delimited control protocol.")
     (%cli-leaf-command "sexp" "Serve the newline-delimited control protocol.")
     (%cli-leaf-command "socket" "Serve the loopback JSON-RPC control socket.")
     (%cli-leaf-command "acp" "Serve the ACP stdio protocol.")
     (%cli-leaf-command "sdk" "Serve the SDK stdio protocol."))
    (%cli-group-command
     "remote" "Operate against a remote control socket."
     (%cli-leaf-command "ping" "Ping the remote control socket.")
     (%cli-leaf-command "capabilities" "Query remote control capabilities.")
     (%cli-leaf-command "snapshot" "Fetch a remote control snapshot.")
     (%cli-leaf-command "follow" "Fetch remote events after a cursor.")
     (%cli-leaf-command "approvals" "List remote approval requests.")
     (%cli-leaf-command "questions" "List remote question requests.")
     (%cli-leaf-command "request" "Send an arbitrary control request method."))
    (%cli-leaf-command "snapshot" "Print the local application snapshot.")
    (%cli-leaf-command "capabilities" "Print the local application capabilities.")
    (%cli-leaf-command "follow" "Print bounded events after a cursor.")
    (%cli-leaf-command "approvals" "List approval requests.")
    (%cli-leaf-command "questions" "List question requests.")
    (%cli-group-command
     "sessions" "Manage durable sessions."
     (%cli-leaf-command "list" "List session summaries.")
     (%cli-leaf-command "create" "Create a session.")
     (%cli-leaf-command "resume" "Resume a session.")
     (%cli-leaf-command "update" "Update session metadata or title.")
     (%cli-leaf-command "fork" "Fork a session.")
     (%cli-leaf-command "export" "Export a session transcript.")
     (%cli-leaf-command "replay" "Replay a session.")
     (%cli-leaf-command "pick" "Interactively pick a session.")
     (%cli-leaf-command "query" "Query session summaries.")
     (%cli-leaf-command "projection" "Project a session.")
     (%cli-leaf-command "search" "Search a session.")
     (%cli-leaf-command "delete" "Delete a session."))
    (%cli-leaf-command "context" "Report model, prompt, instruction, and session context.")
    (%cli-leaf-command "model" "Report the effective provider and model.")
    (%cli-leaf-command "models" "List available models.")
    (%cli-leaf-command "orchestration" "Report orchestration state.")
    (%cli-group-command
     "skills" "Inspect or reload the skill catalog."
     (%cli-leaf-command "list" "List skills.")
     (%cli-leaf-command "reload" "Reload skills."))
    (%cli-group-command
     "workflows" "Inspect and run workflows."
     (%cli-leaf-command "list" "List workflows.")
     (%cli-leaf-command "run" "Run a workflow.")
     (%cli-leaf-command "resume" "Resume a workflow run.")
     (%cli-leaf-command "status" "Report workflow run status."))
    (%cli-group-command
     "config" "Inspect configuration."
     (%cli-leaf-command "dump" "Dump composed configuration."))
    (%cli-group-command
     "schema" "Inspect configuration schema."
     (%cli-leaf-command "dump" "Dump configuration schema."))
    (%cli-group-command
     "diagnostics" "Report runtime diagnostics."
     (%cli-leaf-command "report" "Report detailed diagnostics.")
     (%cli-leaf-command "summary" "Report a diagnostic summary."))
    (%cli-leaf-command "inspect" "Inspect composition and plugin-tree state.")
    (%cli-leaf-command "errors" "Print the error-code reference.")
    (%cli-group-command
     "plugin" "Manage plugins."
     (%cli-leaf-command "list" "List plugins.")
     (%cli-leaf-command "add" "Add a plugin.")
     (%cli-leaf-command "remove" "Remove a plugin.")
     (%cli-leaf-command "why" "Explain plugin activation.")
     (%cli-leaf-command "doctor" "Diagnose plugins.")
     (%cli-leaf-command "reload" "Reload a plugin.")
     (%cli-leaf-command "restart" "Restart a plugin."))
    (%cli-leaf-command "health" "Report runtime health.")
    (%cli-leaf-command "reload" "Reload runtime components.")
    (%cli-leaf-command "run" "Run one prompt against the agent.")
    (%cli-leaf-command "chat" "Start the interactive chat REPL or TUI.")
    (%cli-group-command
     "export" "Export session data."
     (%cli-leaf-command "otlp" "Export session events to OTLP/HTTP.")))))
