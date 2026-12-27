(in-package #:ailh-kernel)

(declaim (ftype (function (t t &rest t) t) kernel-authorize))
(declaim (ftype (function (t t) (or null t)) kernel-find-plugin))
(declaim (ftype (function (t t) t) %event-bus-register-active-context
                %event-bus-unregister-active-context))

(defparameter +event-dispatch-modes+ '(:emit :cascade :parallel :serial :bail :async)
  "Closed set of typed event dispatch modes.

:CASCADE uses next-continuation middleware semantics. :ASYNC schedules listeners
as managed asynchronous executions and returns immediately; use
EVENT-CONTEXT-WAIT to join and collect deterministic results/errors.")

(defun event-dispatch-mode-p (mode)
  "Return true when MODE is a supported kernel event dispatch mode."
  (not (null (member mode +event-dispatch-modes+ :test #'eq))))

(defparameter *event-value-unset* (gensym "EVENT-VALUE-UNSET")
  "Sentinel distinguishing an omitted :VALUE from an explicit NIL.")

(defclass runtime-event ()
  ((id :initarg :id
       :reader runtime-event-id)
   (type :initarg :type
         :reader runtime-event-type)
   (version :initarg :version
            :initform 1
            :reader runtime-event-version)
   (data :initarg :data
         :initform nil
         :reader %runtime-event-data)
   (source :initarg :source
           :initform nil
           :reader runtime-event-source)
   (timestamp :initarg :timestamp
              :reader runtime-event-timestamp)
   (correlation-id :initarg :correlation-id
                   :initform nil
                   :reader runtime-event-correlation-id)
   (causation-id :initarg :causation-id
                 :initform nil
                 :reader runtime-event-causation-id)
   (kernel :initarg :kernel
           :initform nil
           :reader runtime-event-kernel))
  (:documentation "A typed runtime event carrying id, type, version, source,
creation timestamp, optional correlation/causation ids, and property-list
payload. Frozen after creation; payload accessors return copies."))

(defun %valid-event-reference-p (value)
  (or (null value)
      (and (symbolp value) (not (null value)))
      (and (stringp value) (plusp (length value)))))

(defun make-runtime-event (type &key data (source nil) kernel
                                    (id nil id-supplied-p)
                                    (version 1)
                                    (timestamp nil timestamp-supplied-p)
                                    (correlation-id nil)
                                    (causation-id nil))
  "Create a validated immutable RUNTIME-EVENT of TYPE.

DATA is the payload plist. SOURCE identifies the publishing plugin/runtime
component; CORRELATION-ID/CAUSATION-ID carry optional trace links; VERSION is a
positive event schema version; TIMESTAMP defaults to universal time; ID
defaults to a generated unique identifier."
  (unless (and type (symbolp type))
    (error 'invalid-event
           :reason (format nil "Event type must be a non-nil symbol, got ~S." type)))
  (unless (or (null data) (and (listp data) (evenp (length data))))
    (error 'invalid-event
           :reason (format nil "Event data must be NIL or an even-length property list, got ~S."
                           data)))
  (unless (and (integerp version) (plusp version))
    (error 'invalid-event
           :reason (format nil "Event version must be a positive integer, got ~S."
                           version)))
  (let ((resolved-id (if id-supplied-p id (%next-object-id "event")))
        (resolved-timestamp
          (if timestamp-supplied-p timestamp
              (ailh-platform:platform-universal-time))))
    (unless (%valid-event-reference-p resolved-id)
      (error 'invalid-event
             :reason (format nil "Event id must be a non-empty symbol or string, got ~S."
                             resolved-id)))
    (unless (%valid-event-reference-p source)
      (error 'invalid-event
             :reason (format nil "Event source must be NIL, a symbol, or a string, got ~S."
                             source)))
    (unless (%valid-event-reference-p correlation-id)
      (error 'invalid-event
             :reason (format nil "Event correlation id must be NIL, a symbol, or a string, got ~S."
                             correlation-id)))
    (unless (%valid-event-reference-p causation-id)
      (error 'invalid-event
             :reason (format nil "Event causation id must be NIL, a symbol, or a string, got ~S."
                             causation-id)))
    (unless (or (null resolved-timestamp) (realp resolved-timestamp))
      (error 'invalid-event
             :reason (format nil "Event timestamp must be NIL or a real, got ~S."
                             resolved-timestamp)))
    (make-instance 'runtime-event
                   :id resolved-id
                   :type type
                   :version version
                   :data (copy-list data)
                   :source source
                   :timestamp resolved-timestamp
                   :correlation-id correlation-id
                   :causation-id causation-id
                   :kernel kernel)))

(defun runtime-event-data (event)
  "Return a fresh copy of EVENT's payload plist."
  (check-type event runtime-event)
  (copy-list (%runtime-event-data event)))

(defun runtime-event-payload (event)
  "Return a fresh copy of EVENT's payload; alias for RUNTIME-EVENT-DATA."
  (runtime-event-data event))

(defstruct (event-result-cell (:constructor %make-event-result-cell ()))
  value
  (filled-p nil))

(defclass event-context ()
  ((event :initarg :event
          :reader event-context-event)
   (value :initarg :value
          :accessor event-context-value)
   (results :initform '()
            :accessor %event-context-results)
   (errors :initform '()
            :accessor %event-context-errors)
   (stopped-p :initform nil
              :accessor %event-context-stopped-p)
   (mode :initarg :mode
         :reader event-context-mode)
   (kernel :initarg :kernel
           :initform nil
           :reader event-context-kernel)
   (scope :initarg :scope
          :initform nil
          :reader event-context-scope)
   (bus :initarg :bus
        :initform nil
        :reader %event-context-bus)
   (execution-context :initarg :execution-context
                      :initform nil
                      :accessor event-context-execution-context)
   (diagnostics-context :initarg :diagnostics-context
                        :initform nil
                        :reader %event-context-diagnostics-context)
   (async-tasks :initform '()
                :accessor %event-context-async-tasks)
   (async-lock :initform (make-lock :name "event-context-async")
               :reader %event-context-async-lock))
  (:documentation "Mutable dispatch context passed to event handlers.

Handlers may inspect EVENT, read/set VALUE, and call EVENT-CONTEXT-STOP.
RESULTS and ERRORS collect deterministic handler outcomes."))

(defun %event-result-value (entry)
  (if (event-result-cell-p entry)
      (event-result-cell-value entry)
      entry))

(defun event-context-results (context)
  "Return handler return values collected by CONTEXT in invocation order."
  (check-type context event-context)
  (mapcar #'%event-result-value (%event-context-results context)))

(defun %reserve-event-result (context)
  (let ((cell (%make-event-result-cell)))
    (setf (%event-context-results context)
          (append (%event-context-results context) (list cell)))
    cell))

(defun %complete-event-result (cell value)
  (setf (event-result-cell-value cell) value
        (event-result-cell-filled-p cell) t)
  value)

(defun %cancel-event-result (context cell)
  (setf (%event-context-results context)
        (remove cell (%event-context-results context) :test #'eq))
  nil)

(defun event-context-errors (context)
  "Return handler failures collected by CONTEXT as plists (:LISTENER :CONDITION)."
  (check-type context event-context)
  (copy-list (%event-context-errors context)))

(defun event-context-stopped-p (context)
  "Return true when a handler or dispatch mode stopped CONTEXT."
  (check-type context event-context)
  (%event-context-stopped-p context))

(defun event-context-stop (context &optional (value nil value-supplied-p))
  "Request that sequential dispatch stop after the current handler.

When VALUE is supplied it also becomes the context value. Returns CONTEXT."
  (check-type context event-context)
  (setf (%event-context-stopped-p context) t)
  (when value-supplied-p
    (setf (event-context-value context) value))
  context)

(defstruct (event-async-task (:constructor %make-event-async-task (listener child)))
  listener
  child
  fiber
  (merged-p nil))

(defun event-context-async-p (context)
  "Return true when CONTEXT is an asynchronous dispatch."
  (check-type context event-context)
  (eq (event-context-mode context) :async))

(defun %event-context-async-task-list (context)
  (with-lock ((%event-context-async-lock context))
    (copy-list (%event-context-async-tasks context))))

(defun %event-context-pending-task-count (context)
  (count-if (lambda (task) (not (event-async-task-merged-p task)))
            (%event-context-async-task-list context)))

(defun event-context-pending-p (context)
  "Return true when CONTEXT has asynchronous listeners not yet joined."
  (check-type context event-context)
  (not (zerop (%event-context-pending-task-count context))))

(defun %record-event-error (context listener condition)
  (setf (%event-context-errors context)
        (append (%event-context-errors context)
                (list (list :listener listener :condition condition))))
  (let ((diagnostics-context (%event-context-diagnostics-context context)))
    (when diagnostics-context
      (handler-case
          (diagnostics-emit
           diagnostics-context :warn
           (format nil "Event ~S listener failed: ~A"
                   (runtime-event-type (event-context-event context)) condition)
           :data (list :event-type (runtime-event-type (event-context-event context))
                       :listener listener
                       :condition condition))
        (error () nil))))
  nil)

(defun %event-wait-timeout-p (timeout)
  (or (null timeout)
      (and (realp timeout) (>= timeout 0))))

(defun %merge-event-task (context task)
  (with-lock ((%event-context-async-lock context))
    (unless (event-async-task-merged-p task)
      (let ((child (event-async-task-child task)))
        (setf (%event-context-results context)
              (append (%event-context-results context)
                      (copy-list (%event-context-results child)))
              (%event-context-errors context)
              (append (%event-context-errors context)
                      (copy-list (%event-context-errors child))))
        (when (%event-context-stopped-p child)
          (setf (%event-context-stopped-p context) t))
        (setf (event-async-task-merged-p task) t))))
  context)

(defun %record-event-task-failure (task condition)
  (%record-event-error (event-async-task-child task)
                       (event-async-task-listener task)
                       condition))

(defun %join-event-task (task &key timeout)
  (unless (event-async-task-merged-p task)
    (let ((fiber (event-async-task-fiber task)))
      (when fiber
        (handler-case
            (fiber-join fiber :timeout timeout :signal-errors t)
          (error (condition)
            (when (typep condition 'ailh-platform:platform-timeout)
              (fiber-cancel fiber "Event dispatch wait timed out."))
            (%record-event-task-failure task condition))))))
  task)

(defun event-context-wait (context &key timeout)
  "Join asynchronous listeners for CONTEXT and merge results/errors deterministically.

TIMEOUT, when supplied, bounds the shared wait deadline. A timed-out listener
fiber is cancelled and its timeout is recorded as a listener error. Returns
CONTEXT. Safe to call multiple times."
  (check-type context event-context)
  (unless (%event-wait-timeout-p timeout)
    (error 'invalid-event
           :reason (format nil
                           "Event wait timeout must be NIL or a non-negative real, got ~S."
                           timeout)))
  (let ((deadline (and timeout
                       (ailh-platform:make-platform-deadline timeout))))
    (dolist (task (%event-context-async-task-list context))
      (unless (event-async-task-merged-p task)
        (let* ((fiber (event-async-task-fiber task))
               (remaining (and deadline
                               (ailh-platform:deadline-remaining deadline))))
          (cond
            ((and deadline (<= remaining 0))
             (when fiber
               (fiber-cancel fiber "Event dispatch wait timed out."))
             (%record-event-task-failure
              task
              (make-condition 'ailh-platform:platform-timeout
                              :timeout-seconds timeout))
             (%merge-event-task context task))
            (t
             (%join-event-task task :timeout remaining)
             (%merge-event-task context task))))))
    (unless (event-context-pending-p context)
      (let ((bus (%event-context-bus context)))
        (when bus
          (%event-bus-unregister-active-context bus context)))))
  context)

(defun event-context-cancel (context &optional reason)
  "Cancel every unfinished asynchronous listener fiber for CONTEXT.

Returns CONTEXT. Results/errors already recorded remain observable; call
EVENT-CONTEXT-WAIT after cancellation to join and merge the terminated tasks."
  (check-type context event-context)
  (dolist (task (%event-context-async-task-list context) context)
    (unless (event-async-task-merged-p task)
      (let ((fiber (event-async-task-fiber task)))
        (when fiber
          (fiber-cancel fiber
                        (or reason "Event dispatch was cancelled.")))))))

(defclass event-listener ()
  ((type :initarg :type
         :reader event-listener-type)
   (handler :initarg :handler
            :reader event-listener-handler)
   (priority :initarg :priority
             :initform 0
             :reader event-listener-priority)
   (once-p :initarg :once-p
           :initform nil
           :reader event-listener-once-p)
   (scope :initarg :scope
          :initform nil
          :reader event-listener-scope)
   (owner :initarg :owner
          :initform nil
          :reader event-listener-owner)
   (filter :initarg :filter
           :initform nil
           :reader event-listener-filter)
   (timeout :initarg :timeout
            :initform nil
            :reader event-listener-timeout)
   (sequence :initarg :sequence
             :reader %event-listener-sequence)
   (effect :initarg :effect
           :initform nil
           :accessor %event-listener-effect)
   (disposed-p :initform nil
               :accessor %event-listener-disposed-p))
  (:documentation "Registered typed event handler with priority, once, scope, and owner metadata."))

(defun %normalize-event-handler (handler)
  (cond
    ((functionp handler) handler)
    ((and handler (symbolp handler) (fboundp handler)) (symbol-function handler))
    (t nil)))

(defclass event-bus ()
  ((listeners :initform '()
              :accessor %event-bus-listeners)
   (contract-registry :initarg :contract-registry
                      :reader event-bus-contract-registry)
   (authorizer :initarg :authorize
               :initform nil
               :reader event-bus-authorizer)
   (kernel :initarg :kernel
           :initform nil
           :accessor %event-bus-kernel)
   (next-sequence :initform 0
                  :accessor %event-bus-next-sequence)
   (active-contexts :initform '()
                    :accessor %event-bus-active-contexts)
   (lock :initform (make-lock :name "event-bus")
         :reader %event-bus-lock))
  (:documentation "Typed event listener bus dispatching against an EVENT-CONTRACT-REGISTRY.

Delivery is strictly in-memory: process-local, best-effort, non-durable across
process termination, without global ordering guarantees; async/retry may
duplicate delivery. Durable delivery is a dedicated plugin responsibility."))

(defun make-event-bus (&key contract-registry (authorize nil authorize-supplied-p))
  "Create an EVENT-BUS backed by CONTRACT-REGISTRY and optional AUTHORIZER.

When CONTRACT-REGISTRY is omitted a child registry inheriting the default host
contract catalog is created. AUTHORIZE is an optional governance hook called
with a plist (:OPERATION :PUBLISH/:SUBSCRIBE :EVENT-TYPE :EVENT :SCOPE :OWNER)."
  (declare (ignore authorize-supplied-p))
  (let ((registry (or contract-registry
                      (make-event-contract-registry
                       :inherit-default-contracts t))))
    (check-type registry event-contract-registry)
    (check-type authorize (or null function))
    (make-instance 'event-bus :contract-registry registry :authorize authorize)))

(defun %event-bus-register-active-context (registry context)
  (with-lock ((%event-bus-lock registry))
    (unless (member context (%event-bus-active-contexts registry) :test #'eq)
      (setf (%event-bus-active-contexts registry)
            (append (%event-bus-active-contexts registry) (list context)))))
  context)

(defun %event-bus-unregister-active-context (registry context)
  (with-lock ((%event-bus-lock registry))
    (setf (%event-bus-active-contexts registry)
          (remove context (%event-bus-active-contexts registry) :test #'eq)))
  context)

(defun %event-bus-active-contexts-copy (registry)
  (with-lock ((%event-bus-lock registry))
    (copy-list (%event-bus-active-contexts registry))))

(defun %event-bus-authorize (registry operation type &key event scope owner reason)
  (let ((authorizer (event-bus-authorizer registry)))
    (when authorizer
      (unless (funcall authorizer
                       (list :operation operation
                             :event-type type
                             :event event
                             :scope scope
                             :owner owner
                             :reason reason))
        (error 'event-authorization-denied
               :event-type type
               :operation operation
               :reason (or reason
                           "Event bus authorizer denied the operation.")))))
  (let ((kernel (%event-bus-kernel registry)))
    (when kernel
      (kernel-authorize kernel operation
                        :event-type type
                        :event event
                        :scope scope
                        :owner owner
                        :reason reason
                        :event-bus registry)))
  t)

(defun %normalize-event-filter (filter)
  (cond
    ((null filter) nil)
    ((functionp filter) filter)
    ((and (symbolp filter) (fboundp filter)) (symbol-function filter))
    ((and (listp filter) (evenp (length filter))) (copy-tree filter))
    (t (error 'invalid-event-handler
              :reason (format nil "Event listener filter must be NIL, a function, or a property list, got ~S."
                              filter)))))

(defun %event-filter-matches-p (filter event)
  (cond
    ((null filter) t)
    ((functionp filter)
     (handler-case
         (not (null (funcall filter event)))
       (error () nil)))
    ((listp filter)
     (let ((data (runtime-event-data event)))
       (loop for (key value) on filter by #'cddr
             always (equal (getf data key) value))))
    (t nil)))

(defun %remove-event-listener (registry listener)
  (let ((removed-p nil)
        (effect nil))
    (with-lock ((%event-bus-lock registry))
      (unless (%event-listener-disposed-p listener)
        (setf (%event-listener-disposed-p listener) t
              (%event-bus-listeners registry)
              (remove listener (%event-bus-listeners registry) :test #'eq)
              removed-p t
              effect (%event-listener-effect listener))))
    (when (and removed-p effect
               (typep effect 'scope-resource)
               (not (scope-resource-disposed-p effect)))
      (handler-case
          (scope-resource-dispose effect)
        (error () nil)))
    removed-p))

(defun event-bus-register (registry type handler &key (priority 0) once-p
                                                          scope owner filter timeout)
  "Register HANDLER for event TYPE in REGISTRY and return an EFFECT.

PRIORITY defaults to 0; higher priority listeners run first (ties retain
registration order). ONCE-P removes the listener after its first invocation.
When SCOPE is supplied the listener is only active when dispatching within
SCOPE or its descendants, and the returned effect is attached to SCOPE."
  (check-type registry event-bus)
  (unless (and type (symbolp type))
    (error 'invalid-event
           :reason (format nil "Event type must be a non-nil symbol, got ~S." type)))
  (let ((normalized (%normalize-event-handler handler)))
    (unless normalized
      (error 'invalid-event-handler
             :reason (format nil "Event handler must be a function or fbound symbol, got ~S."
                             handler)))
    (unless (integerp priority)
      (error 'invalid-event-handler
             :reason (format nil "Event listener priority must be an integer, got ~S."
                             priority)))
    (unless (member once-p '(t nil))
      (error 'invalid-event-handler
             :reason (format nil "Event listener :ONCE-P must be T or NIL, got ~S."
                             once-p)))
    (unless (or (null timeout)
                (and (realp timeout) (>= timeout 0)))
      (error 'invalid-event-handler
             :reason (format nil "Event listener timeout must be NIL or a non-negative real, got ~S."
                             timeout)))
    (when scope
      (check-type scope scope)
      (%require-live-scope scope 'event-bus-register))
    (%event-bus-authorize registry :subscribe type
                          :scope scope :owner owner)
    (let ((listener nil) (effect nil) (normalized-filter nil))
      (with-lock ((%event-bus-lock registry))
        (setf normalized-filter (%normalize-event-filter filter)
              listener (make-instance 'event-listener
                                      :type type
                                      :handler normalized
                                      :priority priority
                                      :once-p once-p
                                      :scope scope
                                      :owner owner
                                      :filter normalized-filter
                                      :timeout timeout
                                      :sequence (incf (%event-bus-next-sequence registry)))
              effect (make-scope-resource
                      (lambda ()
                        (%remove-event-listener registry listener))
                      :description (format nil "event listener ~S" type)
                      :owner owner)
              (%event-listener-effect listener) effect
              (%event-bus-listeners registry)
              (append (%event-bus-listeners registry) (list listener))))
      (handler-case
          (progn
            (when scope
              (scope-add-resource scope effect))
            (own-resource-in-current-owner effect :exclude-scope scope))
        (error (condition)
          (%remove-event-listener registry listener)
          (error condition)))
      effect)))

(defun %listener-sort-key-before-p (left right)
  (or (> (event-listener-priority left) (event-listener-priority right))
      (and (= (event-listener-priority left) (event-listener-priority right))
           (< (%event-listener-sequence left) (%event-listener-sequence right)))))

(defun %event-listener-owner-active-p (registry listener)
  "Return true when LISTENER's owning plugin is not deactivating or inactive."
  (let ((kernel (%event-bus-kernel registry))
        (owner (event-listener-owner listener)))
    (if (or (null kernel) (null owner))
        t
        (let ((plugin (kernel-find-plugin kernel owner)))
          (or (null plugin)
              (not (member (plugin-state plugin)
                           '(:deactivating :stopped :unloaded :failed)
                           :test #'eq)))))))

(defun event-bus-listeners (registry &key type scope event)
  "Return eligible listeners for TYPE/SCOPE/EVENT sorted by priority then registration order.

Listeners with no scope are always eligible. Scoped listeners are eligible only
when SCOPE is supplied and the listener scope is SCOPE or an ancestor; NIL
SCOPE selects only unscoped listeners. When EVENT is supplied subscription
filters are evaluated against it."
  (check-type registry event-bus)
  (when event
    (check-type event runtime-event))
  (let* ((snapshot
           (with-lock ((%event-bus-lock registry))
             (remove-if #'%event-listener-disposed-p
                        (copy-list (%event-bus-listeners registry)))))
         (eligible
           (remove-if-not
            (lambda (listener)
              (and (%event-listener-owner-active-p registry listener)
                   (or (null type) (eq (event-listener-type listener) type))
                   (let ((listener-scope (event-listener-scope listener)))
                     (or (null listener-scope)
                         (and scope (scope-ancestor-p listener-scope scope))))
                   (or (null event)
                       (%event-filter-matches-p
                        (event-listener-filter listener) event))))
            snapshot)))
    (sort (copy-list eligible) #'%listener-sort-key-before-p)))

(defun event-bus-listener-count (registry)
  "Return the number of live listeners in REGISTRY."
  (check-type registry event-bus)
  (with-lock ((%event-bus-lock registry))
    (count-if-not #'%event-listener-disposed-p
                  (%event-bus-listeners registry))))

(defun event-listener-effect (listener)
  (check-type listener event-listener)
  (%event-listener-effect listener))

(defun event-bus-unregister (registry listener-or-effect)
  "Unregister a listener or dispose its subscription effect; return true when removed."
  (check-type registry event-bus)
  (cond
    ((typep listener-or-effect 'event-listener)
     (%remove-event-listener registry listener-or-effect))
    ((typep listener-or-effect 'scope-resource)
     (if (scope-resource-disposed-p listener-or-effect)
         nil
         (progn
           (scope-resource-dispose listener-or-effect)
           t)))
    (t (error 'invalid-event-handler
              :reason (format nil "Expected event listener or subscription effect, got ~S."
                              listener-or-effect)))))

(defun unsubscribe-event (registry subscription)
  "Alias for EVENT-BUS-UNREGISTER."
  (event-bus-unregister registry subscription))

(defun %invoke-event-listener (listener context)
  "Invoke LISTENER with CONTEXT, recording result/error; return (values result error)."
  (let ((result nil)
        (failure nil)
        (timeout (event-listener-timeout listener)))
    (handler-case
        (setf result
              (cond
                ((null timeout)
                 (funcall (event-listener-handler listener) context))
                ((<= timeout 0)
                 (error (make-condition
                         'event-handler-timeout
                         :event-type (runtime-event-type (event-context-event context))
                         :listener listener
                         :timeout-seconds timeout)))
                (t
                 (handler-case
                     (ailh-platform:call-with-platform-timeout
                      timeout
                      (lambda ()
                        (funcall (event-listener-handler listener) context)))
                   (ailh-platform:platform-timeout (condition)
                     (error (make-condition
                             'event-handler-timeout
                             :event-type (runtime-event-type
                                          (event-context-event context))
                             :listener listener
                             :timeout-seconds
                             (or (ailh-platform:platform-timeout-seconds condition)
                                 timeout))))))))
      (error (condition)
        (setf failure condition)))
    (setf (%event-context-results context)
          (append (%event-context-results context) (list result)))
    (when failure
      (%record-event-error context listener failure))
    (when (event-listener-once-p listener)
      (let ((effect (%event-listener-effect listener)))
        (when effect
          (ailh-kernel:with-cleanup-errors-ignored
       (scope-resource-dispose effect)))))
    (values result failure)))

(defun %dispatch-sequential (listeners context)
  (let ((mode (event-context-mode context)))
    (dolist (listener listeners)
      (multiple-value-bind (result failure)
          (%invoke-event-listener listener context)
        (cond
          (failure
           (when (member mode '(:serial :bail) :test #'eq)
             (setf (%event-context-stopped-p context) t)
             (return)))
          ((and (member mode '(:serial :bail) :test #'eq)
                (%event-context-stopped-p context))
           (return))
          ((and result (eq mode :serial))
           (setf (event-context-value context) result))
          ((and result (eq mode :bail))
           (setf (event-context-value context) result)
           (setf (%event-context-stopped-p context) t)
           (return)))))
    context))

(defun %make-child-event-context (context value)
  (let ((diagnostics-context (%event-context-diagnostics-context context)))
    (make-instance 'event-context
                   :event (event-context-event context)
                   :value value
                   :mode (event-context-mode context)
                   :kernel (event-context-kernel context)
                   :scope (event-context-scope context)
                   :bus (%event-context-bus context)
                   :execution-context
                   (event-context-execution-context context)
                   :diagnostics-context diagnostics-context)))

(defun %event-base-context (diagnostics-context scope kernel)
  (or (and diagnostics-context
           (typep diagnostics-context 'context)
           diagnostics-context)
      (and scope (scope-context scope))
      (and kernel (kernel-context kernel))
      (context-child nil)))

(defun %event-listener-fiber (registry listener context)
  (let* ((kernel (event-context-kernel context))
         (base-context (or (event-context-execution-context context)
                           (context-child nil)))
         (base-scope (or (event-context-scope context)
                         (context-active-scope base-context)))
         (event (event-context-event context))
         (event-type (runtime-event-type event)))
    (make-fiber
     :name (format nil "event-~(~A~)" event-type)
     :supervisor (and kernel (kernel-fiber-supervisor kernel))
     :context base-context
     :scope base-scope
     :metadata (list :event-type event-type
                     :event-id (runtime-event-id event)
                     :listener-owner (event-listener-owner listener))
     :function
     (lambda ()
       (let* ((self (current-fiber))
              (execution-context (fiber-context self)))
         (setf (event-context-execution-context context)
               execution-context)
         (handler-case
             (progn
               (%event-bus-authorize
                registry :subscribe event-type
                :event event
                :scope (event-context-scope context)
                :owner (event-listener-owner listener)
                :reason "Event listener execution boundary.")
               (%invoke-event-listener listener context))
           (error (condition)
             (%record-event-error context listener condition))))))))

(defun %start-event-task (registry listener context)
  (let* ((child (%make-child-event-context
                 context (event-context-value context)))
         (fiber (%event-listener-fiber registry listener child))
         (task (%make-event-async-task listener child)))
    (setf (event-async-task-fiber task) fiber)
    (fiber-start fiber)
    task))

(defun %dispatch-parallel (registry listeners context)
  (let ((tasks
          (mapcar (lambda (listener)
                    (%start-event-task registry listener context))
                  listeners)))
    (dolist (task tasks)
      (%join-event-task task)
      (%merge-event-task context task)))
  context)

(defun %dispatch-async (registry listeners context)
  "Schedule listeners as asynchronous managed Fiber executions and return immediately.

Each listener runs in its own managed Fiber with a child Context/Scope and
inherited cancellation. Results and errors are isolated per listener and merged
deterministically in listener order when EVENT-CONTEXT-WAIT joins the tasks.
Handler failures are also emitted through diagnostics immediately in each
worker context."
  (let ((tasks
          (mapcar (lambda (listener)
                    (%start-event-task registry listener context))
                  listeners)))
    (with-lock ((%event-context-async-lock context))
      (setf (%event-context-async-tasks context) tasks))
    (when tasks
      (%event-bus-register-active-context registry context)))
  context)

(defun %dispatch-cascade (listeners context continuation)
  "Dispatch LISTENERS with Cordis-compatible next-continuation middleware semantics.

Listeners are invoked outermost-first as (HANDLER CONTEXT NEXT). Calling NEXT
invokes the remaining chain and finally CONTINUATION; omitting NEXT
short-circuits the chain. Calling NEXT more than once signals
INVALID-EVENT-HANDLER. Errors propagate so middleware can intercept or recover
them. The outermost return value becomes EVENT-CONTEXT-VALUE."
  (let ((index 0)
        (total (length listeners))
        (terminal (or continuation
                      (lambda () (event-context-value context)))))
    (labels ((dispatch ()
               (loop while (and (< index total)
                                (%event-listener-disposed-p
                                 (nth index listeners)))
                     do (incf index))
               (if (>= index total)
                   (funcall terminal)
                   (let* ((listener (nth index listeners))
                          (handler (event-listener-handler listener))
                          (called-p nil)
                          (active-p t)
                          (cell nil))
                     (incf index)
                     (setf cell (%reserve-event-result context))
                     (let ((next
                             (lambda ()
                               (unless active-p
                                 (error 'invalid-event-handler
                                        :reason "Event continuation NEXT was called after its handler returned."))
                               (when called-p
                                 (error 'invalid-event-handler
                                        :reason "Event continuation NEXT was called more than once."))
                               (setf called-p t)
                               (dispatch))))
                       (unwind-protect
                            (let ((result (funcall handler context next)))
                              (%complete-event-result cell result)
                              result)
                         (setf active-p nil)
                         (when (event-listener-once-p listener)
                           (let ((effect (%event-listener-effect listener)))
                             (when effect
                               (ailh-kernel:with-cleanup-errors-ignored
                                   (scope-resource-dispose effect)))))
                         (unless (event-result-cell-filled-p cell)
                           (%cancel-event-result context cell))))))))
      (let ((result (dispatch)))
        (setf (event-context-value context) result)
        context))))

(defun dispatch-event (registry event &key (mode :emit) (value *event-value-unset*)
                                          continuation scope kernel diagnostics-context)
  "Dispatch EVENT through REGISTRY using MODE and return an EVENT-CONTEXT.

Modes:
- :EMIT invokes all eligible listeners; errors are isolated/recorded.
- :CASCADE invokes listeners outermost-first as (HANDLER CONTEXT NEXT). NEXT
  invokes the remaining chain and finally CONTINUATION (default: return the
  current context value); omitting NEXT short-circuits the chain. The outermost
  return value becomes the context value.
- :SERIAL invokes all listeners in order; non-NIL returns update VALUE and
  dispatch stops only on EVENT-CONTEXT-STOP or error.
- :BAIL stops on first non-NIL return, stop request, or error.
- :PARALLEL runs all eligible listeners concurrently and joins before returning.
- :ASYNC schedules all eligible listeners as managed executions and returns
  immediately; EVENT-CONTEXT-WAIT joins them and merges results/errors in
  listener order deterministically."
  (check-type registry event-bus)
  (check-type event runtime-event)
  (unless (event-dispatch-mode-p mode)
    (error 'invalid-event
           :reason (format nil "Unknown event dispatch mode ~S (expected one of ~S)."
                           mode +event-dispatch-modes+)))
  (when scope
    (check-type scope scope))
  (let ((effective-continuation
          (when continuation
            (or (%normalize-event-handler continuation)
                (error 'invalid-event-handler
                       :reason (format nil "Event continuation must be a function or fbound symbol, got ~S."
                                       continuation))))))
    (%event-bus-authorize registry :publish (runtime-event-type event)
                          :event event :scope scope)
    (let* ((event-type (runtime-event-type event))
           (contract-registry
             (or (and scope (scope-event-contract-registry scope))
                 (event-bus-contract-registry registry)))
           (contract (find-event-contract contract-registry event-type))
           (listeners (event-bus-listeners registry
                                                :type event-type
                                                :scope scope
                                                :event event))
           (initial-value (if (eq value *event-value-unset*)
                              (runtime-event-data event)
                              value))
           (context (make-instance 'event-context
                                   :event event
                                   :value initial-value
                                   :mode mode
                                   :kernel kernel
                                   :scope scope
                                   :bus registry
                                   :execution-context
                                   (%event-base-context
                                    diagnostics-context scope kernel)
                                   :diagnostics-context diagnostics-context)))
      (when contract
        (validate-event-contract-dispatch
         contract event-type mode (runtime-event-data event)))
      (cond
        ((eq mode :parallel)
         (%dispatch-parallel registry listeners context))
        ((eq mode :async)
         (%dispatch-async registry listeners context))
        ((eq mode :cascade)
         (%dispatch-cascade listeners context effective-continuation))
        (t
         (%dispatch-sequential listeners context)))
      context)))
