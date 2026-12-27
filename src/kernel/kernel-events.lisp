(in-package #:ailh-kernel)

(defun kernel-listen-event (kernel type handler &key (priority 0) once-p scope owner filter)
  "Register HANDLER for typed event TYPE on KERNEL and return an EFFECT.

When SCOPE is supplied the listener is scoped to SCOPE and disposed with it;
otherwise the listener is global to the kernel until its effect is disposed."
  (check-type kernel kernel)
  (event-bus-register (kernel-event-bus kernel)
                           type handler
                           :priority priority
                           :once-p once-p
                           :scope scope
                           :owner owner
                           :filter filter))

(defun kernel-event-listeners (kernel &key type scope)
  "Return KERNEL's eligible event listeners for TYPE and SCOPE."
  (check-type kernel kernel)
  (event-bus-listeners (kernel-event-bus kernel) :type type :scope scope))

(defun kernel-dispatch-event (kernel event-or-type &key data (mode :emit)
                                                   continuation scope
                                                   (value *event-value-unset*)
                                                   source event-id version
                                                   correlation-id causation-id
                                                   timestamp)
  "Dispatch a typed event on KERNEL and return the EVENT-CONTEXT.

EVENT-OR-TYPE may be a RUNTIME-EVENT or a non-nil symbol type; DATA is the
payload for symbol types. MODE selects
:emit/:cascade/:parallel/:serial/:bail. CONTINUATION is the terminal
zero-argument function for :cascade chains. SCOPE controls scoped
listener eligibility and diagnostics use KERNEL's context."
  (check-type kernel kernel)
  (let* ((event (if (typep event-or-type 'runtime-event)
                    event-or-type
                    (apply #'make-runtime-event event-or-type
                           :data data
                           :source (or source
                                       *current-plugin-id*
                                       :kernel)
                           :kernel kernel
                           (append
                            (when event-id (list :id event-id))
                            (when version (list :version version))
                            (when correlation-id
                              (list :correlation-id correlation-id))
                            (when causation-id
                              (list :causation-id causation-id))
                            (when timestamp (list :timestamp timestamp)))))))
    (dispatch-event (kernel-event-bus kernel)
                    event
                    :mode mode
                    :scope scope
                    :value value
                    :continuation continuation
                    :kernel kernel
                    :diagnostics-context (kernel-context kernel))))

(defun kernel-emit-event (kernel type &key data scope source event-id version
                                         correlation-id causation-id timestamp)
  "Emit a typed event using :EMIT mode."
  (kernel-dispatch-event kernel type
                         :data data :mode :emit :scope scope
                         :source source :event-id event-id :version version
                         :correlation-id correlation-id
                         :causation-id causation-id
                         :timestamp timestamp))

(defun kernel-publish-event (kernel type &key data scope source event-id version
                                         correlation-id causation-id timestamp
                                         (mode :emit))
  "Publish a typed event on KERNEL with explicit metadata."
  (kernel-dispatch-event kernel type
                         :data data :mode mode :scope scope
                         :source source :event-id event-id :version version
                         :correlation-id correlation-id
                         :causation-id causation-id
                         :timestamp timestamp))
