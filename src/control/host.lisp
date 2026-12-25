(in-package #:ailh-control)

;;; UI-neutral control host

(defvar *control-host* nil
  "Optional default CONTROL-HOST used by SLY/SLIME/Emacs bridge calls.

Bind or install it explicitly; core modules never read it.")

(defvar *control-current-run* nil
  "Dynamically bound CONTROL-RUN while an agent run executes in a control host.")

(defclass control-run ()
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
   (thread :initarg :thread :initform nil :accessor control-run-thread))
  (:documentation "Tracked agent run managed by a control host."))

(defclass control-approval ()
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
   (permission :initarg :permission :initform nil :reader control-approval-permission)
   (correlation-id :initarg :correlation-id :initform nil
                   :reader control-approval-correlation-id)))

(defclass control-question ()
  ((request-id :initarg :request-id :reader control-question-request-id)
   (prompt :initarg :prompt :reader control-question-prompt)
   (options :initarg :options :initform nil :reader control-question-options)
   (context :initarg :context :initform nil :reader control-question-context)
   (status :initarg :status :initform :pending :accessor control-question-status)
   (answer :initarg :answer :initform nil :accessor control-question-answer)
   (timed-out-p :initform nil :accessor control-question-timed-out-p)
   (cancelled-p :initform nil :accessor control-question-cancelled-p)))

(defclass control-subscription ()
  ((host :initarg :host :reader control-subscription-host)
   (cursor :initarg :cursor :accessor %control-subscription-cursor)
   (limit :initarg :limit :initform +control-default-follow-limit+
          :reader control-subscription-limit)
   (closed-p :initarg :closed-p :initform nil :accessor control-subscription-closed-p)))

(defclass control-host ()
  ((plane :initarg :plane :reader control-host-plane)
   (auth-token :initarg :auth-token :reader control-host-auth-token)
   (session-backend :initarg :session-backend :reader control-host-session-backend)
   (context :initarg :context :reader control-host-context)
   (agent-factory :initarg :agent-factory :initform nil :reader control-host-agent-factory)
   (environment-provider :initarg :environment-provider :initform nil
                         :reader %control-host-environment-provider)
   (service-resolver :initarg :service-resolver :initform nil
                     :reader %control-host-service-resolver)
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
   (mutex :initform (make-lock :name "control-host") :reader %host-mutex))
  (:documentation "UI-neutral control host owning registries, durable sessions, async runs, approvals, questions, and an ordered bounded event ring."))

