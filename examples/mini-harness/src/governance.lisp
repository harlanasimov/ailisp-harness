(in-package #:mini-harness)

(defconstant +protected-demo-id+ :mini-harness/protected-demo
  "External demo plugin id used for the protected-service governance demo.")

(defconstant +protected-service-id+ :approval-service
  "Protected service contract provided by the external demo plugin.")

(defclass mini-harness-approval-service ()
  ()
  (:documentation "Value published as the protected :APPROVAL-SERVICE demo value."))

(defclass mini-harness-protected-plugin (plugin)
  ((service :initarg :service
            :initform nil
            :accessor mini-harness-protected-plugin-service))
  (:documentation "External demo plugin providing a protected service contract.

Activation requires manifest :PERMISSIONS :APPROVAL and profile
:GOVERNANCE (:TRUSTED-PLUGINS (:MINI-HARNESS/PROTECTED-DEMO)); otherwise
composition/activation fails closed."))

(defun make-mini-harness-protected-plugin (&key (id +protected-demo-id+)
                                                 (version "1.0.0"))
  "Create the external protected-service demo plugin instance."
  (make-instance 'mini-harness-protected-plugin
                 :id id
                 :name "Mini-harness protected demo plugin"
                 :version version
                 :kernel-min-version "0.3.1"
                 :provided-services
                 (list (list :id +protected-service-id+ :version "1.0"))
                 :capabilities '(:protected-demo)
                 :permissions '(:approval)))

(defun %mini-harness-protected-descriptor ()
  (make-plugin-descriptor
   :id +protected-demo-id+
   :system "mini-harness"
   :factory "MINI-HARNESS:MAKE-MINI-HARNESS-PROTECTED-PLUGIN"
   :description "External demo plugin providing the protected :approval-service contract."
   :version "1.0.0"
   :kernel-compatibility '(:min-version "0.3.1")
   :manifest-version 2
   :dependencies '(:required nil :optional nil)
   :provides (list :services
                   (list (list :id +protected-service-id+ :version "1.0"))
                   :events nil)
   :consumes '(:services nil :events nil)
   :capabilities '(:protected-demo)
   :permissions '(:approval)))

(defmethod plugin-initialize ((plugin mini-harness-protected-plugin) context)
  (declare (ignore context))
  (setf (mini-harness-protected-plugin-service plugin)
        (make-instance 'mini-harness-approval-service))
  plugin)

(defmethod plugin-activate ((plugin mini-harness-protected-plugin) context)
  (let ((service (or (mini-harness-protected-plugin-service plugin)
                     (progn
                       (plugin-initialize plugin context)
                       (mini-harness-protected-plugin-service plugin)))))
    (plugin-provide-service +protected-service-id+
                            :value service
                            :scope :singleton
                            :contract-version "1.0")
    plugin))

(defmethod plugin-stop ((plugin mini-harness-protected-plugin) context)
  (declare (ignore context))
  (setf (mini-harness-protected-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin mini-harness-protected-plugin) context)
  (let ((service (mini-harness-protected-plugin-service plugin)))
    (if (and service
             (eq (context-resolve-service context +protected-service-id+)
                 service))
        :healthy
        :degraded)))

(defun %attempt-mini-harness-protected (&key trusted-p)
  (let* ((catalog (make-plugin-catalog
                   :descriptors (list (%mini-harness-protected-descriptor))))
         (manager (make-composition-manager :catalog catalog))
         (profile (make-profile
                   :id (if trusted-p
                           :mini-harness-protected-trusted
                           :mini-harness-protected-untrusted)
                   :version "1.0.0"
                   :description "Protected-service governance demo profile."
                   :bundles '()
                   :plugins
                   (list
                    (list :id :protected-row
                          :plugin +protected-demo-id+
                          :service-binding
                          (list :service +protected-service-id+
                                :contract-version "1.0"
                                :required t)))
                   :governance (when trusted-p
                                 (list :trusted-plugins
                                       (list +protected-demo-id+)))))
         (host nil))
    (handler-case
        (let* ((composition (resolve-composition manager profile))
               (created-host (make-bootstrap-host
                              :catalog catalog
                              :composition-manager manager
                              :active-composition composition)))
          (setf host created-host)
          (activate-composition manager composition :host host :start t)
          (let ((service (context-resolve-service
                          (bootstrap-host-context host)
                          +protected-service-id+)))
            (list :ok t
                  :host host
                  :service service
                  :plugin-state
                  (plugin-state
                   (find +protected-demo-id+
                         (kernel-plugins (bootstrap-host-kernel host))
                         :key #'plugin-id)))))
      (invalid-bootstrap-profile (condition)
        (list :ok nil :host host :fail-closed-kind :composition-validation
              :condition-type (type-of condition)
              :reason (bootstrap-error-reason condition)))
      (bootstrap-protected-service-error (condition)
        (list :ok nil :host host :fail-closed-kind :activation
              :condition-type (type-of condition)
              :reason (bootstrap-error-reason condition)))
      (error (condition)
        (list :ok nil :host host :fail-closed-kind :error
              :condition-type (type-of condition)
              :reason (princ-to-string condition))))))

(defun mini-harness-protected-service-demo ()
  "Demonstrate protected-service fail-closed and trusted-plugin authorization.

Returns a summary plist for the untrusted fail-closed and trusted success
paths."
  (let ((untrusted (%attempt-mini-harness-protected :trusted-p nil))
        (trusted (%attempt-mini-harness-protected :trusted-p t))
        (trusted-summary nil))
    (when (getf untrusted :ok)
      (error 'mini-harness-error
             :reason "Untrusted external protected service plugin must fail closed."))
    (unless (typep (getf trusted :service) 'mini-harness-approval-service)
      (error 'mini-harness-error
             :reason (format nil "Trusted protected plugin activation failed: ~S"
                             trusted)))
    (format t "protected service governance:~%")
    (format t "  untrusted external plugin: FAIL-CLOSED (~S, ~S)~%"
            (getf untrusted :fail-closed-kind)
            (getf untrusted :condition-type))
    (format t "  trusted-p: ~S, reason: ~A~%"
            nil (getf untrusted :reason))
    (when (getf untrusted :host)
      (bootstrap-shutdown (getf untrusted :host)))
    (unwind-protect
         (progn
           (format t "  trusted external plugin: AUTHORIZED (~S)~%"
                   (getf trusted :plugin-state))
           (format t "  protected service: ~S (~S)~%"
                   +protected-service-id+
                   (type-of (getf trusted :service)))
           (setf trusted-summary
                 (list :trusted-plugin-id +protected-demo-id+
                       :service-id +protected-service-id+
                       :service-type (type-of (getf trusted :service))
                       :plugin-state (getf trusted :plugin-state))))
      (bootstrap-shutdown (getf trusted :host)))
    (list :untrusted-fail-closed-p t
          :untrusted-fail-closed-kind (getf untrusted :fail-closed-kind)
          :untrusted-condition-type (getf untrusted :condition-type)
          :trusted trusted-summary)))
