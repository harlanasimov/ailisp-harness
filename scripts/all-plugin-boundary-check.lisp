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
    "ailh-agent-protocol")
  "Non-plugin kernel, platform, foundation, and stable protocol libraries.")

(defparameter *host-application-packages*
  '("ailh-boot"
    "ailh-cli"
    "ailh-control"
    "ailh-management"
    "ailh-product-adapter"
    "ailh-protocols"
    "ailh-runtime"
    "ailh-services")
  "Current host/application composition packages; capability, protocol, and
plugin packages must not import these. Some entries are transitional target
core plugins until AP4/AP5 splits them.")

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
    "ailh-persistence"
    "ailh-security"
    "ailh-session"
    "ailh-skills"
    "ailh-tools"
    "ailh-workflow")
  "Core capability packages that will become built-in core plugins.")

(defparameter *provider-packages*
  '("ailh-llm-providers"
    "ailh-execution-adapters")
  "Concrete provider/adapter packages that will become provider plugins.")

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

(defun %violations (entries graph)
  (let ((roles (make-hash-table :test #'equal))
        (violations '()))
    (dolist (entry entries)
      (setf (gethash (getf entry :name) roles) (getf entry :role)))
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

(defun %format-report (entries graph cycles manifest-cycles violations manifests)
  (let* ((production-count
           (count :production entries :key (lambda (entry) (getf entry :kind)) :test #'eq))
         (plugin-count
           (count :plugin entries :key (lambda (entry) (getf entry :kind)) :test #'eq)))
    (with-output-to-string (stream)
      (format stream "All-Plugin boundary check: ~D production packages, ~D plugin packages, ~D plugin manifests~%"
              production-count plugin-count (length manifests))
      (format stream "Roles: ~A~%" (%format-role-summary entries))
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
      (if violations
          (progn
            (format stream "Violations: ~D~%" (length violations))
            (dolist (violation violations)
              (format stream "  - [~A] ~A -> ~A (roles ~A -> ~A)~%"
                      (%label (getf violation :rule))
                      (getf violation :from)
                      (or (getf violation :to) "<none>")
                      (%label (getf violation :from-role))
                      (%label (getf violation :to-role)))))
          (format stream "Violations: none~%")))))

(defun %script-root ()
  (let ((script (or *load-truename* *compile-file-truename*)))
    (if script
        (uiop:pathname-parent-directory-pathname
         (uiop:pathname-directory-pathname script))
        (uiop:ensure-directory-pathname (truename ".")))))

(defun %print-usage (&optional (stream *standard-output*))
  (format stream "Usage: scripts/check-all-plugin-boundaries.sh [PROJECT_ROOT]~%~
Checks All-Plugin host/protocol/capability/provider/plugin package boundaries,~%~
forbidden imports, package cycles, and plugin-manifest dependency cycles.~%"))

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
              (violations (%violations entries graph)))
         (when duplicates
           (error "Duplicate package definitions across production/plugins: ~S"
                  (remove-duplicates duplicates :test #'string=)))
         (write-string (%format-report entries graph cycles manifest-cycles
                                        violations manifests))
         (if (or cycles manifest-cycles violations)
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
