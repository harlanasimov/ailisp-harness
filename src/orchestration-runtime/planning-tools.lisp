(in-package #:ailh-orchestration-runtime)

;;; Additional planning/goal tools

(defun todo-tool-definition ()
  "Return the model-facing :TODO_WRITE tool definition."
  (make-tool-definition
   :id :todo_write
   :description "Write session todos."
   :parameters
   (list (make-tool-parameter
          :name :items
          :type 'list
          :required-p t))
   :side-effect-p nil))

(defun todo-tool-handler (target)
  "Return the :TODO_WRITE tool handler writing durable events to TARGET."
  (lambda (arguments execution-context)
    (declare (ignore execution-context))
    (let* ((items (getf arguments :items))
           (event (write-todos target items))
           (stored (project-todos target)))
      (declare (ignore event))
      (format nil "Wrote ~D todo item~:P." (length stored)))))

(defun exit-plan-tool-definition ()
  "Return the model-facing :EXIT_PLAN tool definition."
  (make-tool-definition
   :id :exit_plan
   :description "Exit soft plan mode with an optional summary."
   :parameters
   (list (make-tool-parameter :name :summary :type 'string :default ""))
   :side-effect-p nil))

(defun exit-plan-tool-handler (target)
  "Return the :EXIT_PLAN handler updating durable state in TARGET."
  (lambda (arguments execution-context)
    (declare (ignore execution-context))
    (exit-plan-mode target :summary (or (getf arguments :summary) ""))
    "Plan mode exited."))

(defun planning-tool-definitions ()
  "Return todo and exit-plan model tool definitions."
  (list (todo-tool-definition) (exit-plan-tool-definition)))

(defun planning-tool-handlers (target)
  "Return a tool-handler plist for todo and exit-plan tools over TARGET."
  (list :todo_write (todo-tool-handler target)
        :exit_plan (exit-plan-tool-handler target)))

(defun product-goal-tool-definitions ()
  "Return model-facing session goal tools."
  (list
   (make-tool-definition
    :id :goal_get
    :description "Session goal."
    :parameters nil)
   (make-tool-definition
    :id :goal_set
    :description "Set goal."
    :parameters (list (make-tool-parameter :name :text :type 'string :required-p t)
                      (make-tool-parameter :name :id :type 'string :default "goal")))
   (make-tool-definition
    :id :goal_continue
    :description "Continue goal."
    :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))
   (make-tool-definition
    :id :goal_complete
    :description "Complete goal."
    :parameters (list (make-tool-parameter :name :summary :type 'string :default "")))
   (make-tool-definition
    :id :goal_cancel
    :description "Cancel goal."
    :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))))

(defun %render-goal (goal)
  (if (null goal)
      "(no goal)"
      (format nil "goal ~A [~A] continuations=~D text=~A~@[ summary=~A~]~@[ reason=~A~]"
              (getf goal :id) (getf goal :status)
              (or (getf goal :continuations) 0)
              (getf goal :text)
              (getf goal :summary)
              (getf goal :last-reason))))

(defun product-planning-tool-definitions ()
  "Return model-facing planning tools (todo/plan/goal)."
  (append
   (list
    (todo-tool-definition)
    (make-tool-definition
     :id :plan_enter
     :description "Enter plan mode."
     :parameters (list (make-tool-parameter :name :reason :type 'string :default "")))
    (make-tool-definition
     :id :exit_plan_mode
     :description "Exit plan mode."
     :parameters (list (make-tool-parameter :name :summary :type 'string :default ""))))
   (product-goal-tool-definitions)))

(defun %product-planning-handlers (orchestration-runtime)
  (declare (ignore orchestration-runtime))
  (list
   :todo_write (lambda (arguments execution-context)
                 (%call-with-target
                  execution-context
                  (lambda (target)
                    (funcall (todo-tool-handler target) arguments execution-context))))
   :plan_enter (lambda (arguments execution-context)
                 (%call-with-target
                  execution-context
                  (lambda (target)
                    (enter-plan-mode target :reason (or (getf arguments :reason) ""))
                    "Plan mode entered.")))
   :exit_plan_mode (lambda (arguments execution-context)
                     (%call-with-target
                      execution-context
                      (lambda (target)
                        (exit-plan-mode target :summary (or (getf arguments :summary) ""))
                        "Plan mode exited.")))
   :goal_get (lambda (arguments execution-context)
               (declare (ignore arguments))
               (%call-with-target execution-context
                                  (lambda (target)
                                    (%render-goal (session-goal target)))))
   :goal_set (lambda (arguments execution-context)
               (%call-with-target
                execution-context
                (lambda (target)
                  (%render-goal
                   (set-session-goal target (getf arguments :text)
                                     :id (or (getf arguments :id) "goal"))))))
   :goal_continue (lambda (arguments execution-context)
                    (%call-with-target
                     execution-context
                     (lambda (target)
                       (%render-goal
                        (continue-session-goal target
                                               :reason (or (getf arguments :reason) ""))))))
   :goal_complete (lambda (arguments execution-context)
                    (%call-with-target
                     execution-context
                     (lambda (target)
                       (%render-goal
                        (complete-session-goal target
                                               :summary (or (getf arguments :summary) ""))))))
   :goal_cancel (lambda (arguments execution-context)
                  (%call-with-target
                   execution-context
                   (lambda (target)
                     (%render-goal
                      (cancel-session-goal target
                                           :reason (or (getf arguments :reason) ""))))))))

;;; Subagent and workflow model tools
