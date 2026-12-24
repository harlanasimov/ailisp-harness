(in-package #:ailh-kernel)

(defclass plugin-info ()
  ((id :initarg :id
       :reader plugin-info-id)
   (name :initarg :name
         :reader plugin-info-name)
   (version :initarg :version
            :reader plugin-info-version)
   (status :initarg :status
           :reader plugin-info-status)
   (dependencies :initarg :dependencies
                 :reader plugin-info-dependencies)
   (optional-dependencies :initarg :optional-dependencies
                          :reader plugin-info-optional-dependencies)
   (version-requirements :initarg :version-requirements
                         :reader plugin-info-version-requirements)
   (required-service-injections :initarg :required-service-injections
                                :reader plugin-info-required-service-injections)
   (optional-service-injections :initarg :optional-service-injections
                                :reader plugin-info-optional-service-injections)
   (waiting-reasons :initarg :waiting-reasons
                    :initform nil
                    :reader plugin-info-waiting-reasons)
   (degraded-reasons :initarg :degraded-reasons
                     :initform nil
                     :reader plugin-info-degraded-reasons)
   (service-providers :initarg :service-providers
                      :initform nil
                      :reader plugin-info-service-providers)
   (config :initarg :config
           :reader plugin-info-config)
   (class-name :initarg :class-name
               :reader plugin-info-class-name))
  (:documentation "Detached snapshot describing one plugin's metadata and state.

WAITING-REASONS and DEGRADED-REASONS are structured plists describing
unavailable required dependencies/services and optional services. SERVICE-PROVIDERS
contains per-injection provider diagnostics. They are populated when a kernel
is supplied to MAKE-PLUGIN-INFO."))

(defun make-plugin-info (plugin &optional kernel)
  "Return a detached PLUGIN-INFO snapshot of PLUGIN.

When KERNEL is supplied, include current waiting/degraded reasons and provider
diagnostics derived from KERNEL's service registry and registered plugins."
  (check-type plugin plugin)
  (check-type kernel (or null kernel))
  (make-instance 'plugin-info
                 :id (plugin-id plugin)
                 :name (plugin-name plugin)
                 :version (plugin-version plugin)
                 :status (plugin-status plugin)
                 :dependencies (copy-list (plugin-depends-on plugin))
                 :optional-dependencies (copy-list (plugin-optional-dependencies plugin))
                 :version-requirements (mapcar #'copy-list
                                               (plugin-version-requirements plugin))
                 :required-service-injections
                 (copy-tree (plugin-required-service-injections plugin))
                 :optional-service-injections
                 (copy-tree (plugin-optional-service-injections plugin))
                 :waiting-reasons (and kernel
                                       (%plugin-waiting-reasons kernel plugin))
                 :degraded-reasons (and kernel
                                        (%plugin-degraded-reasons kernel plugin))
                 :service-providers (and kernel
                                         (%plugin-service-provider-diagnostics
                                          kernel plugin))
                 :config (plugin-config plugin)
                 :class-name (class-name (class-of plugin))))

(defclass kernel-snapshot ()
  ((state :initarg :state
          :reader kernel-snapshot-state)
   (plugins :initarg :plugins
            :reader kernel-snapshot-plugins)
   (start-order :initarg :start-order
                :reader kernel-snapshot-start-order)
   (context-keys :initarg :context-keys
                 :reader kernel-snapshot-context-keys))
  (:documentation "Read-only snapshot of a kernel's state and plugins."))

(defun make-kernel-snapshot (kernel)
  "Return a detached KERNEL-SNAPSHOT of KERNEL.

The snapshot holds copied metadata, plugin infos in registration order,
started plugin ids in start order, and sorted context keys."
  (check-type kernel kernel)
  (make-instance 'kernel-snapshot
                 :state (kernel-state kernel)
                 :plugins (mapcar (lambda (plugin)
                                    (make-plugin-info plugin kernel))
                                  (%kernel-plugins kernel))
                 :start-order (mapcar #'plugin-id (%kernel-start-order kernel))
                 :context-keys (sort (copy-list (context-keys (kernel-context kernel)))
                                     #'string<
                                     :key #'symbol-name)))

(defun describe-plugin (plugin &optional (stream *standard-output*))
  "Write a human-readable description of PLUGIN to STREAM and return PLUGIN."
  (check-type plugin plugin)
  (format stream
          "Plugin ~S~%  name: ~A~%  version: ~A~%  class: ~S~%  status: ~S~%  dependencies: ~{~S~^, ~}~%  optional dependencies: ~{~S~^, ~}~%  version requirements: ~S~%  required service injections: ~S~%  optional service injections: ~S~%  config: ~S~%"
          (plugin-id plugin)
          (plugin-name plugin)
          (plugin-version plugin)
          (class-name (class-of plugin))
          (plugin-status plugin)
          (plugin-depends-on plugin)
          (plugin-optional-dependencies plugin)
          (plugin-version-requirements plugin)
          (plugin-required-service-injections plugin)
          (plugin-optional-service-injections plugin)
          (plugin-config plugin))
  plugin)

(defun describe-kernel (kernel &optional (stream *standard-output*))
  "Write a human-readable description of KERNEL to STREAM and return KERNEL."
  (check-type kernel kernel)
  (let ((snapshot (make-kernel-snapshot kernel)))
    (format stream
            "Kernel~%  state: ~S~%  context keys: ~{~S~^, ~}~%  start order: ~{~S~^, ~}~%  plugins:~%"
            (kernel-snapshot-state snapshot)
            (kernel-snapshot-context-keys snapshot)
            (kernel-snapshot-start-order snapshot))
    (dolist (info (kernel-snapshot-plugins snapshot))
      (format stream
              "    ~S [~A] version=~A status=~S dependencies=~{~S~^, ~} optional=~{~S~^, ~}~%"
              (plugin-info-id info)
              (plugin-info-name info)
              (plugin-info-version info)
              (plugin-info-status info)
              (plugin-info-dependencies info)
              (plugin-info-optional-dependencies info))
      (when (plugin-info-waiting-reasons info)
        (format stream "      waiting reasons: ~S~%"
                (plugin-info-waiting-reasons info)))
      (when (plugin-info-degraded-reasons info)
        (format stream "      degraded reasons: ~S~%"
                (plugin-info-degraded-reasons info))))
    kernel))
