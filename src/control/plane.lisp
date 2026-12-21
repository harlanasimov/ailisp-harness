(in-package #:lisp-harness.control)

;;; Control plane registries

(defclass <control-plane> ()
  ((kernels :initform (make-hash-table :test #'equal)
            :reader %control-plane-kernels)
   (kernel-order :initform '()
                 :accessor %control-plane-kernel-order)
   (agents :initform (make-hash-table :test #'equal)
           :reader %control-plane-agents)
   (agent-order :initform '()
                :accessor %control-plane-agent-order)
   (stores :initform (make-hash-table :test #'equal)
           :reader %control-plane-stores)
   (store-order :initform '()
                :accessor %control-plane-store-order))
  (:documentation "Explicit registries of kernels, agents, and session stores for inspection.

Control planes hold no global state themselves; an optional default plane is
only used when command callers omit an explicit plane."))

(defun make-control-plane ()
  "Create an empty <CONTROL-PLANE>."
  (make-instance '<control-plane>))

(defvar *control-plane* nil
  "Optional default <CONTROL-PLANE> used by Emacs/SLY control commands.

Bind or set this explicitly in the Lisp image; core modules never read it.")

(defun default-control-plane ()
  "Return the installed default control plane or signal CONTROL-PLANE-MISSING."
  (or *control-plane*
      (error 'control-plane-missing)))

(defun install-control-plane (plane)
  "Install PLANE as the default control plane and return PLANE."
  (check-type plane <control-plane>)
  (setf *control-plane* plane))

(defun %ensure-control-plane (plane)
  (let ((effective (or plane (default-control-plane))))
    (check-type effective <control-plane>)
    effective))

(defun %valid-control-id-p (id)
  (or (and id (symbolp id))
      (and (stringp id) (plusp (length id)))))

(defun %validate-control-id (id)
  (unless (%valid-control-id-p id)
    (error 'invalid-control-id
           :reason (format nil "Control id must be a non-nil symbol or non-empty string, got ~S."
                           id)))
  id)

(defun %control-table (plane kind)
  (ecase kind
    (:kernel (%control-plane-kernels plane))
    (:agent (%control-plane-agents plane))
    (:session-store (%control-plane-stores plane))))

(defun %control-order (plane kind)
  (ecase kind
    (:kernel (%control-plane-kernel-order plane))
    (:agent (%control-plane-agent-order plane))
    (:session-store (%control-plane-store-order plane))))

(defun (setf %control-order) (value plane kind)
  (ecase kind
    (:kernel (setf (%control-plane-kernel-order plane) value))
    (:agent (setf (%control-plane-agent-order plane) value))
    (:session-store (setf (%control-plane-store-order plane) value)))
  value)

(defun %control-register (plane kind id object)
  (let* ((plane (%ensure-control-plane plane))
         (table (%control-table plane kind))
         (order (%control-order plane kind)))
    (%validate-control-id id)
    (when (nth-value 1 (gethash id table))
      (error 'duplicate-control-entry :kind kind :id id))
    (setf (gethash id table) object)
    (setf (%control-order plane kind) (append order (list id)))
    object))

(defun %control-find-exact (plane kind id)
  (gethash id (%control-table plane kind)))

(defun %control-remove (plane kind id)
  (let* ((plane (%ensure-control-plane plane))
         (table (%control-table plane kind)))
    (%validate-control-id id)
    (when (nth-value 1 (gethash id table))
      (remhash id table)
      (setf (%control-order plane kind)
            (remove id (%control-order plane kind) :test #'equal))
      t)))

(defun %control-ids (plane kind)
  (copy-list (%control-order (%ensure-control-plane plane) kind)))

(defun %control-id-name (id)
  (cond
    ((symbolp id) (symbol-name id))
    ((stringp id) id)
    (t nil)))

(defun %lookup-control-entry (plane kind requested-id)
  (let* ((plane (%ensure-control-plane plane))
         (table (%control-table plane kind))
         (order (%control-order plane kind)))
    (cond
      ((null requested-id)
       (if order
           (values (gethash (first order) table) (first order))
           (error 'unknown-control-entry :kind kind :id nil)))
      (t
       (multiple-value-bind (object present-p) (gethash requested-id table)
         (if present-p
             (values object requested-id)
             (let ((target-name (%control-id-name requested-id)))
               (dolist (key order
                            (error 'unknown-control-entry :kind kind :id requested-id))
                 (let ((key-name (%control-id-name key)))
                   (when (and target-name key-name (string-equal target-name key-name))
                     (return-from %lookup-control-entry
                       (values (gethash key table) key))))))))))))

;;; Kernel registry

(defun control-kernel-register (plane id kernel)
  "Register KERNEL under ID in PLANE and return KERNEL."
  (check-type kernel <kernel>)
  (%control-register plane :kernel id kernel))

(defun control-kernel-find (plane id)
  "Return the kernel registered under ID in PLANE, or NIL."
  (%control-find-exact (%ensure-control-plane plane) :kernel id))

(defun control-kernel-remove (plane id)
  "Remove kernel ID from PLANE; return true when removed."
  (%control-remove plane :kernel id))

(defun control-kernel-ids (plane)
  "Return kernel ids in registration order."
  (%control-ids plane :kernel))

;;; Agent registry

(defun control-agent-register (plane id agent)
  "Register AGENT under ID in PLANE and return AGENT."
  (check-type agent <agent>)
  (%control-register plane :agent id agent))

(defun control-agent-find (plane id)
  "Return the agent registered under ID in PLANE, or NIL."
  (%control-find-exact (%ensure-control-plane plane) :agent id))

(defun control-agent-remove (plane id)
  "Remove agent ID from PLANE; return true when removed."
  (%control-remove plane :agent id))

(defun control-agent-ids (plane)
  "Return agent ids in registration order."
  (%control-ids plane :agent))

;;; Session store registry

(defun control-store-register (plane id store)
  "Register session STORE under ID in PLANE and return STORE."
  (check-type store <session-store>)
  (%control-register plane :session-store id store))

(defun control-store-find (plane id)
  "Return the session store registered under ID in PLANE, or NIL."
  (%control-find-exact (%ensure-control-plane plane) :session-store id))

(defun control-store-remove (plane id)
  "Remove session store ID from PLANE; return true when removed."
  (%control-remove plane :session-store id))

(defun control-store-ids (plane)
  "Return session store ids in registration order."
  (%control-ids plane :session-store))
