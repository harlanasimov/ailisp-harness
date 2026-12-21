(in-package #:lisp-harness.tools)

(defclass <tool-registry> ()
  ((definitions :initform (make-hash-table :test #'eq)
                :reader %tool-registry-definitions)
   (order :initform '()
          :accessor %tool-registry-order))
  (:documentation "Registry of <TOOL-DEFINITION> metadata keyed by tool id.

The registry is descriptive only; it does not execute tools."))

(defun make-tool-registry (&key definitions)
  "Create a tool registry and register DEFINITIONS in order."
  (check-type definitions list)
  (let ((registry (make-instance '<tool-registry>)))
    (dolist (definition definitions registry)
      (tool-registry-register registry definition))))

(defun tool-registry-register (registry definition)
  "Register DEFINITION in REGISTRY and return DEFINITION.

Signals DUPLICATE-TOOL when the definition id is already registered."
  (check-type registry <tool-registry>)
  (check-type definition <tool-definition>)
  (let ((id (tool-definition-id definition)))
    (when (nth-value 1 (gethash id (%tool-registry-definitions registry)))
      (error 'duplicate-tool :tool-id id))
    (setf (gethash id (%tool-registry-definitions registry)) definition)
    (setf (%tool-registry-order registry)
          (append (%tool-registry-order registry) (list definition)))
    definition))

(defun tool-registry-find (registry tool-id)
  "Return the definition for TOOL-ID in REGISTRY, or NIL."
  (check-type registry <tool-registry>)
  (gethash tool-id (%tool-registry-definitions registry)))

(defun tool-registry-remove (registry tool-id)
  "Remove TOOL-ID from REGISTRY.

Return true when a definition was removed, NIL otherwise."
  (check-type registry <tool-registry>)
  (let ((definition (tool-registry-find registry tool-id)))
    (when definition
      (remhash tool-id (%tool-registry-definitions registry))
      (setf (%tool-registry-order registry)
            (remove definition (%tool-registry-order registry) :test #'eq))
      t)))

(defun tool-registry-definitions (registry)
  "Return REGISTRY's definitions in registration order."
  (check-type registry <tool-registry>)
  (copy-list (%tool-registry-order registry)))

(defun tool-registry-ids (registry)
  "Return REGISTRY's tool ids in registration order."
  (mapcar #'tool-definition-id (tool-registry-definitions registry)))