(defmacro %with-host-lock ((host) &body body)
  `(with-lock ((%host-mutex ,host))
     ,@body))

(defun make-control-host (&key plane session-backend
                               (event-limit 1024)
                               (approval-timeout 300)
                               (question-timeout 300)
                               auth-token
                               context
                               agent-factory
                               environment-provider
                               service-resolver
                               (human-commands (make-human-command-registry)))
  "Create a CONTROL-HOST with explicit PLANE, SESSION-BACKEND, and CONTEXT.

PLANE, SESSION-BACKEND, and CONTEXT are required collaborators; standalone and
test callers construct them explicitly with MAKE-CONTROL-PLANE,
MAKE-MEMORY-SESSION-BACKEND, and MAKE-CONTEXT. AUTH-TOKEN defaults to a random
token; a non-empty explicit token is allowed for local clients/CLI. Approvals
and questions are bounded by their timeouts (NIL disables waiting limits). The
event history is bounded by EVENT-LIMIT. ENVIRONMENT-PROVIDER is an optional
function returning host-level plugin-tree, provider, waiting-reason,
effective-config, and health inspection data. SERVICE-RESOLVER optionally
resolves a service id through the host's service registry; it is called with
(SERVICE-ID &key CONTRACT-VERSION) and returns the service value or NIL when
unavailable."
  (when (null plane)
    (error 'invalid-control-request
           :reason "Control host requires an explicit :PLANE."))
  (when (null session-backend)
    (error 'invalid-control-request
           :reason "Control host requires an explicit :SESSION-BACKEND."))
  (when (null context)
    (error 'invalid-control-request
           :reason "Control host requires an explicit :CONTEXT."))
  (check-type event-limit (integer 1))
  (dolist (timeout (list approval-timeout question-timeout))
    (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
      (error 'invalid-control-request
             :reason (format nil "Control timeout must be NIL or a positive real, got ~S."
                             timeout))))
  (when (and agent-factory (not (functionp agent-factory)))
    (error 'invalid-control-request
           :reason "Control host agent factory must be NIL or a function."))
  (when (and environment-provider (not (functionp environment-provider)))
    (error 'invalid-control-request
           :reason "Control host environment provider must be NIL or a function."))
  (when (and service-resolver (not (functionp service-resolver)))
    (error 'invalid-control-request
           :reason "Control host service resolver must be NIL or a function."))
  (check-type plane control-plane)
  (check-type session-backend session-backend)
  (check-type context context)
  (check-type human-commands human-command-registry)
  (let ((token (if auth-token
                   (%validate-control-auth-token auth-token)
                   (make-control-auth-token))))
    (make-instance 'control-host
                   :plane plane
                   :session-backend session-backend
                   :context context
                   :agent-factory agent-factory
                   :environment-provider environment-provider
                   :service-resolver service-resolver
                   :human-commands human-commands
                   :event-limit event-limit
                   :approval-timeout approval-timeout
                   :question-timeout question-timeout
                   :auth-token token)))

(defun install-control-host (host)
  "Install HOST as the optional default control host and return HOST."
  (check-type host control-host)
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
  (check-type host control-host)
  (%with-host-lock (host)
    (%host-emit-locked host type data)))

(defun %host-current-cursor-locked (host)
  (1- (%host-next-sequence host)))

(defun control-host-current-cursor (host)
  "Return the latest event sequence cursor for HOST."
  (check-type host control-host)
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
  (check-type host control-host)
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
  (check-type host control-host)
  (multiple-value-bind (effective-after effective-limit)
      (%validate-follow-args after limit)
    (let ((result (control-host-follow host :after effective-after :limit 1)))
      (declare (ignore result))
      (make-instance 'control-subscription
                     :host host
                     :cursor effective-after
                     :limit effective-limit))))

(defun control-subscription-cursor (subscription)
  "Return SUBSCRIPTION's next cursor."
  (check-type subscription control-subscription)
  (%control-subscription-cursor subscription))

(defun control-subscription-poll (subscription &key (limit nil))
  "Poll SUBSCRIPTION, update its cursor, and return the follow result.

A closed subscription signals INVALID-CONTROL-REQUEST."
  (check-type subscription control-subscription)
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
  (check-type subscription control-subscription)
  (setf (control-subscription-closed-p subscription) t)
  subscription)

;;; Capabilities and snapshot

(defparameter +control-methods+
  (append (control-query-methods) (control-command-methods)))

(defun control-host-capabilities (host)
  "Return capability discovery data for HOST."
  (check-type host control-host)
  (list :protocol-version +control-protocol-version+
        :methods (copy-list +control-methods+)
        :query-methods (control-query-methods)
        :command-methods (control-command-methods)
        :features '(:snapshot :cursor-follow :reconnect :bounded-events
                    :subscriptions :approvals :questions :async-runs
                    :steering :local-auth :stdio :socket :sessions :agents
                    :session-projections :session-search :error-codes
                    :diagnostics-report
                    :live-events :streaming :human-commands :interactive-control
                    :session-update :session-fork :session-export :session-replay
                    :plugin-composition :context-reports :agent-compaction
                    :orchestration :skill-catalog :tasks :jobs :subagents
                    :workflows :workflow-runs :remote-control :socket-client
                    :model-routing :provider-capability-catalog)
        :auth-required-p t
        :max-follow-limit +control-max-follow-limit+
        :event-limit (control-host-event-limit host)
        :session-backend (prin1-to-string
                          (type-of (control-host-session-backend host)))))
