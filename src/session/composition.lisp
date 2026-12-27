(in-package #:ailh-session)

(defconstant +session-plugin-composition-schema-version+ 1
  "Schema version for effective plugin composition recorded in session metadata.")

(defconstant +session-plugin-composition-metadata-key+ :plugin-composition
  "Session metadata key storing the effective plugin composition snapshot.")

(defparameter +session-plugin-composition-statuses+
  '(:recorded)
  "Accepted top-level composition status values.")

(defparameter +session-plugin-composition-top-level-keys+
  '(:schema-version :status :plugins :services :composition :service-providers))

(defparameter +session-plugin-composition-service-keys+
  '(:service-id :state :lifecycle-state :available-p :contract-version :owner))

(defparameter +session-plugin-composition-plugin-keys+
  '(:plugin-id :version :status :provided-services))

(defparameter +session-plugin-composition-contract-keys+
  '(:service-id :contract-version))

(defparameter +session-plugin-composition-provider-keys+
  '(:service-id :plugin-id :contract-version :scope :protected-p))

(defun %session-composition-invalid (format-control &rest arguments)
  (error 'invalid-session-plugin-composition
         :reason (apply #'format nil format-control arguments)))

(defun %session-composition-plist
    (value context allowed-keys &key required-keys)
  (unless (and (%proper-list-p value) (evenp (length value)))
    (%session-composition-invalid "~A must be a property list, got ~S."
                                  context value))
  (let ((seen '()))
    (loop for (key nil) on value by #'cddr
          do (unless (and key (keywordp key))
               (%session-composition-invalid
                "~A key ~S must be a keyword." context key))
             (when (member key seen :test #'eq)
               (%session-composition-invalid
                "~A contains duplicate key ~S." context key))
             (unless (member key allowed-keys :test #'eq)
               (%session-composition-invalid
                "~A contains unknown key ~S." context key))
             (push key seen))
    (dolist (key required-keys)
      (unless (member key seen :test #'eq)
        (%session-composition-invalid
         "~A is missing required key ~S." context key)))
    value))

(defun %session-composition-symbol-p (value)
  (and value (symbolp value)))

(defun %session-composition-version-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %session-composition-normalize-contract (contract index)
  (let ((context (format nil "Plugin service contract ~D" index)))
    (%session-composition-plist contract context
                                +session-plugin-composition-contract-keys+
                                :required-keys '(:service-id :contract-version))
    (let ((service-id (getf contract :service-id))
          (contract-version (getf contract :contract-version)))
      (unless (%session-composition-symbol-p service-id)
        (%session-composition-invalid "~A :SERVICE-ID must be a non-nil symbol, got ~S."
                                      context service-id))
      (unless (%session-composition-version-string-p contract-version)
        (%session-composition-invalid "~A :CONTRACT-VERSION must be a non-empty string, got ~S."
                                      context contract-version))
      (list :service-id service-id
            :contract-version (copy-seq contract-version)))))

(defun %session-composition-normalize-plugin (plugin index)
  (let ((context (format nil "Plugin composition entry ~D" index)))
    (%session-composition-plist plugin context
                                +session-plugin-composition-plugin-keys+
                                :required-keys '(:plugin-id :version))
    (let ((plugin-id (getf plugin :plugin-id))
          (version (getf plugin :version))
          (status (getf plugin :status :started))
          (contracts (getf plugin :provided-services nil)))
      (unless (%session-composition-symbol-p plugin-id)
        (%session-composition-invalid "~A :PLUGIN-ID must be a non-nil symbol, got ~S."
                                      context plugin-id))
      (unless (%session-composition-version-string-p version)
        (%session-composition-invalid "~A :VERSION must be a non-empty string, got ~S."
                                      context version))
      (unless (keywordp status)
        (%session-composition-invalid "~A :STATUS must be a keyword, got ~S."
                                      context status))
      (unless (%proper-list-p contracts)
        (%session-composition-invalid "~A :PROVIDED-SERVICES must be a list, got ~S."
                                      context contracts))
      (list :plugin-id plugin-id
            :version (copy-seq version)
            :status status
            :provided-services
            (sort (loop for contract in contracts
                        for contract-index from 1
                        collect (%session-composition-normalize-contract
                                 contract contract-index))
                  #'string<
                  :key (lambda (contract)
                         (symbol-name (getf contract :service-id))))))))

(defun %session-composition-normalize-provider (provider index)
  (let ((context (format nil "Service provider entry ~D" index)))
    (%session-composition-plist provider context
                                +session-plugin-composition-provider-keys+
                                :required-keys '(:service-id :plugin-id :contract-version))
    (let ((service-id (getf provider :service-id))
          (plugin-id (getf provider :plugin-id))
          (contract-version (getf provider :contract-version))
          (scope (getf provider :scope nil))
          (protected-p (getf provider :protected-p nil)))
      (unless (%session-composition-symbol-p service-id)
        (%session-composition-invalid "~A :SERVICE-ID must be a non-nil symbol, got ~S."
                                      context service-id))
      (unless (%session-composition-symbol-p plugin-id)
        (%session-composition-invalid "~A :PLUGIN-ID must be a non-nil symbol, got ~S."
                                      context plugin-id))
      (unless (%session-composition-version-string-p contract-version)
        (%session-composition-invalid "~A :CONTRACT-VERSION must be a non-empty string, got ~S."
                                      context contract-version))
      (unless (or (null scope) (keywordp scope))
        (%session-composition-invalid "~A :SCOPE must be NIL or a keyword, got ~S."
                                      context scope))
      (unless (member protected-p '(t nil))
        (%session-composition-invalid "~A :PROTECTED-P must be T or NIL, got ~S."
                                      context protected-p))
      (list :service-id service-id
            :plugin-id plugin-id
            :contract-version (copy-seq contract-version)
            :scope scope
            :protected-p protected-p))))

(defun validate-session-plugin-composition (composition)
  "Validate COMPOSITION and return a deterministic normalized copy.

COMPOSITION is a safe property list with :SCHEMA-VERSION 1, :STATUS,
:PLUGINS, and :SERVICE-PROVIDERS. Signals INVALID-SESSION-PLUGIN-COMPOSITION
when the schema is malformed or uses an unsupported version."
  (%session-composition-plist
   composition "Session plugin composition"
   +session-plugin-composition-top-level-keys+
   :required-keys '(:schema-version))
  (let ((schema-version (getf composition :schema-version))
        (status (getf composition :status :recorded))
        (plugins (getf composition :plugins nil))
        (providers (getf composition :service-providers nil)))
    (unless (eql schema-version +session-plugin-composition-schema-version+)
      (%session-composition-invalid
       "Unsupported session plugin composition schema version ~S (expected ~D)."
       schema-version +session-plugin-composition-schema-version+))
    (unless (member status +session-plugin-composition-statuses+ :test #'eq)
      (%session-composition-invalid
       "Session plugin composition :STATUS must be one of ~S, got ~S."
       +session-plugin-composition-statuses+ status))
    (unless (%proper-list-p plugins)
      (%session-composition-invalid
       "Session plugin composition :PLUGINS must be a list, got ~S." plugins))
    (unless (%proper-list-p providers)
      (%session-composition-invalid
       "Session plugin composition :SERVICE-PROVIDERS must be a list, got ~S."
       providers))
    (let* ((services (getf composition :services nil))
           (composition-metadata (getf composition :composition nil)))
      (unless (%proper-list-p services)
        (%session-composition-invalid
         "Session plugin composition :SERVICES must be a list, got ~S." services))
      (when (and composition-metadata
                 (not (and (%proper-list-p composition-metadata)
                           (evenp (length composition-metadata)))))
        (%session-composition-invalid
         "Session plugin composition :COMPOSITION must be a property list."))
      (append
       (list :schema-version +session-plugin-composition-schema-version+
             :status status
             :plugins
             (sort (loop for plugin in plugins
                         for index from 1
                         collect (%session-composition-normalize-plugin plugin index))
                   #'string<
                   :key (lambda (plugin)
                          (symbol-name (getf plugin :plugin-id)))))
       (when (getf composition :services)
         (list :services
               (sort (loop for service in services
                           for index from 1
                           collect
                           (progn
                             (%session-composition-plist
                              service (format nil "Service entry ~D" index)
                              +session-plugin-composition-service-keys+
                              :required-keys '(:service-id))
                             (copy-tree service)))
                     #'string<
                     :key (lambda (service)
                            (symbol-name (getf service :service-id))))))
       (when (getf composition :composition)
         (list :composition (copy-tree composition-metadata)))
       (list :service-providers
             (sort (loop for provider in providers
                         for index from 1
                         collect (%session-composition-normalize-provider provider index))
                   #'string<
                   :key (lambda (provider)
                          (symbol-name (getf provider :service-id)))))))))

(defun session-plugin-composition-p (value)
  "Return true when VALUE is a valid recorded plugin composition."
  (handler-case
      (progn (validate-session-plugin-composition value) t)
    (invalid-session-plugin-composition () nil)))

(defun %validate-session-metadata-composition (metadata)
  "Validate METADATA and any present plugin composition value."
  (%validate-session-metadata metadata)
  (let ((composition (getf metadata +session-plugin-composition-metadata-key+)))
    (when composition
      (validate-session-plugin-composition composition)))
  metadata)

(defun session-metadata-plugin-composition (metadata)
  "Return METADATA's recorded plugin composition, or NIL.

Malformed composition signals INVALID-SESSION-PLUGIN-COMPOSITION."
  (%validate-session-metadata metadata)
  (let ((composition (getf metadata +session-plugin-composition-metadata-key+)))
    (and composition (validate-session-plugin-composition composition))))

(defun session-metadata-with-plugin-composition (metadata composition)
  "Return a copy of METADATA with its plugin composition replaced by COMPOSITION.

COMPOSITION must be a valid recorded plugin composition. Other metadata keys
are preserved in order."
  (%validate-session-metadata metadata)
  (unless composition
    (%session-composition-invalid "Session plugin composition must be a recorded composition, got NIL."))
  (let ((normalized (validate-session-plugin-composition composition))
        (result '()))
    (loop for (key value) on metadata by #'cddr
          unless (eq key +session-plugin-composition-metadata-key+)
            do (setf result (append result (list key value))))
    (append result
            (list +session-plugin-composition-metadata-key+ normalized))))

(defun %session-composition-plugin-map (composition)
  (let ((map (make-hash-table :test #'eq)))
    (dolist (plugin (getf composition :plugins))
      (setf (gethash (getf plugin :plugin-id) map) plugin))
    map))

(defun %session-composition-service-map (composition)
  (let ((map (make-hash-table :test #'eq)))
    (dolist (provider (getf composition :service-providers))
      (setf (gethash (getf provider :service-id) map) provider))
    map))

(defun %session-composition-recorded-service-requirements (composition)
  (let ((seen (make-hash-table :test #'eq))
        (requirements '()))
    (labels ((add (service-id plugin-id contract-version)
               (unless (nth-value 1 (gethash service-id seen))
                 (setf (gethash service-id seen) t)
                 (push (list :service-id service-id
                             :plugin-id plugin-id
                             :contract-version contract-version)
                       requirements))))
      (dolist (provider (getf composition :service-providers))
        (add (getf provider :service-id)
             (getf provider :plugin-id)
             (getf provider :contract-version)))
      (dolist (plugin (getf composition :plugins))
        (dolist (contract (getf plugin :provided-services))
          (add (getf contract :service-id)
               (getf plugin :plugin-id)
               (getf contract :contract-version))))
      (nreverse requirements))))

(defun %session-composition-version-major (version)
  (when (%session-composition-version-string-p version)
    (handler-case
        (let* ((dot (position #\. version))
               (prefix (if dot (subseq version 0 dot) version)))
          (unless (and (plusp (length prefix))
                       (every #'digit-char-p prefix))
            (return-from %session-composition-version-major nil))
          (parse-integer prefix))
      (error () nil))))

(defun %session-contract-version-compatible-p (available required)
  (let ((available-major (%session-composition-version-major available))
        (required-major (%session-composition-version-major required)))
    (and available-major
         required-major
         (= available-major required-major)
         (handler-case
             (>= (compare-versions available required) 0)
           (error () nil)))))

(defun %session-composition-fatal-mismatch-p (mismatch)
  (member (getf mismatch :kind)
          '(:missing-plugin
            :missing-service-provider
            :contract-version-incompatible)
          :test #'eq))

(defun %session-composition-mismatches (recorded current)
  (let ((recorded-plugins (%session-composition-plugin-map recorded))
        (current-plugins (%session-composition-plugin-map current))
        (current-services (%session-composition-service-map current))
        (mismatches '()))
    (labels ((add (mismatch)
               (push mismatch mismatches)))
      (maphash
       (lambda (plugin-id recorded-plugin)
         (let ((current-plugin (gethash plugin-id current-plugins)))
           (cond
             ((null current-plugin)
              (add (list :kind :missing-plugin
                         :plugin-id plugin-id
                         :recorded-version (getf recorded-plugin :version))))
             ((not (string= (getf recorded-plugin :version)
                            (getf current-plugin :version)))
              (add (list :kind :plugin-version-changed
                         :plugin-id plugin-id
                         :recorded-version (getf recorded-plugin :version)
                         :current-version (getf current-plugin :version)))))))
       recorded-plugins)
      (dolist (requirement (%session-composition-recorded-service-requirements recorded))
        (let ((service-id (getf requirement :service-id))
              (current-provider
                (gethash (getf requirement :service-id) current-services)))
          (cond
            ((null current-provider)
             (add (list :kind :missing-service-provider
                        :service-id service-id
                        :recorded-plugin-id (getf requirement :plugin-id)
                        :contract-version (getf requirement :contract-version))))
            (t
              (unless (%session-contract-version-compatible-p
                       (getf current-provider :contract-version)
                       (getf requirement :contract-version))
                (add (list :kind :contract-version-incompatible
                           :service-id service-id
                           :recorded-contract-version
                           (getf requirement :contract-version)
                           :current-contract-version
                           (getf current-provider :contract-version))))
              (unless (eq (getf requirement :plugin-id)
                          (getf current-provider :plugin-id))
                (add (list :kind :service-provider-changed
                           :service-id service-id
                           :recorded-plugin-id (getf requirement :plugin-id)
                           :current-plugin-id (getf current-provider :plugin-id)
                           :contract-version
                           (getf current-provider :contract-version)))))))))
    (sort mismatches #'string<
          :key (lambda (mismatch)
                 (format nil "~A|~A|~A"
                         (getf mismatch :kind)
                         (or (getf mismatch :plugin-id)
                             (getf mismatch :service-id))
                         (or (getf mismatch :recorded-version)
                             (getf mismatch :recorded-contract-version)
                             ""))))))

(defun session-plugin-composition-report (recorded &key current)
  "Validate RECORDED composition and compare it with CURRENT when supplied.

Returns a plist with :COMPATIBLE-P, :STATUS (:COMPATIBLE, :VALIDATED, or
:INCOMPATIBLE), :RECORDED, :CURRENT (normalized or NIL), and :MISMATCHES.
Missing recorded composition yields :VALIDATED with NIL :RECORDED. Missing
plugins/services or incompatible contract versions produce fatal mismatches.
Plugin version and provider changes are reported as non-fatal mismatches when
contract versions remain compatible."
  (let* ((normalized-recorded
           (and recorded (validate-session-plugin-composition recorded)))
         (normalized-current
           (and current (validate-session-plugin-composition current)))
         (mismatches
           (when (and normalized-recorded normalized-current)
             (%session-composition-mismatches normalized-recorded normalized-current)))
         (fatal-p (some #'%session-composition-fatal-mismatch-p mismatches))
         (status
           (cond
             ((or (null normalized-recorded) (null normalized-current))
              :validated)
             (fatal-p :incompatible)
             (t :compatible))))
    (list :compatible-p (not fatal-p)
          :status status
          :recorded (copy-tree normalized-recorded)
          :current (copy-tree normalized-current)
          :mismatches (copy-tree mismatches))))

(defun %session-composition-mismatch-description (mismatch)
  (case (getf mismatch :kind)
    (:missing-plugin
     (format nil "missing plugin ~S" (getf mismatch :plugin-id)))
    (:missing-service-provider
     (format nil "missing service provider for ~S" (getf mismatch :service-id)))
    (:contract-version-incompatible
     (format nil "service ~S contract ~A is incompatible with recorded ~A"
             (getf mismatch :service-id)
             (getf mismatch :current-contract-version)
             (getf mismatch :recorded-contract-version)))
    (otherwise
     (format nil "~S mismatch for ~S"
             (getf mismatch :kind)
             (or (getf mismatch :plugin-id) (getf mismatch :service-id))))))

(defun assert-session-plugin-composition-compatible (recorded &key current)
  "Return a compatibility report or signal SESSION-PLUGIN-COMPOSITION-INCOMPATIBLE."
  (let ((report (session-plugin-composition-report recorded :current current)))
    (unless (getf report :compatible-p)
      (error 'session-plugin-composition-incompatible
             :reason
             (format nil "~{~A~^; ~}."
                     (mapcar #'%session-composition-mismatch-description
                             (getf report :mismatches)))
             :recorded (copy-tree (getf report :recorded))
             :current (copy-tree (getf report :current))
             :mismatches (copy-tree (getf report :mismatches))))
    report))

(defun %session-metadata-with-composition (metadata &key plugin-composition)
  "Validate METADATA's composition and optionally attach PLUGIN-COMPOSITION.

Returns (values updated-metadata report). Signals
SESSION-PLUGIN-COMPOSITION-INCOMPATIBLE when recorded composition is
incompatible with PLUGIN-COMPOSITION. When neither recorded nor supplied
composition exists, METADATA is returned unchanged."
  (let* ((recorded (getf metadata +session-plugin-composition-metadata-key+))
         (report (assert-session-plugin-composition-compatible
                  recorded :current plugin-composition))
         (target (if plugin-composition
                     (validate-session-plugin-composition plugin-composition)
                     (getf report :recorded))))
    (values (if target
                (session-metadata-with-plugin-composition metadata target)
                metadata)
            report)))
