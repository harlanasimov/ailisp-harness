(in-package #:ailh-kernel)

;;; Minimal kernel configuration protocol

(defgeneric kernel-configuration-p (configuration)
  (:documentation
   "Return true when CONFIGURATION implements the minimal kernel configuration protocol."))

(defmethod kernel-configuration-p ((configuration t))
  (declare (ignore configuration))
  nil)

(defmethod kernel-configuration-p ((configuration null))
  (declare (ignore configuration))
  t)

(defgeneric kernel-configuration-dump (configuration)
  (:documentation
   "Return a printable configuration view with :LAYERS, :EFFECTIVE, and :SCHEMA keys.

Each layer entry is a plist containing at least :NAME, :PRIORITY, and :VALUES.
Implementations own schema, layer, and effective-value resolution; the kernel
only consumes this opaque view for startup diagnostics and control inspection."))

(defmethod kernel-configuration-dump ((configuration null))
  (declare (ignore configuration))
  (list :layers nil :effective nil :schema nil))
