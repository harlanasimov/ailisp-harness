(in-package #:mini-harness-profile)

(defconstant +protected-demo-id+ :mini-harness-profile/protected-demo
  "External demo plugin id used for the protected-service governance demo.")

(defconstant +protected-demo-service-id+ :approval-service
  "Protected service contract provided by the external demo plugin.")

(defclass protected-approval-service ()
  ((mode :initarg :mode
         :initform :demo
         :reader protected-approval-service-mode))
  (:documentation "Value published as the protected :APPROVAL-SERVICE by the demo plugin."))

(defclass protected-demo-plugin (plugin)
  ((service :initarg :service
            :initform nil
            :accessor protected-demo-plugin-service))
  (:documentation "External demo plugin providing a protected service contract.

Activation requires manifest :PERMISSIONS :APPROVAL and profile
:GOVERNANCE (:TRUSTED-PLUGINS (:MINI-HARNESS-PROFILE/PROTECTED-DEMO));
otherwise composition/activation fails closed."))

(defun make-protected-demo-plugin (&key (id +protected-demo-id+)
                                        (version "1.0.0"))
  "Create the external protected-service demo plugin instance."
  (make-instance 'protected-demo-plugin
                 :id id
                 :name "Protected demo plugin"
                 :version version
                 :kernel-min-version "0.3.1"
                 :provided-services
                 (list (list :id +protected-demo-service-id+
                             :version "1.0"))
                 :capabilities '(:protected-demo)
                 :permissions '(:approval)))

(defun protected-demo-descriptor ()
  "Return the external plugin descriptor for the protected demo plugin."
  (make-plugin-descriptor
   :id +protected-demo-id+
   :system "mini-harness-profile"
   :factory "MINI-HARNESS-PROFILE:MAKE-PROTECTED-DEMO-PLUGIN"
   :description "External demo plugin providing the protected :approval-service contract."
   :version "1.0.0"
   :kernel-compatibility '(:min-version "0.3.1")
   :manifest-version 2
   :dependencies '(:required nil :optional nil)
   :provides (list :services
                   (list (list :id +protected-demo-service-id+ :version "1.0"))
                   :events nil)
   :consumes '(:services nil :events nil)
   :capabilities '(:protected-demo)
   :permissions '(:approval)))

(defmethod plugin-initialize ((plugin protected-demo-plugin) context)
  (declare (ignore context))
  (setf (protected-demo-plugin-service plugin)
        (make-instance 'protected-approval-service))
  plugin)

(defmethod plugin-activate ((plugin protected-demo-plugin) context)
  (let ((service (or (protected-demo-plugin-service plugin)
                     (progn
                       (plugin-initialize plugin context)
                       (protected-demo-plugin-service plugin)))))
    (plugin-provide-service +protected-demo-service-id+
                            :value service
                            :scope :singleton
                            :contract-version "1.0")
    plugin))

(defmethod plugin-stop ((plugin protected-demo-plugin) context)
  (declare (ignore context))
  (setf (protected-demo-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin protected-demo-plugin) context)
  (let ((service (protected-demo-plugin-service plugin)))
    (if (and service
             (eq (context-resolve-service context +protected-demo-service-id+)
                 service))
        :healthy
        :degraded)))

(defun %protected-demo-profile (trusted-p)
  (make-profile
   :id (if trusted-p :protected-trusted :protected-untrusted)
   :version "1.0.0"
   :description "Protected-service governance demo profile."
   :bundles '()
   :plugins
   (list
    (list :id :protected-demo-row
          :plugin +protected-demo-id+
          :service-binding
          (list :service +protected-demo-service-id+
                :contract-version "1.0"
                :required t)))
   :governance (when trusted-p
                 (list :trusted-plugins (list +protected-demo-id+)))))

(defun %protected-error-summary (condition)
  (typecase condition
    (bootstrap-protected-service-error
     (list :fail-closed-kind :activation
           :condition-type (type-of condition)
           :plugin-id (bootstrap-protected-service-error-plugin-id condition)
           :service-id (bootstrap-protected-service-error-service-id condition)
           :category (bootstrap-protected-service-error-category condition)
           :required-permission
           (bootstrap-protected-service-error-required-permission condition)
           :trusted-p (bootstrap-protected-service-error-trusted-p condition)
           :reason (bootstrap-error-reason condition)))
    (invalid-bootstrap-profile
     (list :fail-closed-kind :composition-validation
           :condition-type (type-of condition)
           :plugin-id +protected-demo-id+
           :service-id +protected-demo-service-id+
           :category :approval
           :required-permission :approval
           :trusted-p nil
           :reason (bootstrap-error-reason condition)))
    (t
     (list :fail-closed-kind :error
           :condition-type (type-of condition)
           :plugin-id +protected-demo-id+
           :service-id +protected-demo-service-id+
           :reason (princ-to-string condition)))))

(defun %attempt-protected-profile (&key trusted-p)
  (let* ((catalog (make-plugin-catalog
                   :descriptors (list (protected-demo-descriptor))))
         (manager (make-composition-manager :catalog catalog))
         (profile (%protected-demo-profile trusted-p))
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
                          +protected-demo-service-id+)))
            (list :ok t
                  :host host
                  :service service
                  :plugin-state
                  (plugin-state
                   (find +protected-demo-id+
                         (kernel-plugins (bootstrap-host-kernel host))
                         :key #'plugin-id)))))
      (bootstrap-protected-service-error (condition)
        (append (list :ok nil :host host)
                (%protected-error-summary condition)))
      (invalid-bootstrap-profile (condition)
        (append (list :ok nil :host host)
                (%protected-error-summary condition)))
      (error (condition)
        (append (list :ok nil :host host)
                (%protected-error-summary condition))))))

(defun run-protected-service-demo ()
  "Demonstrate protected service fail-closed and trusted-plugin authorization.

Returns a plist summarizing the untrusted fail-closed result and the trusted
successful activation."
  (let* ((untrusted (%attempt-protected-profile :trusted-p nil))
         (untrusted-condition (getf untrusted :condition))
         (trusted (%attempt-protected-profile :trusted-p t))
         (trusted-summary nil))
    (when (getf untrusted :ok)
      (error 'mini-harness-profile-error
             :reason "Untrusted external protected service plugin must fail closed."))
    (unless (member (getf untrusted :condition-type)
                    '(bootstrap-protected-service-error invalid-bootstrap-profile)
                    :test #'eq)
      (error 'mini-harness-profile-error
             :reason (format nil "Expected a protected-service fail-closed condition, got ~S."
                             untrusted-condition)))
    (format t "untrusted external protected plugin: FAIL-CLOSED (~S)~%"
            (getf untrusted :fail-closed-kind))
    (format t "  condition: ~S~%" (getf untrusted :condition-type))
    (format t "  plugin: ~S~%" (getf untrusted :plugin-id))
    (format t "  service: ~S (~S)~%" (getf untrusted :service-id)
            (getf untrusted :category))
    (format t "  required permission: ~S~%"
            (getf untrusted :required-permission))
    (format t "  trusted-p: ~S~%" (getf untrusted :trusted-p))
    (format t "  reason: ~A~%" (getf untrusted :reason))
    (when (getf untrusted :host)
      (bootstrap-shutdown (getf untrusted :host)))
    (unwind-protect
         (progn
           (unless (getf trusted :ok)
             (error 'mini-harness-profile-error
                    :reason (format nil "Trusted protected plugin activation failed: ~A"
                                    (getf trusted :condition))))
           (unless (typep (getf trusted :service) 'protected-approval-service)
             (error 'mini-harness-profile-error
                    :reason "Trusted activation did not publish the protected approval service."))
           (format t "trusted external protected plugin: AUTHORIZED~%")
           (format t "  governance trusted-plugins: ~S~%"
                   (list +protected-demo-id+))
           (format t "  plugin state: ~S~%" (getf trusted :plugin-state))
           (format t "  service: ~S (~S)~%"
                   +protected-demo-service-id+
                   (type-of (getf trusted :service)))
           (setf trusted-summary
                 (list :trusted-plugin-id +protected-demo-id+
                       :service-id +protected-demo-service-id+
                       :service-type (type-of (getf trusted :service))
                       :plugin-state (getf trusted :plugin-state)))
           trusted-summary)
      (bootstrap-shutdown (getf trusted :host)))
    (list :untrusted-fail-closed-p t
          :untrusted-condition-type (getf untrusted :condition-type)
          :untrusted-fail-closed-kind (getf untrusted :fail-closed-kind)
          :untrusted-plugin-id (getf untrusted :plugin-id)
          :untrusted-required-permission (getf untrusted :required-permission)
          :untrusted-trusted-p (getf untrusted :trusted-p)
          :trusted trusted-summary)))
