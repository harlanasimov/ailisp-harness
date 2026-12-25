(in-package #:ailh-llm-providers)

(defclass credential-reference ()
  ()
  (:documentation "Opaque reference to a credential, never a secret value."))

(defgeneric credential-reference-description (reference)
  (:documentation "Return a safe configuration plist describing REFERENCE without any secret value."))

(defgeneric credential-reference-label (reference)
  (:documentation "Return a safe human-readable label for REFERENCE."))

(defclass environment-credential-reference (credential-reference)
  ((variable :initarg :variable
             :reader environment-credential-reference-variable))
  (:documentation "Reference to the credential stored in an environment variable."))

(defun make-environment-credential-reference (&key variable)
  "Create a credential reference to environment VARIABLE."
  (unless (and (stringp variable)
               (plusp (length variable))
               (every (lambda (char)
                        (or (alphanumericp char)
                            (char= char #\_)))
                      variable))
    (error 'invalid-credential-reference
           :reason "Environment credential variable must be a non-empty environment variable name."))
  (make-instance 'environment-credential-reference :variable variable))

(defmethod credential-reference-description ((reference environment-credential-reference))
  (list :kind :environment
        :variable (environment-credential-reference-variable reference)))

(defmethod credential-reference-label ((reference environment-credential-reference))
  (format nil "env:~A" (environment-credential-reference-variable reference)))

(defclass named-credential-reference (credential-reference)
  ((name :initarg :name
         :reader named-credential-reference-name))
  (:documentation "Reference to a named credential owned by a local credential provider."))

(defun make-named-credential-reference (&key name)
  "Create a named credential reference."
  (let ((name (cond ((stringp name) name)
                    ((and name (symbolp name)) (symbol-name name))
                    (t nil))))
    (unless (and name (plusp (length name)))
      (error 'invalid-credential-reference
             :reason "Named credential reference requires a non-empty string or symbol name."))
    (make-instance 'named-credential-reference :name name)))

(defmethod credential-reference-description ((reference named-credential-reference))
  (list :kind :named
        :name (named-credential-reference-name reference)))

(defmethod credential-reference-label ((reference named-credential-reference))
  (format nil "credential:~A" (named-credential-reference-name reference)))

(defun credential-reference-p (value)
  "Return true when VALUE is a valid credential reference."
  (typep value 'credential-reference))

(defclass credential-provider ()
  ()
  (:documentation "Protocol for resolving credential references to secret values."))

(defgeneric credential-provider-resolve (provider reference)
  (:documentation "Return the secret string for REFERENCE, or NIL when unavailable.

Implementations must not signal errors that contain secret values and must not
write secrets to logs or diagnostics."))

(defun %default-getenv (name)
  (ailh-platform:environment-variable name))

(defclass environment-credential-provider (credential-provider)
  ((getenv-function :initarg :getenv-function
                    :initform #'%default-getenv
                    :reader environment-credential-provider-getenv))
  (:documentation "Credential provider resolving environment credential references.

GETENV-FUNCTION is injectable for deterministic tests and local policy hooks."))

(defun make-environment-credential-provider (&key (getenv-function #'%default-getenv))
  "Create an environment credential provider using GETENV-FUNCTION."
  (unless (functionp getenv-function)
    (error 'invalid-credential-reference
           :reason "Environment credential getenv function must be a function."))
  (make-instance 'environment-credential-provider
                 :getenv-function getenv-function))

(defmethod credential-provider-resolve ((provider environment-credential-provider)
                                        (reference environment-credential-reference))
  (funcall (environment-credential-provider-getenv provider)
           (environment-credential-reference-variable reference)))

(defmethod credential-provider-resolve ((provider environment-credential-provider)
                                        (reference credential-reference))
  (declare (ignore provider reference))
  nil)

(defclass memory-credential-provider (credential-provider)
  ((credentials :initarg :credentials
                :reader %memory-credential-provider-credentials))
  (:documentation "Explicit local credential provider backed by in-memory references."))

(defun make-memory-credential-provider (&key credentials)
  "Create a memory credential provider from CREDENTIALS alist entries.

Each entry key may be a CREDENTIAL-REFERENCE (stored by its safe label), a
string label/key, or a symbol name. Values are secret strings kept in memory
and never included in descriptions or errors."
  (check-type credentials list)
  (let ((normalized '()))
    (dolist (entry credentials)
      (unless (and (consp entry) (car entry) (stringp (cdr entry))
                   (plusp (length (cdr entry))))
        (error 'invalid-credential-reference
               :reason "Memory credentials must be (reference-or-name . non-empty-secret) pairs."))
      (let* ((key (car entry))
             (label (cond
                      ((credential-reference-p key) (credential-reference-label key))
                      ((stringp key) key)
                      ((and key (symbolp key)) (symbol-name key))
                      (t (error 'invalid-credential-reference
                                :reason "Memory credential key must be a reference, string, or symbol.")))))
        (push (cons label (cdr entry)) normalized)))
    (make-instance 'memory-credential-provider
                   :credentials (nreverse normalized))))

(defmethod credential-provider-resolve ((provider memory-credential-provider)
                                        (reference credential-reference))
  (let* ((entries (%memory-credential-provider-credentials provider))
         (label (credential-reference-label reference))
         (entry (or (assoc label entries :test #'string=)
                    (typecase reference
                      (environment-credential-reference
                       (assoc (environment-credential-reference-variable reference)
                              entries :test #'string=))
                      (named-credential-reference
                       (assoc (named-credential-reference-name reference)
                              entries :test #'string=))))))
    (cdr entry)))


(defun resolve-credential (provider reference &key provider-id)
  "Resolve REFERENCE through PROVIDER to a non-empty secret string.

Signals CREDENTIAL-NOT-FOUND (a PROVIDER-AUTHENTICATION-ERROR subclass) when
the provider returns NIL/empty. Error messages contain only the safe reference
label and never a secret value."
  (check-type provider credential-provider)
  (unless (credential-reference-p reference)
    (error 'invalid-credential-reference
           :reason "Credential configuration must use a CREDENTIAL-REFERENCE, not a raw secret value."))
  (let* ((label (credential-reference-label reference))
         (value (handler-case (credential-provider-resolve provider reference)
                  (credential-not-found (condition) (error condition))
                  (error (condition)
                    (error 'credential-provider-unavailable
                           :reason (format nil "Credential provider failed to resolve ~A: ~A"
                                           label (princ-to-string condition)))))))
    (cond
      ((and (stringp value) (plusp (length value))) value)
      ((or (null value)
           (and (stringp value) (zerop (length value))))
       (error 'credential-not-found
              :provider-id provider-id
              :code :missing-credential
              :reference-label label
              :message (format nil "Credential reference ~A is not configured." label)))
      (t
       (error 'credential-provider-unavailable
              :reason (format nil "Credential provider returned an invalid secret type for ~A."
                              label))))))

(defparameter +credential-provider-service-contract-version+ "1.0"
  "Contract version for the optional :CREDENTIAL-PROVIDER service.")

(defun install-credential-provider (context provider)
  "Install credential PROVIDER as CONTEXT's :CREDENTIAL-PROVIDER service and return PROVIDER."
  (check-type context context)
  (check-type provider credential-provider)
  (context-install-service context :credential-provider provider)
  provider)

(defun context-credential-provider (context)
  "Return the :CREDENTIAL-PROVIDER service for CONTEXT, or NIL when absent.

Signals CREDENTIAL-PROVIDER-UNAVAILABLE when the service value does not
implement CREDENTIAL-PROVIDER."
  (check-type context context)
  (multiple-value-bind (provider found-p)
      (context-resolve-service context :credential-provider)
    (cond
      ((not found-p) nil)
      ((typep provider 'credential-provider) provider)
      (t (error 'credential-provider-unavailable
                :reason (format nil ":CREDENTIAL-PROVIDER must provide a CREDENTIAL-PROVIDER, got ~S."
                                provider))))))

(defclass credential-provider-core-plugin (plugin)
  ((supplied-provider :initarg :provider
                      :initform nil
                      :reader %credential-provider-plugin-supplied-provider)
   (provider :initform nil
             :accessor credential-provider-plugin-provider))
  (:documentation "Core plugin providing the optional :CREDENTIAL-PROVIDER service.

The plugin publishes an environment credential provider by default, or a
supplied CREDENTIAL-PROVIDER instance, with scope-owned cleanup. Alternate
plugins may provide the same service contract and replace credential
resolution for all provider plugins."))

(defun make-credential-provider-core-plugin
    (&key (id :core/credential-provider) (version +ailisp-harness-version+)
          provider)
  "Create the built-in core credential provider plugin."
  (when (and provider (not (typep provider 'credential-provider)))
    (error 'invalid-credential-reference
           :reason (format nil "Credential provider plugin requires a CREDENTIAL-PROVIDER, got ~S."
                           provider)))
  (make-instance 'credential-provider-core-plugin
                 :id id
                 :name "Core credential provider plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :provider provider
                 :service-contracts
                 (list (list :id :credential-provider
                             :version +credential-provider-service-contract-version+))))

(defmethod plugin-initialize ((plugin credential-provider-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin credential-provider-core-plugin) context)
  (let ((provider (or (credential-provider-plugin-provider plugin)
                      (%credential-provider-plugin-supplied-provider plugin)
                      (make-environment-credential-provider))))
    (unless (typep provider 'credential-provider)
      (error 'invalid-credential-reference
             :reason (format nil "Credential provider plugin requires a CREDENTIAL-PROVIDER, got ~S."
                             provider)))
    (setf (credential-provider-plugin-provider plugin) provider)
    (plugin-provide-service :credential-provider
                            :value provider
                            :scope :singleton
                            :contract-version +credential-provider-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Credential provider core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :credential-provider
                                  :provider-type (type-of provider)))
    plugin))

(defmethod plugin-stop ((plugin credential-provider-core-plugin) context)
  (let ((provider (credential-provider-plugin-provider plugin)))
    (when provider
      (diagnostics-emit context :info
                        (format nil "Credential provider core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :credential-provider))))
  (setf (credential-provider-plugin-provider plugin) nil)
  plugin)

(defmethod plugin-dispose ((plugin credential-provider-core-plugin) context)
  (declare (ignore context))
  (setf (credential-provider-plugin-provider plugin) nil)
  plugin)

(defmethod plugin-health ((plugin credential-provider-core-plugin) context)
  (let ((provider (credential-provider-plugin-provider plugin)))
    (if (and provider
             (typep provider 'credential-provider)
             (eq (context-resolve-service context :credential-provider) provider))
        :healthy
        :degraded)))
