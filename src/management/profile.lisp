(in-package #:ailh-management)

(register-default-config-domain :profile-management
  :description "Non-runtime headless profile fields."
  :fields
  (list
        (config-field-spec :id :string :allow-nil t :description "Profile identifier.")
        (config-field-spec :session-directory :path :allow-nil t)
        (config-field-spec :plugin-directory :path :allow-nil t)
        (config-field-spec :plugin-directories :list :element-type :path :allow-nil t)
        (config-field-spec :start-plugins :boolean :default nil)
        (config-field-spec :providers :list :allow-nil t)
        (config-field-spec :model-routes :list :allow-nil t)
        (config-field-spec :provider-id :symbol :allow-nil t)
        (config-field-spec :model :string :allow-nil t)
        (config-field-spec :system-prompt :string :allow-nil t)
        (config-field-spec :max-turns :positive-integer :default 24)
        (config-field-spec :auth-token :string :allow-nil t :secret-p t)
        (config-field-spec :composition :enum :choices '(:headless :tui :serve) :normalizer :keyword)))
(register-default-config-domain :profile-control
  :description "Profile composition control keys removed from effective runtime values."
  :fields
  (list
        (config-field-spec :extends :any :normalizer :path-or-path-list :allow-nil t :control-p t
           :description "Parent safe profile file(s) loaded before this profile.")
        (config-field-spec :patches :list :element-type :path :allow-nil t :control-p t
           :description "Patch overlay files applied after this profile.")))
(register-default-config-domain :profile
  :extends '(:profile-management :profile-control :runtime)
  :description "Complete headless profile schema (management, control, and runtime keys)."
  :fields nil)

;;; Layered profile composition: shipped defaults, composition, profiles, patches

(defparameter +management-profile-keys+
  (config-schema-domain-keys (default-config-schema-registry) :profile-management)
  "Non-runtime keys accepted in composed headless profiles.")

(defparameter +profile-composition-control-keys+
  (config-schema-domain-keys (default-config-schema-registry) :profile-control)
  "Profile keys that control composition and are not passed to runtime config.")

(defparameter +profile-keys+
  (config-schema-domain-keys (default-config-schema-registry) :profile)
  "All keys accepted in a profile layer or explicit patch overlay.")

(defparameter +shipped-profile-compositions+
  (list
   (list :name :headless
         :description "Non-interactive CLI profile (workspace-write, interactive approval prompt)."
         :values (list :max-turns 24
                       :sandbox-mode :workspace-write
                       :approval-policy :ask))
   (list :name :tui
         :description "Interactive TUI profile with a larger default turn budget."
         :values (list :max-turns 32
                       :sandbox-mode :workspace-write
                       :approval-policy :ask))
   (list :name :serve
         :description "Long-lived control server profile (read-only sandbox, fail-closed approval)."
         :values (list :max-turns 24
                       :sandbox-mode :read-only
                       :approval-policy :never)))
  "Shipped profile compositions selectable with --composition or :composition.")

(defclass profile-layer (config-layer)
  ()
  (:documentation "One ordered safe profile configuration layer."))

(defun profile-layer-name (layer)
  "Return LAYER's keyword name."
  (check-type layer profile-layer)
  (config-layer-name layer))

(defun profile-layer-priority (layer)
  "Return LAYER's numeric priority."
  (check-type layer profile-layer)
  (config-layer-priority layer))

(defun profile-layer-source (layer)
  "Return LAYER's provenance source string."
  (check-type layer profile-layer)
  (config-layer-source layer))

(defun profile-layer-values (layer)
  "Return a fresh copy of LAYER's values plist."
  (check-type layer profile-layer)
  (config-layer-values layer))

(defclass profile-composition ()
  ((layers :initarg :layers :reader %profile-layers)
   (effective :initarg :effective :reader %profile-effective)
   (path :initarg :path :initform nil :reader profile-composition-path)
   (base-directory :initarg :base-directory
                   :reader profile-composition-base-directory)
   (name :initarg :name :reader profile-composition-name)
   (patch-paths :initarg :patch-paths :initform '()
                :reader profile-composition-patch-paths))
  (:documentation "Resolved layered profile with effective plist and provenance."))

(defmethod kernel-configuration-p ((composition profile-composition))
  (declare (ignore composition))
  t)

(defmethod kernel-configuration-dump ((composition profile-composition))
  (let ((dump (profile-composition-dump composition)))
    (list :layers (getf dump :layers)
          :effective (getf dump :effective)
          :schema (profile-config-schema))))

(defun profile-composition-layers (composition)
  "Return the ordered layers of COMPOSITION."
  (check-type composition profile-composition)
  (copy-list (%profile-layers composition)))

(defun profile-composition-effective (composition)
  "Return the effective merged profile plist for COMPOSITION."
  (check-type composition profile-composition)
  (copy-tree (%profile-effective composition)))

(defun shipped-profile-compositions ()
  "Return shipped profile composition definitions as fresh plists."
  (mapcar (lambda (entry)
            (list :name (getf entry :name)
                  :description (getf entry :description)
                  :values (copy-tree (getf entry :values))))
          +shipped-profile-compositions+))

(defun profile-composition-names ()
  "Return the names of available profile compositions."
  (mapcar (lambda (entry) (getf entry :name))
          +shipped-profile-compositions+))

(defun %profile-error (format-control &rest arguments)
  (error 'invalid-management-profile
         :reason (apply #'format nil format-control arguments)))

(defun %profile-schema-error (control &rest arguments)
  (let ((context (config-current-error-context)))
    (error 'invalid-management-profile
           :reason (apply #'format nil control arguments)
           :layer (getf context :layer)
           :key (getf context :key)
           :source (getf context :source))))

(defun read-safe-profile-file (pathname)
  "Read one safe S-expression property list from PATHNAME without evaluation."
  (let ((source (merge-pathnames pathname)))
    (handler-case
        (read-safe-config-sexp-file source :package '#:common-lisp-user)
      (ailh-config:invalid-configuration (condition)
        (error 'invalid-management-profile
               :reason (ailh-config:config-error-reason condition)
               :layer :profile
               :source (namestring source))))))

(defun default-profile-path ()
  "Return the preferred per-user profile path.

Uses $XDG_CONFIG_HOME/ailisp-harness/profile.sexp when XDG_CONFIG_HOME is a
valid absolute path, an existing legacy $HOME/.ailisp-harness/profile.sexp
location when XDG_CONFIG_HOME is unset, and otherwise the XDG fallback
$HOME/.config/ailisp-harness/profile.sexp."
  (merge-pathnames "profile.sexp"
                   (user-config-directory "ailisp-harness")))

(defun default-profile-paths ()
  "Return candidate per-user profile paths in priority order.

The preferred path from DEFAULT-PROFILE-PATH comes first; an existing XDG or
legacy $HOME/.ailisp-harness/ profile location is also included so discovery
supports both locations."
  (mapcar (lambda (directory)
            (merge-pathnames "profile.sexp" directory))
          (user-config-directories "ailisp-harness")))

(defun %normalize-profile-name (value &optional (kind "composition"))
  (cond
    ((keywordp value) value)
    ((and (stringp value) (plusp (length value)))
     (intern (string-upcase (substitute #\- #\_ value)) :keyword))
    ((and (symbolp value) value)
     (intern (string-upcase (substitute #\- #\_ (symbol-name value))) :keyword))
    (t (%profile-error "Profile ~A name must be a keyword, symbol, or non-empty string, got ~S."
                       kind value))))

(defun %shipped-composition-entry (name)
  (let ((keyword (%normalize-profile-name name)))
    (or (find keyword +shipped-profile-compositions+
              :key (lambda (entry) (getf entry :name))
              :test #'eq)
        (%profile-error "Unknown profile composition ~S; expected one of ~{~S~^, ~}."
                        name (profile-composition-names)))))

(defun validate-profile-plist (plist &key (allow-control-keys t) (source nil)
                                        (layer :profile))
  "Validate PLIST keys/safety against the declarative profile schema and return PLIST."
  (unless (and (config-proper-plist-p plist)
               (config-safe-value-p plist))
    (error 'invalid-management-profile
           :reason (format nil "Profile layer~@[ ~A~] must be a safe property list."
                           source)
           :layer layer
           :source source))
  (validate-config-plist
   (default-config-schema-registry) :profile plist
   :allow-control-p allow-control-keys
   :validate-children nil
   :description "profile"
   :layer layer
   :source source
   :error-function #'%profile-schema-error)
  plist)

(defun %resolve-path-value (value base)
  (handler-case
      (config-resolve-pathname value base)
    (ailh-config:invalid-configuration (condition)
      (%profile-error "~A" (ailh-config:config-error-reason condition)))))

(defun profile-directory-value (value base)
  "Resolve a profile path VALUE against BASE as a directory pathname."
  (unless (or (stringp value) (pathnamep value))
    (%profile-error "Profile directory must be a string or pathname, got ~S." value))
  (handler-case
      (config-resolve-pathname value base :directory t)
    (ailh-config:invalid-configuration (condition)
      (%profile-error "Invalid profile directory ~S: ~A"
                      value (ailh-config:config-error-reason condition)))))

(defun %strip-composition-keys (plist)
  (let ((result '()))
    (loop for (key value) on plist by #'cddr
          unless (or (member key +profile-composition-control-keys+ :test #'eq)
                     (eq key :composition))
            do (setf result (config-plist-set result key (copy-tree value))))
    result))

(defun %load-patch-file-as-entry (pathname base)
  (let* ((resolved (%resolve-path-value pathname base))
         (true (handler-case (truename resolved)
                 (error ()
                   (%profile-error "Patch file ~A does not exist." resolved))))
         (form (read-safe-profile-file true)))
    (validate-profile-plist form :allow-control-keys nil
                            :source (namestring true) :layer :patch)
    (list :kind :patch :source (namestring true) :values (copy-tree form))))

(defun %load-profile-chain (pathname visited depth)
  (when (> depth 16)
    (%profile-error "Profile :EXTENDS nesting exceeds depth 16."))
  (let ((resolved (merge-pathnames pathname)))
    (let ((true (handler-case (truename resolved)
                  (error () (%profile-error "Profile file ~A does not exist." resolved)))))
      (let ((key (namestring true)))
        (when (gethash key visited)
          (%profile-error "Cyclic profile :EXTENDS reference ~A." key))
        (setf (gethash key visited) t)
        (unwind-protect
             (let* ((form (validate-profile-plist
                           (read-safe-profile-file true)
                           :allow-control-keys t
                           :source (namestring true)))
                    (base (uiop:pathname-directory-pathname true))
                    (extends (let ((value (getf form :extends)))
                               (cond
                                 ((null value) '())
                                 ((or (stringp value) (pathnamep value))
                                  (list value))
                                 (t value))))
                    (layers '())
                    (parent-composition nil))
               (dolist (parent extends)
                 (multiple-value-bind (parent-layers parent-comp)
                     (%load-profile-chain (%resolve-path-value parent base)
                                          visited (1+ depth))
                   (setf layers (append layers parent-layers))
                   (unless parent-composition
                     (setf parent-composition parent-comp))))
               (setf layers
                     (append layers
                             (list (list :kind :profile
                                         :source (namestring true)
                                         :values (%strip-composition-keys form)))))
               (dolist (patch (getf form :patches))
                 (setf layers
                       (append layers
                               (list (%load-patch-file-as-entry patch base)))))
               (values layers (or (getf form :composition) parent-composition) true))
          (remhash key visited))))))

(defun compose-profile (&key profile-path patches composition
                              (base-directory (uiop:getcwd)))
  "Compose shipped defaults, composition, profile chain, and patch overlays.

PROFILE-PATH may be NIL (defaults + composition + patches only). PATCHES is a
list of patch file paths resolved against BASE-DIRECTORY and applied last.
Composition selection comes from COMPOSITION, then profile :COMPOSITION, then
:HEADLESS. Returns a validated PROFILE-COMPOSITION."
  (let* ((cwd (uiop:ensure-directory-pathname base-directory))
         (profile-true nil)
         (profile-base cwd)
         (file-layers '())
         (profile-composition-name nil))
    (when profile-path
      (let* ((resolved (%resolve-path-value profile-path cwd)))
        (setf profile-true
              (handler-case (truename resolved)
                (error () (%profile-error "Profile file ~A does not exist." resolved))))
        (setf profile-base (uiop:pathname-directory-pathname profile-true))
        (multiple-value-bind (layers advertised)
            (%load-profile-chain profile-true (make-hash-table :test #'equal) 0)
          (setf file-layers layers
                profile-composition-name advertised))))
    (let* ((requested (or composition profile-composition-name :headless))
           (entry (%shipped-composition-entry requested))
           (composition-name (getf entry :name))
           (layers '())
           (priority 0)
           (defaults (list :id "default"
                           :max-turns 24
                           :sandbox-mode :workspace-write
                           :approval-policy :ask
                           :allow-network-p nil
                           :bundles (copy-list +runtime-default-bundles+)
                           :disabled-bundles nil)))
      (push (make-instance 'profile-layer
                           :name :defaults :priority priority
                           :source "shipped defaults"
                           :values defaults)
            layers)
      (setf priority 5)
      (push (make-instance 'profile-layer
                           :name :composition :priority priority
                           :source (format nil "shipped composition ~(~A~)" composition-name)
                           :values (copy-tree (getf entry :values)))
            layers)
      (setf priority 10)
      (let ((profile-count 0)
            (patch-count 0))
        (dolist (spec file-layers)
          (when (eq (getf spec :kind) :profile)
            (incf profile-count))
          (when (eq (getf spec :kind) :patch)
            (incf patch-count)))
        (let ((profile-index 0)
              (patch-index 0))
          (dolist (spec file-layers)
            (let* ((kind (getf spec :kind))
                   (name (if (eq kind :profile)
                             (progn
                               (incf profile-index)
                               (if (= profile-index profile-count)
                                   :profile
                                   (intern (format nil "PROFILE-PARENT-~D" profile-index)
                                           :keyword)))
                             (progn
                               (incf patch-index)
                               (intern (format nil "PATCH-~D" patch-index) :keyword)))))
              (push (make-instance 'profile-layer
                                   :name name :priority priority
                                   :source (getf spec :source)
                                   :values (copy-tree (getf spec :values)))
                    layers)
              (incf priority)))))
      (let ((patch-paths '())
            (patch-number 0))
        (dolist (patch patches)
          (incf patch-number)
          (let ((entry (%load-patch-file-as-entry patch cwd)))
            (setf patch-paths (append patch-paths (list (getf entry :source))))
            (push (make-instance 'profile-layer
                                 :name (intern (format nil "PATCH-OVERLAY-~D" patch-number)
                                               :keyword)
                                 :priority priority
                                 :source (getf entry :source)
                                 :values (copy-tree (getf entry :values)))
                  layers)
            (incf priority)))
        (let* ((ordered (nreverse layers))
               (effective
                 (resolve-config-layers
                  (default-config-schema-registry) :profile ordered
                  :allow-control-p nil
                  :validate-children nil
                  :error-function #'%profile-schema-error
                  :description "profile"
                  :effective-source "effective profile")))
          (make-instance 'profile-composition
                         :layers ordered
                         :effective effective
                         :path profile-true
                         :base-directory profile-base
                         :name composition-name
                         :patch-paths patch-paths))))))


(defun profile-composition-dump (composition)
  "Return a safe deterministic dump of COMPOSITION layers and effective values."
  (check-type composition profile-composition)
  (list :profile (and (profile-composition-path composition)
                      (namestring (profile-composition-path composition)))
        :base-directory (namestring (profile-composition-base-directory composition))
        :composition (profile-composition-name composition)
        :patches (copy-list (profile-composition-patch-paths composition))
        :layers (mapcar (lambda (layer)
                          (list :name (profile-layer-name layer)
                                :priority (profile-layer-priority layer)
                                :source (profile-layer-source layer)
                                :values (profile-layer-values layer)))
                        (profile-composition-layers composition))
        :effective (profile-composition-effective composition)))

(defun default-profile-config-dump (&key (composition :headless))
  "Return the shipped default profile composition dump."
  (profile-composition-dump (compose-profile :composition composition)))

(defun profile-config-schema ()
  "Return a safe schema report derived from the shared configuration registry."
  (let ((registry (default-config-schema-registry)))
    (list
     :schema-version (ailh-config:config-schema-version)
     :profile
     (append (config-schema-domain-plists registry :profile-management)
             (config-schema-domain-plists registry :profile-control))
     :runtime (runtime-config-schema)
     :bundles (runtime-bundle-definitions)
     :compositions
     (mapcar (lambda (entry)
               (list :name (getf entry :name)
                     :description (getf entry :description)
                     :values (copy-tree (getf entry :values))))
             +shipped-profile-compositions+)
     :domains (config-schema-domain-names registry))))

(defun profile-plugin-directories (composition)
  "Return configured plugin directories resolved against COMPOSITION's base."
  (check-type composition profile-composition)
  (let* ((effective (profile-composition-effective composition))
         (base (profile-composition-base-directory composition))
         (single (getf effective :plugin-directory))
         (multiple (getf effective :plugin-directories))
         (directories '()))
    (when single
      (setf directories
            (append directories
                    (list (profile-directory-value single base)))))
    (dolist (directory multiple)
      (setf directories
            (append directories
                    (list (profile-directory-value directory base)))))
    directories))