(in-package #:ailh-cli)

;;; Orchestration, skills, workflows, plugin, and health handlers

(defun %handle-orchestration (context service options positional)
  (let* ((session-id (or (second positional) (getf options :session)))
         (result (application-service-orchestration service :session-id session-id)))
    (%cli-write-json-or-text context result #'cli-format-orchestration-state))
  nil)

(defun %handle-skills (context service options positional)
  (declare (ignore options))
  (let ((subcommand (or (second positional) "list")))
    (cond
      ((string= subcommand "list")
       (%cli-write-json-or-text
        context
        (application-service-orchestration service)
        (lambda (result)
          (cli-format-orchestration-report (getf result :runtime)))))
      ((string= subcommand "reload")
       (let ((result (application-service-reload-skills service)))
         (%cli-write-json-or-text
          context
          result
          (lambda (value)
            (format nil "Skill catalog reloaded: ~{~A~^, ~}"
                    (or (getf (getf (getf value :runtime) :skills) :ids) '()))))))
      (t (%usage-error "skills supports list or reload."))))
  nil)

(defun %handle-workflows (context service profile options positional)
  (let* ((subcommand (or (second positional) "list"))
         (provider-id (or (%symbol-from-option (getf options :provider-id))
                          (headless-profile-provider-id profile)))
         (model (or (getf options :model)
                    (headless-profile-model profile))))
    (cond
      ((string= subcommand "list")
       (%cli-write-json-or-text
        context
        (getf (getf (application-service-orchestration service) :runtime) :workflows)
        (lambda (workflows)
          (let ((definitions (getf workflows :definitions)))
            (if (null definitions)
                "(no workflows)"
                (with-output-to-string (stream)
                  (dolist (workflow definitions)
                    (format stream "~A (~D steps)~@[ — ~A~]~%"
                            (getf workflow :id)
                            (getf workflow :step-count)
                            (getf workflow :description)))))))))
      ((string= subcommand "run")
       (let ((workflow-id (third positional)))
         (unless workflow-id
           (%usage-error "workflows run requires WORKFLOW-ID."))
         (let ((result (application-service-run-workflow
                        service workflow-id
                        :input (or (getf options :input) "")
                        :session-id (getf options :session)
                        :provider-id provider-id
                        :model model
                        :run-id (getf options :run-id))))
           (%cli-write-json-or-text context result #'%cli-format-workflow-result))))
      ((string= subcommand "resume")
       (let ((workflow-id (third positional))
             (run-id (or (fourth positional) (getf options :run-id)))
             (session-id (getf options :session)))
         (unless (and workflow-id run-id)
           (%usage-error "workflows resume requires WORKFLOW-ID and RUN-ID."))
         (unless session-id
           (%usage-error "workflows resume requires --session ID."))
         (let ((result (application-service-resume-workflow
                        service workflow-id run-id
                        :session-id session-id
                        :provider-id provider-id
                        :model model)))
           (%cli-write-json-or-text context result #'%cli-format-workflow-result))))
      ((string= subcommand "status")
       (let* ((session-id (or (third positional) (getf options :session)))
              (run-id (or (fourth positional) (getf options :run-id))))
         (unless session-id
           (%usage-error "workflows status requires SESSION-ID."))
         (let* ((result (application-service-orchestration service :session-id session-id))
                (runs (getf (getf result :state) :workflow-runs))
                (selected (if run-id
                              (remove-if-not
                               (lambda (run) (equal run-id (getf run :run-id)))
                               runs)
                              runs)))
           (%cli-write-json-or-text
            context
            selected
            (lambda (items)
              (if (null items)
                  "(no workflow runs)"
                  (with-output-to-string (stream)
                    (dolist (run items)
                      (format stream "~A/~A [~A] next-step=~A steps=~D~%"
                              (getf run :workflow-id) (getf run :run-id)
                              (getf run :status) (getf run :next-step-index)
                              (length (getf run :step-results)))))))))))
      (t (%usage-error "workflows supports list, run, resume, or status."))))
  nil)

(defun %format-plugin-action (result)
  (cond
    ((getf result :removed-p)
     (format nil "Removed plugin ~A (~A)~%"
             (getf result :plugin-id) (or (getf result :path) "-")))
    ((getf result :restarted-p)
     (format nil "Plugin ~A restarted status=~A stopped=~A~%"
             (getf result :plugin-id) (getf result :status)
             (getf result :stopped-p)))
    ((getf result :reloaded-p)
     (format nil "Plugin ~A reloaded status=~A replaced=~A transaction=~A~%"
             (getf result :plugin-id) (getf result :status)
             (getf result :replaced-p) (or (getf result :transaction-status) "-")))
    (t (service-format-plugin-report result))))

(defun %handle-plugin (context service positional options)
  (let* ((subcommand (or (second positional) "list"))
         (arg (third positional))
         (plugin-dir (getf options :plugin-dir)))
    (cond
      ((string= subcommand "list")
       (%cli-write-json-or-text
        context
        (application-service-plugin-list service :plugin-dir plugin-dir)
        #'service-format-plugin-report))
      ((string= subcommand "add")
       (if (getf options :system)
           (let ((id (or (getf options :id) arg))
                 (system (getf options :system))
                 (factory (getf options :factory))
                 (description (getf options :description)))
             (unless (and id factory)
               (%usage-error "plugin add --system requires --id and --factory."))
             (%cli-write-json-or-text
              context
              (application-service-plugin-add
               service
               :system system
               :id id
               :factory factory
               :description description
               :force (getf options :force)
               :plugin-dir plugin-dir)
              #'service-format-plugin-report))
           (progn
             (unless arg
               (%usage-error "plugin add requires a local plugin path or --system."))
             (%cli-write-json-or-text
              context
              (application-service-plugin-add
               service
               :path arg
               :force (getf options :force)
               :plugin-dir plugin-dir)
              #'service-format-plugin-report))))
      ((string= subcommand "remove")
       (unless arg (%usage-error "plugin remove requires PLUGIN-ID."))
       (%cli-write-json-or-text
        context
        (application-service-plugin-remove service arg :plugin-dir plugin-dir)
        #'%format-plugin-action))
      ((string= subcommand "why")
       (unless arg (%usage-error "plugin why requires PLUGIN-ID."))
       (%cli-write-json-or-text
        context
        (application-service-plugin-why service arg :plugin-dir plugin-dir)
        #'service-format-plugin-report))
      ((string= subcommand "doctor")
       (%cli-write-json-or-text
        context
        (application-service-plugin-doctor
         service :id arg :plugin-dir plugin-dir)
        #'service-format-plugin-report))
      ((string= subcommand "reload")
       (unless arg (%usage-error "plugin reload requires PLUGIN-ID."))
       (%cli-write-json-or-text
        context
        (application-service-plugin-reload service arg :plugin-dir plugin-dir)
        #'%format-plugin-action))
      ((string= subcommand "restart")
       (unless arg (%usage-error "plugin restart requires PLUGIN-ID."))
       (%cli-write-json-or-text
        context
        (application-service-plugin-restart service arg)
        #'%format-plugin-action))
      (t (%usage-error (format nil "plugin supports list, add, remove, why, doctor, reload, or restart; got ~A." subcommand)))))
  nil)

(defun %handle-health (context service options)
  (%cli-write-json-or-text
   context
   (application-service-health-report service :plugin-dir (getf options :plugin-dir))
   #'service-format-health-report))
