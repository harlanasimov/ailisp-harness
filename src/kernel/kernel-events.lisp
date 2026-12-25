(in-package #:ailh-kernel)

(defun kernel-listen-event (kernel type handler &key (priority 0) once-p scope owner)
  "Register HANDLER for typed event TYPE on KERNEL and return an EFFECT.

When SCOPE is supplied the listener is scoped to SCOPE and disposed with it;
otherwise the listener is global to the kernel until its effect is disposed."
  (check-type kernel kernel)
  (event-registry-register (kernel-event-registry kernel)
                           type handler
                           :priority priority
                           :once-p once-p
                           :scope scope
                           :owner owner))

(defun kernel-event-listeners (kernel &key type scope)
  "Return KERNEL's eligible event listeners for TYPE and SCOPE."
  (check-type kernel kernel)
  (event-registry-listeners (kernel-event-registry kernel) :type type :scope scope))

(defun kernel-dispatch-event (kernel event-or-type &key data (mode :emit)
                                                   continuation scope
                                                   (value *event-value-unset*))
  "Dispatch a typed event on KERNEL and return the EVENT-CONTEXT.

EVENT-OR-TYPE may be a RUNTIME-EVENT or a non-nil symbol type; DATA is the
payload for symbol types. MODE selects
:emit/:waterfall/:cascade/:parallel/:serial/:bail. CONTINUATION is the terminal
zero-argument function for :cascade/:waterfall chains. SCOPE controls scoped
listener eligibility and diagnostics use KERNEL's context."
  (check-type kernel kernel)
  (let* ((event (if (typep event-or-type 'runtime-event)
                    event-or-type
                    (make-runtime-event event-or-type :data data :kernel kernel))))
    (dispatch-event (kernel-event-registry kernel)
                    event
                    :mode mode
                    :scope scope
                    :value value
                    :continuation continuation
                    :kernel kernel
                    :diagnostics-context (kernel-context kernel))))

(defun kernel-emit-event (kernel type &key data scope)
  "Emit a typed event using :EMIT mode."
  (kernel-dispatch-event kernel type :data data :mode :emit :scope scope))
