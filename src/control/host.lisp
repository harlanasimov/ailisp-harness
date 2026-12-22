(in-package #:lisp-harness.control)

;;; UI-neutral control host

(defvar *control-host* nil
  "Optional default <CONTROL-HOST> used by SLY/SLIME/Emacs bridge calls.

Bind or install it explicitly; core modules never read it.")

(defvar *control-current-run* nil
  "Dynamically bound <CONTROL-RUN> while an agent run executes in a control host.")

(defclass <control-run> ()
  ((run-id :initarg :run-id :reader control-run-id)
   (agent-id :initarg :agent-id :reader control-run-agent-id)
   (agent :initarg :agent :reader control-run-agent)
   (session-id :initarg :session-id :initform nil :reader control-run-session-id)
   (prompt :initarg :prompt :initform nil :reader control-run-prompt)
   (max-turns :initarg :max-turns :initform nil :reader control-run-max-turns)
   (status :initarg :status :initform :running :accessor control-run-status)
   (stop-reason :initarg :stop-reason :initform nil :accessor control-run-stop-reason)
   (turns :initarg :turns :initform 0 :accessor control-run-turns)
   (final-message :initarg :final-message :initform nil :accessor control-run-final-message)
   (condition-text :initarg :condition-text :initform nil :accessor control-run-condition-text)
   (condition-type :initarg :condition-type :initform nil :accessor control-run-condition-type)
   (usage-prompt-tokens :initform nil :accessor %control-run-usage-prompt-tokens)
   (usage-completion-tokens :initform nil :accessor %control-run-usage-completion-tokens)
   (usage-total-tokens :initform nil :accessor %control-run-usage-total-tokens)
   (token :initarg :token :reader control-run-token)
   (thread :initarg :thread :initform nil :accessor control-run-thread)))

(defclass <control-approval> ()
  ((request-id :initarg :request-id :reader control-approval-request-id)
   (status :initarg :status :initform :pending :accessor control-approval-status)
   (approved-p :initarg :approved-p :initform nil :accessor control-approval-approved-p)
   (reason :initarg :reason :initform nil :accessor control-approval-reason)
   (timed-out-p :initarg :timed-out-p :initform nil :accessor control-approval-timed-out-p)
   (cancelled-p :initarg :cancelled-p :initform nil :accessor control-approval-cancelled-p)
   (agent-id :initarg :agent-id :initform nil :reader control-approval-agent-id)
   (run-id :initarg :run-id :initform nil :reader control-approval-run-id)
   (tool-call-id :initarg :tool-call-id :initform nil :reader control-approval-tool-call-id)
   (tool-id :initarg :tool-id :initform nil :reader control-approval-tool-id)
   (arguments :initarg :arguments :initform nil :reader control-approval-arguments)
   (permission :initarg :permission :initform nil :reader control-approval-permission)))

(defclass <control-question> ()
  ((request-id :initarg :request-id :reader control-question-request-id)
   (prompt :initarg :prompt :reader control-question-prompt)
   (options :initarg :options :initform nil :reader control-question-options)
   (context :initarg :context :initform nil :reader control-question-context)
   (status :initarg :status :initform :pending :accessor control-question-status)
   (answer :initarg :answer :initform nil :accessor control-question-answer)
   (timed-out-p :initform nil :accessor control-question-timed-out-p)
   (cancelled-p :initform nil :accessor control-question-cancelled-p)))

(defclass <control-subscription> ()
  ((host :initarg :host :reader control-subscription-host)
   (cursor :initarg :cursor :accessor %control-subscription-cursor)
   (limit :initarg :limit :initform +control-default-follow-limit+
          :reader control-subscription-limit)
   (closed-p :initarg :closed-p :initform nil :accessor control-subscription-closed-p)))

(defclass <control-host> ()
  ((plane :initarg :plane :reader control-host-plane)
   (auth-token :initarg :auth-token :reader control-host-auth-token)
   (session-backend :initarg :session-backend :reader control-host-session-backend)
   (context :initarg :context :reader control-host-context)
   (agent-factory :initarg :agent-factory :initform nil :reader control-host-agent-factory)
   (event-limit :initarg :event-limit :reader control-host-event-limit)
   (approval-timeout :initarg :approval-timeout :reader control-host-approval-timeout)
   (question-timeout :initarg :question-timeout :reader control-host-question-timeout)
   (events :initform nil :accessor %host-events)
   (next-sequence :initform 1 :accessor %host-next-sequence)
   (request-counter :initform 0 :accessor %host-request-counter)
   (run-counter :initform 0 :accessor %host-run-counter)
   (approval-counter :initform 0 :accessor %host-approval-counter)
   (question-counter :initform 0 :accessor %host-question-counter)
   (session-counter :initform 0 :accessor %host-session-counter)
   (runs :initform (make-hash-table :test #'equal) :reader %host-runs)
   (run-order :initform '() :accessor %host-run-order)
   (active-runs :initform (make-hash-table :test #'equal) :reader %host-active-runs)
   (approvals :initform (make-hash-table :test #'equal) :reader %host-approvals)
   (approval-order :initform '() :accessor %host-approval-order)
   (questions :initform (make-hash-table :test #'equal) :reader %host-questions)
   (question-order :initform '() :accessor %host-question-order)
   (agent-sessions :initform (make-hash-table :test #'equal) :reader %host-agent-sessions)
   (agent-handles :initform (make-hash-table :test #'equal) :reader %host-agent-handles)
   (agent-turns :initform (make-hash-table :test #'equal) :reader %host-agent-turns)
   (human-commands :initarg :human-commands
                   :initform (make-human-command-registry)
                   :reader control-host-human-command-registry)
   (mutex :initarg :mutex :initform nil :reader %host-mutex))
  (:documentation "UI-neutral control host owning registries, durable sessions, async runs, approvals, questions, and an ordered bounded event ring."))

#+sb-thread
(defmacro %with-host-lock ((host) &body body)
  `(sb-thread:with-mutex ((%host-mutex ,host)) ,@body))

#-sb-thread
(defmacro %with-host-lock ((host) &body body)
  `(progn ,host ,@body))

(defun make-control-host (&key (plane (make-control-plane))
                               (session-backend (make-memory-session-backend))
                               (event-limit 1024)
                               (approval-timeout 300)
                               (question-timeout 300)
                               auth-token
                               (context (make-context))
                               agent-factory
                               (human-commands (make-human-command-registry)))
  "Create a <CONTROL-HOST>.

AUTH-TOKEN defaults to a random token; a non-empty explicit token is allowed
for local clients/CLI. Approvals and questions are bounded by their timeouts
(NIL disables waiting limits). The event history is bounded by EVENT-LIMIT."
  (check-type event-limit (integer 1))
  (dolist (timeout (list approval-timeout question-timeout))
    (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
      (error 'invalid-control-request
             :reason (format nil "Control timeout must be NIL or a positive real, got ~S."
                             timeout))))
  (when (and agent-factory (not (functionp agent-factory)))
    (error 'invalid-control-request
           :reason "Control host agent factory must be NIL or a function."))
  (check-type plane <control-plane>)
  (check-type session-backend <session-backend>)
  (check-type context <context>)
  (check-type human-commands <human-command-registry>)
  (let ((token (if auth-token
                   (%validate-control-auth-token auth-token)
                   (make-control-auth-token))))
    (make-instance '<control-host>
                   :plane plane
                   :session-backend session-backend
                   :context context
                   :agent-factory agent-factory
                   :human-commands human-commands
                   :event-limit event-limit
                   :approval-timeout approval-timeout
                   :question-timeout question-timeout
                   :auth-token token
                   :mutex #+sb-thread (sb-thread:make-mutex :name "control-host"))))

(defun install-control-host (host)
  "Install HOST as the optional default control host and return HOST."
  (check-type host <control-host>)
  (setf *control-host* host))

(defun default-control-host ()
  "Return the installed default control host or signal CONTROL-HOST-MISSING."
  (or *control-host*
      (error 'control-host-missing)))

(defun %param-plist-p (params)
  (and (%proper-list-p params) (evenp (length params))))

(defun %validate-params (params)
  (unless (%param-plist-p params)
    (error 'invalid-control-request
           :reason (format nil "Control params must be a property list, got ~S." params)))
  params)

(defun %param (params key &optional default)
  (getf params key default))

(defun %has-param-p (params key)
  (loop for (candidate nil) on params by #'cddr
        thereis (eq candidate key)))

(defun %require-string (params key &key allow-empty)
  (let ((value (%param params key)))
    (unless (and (stringp value)
                 (or allow-empty (plusp (length value))))
      (error 'invalid-control-request
             :reason (format nil "Parameter ~S must be a non-empty string." key)))
    value))

(defun %require-boolean (params key &key (default nil))
  (let ((value (%param params key default)))
    (unless (member value '(t nil))
      (error 'invalid-control-request
             :reason (format nil "Parameter ~S must be T or NIL." key)))
    value))

(defun %agent-id-param (params)
  (cond
    ((%has-param-p params :agent-id) (%param params :agent-id))
    ((%has-param-p params :id) (%param params :id))
    (t
     (error 'invalid-control-request
            :reason "Control request requires :AGENT-ID."))))

;;; Ordered bounded event stream

(defun %host-emit-locked (host type data)
  (unless (keywordp type)
    (error 'invalid-control-request
           :reason "Control event type must be a keyword."))
  (let* ((sequence (%host-next-sequence host))
         (event (list :sequence sequence
                      :type type
                      :data (%control-data data))))
    (setf (%host-next-sequence host) (1+ sequence))
    (push event (%host-events host))
    (let ((limit (control-host-event-limit host)))
      (when (> (length (%host-events host)) limit)
        (setf (%host-events host)
              (subseq (%host-events host) 0 limit))))
    event))

(defun control-host-emit (host type data)
  "Append a typed event to HOST's ordered bounded event stream and return it."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (%host-emit-locked host type data)))

(defun %host-current-cursor-locked (host)
  (1- (%host-next-sequence host)))

(defun control-host-current-cursor (host)
  "Return the latest event sequence cursor for HOST."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (%host-current-cursor-locked host)))

(defun %host-event-floor-locked (host)
  (let ((oldest (car (last (%host-events host)))))
    (and oldest (getf oldest :sequence))))

(defun %validate-follow-args (after limit)
  (unless (or (null after) (and (integerp after) (>= after 0)))
    (error 'invalid-control-cursor :cursor after))
  (unless (and (integerp limit)
               (>= limit 1)
               (<= limit +control-max-follow-limit+))
    (error 'invalid-control-request
           :reason (format nil "Follow limit must be an integer from 1 to ~D."
                           +control-max-follow-limit+)))
  (let ((effective-after (or after 0)))
    (values effective-after
            (or limit +control-default-follow-limit+))))

(defun control-host-follow (host &key after (limit +control-default-follow-limit+))
  "Return a bounded event batch after cursor AFTER.

Result plist: :CURSOR (cursor to send on next follow), :LATEST-CURSOR,
:EVENTS ascending, and :MORE-P. When AFTER predates retained events,
CONTROL-RESYNC-REQUIRED is signaled so clients request a fresh snapshot."
  (check-type host <control-host>)
  (multiple-value-bind (effective-after effective-limit)
      (%validate-follow-args after limit)
    (%with-host-lock (host)
      (let* ((current (%host-current-cursor-locked host))
             (floor (%host-event-floor-locked host))
             (ascending (reverse (%host-events host))))
        (when (> effective-after current)
          (error 'invalid-control-cursor :cursor effective-after))
        (when (and floor (< effective-after (1- floor)))
          (error 'control-resync-required
                 :cursor effective-after
                 :earliest floor))
        (let* ((candidates
                 (remove-if (lambda (event)
                              (<= (getf event :sequence) effective-after))
                            ascending))
               (batch (subseq candidates 0 (min effective-limit (length candidates))))
               (next-cursor (if batch
                                (getf (car (last batch)) :sequence)
                                effective-after)))
          (list :cursor next-cursor
                :latest-cursor current
                :events batch
                :more-p (> (length candidates) (length batch))))))))

(defun control-host-subscribe (host &key after (limit +control-default-follow-limit+))
  "Create a polling subscription over HOST's ordered event stream."
  (check-type host <control-host>)
  (multiple-value-bind (effective-after effective-limit)
      (%validate-follow-args after limit)
    (let ((result (control-host-follow host :after effective-after :limit 1)))
      (declare (ignore result))
      (make-instance '<control-subscription>
                     :host host
                     :cursor effective-after
                     :limit effective-limit))))

(defun control-subscription-cursor (subscription)
  "Return SUBSCRIPTION's next cursor."
  (check-type subscription <control-subscription>)
  (%control-subscription-cursor subscription))

(defun control-subscription-poll (subscription &key (limit nil))
  "Poll SUBSCRIPTION, update its cursor, and return the follow result.

A closed subscription signals INVALID-CONTROL-REQUEST."
  (check-type subscription <control-subscription>)
  (when (control-subscription-closed-p subscription)
    (error 'invalid-control-request
           :reason "Control subscription is closed."))
  (let* ((effective-limit (or limit (control-subscription-limit subscription)))
         (result (control-host-follow (control-subscription-host subscription)
                                      :after (%control-subscription-cursor subscription)
                                      :limit effective-limit)))
    (setf (%control-subscription-cursor subscription) (getf result :cursor))
    result))

(defun control-subscription-close (subscription)
  "Close SUBSCRIPTION and mark it inactive."
  (check-type subscription <control-subscription>)
  (setf (control-subscription-closed-p subscription) t)
  subscription)

;;; Capabilities and snapshot

(defparameter +control-methods+
  '(:ping :capabilities :snapshot :follow :diagnostics
    :session/create :session/list :session/get :session/resume :session/query
    :session/projection :session/search :session/delete
    :session/update :session/fork :session/export :session/replay
    :errors :inspect/error-codes :diagnostics/report
    :agent/create :agent/list :agent/get :agent/remove :agent/prompt
    :agent/steer :agent/followup :agent/cancel :agent/context :agent/compact
    :approval/list :approval/decide
    :question/ask :question/list :question/answer
    :inspect/kernel :inspect/plugins :inspect/kernel-config
    :inspect/kernel-config-schema :inspect/kernel-services
    :inspect/kernel-transactions :inspect/store-sessions
    :inspect/store-session :inspect/agents :inspect/agent-trace
    :orchestration/get :orchestration/skills/reload
    :orchestration/workflow/run :orchestration/workflow/resume
    :orchestration/subagents :orchestration/subagent/cancel))

(defun control-host-capabilities (host)
  "Return capability discovery data for HOST."
  (check-type host <control-host>)
  (list :protocol-version +control-protocol-version+
        :methods (copy-list +control-methods+)
        :features '(:snapshot :cursor-follow :reconnect :bounded-events
                    :subscriptions :approvals :questions :async-runs
                    :steering :local-auth :stdio :socket :sessions :agents
                    :session-projections :session-search :error-codes
                    :diagnostics-report
                    :live-events :streaming :human-commands :interactive-control
                    :session-update :session-fork :session-export :session-replay
                    :context-reports :agent-compaction
                    :orchestration :skill-catalog :tasks :jobs :subagents
                    :workflows :workflow-runs :remote-control :socket-client
                    :model-routing :provider-capability-catalog)
        :auth-required-p t
        :max-follow-limit +control-max-follow-limit+
        :event-limit (control-host-event-limit host)
        :session-backend (prin1-to-string
                          (type-of (control-host-session-backend host)))))

(defun %safe-inspect-call (function)
  (handler-case (funcall function)
    (error () nil)))

(defun %host-session-summaries-locked (host &key id metadata limit)
  (session-backend-query (control-host-session-backend host)
                         :id id
                         :metadata metadata
                         :limit limit))

(defun %host-approval-snapshot (approval)
  (list :request-id (control-approval-request-id approval)
        :status (control-approval-status approval)
        :approved-p (control-approval-approved-p approval)
        :reason (control-approval-reason approval)
        :timed-out-p (control-approval-timed-out-p approval)
        :cancelled-p (control-approval-cancelled-p approval)
        :agent-id (control-approval-agent-id approval)
        :run-id (control-approval-run-id approval)
        :tool-call-id (control-approval-tool-call-id approval)
        :tool-id (control-approval-tool-id approval)
        :arguments (copy-tree (control-approval-arguments approval))
        :permission (copy-tree (control-approval-permission approval))))

(defun %host-question-snapshot (question)
  (list :request-id (control-question-request-id question)
        :status (control-question-status question)
        :prompt (control-question-prompt question)
        :options (copy-list (control-question-options question))
        :context (copy-tree (control-question-context question))
        :answer (control-question-answer question)
        :timed-out-p (control-question-timed-out-p question)
        :cancelled-p (control-question-cancelled-p question)))

(defun control-host-approvals (host &key pending-only)
  "Return approval request summaries for HOST in creation order."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let ((entries (mapcar (lambda (id) (gethash id (%host-approvals host)))
                           (copy-list (%host-approval-order host)))))
      (mapcar #'%host-approval-snapshot
              (if pending-only
                  (remove-if-not (lambda (entry)
                                   (eq (control-approval-status entry) :pending))
                                 entries)
                  entries)))))

(defun control-host-questions (host &key pending-only)
  "Return question request summaries for HOST in creation order."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let ((entries (mapcar (lambda (id) (gethash id (%host-questions host)))
                           (copy-list (%host-question-order host)))))
      (mapcar #'%host-question-snapshot
              (if pending-only
                  (remove-if-not (lambda (entry)
                                   (eq (control-question-status entry) :pending))
                                 entries)
                  entries)))))

(defun control-host-run-summary (host run)
  "Return a safe summary plist for control RUN."
  (declare (ignore host))
  (check-type run <control-run>)
  (list :run-id (control-run-id run)
        :agent-id (control-run-agent-id run)
        :session-id (control-run-session-id run)
        :status (control-run-status run)
        :stop-reason (control-run-stop-reason run)
        :turns (control-run-turns run)
        :final-message (control-run-final-message run)
        :condition (control-run-condition-text run)
        :condition-type (control-run-condition-type run)
        :usage (when (or (%control-run-usage-prompt-tokens run)
                         (%control-run-usage-completion-tokens run)
                         (%control-run-usage-total-tokens run))
                 (list :prompt-tokens (%control-run-usage-prompt-tokens run)
                       :completion-tokens (%control-run-usage-completion-tokens run)
                       :total-tokens (%control-run-usage-total-tokens run)))))

(defun control-host-snapshot (host)
  "Return a full UI-neutral snapshot plus the current event cursor."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let* ((plane (control-host-plane host))
           (kernel-ids (control-kernel-ids plane))
           (agent-ids (control-agent-ids plane))
           (store-ids (control-store-ids plane))
           (runs (mapcar (lambda (run-id)
                           (control-host-run-summary host
                                                     (gethash run-id (%host-runs host))))
                         (copy-list (%host-run-order host))))
           (approvals (mapcar
                       (lambda (id) (%host-approval-snapshot
                                     (gethash id (%host-approvals host))))
                       (copy-list (%host-approval-order host))))
           (questions (mapcar
                       (lambda (id) (%host-question-snapshot
                                     (gethash id (%host-questions host))))
                       (copy-list (%host-question-order host))))
           (store-sessions
             (loop for store-id in store-ids
                   append (or (%safe-inspect-call
                               (lambda () (sessions-data plane store-id)))
                              '()))))
      (list :protocol-version +control-protocol-version+
            :cursor (%host-current-cursor-locked host)
            :capabilities (control-host-capabilities host)
            :kernels (mapcar (lambda (id) (%safe-inspect-call
                                            (lambda () (kernel-data plane id))))
                             kernel-ids)
            :agents (mapcar (lambda (id) (%safe-inspect-call
                                           (lambda () (agent-summary-data plane id))))
                            agent-ids)
            :sessions (%host-session-summaries-locked host)
            :store-sessions store-sessions
            :runs runs
            :approvals approvals
            :questions questions
            :orchestration
            (let* ((context (control-host-context host))
                   (orchestration (context-orchestration-runtime context)))
              (and orchestration (orchestration-runtime-report orchestration)))))))

(defun %agent-summary-data (plane id)
  (let ((agent (control-agent-find plane id)))
    (list :id id
          :provider-id (agent-provider-id agent)
          :model (agent-model agent)
          :running-p (agent-running-p agent)
          :message-count (length (conversation-messages (agent-conversation agent)))
          :step-count (length (agent-trace-steps (agent-trace agent))))))

(defun agent-summary-data (plane id)
  (multiple-value-bind (agent actual-id) (%lookup-control-entry plane :agent id)
    (declare (ignore agent))
    (%agent-summary-data plane actual-id)))

;;; Session lifecycle over durable session backends

(defun %host-session-summary (host session-id)
  (let ((handle (open-session-handle (control-host-session-backend host)
                                     session-id :mode :read)))
    (unwind-protect
         (let ((metadata (session-handle-metadata handle)))
           (list :id session-id
                 :title (getf metadata :title)
                 :metadata metadata
                 :lineage (session-lineage metadata)
                 :generation (session-handle-generation handle)
                 :event-count (session-log-length (session-handle-log handle))))
      (session-handle-close handle))))

(defun %host-session-detail-locked (host session-id)
  (let ((handle (open-session-handle (control-host-session-backend host)
                                     session-id :mode :read)))
    (unwind-protect
         (let* ((projection (project-session-handle handle
                                                    :include-messages t
                                                    :include-trace t))
                (messages (getf projection :messages))
                (trace (getf projection :trace))
                (metadata (session-handle-metadata handle)))
           (list :id session-id
                 :title (getf metadata :title)
                 :metadata metadata
                 :lineage (session-lineage metadata)
                 :generation (session-handle-generation handle)
                 :event-count (session-log-length (session-handle-log handle))
                 :messages (mapcar #'%message-data messages)
                 :steps (mapcar #'%step-data trace)
                 :tool-usage (getf projection :tool-usage)
                 :token-usage (getf projection :token-usage)
                 :compaction-state (getf projection :compaction-state)
                 :orchestration (project-orchestration-state handle)))
      (session-handle-close handle))))

(defun control-host-session-summaries (host &key id metadata limit)
  "Return deterministic durable session summaries from HOST's backend."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (%host-session-summaries-locked host :id id :metadata metadata :limit limit)))

(defun control-host-session-detail (host session-id)
  "Return detailed messages/trace/projections for durable SESSION-ID."
  (check-type host <control-host>)
  (unless (stringp session-id)
    (error 'invalid-control-request
           :reason "Session id must be a string."))
  (%with-host-lock (host)
    (%host-session-detail-locked host session-id)))

(defun %host-session-projection-locked (host session-id include-messages include-trace)
  (let ((handle (open-session-handle (control-host-session-backend host)
                                     session-id :mode :read)))
    (unwind-protect
         (let ((projection (project-session-handle
                            handle
                            :include-messages include-messages
                            :include-trace include-trace)))
           (append
            (list :id session-id
                  :metadata (session-handle-metadata handle)
                  :generation (session-handle-generation handle)
                  :event-count (session-log-length (session-handle-log handle))
                  :message-count (getf projection :message-count)
                  :trace-length (getf projection :trace-length)
                  :tool-usage (copy-tree (getf projection :tool-usage))
                  :token-usage (copy-tree (getf projection :token-usage))
                  :compaction-state (copy-tree (getf projection :compaction-state))
                  :orchestration (project-orchestration-state handle))
            (when include-messages
              (list :messages (mapcar #'%message-data
                                      (getf projection :messages))))
            (when include-trace
              (list :trace (mapcar #'%step-data (getf projection :trace))))))
      (session-handle-close handle))))

(defun control-host-session-projection (host session-id
                                             &key include-messages include-trace)
  "Return deterministic session projections for durable SESSION-ID.

When INCLUDE-MESSAGES or INCLUDE-TRACE is true, the corresponding normalized
message/trace data is included; otherwise only counts and usage/compaction
projections are returned."
  (check-type host <control-host>)
  (unless (stringp session-id)
    (error 'invalid-control-request
           :reason "Session id must be a string."))
  (%with-host-lock (host)
    (%host-session-projection-locked host session-id
                                     (not (null include-messages))
                                     (not (null include-trace)))))

(defun control-host-session-search (host session-id text
                                         &key (case-sensitive nil) limit)
  "Search durable SESSION-ID events for TEXT and return safe match plists."
  (check-type host <control-host>)
  (unless (stringp session-id)
    (error 'invalid-control-request
           :reason "Session id must be a string."))
  (%with-host-lock (host)
    (let ((handle (open-session-handle (control-host-session-backend host)
                                       session-id :mode :read)))
      (unwind-protect
           (mapcar
            (lambda (match)
              (list :sequence (getf match :sequence)
                    :type (getf match :type)
                    :event (encode-session-event (getf match :event))))
            (session-handle-search handle text
                                   :case-sensitive case-sensitive
                                   :limit limit))
        (session-handle-close handle)))))

(defun %host-generate-session-id (host)
  (loop
    (let ((candidate (format nil "session-~D" (incf (%host-session-counter host)))))
      (unless (session-backend-exists-p (control-host-session-backend host) candidate)
        (return candidate)))))

(defun control-host-session-create (host &key id metadata title)
  "Create a durable session record and emit :SESSION.CREATED."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let* ((backend (control-host-session-backend host))
           (session-id (or id (%host-generate-session-id host))))
      (unless (and (stringp session-id) (plusp (length session-id)))
        (error 'invalid-control-request
               :reason "Session :ID must be a non-empty string."))
      (when (session-backend-exists-p backend session-id)
        (error 'invalid-control-request
               :reason (format nil "Session ~S already exists." session-id)))
      (when (and title (not (stringp title)))
        (error 'invalid-control-request
               :reason "Session :TITLE must be NIL or a string."))
      (let* ((effective-metadata (if (and (stringp title) (plusp (length title)))
                                     (append (copy-list metadata) (list :title title))
                                     metadata))
             (handle (open-session-handle backend session-id
                                          :mode :write
                                          :metadata effective-metadata)))
        (session-handle-close handle))
      (let ((summary (%host-session-summary host session-id)))
        (%host-emit-locked host :session.created summary)
        summary))))

(defun control-host-session-update (host session-id &key
                                                 (metadata nil metadata-supplied-p)
                                                 (title nil title-supplied-p))
  "Update durable SESSION-ID metadata/title and emit :SESSION.UPDATED."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let ((handle (open-session-handle (control-host-session-backend host)
                                       session-id :mode :write)))
      (unwind-protect
           (progn
             (apply #'session-handle-update-metadata handle
                    (append (when metadata-supplied-p (list :metadata metadata))
                            (when title-supplied-p (list :title title))))
             (let ((summary (%host-session-summary host session-id)))
               (%host-emit-locked host :session.updated summary)
               summary))
        (ignore-errors (session-handle-close handle))))))

(defun control-host-session-fork (host source-id new-id &key cut-sequence metadata title)
  "Fork durable SOURCE-ID into NEW-ID and emit :SESSION.FORKED."
  (check-type host <control-host>)
  (unless (and (stringp new-id) (plusp (length new-id)))
    (error 'invalid-control-request
           :reason "Fork :NEW-ID must be a non-empty string."))
  (when (and title (not (stringp title)))
    (error 'invalid-control-request
           :reason "Fork :TITLE must be NIL or a string."))
  (%with-host-lock (host)
    (let* ((effective-metadata
             (if (and (stringp title) (plusp (length title)))
                 (append (copy-list metadata) (list :title title))
                 metadata))
           (handle (session-fork (control-host-session-backend host)
                                 source-id new-id
                                 :cut-sequence cut-sequence
                                 :metadata effective-metadata)))
      (unwind-protect
           (let ((summary (%host-session-summary host new-id)))
             (let ((result (append summary
                                   (list :source-id source-id
                                         :cut-sequence cut-sequence))))
               (%host-emit-locked host :session.forked result)
               result))
        (ignore-errors (session-handle-close handle))))))

(defun control-host-session-export (host session-id &key (format :json) cut-sequence)
  "Export durable SESSION-ID transcript as safe data or Markdown."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let ((handle (open-session-handle (control-host-session-backend host)
                                       session-id :mode :read)))
      (unwind-protect
           (let ((normalized (cond
                               ((member format '(:json :data) :test #'eq) :json)
                               ((member format '(:markdown :md) :test #'eq) :markdown)
                               (t (error 'invalid-control-request
                                         :reason (format nil "Export format must be :JSON or :MARKDOWN, got ~S."
                                                         format))))))
             (if (eq normalized :json)
                 (list :id session-id
                       :format :json
                       :data (session-handle-export-data handle :cut-sequence cut-sequence))
                 (list :id session-id
                       :format :markdown
                       :markdown (session-handle-export-markdown handle :cut-sequence cut-sequence))))
        (session-handle-close handle)))))

(defun control-host-session-replay (host session-id)
  "Reconstruct durable SESSION-ID event log for replay/inspection and emit :SESSION.REPLAYED."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let ((handle (open-session-handle (control-host-session-backend host)
                                       session-id :mode :read)))
      (unwind-protect
           (let* ((log (session-handle-log handle))
                  (replay (replay-session-log log))
                  (conversation (session-log-replay-conversation replay))
                  (trace (session-log-project-trace log))
                  (projection (project-session-handle handle
                                                      :include-messages nil
                                                      :include-trace nil)))
             (list :id session-id
                   :replayed-p t
                   :metadata (session-handle-metadata handle)
                   :lineage (session-lineage (session-handle-metadata handle))
                   :generation (session-handle-generation handle)
                   :event-count (session-log-length log)
                   :message-count (length (conversation-messages conversation))
                   :trace-length (length (agent-trace-steps trace))
                   :token-usage (getf projection :token-usage)
                   :compaction-state (getf projection :compaction-state)))
        (session-handle-close handle)))))

(defun control-host-session-resume (host session-id)
  "Resume/read durable SESSION-ID and emit :SESSION.RESUMED."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let ((detail (%host-session-detail-locked host session-id)))
      (%host-emit-locked host :session.resumed
                         (list :id session-id
                               :event-count (getf detail :event-count)
                               :generation (getf detail :generation)))
      (append (list :resumed-p t) detail))))

(defun control-host-session-delete (host session-id)
  "Delete durable SESSION-ID and emit :SESSION.DELETED."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let ((backend (control-host-session-backend host)))
      (unless (session-backend-exists-p backend session-id)
        (error 'unknown-session :session-id session-id))
      (unless (session-backend-delete backend session-id)
        (error 'unknown-session :session-id session-id))
      (%host-emit-locked host :session.deleted (list :id session-id))
      (list :deleted-p t :id session-id))))

(defun control-host-session-query (host &key id metadata limit)
  "Query durable sessions in HOST's backend by id/metadata filters."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (%host-session-summaries-locked host :id id :metadata metadata :limit limit)))

;;; Agent lifecycle, prompt, steering, followup, and cancellation

(defun %control-bounded-text (value &optional (limit 2048))
  (let ((text (cond
                ((stringp value) value)
                ((null value) "")
                (t (princ-to-string value)))))
    (if (> (length text) limit)
        (concatenate 'string (subseq text 0 limit) "...[truncated]")
        text)))

(defun %control-usage-data (usage)
  (when usage
    (list :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage))))

(defun %host-note-usage-locked (run usage)
  (when (and run usage)
    (let ((prompt (token-usage-prompt-tokens usage))
          (completion (token-usage-completion-tokens usage))
          (total (token-usage-total-tokens usage)))
      (when prompt (setf (%control-run-usage-prompt-tokens run) prompt))
      (when completion (setf (%control-run-usage-completion-tokens run) completion))
      (when total (setf (%control-run-usage-total-tokens run) total)))))

(defun %control-tool-call-data (call)
  (when call
    (list :id (tool-call-id call)
          :name (tool-call-name call)
          :arguments (copy-tree (tool-call-arguments call)))))

(defun %control-agent-pre-step-hook (host agent-id info)
  (let* ((run *control-current-run*)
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

(defun %control-agent-turn-stopping-hook (host agent-id info)
  (let* ((run *control-current-run*)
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

(defun %control-agent-tool-event-hook (host agent-id info)
  (let* ((run *control-current-run*)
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

(defun %control-agent-assistant-stream-hook (host agent-id info)
  (let* ((run *control-current-run*)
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
          ((typep event '<text-delta>)
           (control-host-emit host :assistant.delta
                              (append base
                                      (list :kind :text-delta
                                            :text (text-delta-text event)
                                            :block-index (text-delta-block-index event)
                                            :index (stream-event-index event)
                                            :elapsed-seconds (stream-event-elapsed-seconds event)))))
          ((typep event '<reasoning-delta>)
           (control-host-emit host :assistant.delta
                              (append base
                                      (list :kind :reasoning-delta
                                            :text (reasoning-delta-text event)
                                            :block-index (reasoning-delta-block-index event)
                                            :index (stream-event-index event)
                                            :elapsed-seconds (stream-event-elapsed-seconds event)))))
          ((typep event '<tool-call-delta>)
           (control-host-emit host :assistant.tool-call-delta
                              (append base
                                      (list :block-index (tool-call-delta-block-index event)
                                            :tool-call-id (tool-call-delta-tool-call-id event)
                                            :tool-call-name (tool-call-delta-tool-call-name event)
                                            :arguments-delta (copy-tree (tool-call-delta-arguments-delta event))
                                            :index (stream-event-index event)
                                            :elapsed-seconds (stream-event-elapsed-seconds event)))))
          ((typep event '<usage-event>)
           (let* ((usage (usage-event-usage event))
                  (usage-data (%control-usage-data usage)))
             (when run
               (%with-host-lock (host)
                 (%host-note-usage-locked run usage)))
             (control-host-emit host :assistant.usage
                                (append base (list :usage usage-data)))))
          ((typep event '<stream-finish>)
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
          ((typep event '<block-start>)
           (control-host-emit host :assistant.block
                              (append base (list :phase :start
                                                 :block-index (block-start-block-index event)
                                                 :block-type (block-start-block-type event)))))
          ((typep event '<block-end>)
           (control-host-emit host :assistant.block
                              (append base (list :phase :end
                                                 :block-index (block-end-block-index event)
                                                 :block-type (block-end-block-type event)))))
          (t
           (control-host-emit host :assistant.stream
                              (append base (list :stream-kind kind)))))
      (error () nil))))

(defun %control-agent-hooks (host agent-id)
  (make-agent-hooks
   :pre-step (lambda (info) (%control-agent-pre-step-hook host agent-id info))
   :assistant-stream (lambda (info)
                       (%control-agent-assistant-stream-hook host agent-id info))
   :tool-event (lambda (info)
                 (%control-agent-tool-event-hook host agent-id info))
   :turn-stopping (lambda (info)
                    (%control-agent-turn-stopping-hook host agent-id info))))

(defun control-host-register-agent (host id agent &key session-id (control-approvals t))
  "Register AGENT under ID in HOST's plane and install host approval interception.

When CONTROL-APPROVALS is true the agent executor's approval hook is replaced
with a <CONTROL-APPROVAL-HOOK> bound to HOST so UI clients receive approval
requests. SESSION-ID records optional session association for diagnostics."
  (check-type host <control-host>)
  (check-type agent <agent>)
  (when session-id
    (unless (stringp session-id)
      (error 'invalid-control-request
             :reason "Agent :SESSION-ID must be a string.")))
  (%with-host-lock (host)
    (control-agent-register (control-host-plane host) id agent)
    (when control-approvals
      (tool-executor-set-approval-hook (agent-tool-executor agent)
                                       (make-control-approval-hook host)))
    (tool-executor-set-question-hook (agent-tool-executor agent)
                                     (make-control-question-hook host))
    (when session-id
      (setf (gethash id (%host-agent-sessions host)) session-id))
    (%host-emit-locked host :agent.registered
                       (%agent-summary-data (control-host-plane host) id))
    agent))

(defun %host-attached-session-p (host session-id)
  (loop for value being the hash-values of (%host-agent-sessions host)
        thereis (equal value session-id)))

(defun %host-agent-system-prompt (log system-prompt)
  (cond
    ((null system-prompt) nil)
    ((zerop (session-log-length log)) system-prompt)
    (t
     (session-log-append log
                         (make-message-event :message (make-system-message system-prompt)
                                             :delivery :normal))
     nil)))

(defun %host-prepare-agent-session (host id session-id &key title)
  (let ((handle nil)
        (created-session-p nil))
    (when session-id
      (%with-host-lock (host)
        (unless (and (stringp session-id) (plusp (length session-id)))
          (error 'invalid-control-request
                 :reason "Agent :SESSION-ID must be a non-empty string."))
        (when (%host-attached-session-p host session-id)
          (error 'invalid-control-request
                 :reason (format nil "Session ~S is already attached to a control agent."
                                 session-id)))
        (let ((backend (control-host-session-backend host)))
          (unless (session-backend-exists-p backend session-id)
            (setf created-session-p t))
          (setf handle (open-session-handle backend session-id
                                            :mode :write
                                            :metadata (when created-session-p
                                                        (append (list :control-agent id)
                                                                (when (and (stringp title)
                                                                           (plusp (length title)))
                                                                  (list :title title))))))
          (when (and handle (not created-session-p)
                     (stringp title) (plusp (length title)))
            (session-handle-update-metadata handle :title title)))))
    (values handle created-session-p
            (if handle (session-handle-log handle) (make-session-log)))))

(defun control-host-create-agent (host &key id provider-id model session-id
                                       system-prompt (max-turns 8)
                                       (streaming-p nil) title)
  "Create and register a control-host agent, optionally bound to a durable session.

When HOST has an agent factory it is called with a creation plist and must
return an <AGENT>. The host prepares the durable event log/session handle and
passes :EVENT-LOG, :SESSION-HANDLE, :HOOKS, and :SESSION-CREATED-P so assembled
agents keep host-owned session persistence. Otherwise a default agent is
constructed in HOST's context with empty tool registry/executor, durable
session event log when SESSION-ID is supplied, and host hooks/checkpointing."
  (check-type host <control-host>)
  (unless (%valid-control-id-p id)
    (error 'invalid-control-request
           :reason "Agent :ID must be a non-empty symbol or string."))
  (unless (and provider-id (symbolp provider-id))
    (error 'invalid-control-request
           :reason "Agent :PROVIDER-ID must be a non-nil symbol."))
  (unless (and (stringp model) (plusp (length model)))
    (error 'invalid-control-request
           :reason "Agent :MODEL must be a non-empty string."))
  (unless (and (integerp max-turns) (plusp max-turns))
    (error 'invalid-control-request
           :reason "Agent :MAX-TURNS must be a positive integer."))
  (when (and system-prompt (not (stringp system-prompt)))
    (error 'invalid-control-request
           :reason "Agent :SYSTEM-PROMPT must be NIL or a string."))
  (unless (member streaming-p '(t nil) :test #'eq)
    (error 'invalid-control-request
           :reason "Agent :STREAMING-P must be T or NIL."))
  (when (and title (not (stringp title)))
    (error 'invalid-control-request
           :reason "Agent :TITLE must be NIL or a string."))
  (let ((factory (control-host-agent-factory host)))
    (multiple-value-bind (handle created-session-p log)
        (%host-prepare-agent-session host id session-id :title title)
      (handler-case
          (let* ((hooks (%control-agent-hooks host id))
                 (agent
                   (if factory
                       (funcall factory
                                (list :host host
                                      :id id
                                      :provider-id provider-id
                                      :model model
                                      :session-id session-id
                                      :system-prompt system-prompt
                                      :max-turns max-turns
                                      :streaming-p streaming-p
                                      :context (control-host-context host)
                                      :event-log log
                                      :session-handle handle
                                      :session-created-p created-session-p
                                      :hooks hooks))
                       (let* ((effective-system
                                (if system-prompt
                                    (%host-agent-system-prompt log system-prompt)
                                    nil)))
                         (make-agent
                          :context (control-host-context host)
                          :provider-id provider-id
                          :model model
                          :system-prompt effective-system
                          :event-log log
                          :tool-registry (make-tool-registry)
                          :tool-executor (make-tool-executor)
                          :hooks hooks
                          :streaming-p streaming-p
                          :checkpoint-function (and handle
                                                    (make-session-checkpoint-function handle))
                          :max-turns max-turns)))))
            (unless (typep agent '<agent>)
              (error 'invalid-control-request
                     :reason "Control host agent factory did not return an <AGENT>."))
            (%with-host-lock (host)
              (when (and session-id (%host-attached-session-p host session-id))
                (error 'invalid-control-request
                       :reason (format nil "Session ~S is already attached to a control agent."
                                       session-id)))
              (control-agent-register (control-host-plane host) id agent)
              (tool-executor-set-approval-hook (agent-tool-executor agent)
                                               (make-control-approval-hook host))
              (tool-executor-set-question-hook (agent-tool-executor agent)
                                               (make-control-question-hook host))
              (setf (gethash id (%host-agent-sessions host)) session-id)
              (when handle
                (setf (gethash id (%host-agent-handles host)) handle))
              (when created-session-p
                (%host-emit-locked host :session.created
                                   (%host-session-summary host session-id)))
              (%host-emit-locked host :agent.registered
                                 (%agent-summary-data (control-host-plane host) id)))
            agent)
        (error (condition)
          (when handle
            (ignore-errors (session-handle-close handle)))
          (error condition))))))

(defun %host-flush-agent-handle (host agent-id)
  (let ((handle (%with-host-lock (host)
                  (gethash agent-id (%host-agent-handles host)))))
    (when handle
      (handler-case
          (unless (session-handle-closed-p handle)
            (session-handle-flush handle))
        (error () nil)))))

(defun %host-complete-run (host run status stop-reason turns final-message condition)
  (%host-flush-agent-handle host (control-run-agent-id run))
  (let ((condition-text (%condition-text condition))
        (condition-type (%condition-type condition)))
    (%with-host-lock (host)
      (setf (control-run-status run) status
            (control-run-stop-reason run) stop-reason
            (control-run-turns run) (or turns 0)
            (control-run-final-message run) final-message
            (control-run-condition-text run) condition-text
            (control-run-condition-type run) condition-type)
      (when (eq (gethash (control-run-agent-id run) (%host-active-runs host)) run)
        (remhash (control-run-agent-id run) (%host-active-runs host)))
      (let ((summary (control-host-run-summary host run)))
        (%host-emit-locked host :run.finished summary)
        summary))))

(defun %control-run-worker (host run)
  (let ((*control-current-run* run)
        (agent (control-run-agent run)))
    (handler-case
        (let* ((result (run-agent agent :max-turns (control-run-max-turns run)))
               (stop-reason (agent-run-result-stop-reason result))
               (message (agent-run-result-final-message result))
               (status (if (eq stop-reason :cancelled) :cancelled :completed)))
          (%host-complete-run host run status stop-reason
                              (agent-run-result-turns result)
                              (and message (message-content message))
                              nil))
      (error (condition)
        (%host-complete-run host run :error nil
                            (or (and (agent-last-run-state agent)
                                     (agent-run-state-turns (agent-last-run-state agent)))
                                0)
                            nil condition)))))

(defun %control-block-plist-p (value)
  (and (%proper-list-p value) (evenp (length value))))

(defun %control-block-optional-string (plist key context)
  (when (%has-param-p plist key)
    (let ((value (%param plist key)))
      (unless (or (null value) (eq value :null) (stringp value))
        (error 'invalid-control-request
               :reason (format nil "~A :~A must be a string." context key)))
      (if (stringp value) value nil))))

(defun %control-parse-content-block (form)
  (unless (%control-block-plist-p form)
    (error 'invalid-control-request
           :reason "Content block must be a property list."))
  (let* ((raw-type (%param form :type))
         (type (cond
                 ((keywordp raw-type) raw-type)
                 ((stringp raw-type)
                  (intern (string-upcase raw-type) :keyword))
                 (t raw-type))))
    (case type
      (:text
       (unless (and (stringp (%param form :text))
                    (plusp (length (%param form :text))))
         (error 'invalid-control-request
                :reason "Text content block requires a non-empty :TEXT string."))
       (make-text-block (%param form :text)))
      (:image
       (let ((uri (%param form :uri))
             (media-type (%control-block-optional-string form :media-type "Image block"))
             (alt-text (%control-block-optional-string form :alt-text "Image block"))
             (data (%control-block-optional-string form :data "Image block")))
         (unless (and (stringp uri) (plusp (length uri)))
           (error 'invalid-control-request
                  :reason "Image content block requires a non-empty :URI string."))
         (make-image-block uri :media-type media-type :alt-text alt-text :data data)))
      (:file
       (let ((uri (%param form :uri))
             (media-type (%control-block-optional-string form :media-type "File block"))
             (name (%control-block-optional-string form :name "File block"))
             (data (%control-block-optional-string form :data "File block"))
             (size (%param form :size nil))
             (digest (%control-block-optional-string form :digest "File block")))
         (unless (and (stringp uri) (plusp (length uri)))
           (error 'invalid-control-request
                  :reason "File content block requires a non-empty :URI string."))
         (make-file-block uri :media-type media-type :name name
                              :size size :digest digest :data data)))
      (otherwise
       (error 'invalid-control-request
              :reason (format nil "Content block :TYPE must be :TEXT, :IMAGE, or :FILE, got ~S." type))))))

(defun %control-parse-content-blocks (value)
  (when value
    (unless (%proper-list-p value)
      (error 'invalid-control-request
             :reason "Content :BLOCKS must be a proper list of block plists."))
    (mapcar #'%control-parse-content-block value)))

(defun control-host-start-agent-prompt (host agent-id prompt &key max-turns content-blocks)
  "Start an asynchronous agent run and return its running summary.

PROMPT is a string; optional CONTENT-BLOCKS may carry user text/image/file
blocks (the prompt string remains the textual message content)."
  (check-type host <control-host>)
  (unless (and (stringp prompt)
               (or (plusp (length prompt)) content-blocks))
    (error 'invalid-control-request
           :reason "Agent prompt must be a non-empty string or include content blocks."))
  (when (and content-blocks
             (not (and (listp content-blocks)
                       (every (lambda (block) (typep block '<content-block>))
                              content-blocks))))
    (error 'invalid-control-request
           :reason "Agent prompt content blocks must be a list of <CONTENT-BLOCK> instances."))
  (when (and max-turns (not (and (integerp max-turns) (plusp max-turns))))
    (error 'invalid-control-request
           :reason "Agent :MAX-TURNS must be NIL or a positive integer."))
  (let ((run nil))
    (%with-host-lock (host)
      (multiple-value-bind (agent actual-id)
          (%lookup-control-entry (control-host-plane host) :agent agent-id)
        (when (or (agent-running-p agent)
                  (gethash actual-id (%host-active-runs host)))
          (error 'control-agent-busy :agent-id actual-id))
        (let* ((token (agent-reset-cancellation agent))
               (run-id (format nil "run-~D" (incf (%host-run-counter host))))
               (session-id (gethash actual-id (%host-agent-sessions host))))
          (agent-inject-message
           agent
           (if content-blocks
               (make-user-message prompt :content-blocks content-blocks)
               prompt))
          (setf run (make-instance '<control-run>
                                   :run-id run-id
                                   :agent-id actual-id
                                   :agent agent
                                   :session-id session-id
                                   :prompt prompt
                                   :max-turns max-turns
                                   :token token))
          (setf (gethash run-id (%host-runs host)) run)
          (setf (%host-run-order host)
                (append (%host-run-order host) (list run-id)))
          (setf (gethash actual-id (%host-active-runs host)) run)
          (remhash actual-id (%host-agent-turns host))
          (let ((started-summary (control-host-run-summary host run)))
            (%host-emit-locked host :run.started started-summary)
            (setf (control-run-thread run)
                  #+sb-thread
                  (sb-thread:make-thread
                   (lambda () (%control-run-worker host run))
                   :name (format nil "control-run-~A" run-id))
                  #-sb-thread nil)))))
    (unless run
      (error 'invalid-control-request :reason "Could not start agent run."))
    (progn
      #-sb-thread (%control-run-worker host run)
      (control-host-run-summary host run))))

(defun control-host-wait-for-run (host run-id &key timeout)
  "Wait for RUN-ID to settle and return its summary, or signal CONTROL-WAIT-TIMEOUT."
  (check-type host <control-host>)
  (unless (and (stringp run-id) (plusp (length run-id)))
    (error 'invalid-control-request
           :reason "Run id must be a non-empty string."))
  (when (and timeout (not (and (realp timeout) (plusp timeout))))
    (error 'invalid-control-request
           :reason "Wait timeout must be NIL or a positive real."))
  (let ((deadline (when timeout
                    (+ (get-internal-real-time)
                       (round (* timeout internal-time-units-per-second))))))
    (loop
      (let ((run (gethash run-id (%host-runs host))))
        (unless run
          (error 'unknown-control-entry :kind :run :id run-id))
        (unless (eq (control-run-status run) :running)
          (return (control-host-run-summary host run)))
        (when (and deadline (>= (get-internal-real-time) deadline))
          (error 'control-wait-timeout :kind :run :id run-id))
        (sleep 0.005)))))

(defun control-host-prompt (host agent-id prompt &key wait max-turns content-blocks)
  "Prompt an agent, optionally waiting for the run to settle."
  (let ((summary (control-host-start-agent-prompt host agent-id prompt
                                                  :max-turns max-turns
                                                  :content-blocks content-blocks)))
    (if wait
        (control-host-wait-for-run host (getf summary :run-id))
        summary)))

(defun control-host-cancel-agent (host agent-id &key reason)
  "Request cooperative cancellation of AGENT-ID's active run."
  (check-type host <control-host>)
  (unless (or (null reason) (stringp reason))
    (error 'invalid-control-request
           :reason "Cancellation reason must be NIL or a string."))
  (%with-host-lock (host)
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry (control-host-plane host) :agent agent-id)
      (let ((run (gethash actual-id (%host-active-runs host))))
        (agent-cancel agent reason)
        (let ((effective-reason (or reason
                                    (cancellation-token-reason
                                     (agent-cancellation-token agent)))))
          (when run
            (%host-emit-locked host :run.cancel-requested
                               (list :run-id (control-run-id run)
                                     :agent-id actual-id
                                     :reason effective-reason)))
          (list :cancelled-p (not (null run))
                :agent-id actual-id
                :run-id (and run (control-run-id run))
                :reason effective-reason))))))

(defun control-host-steer-agent (host agent-id message)
  "Queue MESSAGE for delivery at agent AGENT-ID's next model step."
  (check-type host <control-host>)
  (unless (and (stringp message) (plusp (length message)))
    (error 'invalid-control-request
           :reason "Steer message must be a non-empty string."))
  (%with-host-lock (host)
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry (control-host-plane host) :agent agent-id)
      (agent-steer-message agent message)
      (%host-emit-locked host :agent.steer
                         (list :agent-id actual-id :message message))
      (list :queued-p t :agent-id actual-id :delivery :steer))))

(defun control-host-followup-agent (host agent-id message)
  "Queue MESSAGE as a followup for agent AGENT-ID."
  (check-type host <control-host>)
  (unless (and (stringp message) (plusp (length message)))
    (error 'invalid-control-request
           :reason "Followup message must be a non-empty string."))
  (%with-host-lock (host)
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry (control-host-plane host) :agent agent-id)
      (agent-followup-message agent message)
      (%host-emit-locked host :agent.followup
                         (list :agent-id actual-id :message message))
      (list :queued-p t :agent-id actual-id :delivery :followup))))

(defun control-host-unregister-agent (host id)
  "Cancel, unregister, and detach resources for agent ID; return true when removed."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry (control-host-plane host) :agent id)
      (agent-cancel agent "Agent unregistered from control host.")
      (let ((handle (gethash actual-id (%host-agent-handles host))))
        (when handle
          (ignore-errors (session-handle-close handle))
          (remhash actual-id (%host-agent-handles host))))
      (remhash actual-id (%host-agent-sessions host))
      (remhash actual-id (%host-active-runs host))
      (remhash actual-id (%host-agent-turns host))
      (control-agent-remove (control-host-plane host) actual-id)
      (%host-emit-locked host :agent.removed (list :id actual-id))
      t)))

;;; Approval and question roundtrips

(defclass <control-approval-hook> (<approval-hook>)
  ((host :initarg :host :reader control-approval-hook-host))
  (:documentation "Approval hook that routes tool approval requests to a <CONTROL-HOST>."))

(defun make-control-approval-hook (host)
  "Create an approval hook bound to HOST."
  (check-type host <control-host>)
  (make-instance '<control-approval-hook> :host host))

(defmethod request-tool-approval ((hook <control-approval-hook>) request)
  (control-host-request-approval (control-approval-hook-host hook) request))

(defun %permission-data (permission)
  (when permission
    (list :tool-id (tool-permission-tool-id permission)
          :risk-level (tool-permission-risk-level permission)
          :requires-approval-p (tool-permission-requires-approval-p permission)
          :filesystem-read-roots
          (mapcar #'namestring (tool-permission-filesystem-read-roots permission))
          :filesystem-write-roots
          (mapcar #'namestring (tool-permission-filesystem-write-roots permission))
          :process-executables
          (copy-list (tool-permission-process-executables permission))
          :process-working-directories
          (mapcar #'namestring (tool-permission-process-working-directories permission)))))

(defun control-host-request-approval (host request)
  "Create a pending approval request, emit it, and block until decided.

Returns (values approved-p reason) for REQUEST-TOOL-APPROVAL."
  (check-type host <control-host>)
  (check-type request <approval-request>)
  (let* ((call (approval-request-tool-call request))
         (permission (approval-request-permission request))
         (run *control-current-run*)
         (request-id nil)
         (timeout nil))
    (%with-host-lock (host)
      (setf request-id (format nil "approval-~D" (incf (%host-approval-counter host)))
            timeout (control-host-approval-timeout host))
      (let ((record (make-instance '<control-approval>
                                   :request-id request-id
                                   :agent-id (and run (control-run-agent-id run))
                                   :run-id (and run (control-run-id run))
                                   :tool-call-id (tool-call-id call)
                                   :tool-id (tool-call-name call)
                                   :arguments (copy-tree (approval-request-arguments request))
                                   :permission (%permission-data permission))))
        (setf (gethash request-id (%host-approvals host)) record)
        (setf (%host-approval-order host)
              (append (%host-approval-order host) (list request-id)))
        (%host-emit-locked host :approval.requested
                           (%host-approval-snapshot record))))
    (let ((deadline (when timeout
                      (+ (get-internal-real-time)
                         (round (* timeout internal-time-units-per-second))))))
      (loop
        (let ((resolved nil) (approved nil) (reason nil))
          (%with-host-lock (host)
            (let ((record (gethash request-id (%host-approvals host))))
              (cond
                ((eq (control-approval-status record) :pending)
                 (let ((run-token (and run (control-run-token run))))
                   (when (and run-token (cancellation-token-cancelled-p run-token))
                     (setf (control-approval-status record) :cancelled
                           (control-approval-approved-p record) nil
                           (control-approval-cancelled-p record) t
                           (control-approval-reason record)
                           "Run cancelled while awaiting approval.")
                     (%host-emit-locked host :approval.decided
                                        (%host-approval-snapshot record))
                     (setf resolved t approved nil
                           reason (control-approval-reason record)))))
                (t
                 (setf resolved t
                       approved (and (eq (control-approval-status record) :approved) t)
                       reason (control-approval-reason record))))))
          (when resolved
            (return (values approved reason))))
        (when (and deadline (>= (get-internal-real-time) deadline))
          (let ((reason "Approval request timed out."))
            (%with-host-lock (host)
              (let ((record (gethash request-id (%host-approvals host))))
                (when (eq (control-approval-status record) :pending)
                  (setf (control-approval-status record) :denied
                        (control-approval-approved-p record) nil
                        (control-approval-timed-out-p record) t
                        (control-approval-reason record) reason)
                  (%host-emit-locked host :approval.decided
                                     (%host-approval-snapshot record)))))
            (return (values nil reason))))
        (sleep 0.005)))))

(defun control-host-decide-approval (host request-id approved &key reason)
  "Decide pending approval REQUEST-ID with APPROVED boolean and optional REASON."
  (check-type host <control-host>)
  (unless (and (stringp request-id) (plusp (length request-id)))
    (error 'invalid-control-request
           :reason "Approval :REQUEST-ID must be a non-empty string."))
  (unless (member approved '(t nil))
    (error 'invalid-control-request
           :reason "Approval :APPROVED must be T or NIL."))
  (unless (or (null reason) (stringp reason))
    (error 'invalid-control-request
           :reason "Approval :REASON must be NIL or a string."))
  (%with-host-lock (host)
    (let ((record (gethash request-id (%host-approvals host))))
      (unless record
        (error 'unknown-approval-request :request-id request-id))
      (unless (eq (control-approval-status record) :pending)
        (error 'approval-already-decided
               :request-id request-id
               :status (control-approval-status record)))
      (setf (control-approval-status record) (if approved :approved :denied)
            (control-approval-approved-p record) (and approved t)
            (control-approval-reason record)
            (or reason (if approved "Approved by control client." "Denied by control client.")))
      (let ((snapshot (%host-approval-snapshot record)))
        (%host-emit-locked host :approval.decided snapshot)
        snapshot))))

(defun control-host-ask-question (host prompt &key options context)
  "Create a pending question request, emit it, and return its summary."
  (check-type host <control-host>)
  (unless (and (stringp prompt) (plusp (length prompt)))
    (error 'invalid-control-request
           :reason "Question prompt must be a non-empty string."))
  (unless (or (null options) (control-message-safe-p options))
    (error 'invalid-control-request
           :reason "Question options must be safe wire data."))
  (unless (or (null context) (control-message-safe-p context))
    (error 'invalid-control-request
           :reason "Question context must be safe wire data."))
  (%with-host-lock (host)
    (let* ((request-id (format nil "question-~D" (incf (%host-question-counter host))))
           (question (make-instance '<control-question>
                                    :request-id request-id
                                    :prompt prompt
                                    :options (copy-list options)
                                    :context (copy-tree context))))
      (setf (gethash request-id (%host-questions host)) question)
      (setf (%host-question-order host)
            (append (%host-question-order host) (list request-id)))
      (let ((snapshot (%host-question-snapshot question)))
        (%host-emit-locked host :question.requested snapshot)
        snapshot))))

(defun control-host-answer-question (host request-id answer)
  "Answer pending question REQUEST-ID and emit :QUESTION.ANSWERED."
  (check-type host <control-host>)
  (unless (and (stringp request-id) (plusp (length request-id)))
    (error 'invalid-control-request
           :reason "Question :REQUEST-ID must be a non-empty string."))
  (unless (control-message-safe-p answer)
    (error 'invalid-control-request
           :reason "Question answer must be safe wire data."))
  (%with-host-lock (host)
    (let ((question (gethash request-id (%host-questions host))))
      (unless question
        (error 'unknown-question-request :request-id request-id))
      (unless (eq (control-question-status question) :pending)
        (error 'question-already-answered
               :request-id request-id
               :status (control-question-status question)))
      (setf (control-question-status question) :answered
            (control-question-answer question) (%control-data answer))
      (let ((snapshot (%host-question-snapshot question)))
        (%host-emit-locked host :question.answered snapshot)
        snapshot))))

(defun control-host-wait-for-question (host request-id &key timeout)
  "Wait for question REQUEST-ID to be answered and return its answer."
  (check-type host <control-host>)
  (let ((deadline (when timeout
                    (+ (get-internal-real-time)
                       (round (* timeout internal-time-units-per-second))))))
    (loop
      (let ((question (gethash request-id (%host-questions host))))
        (unless question
          (error 'unknown-question-request :request-id request-id))
        (unless (eq (control-question-status question) :pending)
          (return (control-question-answer question))))
      (when (and deadline (>= (get-internal-real-time) deadline))
        (error 'control-wait-timeout :kind :question :id request-id))
      (sleep 0.005))))

(defclass <control-question-hook> (<question-hook>)
  ((host :initarg :host :reader control-question-hook-host))
  (:documentation "Question hook that routes tool questions to a <CONTROL-HOST>."))

(defun make-control-question-hook (host)
  "Create a question hook bound to HOST."
  (check-type host <control-host>)
  (make-instance '<control-question-hook> :host host))

(defmethod request-user-question ((hook <control-question-hook>) request)
  (let ((definition (question-request-definition request)))
    (control-host-request-question
     (control-question-hook-host hook)
     (question-request-prompt request)
     :options (question-request-options request)
     :context (question-request-context request)
     :tool-id (and definition (tool-definition-id definition)))))

(defun control-host-request-question (host prompt &key options context timeout tool-id)
  "Create a pending question, emit it, and block until answered, cancelled, or timed out."
  (check-type host <control-host>)
  (unless (and (stringp prompt) (plusp (length prompt)))
    (error 'invalid-control-request
           :reason "Question prompt must be a non-empty string."))
  (unless (or (null options) (control-message-safe-p options))
    (error 'invalid-control-request
           :reason "Question options must be safe wire data."))
  (unless (or (null context) (control-message-safe-p context))
    (error 'invalid-control-request
           :reason "Question context must be safe wire data."))
  (let* ((run *control-current-run*)
         (request-id nil)
         (effective-timeout (or timeout (control-host-question-timeout host))))
    (%with-host-lock (host)
      (setf request-id (format nil "question-~D" (incf (%host-question-counter host))))
      (let ((question (make-instance '<control-question>
                                     :request-id request-id
                                     :prompt prompt
                                     :options (copy-list options)
                                     :context (copy-tree context))))
        (setf (gethash request-id (%host-questions host)) question)
        (setf (%host-question-order host)
              (append (%host-question-order host) (list request-id)))
        (%host-emit-locked host :question.requested
                           (%host-question-snapshot question))))
    (let ((deadline (when effective-timeout
                      (+ (get-internal-real-time)
                         (round (* effective-timeout
                                   internal-time-units-per-second)))))
          (outcome :pending)
          (answer nil))
      (loop
        (let ((resolved nil))
          (%with-host-lock (host)
            (let ((question (gethash request-id (%host-questions host))))
              (cond
                ((eq (control-question-status question) :pending)
                 (let ((run-token (and run (control-run-token run))))
                   (when (and run-token
                              (cancellation-token-cancelled-p run-token))
                     (setf (control-question-status question) :cancelled
                           (control-question-cancelled-p question) t
                           (control-question-answer question) nil)
                     (%host-emit-locked host :question.cancelled
                                        (%host-question-snapshot question))
                     (setf resolved t outcome :cancelled answer nil))))
                (t
                 (setf resolved t
                       outcome (control-question-status question)
                       answer (control-question-answer question))))))
          (when resolved
            (return)))
        (when (and deadline (>= (get-internal-real-time) deadline))
          (%with-host-lock (host)
            (let ((question (gethash request-id (%host-questions host))))
              (when (eq (control-question-status question) :pending)
                (setf (control-question-status question) :timed-out
                      (control-question-timed-out-p question) t
                      (control-question-answer question) nil)
                (%host-emit-locked host :question.timed-out
                                   (%host-question-snapshot question)))))
          (setf outcome :timed-out answer nil)
          (return))
        (sleep 0.005))
      (case outcome
        (:answered answer)
        (:cancelled
         (error 'tool-question-error
                :tool-id tool-id
                :reason "Run cancelled while awaiting user question."))
        (:timed-out
         (error 'tool-question-error
                :tool-id tool-id
                :reason "User question timed out."))
        (t
         (error 'tool-question-error
                :tool-id tool-id
                :reason (format nil "Unexpected question status ~S." outcome)))))))

;;; Human commands and manual compaction

(defun %host-append-extension-event (host agent-id kind data)
  (let ((agent (ignore-errors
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
  (check-type host <control-host>)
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
  (check-type host <control-host>)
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

(defun control-host-compact-agent (host agent-id &key (reason "Manual context compaction."))
  "Request on-demand context compaction for AGENT-ID and return a safe result plist."
  (check-type host <control-host>)
  (multiple-value-bind (agent actual-id)
      (%lookup-control-entry (control-host-plane host) :agent agent-id)
    (let ((controller (agent-context-controller agent)))
      (if (null controller)
          (list :compacted-p nil
                :agent-id actual-id
                :reason "Agent has no context controller.")
          (let* ((result (agent-compact-context controller agent :reason reason))
                 (safe (%control-data (or result (list :compacted-p nil)))))
            (control-host-emit host :agent.compacted
                               (append (list :agent-id actual-id) safe))
            (append (list :agent-id actual-id) safe))))))

(defun control-host-agent-context (host agent-id)
  "Return a safe context/usage/compaction report for AGENT-ID and its session."
  (check-type host <control-host>)
  (multiple-value-bind (agent actual-id)
      (%lookup-control-entry (control-host-plane host) :agent agent-id)
    (let* ((controller (agent-context-controller agent))
           (agent-report (when controller
                           (agent-context-report controller agent)))
           (session-id (%with-host-lock (host)
                         (gethash actual-id (%host-agent-sessions host))))
           (session-report nil))
      (when session-id
        (let ((handle (open-session-handle (control-host-session-backend host)
                                           session-id :mode :read)))
          (unwind-protect
               (let* ((metadata (session-handle-metadata handle))
                      (projection (project-session-handle handle
                                                          :include-messages nil
                                                          :include-trace nil)))
                 (setf session-report
                       (list :id session-id
                             :title (getf metadata :title)
                             :metadata metadata
                             :lineage (session-lineage metadata)
                             :generation (session-handle-generation handle)
                             :event-count (session-log-length (session-handle-log handle))
                             :token-usage (getf projection :token-usage)
                             :compaction-state (getf projection :compaction-state))))
            (session-handle-close handle))))
      (list :agent-id actual-id
            :provider-id (agent-provider-id agent)
            :model (agent-model agent)
            :streaming-p (agent-streaming-p agent)
            :session-id session-id
            :session session-report
            :context-report agent-report
            :token-usage (and session-report (getf session-report :token-usage))
            :compaction-state (and session-report
                                   (getf session-report :compaction-state))))))

;;; Orchestration productization (M23)

(defun %host-orchestration-runtime (host)
  (context-orchestration-runtime (control-host-context host)))

(defun %host-project-orchestration (host target)
  (declare (ignore host))
  (project-orchestration-state target))

(defun control-host-agent-event-log (host agent-id)
  "Return the event log for attached control agent AGENT-ID."
  (check-type host <control-host>)
  (multiple-value-bind (agent actual)
      (%lookup-control-entry (control-host-plane host) :agent agent-id)
    (declare (ignore actual))
    (agent-event-log agent)))

(defun control-host-orchestration (host &key agent-id session-id)
  "Return safe orchestration state for an agent/session plus runtime report."
  (check-type host <control-host>)
  (let* ((orchestration (%host-orchestration-runtime host))
         (runtime-report (and orchestration
                              (orchestration-runtime-report orchestration)))
         (agent nil)
         (actual-agent-id nil)
         (actual-session-id session-id)
         (state nil))
    (when agent-id
      (multiple-value-bind (found actual)
          (%lookup-control-entry (control-host-plane host) :agent agent-id)
        (setf agent found
              actual-agent-id actual))
      (unless actual-session-id
        (setf actual-session-id
              (%with-host-lock (host)
                (gethash actual-agent-id (%host-agent-sessions host))))))
    (cond
      ((and agent (agent-event-log agent))
       (setf state (project-orchestration-state (agent-event-log agent))))
      (actual-session-id
       (let ((handle (open-session-handle (control-host-session-backend host)
                                          actual-session-id :mode :read)))
         (unwind-protect
              (setf state (project-orchestration-state handle))
           (session-handle-close handle)))))
    (list :agent-id actual-agent-id
          :session-id actual-session-id
          :state state
          :runtime runtime-report)))

(defun control-host-reload-skills (host &key agent-id)
  "Reload the runtime skill catalog and refresh the attached agent instruction."
  (check-type host <control-host>)
  (let* ((orchestration (%host-orchestration-runtime host))
         (agent nil)
         (actual-agent-id nil))
    (unless orchestration
      (error 'invalid-control-request
             :reason "No orchestration runtime is installed in the host context."))
    (orchestration-reload-skill-catalog orchestration)
    (when agent-id
      (multiple-value-bind (found actual)
          (%lookup-control-entry (control-host-plane host) :agent agent-id)
        (setf agent found actual-agent-id actual))
      (when (and agent (agent-event-log agent))
        (orchestration-inject-skill-catalog orchestration
                                            (agent-event-log agent)
                                            :force t)))
    (list :reloaded-p t
          :agent-id actual-agent-id
          :runtime (orchestration-runtime-report orchestration))))

(defun control-host-orchestration-subagents (host)
  "Return safe metadata for managed subagents in HOST's runtime."
  (check-type host <control-host>)
  (let ((orchestration (%host-orchestration-runtime host)))
    (if orchestration
        (orchestration-runtime-subagent-list orchestration)
        '())))

(defun control-host-cancel-subagent (host identifier &key interrupt reason)
  "Cancel or interrupt managed subagent IDENTIFIER and return its status plist."
  (check-type host <control-host>)
  (let* ((orchestration (%host-orchestration-runtime host))
         (manager (and orchestration
                       (orchestration-runtime-subagent-manager orchestration))))
    (unless manager
      (error 'invalid-control-request
             :reason "No subagent manager is installed in the host context."))
    (let ((handle (or (subagent-manager-find manager identifier)
                      (error 'unknown-managed-subagent :identifier identifier))))
      (if interrupt
          (orchestration-interrupt-subagent orchestration identifier reason)
          (orchestration-cancel-subagent orchestration identifier reason))
      (list :interrupted-p (not (null interrupt))
            :cancelled-p (not (null (null interrupt)))
            :identifier identifier
            :status (let ((manager-list (orchestration-runtime-subagent-list
                                         orchestration)))
                      (or (getf (find identifier manager-list
                                      :key (lambda (entry) (getf entry :name))
                                      :test #'equal)
                                :status)
                          :unknown))
            :handle-status (managed-subagent-status handle)))))

(defun %host-workflow-target (host &key agent-id session-id)
  (let ((agent nil)
        (actual-agent-id nil)
        (handle nil))
    (when agent-id
      (multiple-value-bind (found actual)
          (%lookup-control-entry (control-host-plane host) :agent agent-id)
        (setf agent found actual-agent-id actual))
      (setf session-id (or session-id
                           (%with-host-lock (host)
                             (gethash actual-agent-id (%host-agent-sessions host)))))
      (when (and agent (agent-event-log agent))
        (return-from %host-workflow-target
          (values (agent-event-log agent)
                  (agent-provider-id agent)
                  (agent-model agent)
                  session-id
                  nil))))
    (let ((effective-session (or session-id
                                 (%with-host-lock (host)
                                   (%host-generate-session-id host)))))
      (setf handle (open-session-handle (control-host-session-backend host)
                                        effective-session :mode :write))
      (values handle nil nil effective-session handle))))

(defun control-host-run-workflow (host workflow-id &key (input "")
                                                    agent-id session-id
                                                    provider-id model run-id)
  "Run WORKFLOW-ID against an agent session log or durable session handle."
  (check-type host <control-host>)
  (let ((orchestration (%host-orchestration-runtime host)))
    (unless orchestration
      (error 'invalid-control-request
             :reason "No orchestration runtime is installed in the host context."))
    (multiple-value-bind (target agent-provider agent-model actual-session handle)
        (%host-workflow-target host :agent-id agent-id :session-id session-id)
      (unwind-protect
           (let* ((effective-provider (or provider-id agent-provider))
                  (effective-model (or model agent-model))
                  (result (run-orchestration-workflow
                           orchestration workflow-id
                           :input input
                           :target target
                           :provider-id effective-provider
                           :model effective-model
                           :run-id run-id))
                  (summary (orchestration-workflow-result-summary result)))
             (append (list :session-id actual-session) summary))
        (when handle
          (ignore-errors (session-handle-close handle)))))))

(defun control-host-resume-workflow (host workflow-id run-id
                                     &key agent-id session-id provider-id model)
  "Resume durable workflow run RUN-ID for WORKFLOW-ID."
  (check-type host <control-host>)
  (unless (and (stringp run-id) (plusp (length run-id)))
    (error 'invalid-control-request
           :reason "Workflow resume requires a non-empty :RUN-ID."))
  (let ((orchestration (%host-orchestration-runtime host)))
    (unless orchestration
      (error 'invalid-control-request
             :reason "No orchestration runtime is installed in the host context."))
    (multiple-value-bind (target agent-provider agent-model actual-session handle)
        (%host-workflow-target host :agent-id agent-id :session-id session-id)
      (unwind-protect
           (let* ((effective-provider (or provider-id agent-provider))
                  (effective-model (or model agent-model))
                  (result (resume-orchestration-workflow
                           orchestration workflow-id
                           :run-id run-id
                           :target target
                           :provider-id effective-provider
                           :model effective-model))
                  (summary (orchestration-workflow-result-summary result)))
             (append (list :session-id actual-session) summary))
        (when handle
          (ignore-errors (session-handle-close handle)))))))

;;; Diagnostics

(defun control-host-diagnostics (host &key kernel-id)
  "Return plugin/kernel/config diagnostics for CLI and control clients."
  (check-type host <control-host>)
  (%with-host-lock (host)
    (let* ((plane (control-host-plane host))
           (kernel (kernel-data plane kernel-id))
           (state (getf kernel :state))
           (plugins (getf kernel :plugins))
           (issues
             (loop for plugin in plugins
                   for status = (getf plugin :status)
                   when (and (eq state :running) (not (eq status :started)))
                     collect (list :plugin-id (getf plugin :id)
                                   :issue :not-started
                                   :status status)))
           (config (handler-case (kernel-config-data plane kernel-id)
                     (error (condition)
                       (list :error (princ-to-string condition))))))
      (list :kernel-id (getf kernel :id)
            :state state
            :plugins plugins
            :issues issues
            :config config))))

(defun control-host-diagnostics-report (host &key kernel-id)
  "Return a structured diagnostics report: runtime, capabilities, health, and error codes."
  (check-type host <control-host>)
  (let* ((diagnostics (control-host-diagnostics host :kernel-id kernel-id))
         (config (getf diagnostics :config))
         (issues (getf diagnostics :issues))
         (config-error (and (listp config) (getf config :error))))
    (list :runtime (append (lisp-harness-runtime-info)
                           (list :protocol-version +control-protocol-version+))
          :ok (and (null issues) (null config-error))
          :capabilities (control-host-capabilities host)
          :diagnostics diagnostics
          :error-codes (control-error-code-reference))))

;;; Method dispatch and in-process bridge

(defun %dispatch-control-method (host method params)
  (%validate-params params)
  (case method
    (:ping (list :pong t
                 :protocol-version +control-protocol-version+
                 :cursor (control-host-current-cursor host)))
    (:capabilities (control-host-capabilities host))
    (:snapshot (control-host-snapshot host))
    (:follow
     (control-host-follow host
                          :after (%param params :after nil)
                          :limit (%param params :limit +control-default-follow-limit+)))
    (:diagnostics (control-host-diagnostics host
                                            :kernel-id (%param params :kernel-id nil)))
    (:diagnostics/report
     (control-host-diagnostics-report host
                                      :kernel-id (%param params :kernel-id nil)))
    (:errors (control-error-code-reference))
    (:inspect/error-codes (control-error-code-reference))
    ;; Sessions
    (:session/create
     (control-host-session-create host
                                  :id (%param params :id nil)
                                  :metadata (%param params :metadata nil)
                                  :title (%param params :title nil)))
    (:session/list
     (control-host-session-summaries host
                                     :id (%param params :id nil)
                                     :metadata (%param params :metadata nil)
                                     :limit (%param params :limit nil)))
    (:session/get
     (control-host-session-detail host (%require-string params :id)))
    (:session/resume
     (control-host-session-resume host (%require-string params :id)))
    (:session/query
     (control-host-session-query host
                                 :id (%param params :id nil)
                                 :metadata (%param params :metadata nil)
                                 :limit (%param params :limit nil)))
    (:session/projection
     (control-host-session-projection
      host (%require-string params :id)
      :include-messages (%require-boolean params :include-messages :default nil)
      :include-trace (%require-boolean params :include-trace :default nil)))
    (:session/search
     (control-host-session-search
      host (%require-string params :id) (%require-string params :text)
      :case-sensitive (%require-boolean params :case-sensitive :default nil)
      :limit (%param params :limit nil)))
    (:session/delete
     (control-host-session-delete host (%require-string params :id)))
    (:session/update
     (apply #'control-host-session-update host (%require-string params :id)
            (append
             (when (%has-param-p params :metadata)
               (list :metadata (%param params :metadata nil)))
             (when (%has-param-p params :title)
               (list :title (%param params :title nil))))))
    (:session/fork
     (control-host-session-fork
      host (%require-string params :source-id)
      (%require-string params :new-id)
      :cut-sequence (%param params :cut-sequence nil)
      :metadata (%param params :metadata nil)
      :title (%param params :title nil)))
    (:session/export
     (control-host-session-export
      host (%require-string params :id)
      :format (%param params :format :json)
      :cut-sequence (%param params :cut-sequence nil)))
    (:session/replay
     (control-host-session-replay host (%require-string params :id)))
    ;; Orchestration (M23)
    (:orchestration/get
     (control-host-orchestration
      host
      :agent-id (%param params :agent-id nil)
      :session-id (%param params :session-id nil)))
    (:orchestration/skills/reload
     (control-host-reload-skills host
                                 :agent-id (%param params :agent-id nil)))
    (:orchestration/workflow/run
     (control-host-run-workflow
      host (%require-string params :workflow-id)
      :input (%param params :input "")
      :agent-id (%param params :agent-id nil)
      :session-id (%param params :session-id nil)
      :provider-id (%param params :provider-id nil)
      :model (%param params :model nil)
      :run-id (%param params :run-id nil)))
    (:orchestration/workflow/resume
     (control-host-resume-workflow
      host (%require-string params :workflow-id)
      (%require-string params :run-id)
      :agent-id (%param params :agent-id nil)
      :session-id (%param params :session-id nil)
      :provider-id (%param params :provider-id nil)
      :model (%param params :model nil)))
    (:orchestration/subagents
     (control-host-orchestration-subagents host))
    (:orchestration/subagent/cancel
     (control-host-cancel-subagent
      host (%require-string params :id)
      :interrupt (%require-boolean params :interrupt :default nil)
      :reason (%param params :reason nil)))
    ;; Agents
    (:agent/create
     (control-host-create-agent
      host
      :id (%param params :id nil)
      :provider-id (%param params :provider-id nil)
      :model (%param params :model nil)
      :session-id (%param params :session-id nil)
      :title (%param params :title nil)
      :system-prompt (%param params :system-prompt nil)
      :max-turns (%param params :max-turns 8)
      :streaming-p (%require-boolean params :streaming-p :default nil))
     (agent-summary-data (control-host-plane host) (%param params :id nil)))
    (:agent/list (agents-data (control-host-plane host)))
    (:agent/get (agent-trace-data (%agent-id-param params)
                                  (control-host-plane host)))
    (:agent/remove
     (control-host-unregister-agent host (%agent-id-param params)))
    (:agent/prompt
     (let* ((agent-id (%agent-id-param params))
            (content-blocks (%control-parse-content-blocks
                             (%param params :content-blocks nil)))
            (prompt (%param params :prompt nil))
            (wait (%require-boolean params :wait :default nil))
            (max-turns (%param params :max-turns nil)))
       (unless (stringp prompt)
         (error 'invalid-control-request
                :reason "Parameter :PROMPT must be a string."))
       (unless (or (plusp (length prompt)) content-blocks)
         (error 'invalid-control-request
                :reason "Parameter :PROMPT must be non-empty unless :CONTENT-BLOCKS are supplied."))
       (control-host-prompt host agent-id prompt
                            :wait wait :max-turns max-turns
                            :content-blocks content-blocks)))
    (:agent/steer
     (control-host-steer-agent host (%agent-id-param params)
                               (%require-string params :message)))
    (:agent/followup
     (control-host-followup-agent host (%agent-id-param params)
                                  (%require-string params :message)))
    (:agent/cancel
     (control-host-cancel-agent host (%agent-id-param params)
                                :reason (%param params :reason nil)))
    (:agent/context
     (control-host-agent-context host (%agent-id-param params)))
    (:agent/compact
     (control-host-compact-agent host (%agent-id-param params)
                                 :reason (%param params :reason "Manual context compaction.")))
    ;; Approvals
    (:approval/list
     (control-host-approvals host
                             :pending-only (%require-boolean
                                            params :pending-only :default nil)))
    (:approval/decide
     (unless (%has-param-p params :approved)
       (error 'invalid-control-request
              :reason "Approval request requires :APPROVED."))
     (control-host-decide-approval host
                                   (%require-string params :request-id)
                                   (%require-boolean params :approved)
                                   :reason (%param params :reason nil)))
    ;; Questions
    (:question/ask
     (control-host-ask-question host
                                (%require-string params :prompt)
                                :options (%param params :options nil)
                                :context (%param params :context nil)))
    (:question/list
     (control-host-questions host
                             :pending-only (%require-boolean
                                            params :pending-only :default nil)))
    (:question/answer
     (control-host-answer-question host
                                   (%require-string params :request-id)
                                   (%param params :answer nil)))
    ;; Legacy inspection compatibility
    (:inspect/kernel
     (kernel-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/plugins
     (plugins-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/kernel-config
     (kernel-config-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/kernel-config-schema
     (kernel-config-schema-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/kernel-services
     (kernel-services-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/kernel-transactions
     (kernel-transactions-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/store-sessions
     (sessions-data (control-host-plane host) (%param params :store-id nil)))
    (:inspect/store-session
     (session-data (%param params :session-id nil)
                   (control-host-plane host)
                   (%param params :store-id nil)))
    (:inspect/agents
     (agents-data (control-host-plane host)))
    (:inspect/agent-trace
     (agent-trace-data (%param params :agent-id nil)
                       (control-host-plane host)))
    (otherwise
     (error 'unknown-control-method :method method))))

(defun control-host-dispatch (host request)
  "Validate REQUEST and return a versioned response envelope.

Errors become structured :OK NIL responses; HOST never mutates untrusted input."
  (check-type host <control-host>)
  (let* ((raw-id (and (listp request) (getf request :id)))
         (request-id (and (stringp raw-id) raw-id)))
    (handler-case
        (progn
          (validate-control-request request)
          (unless (eql (getf request :version) +control-protocol-version+)
            (error 'unsupported-control-version :version (getf request :version)))
          (unless (control-token-equal-p (getf request :token)
                                         (control-host-auth-token host))
            (error 'unauthorized-control-request
                   :reason "Control auth token is missing or invalid."))
          (let* ((method (getf request :method))
                 (params (getf request :params))
                 (result (%dispatch-control-method host method params)))
            (control-success-response request-id result)))
      (control-protocol-error (condition)
        (let* ((error (condition->control-error condition)))
          (control-error-response request-id
                                  (getf error :code)
                                  (getf error :message)
                                  :details (getf error :details))))
      (harness-error (condition)
        (let* ((error (condition->control-error condition)))
          (control-error-response request-id
                                  (getf error :code)
                                  (getf error :message)
                                  :details (getf error :details))))
      (error (condition)
        (let* ((error (condition->control-error condition)))
          (control-error-response request-id
                                  (getf error :code)
                                  (getf error :message)
                                  :details (getf error :details)))))))

(defun control-host-request (host method &key params token)
  "Build an authenticated in-process request for HOST and return its response.

When TOKEN is NIL HOST's local token is used; transport clients must send the
token explicitly in their request envelope."
  (check-type host <control-host>)
  (let ((id (%with-host-lock (host)
              (format nil "req-~D" (incf (%host-request-counter host)))))
        (effective-token (or token (control-host-auth-token host))))
    (control-host-dispatch host
                           (make-control-request method
                                                 :id id
                                                 :token effective-token
                                                 :params params))))

(defun control-host-call (host method &key params token)
  "Call METHOD on HOST and return the response envelope."
  (control-host-request host method :params params :token token))

(defun control-default-call (method &optional params)
  "Call METHOD on the optional default control host via the protocol bridge."
  (control-host-request (or *control-host*
                            (return-from control-default-call
                              (control-error-response
                               nil :no-host "No default control host is installed.")))
                        method :params params))

(defun control-host-result (response)
  "Return RESPONSE's :RESULT or signal a protocol error for :OK NIL responses."
  (validate-control-response response)
  (if (getf response :ok)
      (getf response :result)
      (let ((error (getf response :error)))
        (error 'invalid-control-request
               :reason (getf error :message)
               :code (getf error :code)
               :details (getf error :details)))))
