(in-package #:ailh-kernel)

(defclass service-handle ()
  ((kernel :initarg :kernel
           :reader %service-handle-kernel)
   (service-id :initarg :service-id
               :reader service-handle-service-id)
   (contract-version :initarg :contract-version
                     :reader service-handle-contract-version)
   (required-p :initarg :required-p
               :reader service-handle-required-p)
   (owner-plugin-id :initarg :owner-plugin-id
                    :reader service-handle-owner-plugin-id)
   (bound-p :initform nil
            :accessor %service-handle-bound-p)
   (available-p :initform nil
                :accessor %service-handle-available-p)
   (provider-id :initform nil
                :accessor %service-handle-provider-id)
   (generation :initform 0
               :accessor service-handle-generation)
   (resolution-count :initform 0
                     :accessor service-handle-resolution-count))
  (:documentation "Tracked handle for one declared plugin service injection.

A handle belongs to a plugin and a declared required or optional service
injection. It never caches the service value: provider identity, availability,
and generation are refreshed from the kernel service registry, and
SERVICE-HANDLE-RESOLVE resolves the current provider value on demand."))

(defun service-handle-p (object)
  "Return true when OBJECT is a SERVICE-HANDLE."
  (typep object 'service-handle))

(defun %service-handle-refresh (handle)
  (check-type handle service-handle)
  (let* ((kernel (%service-handle-kernel handle))
         (registry (kernel-service-registry kernel))
         (definition (service-registry-find registry
                                            (service-handle-service-id handle)))
         (available-p
           (and definition
                (%service-definition-resolvable-p registry definition)
                (service-contract-version-compatible-p
                 (service-definition-contract-version definition)
                 (service-handle-contract-version handle))))
         (provider-id
           (and available-p
                (service-definition-owner definition))))
    (unless (%service-handle-bound-p handle)
      (setf (%service-handle-bound-p handle) t
            (%service-handle-available-p handle) (not (null available-p))
            (%service-handle-provider-id handle) provider-id)
      (return-from %service-handle-refresh handle))
    (when (or (not (eq (not (null available-p))
                       (%service-handle-available-p handle)))
              (not (eq provider-id (%service-handle-provider-id handle))))
      (setf (%service-handle-available-p handle) (not (null available-p))
            (%service-handle-provider-id handle) provider-id)
      (incf (service-handle-generation handle)))
    handle))

(defun service-handle-available-p (handle)
  "Return true when HANDLE's service is registered with a compatible contract."
  (check-type handle service-handle)
  (%service-handle-refresh handle)
  (%service-handle-available-p handle))

(defun service-handle-provider-id (handle)
  "Return the plugin id of HANDLE's current compatible provider, or NIL."
  (check-type handle service-handle)
  (%service-handle-refresh handle)
  (%service-handle-provider-id handle))

(defun service-handle-resolve (handle &key context (optional nil))
  "Resolve the current value for HANDLE's service and return it.

When OPTIONAL is true and the service is unavailable or incompatible, return
NIL without signaling. Otherwise missing services signal the service registry's
normal condition. Resolution always queries the current kernel registry and
updates the handle's tracking counters."
  (check-type handle service-handle)
  (%service-handle-refresh handle)
  (if (and optional (not (%service-handle-available-p handle)))
      nil
      (progn
        (incf (service-handle-resolution-count handle))
        (service-registry-resolve
         (kernel-service-registry (%service-handle-kernel handle))
         (service-handle-service-id handle)
         :context (or context (kernel-context (%service-handle-kernel handle)))))))

(defun service-handle-report (handle)
  "Return a detached deterministic plist describing HANDLE."
  (check-type handle service-handle)
  (%service-handle-refresh handle)
  (list :service-id (service-handle-service-id handle)
        :contract-version (service-handle-contract-version handle)
        :required-p (service-handle-required-p handle)
        :owner-plugin-id (service-handle-owner-plugin-id handle)
        :available-p (%service-handle-available-p handle)
        :provider-id (%service-handle-provider-id handle)
        :generation (service-handle-generation handle)
        :resolution-count (service-handle-resolution-count handle)))

(defun %plugin-service-injection-specs (plugin)
  (append
   (loop for entry in (plugin-required-services plugin)
         collect (list :entry entry :required-p t))
   (loop for entry in (plugin-optional-services plugin)
         collect (list :entry entry :required-p nil))))

(defun %make-plugin-service-handle (kernel plugin spec)
  (let* ((entry (getf spec :entry))
         (handle (make-instance 'service-handle
                                :kernel kernel
                                :service-id (getf entry :id)
                                :contract-version
                                (%service-injection-contract-version entry)
                                :required-p (getf spec :required-p)
                                :owner-plugin-id (plugin-id plugin))))
    (%service-handle-refresh handle)
    handle))

(defun plugin-service-handles (kernel plugin-id)
  "Return the tracked SERVICE-HANDLEs for PLUGIN-ID's declared injections.

Handles are created lazily from required and optional service injection entries
and retained for the plugin registration generation."
  (check-type kernel kernel)
  (let* ((plugin (%require-plugin kernel plugin-id))
         (table (%kernel-service-handles kernel)))
    (or (gethash (plugin-id plugin) table)
        (let ((handles
                (mapcar (lambda (spec)
                          (%make-plugin-service-handle kernel plugin spec))
                        (%plugin-service-injection-specs plugin))))
          (setf (gethash (plugin-id plugin) table) handles)
          handles))))

(defun plugin-service-handle (kernel plugin-id service-id)
  "Return PLUGIN-ID's declared SERVICE-HANDLE for SERVICE-ID, or NIL."
  (check-type kernel kernel)
  (unless (and service-id (symbolp service-id))
    (error 'invalid-service-definition
           :reason (format nil "Service id must be a non-nil symbol, got ~S."
                           service-id)))
  (find service-id (plugin-service-handles kernel plugin-id)
        :key #'service-handle-service-id
        :test #'eq))

(defun current-plugin-service-handle (service-id)
  "Return the active plugin's declared SERVICE-HANDLE for SERVICE-ID, or NIL."
  (let ((kernel (or *current-kernel*
                    (error 'invalid-service-definition
                           :reason "current-plugin-service-handle requires an active kernel.")))
        (plugin-id (or *current-plugin-id*
                       (error 'invalid-service-definition
                              :reason "current-plugin-service-handle requires an active plugin."))))
    (plugin-service-handle kernel plugin-id service-id)))

(defun plugin-resolve-service (service-id &key context (optional nil))
  "Resolve SERVICE-ID for the active plugin through its declared injection handle.

Signals INVALID-SERVICE-DEFINITION when the active plugin did not declare the
service injection. When OPTIONAL is true and the declared service is
unavailable, returns NIL."
  (let ((handle (current-plugin-service-handle service-id)))
    (unless handle
      (error 'invalid-service-definition
             :reason (format nil "Plugin ~S did not declare service injection ~S."
                             *current-plugin-id* service-id)))
    (service-handle-resolve handle :context context :optional optional)))

(defmethod service-handles-registry-changed ((kernel kernel) change)
  (let ((service-id (getf change :id)))
    (when service-id
      (maphash (lambda (plugin-id handles)
                 (declare (ignore plugin-id))
                 (dolist (handle handles)
                   (when (eq (service-handle-service-id handle) service-id)
                     (%service-handle-refresh handle))))
               (%kernel-service-handles kernel))))
  nil)
