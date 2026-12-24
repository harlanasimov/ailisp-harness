(in-package #:ailh-boot)

(defparameter +bootstrap-default-bundles+
  '(:builtin-tools :workspace-instructions :orchestration :mcp :lsp)
  "Default bundle ids used when a caller does not supply runtime-specific defaults.")

(defparameter +bootstrap-profile-control-keys+
  '(:extends :patches)
  "Profile keys that control composition and are removed from effective values.")

(defparameter +shipped-bootstrap-compositions+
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

(defclass bootstrap-profile ()
  ((layers :initarg :layers :reader %bootstrap-profile-layers)
   (effective :initarg :effective :reader %bootstrap-profile-effective)
   (path :initarg :path :initform nil :reader bootstrap-profile-path)
   (base-directory :initarg :base-directory
                   :reader bootstrap-profile-base-directory)
   (name :initarg :name :reader bootstrap-profile-name)
   (patch-paths :initarg :patch-paths :initform '()
                :reader bootstrap-profile-patch-paths)
   (plugin-tree :initarg :plugin-tree :initform nil
                :reader %bootstrap-profile-plugin-tree)
   (plugin-tree-explicit-p :initarg :plugin-tree-explicit-p
                           :initform nil
                           :reader %bootstrap-profile-plugin-tree-explicit-p)
   (deprecations :initarg :deprecations :initform nil
                 :reader %bootstrap-profile-deprecations))
  (:documentation "Resolved layered bootstrap profile with effective values and provenance."))

(defmethod kernel-configuration-p ((profile bootstrap-profile))
  (declare (ignore profile))
  t)

(defmethod kernel-configuration-dump ((profile bootstrap-profile))
  (let ((dump (bootstrap-profile-dump profile)))
    (list :layers (getf dump :layers)
          :effective (getf dump :effective)
          :plugin-tree (getf dump :plugin-tree)
          :schema (bootstrap-profile-schema))))

(defun bootstrap-profile-p (value)
  "Return true when VALUE is a BOOTSTRAP-PROFILE."
  (typep value 'bootstrap-profile))

(defun bootstrap-profile-layers (profile)
  "Return the ordered layers of PROFILE."
  (check-type profile bootstrap-profile)
  (copy-list (%bootstrap-profile-layers profile)))

(defun bootstrap-profile-effective (profile)
  "Return a fresh copy of PROFILE's effective plist."
  (check-type profile bootstrap-profile)
  (copy-tree (%bootstrap-profile-effective profile)))

(defun bootstrap-profile-plugin-tree (profile)
  "Return a detached copy of PROFILE's effective plugin tree."
  (check-type profile bootstrap-profile)
  (copy-tree (%bootstrap-profile-plugin-tree profile)))

(defun bootstrap-profile-plugin-tree-explicit-p (profile)
  "Return true when PROFILE explicitly configured plugin rows or plugin bundles."
  (check-type profile bootstrap-profile)
  (not (null (%bootstrap-profile-plugin-tree-explicit-p profile))))

(defun bootstrap-profile-deprecations (profile)
  "Return deprecation diagnostics detected while composing PROFILE layers."
  (check-type profile bootstrap-profile)
  (copy-tree (%bootstrap-profile-deprecations profile)))

(defun shipped-bootstrap-compositions ()
  "Return shipped profile composition definitions as fresh plists."
  (mapcar (lambda (entry)
            (list :name (getf entry :name)
                  :description (getf entry :description)
                  :values (copy-tree (getf entry :values))))
          +shipped-bootstrap-compositions+))

(defun bootstrap-profile-names ()
  "Return the names of available shipped profile compositions."
  (mapcar (lambda (entry) (getf entry :name))
          +shipped-bootstrap-compositions+))

(defun %bootstrap-profile-error (format-control &rest arguments)
  (error 'invalid-bootstrap-profile
         :reason (apply #'format nil format-control arguments)))

(defun %bootstrap-schema-error (control &rest arguments)
  (let ((context (config-current-error-context)))
    (error 'invalid-bootstrap-profile
           :reason (apply #'format nil control arguments)
           :layer (getf context :layer)
           :key (getf context :key)
           :source (getf context :source))))

(defun %bootstrap-configuration-error (condition)
  (let ((context (config-current-error-context)))
    (error 'invalid-bootstrap-profile
           :reason (config-error-reason condition)
           :layer (getf context :layer)
           :key (getf context :key)
           :source (getf context :source))))

(defun %bootstrap-active-schema-domain (requested)
  (or requested
      (when (member :profile
                    (config-schema-domain-names
                     (default-config-schema-registry))
                    :test #'eq)
        :profile)))

(defun read-safe-bootstrap-profile-file (pathname)
  "Read one safe S-expression property list from PATHNAME without evaluation."
  (let ((source (merge-pathnames pathname)))
    (handler-case
        (read-safe-config-sexp-file source :package '#:common-lisp-user)
      (invalid-configuration (condition)
        (error 'invalid-bootstrap-profile
               :reason (config-error-reason condition)
               :layer :profile
               :source (namestring source))))))

(defun default-bootstrap-profile-path ()
  "Return the preferred per-user bootstrap profile path."
  (merge-pathnames "profile.sexp"
                   (user-config-directory "ailisp-harness")))

(defun default-bootstrap-profile-paths ()
  "Return candidate per-user bootstrap profile paths in priority order."
  (mapcar (lambda (directory)
            (merge-pathnames "profile.sexp" directory))
          (user-config-directories "ailisp-harness")))

(defun %normalize-bootstrap-name (value &optional (kind "composition"))
  (cond
    ((keywordp value) value)
    ((and (stringp value) (plusp (length value)))
     (intern (string-upcase (substitute #\- #\_ value)) :keyword))
    ((and (symbolp value) value)
     (intern (string-upcase (substitute #\- #\_ (symbol-name value))) :keyword))
    (t (%bootstrap-profile-error
        "Profile ~A name must be a keyword, symbol, or non-empty string, got ~S."
        kind value))))

(defun %shipped-composition-entry (name)
  (let ((keyword (%normalize-bootstrap-name name)))
    (or (find keyword +shipped-bootstrap-compositions+
              :key (lambda (entry) (getf entry :name))
              :test #'eq)
        (%bootstrap-profile-error
         "Unknown profile composition ~S; expected one of ~{~S~^, ~}."
         name (bootstrap-profile-names)))))

(defun %safe-bootstrap-plist-p (plist)
  (and (config-proper-plist-p plist)
       (config-safe-value-p plist)
       (loop for (key nil) on plist by #'cddr
             always (keywordp key))))

(defun validate-bootstrap-profile-plist
    (plist &key (allow-control-keys t) (source nil)
                  (layer :profile) (schema-domain nil))
  "Validate PLIST for safe bootstrap profile values and return PLIST.

When a schema domain is available (default :PROFILE when registered), use the
foundation configuration validation; otherwise enforce safe proper plist data."
  (unless (%safe-bootstrap-plist-p plist)
    (error 'invalid-bootstrap-profile
           :reason (format nil "Bootstrap profile layer~@[ ~A~] must be a safe property list."
                           source)
           :layer layer
           :source source))
  (let ((domain (%bootstrap-active-schema-domain schema-domain)))
    (when domain
      (handler-case
          (validate-config-plist
           (default-config-schema-registry) domain plist
           :allow-control-p allow-control-keys
           :validate-children nil
           :description "profile"
           :layer layer
           :source source
           :error-function #'%bootstrap-schema-error)
        (invalid-configuration (condition)
          (%bootstrap-configuration-error condition)))))
  plist)

(defun %bootstrap-resolve-path-value (value base)
  (handler-case
      (config-resolve-pathname value base)
    (invalid-configuration (condition)
      (%bootstrap-profile-error "~A" (config-error-reason condition)))))

(defun resolve-bootstrap-profile-directory (value base)
  "Resolve a bootstrap profile path VALUE against BASE as a directory pathname."
  (unless (or (stringp value) (pathnamep value))
    (%bootstrap-profile-error
     "Bootstrap profile directory must be a string or pathname, got ~S." value))
  (handler-case
      (config-resolve-pathname value base :directory t)
    (invalid-configuration (condition)
      (%bootstrap-profile-error "Invalid bootstrap profile directory ~S: ~A"
                                value (config-error-reason condition)))))

(defun %strip-bootstrap-composition-keys (plist)
  (let ((result '()))
    (loop for (key value) on plist by #'cddr
          unless (or (member key +bootstrap-profile-control-keys+ :test #'eq)
                     (eq key :composition))
            do (setf result (config-plist-set result key (copy-tree value))))
    result))

(defun %load-bootstrap-patch-file-as-entry (pathname base &key schema-domain)
  (let* ((resolved (%bootstrap-resolve-path-value pathname base))
         (true (handler-case (truename resolved)
                 (error ()
                   (%bootstrap-profile-error
                    "Patch file ~A does not exist." resolved))))
         (form (read-safe-bootstrap-profile-file true)))
    (validate-bootstrap-profile-plist form
                                      :allow-control-keys nil
                                      :source (namestring true)
                                      :layer :patch
                                      :schema-domain schema-domain)
    (list :kind :patch :source (namestring true) :values (copy-tree form))))

(defun %load-bootstrap-profile-chain (pathname visited depth schema-domain)
  (when (> depth 16)
    (%bootstrap-profile-error "Profile :EXTENDS nesting exceeds depth 16."))
  (let ((resolved (merge-pathnames pathname)))
    (let ((true (handler-case (truename resolved)
                  (error ()
                    (%bootstrap-profile-error
                     "Profile file ~A does not exist." resolved)))))
      (let ((key (namestring true)))
        (when (gethash key visited)
          (%bootstrap-profile-error "Cyclic profile :EXTENDS reference ~A." key))
        (setf (gethash key visited) t)
        (unwind-protect
             (let* ((form (validate-bootstrap-profile-plist
                           (read-safe-bootstrap-profile-file true)
                           :allow-control-keys t
                           :source (namestring true)
                           :schema-domain schema-domain))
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
                     (%load-bootstrap-profile-chain
                      (%bootstrap-resolve-path-value parent base)
                      visited (1+ depth) schema-domain)
                   (setf layers (append layers parent-layers))
                   (unless parent-composition
                     (setf parent-composition parent-comp))))
               (setf layers
                     (append layers
                             (list (list :kind :profile
                                         :source (namestring true)
                                         :values
                                         (%strip-bootstrap-composition-keys form)))))
               (dolist (patch (getf form :patches))
                 (setf layers
                       (append layers
                               (list (%load-bootstrap-patch-file-as-entry
                                      patch base :schema-domain schema-domain)))))
               (values layers (or (getf form :composition) parent-composition) true))
          (remhash key visited))))))

(defun %bootstrap-merge-plists (base overlay)
  (let ((result (copy-list base)))
    (loop for (key value) on overlay by #'cddr
          do (let* ((existing (when (loop for tail on result by #'cddr
                                          thereis (eq (car tail) key))
                               (getf result key)))
                    (merged
                      (if (and existing value
                               (config-proper-plist-p existing)
                               (config-proper-plist-p value))
                          (%bootstrap-merge-plists existing value)
                          (copy-tree value))))
               (setf result (config-plist-set result key merged))))
    result))

(defun %bootstrap-resolve-effective (ordered schema-domain)
  (let ((domain (%bootstrap-active-schema-domain schema-domain)))
    (if domain
        (handler-case
            (resolve-config-layers
             (default-config-schema-registry) domain ordered
             :allow-control-p nil
             :validate-children nil
             :error-function #'%bootstrap-schema-error
             :description "profile"
             :effective-source "effective profile")
          (invalid-configuration (condition)
            (%bootstrap-configuration-error condition)))
        (let ((effective '()))
          (dolist (layer ordered effective)
            (setf effective
                  (%bootstrap-merge-plists
                   effective
                   (config-layer-values layer))))))))

(defun %bootstrap-profile-layer (name priority source values)
  (make-instance 'config-layer
                 :name name
                 :priority priority
                 :source source
                 :values (copy-tree values)))

(defun compose-bootstrap-profile
    (&key profile-path patches composition
          (base-directory (uiop:getcwd))
          (default-bundles +bootstrap-default-bundles+)
          core-catalog
          schema-domain)
  "Compose shipped defaults, composition, profile chain, and patch overlays.

Returns a validated BOOTSTRAP-PROFILE. PROFILE-PATH may be NIL.
Bundles/patches are resolved against BASE-DIRECTORY. Composition selection
comes from COMPOSITION, then profile :COMPOSITION, then :HEADLESS."
  (let* ((cwd (uiop:ensure-directory-pathname base-directory))
         (effective-schema-domain (%bootstrap-active-schema-domain schema-domain))
         (core-catalog (or core-catalog (default-core-plugin-catalog)))
         (default-plugin-bundles
           (core-plugin-catalog-default-bundle-ids core-catalog))
         (profile-true nil)
         (profile-base cwd)
         (file-layers '())
         (profile-composition-name nil))
    (when profile-path
      (let* ((resolved (%bootstrap-resolve-path-value profile-path cwd)))
        (setf profile-true
              (handler-case (truename resolved)
                (error ()
                  (%bootstrap-profile-error
                   "Profile file ~A does not exist." resolved))))
        (setf profile-base (uiop:pathname-directory-pathname profile-true))
        (multiple-value-bind (layers advertised)
            (%load-bootstrap-profile-chain
             profile-true (make-hash-table :test #'equal) 0
             effective-schema-domain)
          (setf file-layers layers
                profile-composition-name advertised))))
    (let* ((requested (or composition profile-composition-name :headless))
           (entry (%shipped-composition-entry requested))
           (composition-name (getf entry :name))
           (layers '())
           (priority 0)
           (defaults (append
                      (list :id "default"
                            :max-turns 24
                            :sandbox-mode :workspace-write
                            :approval-policy :ask
                            :allow-network-p nil)
                      (when default-bundles
                        (list :bundles (copy-list default-bundles)))
                      (list :disabled-bundles nil)
                      (list :plugin-bundles (copy-list default-plugin-bundles)))))
      (push (%bootstrap-profile-layer :defaults priority "shipped defaults" defaults)
            layers)
      (setf priority 5)
      (push (%bootstrap-profile-layer
             :composition priority
             (format nil "shipped composition ~(~A~)" composition-name)
             (getf entry :values))
            layers)
      (setf priority 10)
      (let ((profile-count 0)
            (patch-count 0)
            (profile-index 0)
            (patch-index 0))
        (dolist (spec file-layers)
          (case (getf spec :kind)
            (:profile (incf profile-count))
            (:patch (incf patch-count))))
        (dolist (spec file-layers)
          (let* ((kind (getf spec :kind))
                 (name (if (eq kind :profile)
                           (progn
                             (incf profile-index)
                             (if (= profile-index profile-count)
                                 :profile
                                 (intern (format nil "PROFILE-PARENT-~D"
                                                 profile-index)
                                         :keyword)))
                           (progn
                             (incf patch-index)
                             (intern (format nil "PATCH-~D" patch-index) :keyword)))))
            (push (%bootstrap-profile-layer
                   name priority (getf spec :source) (getf spec :values))
                  layers)
            (incf priority))))
      (let ((patch-paths '())
            (patch-number 0))
        (dolist (patch patches)
          (incf patch-number)
          (let ((entry (%load-bootstrap-patch-file-as-entry
                        patch cwd :schema-domain effective-schema-domain)))
            (setf patch-paths (append patch-paths (list (getf entry :source))))
            (push (%bootstrap-profile-layer
                   (intern (format nil "PATCH-OVERLAY-~D" patch-number) :keyword)
                   priority (getf entry :source) (getf entry :values))
                  layers)
            (incf priority)))
        (let* ((ordered (nreverse layers))
               (effective (%bootstrap-resolve-effective
                           ordered effective-schema-domain))
               (plugin-tree (compose-bootstrap-plugin-tree
                             ordered :catalog core-catalog))
               (effective
                 (let ((result (copy-tree effective)))
                   (setf result (config-plist-set
                                 result :plugins
                                 (bootstrap-plugin-tree-effective-plugin-rows
                                  plugin-tree)))
                   (setf result (config-plist-set
                                 result :plugin-bundles
                                 (copy-list (getf plugin-tree :plugin-bundles))))
                   (setf result (config-plist-set
                                 result :disabled-plugin-bundles
                                 (copy-list
                                  (getf plugin-tree :disabled-plugin-bundles))))
                   (setf result (config-plist-set
                                 result :trusted-plugins
                                 (copy-list
                                  (getf plugin-tree :trusted-plugins))))
                   result))
               (explicit-p
                 (some (lambda (layer)
                         (and (not (eq (config-layer-name layer) :defaults))
                              (let ((values (config-layer-values layer)))
                                (some (lambda (key)
                                        (config-plist-key-p values key))
                                      +bootstrap-plugin-tree-layer-keys+))))
                       ordered)))
          (make-instance 'bootstrap-profile
                         :layers ordered
                         :effective effective
                         :path profile-true
                         :base-directory profile-base
                         :name composition-name
                         :patch-paths patch-paths
                         :plugin-tree plugin-tree
                         :plugin-tree-explicit-p explicit-p
                         :deprecations
                         (%bootstrap-normalize-deprecation-warnings
                          (%bootstrap-layer-profile-deprecations ordered))))))))

(defun bootstrap-profile-dump (profile)
  "Return a safe deterministic dump of PROFILE layers and effective values."
  (check-type profile bootstrap-profile)
  (list :profile (and (bootstrap-profile-path profile)
                      (namestring (bootstrap-profile-path profile)))
        :base-directory (namestring (bootstrap-profile-base-directory profile))
        :composition (bootstrap-profile-name profile)
        :patches (copy-list (bootstrap-profile-patch-paths profile))
        :layers (mapcar (lambda (layer)
                          (list :name (config-layer-name layer)
                                :priority (config-layer-priority layer)
                                :source (config-layer-source layer)
                                :values (copy-tree (config-layer-values layer))))
                        (bootstrap-profile-layers profile))
        :plugin-tree (bootstrap-profile-plugin-tree profile)
        :effective (bootstrap-profile-effective profile)
        :deprecations (bootstrap-profile-deprecations profile)))

(defun bootstrap-profile-plugin-directories (profile)
  "Return configured plugin directories resolved against PROFILE's base."
  (check-type profile bootstrap-profile)
  (let* ((effective (bootstrap-profile-effective profile))
         (base (bootstrap-profile-base-directory profile))
         (single (getf effective :plugin-directory))
         (multiple (getf effective :plugin-directories))
         (directories '()))
    (when single
      (setf directories
            (append directories
                    (list (resolve-bootstrap-profile-directory single base)))))
    (dolist (directory multiple)
      (setf directories
            (append directories
                    (list (resolve-bootstrap-profile-directory directory base)))))
    directories))

(defun bootstrap-profile-schema ()
  "Return a capability-free schema summary for bootstrap profile composition."
  (let ((registry (default-config-schema-registry)))
    (list :schema-version (config-schema-version)
          :domains (config-schema-domain-names registry)
          :compositions
          (mapcar (lambda (entry)
                    (list :name (getf entry :name)
                          :description (getf entry :description)
                          :values (copy-tree (getf entry :values))))
                  +shipped-bootstrap-compositions+)
          :plugin-bundles
          (core-plugin-catalog-bundles (default-core-plugin-catalog)))))
