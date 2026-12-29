(in-package #:ailh-memory)

(defclass memory-provider ()
  ()
  (:documentation "RFC-0013 replaceable memory provider lifecycle protocol."))

(defgeneric initialize-memory-provider (provider &key config)
  (:documentation "Initialize PROVIDER with optional safe CONFIG."))
(defgeneric start-memory-provider (provider)
  (:documentation "Start PROVIDER and return it."))
(defgeneric stop-memory-provider (provider)
  (:documentation "Stop PROVIDER without deleting persisted memory data."))
(defgeneric dispose-memory-provider (provider)
  (:documentation "Dispose resources owned by PROVIDER."))

(defmethod initialize-memory-provider ((provider memory-provider) &key config)
  (declare (ignore config))
  provider)

(defmethod start-memory-provider ((provider memory-provider))
  provider)

(defmethod stop-memory-provider ((provider memory-provider))
  provider)

(defmethod dispose-memory-provider ((provider memory-provider))
  provider)

(defmethod initialize-memory-provider ((service memory-service) &key config)
  (declare (ignore config))
  (%advance-memory-provider-activation service :initialized)
  service)

(defmethod start-memory-provider ((service memory-service))
  (%advance-memory-provider-activation service :started)
  service)

(defmethod stop-memory-provider ((service memory-service))
  (%advance-memory-provider-activation service :stopped)
  service)

(defmethod dispose-memory-provider ((service memory-service))
  (let ((vector-store (memory-service-vector-store service)))
    (when vector-store
      (dispose-vector-store vector-store)))
  (%advance-memory-provider-activation service :disposed)
  service)

(defun %advance-memory-provider-activation (service state)
  (let ((payload (list :service :memory-service
                       :state state
                       :store-count
                       (memory-store-count (memory-service-store service)))))
    (%emit-memory-event service :memory/provider-state payload nil))
  t)
