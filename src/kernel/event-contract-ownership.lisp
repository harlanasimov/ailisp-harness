(in-package #:ailh-kernel)

(defun register-event-contract (registry contract &key replace scope owner)
  "Register CONTRACT in REGISTRY and return CONTRACT.

CONTRACT must be an EVENT-CONTRACT. When SCOPE is supplied the reversible
descriptor cleanup resource is attached to that scope; when a resource owner is active the
descriptor is also owned by the active fiber, so plugin stop/disposal removes
the contract from lookup automatically. Existing entries require REPLACE."
  (check-type registry event-contract-registry)
  (unless (typep contract 'event-contract)
    (error 'invalid-event
           :reason (format nil "Event contract must be an EVENT-CONTRACT, got ~S."
                           contract)))
  (let* ((type (event-contract-type contract)))
    (unless (and type (symbolp type))
      (error 'invalid-event
             :reason (format nil "Event contract type must be a non-nil symbol, got ~S."
                             type)))
    (when scope
      (check-type scope scope)
      (%require-live-scope scope 'register-event-contract))
    (let* ((table (%event-contract-registry-contracts registry))
           (existing (gethash type table)))
      (when (and existing (not replace))
        (error 'invalid-event
               :reason (format nil "Event contract ~S is already registered in ~S."
                               type registry)))
      (when existing
        (let ((old-effect (getf existing :effect)))
          (when old-effect
            (scope-resource-dispose old-effect))))
      (let* ((entry (list :descriptor contract
                          :type type
                          :scope scope
                          :owner owner
                          :effect nil))
             (effect (make-scope-resource
                      (lambda ()
                        (when (eq (gethash type table) entry)
                          (remhash type table)))
                      :description (format nil "event contract ~S" type)
                      :owner owner)))
        (setf (getf entry :effect) effect)
        (setf (gethash type table) entry)
        (when scope
          (scope-add-resource scope effect))
        (own-resource-in-current-owner effect :exclude-scope scope)
        contract))))
