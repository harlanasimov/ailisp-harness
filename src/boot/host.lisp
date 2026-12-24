(in-package #:ailh-boot)

(defclass bootstrap-host ()
  ((context :initarg :context :reader bootstrap-host-context)
   (kernel :initarg :kernel :reader bootstrap-host-kernel)
   (catalog :initarg :catalog :accessor bootstrap-host-catalog)
   (core-catalog :initarg :core-catalog :initform nil
                 :reader bootstrap-host-core-catalog)
   (profile :initarg :profile :initform nil :reader bootstrap-host-profile)
   (effective-profile :initarg :effective-profile :initform nil
                      :reader bootstrap-host-effective-profile)
   (profile-plugin-tree :initarg :profile-plugin-tree :initform nil
                        :reader bootstrap-host-profile-plugin-tree)
   (deprecations :initarg :deprecations :initform nil
                 :reader %bootstrap-host-stored-deprecations)
   (profile-path :initarg :profile-path :initform nil
                 :reader bootstrap-host-profile-path)
   (composition :initarg :composition :initform nil
                :reader bootstrap-host-composition)
   (plugin-directories :initarg :plugin-directories :initform '()
                       :accessor bootstrap-host-plugin-directories)
   (loaded-plugin-ids :initform '()
                      :accessor %bootstrap-host-loaded-plugin-ids)
   (state :initform :created :accessor bootstrap-host-state)
   (mode :initform nil :accessor bootstrap-host-mode)
   (mode-history :initform '() :accessor %bootstrap-host-mode-history)
   (mode-services :initform nil :accessor %bootstrap-host-mode-services)
   (mode-requirements :initform (make-hash-table :test #'eq)
                      :reader %bootstrap-host-mode-requirements)
   (mode-launchers :initform (make-hash-table :test #'eq)
                   :reader %bootstrap-host-mode-launchers)
   (host-services :initform '() :accessor %bootstrap-host-host-services)
   (trusted-plugins :initarg :trusted-plugins :initform '()
                    :reader %bootstrap-host-trusted-plugins)
   (failure-diagnostics :initform nil :accessor %bootstrap-host-failure-diagnostics)
   (lock :initform (make-lock :name "bootstrap-host")
         :reader %bootstrap-host-lock))
  (:documentation "Capability-free bootstrap host owning a context, kernel, plugin catalog, plugin tree lifecycle, and host-mode launchers.

Capability-specific runtime, session, control, and protocol objects are
attached by outer host layers; this class only creates the kernel/context/
catalog, resolves profiles/bundles/patches, boots/shuts down plugins in
dependency order, and launches registered host modes."))

(defun %bootstrap-service-contract-version-compatible-p (available required)
  (and (stringp available)
       (stringp required)
       (%valid-dotted-version-p available)
       (%valid-dotted-version-p required)
       (let* ((available-dot (position #\. available))
              (required-dot (position #\. required))
              (available-major (parse-integer
                                (if available-dot
                                    (subseq available 0 available-dot)
                                    available)))
              (required-major (parse-integer
                               (if required-dot
                                   (subseq required 0 required-dot)
                                   required))))
         (and (= available-major required-major)
              (>= (compare-versions available required) 0)))))
