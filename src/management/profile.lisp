(in-package #:lisp-harness.management)

;;; Layered profile composition: shipped defaults, composition, profiles, patches

(defparameter +management-profile-keys+
  '(:id :session-directory :plugin-directory :plugin-directories
    :start-plugins :providers :provider-id :model :system-prompt
    :max-turns :auth-token :composition :model-routes)
  "Non-runtime keys accepted in composed headless profiles.")

(defparameter +profile-composition-control-keys+
  '(:extends :patches)
  "Profile keys that control composition and are not passed to runtime config.")

(defparameter +profile-keys+
  (append +management-profile-keys+
          +profile-composition-control-keys+
          +runtime-profile-keys+)
  "All keys accepted in a profile layer or explicit patch overlay.")

(defparameter +shipped-profile-compositions+
  (list
   (list :name :headless
         :description "Non-interactive CLI profile (workspace-write, interactive approval prompt)."
         :values (list :max-turns 8
                       :sandbox-mode :workspace-write
                       :approval-policy :ask))
   (list :name :tui
         :description "Interactive TUI profile with a larger default turn budget."
         :values (list :max-turns 12
                       :sandbox-mode :workspace-write
                       :approval-policy :ask))
   (list :name :serve
         :description "Long-lived control server profile (read-only sandbox, fail-closed approval)."
         :values (list :max-turns 8
                       :sandbox-mode :read-only
                       :approval-policy :never)))
  "Shipped profile compositions selectable with --composition or :composition.")

(defclass <profile-layer> ()
  ((name :initarg :name :reader profile-layer-name)
   (priority :initarg :priority :reader profile-layer-priority)
   (source :initarg :source :reader profile-layer-source)
   (values :initarg :values :reader %profile-layer-values))
  (:documentation "One ordered safe profile configuration layer."))

(defun profile-layer-values (layer)
  (check-type layer <profile-layer>)
  (copy-tree (%profile-layer-values layer)))

(defclass <profile-composition> ()
  ((layers :initarg :layers :reader %profile-layers)
   (effective :initarg :effective :reader %profile-effective)
   (path :initarg :path :initform nil :reader profile-composition-path)
   (base-directory :initarg :base-directory
                   :reader profile-composition-base-directory)
   (name :initarg :name :reader profile-composition-name)
   (patch-paths :initarg :patch-paths :initform '()
                :reader profile-composition-patch-paths))
  (:documentation "Resolved layered profile with effective plist and provenance."))

(defun profile-composition-layers (composition)
  (check-type composition <profile-composition>)
  (copy-list (%profile-layers composition)))

(defun profile-composition-effective (composition)
  (check-type composition <profile-composition>)
  (copy-tree (%profile-effective composition)))

(defun shipped-profile-compositions ()
  "Return shipped profile composition definitions as fresh plists."
  (mapcar (lambda (entry)
            (list :name (getf entry :name)
                  :description (getf entry :description)
                  :values (copy-tree (getf entry :values))))
          +shipped-profile-compositions+))

(defun profile-composition-names ()
  (mapcar (lambda (entry) (getf entry :name))
          +shipped-profile-compositions+))

