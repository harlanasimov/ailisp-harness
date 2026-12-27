(in-package #:ailh-boot)

(defparameter +bootstrap-plugin-row-keys+
  '(:id :plugin :config :disabled :replace :service-binding)
  "Supported keys in one profile plugin row.")

(defparameter +bootstrap-plugin-tree-layer-keys+
  '(:plugins :plugin-bundles :disabled-plugin-bundles)
  "Profile keys that contribute to the effective plugin tree.")

(defun %valid-dotted-version-p (value)
  (and (stringp value)
       (plusp (length value))
       (every (lambda (character)
                (or (digit-char-p character) (char= character #\.)))
              value)
       (let ((parts '())
             (start 0))
         (loop for index from 0 below (length value)
               when (char= (char value index) #\.)
                 do (push (subseq value start index) parts)
                    (setf start (1+ index)))
         (push (subseq value start) parts)
         (every (lambda (part) (plusp (length part))) parts))))

(defun %plugin-row-error (row-id reason &key layer key source)
  (let ((key (or key :plugins)))
    (error 'invalid-bootstrap-profile
           :reason (format nil "~@[Plugin row ~S: ~]~A" row-id reason)
           :code (when (member key
                               '(:plugin-bundles :disabled-plugin-bundles)
                               :test #'eq)
                   :bootstrap/bundle-error)
           :layer layer
           :key key
           :source source)))

(defun %normalize-trusted-plugin-ids (value layer source)
  (unless (or (null value) (listp value))
    (%plugin-row-error
     nil
     (format nil "Profile :TRUSTED-PLUGINS must be a list of plugin ids, got ~S."
             value)
     :layer layer :key :trusted-plugins :source source))
  (let ((seen '())
        (result '()))
    (dolist (raw value (nreverse result))
      (let ((normalized (%normalize-core-plugin-id raw)))
        (unless (and normalized (symbolp normalized))
          (%plugin-row-error
           nil
           (format nil "Profile :TRUSTED-PLUGINS entry ~S must be a non-nil symbol or non-empty string."
                   raw)
           :layer layer :key :trusted-plugins :source source))
        (when (member normalized seen :test #'eq)
          (%plugin-row-error
           nil
           (format nil "Duplicate :TRUSTED-PLUGINS entry ~S."
                   normalized)
           :layer layer :key :trusted-plugins :source source))
        (push normalized seen)
        (push normalized result)))))

(defun %collect-trusted-plugin-ids (layers)
  (let ((trusted '()))
    (dolist (layer layers (copy-list trusted))
      (let ((values (config-layer-values layer)))
        (when (config-plist-key-p values :trusted-plugins)
          (setf trusted
                (%normalize-trusted-plugin-ids
                 (getf values :trusted-plugins)
                 (config-layer-name layer)
                 (config-layer-source layer))))))))

(defun %normalize-plugin-row-id (value label row-id layer source)
  (let ((normalized (%normalize-core-plugin-id value)))
    (unless (and normalized (symbolp normalized))
      (%plugin-row-error row-id
                         (format nil "~A must be a non-nil symbol or non-empty string, got ~S."
                                 label value)
                         :layer layer :source source))
    normalized))

(defun %normalize-plugin-row-service-binding (value row-id layer source)
  (cond
    ((null value) nil)
    ((or (symbolp value) (and (stringp value) (plusp (length value))))
     (list :service (%normalize-plugin-row-id value "Plugin row :SERVICE-BINDING service"
                                              row-id layer source)
           :contract-version "1.0"
           :required t))
    ((and (listp value) (evenp (length value)))
     (let ((allowed '(:service :contract-version :required))
           (seen '()))
       (loop for (key nil) on value by #'cddr
             do (unless (member key allowed :test #'eq)
                  (%plugin-row-error row-id
                                     (format nil "Unknown plugin row :SERVICE-BINDING key ~S." key)
                                     :layer layer :source source))
                (when (member key seen :test #'eq)
                  (%plugin-row-error row-id
                                     (format nil "Duplicate plugin row :SERVICE-BINDING key ~S." key)
                                     :layer layer :source source))
                (push key seen)))
     (let* ((service (%normalize-plugin-row-id
                      (getf value :service)
                      "Plugin row :SERVICE-BINDING :SERVICE"
                      row-id layer source))
            (contract-version (let ((raw (getf value :contract-version "1.0")))
                                (unless (%valid-dotted-version-p raw)
                                  (%plugin-row-error
                                   row-id
                                   (format nil "Plugin row :SERVICE-BINDING :CONTRACT-VERSION must be a dotted numeric string, got ~S."
                                           raw)
                                   :layer layer :source source))
                                raw))
            (required (let ((raw (getf value :required t)))
                        (unless (member raw '(t nil) :test #'eq)
                          (%plugin-row-error
                           row-id
                           (format nil "Plugin row :SERVICE-BINDING :REQUIRED must be T or NIL, got ~S."
                                   raw)
                           :layer layer :source source))
                        raw)))
       (list :service service
             :contract-version contract-version
             :required (not (null required)))))
    (t
     (%plugin-row-error row-id
                        (format nil "Plugin row :SERVICE-BINDING must be NIL, a service id symbol, or a property list, got ~S."
                                value)
                        :layer layer :source source))))

(defun %normalize-profile-plugin-row
    (raw &key layer source existing-row-ids)
  "Validate RAW row and return a partial normalized row plist plus its row id.

Only supplied keys are present in the returned plist so higher layers can
override individual row fields. Unauthorized plugin identity changes are checked
during merge."
  (unless (and (listp raw) (evenp (length raw)) raw)
    (%plugin-row-error nil
                       (format nil "Plugin row must be a non-empty property list, got ~S."
                               raw)
                       :layer layer :source source))
  (let ((seen '()))
    (loop for (key nil) on raw by #'cddr
          do (unless (keywordp key)
               (%plugin-row-error nil
                                  (format nil "Plugin row key must be a keyword, got ~S."
                                          key)
                                  :layer layer :source source))
             (unless (member key +bootstrap-plugin-row-keys+ :test #'eq)
               (%plugin-row-error nil
                                  (format nil "Unknown plugin row key ~S." key)
                                  :layer layer :source source))
             (when (member key seen :test #'eq)
               (%plugin-row-error nil
                                  (format nil "Duplicate plugin row key ~S." key)
                                  :layer layer :source source))
             (push key seen)))
  (let* ((row-id (%normalize-plugin-row-id (getf raw :id) "Plugin row :ID"
                                           nil layer source))
         (normalized (list :id row-id)))
    (when (or (config-plist-key-p raw :plugin)
              (not (member row-id existing-row-ids :test #'eq)))
      (unless (config-plist-key-p raw :plugin)
        (%plugin-row-error
         row-id "Plugin row requires :PLUGIN for a new row."
         :layer layer :source source))
      (setf normalized
            (append normalized
                    (list :plugin
                          (%normalize-plugin-row-id
                           (getf raw :plugin)
                           "Plugin row :PLUGIN"
                           row-id layer source)))))
    (when (config-plist-key-p raw :config)
      (let ((config (getf raw :config)))
        (unless (or (null config)
                    (and (config-proper-plist-p config)
                         (config-safe-value-p config)
                         (loop for (key nil) on config by #'cddr
                               always (keywordp key))))
          (%plugin-row-error
           row-id
           (format nil "Plugin row :CONFIG must be NIL or a safe property list with keyword keys, got ~S."
                   config)
           :layer layer :source source))
        (setf normalized
              (append normalized (list :config (copy-tree config))))))
    (dolist (key '(:disabled :replace))
      (when (config-plist-key-p raw key)
        (let ((value (getf raw key)))
          (unless (member value '(t nil) :test #'eq)
            (%plugin-row-error
             row-id
             (format nil "Plugin row ~A must be T or NIL, got ~S." key value)
             :layer layer :source source))
          (setf normalized (append normalized (list key value))))))
    (when (config-plist-key-p raw :service-binding)
      (setf normalized
            (append normalized
                    (list :service-binding
                          (%normalize-plugin-row-service-binding
                           (getf raw :service-binding)
                           row-id layer source)))))
    (values normalized row-id)))

(defun %plugin-row-layer-source-entry (layer)
  (list :kind :layer
        :name (config-layer-name layer)
        :priority (config-layer-priority layer)
        :source (config-layer-source layer)))

(defun %plugin-row-bundle-source-entry (bundle-id)
  (list :kind :bundle :bundle bundle-id))

(defun %core-plugin-default-service-binding (catalog plugin-id)
  (let ((descriptor (core-plugin-catalog-find-descriptor catalog plugin-id)))
    (when descriptor
      (let ((contract (first (plugin-descriptor-provided-services descriptor))))
        (cond
          (contract
           (list :service (getf contract :id)
                 :contract-version (or (getf contract :version) "1.0")
                 :required t))
          ((let* ((name (symbol-name plugin-id))
                  (prefix "CORE/"))
             (and (>= (length name) (length prefix))
                  (string= prefix name :end2 (length prefix))))
           (list :service
                 (intern (subseq (symbol-name plugin-id) (length "CORE/")) :keyword)
                 :contract-version "1.0"
                 :required t))
          (t nil))))))

(defun %normalize-core-bundle-selection
    (raw-bundles catalog layer key source)
  (unless (listp raw-bundles)
    (%plugin-row-error
     nil
     (format nil "~A must be a list of core plugin bundle names, got ~S."
             key raw-bundles)
     :layer layer :key key :source source))
  (let ((known (core-plugin-catalog-bundle-ids catalog))
        (result '()))
    (dolist (raw raw-bundles)
      (let ((bundle-id (%normalize-core-bundle-id raw)))
        (unless (member bundle-id known :test #'eq)
          (%plugin-row-error
           nil
           (format nil "Unknown ~A ~S; expected one of ~{~S~^, ~}."
                   key raw known)
           :layer layer :key key :source source))
        (unless (member bundle-id result :test #'eq)
          (setf result (append result (list bundle-id))))))
    result))

(defun %core-plugin-bundle-rows
    (selected-bundles disabled-bundles catalog)
  (let ((rows '()))
    (dolist (bundle-id selected-bundles)
      (unless (member bundle-id disabled-bundles :test #'eq)
        (let ((bundle (core-plugin-catalog-bundle catalog bundle-id)))
          (unless bundle
            (error 'invalid-bootstrap-profile
                   :reason (format nil "Unknown core plugin bundle ~S." bundle-id)
                   :key :plugin-bundles))
          (dolist (plugin-id (getf bundle :plugin-ids))
            (let ((existing (find plugin-id rows
                                  :key (lambda (row) (getf row :plugin))
                                  :test #'eq)))
              (if existing
                  (setf (getf existing :bundles)
                        (append (getf existing :bundles) (list bundle-id))
                        (getf existing :sources)
                        (append (getf existing :sources)
                                (list (%plugin-row-bundle-source-entry bundle-id))))
                  (let ((descriptor (core-plugin-catalog-find-descriptor
                                     catalog plugin-id)))
                    (unless descriptor
                      (error 'invalid-bootstrap-profile
                             :reason (format nil "Core plugin bundle ~S references unknown plugin ~S."
                                             bundle-id plugin-id)
                             :key :plugin-bundles))
                    (setf rows
                          (append rows
                                  (list
                                   (list :id plugin-id
                                         :plugin plugin-id
                                         :bundles (list bundle-id)
                                         :sources
                                         (list (%plugin-row-bundle-source-entry
                                                bundle-id))
                                         :config nil
                                         :disabled nil
                                         :replace nil
                                         :service-binding
                                         (%core-plugin-default-service-binding
                                          catalog plugin-id))))))))))))
    rows))

(defun %merge-plugin-row-config (existing incoming)
  (cond
    ((null incoming) nil)
    ((and existing (config-proper-plist-p existing)
          (config-proper-plist-p incoming))
     (%bootstrap-merge-plists existing incoming))
    (t (copy-tree incoming))))

(defun %merge-plugin-row (existing partial layer)
  (let* ((row-id (getf existing :id))
         (old-plugin (getf existing :plugin))
         (new-plugin (getf partial :plugin))
         (plugin-changed-p (and new-plugin (not (eq new-plugin old-plugin))))
         (replace-supplied-p (config-plist-key-p partial :replace))
         (replace-value (getf partial :replace))
         (authorized-replace-p
           (or (getf existing :replace)
               (and replace-supplied-p replace-value))))
    (when (and plugin-changed-p (not authorized-replace-p))
      (%plugin-row-error
       row-id
       (format nil "Plugin row ~S changes :PLUGIN from ~S to ~S; set :REPLACE T to authorize replacing an existing row."
               row-id old-plugin new-plugin)
       :layer (config-layer-name layer)
       :source (config-layer-source layer)))
    (let ((merged (copy-tree existing)))
      (when new-plugin
        (setf (getf merged :plugin) new-plugin)
        (when plugin-changed-p
          (setf (getf merged :replace) t
                (getf merged :replaced-plugin) old-plugin)))
      (when (config-plist-key-p partial :config)
        (setf (getf merged :config)
              (%merge-plugin-row-config (getf merged :config)
                                        (getf partial :config))))
      (when (config-plist-key-p partial :disabled)
        (setf (getf merged :disabled) (getf partial :disabled)))
      (when (config-plist-key-p partial :replace)
        (setf (getf merged :replace) (getf partial :replace)))
      (when (config-plist-key-p partial :service-binding)
        (setf (getf merged :service-binding)
              (copy-tree (getf partial :service-binding))))
      (setf (getf merged :sources)
            (append (getf merged :sources)
                    (list (%plugin-row-layer-source-entry layer))))
      merged)))

(defun %row-last-layer-context (row)
  (let ((entry (find :layer (getf row :sources)
                     :key (lambda (source) (getf source :kind))
                     :test #'eq :from-end t)))
    (if entry
        (values (getf entry :name) (getf entry :source))
        (values :plugin-tree nil))))

(defun %finalize-plugin-row (row catalog)
  (let ((copy (copy-tree row)))
    (unless (config-plist-key-p copy :config)
      (setf (getf copy :config) nil))
    (unless (config-plist-key-p copy :disabled)
      (setf (getf copy :disabled) nil))
    (unless (config-plist-key-p copy :replace)
      (setf (getf copy :replace) nil))
    (unless (config-plist-key-p copy :service-binding)
      (setf (getf copy :service-binding)
            (%core-plugin-default-service-binding catalog
                                                  (getf copy :plugin))))
    (unless (config-plist-key-p copy :bundles)
      (setf (getf copy :bundles) '()))
    (unless (config-plist-key-p copy :sources)
      (setf (getf copy :sources) '()))
    (setf (getf copy :status)
          (if (getf copy :disabled) :disabled :enabled)
          (getf copy :active-p)
          (not (getf copy :disabled)))
    copy))

(defun %row-protected-service-contracts (row catalog)
  (let* ((binding (getf row :service-binding))
         (binding-id (and binding (getf binding :service)))
         (row-id (getf row :id))
         (plugin-id (getf row :plugin))
         (descriptor (core-plugin-catalog-find-descriptor catalog plugin-id))
         (row-descriptor (and row-id
                              (core-plugin-catalog-find-descriptor catalog row-id)))
         (service-ids
           (remove-duplicates
            (append (when binding-id (list binding-id))
                    (when descriptor
                      (mapcar (lambda (contract) (getf contract :id))
                              (plugin-descriptor-provided-services descriptor)))
                    (when (and row-descriptor
                               (not (eq row-descriptor descriptor)))
                      (mapcar (lambda (contract) (getf contract :id))
                              (plugin-descriptor-provided-services row-descriptor))))
            :test #'eq))
         (contracts '()))
    (dolist (service-id service-ids)
      (let ((protected (protected-service-contract service-id)))
        (when protected
          (setf contracts (append contracts (list protected))))))
    (values contracts descriptor)))

(defun %validate-plugin-tree-rows (rows catalog trusted-plugins)
  (let ((active-rows (remove-if-not (lambda (row) (getf row :active-p)) rows)))
    ;; One active row per plugin implementation id.
    (dolist (row active-rows)
      (let ((plugin-id (getf row :plugin)))
        (dolist (other active-rows)
          (when (and (not (eq other row))
                     (eq (getf other :plugin) plugin-id)
                     ;; compare positions in list to report one direction
                     (< (position row active-rows :test #'eq)
                        (position other active-rows :test #'eq)))
            (multiple-value-bind (layer source) (%row-last-layer-context row)
              (%plugin-row-error
               (getf row :id)
               (format nil "Plugin rows ~S and ~S both enable plugin ~S; disable or replace one row."
                       (getf row :id) (getf other :id) plugin-id)
               :layer layer :source source))))))
    ;; One active row per service binding.
    (dolist (row active-rows)
      (let* ((binding (getf row :service-binding))
             (service (and binding (getf binding :service))))
        (when service
          (dolist (other active-rows)
            (let ((other-binding (getf other :service-binding)))
              (when (and (not (eq other row))
                         other-binding
                         (eq (getf other-binding :service) service)
                         (< (position row active-rows :test #'eq)
                            (position other active-rows :test #'eq)))
                (multiple-value-bind (layer source) (%row-last-layer-context row)
                  (%plugin-row-error
                   (getf row :id)
                   (format nil "Plugin rows ~S and ~S both bind service ~S; disable or replace one row, or use the same row id with :REPLACE T."
                           (getf row :id) (getf other :id) service)
                   :layer layer :source source))))))))
    ;; Protected/trusted services require permission and explicit external trust.
    (dolist (row active-rows)
      (multiple-value-bind (contracts descriptor)
          (%row-protected-service-contracts row catalog)
        (let ((plugin-id (getf row :plugin))
              (row-id (getf row :id)))
          (dolist (contract contracts)
            (let ((service-id (getf contract :id))
                  (permission (getf contract :permission))
                  (external-p
                    (or (null descriptor)
                        (not (eq (plugin-descriptor-source-type descriptor)
                                 +plugin-source-type-built-in+)))))
              (when (and external-p
                         (not (member plugin-id trusted-plugins :test #'eq)))
                (multiple-value-bind (layer source)
                    (%row-last-layer-context row)
                  (%plugin-row-error
                   row-id
                   (format nil "External plugin ~S requires explicit profile :TRUSTED-PLUGINS authorization to provide or replace protected service ~S."
                           plugin-id service-id)
                   :layer layer :source source)))
              (when descriptor
                (unless (plugin-permission-satisfies-p
                         (plugin-descriptor-permissions descriptor)
                         permission)
                  (multiple-value-bind (layer source)
                      (%row-last-layer-context row)
                    (%plugin-row-error
                     row-id
                     (format nil "Plugin ~S lacks required permission ~S for protected service ~S."
                             plugin-id permission service-id)
                     :layer layer :source source)))))))))
    rows))

(defun compose-bootstrap-plugin-tree
    (layers &key (catalog (default-core-plugin-catalog))
                  (default-bundles :default))
  "Compose an effective plugin tree from ordered profile LAYERS.

LAYERS are config layers with already-normalized values. Bundle rows come from
CATALOG's selected core bundles unless DEFAULT-BUNDLES is a list (NIL disables
implicit default core bundles); explicit profile/patch rows are merged by row
id, preserving provenance and enforcing replacement authorization and
service-binding/plugin conflicts. Activation order is deliberately not encoded
in row order; the bootstrap host activates rows through kernel dependency and
service resolution."
  (check-type catalog core-plugin-catalog)
  (let ((selected-bundles
          (if (eq default-bundles :default)
              (core-plugin-catalog-default-bundle-ids catalog)
              (copy-list default-bundles)))
        (disabled-bundles '())
        (trusted-plugins (%collect-trusted-plugin-ids layers)))
    (dolist (layer layers)
      (let ((values (config-layer-values layer))
            (name (config-layer-name layer))
            (source (config-layer-source layer)))
        (when (config-plist-key-p values :plugin-bundles)
          (setf selected-bundles
                (%normalize-core-bundle-selection
                 (getf values :plugin-bundles) catalog name
                 :plugin-bundles source)))
        (when (config-plist-key-p values :disabled-plugin-bundles)
          (setf disabled-bundles
                (%normalize-core-bundle-selection
                 (getf values :disabled-plugin-bundles) catalog name
                 :disabled-plugin-bundles source)))))
    (let ((rows (%core-plugin-bundle-rows selected-bundles disabled-bundles catalog)))
      (dolist (layer layers)
        (let ((values (config-layer-values layer))
              (name (config-layer-name layer))
              (source (config-layer-source layer)))
          (when (config-plist-key-p values :plugins)
            (let ((raw-rows (getf values :plugins))
                  (seen-in-layer (make-hash-table :test #'eq)))
              (unless (listp raw-rows)
                (%plugin-row-error nil
                                   (format nil "Profile :PLUGINS must be a list of rows, got ~S."
                                           raw-rows)
                                   :layer name :key :plugins :source source))
              (dolist (raw raw-rows)
                (multiple-value-bind (partial row-id)
                    (%normalize-profile-plugin-row
                     raw
                     :layer name
                     :source source
                     :existing-row-ids
                     (mapcar (lambda (row) (getf row :id)) rows))
                  (when (nth-value 1 (gethash row-id seen-in-layer))
                    (%plugin-row-error
                     row-id
                     (format nil "Duplicate plugin row id ~S in layer ~S."
                             row-id name)
                     :layer name :source source))
                  (setf (gethash row-id seen-in-layer) t)
                  (let ((existing (find row-id rows
                                        :key (lambda (row) (getf row :id))
                                        :test #'eq)))
                    (if existing
                        (let ((merged (%merge-plugin-row existing partial layer)))
                          (setf rows
                                (mapcar (lambda (row)
                                          (if (eq row existing) merged row))
                                        rows)))
                        (let ((new-row (copy-tree partial)))
                          (setf (getf new-row :bundles) '()
                                (getf new-row :sources)
                                (list (%plugin-row-layer-source-entry layer)))
                          (setf rows (append rows (list new-row))))))))))))
      (let* ((final-rows
               (mapcar (lambda (row)
                         (%finalize-plugin-row row catalog))
                       rows))
             (final-rows
               (sort (copy-list final-rows)
                     #'string<
                     :key (lambda (row)
                            (symbol-name (getf row :id)))))
             (validated-rows
               (%validate-plugin-tree-rows final-rows catalog trusted-plugins))
             (active-rows
               (remove-if-not (lambda (row) (getf row :active-p))
                              validated-rows)))
        (list :schema-version 1
              :plugin-bundles (copy-list selected-bundles)
              :disabled-plugin-bundles (copy-list disabled-bundles)
              :trusted-plugins (copy-list trusted-plugins)
              :rows validated-rows
              :active-row-ids (mapcar (lambda (row) (getf row :id))
                                      active-rows)
              :plugin-ids (mapcar (lambda (row) (getf row :plugin))
                                  active-rows)
              :service-bindings
              (loop for row in active-rows
                    for binding = (getf row :service-binding)
                    when binding
                      collect (let* ((service (getf binding :service))
                                     (protected (protected-service-contract service)))
                                (list :service service
                                      :contract-version
                                      (getf binding :contract-version)
                                      :required (getf binding :required)
                                      :protected-p (not (null protected))
                                      :required-permission
                                      (and protected (getf protected :permission))
                                      :row-id (getf row :id)
                                      :plugin-id (getf row :plugin))))
              :issues nil)))))

(defun bootstrap-plugin-tree-rows (tree)
  "Return a detached copy of the rows in effective plugin TREE."
  (unless (and (listp tree) (listp (getf tree :rows)))
    (error 'bootstrap-plugin-tree-error
           :reason "Plugin tree must be a plugin tree property list with :ROWS."))
  (copy-tree (getf tree :rows)))

(defun bootstrap-plugin-tree-find-row (tree row-id)
  "Return the plugin row for ROW-ID in effective plugin TREE, or NIL."
  (let ((id (%normalize-core-plugin-id row-id)))
    (find id (bootstrap-plugin-tree-rows tree)
          :key (lambda (row) (getf row :id)) :test #'eq)))

(defun bootstrap-plugin-tree-active-rows (tree)
  "Return active (not disabled) rows in effective plugin TREE."
  (remove-if-not (lambda (row) (getf row :active-p))
                 (bootstrap-plugin-tree-rows tree)))

(defun bootstrap-plugin-tree-effective-plugin-rows (tree)
  "Return sanitized profile-style rows for effective plugin TREE.

Keys are restricted to :ID, :PLUGIN, :CONFIG, :DISABLED, :REPLACE, and
:SERVICE-BINDING so the rows can be stored in the effective profile config."
  (mapcar (lambda (row)
            (list :id (getf row :id)
                  :plugin (getf row :plugin)
                  :config (copy-tree (getf row :config))
                  :disabled (getf row :disabled)
                  :replace (getf row :replace)
                  :service-binding (copy-tree (getf row :service-binding))))
          (bootstrap-plugin-tree-rows tree)))

(defun bootstrap-plugin-tree-issues (tree)
  "Return a fresh copy of diagnostic issues recorded in plugin TREE."
  (copy-tree (getf tree :issues)))

(defun bootstrap-plugin-tree-trusted-plugins (tree)
  "Return the normalized plugin ids explicitly trusted by plugin TREE."
  (unless (and (listp tree) (listp (getf tree :rows)))
    (error 'bootstrap-plugin-tree-error
           :reason "Plugin tree must be a plugin tree property list with :ROWS."))
  (copy-list (getf tree :trusted-plugins)))
