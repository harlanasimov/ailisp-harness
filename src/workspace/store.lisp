(in-package #:ailh-workspace)

(defclass workspace-store ()
  ()
  (:documentation "Replaceable Workspace repository protocol. Implementations provide
WORKSPACE-STORE-GET/PUT/DELETE/LIST/EXISTS-P; the workspace service enforces
lifecycle, authorization, ownership, retention, and events over this protocol."))

(defclass memory-workspace-store (workspace-store)
  ((workspaces :initform (make-hash-table :test #'equal)
               :reader %memory-workspace-store-workspaces)
   (order :initform nil :accessor %memory-workspace-store-order)
   (lock :initform (make-lock :name "workspace-store")
         :reader %memory-workspace-store-lock))
  (:documentation "In-memory Workspace repository used by default and in tests."))

(defgeneric workspace-store-get (store workspace-id)
  (:documentation "Return the Workspace with WORKSPACE-ID from STORE, or NIL."))
(defgeneric workspace-store-put (store workspace)
  (:documentation "Store WORKSPACE in STORE and return WORKSPACE."))
(defgeneric workspace-store-delete (store workspace-id)
  (:documentation "Remove WORKSPACE-ID from STORE and return true when removed."))
(defgeneric workspace-store-list (store)
  (:documentation "Return all Workspaces in STORE in stable creation order."))
(defgeneric workspace-store-exists-p (store workspace-id)
  (:documentation "Return true when WORKSPACE-ID exists in STORE."))

(defmethod workspace-store-get ((store memory-workspace-store) workspace-id)
  (with-lock ((%memory-workspace-store-lock store))
    (multiple-value-bind (workspace present-p)
        (gethash workspace-id (%memory-workspace-store-workspaces store))
      (when present-p
        (%copy-workspace workspace)))))

(defmethod workspace-store-put ((store memory-workspace-store) workspace)
  (check-type workspace workspace)
  (with-lock ((%memory-workspace-store-lock store))
    (let* ((table (%memory-workspace-store-workspaces store))
           (id (workspace-id workspace)))
      (multiple-value-bind (existing present-p) (gethash id table)
        (declare (ignore existing))
        (unless present-p
          (setf (%memory-workspace-store-order store)
                (append (%memory-workspace-store-order store) (list id)))))
      (setf (gethash id table) (%copy-workspace workspace))
      (%copy-workspace workspace))))

(defmethod workspace-store-delete ((store memory-workspace-store) workspace-id)
  (with-lock ((%memory-workspace-store-lock store))
    (let ((table (%memory-workspace-store-workspaces store)))
      (multiple-value-bind (existing present-p) (gethash workspace-id table)
        (declare (ignore existing))
        (when present-p
          (remhash workspace-id table)
          (setf (%memory-workspace-store-order store)
                (remove workspace-id (%memory-workspace-store-order store)
                        :test #'string=)))
        present-p))))

(defmethod workspace-store-list ((store memory-workspace-store))
  (with-lock ((%memory-workspace-store-lock store))
    (let ((table (%memory-workspace-store-workspaces store)))
      (loop for id in (%memory-workspace-store-order store)
            for workspace = (gethash id table)
            when workspace collect (%copy-workspace workspace)))))

(defmethod workspace-store-exists-p ((store memory-workspace-store) workspace-id)
  (with-lock ((%memory-workspace-store-lock store))
    (not (null (nth-value 1 (gethash workspace-id
                                     (%memory-workspace-store-workspaces store)))))))

(defun make-memory-workspace-store ()
  "Create an empty in-memory Workspace store."
  (make-instance 'memory-workspace-store))

(defun make-workspace-store (&key (store nil store-supplied-p))
  "Create a replaceable Workspace store; defaults to an in-memory repository."
  (if store-supplied-p
      (progn
        (unless (typep store 'workspace-store)
          (error 'invalid-workspace
                 :reason (format nil "Workspace store must be a WORKSPACE-STORE, got ~S."
                                 store)))
        store)
      (make-memory-workspace-store)))