(defun %profile-error (format-control &rest arguments)
  (error 'invalid-management-profile
         :reason (apply #'format nil format-control arguments)))

(defun %profile-safe-p (value)
  (let ((seen (make-hash-table :test #'eq)))
    (labels ((walk (node depth)
               (when (> depth 32) (return-from walk nil))
               (cond
                 ((or (null node) (eq node t)) t)
                 ((keywordp node) t)
                 ((stringp node) (<= (length node) 1048576))
                 ((numberp node) (realp node))
                 ((pathnamep node) t)
                 ((consp node)
                  (let ((current node))
                    (loop
                      (cond
                        ((not (consp current))
                         (return (walk current depth)))
                        ((> depth 32) (return nil))
                        ((gethash current seen) (return nil))
                        (t
                         (setf (gethash current seen) t)
                         (unless (walk (car current) (1+ depth))
                           (return nil))
                         (setf current (cdr current)))))))
                 (t nil))))
      (walk value 0))))

(defun read-safe-profile-file (pathname)
  "Read one safe S-expression property list from PATHNAME without evaluation."
  (let ((source (merge-pathnames pathname)))
    (handler-case
        (with-open-file (stream source :direction :input :external-format :utf-8)
          (with-standard-io-syntax
            (let ((*read-eval* nil)
                  (*package* (find-package '#:common-lisp-user))
                  (*readtable* (copy-readtable nil))
                  (eof (gensym "EOF")))
              (let ((form (read stream nil eof)))
                (when (eq form eof)
                  (%profile-error "Profile layer file ~A is empty." source))
                (unless (eq (read stream nil eof) eof)
                  (%profile-error "Profile layer file ~A contains trailing data." source))
                form))))
      (invalid-management-profile (condition) (error condition))
      (error (condition)
        (%profile-error "Could not read profile layer ~A: ~A" source condition)))))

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

(defun validate-profile-plist (plist &key (allow-control-keys t) (source nil))
  "Validate PLIST keys/safety and return PLIST."
  (unless (and (%profile-safe-p plist)
               (listp plist)
               (evenp (length plist)))
    (%profile-error "Profile layer~@[ ~A~] must be a safe property list." source))
  (let ((seen '())
        (allowed +profile-keys+))
    (loop for (key value) on plist by #'cddr
          do (unless (keywordp key)
               (%profile-error "Profile key ~S must be a keyword~@[ (~A)~]." key source))
             (when (and (member key +profile-composition-control-keys+ :test #'eq)
                        (not allow-control-keys))
               (%profile-error "Profile patch~@[ ~A~] cannot use control key ~S." source key))
             (unless (member key allowed :test #'eq)
               (%profile-error "Unknown profile key ~S~@[ in ~A~]." key source))
             (when (member key seen :test #'eq)
               (%profile-error "Duplicate profile key ~S~@[ in ~A~]." key source))
             (push key seen)
             (case key
               (:start-plugins
                (unless (member value '(t nil))
                  (%profile-error "Profile :START-PLUGINS must be T or NIL~@[ in ~A~]."
                                  source)))
               (:max-turns
                (unless (and (integerp value) (plusp value))
                  (%profile-error "Profile :MAX-TURNS must be a positive integer~@[ in ~A~]."
                                  source)))
               (:providers
                (unless (or (null value) (listp value))
                  (%profile-error "Profile :PROVIDERS must be a list~@[ in ~A~]." source)))
               (:model-routes
                (unless (or (null value) (listp value))
                  (%profile-error "Profile :MODEL-ROUTES must be a list~@[ in ~A~]." source)))
               (:plugin-directory
                (unless (or (null value) (stringp value) (pathnamep value))
                  (%profile-error "Profile :PLUGIN-DIRECTORY must be a path or NIL~@[ in ~A~]."
                                  source)))
               (:plugin-directories
                (unless (and (listp value)
                             (every (lambda (item)
                                      (or (stringp item) (pathnamep item)))
                                    value))
                  (%profile-error "Profile :PLUGIN-DIRECTORIES must be a list of paths~@[ in ~A~]."
                                  source)))
               (:extends
                (unless (or (and (stringp value) (plusp (length value)))
                            (pathnamep value)
                            (and (listp value)
                                 value
                                 (every (lambda (item)
                                          (or (and (stringp item)
                                                   (plusp (length item)))
                                              (pathnamep item)))
                                        value)))
                  (%profile-error "Profile :EXTENDS must be a path or non-empty list of paths~@[ in ~A~]."
                                  source)))
               (:patches
                (unless (and (listp value)
                             (every (lambda (item)
                                      (or (and (stringp item)
                                               (plusp (length item)))
                                          (pathnamep item)))
                                    value))
                  (%profile-error "Profile :PATCHES must be a list of paths~@[ in ~A~]."
                                  source)))
               (:composition
                (unless (or (keywordp value)
                            (and (stringp value) (plusp (length value)))
                            (and (symbolp value) value))
                  (%profile-error "Profile :COMPOSITION must be a name~@[ in ~A~]."
                                  source))))))
  plist)

(defun %resolve-path-value (value base)
  (let* ((raw (if (pathnamep value) value (pathname value))))
    (if (eq :absolute (first (pathname-directory raw)))
        raw
        (merge-pathnames raw (uiop:ensure-directory-pathname base)))))

(defun profile-directory-value (value base)
  "Resolve a profile path VALUE against BASE as a directory pathname."
  (unless (or (stringp value) (pathnamep value))
    (%profile-error "Profile directory must be a string or pathname, got ~S." value))
  (handler-case
      (uiop:ensure-directory-pathname (%resolve-path-value value base))
    (error (condition)
      (%profile-error "Invalid profile directory ~S: ~A" value condition))))

(defun %plist-has-key-p (plist key)
  (loop for (candidate nil) on plist by #'cddr
        thereis (eq candidate key)))

(defun %plist-set (plist key value)
  (let ((copied (copy-list plist)))
    (loop for tail on copied by #'cddr
          when (eq (car tail) key)
            do (setf (cadr tail) value)
               (return-from %plist-set copied))
    (append copied (list key value))))

(defun %plist-merge (base overlay)
  (let ((result (copy-list base)))
    (loop for (key value) on overlay by #'cddr
          do (setf result (%plist-set result key value)))
    result))

(defun %merge-layer-values (base overlay)
  (let ((result (copy-list base)))
    (loop for (key value) on overlay by #'cddr
          do (let ((existing (when (%plist-has-key-p result key)
                               (getf result key))))
               (setf result
                     (%plist-set
                      result key
                      (if (and (member key '(:context :web) :test #'eq)
                               (listp existing) existing
                               (listp value) value)
                          (%plist-merge existing value)
                          (copy-tree value))))))
    result))

(defun %strip-composition-keys (plist)
  (let ((result '()))
    (loop for (key value) on plist by #'cddr
          unless (or (member key +profile-composition-control-keys+ :test #'eq)
                     (eq key :composition))
            do (setf result (%plist-set result key (copy-tree value))))
    result))

(defun %load-patch-file-as-entry (pathname base)
  (let* ((resolved (%resolve-path-value pathname base))
         (true (handler-case (truename resolved)
                 (error ()
                   (%profile-error "Patch file ~A does not exist." resolved))))
         (form (read-safe-profile-file true)))
    (validate-profile-plist form :allow-control-keys nil :source (namestring true))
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
:HEADLESS. Returns a validated <PROFILE-COMPOSITION>."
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
                           :max-turns 8
                           :sandbox-mode :workspace-write
                           :approval-policy :ask
                           :allow-network-p nil
                           :bundles (copy-list +runtime-default-bundles+)
                           :disabled-bundles nil)))
      (push (make-instance '<profile-layer>
                           :name :defaults :priority priority
                           :source "shipped defaults"
                           :values defaults)
            layers)
      (setf priority 5)
      (push (make-instance '<profile-layer>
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
              (push (make-instance '<profile-layer>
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
            (push (make-instance '<profile-layer>
                                 :name (intern (format nil "PATCH-OVERLAY-~D" patch-number)
                                               :keyword)
                                 :priority priority
                                 :source (getf entry :source)
                                 :values (copy-tree (getf entry :values)))
                  layers)
            (incf priority)))
        (let* ((ordered (nreverse layers))
               (effective '()))
          (dolist (layer ordered)
            (setf effective (%merge-layer-values
                             effective (profile-layer-values layer))))
          (validate-profile-plist effective :allow-control-keys nil
                                  :source "effective profile")
          (make-instance '<profile-composition>
                         :layers ordered
                         :effective effective
                         :path profile-true
                         :base-directory profile-base
                         :name composition-name
                         :patch-paths patch-paths))))))


(defun profile-composition-dump (composition)
  "Return a safe deterministic dump of COMPOSITION layers and effective values."
  (check-type composition <profile-composition>)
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
  "Return a safe schema report for profile layers, runtime config, and bundles."
  (list
   :profile
   (list
    (list :key :id :type "string" :description "Profile identifier.")
    (list :key :composition :type ":headless | :tui | :serve"
          :description "Shipped profile composition layer.")
    (list :key :extends :type "path or list of paths"
          :description "Parent safe profile file(s), loaded before this profile.")
    (list :key :patches :type "list of paths"
          :description "Patch overlay files applied after this profile.")
    (list :key :session-directory :type "directory path or NIL")
    (list :key :plugin-directory :type "directory path or NIL")
    (list :key :plugin-directories :type "list of directory paths")
    (list :key :start-plugins :type "boolean" :default nil)
    (list :key :providers :type "list of provider config plists")
    (list :key :model-routes :type "list of model route configuration plists"
          :description "Ordered provider/model fallback routes installed as routing providers.")
    (list :key :provider-id :type "symbol or NIL")
    (list :key :model :type "string or NIL")
    (list :key :system-prompt :type "string or NIL")
    (list :key :max-turns :type "positive integer" :default 8)
    (list :key :auth-token :type "string or NIL"))
   :runtime (runtime-config-schema)
   :bundles (runtime-bundle-definitions)
   :compositions
   (mapcar (lambda (entry)
             (list :name (getf entry :name)
                   :description (getf entry :description)
                   :values (copy-tree (getf entry :values))))
           +shipped-profile-compositions+)))

(defun profile-plugin-directories (composition)
  "Return configured plugin directories resolved against COMPOSITION's base."
  (check-type composition <profile-composition>)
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
