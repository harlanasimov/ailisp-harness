;;; All-Plugin architecture boundary guard for production and example plugins.
;;; Scans src/**/package.lisp plus examples/plugins/**/package.lisp and
;;; examples/plugins/**/plugin.sexp, checks host/protocol/capability/provider/
;;; plugin dependency direction, detects package and plugin-manifest cycles,
;;; and exits nonzero on violations or cycles.

(require :asdf)

(defpackage #:ailh-all-plugin-boundary-check
  (:use #:cl)
  (:export #:main))

(in-package #:ailh-all-plugin-boundary-check)

(defparameter *protocol-packages*
  '("ailh-config"
    "ailh-definition-registry"
    "ailh-event-registry"
    "ailh-ir"
    "ailh-json"
    "ailh-platform"
    "ailh-telemetry"
    "ailh-transport"
    "ailh-kernel"
    "ailh-agent-protocol"
    "ailh-orchestration-runtime-protocol")
  "Non-plugin kernel, platform, foundation, and stable protocol libraries.")

(defparameter *host-application-packages*
  '("ailh-boot"
    "ailh-cli"
    "ailh-control"
    "ailh-management"
    "ailh-protocols"
    "ailh-runtime"
    "ailh-application"
    "ailh-services")
  "Host/application composition packages; capability, protocol, provider, and
plugin packages must not import these. Host/application packages are
plugin-free; the reviewed exception list is intentionally empty.")

(defparameter *host-core-plugin-exceptions*
  '()
  "Reviewed host/application packages allowed to provide built-in core plugins.

Host/application packages are plugin-free. Each entry must match a
built-in core-catalog factory whose package prefix belongs to that host package;
the exact reviewed package/plugin pairs are enforced against the catalog.
The current allowlist is empty: core plugins are owned by core packages.")

(defparameter *core-packages*
  '("ailh-agent"
    "ailh-agent-codec"
    "ailh-agent-lifecycle"
    "ailh-builtins"
    "ailh-content"
    "ailh-context"
    "ailh-context-bridge"
    "ailh-execution-core"
    "ailh-integrations"
    "ailh-llm"
    "ailh-observability"
    "ailh-orchestration"
    "ailh-orchestration-runtime"
    "ailh-persistence"
    "ailh-security"
    "ailh-session"
    "ailh-skills"
    "ailh-tools"
    "ailh-workflow")
  "Built-in core capability packages providing core plugin implementations and
versioned service contracts.")

(defparameter *provider-packages*
  '("ailh-llm-providers"
    "ailh-execution-adapters")
  "Concrete provider/adapter packages providing provider plugin implementations
through versioned service contracts.")

(defun %package-designator-name (designator)
  (etypecase designator
    (symbol (string-downcase (symbol-name designator)))
    (string (string-downcase designator))))

(defun %defpackage-name (form)
  (let ((name (second form)))
    (if (or (symbolp name) (stringp name))
        (%package-designator-name name)
        (error "Unsupported package designator in ~S." name))))

(defun %defpackage-dependencies (form)
  (let ((dependencies '()))
    (dolist (option (cddr form))
      (when (and (consp option) (symbolp (first option)))
        (let ((key (string-downcase (symbol-name (first option)))))
          (cond
            ((string= key "use")
             (dolist (designator (rest option))
               (when (or (symbolp designator) (stringp designator))
                 (push (%package-designator-name designator) dependencies))))
            ((or (string= key "import-from")
                 (string= key "shadowing-import-from"))
             (let ((designator (second option)))
               (when (or (symbolp designator) (stringp designator))
                 (push (%package-designator-name designator) dependencies))))))))
    (sort (remove-duplicates dependencies :test #'string=) #'string<)))

(defun %read-defpackage-form (pathname)
  (with-open-file (stream pathname
                          :direction :input
                          :external-format :utf-8)
    (let ((*read-eval* nil)
          (*read-suppress* nil))
      (loop for form = (read stream nil :eof)
            until (eq form :eof)
            when (and (consp form)
                      (symbolp (first form))
                      (string-equal (symbol-name (first form)) "DEFPACKAGE"))
              return form
            finally (error "No defpackage form found in ~A." pathname)))))

(defun %find-files-named (directory filename)
  (let ((directory (uiop:ensure-directory-pathname directory)))
    (when (uiop:directory-exists-p directory)
      (sort
       (append
        (remove-if-not
         (lambda (pathname)
           (string-equal filename (file-namestring pathname)))
         (append (uiop:directory-files directory "*.lisp")
                 (uiop:directory-files directory "*.sexp")))
        (mapcan (lambda (child)
                  (%find-files-named child filename))
                (uiop:subdirectories directory)))
       #'string<
       :key #'namestring))))

(defun %find-lisp-files (directory)
  (let ((directory (uiop:ensure-directory-pathname directory)))
    (when (uiop:directory-exists-p directory)
      (sort
       (append
        (uiop:directory-files directory "*.lisp")
        (mapcan #'%find-lisp-files (uiop:subdirectories directory)))
       #'string<
       :key #'namestring))))

(defun %production-role (name)
  (cond
    ((member name *protocol-packages* :test #'string=) :protocol)
    ((member name *host-application-packages* :test #'string=) :host)
    ((member name *provider-packages* :test #'string=) :protocol/provider)
    ((member name *core-packages* :test #'string=) :core)
    (t nil)))

(defun %read-plugin-manifest (pathname)
  (with-open-file (stream pathname
                          :direction :input
                          :external-format :utf-8)
    (let ((*read-eval* nil))
      (let ((form (read stream nil :eof)))
        (unless (and (listp form) (evenp (length form)))
          (error "Plugin manifest ~A must be an even-length property list." pathname))
        form))))

(defun %normalize-plugin-id (value pathname)
  (cond
    ((and value (symbolp value)) (string-downcase (symbol-name value)))
    ((and (stringp value) (plusp (length value))) (string-downcase value))
    (t (error "Plugin manifest ~A has invalid :ID ~S." pathname value))))

(defun %plugin-manifests (root)
  (let ((files (%find-files-named (merge-pathnames "examples/plugins/" root)
                                  "plugin.sexp")))
    (mapcar (lambda (pathname)
              (let* ((form (%read-plugin-manifest pathname))
                     (id (%normalize-plugin-id (getf form :id) pathname))
                     (depends-on (getf form :depends-on))
                     (dependencies
                       (mapcar (lambda (dependency)
                                 (cond
                                   ((and dependency (symbolp dependency))
                                    (string-downcase (symbol-name dependency)))
                                   ((and (stringp dependency) (plusp (length dependency)))
                                    (string-downcase dependency))
                                   (t (error "Plugin manifest ~A has invalid dependency ~S."
                                             pathname dependency))))
                               (cond
                                 ((null depends-on) '())
                                 ((listp depends-on) depends-on)
                                 (t (error "Plugin manifest ~A has invalid :DEPENDS-ON ~S."
                                           pathname depends-on))))))
                (list :path pathname :id id :depends-on dependencies)))
            files)))

(defun %read-source-forms (pathname)
  (with-open-file (stream pathname
                          :direction :input
                          :external-format :utf-8)
    (let ((*read-eval* nil)
          (*read-suppress* nil)
          (forms '()))
      (loop for form = (read stream nil :eof)
            until (eq form :eof)
            do (push form forms))
      (nreverse forms))))

(defun %walk-source-conses (form function)
  (when (consp form)
    (funcall function form)
    (loop for tail = form then (cdr tail)
          while (consp tail)
          do (%walk-source-conses (car tail) function)
          finally (when tail
                    (%walk-source-conses tail function)))))

(defun %factory-package-name (factory)
  (when (stringp factory)
    (let ((colon (position #\: factory)))
      (when (and colon (plusp colon))
        (string-downcase (subseq factory 0 colon))))))

(defun %builtin-core-plugin-factories (root)
  (let ((pathname (merge-pathnames "src/boot/core-catalog.lisp" root)))
    (if (not (probe-file pathname))
        (values nil nil)
        (let ((factories '()))
          (dolist (form (%read-source-forms pathname))
            (%walk-source-conses
             form
             (lambda (node)
               (when (and (symbolp (first node))
                          (string-equal (symbol-name (first node)) "MANIFEST")
                          (keywordp (second node))
                          (stringp (third node)))
                 (push (list :plugin-id (second node)
                             :factory (third node)
                             :package (%factory-package-name (third node)))
                       factories)))))
          (values t (nreverse factories))))))

(defun %audit-host-core-plugins (root entries)
  (multiple-value-bind (present-p factories)
      (%builtin-core-plugin-factories root)
    (if (not present-p)
        (list :present nil :exceptions nil :violations nil)
        (let ((roles (make-hash-table :test #'equal))
              (violations '()))
          (dolist (entry entries)
            (setf (gethash (getf entry :name) roles) (getf entry :role)))
          (let ((declared
                  (loop for exception in *host-core-plugin-exceptions*
                        for package = (string-downcase (getf exception :package))
                        append (loop for plugin-id in (getf exception :plugins)
                                     collect (cons package plugin-id))))
                (actual-host
                  (loop for factory in factories
                        for package = (getf factory :package)
                        when (eq (gethash package roles) :host)
                          collect (cons package (getf factory :plugin-id)))))
            (dolist (pair actual-host)
              (unless (member pair declared :test #'equal)
                (push (list :rule :unreviewed-host-core-plugin
                            :from (car pair)
                            :to (cdr pair)
                            :from-role :host
                            :to-role :core
                            :detail "host/application package provides a core plugin without a reviewed exception")
                      violations)))
            (dolist (pair declared)
              (unless (member pair actual-host :test #'equal)
                (push (list :rule :stale-host-core-plugin-exception
                            :from (car pair)
                            :to (cdr pair)
                            :from-role :host
                            :to-role :core
                            :detail "reviewed host core plugin exception no longer matches built-in core-catalog factories")
                      violations)))
            (list :present t
                  :exceptions
                  (sort (copy-list declared)
                        #'string<
                        :key (lambda (pair)
                               (format nil "~A/~A" (car pair) (cdr pair))))
                  :violations violations))))))

(defparameter *contract-statuses* '(:active :reserved :planned))

(defparameter *contract-kinds* '(:core-service :host-service :reference-service))

(defparameter *contract-keys*
  '(:id :contract-version :status :kind :category :owner-system
    :interface-system :implementation-systems :provider-plugin
    :required-services :optional-services :consumer-systems
    :composition-systems :events :protected :permissions :notes))

(defparameter *optional-contract-keys*
  '(:provider-plugins)
  "Optional additive service contract fields.")

(defun %contract-violation (rule contract from to &key from-role to-role detail)
  (list :rule rule
        :contract contract
        :from from
        :to to
        :from-role from-role
        :to-role to-role
        :detail detail))

(defun %valid-dotted-version-p (version)
  (and (stringp version)
       (plusp (length version))
       (every (lambda (character)
                (or (digit-char-p character) (char= character #\.)))
              version)))

(defun %string-list-p (value)
  (and (listp value)
       (every (lambda (item)
                (and (stringp item) (plusp (length item))))
              value)))

(defun %symbol-list-p (value)
  (and (listp value)
       (every (lambda (item) (and item (symbolp item))) value)))

(defun %read-service-contract-inventory (pathname)
  (with-open-file (stream pathname
                          :direction :input
                          :external-format :utf-8)
    (let ((*read-eval* nil)
          (*read-suppress* nil))
      (let ((form (read stream nil :eof)))
        (unless (and (listp form) (evenp (length form)) form)
          (error "Service contract inventory ~A must be a non-empty property list."
                 pathname))
        (unless (eq (read stream nil :eof) :eof)
          (error "Service contract inventory ~A must contain exactly one form."
                 pathname))
        form))))

(defun %graph-dependencies (graph name)
  (or (cdr (assoc name graph :test #'string=)) '()))

(defun %contract-system-role (roles name)
  (gethash name roles))

(defun %validate-service-contract-inventory (root entries graph)
  (let ((pathname (merge-pathnames "docs/service-contracts.sexp" root)))
    (unless (probe-file pathname)
      (return-from %validate-service-contract-inventory
        (list :present nil :total 0 :status-counts nil
              :violations '() :cycles '())))
    (let* ((data (%read-service-contract-inventory pathname))
           (violations '())
           (by-id (make-hash-table :test #'eq))
           (seen-order '())
           (roles (make-hash-table :test #'equal))
           (raw-contracts (getf data :contracts)))
      (dolist (entry entries)
        (setf (gethash (getf entry :name) roles) (getf entry :role)))
      (unless (eq (getf data :schema) :ailh-service-contract-inventory-v1)
        (push (%contract-violation :invalid-service-contract-schema nil "schema"
                                   nil :detail (getf data :schema))
              violations))
      (unless (listp raw-contracts)
        (push (%contract-violation :invalid-service-contract-schema nil
                                   "contracts" nil
                                   :detail "missing :CONTRACTS list")
              violations)
        (setf raw-contracts '()))
      (dolist (contract raw-contracts)
        (unless (and (listp contract) (evenp (length contract)))
          (push (%contract-violation :invalid-service-contract
                                     (and (consp contract)
                                          (getf contract :id))
                                     "contract" nil
                                     :detail "contract must be an even-length plist")
                violations))
        (when (and (listp contract) (evenp (length contract)))
          (let* ((id (getf contract :id))
                 (version (getf contract :contract-version))
                 (status (getf contract :status))
                 (kind (getf contract :kind))
                 (category (getf contract :category))
                 (owner (getf contract :owner-system))
                 (interface (getf contract :interface-system))
                 (implementations (getf contract :implementation-systems))
                 (provider-plugin (getf contract :provider-plugin))
                 (provider-plugins (getf contract :provider-plugins))
                 (required (getf contract :required-services))
                 (optional (getf contract :optional-services))
                 (consumers (getf contract :consumer-systems))
                 (composition (getf contract :composition-systems))
                 (events (getf contract :events))
                 (protected (getf contract :protected))
                 (permissions (getf contract :permissions))
                 (notes (getf contract :notes))
                 (keys (loop for (key nil) on contract by #'cddr collect key)))
            (dolist (required-key *contract-keys*)
              (unless (member required-key keys :test #'eq)
                (push (%contract-violation :missing-service-contract-field
                                           id nil nil
                                           :detail required-key)
                      violations)))
            (dolist (key keys)
              (unless (member key (append *contract-keys*
                                         *optional-contract-keys*)
                              :test #'eq)
                (push (%contract-violation :unknown-service-contract-field
                                           id nil nil
                                           :detail key)
                      violations)))
            (if (and id (symbolp id))
                (if (nth-value 1 (gethash id by-id))
                    (push (%contract-violation :duplicate-service-contract
                                               id id nil)
                          violations)
                    (progn
                      (setf (gethash id by-id) contract)
                      (setf seen-order (append seen-order (list id)))))
                (push (%contract-violation :invalid-service-contract
                                           nil "id" id
                                           :detail "contract :ID must be a non-nil symbol")
                      violations))
            (unless (and (stringp version) (%valid-dotted-version-p version))
              (push (%contract-violation :invalid-service-contract-version
                                         id "contract-version" version)
                    violations))
            (unless (member status *contract-statuses* :test #'eq)
              (push (%contract-violation :invalid-service-contract-status
                                         id "status" status)
                    violations))
            (unless (member kind *contract-kinds* :test #'eq)
              (push (%contract-violation :invalid-service-contract-kind
                                         id "kind" kind)
                    violations))
            (unless (or (null category) (symbolp category))
              (push (%contract-violation :invalid-service-contract-category
                                         id "category" category)
                    violations))
            (dolist (spec (list (list :owner-system owner)
                                (list :interface-system interface)))
              (let ((field (first spec))
                    (value (second spec)))
                (unless (and (stringp value) (gethash value roles))
                  (push (%contract-violation
                         (if (eq field :owner-system)
                             :invalid-service-contract-owner
                             :invalid-service-contract-interface)
                         id field value)
                        violations))))
            (dolist (spec (list (list :implementation-systems implementations)
                                (list :consumer-systems consumers)
                                (list :composition-systems composition)))
              (let ((field (first spec))
                    (value (second spec)))
                (unless (%string-list-p value)
                  (push (%contract-violation :invalid-service-contract-field
                                             id field value
                                             :detail "expected a list of system name strings")
                        violations))
                (when (%string-list-p value)
                  (dolist (system value)
                    (unless (gethash system roles)
                      (push (%contract-violation
                             (if (eq field :implementation-systems)
                                 :invalid-service-contract-implementation
                                 (if (eq field :consumer-systems)
                                     :invalid-service-contract-consumer
                                     :invalid-service-contract-composition))
                             id field system)
                            violations)))
                  (unless (= (length value)
                             (length (remove-duplicates value :test #'string=)))
                    (push (%contract-violation :duplicate-service-contract-system
                                               id field value)
                          violations)))))
            (when (and (%string-list-p implementations)
                       (or (member owner implementations :test #'string=)
                           (member interface implementations :test #'string=)))
              (push (%contract-violation :service-contract-implementation-owner
                                         id interface implementations)
                    violations))
            (unless (or (null provider-plugin) (symbolp provider-plugin))
              (push (%contract-violation :invalid-service-contract-provider
                                         id "provider-plugin" provider-plugin)
                    violations))
            (when provider-plugins
              (unless (%symbol-list-p provider-plugins)
                (push (%contract-violation :invalid-service-contract-providers
                                           id "provider-plugins" provider-plugins)
                      violations))
              (when (and (%symbol-list-p provider-plugins)
                         (not (= (length provider-plugins)
                                 (length (remove-duplicates
                                          provider-plugins :test #'eq)))))
                (push (%contract-violation :duplicate-service-contract-providers
                                           id "provider-plugins" provider-plugins)
                      violations))
              (when (and (%symbol-list-p provider-plugins)
                         provider-plugin
                         (not (member provider-plugin provider-plugins :test #'eq)))
                (push (%contract-violation :service-contract-provider-not-listed
                                           id provider-plugin provider-plugins)
                      violations)))
            (dolist (spec (list (list :required-services required)
                                (list :optional-services optional)))
              (let ((field (first spec))
                    (value (second spec)))
                (unless (%symbol-list-p value)
                  (push (%contract-violation :invalid-service-contract-dependency
                                             id field value)
                        violations))))
            (unless (and (listp events) events (%symbol-list-p events))
              (push (%contract-violation :invalid-service-contract-events
                                         id "events" events)
                    violations))
            (unless (member protected '(t nil) :test #'eq)
              (push (%contract-violation :invalid-service-contract-protection
                                         id "protected" protected)
                    violations))
            (unless (%symbol-list-p permissions)
              (push (%contract-violation :invalid-service-contract-permissions
                                         id "permissions" permissions)
                    violations))
            (when (eq protected t)
              (unless (and category (symbolp category))
                (push (%contract-violation :protected-contract-missing-category
                                           id "category" category)
                      violations))
              (unless permissions
                (push (%contract-violation :protected-contract-missing-permission
                                           id "permissions" permissions)
                      violations)))
            (when (eq protected nil)
              (when permissions
                (push (%contract-violation :unprotected-contract-permissions
                                           id "permissions" permissions)
                      violations)))
            (unless (or (null notes) (stringp notes))
              (push (%contract-violation :invalid-service-contract-notes
                                         id "notes" notes)
                    violations)))))
      (let ((contract-graph '())
            (cycles '()))
        (dolist (id seen-order)
          (let* ((contract (gethash id by-id))
                 (owner (getf contract :owner-system))
                 (interface (getf contract :interface-system))
                 (implementations (getf contract :implementation-systems))
                 (consumers (getf contract :consumer-systems))
                 (composition (getf contract :composition-systems))
                 (required (getf contract :required-services))
                 (optional (getf contract :optional-services)))
            (flet ((validate-dependencies (field dependencies)
                     (when (%symbol-list-p dependencies)
                       (dolist (dependency dependencies)
                         (cond
                           ((eq dependency id)
                            (push (%contract-violation
                                   :service-contract-self-dependency
                                   id field dependency)
                                  violations))
                           ((not (nth-value 1 (gethash dependency by-id)))
                            (push (%contract-violation
                                   :unknown-service-contract-dependency
                                   id field dependency)
                                  violations)))))
                       (unless (= (length dependencies)
                                  (length (remove-duplicates
                                           dependencies :test #'eq)))
                         (push (%contract-violation
                                :duplicate-service-contract-dependency
                                id field dependencies)
                               violations))))
              (validate-dependencies :required-services required)
              (validate-dependencies :optional-services optional)
              (when (and (%symbol-list-p required) (%symbol-list-p optional))
                (dolist (dependency required)
                  (when (member dependency optional :test #'eq)
                    (push (%contract-violation
                           :service-contract-dependency-conflict
                           id dependency "required+optional")
                          violations)))
                (setf contract-graph
                      (append contract-graph
                              (list (cons (%label id)
                                          (mapcar #'%label
                                                  (append required optional)))))))
              (when (and (%string-list-p implementations)
                         (%string-list-p consumers))
                (dolist (implementation implementations)
                  (when (member implementation consumers :test #'string=)
                    (push (%contract-violation
                           :service-contract-consumer-is-implementation
                           id implementation implementation)
                          violations))
                  (dolist (edge graph)
                    (let ((from (car edge))
                          (to (cdr edge)))
                      (when (and (member implementation to :test #'string=)
                                 (not (string= from implementation))
                                 (member (%contract-system-role roles from)
                                         '(:protocol :core)))
                        (push (%contract-violation
                               :service-contract-implementation-boundary
                               id from implementation
                               :from-role (%contract-system-role roles from)
                               :to-role (%contract-system-role roles implementation))
                              violations))))))
              (when (and (%string-list-p implementations)
                         (%string-list-p consumers)
                         (stringp interface))
                (dolist (consumer consumers)
                  (let ((dependencies (%graph-dependencies graph consumer)))
                    (unless (member interface dependencies :test #'string=)
                      (push (%contract-violation
                             :service-contract-consumer-interface-boundary
                             id consumer interface
                             :from-role (%contract-system-role roles consumer)
                             :to-role (%contract-system-role roles interface))
                            violations))
                    (dolist (implementation implementations)
                      (when (member implementation dependencies :test #'string=)
                        (push (%contract-violation
                               :service-contract-consumer-implementation-boundary
                               id consumer implementation
                               :from-role (%contract-system-role roles consumer)
                               :to-role (%contract-system-role roles implementation))
                              violations))))))
              (when (%string-list-p composition)
                (dolist (system composition)
                  (unless (eq (%contract-system-role roles system) :host)
                    (push (%contract-violation
                           :service-contract-composition-not-host
                           id system
                           :from-role (%contract-system-role roles system))
                          violations)))))))
        (setf cycles (%cycles contract-graph))
        (let ((statuses (mapcar (lambda (id)
                                  (getf (gethash id by-id) :status))
                                seen-order)))
          (list :present t
                :total (length seen-order)
                :status-counts (list :active (count :active statuses)
                                     :reserved (count :reserved statuses)
                                     :planned (count :planned statuses))
                :violations (nreverse violations)
                :cycles cycles))))))

(defun %package-entries (pathnames)
  (let ((entries '())
        (seen (make-hash-table :test #'equal)))
    (dolist (pathname pathnames)
      (let* ((form (%read-defpackage-form pathname))
             (name (%defpackage-name form))
             (previous (gethash name seen)))
        (when previous
          (error "Duplicate defpackage ~A in ~A and ~A."
                 name previous pathname))
        (setf (gethash name seen) pathname)
        (push (list :name name
                    :dependencies (%defpackage-dependencies form)
                    :source pathname)
              entries)))
    (sort entries #'string< :key (lambda (entry) (getf entry :name)))))

(defun %build-graph (entries)
  (let ((names (mapcar (lambda (entry) (getf entry :name)) entries)))
    (mapcar (lambda (entry)
              (cons (getf entry :name)
                    (remove-if-not
                     (lambda (dependency)
                       (member dependency names :test #'string=))
                     (getf entry :dependencies))))
            entries)))

(defun %canonical-cycle (cycle)
  (let* ((body (butlast cycle))
         (smallest (reduce (lambda (left right)
                             (if (string< left right) left right))
                           body))
         (start (position smallest body :test #'string=))
         (rotated (append (subseq body start) (subseq body 0 start))))
    (append rotated (list (first rotated)))))

(defun %cycles (graph)
  (let ((state (make-hash-table :test #'equal))
        (stack '())
        (cycles '()))
    (labels ((dependencies (name)
               (cdr (assoc name graph :test #'string=)))
             (visit (name)
               (setf (gethash name state) :gray)
               (push name stack)
               (dolist (dependency (dependencies name))
                 (case (gethash dependency state)
                   (:gray
                    (let* ((position (position dependency stack :test #'string=))
                           (cycle (append
                                   (reverse (subseq stack 0 (1+ position)))
                                   (list dependency))))
                      (push (%canonical-cycle cycle) cycles)))
                   ((nil)
                    (visit dependency))))
               (setf (gethash name state) :black)
               (pop stack)))
      (dolist (entry graph)
        (unless (gethash (car entry) state)
          (visit (car entry))))
      (sort (remove-duplicates cycles :test #'equal)
            #'string<
            :key (lambda (cycle)
                   (format nil "~{~A~^->~}" cycle))))))

(defun %forbidden-edge-rule (from-role to-role from to)
  (cond
    ((and (eq from-role :protocol) (not (eq to-role :protocol)))
     :protocol-boundary)
    ((and (member from-role '(:core :protocol/provider))
          (eq to-role :host))
     :capability-host-boundary)
    ((and (eq from-role :core) (eq to-role :protocol/provider))
     :core-provider-boundary)
    ((and (eq from-role :host) (eq to-role :plugin))
     :host-plugin-boundary)
    ((and (eq from-role :plugin) (eq to-role :host))
     :plugin-host-boundary)
    ((and (eq from-role :plugin)
          (member to-role '(:core :protocol/provider)))
     :plugin-capability-boundary)
    ((and (eq from-role :plugin)
          (eq to-role :plugin)
          (not (string= from to)))
     :plugin-plugin-boundary)
    ((and (member from-role '(:core :protocol/provider))
          (eq to-role :plugin))
     :capability-plugin-boundary)
    (t nil)))

(defun %role-memberships (name)
  (remove nil
          (list (when (member name *protocol-packages* :test #'string=) :protocol)
                (when (member name *host-application-packages* :test #'string=) :host)
                (when (member name *core-packages* :test #'string=) :core)
                (when (member name *provider-packages* :test #'string=)
                  :protocol/provider))))

(defun %violations (entries graph)
  (let ((roles (make-hash-table :test #'equal))
        (violations '()))
    (dolist (entry entries)
      (setf (gethash (getf entry :name) roles) (getf entry :role)))
    (dolist (name (remove-duplicates
                   (append *protocol-packages* *host-application-packages*
                           *core-packages* *provider-packages*)
                   :test #'string=))
      (let ((memberships (%role-memberships name)))
        (when (> (length memberships) 1)
          (push (list :rule :duplicate-role-allowlist
                      :from name :to nil
                      :from-role (first memberships)
                      :to-role (second memberships)
                      :detail "package appears in multiple role allowlists")
                violations))))
    (dolist (entry entries)
      (let ((name (getf entry :name))
            (role (getf entry :role)))
        (when (and (eq (getf entry :kind) :production) (null role))
          (push (list :rule :unclassified-package
                      :from name :to nil
                      :from-role role :to-role nil)
                violations))))
    (dolist (edge graph)
      (let* ((from (car edge))
             (from-role (gethash from roles)))
        (dolist (to (cdr edge))
          (let* ((to-role (gethash to roles))
                 (rule (%forbidden-edge-rule from-role to-role from to)))
            (when rule
              (push (list :rule rule
                          :from from :to to
                          :from-role from-role :to-role to-role)
                    violations))))))
    (sort (remove-duplicates violations :test #'equal)
          #'string<
          :key (lambda (violation)
                 (format nil "~A/~A/~A"
                         (getf violation :rule)
                         (getf violation :from)
                         (or (getf violation :to) ""))))))

(defun %label (value)
  (cond
    ((symbolp value) (string-downcase (symbol-name value)))
    ((stringp value) value)
    (t (format nil "~A" value))))

(defun %role-count (entries role)
  (count role entries :key (lambda (entry) (getf entry :role)) :test #'eq))

(defun %format-role-summary (entries)
  (format nil "protocol=~D host/application=~D core=~D protocol/provider=~D plugin=~D"
          (%role-count entries :protocol)
          (%role-count entries :host)
          (%role-count entries :core)
          (%role-count entries :protocol/provider)
          (%role-count entries :plugin)))

(defun %manifest-cycles (manifests)
  (%cycles (mapcar (lambda (manifest)
                     (cons (getf manifest :id) (getf manifest :depends-on)))
                   manifests)))

(defun %format-report (entries graph cycles manifest-cycles violations manifests
                       contract-report host-audit)
  (let* ((production-count
           (count :production entries :key (lambda (entry) (getf entry :kind)) :test #'eq))
         (plugin-count
           (count :plugin entries :key (lambda (entry) (getf entry :kind)) :test #'eq))
         (contract-cycles (getf contract-report :cycles)))
    (with-output-to-string (stream)
      (format stream "All-Plugin boundary check: ~D production packages, ~D plugin packages, ~D plugin manifests~%"
              production-count plugin-count (length manifests))
      (format stream "Roles: ~A~%" (%format-role-summary entries))
      (format stream "Host allowlist: ~D reviewed packages (~{~A~^, ~})~%"
              (length *host-application-packages*)
              (sort (copy-list *host-application-packages*) #'string<))
      (when (getf host-audit :present)
        (let ((exceptions (getf host-audit :exceptions)))
          (if exceptions
              (format stream "Host core plugin exceptions: ~D reviewed (~{~A~^; ~})~%"
                      (length exceptions)
                      (mapcar (lambda (pair)
                                (format nil "~A -> :~A"
                                        (car pair)
                                        (%label (cdr pair))))
                              exceptions))
              (format stream "Host core plugin exceptions: none~%"))))
      (if cycles
          (progn
            (format stream "Package cycles: ~D~%" (length cycles))
            (dolist (cycle cycles)
              (format stream "  ~{~A~^ -> ~}~%" cycle)))
          (format stream "Package cycles: none~%"))
      (if manifest-cycles
          (progn
            (format stream "Plugin manifest cycles: ~D~%" (length manifest-cycles))
            (dolist (cycle manifest-cycles)
              (format stream "  ~{~A~^ -> ~}~%" cycle)))
          (format stream "Plugin manifest cycles: none~%"))
      (when (getf contract-report :present)
        (let ((counts (getf contract-report :status-counts)))
          (format stream "Service contracts: ~D (active=~D, reserved=~D, planned=~D)~%"
                  (getf contract-report :total)
                  (getf counts :active)
                  (getf counts :reserved)
                  (getf counts :planned)))
        (if contract-cycles
            (progn
              (format stream "Service contract dependency cycles: ~D~%"
                      (length contract-cycles))
              (dolist (cycle contract-cycles)
                (format stream "  ~{~A~^ -> ~}~%" cycle)))
            (format stream "Service contract dependency cycles: none~%")))
      (if violations
          (progn
            (format stream "Violations: ~D~%" (length violations))
            (dolist (violation violations)
              (format stream "  - [~A] ~A -> ~A (roles ~A -> ~A)"
                      (%label (getf violation :rule))
                      (%label (getf violation :from))
                      (%label (or (getf violation :to) "<none>"))
                      (%label (getf violation :from-role))
                      (%label (getf violation :to-role)))
              (when (getf violation :contract)
                (format stream " [contract ~A]"
                        (%label (getf violation :contract))))
              (when (getf violation :detail)
                (format stream " (~A)" (getf violation :detail)))
              (terpri stream)))
          (format stream "Violations: none~%")))))

;;; Context usage guard
;;;
;;; The service registry is the only authoritative service source. Service
;;; context keys are removed; hook and adapter injections use plugin
;;; construction/config or service resolution. Context operations may only use
;;; the closed infrastructure allowlist, currently the kernel diagnostics sink
;;; injection key, and that key is additionally restricted to the kernel
;;; diagnostics implementation file.

(defparameter *allowed-infrastructure-context-keys*
  '("ailh-kernel/diagnostics")
  "Infrastructure context keys permitted in production source.")

(defparameter *infrastructure-context-key-files*
  '(("ailh-kernel/diagnostics" . ("src/kernel/diagnostics.lisp")))
  "Production files permitted to operate directly on restricted infrastructure context keys.")

(defun %normalize-context-key-name (value)
  (let* ((raw (cond
                ((symbolp value) (symbol-name value))
                ((stringp value) value)
                (t (format nil "~A" value))))
         (trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) raw))
         (without-colon (if (and (plusp (length trimmed))
                                 (char= (char trimmed 0) #\:))
                            (subseq trimmed 1)
                            trimmed)))
    (string-downcase without-colon)))

(defun %context-key-definition-value (form)
  (let ((head (first form)))
    (when (and (symbolp head)
               (member (string-upcase (symbol-name head))
                       '("DEFCONSTANT" "DEFPARAMETER" "DEFVAR")
                       :test #'string=)
               (symbolp (second form))
               (cddr form))
      (let ((value (third form)))
        (when (and (consp value)
                   (symbolp (first value))
                   (string-equal (symbol-name (first value)) "QUOTE")
                   (second value))
          (setf value (second value)))
        (when (or (keywordp value) (symbolp value) (stringp value))
          (%normalize-context-key-name value))))))

(defun %context-operation-key-name (form constants)
  (let* ((head (first form))
         (operation (and (symbolp head) (string-upcase (symbol-name head)))))
    (when (member operation
                  '("CONTEXT-GET" "CONTEXT-HAS-P" "CONTEXT-SET" "CONTEXT-REMOVE")
                  :test #'string=)
      (let* ((raw (third form))
             (value (if (and (consp raw)
                             (symbolp (first raw))
                             (string-equal (symbol-name (first raw)) "QUOTE"))
                        (second raw)
                        raw)))
        (cond
          ((or (keywordp value) (stringp value))
           (values (%normalize-context-key-name value) operation))
          ((symbolp value)
           (values (gethash (symbol-name value) constants) operation))
          (t (values nil operation)))))))

(defun %normalize-relative-source-path (relative)
  (substitute #\/ #\\ (string-downcase relative)))

(defun %context-operation-key-listed-p (key-name)
  (and key-name
       (member key-name *allowed-infrastructure-context-keys* :test #'string=)))

(defun %context-operation-file-allowed-p (key-name relative)
  (let ((allowed-files
          (cdr (assoc key-name *infrastructure-context-key-files* :test #'string=))))
    (or (null allowed-files)
        (member (%normalize-relative-source-path relative)
                allowed-files :test #'string=))))

(defun %source-package-symbol-char-p (character)
  (or (alphanumericp character)
      (find character "+-*/<>=!?%&._~$" :test #'char=)))

(defun %make-placeholder-package (name placeholder-packages)
  (let ((package-name (string-upcase name)))
    (or (gethash package-name placeholder-packages)
        (let ((package (find-package package-name)))
          (if package
              nil
              (let ((created (make-package package-name :use '())))
                (setf (gethash package-name placeholder-packages) created)
                created))))))

(defun %ensure-source-packages (files package-names)
  (let ((placeholder-packages (make-hash-table :test #'equal)))
    (dolist (name package-names)
      (%make-placeholder-package name placeholder-packages))
    (dolist (pathname files)
      (let* ((text (uiop:read-file-string pathname))
             (length (length text)))
        (loop for index from 0 below length
              when (char= (char text index) #\:)
                do (let ((previous-colon-p
                           (and (> index 0)
                                (char= (char text (1- index)) #\:))))
                     (unless previous-colon-p
                       (let ((start index))
                         (loop while (and (> start 0)
                                          (%source-package-symbol-char-p
                                           (char text (1- start))))
                               do (decf start))
                         (when (and (< start index)
                                    (not (and (> start 0)
                                              (char= (char text (1- start)) #\#))))
                           (let* ((package-name
                                    (subseq text start index))
                                  (package
                                    (or (gethash (string-upcase package-name)
                                                 placeholder-packages)
                                        (%make-placeholder-package
                                         package-name placeholder-packages))))
                             (when package
                               (let ((position (1+ index)))
                                 (loop while (and (< position length)
                                                  (%source-package-symbol-char-p
                                                   (char text position)))
                                       do (incf position))
                                 (let ((symbol-name
                                         (subseq text (1+ index) position)))
                                   (unless (zerop (length symbol-name))
                                     (export
                                      (intern (string-upcase symbol-name)
                                              package)
                                      package)))))))))))))))

(defun %service-context-key-violations (root package-names)
  (let* ((files (%find-lisp-files (merge-pathnames "src/" root)))
         (constants (make-hash-table :test #'equal))
         (violations '()))
    (%ensure-source-packages files package-names)
    (dolist (pathname files)
      (dolist (form (%read-source-forms pathname))
        (%walk-source-conses
         form
         (lambda (node)
           (let ((name (%context-key-definition-value node)))
             (when name
               (setf (gethash (string-upcase (symbol-name (second node)))
                              constants)
                     name)))))))
    (dolist (pathname files)
      (let ((relative (enough-namestring pathname root)))
        (unless (string= (substitute #\/ #\\ (string-downcase relative))
                         "src/kernel/context.lisp")
          (dolist (form (%read-source-forms pathname))
            (%walk-source-conses
             form
             (lambda (node)
               (multiple-value-bind (key-name operation)
                   (%context-operation-key-name node constants)
                 (when operation
                   (cond
                     ((null key-name)
                      (push (list :rule :context-key-bypasses-service-registry
                                  :from relative
                                  :to nil
                                  :from-role :context-operation
                                  :to-role :service-key
                                  :detail
                                  (format nil "~A uses a dynamic context key outside kernel/context.lisp; use a permitted infrastructure key or the service registry"
                                          operation))
                            violations))
                     ((not (%context-operation-key-listed-p key-name))
                      (push (list :rule :context-key-bypasses-service-registry
                                  :from relative
                                  :to key-name
                                  :from-role :context-operation
                                  :to-role :service-key
                                  :detail
                                  (format nil "~A on non-allowlisted context key ~A; only infrastructure keys are permitted, and services must resolve through the service registry"
                                          operation key-name))
                            violations))
                     ((not (%context-operation-file-allowed-p key-name relative))
                      (push (list :rule :context-key-bypasses-service-registry
                                  :from relative
                                  :to key-name
                                  :from-role :context-operation
                                  :to-role :service-key
                                  :detail
                                  (format nil "~A on infrastructure context key ~A is restricted to ~{~A~^, ~}; use CONTEXT-DIAGNOSTICS-SINK instead"
                                          operation key-name
                                          (cdr (assoc key-name
                                                      *infrastructure-context-key-files*
                                                      :test #'string=))))
                            violations)))))))))))
    (sort (remove-duplicates violations :test #'equal)
          #'string<
          :key (lambda (violation)
                 (format nil "~A/~A/~A"
                         (getf violation :rule)
                         (or (getf violation :from) "")
                         (or (getf violation :to) ""))))))


(defun %script-root ()
  (let ((script (or *load-truename* *compile-file-truename*)))
    (if script
        (uiop:pathname-parent-directory-pathname
         (uiop:pathname-directory-pathname script))
        (uiop:ensure-directory-pathname (truename ".")))))

(defun %print-usage (&optional (stream *standard-output*))
  (format stream "Usage: scripts/check-all-plugin-boundaries.sh [PROJECT_ROOT]~%~
Checks All-Plugin host/protocol/capability/provider/plugin package boundaries,~%~
forbidden imports, package cycles, plugin-manifest dependency cycles,~%~
service contract inventory ownership/implementation boundaries, and context~%~
usage outside the reviewed non-service key allowlist.~%"))

(defun main (arguments)
  (cond
    ((and arguments
          (member (first arguments) '("-h" "--help") :test #'string=))
     (%print-usage)
     0)
    ((> (length arguments) 1)
     (format *error-output*
             "ERROR: expected at most one PROJECT_ROOT argument.~%")
     (%print-usage *error-output*)
     2)
    ((and arguments
          (uiop:string-prefix-p "-" (first arguments)))
     (format *error-output* "ERROR: unknown argument ~S.~%" (first arguments))
     (%print-usage *error-output*)
     2)
    (t
     (let* ((root (if arguments
                      (uiop:ensure-directory-pathname (pathname (first arguments)))
                      (%script-root)))
            (source-files (%find-files-named
                           (merge-pathnames "src/" root) "package.lisp"))
            (plugin-files (%find-files-named
                           (merge-pathnames "examples/plugins/" root) "package.lisp"))
            (production-entries (%package-entries source-files))
            (plugin-entries (%package-entries plugin-files)))
       (when (null production-entries)
         (error "No production package definitions found under ~A."
                (merge-pathnames "src/" root)))
       (setf production-entries
             (mapcar (lambda (entry)
                       (append entry
                               (list :kind :production
                                     :role (%production-role (getf entry :name)))))
                     production-entries))
       (setf plugin-entries
             (mapcar (lambda (entry)
                       (append entry (list :kind :plugin :role :plugin)))
                     plugin-entries))
       (let* ((entries (append production-entries plugin-entries))
              (duplicates
                (loop for entry in entries
                      for name = (getf entry :name)
                      when (> (count name entries
                                     :key (lambda (candidate)
                                            (getf candidate :name))
                                     :test #'string=)
                               1)
                        collect name))
              (graph (%build-graph entries))
              (cycles (%cycles graph))
              (manifests (%plugin-manifests root))
              (manifest-cycles (%manifest-cycles manifests))
              (contract-report (%validate-service-contract-inventory
                                root entries graph))
              (host-audit (%audit-host-core-plugins root entries))
              (context-key-violations
                (%service-context-key-violations
                 root (mapcar (lambda (entry) (getf entry :name)) entries)))
              (violations
                (sort (remove-duplicates
                       (append (%violations entries graph)
                               (getf contract-report :violations)
                               (getf host-audit :violations)
                               context-key-violations)
                       :test #'equal)
                      #'string<
                      :key (lambda (violation)
                             (format nil "~A/~A/~A/~A"
                                     (getf violation :rule)
                                     (%label (getf violation :from))
                                     (%label (or (getf violation :to) ""))
                                     (or (getf violation :contract) "")))))
              (contract-cycles (getf contract-report :cycles)))
         (when duplicates
           (error "Duplicate package definitions across production/plugins: ~S"
                  (remove-duplicates duplicates :test #'string=)))
         (write-string (%format-report entries graph cycles manifest-cycles
                                        violations manifests contract-report
                                        host-audit))
         (if (or cycles manifest-cycles contract-cycles violations)
             1
             0))))))

(let ((arguments (uiop:command-line-arguments)))
  (handler-case
      (let ((exit-code (main arguments)))
        (finish-output)
        (uiop:quit exit-code))
    (error (condition)
      (format *error-output* "ERROR: ~A~%" condition)
      (finish-output *error-output*)
      (uiop:quit 1))))
