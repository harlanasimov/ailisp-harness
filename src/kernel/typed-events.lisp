(in-package #:ailh-kernel)

(defparameter +event-dispatch-modes+ '(:emit :waterfall :cascade :parallel :serial :bail)
  "Closed set of typed event dispatch modes.

:WATERFALL is retained as a Cordis-compatible alias for :CASCADE; both use
next-continuation middleware semantics.")

(defun event-dispatch-mode-p (mode)
  "Return true when MODE is a supported kernel event dispatch mode."
  (not (null (member mode +event-dispatch-modes+ :test #'eq))))

(defparameter *event-value-unset* (gensym "EVENT-VALUE-UNSET")
  "Sentinel distinguishing an omitted :VALUE from an explicit NIL.")

(defclass runtime-event ()
  ((type :initarg :type
         :reader runtime-event-type)
   (data :initarg :data
         :initform nil
         :reader %runtime-event-data)
   (source :initarg :source
           :initform nil
           :reader runtime-event-source)
   (kernel :initarg :kernel
           :initform nil
           :reader runtime-event-kernel))
  (:documentation "A typed runtime event carrying a keyword/symbol type and property-list payload."))

(defun make-runtime-event (type &key data source kernel)
  "Create a validated RUNTIME-EVENT of TYPE with DATA plist."
  (unless (and type (symbolp type))
    (error 'invalid-event
           :reason (format nil "Event type must be a non-nil symbol, got ~S." type)))
  (unless (or (null data) (and (listp data) (evenp (length data))))
    (error 'invalid-event
           :reason (format nil "Event data must be NIL or an even-length property list, got ~S."
                           data)))
  (make-instance 'runtime-event
                 :type type
                 :data (copy-list data)
                 :source source
                 :kernel kernel))

(defun runtime-event-data (event)
  "Return a fresh copy of EVENT's payload plist."
  (check-type event runtime-event)
  (copy-list (%runtime-event-data event)))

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
   (diagnostics-context :initarg :diagnostics-context
                        :initform nil
                        :reader %event-context-diagnostics-context))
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
   (next-sequence :initform 0
                  :accessor %event-bus-next-sequence))
  (:documentation "Typed event listener bus dispatching against an EVENT-CONTRACT-REGISTRY."))

(defun make-event-bus (&key contract-registry)
  "Create an EVENT-BUS backed by CONTRACT-REGISTRY.

When CONTRACT-REGISTRY is omitted a child registry inheriting the default host
contract catalog is created."
  (let ((registry (or contract-registry
                      (make-event-contract-registry
                       :inherit-default-contracts t))))
    (check-type registry event-contract-registry)
    (make-instance 'event-bus :contract-registry registry)))

(defun %remove-event-listener (registry listener)
  (unless (%event-listener-disposed-p listener)
    (setf (%event-listener-disposed-p listener) t)
    (setf (%event-bus-listeners registry)
          (remove listener (%event-bus-listeners registry) :test #'eq))
    t))

(defun event-bus-register (registry type handler &key (priority 0) once-p
                                                          scope owner)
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
    (when scope
      (check-type scope scope)
      (%require-live-scope scope 'event-bus-register))
    (let* ((listener (make-instance 'event-listener
                                    :type type
                                    :handler normalized
                                    :priority priority
                                    :once-p once-p
                                    :scope scope
                                    :owner owner
                                    :sequence (incf (%event-bus-next-sequence registry))))
           (effect (make-effect
                    (lambda ()
                      (%remove-event-listener registry listener))
                    :description (format nil "event listener ~S" type)
                    :owner owner)))
      (setf (%event-listener-effect listener) effect)
      (setf (%event-bus-listeners registry)
            (append (%event-bus-listeners registry) (list listener)))
      (when scope
        (scope-add-effect scope effect))
      (own-effect-in-current-fiber effect :exclude-scope scope)
      effect)))

(defun %listener-sort-key-before-p (left right)
  (or (> (event-listener-priority left) (event-listener-priority right))
      (and (= (event-listener-priority left) (event-listener-priority right))
           (< (%event-listener-sequence left) (%event-listener-sequence right)))))

(defun event-bus-listeners (registry &key type scope)
  "Return eligible listeners for TYPE/SCOPE sorted by priority then registration order.

Listeners with no scope are always eligible. Scoped listeners are eligible only
when SCOPE is supplied and the listener scope is SCOPE or an ancestor; NIL
SCOPE selects only unscoped listeners."
  (check-type registry event-bus)
  (let ((eligible
          (remove-if-not
           (lambda (listener)
             (and (not (%event-listener-disposed-p listener))
                  (or (null type) (eq (event-listener-type listener) type))
                  (let ((listener-scope (event-listener-scope listener)))
                    (or (null listener-scope)
                        (and scope (scope-ancestor-p listener-scope scope))))))
           (%event-bus-listeners registry))))
    (sort (copy-list eligible) #'%listener-sort-key-before-p)))

(defun event-bus-listener-count (registry)
  "Return the number of live listeners in REGISTRY."
  (check-type registry event-bus)
  (count-if-not #'%event-listener-disposed-p (%event-bus-listeners registry)))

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

(defun %invoke-event-listener (listener context)
  "Invoke LISTENER with CONTEXT, recording result/error; return (values result error)."
  (let ((result nil)
        (failure nil))
    (handler-case
        (setf result (funcall (event-listener-handler listener) context))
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
       (effect-dispose effect)))))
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
                   :diagnostics-context diagnostics-context)))

(defun %dispatch-parallel (listeners context)
  (let* ((children
           (mapcar (lambda (listener)
                     (let ((child (%make-child-event-context
                                   context (event-context-value context))))
                       (list listener child
                             (spawn-thread
                              (lambda ()
                                (%invoke-event-listener listener child))
                              :name "event-dispatch"))))
                   listeners)))
    (let ((results '())
          (errors '())
          (stopped-p nil))
      (dolist (entry children)
        (let* ((listener (first entry))
               (child (second entry))
               (thread (third entry)))
          (handler-case
              (join-thread thread)
            (error (condition)
              (%record-event-error context listener condition)))
          (setf results (append results (copy-list (%event-context-results child)))
                errors (append errors (copy-list (%event-context-errors child)))
                stopped-p (or stopped-p (%event-context-stopped-p child)))))
      (setf (%event-context-results context)
            (append (%event-context-results context) results)
            (%event-context-errors context)
            (append (%event-context-errors context) errors)
            (%event-context-stopped-p context)
            stopped-p)))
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
                                   (effect-dispose effect)))))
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
- :WATERFALL is a Cordis-compatible alias for :CASCADE.
- :CASCADE invokes listeners outermost-first as (HANDLER CONTEXT NEXT). NEXT
  invokes the remaining chain and finally CONTINUATION (default: return the
  current context value); omitting NEXT short-circuits the chain. The outermost
  return value becomes the context value.
- :SERIAL invokes all listeners in order; non-NIL returns update VALUE and
  dispatch stops only on EVENT-CONTEXT-STOP or error.
- :BAIL stops on first non-NIL return, stop request, or error.
- :PARALLEL runs all eligible listeners concurrently and merges results/errors in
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
    (let* ((event-type (runtime-event-type event))
           (contract-registry
             (or (and scope (scope-event-contract-registry scope))
                 (event-bus-contract-registry registry)))
           (contract (find-event-contract contract-registry event-type))
           (listeners (event-bus-listeners registry
                                                :type event-type
                                                :scope scope))
           (initial-value (if (eq value *event-value-unset*)
                              (runtime-event-data event)
                              value))
           (context (make-instance 'event-context
                                   :event event
                                   :value initial-value
                                   :mode mode
                                   :kernel kernel
                                   :scope scope
                                   :diagnostics-context diagnostics-context)))
      (when contract
        (validate-event-contract-dispatch
         contract event-type mode (runtime-event-data event)))
      (cond
        ((eq mode :parallel)
         (%dispatch-parallel listeners context))
        ((member mode '(:waterfall :cascade) :test #'eq)
         (%dispatch-cascade listeners context effective-continuation))
        (t
         (%dispatch-sequential listeners context)))
      context)))
