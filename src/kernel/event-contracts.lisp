(in-package #:ailh-kernel)

(defclass event-registry ()
  ((listeners :initform '()
              :accessor %event-registry-listeners)
   (contracts :initform (make-hash-table :test #'eq)
              :reader %event-registry-contracts)
   (contract-parent :initarg :contract-parent
                    :initform nil
                    :reader %event-registry-contract-parent)
   (next-sequence :initform 0
                  :accessor %event-registry-next-sequence))
  (:documentation "Registry of typed event listeners and event contracts; instances are owned by a kernel or caller."))

(defclass event-contract ()
  ()
  (:documentation "Protocol mixin for event descriptors stored in a kernel EVENT-REGISTRY.

Foundation event descriptors subclass this mixin and implement
EVENT-CONTRACT-TYPE and VALIDATE-EVENT-CONTRACT-DISPATCH so kernel dispatch can
enforce descriptor mode and payload contracts without depending on the
foundation event registry package."))

(defgeneric event-contract-type (contract)
  (:documentation "Return the non-nil symbol event type described by CONTRACT."))

(defgeneric validate-event-contract-dispatch (contract type mode payload)
  (:documentation "Validate a dispatch of TYPE in MODE with PAYLOAD against CONTRACT.

Implementations signal a structured error before listeners run when the mode or
payload violates the descriptor contract.")
  (:method ((contract event-contract) type mode payload)
    (declare (ignore contract type mode payload))
    nil))

(defvar *default-event-contract-registry* (make-instance 'event-registry)
  "Process-wide fallback contract registry inherited by kernel event registries.")

(defun default-event-contract-registry ()
  "Return the default process-wide event contract registry."
  *default-event-contract-registry*)

(defun make-event-registry (&key (inherit-default-contracts t))
  "Create an empty EVENT-REGISTRY.

When INHERIT-DEFAULT-CONTRACTS is true (the default), contract lookup falls
back to the process-wide default event contract registry populated by loaded
modules. Pass NIL for a standalone registry that only sees locally registered
contracts (for example an isolated foundation descriptor registry)."
  (make-instance 'event-registry
                 :contract-parent (and inherit-default-contracts
                                       *default-event-contract-registry*)))

(defun %event-registry-contract-entry (registry type &key local)
  (loop for current = registry then (%event-registry-contract-parent current)
        while current
        do (let ((entry (gethash type (%event-registry-contracts current))))
             (when entry
               (return-from %event-registry-contract-entry entry)))
           (when local
             (return nil))
        finally (return nil)))

(defun event-registry-find-contract (registry type)
  "Return the EVENT-CONTRACT for TYPE from REGISTRY or its contract parent, or NIL."
  (check-type registry event-registry)
  (unless (and type (symbolp type))
    (error 'invalid-event
           :reason (format nil "Event contract type must be a non-nil symbol, got ~S."
                           type)))
  (let ((entry (%event-registry-contract-entry registry type)))
    (and entry (getf entry :descriptor))))

(defun event-registry-register-contract (registry contract &key replace scope owner)
  "Register CONTRACT in REGISTRY and return CONTRACT.

CONTRACT must be an EVENT-CONTRACT. When SCOPE is supplied the reversible
descriptor effect is attached to that scope; when an effect fiber is active the
descriptor is also owned by the active fiber, so plugin stop/disposal removes
the contract from lookup automatically. Existing entries require REPLACE."
  (check-type registry event-registry)
  (unless (typep contract 'event-contract)
    (error 'invalid-event
           :reason (format nil "Event descriptor must be an EVENT-CONTRACT, got ~S."
                           contract)))
  (let* ((type (event-contract-type contract)))
    (unless (and type (symbolp type))
      (error 'invalid-event
             :reason (format nil "Event contract type must be a non-nil symbol, got ~S."
                             type)))
    (when scope
      (check-type scope scope)
      (%require-live-scope scope 'event-registry-register-contract))
    (let* ((table (%event-registry-contracts registry))
           (existing (gethash type table)))
      (when (and existing (not replace))
        (error 'invalid-event
               :reason (format nil "Event contract ~S is already registered." type)))
      (when existing
        (let ((old-effect (getf existing :effect)))
          (when old-effect
            (effect-dispose old-effect))))
      (let* ((entry (list :descriptor contract
                          :type type
                          :scope scope
                          :owner owner
                          :effect nil))
             (effect (make-effect
                      (lambda ()
                        (when (eq (gethash type table) entry)
                          (remhash type table)))
                      :description (format nil "event contract ~S" type)
                      :owner owner)))
        (setf (getf entry :effect) effect)
        (setf (gethash type table) entry)
        (when scope
          (scope-add-effect scope effect))
        (own-effect-in-current-fiber effect :exclude-scope scope)
        contract))))

(defun event-registry-contract-types (registry &key (include-inherited t))
  "Return sorted event contract type symbols visible from REGISTRY.

When INCLUDE-INHERITED is true (the default), contract-parent types are
included; otherwise only local registrations are returned."
  (check-type registry event-registry)
  (let ((types '()))
    (loop for current = registry then (%event-registry-contract-parent current)
          while current
          do (maphash (lambda (type entry)
                        (declare (ignore entry))
                        (pushnew type types :test #'eq))
                      (%event-registry-contracts current))
             (unless include-inherited
               (return)))
    (sort types #'string< :key #'symbol-name)))
