(in-package #:ailh-tests)

;;; Compatibility helpers for legacy boot tests mapped onto the RFC-0005
;;; Composition Manager. New tests should use AILH-BOOT/ AILH-SERVICES
;;; composition entrypoints directly.

(defvar *test-host-composition* (make-hash-table :test #'eq :weakness :key))
(defvar *test-composition-metadata* (make-hash-table :test #'eq :weakness :key))

(defun %test-resignal-profile-error (condition)
  (if (typep condition 'ailh-boot:invalid-bootstrap-profile)
      (error condition)
      (error 'ailh-boot:invalid-bootstrap-profile
             :reason (if (typep condition 'ailh-services:invalid-management-profile)
                         (ailh-services:management-error-reason condition)
                         (princ-to-string condition))
             :layer (and (typep condition 'ailh-services:invalid-management-profile)
                         (ailh-services:invalid-management-profile-layer condition))
             :key (and (typep condition 'ailh-services:invalid-management-profile)
                       (ailh-services:invalid-management-profile-key condition))
             :source (and (typep condition 'ailh-services:invalid-management-profile)
                          (ailh-services:invalid-management-profile-source condition)))))

(defun %test-raw-source (source &key profile-path profile-plist)
  (cond
    (profile-plist profile-plist)
    (profile-path
     (handler-case (ailh-services:read-safe-profile-file profile-path)
       (error (condition) (%test-resignal-profile-error condition))))
    (t source)))

(defun test-compose-bootstrap-profile (&rest args
                                      &key profile-path profile-plist composition
                                           patches base-directory schema-domain
                                           (environment nil environment-p)
                                           environment-name
                                           (overrides nil overrides-p)
                                           (runtime-overrides nil runtime-overrides-p)
                                           (plugin-defaults nil plugin-defaults-p)
                                           (governance nil governance-p)
                                           approval-hook catalog core-catalog
                                      &allow-other-keys)
  (declare (ignore args))
  (handler-case
      (let* ((raw (%test-raw-source nil :profile-path profile-path
                                    :profile-plist profile-plist))
             (source-from-composition-p (and (null profile-path) (null profile-plist)))
             (source (cond (profile-path profile-path)
                           (profile-plist profile-plist)
                           (t (list :id (or composition :default)))))
             (base (or base-directory (uiop:getcwd)))
             (profile (ailh-services:load-profile
                       source
                       :base-directory base
                       :composition (when source-from-composition-p composition)
                       :patches patches))
             (manager (ailh-services:make-headless-composition-manager
                       :catalog catalog
                       :core-catalog (or core-catalog
                                         (ailh-boot:default-core-plugin-catalog))))
             (resolved
               (apply #'ailh-boot:resolve-composition manager profile
                      (append
                       (list :schema-domain (or schema-domain :profile))
                       (when environment-p (list :environment environment))
                       (when environment-name (list :environment-name environment-name))
                       (when overrides-p (list :overrides overrides))
                       (when runtime-overrides-p
                         (list :runtime-overrides runtime-overrides))
                       (when plugin-defaults-p
                         (list :plugin-defaults plugin-defaults))
                       (when governance-p (list :governance governance))
                       (when approval-hook (list :approval-hook approval-hook)))))
             (explicit
               (and raw
                    (or (getf raw :plugins)
                        (getf raw :bundles)
                        (some (lambda (patch)
                                (handler-case
                                    (let ((form (ailh-services:read-safe-profile-file patch)))
                                      (or (getf form :plugins) (getf form :bundles)))
                                  (error () nil)))
                              patches))))
             (name (or composition
                       (let ((value (and raw
                                         (or (getf raw :composition)
                                             (getf (getf raw :configuration) :composition)))))
                         (cond ((keywordp value) value)
                               ((stringp value) (intern (string-upcase (substitute #\- #\_ value)) :keyword))
                               (t (intern (string-upcase (or (getf raw :id) "profile")) :keyword)))))))
        (setf (gethash resolved *test-composition-metadata*)
              (list :manager manager
                    :profile profile
                    :explicit-p (not (null explicit))
                    :name name
                    :path (and profile-path
                               (handler-case (truename profile-path) (error () profile-path)))
                    :patches (mapcar (lambda (path)
                                       (namestring (handler-case (truename path) (error () path))))
                                     patches)))
        resolved)
    (error (condition)
      (%test-resignal-profile-error condition))))

(defun test-bootstrap-profile-p (value)
  (not (null (ailh-boot:composition-p value))))

(defun test-bootstrap-profile-effective (composition)
  (ailh-boot:composition-configuration composition))

(defun test-bootstrap-profile-layers (composition)
  (ailh-boot:composition-configuration-layers composition))

(defun test-bootstrap-profile-name (composition)
  (getf (gethash composition *test-composition-metadata*) :name))

(defun test-bootstrap-profile-plugin-tree (composition)
  (ailh-boot:composition-plugin-tree composition))

(defun test-bootstrap-profile-plugin-tree-explicit-p (composition)
  (getf (gethash composition *test-composition-metadata*) :explicit-p))

(defun test-bootstrap-profile-path (composition)
  (getf (gethash composition *test-composition-metadata*) :path))

(defun test-bootstrap-profile-dump (composition)
  (let ((dump (ailh-services:composition-profile-dump composition))
        (meta (gethash composition *test-composition-metadata*)))
    (if meta
        (append dump (list :patches (copy-list (getf meta :patches))))
        dump)))

(defun test-bootstrap-profile-names ()
  (mapcar (lambda (entry) (getf entry :name))
          (ailh-services:shipped-profile-configurations)))

(defun test-read-safe-bootstrap-profile-file (pathname)
  (ailh-services:read-safe-profile-file pathname))

(defun test-validate-bootstrap-profile-plist (plist &key schema-domain &allow-other-keys)
  (declare (ignore schema-domain))
  (handler-case
      (ailh-services:validate-profile-plist plist)
    (error (condition) (%test-resignal-profile-error condition))))


(defun %test-composition-from-tree (tree &key catalog core-catalog composition-manager)
  (let* ((manager
           (or composition-manager
               (ailh-services:make-headless-composition-manager
                :catalog (or catalog (ailh-kernel:make-plugin-catalog))
                :core-catalog (or core-catalog
                                  (ailh-boot:default-core-plugin-catalog)))))
         (rows
           (loop for row in (ailh-boot:bootstrap-plugin-tree-rows tree)
                 for plugin-id = (or (getf row :plugin) (getf row :id))
                 when plugin-id
                   collect (append
                            (list :id (or (getf row :id) plugin-id)
                                  :plugin plugin-id)
                            (when (and (listp row) (loop for (key nil) on row by #'cddr thereis (eq key :config)))
                              (list :configuration (copy-tree (getf row :config))))
                            (when (getf row :disabled) (list :disabled t))
                            (when (getf row :replace) (list :replace t))
                            (when (and (listp row) (loop for (key nil) on row by #'cddr thereis (eq key :service-binding)))
                              (list :service-binding
                                    (copy-tree (getf row :service-binding)))))))
         (trusted (ailh-boot:bootstrap-plugin-tree-trusted-plugins tree))
         (profile (ailh-boot:make-profile
                   :id :test-tree
                   :version "1.0.0"
                   :plugins rows
                   :governance (when trusted
                                 (list :trusted-plugins
                                       (copy-list trusted)))))
         (composition (ailh-boot:resolve-composition
                       manager profile :schema-domain :profile)))
    (setf (gethash composition *test-composition-metadata*)
          (list :manager manager :profile profile :explicit-p t
                :name :test-tree :path nil :patches nil))
    composition))

(defun test-make-bootstrap-host (&key profile profile-plugin-tree context kernel
                                     config catalog core-catalog composition-manager
                                     active-composition composition-plan
                                     composition-lock-manifest effective-profile
                                     profile-path composition
                                &allow-other-keys)
  (declare (ignore effective-profile profile-path composition))
  (let* ((composition-value
           (cond
             ((and profile (ailh-boot:composition-p profile)) profile)
             ((and active-composition (ailh-boot:composition-p active-composition))
              active-composition)
             ((and profile-plugin-tree (listp profile-plugin-tree))
              (%test-composition-from-tree
               profile-plugin-tree
               :catalog catalog
               :core-catalog core-catalog
               :composition-manager composition-manager))
             (t nil)))
         (meta (and composition-value
                    (gethash composition-value *test-composition-metadata*)))
         (manager (or composition-manager
                      (and meta (getf meta :manager))
                      (and composition-value
                           (ailh-services:make-headless-composition-manager
                            :catalog (or catalog (ailh-kernel:make-plugin-catalog))
                            :core-catalog (or core-catalog
                                              (ailh-boot:default-core-plugin-catalog))))))
         (host (ailh-boot:make-bootstrap-host
                :context context
                :kernel kernel
                :config config
                :catalog (or catalog
                             (and manager
                                  (ailh-boot:composition-manager-catalog manager)))
                :core-catalog (or core-catalog
                                  (and manager
                                       (ailh-boot:composition-manager-core-catalog manager)))
                :composition-manager manager
                :active-composition (and (not (null active-composition))
                                         active-composition)
                :composition-plan (when (not (null composition-plan))
                                    composition-plan)
                :composition-lock-manifest
                (when (not (null composition-lock-manifest))
                  composition-lock-manifest))))
    (when composition-value
      (setf (gethash host *test-host-composition*) composition-value))
    host))

(defun test-activate-plugin-tree (host &key plugin-tree (start t))
  (let* ((composition (or (gethash host *test-host-composition*)
                          (ailh-boot:bootstrap-host-active-composition host))))
    (when (and (null composition) plugin-tree)
      (let* ((manager (or (ailh-boot:bootstrap-host-composition-manager host)
                          (ailh-services:make-headless-composition-manager
                           :catalog (ailh-boot:bootstrap-host-catalog host)
                           :core-catalog (ailh-boot:bootstrap-host-core-catalog host))))
             (built (%test-composition-from-tree
                     plugin-tree
                     :catalog (ailh-boot:bootstrap-host-catalog host)
                     :core-catalog (ailh-boot:bootstrap-host-core-catalog host)
                     :composition-manager manager)))
        (setf (gethash host *test-host-composition*) built)
        (setf composition built)
        (setf plugin-tree nil)))
    (unless composition
      (error 'ailh-boot:bootstrap-plugin-tree-error
             :reason "Test host has no bound RFC-0005 composition."))
    (when (and plugin-tree
               (not (equal plugin-tree
                           (ailh-boot:composition-plugin-tree composition))))
      (let* ((profile (ailh-boot:make-profile
                       :id :test-adhoc
                       :version "1.0.0"
                       :plugins (loop for row in (ailh-boot:bootstrap-plugin-tree-rows plugin-tree)
                                      collect (copy-list row))))
             (manager (or (ailh-boot:bootstrap-host-composition-manager host)
                          (ailh-services:make-headless-composition-manager)))
             (new-composition (ailh-boot:resolve-composition
                               manager profile :schema-domain :profile)))
        (setf composition new-composition
              (gethash host *test-host-composition*) new-composition)))
    (let* ((manager (or (ailh-boot:bootstrap-host-composition-manager host)
                        (let ((meta (gethash composition *test-composition-metadata*)))
                          (or (and meta (getf meta :manager))
                              (ailh-services:make-headless-composition-manager)))))
           (activated (ailh-boot:activate-composition
                       manager composition :host host :start start))
           (kernel (ailh-boot:bootstrap-host-kernel host))
           (health (ailh-kernel:kernel-health-check kernel))
           (tree (ailh-boot:composition-plugin-tree activated)))
      (list :ok t
            :active-row-ids (mapcar (lambda (row) (getf row :id))
                                    (ailh-boot:bootstrap-plugin-tree-active-rows tree))
            :loaded-plugin-ids (mapcar #'ailh-kernel:plugin-id
                                       (ailh-kernel:kernel-plugins kernel))
            :started-p (and start t)
            :start-order (getf (ailh-boot:bootstrap-plugin-tree host) :start-order)
            :waiting-plugin-ids (copy-list (getf health :waiting-plugins))
            :degraded-plugin-ids (copy-list (getf health :degraded-plugins))
            :plugin-tree (copy-tree tree)))))

(defun test-adopt-plugin-tree (host tree)
  (declare (ignore tree))
  (ailh-boot:bootstrap-host-active-plugin-tree host)
  (setf (gethash host *test-host-composition*)
        (or (gethash host *test-host-composition*)
            (ailh-boot:bootstrap-host-active-composition host)))
  host)

(defun test-bootstrap-host-profile-plugin-tree (host)
  (or (ailh-boot:bootstrap-host-active-plugin-tree host)
      (let* ((composition (ailh-boot:bootstrap-host-active-composition host))
             (plan (and composition (ailh-boot:composition-plan composition))))
        (or (and plan (ailh-boot:composition-plan-plugin-tree plan))
            (and composition (ailh-boot:composition-plugin-tree composition))))))

(defun test-bootstrap-host-effective-profile (host)
  (let ((composition (ailh-boot:bootstrap-host-active-composition host)))
    (and composition (ailh-boot:composition-configuration composition))))


;;; Legacy unqualified profile-composition helpers retained for existing tests.
(defparameter +profile-composition-control-keys+ '(:extends :patches))

(defun compose-profile (&rest args)
  (apply #'test-compose-bootstrap-profile args))

(defun profile-composition-effective (composition)
  (ailh-boot:composition-configuration composition))

(defun profile-composition-layers (composition)
  (ailh-boot:composition-configuration-layers composition))

(defun profile-composition-name (composition)
  (test-bootstrap-profile-name composition))

(defun profile-composition-names ()
  (ailh-services:profile-configuration-names))

(defun profile-composition-plugin-tree (composition)
  (ailh-boot:composition-plugin-tree composition))

(defun profile-composition-plugin-tree-explicit-p (composition)
  (test-bootstrap-profile-plugin-tree-explicit-p composition))

(defun profile-composition-dump (composition)
  (test-bootstrap-profile-dump composition))

(defun profile-composition-base-directory (composition)
  (declare (ignore composition))
  nil)

(defun profile-layer-name (layer)
  (ailh-config:config-layer-name layer))

(defun resolve-profile-composition (composition)
  composition)
