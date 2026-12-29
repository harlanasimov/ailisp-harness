(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defparameter *system-boundary-meta-systems*
  '("ailh" "ailh-product" "ailh-plugin-hello" "ailh-tests"))

(defparameter *system-boundary-package-name-exceptions* nil)

(defparameter *system-boundary-allowed-external-dependencies*
  '("clingon")
  "External ASDF systems approved as direct dependencies of project systems.")

(defun %system-boundary-module-systems ()
  (sort (remove-if
         (lambda (name)
           (member name *system-boundary-meta-systems* :test #'string=))
         (remove-if-not
          (lambda (name)
            (or (string= name "ailh")
                (uiop:string-prefix-p "ailh-" name)))
          (mapcar #'string-downcase (asdf:registered-systems))))
        #'string<))

(defun %system-boundary-component-files (system)
  (let ((files '()))
    (labels ((walk (component)
               (cond
                 ((typep component 'asdf:module)
                  (dolist (child (asdf:module-components component))
                    (walk child)))
                 ((typep component 'asdf:cl-source-file)
                  (push (asdf:component-pathname component) files)))))
      (walk (asdf:find-system system))
      (nreverse files))))

(defun %system-boundary-package-files (files)
  (remove-if-not (lambda (pathname)
                   (string-equal "package" (pathname-name pathname)))
                 files))

(defun %system-boundary-defpackage-form (pathname)
  (with-open-file (stream pathname
                          :direction :input
                          :external-format :utf-8)
    (let ((*read-eval* nil))
      (loop for form = (read stream nil :eof)
            until (eq form :eof)
            when (and (consp form)
                      (symbolp (first form))
                      (string-equal (symbol-name (first form)) "DEFPACKAGE"))
              return form))))

(defun %system-boundary-designator-name (designator)
  (etypecase designator
    (symbol (string-downcase (symbol-name designator)))
    (string (string-downcase designator))))

(defun %system-boundary-defpackage-name (form)
  (%system-boundary-designator-name (second form)))

(defun %system-boundary-defpackage-dependencies (form)
  (let ((dependencies '()))
    (dolist (option (cddr form))
      (when (and (consp option) (symbolp (first option)))
        (let ((key (string-downcase (symbol-name (first option)))))
          (cond
            ((string= key "use")
             (dolist (designator (rest option))
               (when (or (symbolp designator) (stringp designator))
                 (push (%system-boundary-designator-name designator) dependencies))))
            ((or (string= key "import-from")
                 (string= key "shadowing-import-from"))
             (let ((designator (second option)))
               (when (or (symbolp designator) (stringp designator))
                 (push (%system-boundary-designator-name designator) dependencies))))))))
    (sort (remove-duplicates dependencies :test #'string=) #'string<)))

(defun %system-boundary-defpackage-export-names (form)
  (let ((export-option
          (find-if (lambda (option)
                     (and (consp option)
                          (eq (first option) :export)))
                   (cddr form))))
    (when export-option
      (mapcar #'%system-boundary-designator-name (rest export-option)))))

(defun %system-boundary-package-names (system)
  (sort (mapcar (lambda (pathname)
                  (let ((form (%system-boundary-defpackage-form pathname)))
                    (unless form
                      (error "No defpackage form found in ~A." pathname))
                    (%system-boundary-defpackage-name form)))
                (%system-boundary-package-files
                 (%system-boundary-component-files system)))
        #'string<))

(defun %system-boundary-package-owners (systems)
  (let ((owners (make-hash-table :test #'equal)))
    (dolist (system systems)
      (dolist (package (%system-boundary-package-names system))
        (let ((previous (gethash package owners)))
          (is (null previous)
              "package ~A is owned by both ~A and ~A" package previous system)
          (setf (gethash package owners) system))))
    owners))

(defun %system-boundary-derived-dependencies (system package-owners)
  (let* ((files (%system-boundary-component-files system))
         (package-files (%system-boundary-package-files files))
         (owned-packages (%system-boundary-package-names system))
         (all-packages (loop for package being the hash-keys of package-owners
                             collect package))
         (dependencies '()))
    (flet ((add-package-dependency (package)
             (let ((owner (gethash package package-owners)))
               (when (and owner (not (string= owner system)))
                 (pushnew owner dependencies :test #'string=)))))
      (dolist (pathname package-files)
        (let ((form (%system-boundary-defpackage-form pathname)))
          (when form
            (dolist (dependency (%system-boundary-defpackage-dependencies form))
              (add-package-dependency dependency)))))
      (dolist (pathname files)
        (unless (member pathname package-files :test #'equal)
          (let ((source (uiop:read-file-string pathname)))
            (dolist (package all-packages)
              (when (and (not (member package owned-packages :test #'string=))
                         (search (format nil "~A:" package) source))
                (add-package-dependency package)))))))
    (sort dependencies #'string<)))

(defun %system-boundary-cycle-p (graph)
  (let ((state (make-hash-table :test #'equal)))
    (labels ((visit (name)
               (case (gethash name state)
                 (:gray t)
                 (:black nil)
                 (otherwise
                  (setf (gethash name state) :gray)
                  (if (some (lambda (dependency)
                              (or (eq (gethash dependency state) :gray)
                                  (and (null (gethash dependency state))
                                       (visit dependency))))
                            (gethash name graph))
                      t
                      (progn
                        (setf (gethash name state) :black)
                        nil))))))
      (some (lambda (name)
              (and (null (gethash name state))
                   (visit name)))
            (loop for name being the hash-keys of graph collect name)))))

(test system-vs-package-dependency-boundaries
  (let* ((systems (%system-boundary-module-systems))
         (owners (%system-boundary-package-owners systems))
         (graph (make-hash-table :test #'equal)))
    (is (> (length systems) 25))
    (dolist (system systems)
      (let ((packages (%system-boundary-package-names system)))
        (is (not (null packages))
            "production system ~A must own at least one package" system)
        (if (string= system "ailh-foundation")
            (is (equal '("ailh-config" "ailh-definition-registry"
                         "ailh-event-catalog" "ailh-ir" "ailh-json"
                         "ailh-telemetry" "ailh-transport")
                       packages)
                "ailh-foundation must own exactly the shared foundation packages")
            (progn
              (is (= 1 (length packages))
                  "system ~A must own exactly one package" system)
              (let ((expected
                      (or (cdr (assoc system
                                      *system-boundary-package-name-exceptions*
                                      :test #'string=))
                          system)))
                (is (string= expected (first packages))
                    "system ~A must own package ~A" system expected))))))
    (dolist (system systems)
      (let* ((derived (%system-boundary-derived-dependencies system owners))
             (declared (sort (%direct-system-dependencies system) #'string<))
             (project-declared
               (remove-if-not (lambda (dependency)
                                (member dependency systems :test #'string=))
                              declared))
             (external-declared
               (set-difference declared project-declared :test #'string=)))
        (setf (gethash system graph) derived)
        (is (equal derived project-declared)
            "system ~A direct dependencies ~S must equal package dependency set ~S"
            system project-declared derived)
        (is (subsetp external-declared
                     *system-boundary-allowed-external-dependencies*
                     :test #'string=)
            "system ~A has unapproved external dependencies ~S"
            system external-declared)))
    (is (not (%system-boundary-cycle-p graph))
        "ASDF production system dependency graph must be acyclic")
    (is (null (gethash "ailh-platform" graph)))
    (is (equal '("ailh-platform") (gethash "ailh-kernel" graph)))
    (is (equal '("ailh-kernel" "ailh-platform")
               (gethash "ailh-foundation" graph)))
    (is (equal '("ailh-kernel") (gethash "ailh-agent-protocol" graph)))
    (is (not (member "ailh-llm-providers" (gethash "ailh-llm" graph)
                     :test #'string=)))
    (is (member "ailh-llm" (gethash "ailh-llm-providers" graph) :test #'string=))
    (dolist (system '("ailh-agent-codec" "ailh-context" "ailh-context-bridge"))
      (is (member system (%direct-system-dependencies "ailh-product") :test #'string=)))
    (dolist (system '("ailh-agent-codec" "ailh-context-bridge"))
      (is (member "ailh-agent-runtime" (%direct-system-dependencies system)
                  :test #'string=)))
    (is (not (member "ailh-agent-runtime"
                     (%direct-system-dependencies "ailh-context")
                     :test #'string=)))
    (is (not (member "ailh-orchestration" (gethash "ailh-control" graph)
                     :test #'string=))
        "ailh-control must consume orchestration through the runtime protocol")
    (is (not (member "ailh-product-adapter" (gethash "ailh-control" graph)
                     :test #'string=))
        "ailh-control must not depend on a removed product-adapter facade")
    (is (not (member "ailh-orchestration-runtime" (gethash "ailh-control" graph)
                     :test #'string=))
        "ailh-control must depend on the orchestration runtime protocol, not implementation")
    (is (member "ailh-orchestration-runtime-protocol"
                (gethash "ailh-control" graph) :test #'string=))
    (let ((registered (mapcar #'string-downcase (asdf:registered-systems))))
      (dolist (removed '("ailh-agent" "ailh-agent-lifecycle"))
        (is (not (member removed registered :test #'string=))
            "legacy agent system ~A must stay removed" removed)))
    (is (equal systems
               (sort (%direct-system-dependencies "ailh-product") #'string<))
        "ailh-product must depend on exactly every production module system")
    (is (equal '("ailh-product") (%direct-system-dependencies "ailh")))))

(defparameter *reviewed-export-budgets*
  '((:ailh-kernel "src/kernel/package.lisp" . 793)
    (:ailh-services "src/services/package.lisp" . 340)))

(test kernel-and-services-export-budgets
  (let ((root (asdf:system-source-directory "ailh")))
    (dolist (entry *reviewed-export-budgets*)
      (destructuring-bind (package-name relative-path . budget) entry
        (let* ((package-name-string (string-downcase (symbol-name package-name)))
               (package (find-package package-name))
               (form (%system-boundary-defpackage-form
                      (merge-pathnames relative-path root)))
               (exports (%system-boundary-defpackage-export-names form))
               (unique (remove-duplicates exports :test #'string=))
               (external '())
               (foreign '()))
          (is (not (null form))
              "~A must have a readable package definition" package-name-string)
          (is (= (length exports) (length unique))
              "~A :export list must not contain duplicate symbols"
              package-name-string)
          (is (<= (length unique) budget)
              "~A exports ~D symbols, exceeding the reviewed budget of ~D"
              package-name-string (length unique) budget)
          (do-external-symbols (symbol package)
            (push (symbol-name symbol) external)
            (unless (eq (symbol-package symbol) package)
              (push (symbol-name symbol) foreign)))
          (is (= (length unique) (length external))
              "~A external symbol count must match its :export list"
              package-name-string)
          (is (null (sort foreign #'string<))
              "~A must not re-export foreign symbols: ~{~A~^, ~}"
              package-name-string foreign))))))

(test services-export-surface-is-service-owned
  (let* ((root (asdf:system-source-directory "ailh"))
         (package (find-package :ailh-services))
         (form (%system-boundary-defpackage-form
                (merge-pathnames "src/services/package.lisp" root)))
         (exports (%system-boundary-defpackage-export-names form))
         (re-exports '()))
    (is (not (null form)))
    (is (not (null exports)))
    (is (= (length exports)
           (length (remove-duplicates exports :test #'string=)))
        "ailh-services :export list must not contain duplicate symbols")
    (do-external-symbols (symbol package)
      (unless (eq (symbol-package symbol) package)
        (push (symbol-name symbol) re-exports)))
    (is (null (sort re-exports #'string<))
        "ailh-services must not re-export symbols owned by lower layers: ~{~A~^, ~}"
        re-exports)
    (dolist (name '("HARNESS-ERROR"
                    "UNKNOWN-SESSION"
                    "CONTROL-RESYNC-REQUIRED"
                    "CONTROL-PROTOCOL-ERROR"
                    "CONTROL-PROTOCOL-ERROR-CODE"
                    "CONTROL-PROTOCOL-ERROR-REASON"
                    "CONTROL-CLIENT-ERROR"
                    "CONTROL-CLIENT-TRANSPORT-ERROR"
                    "CONTROL-REMOTE-ERROR"))
      (multiple-value-bind (symbol status) (find-symbol name package)
        (declare (ignore symbol))
        (is (not (eq status :external))
            "old services re-export ~A must not remain external" name)))
    (dolist (name '("SERVICE-ERROR-KIND"
                    "SERVICE-UNKNOWN-SESSION"
                    "SERVICE-CONTROL-RESYNC-REQUIRED"
                    "SERVICE-CONTROL-ERROR"
                    "SERVICE-CONTROL-ERROR-CODE"
                    "SERVICE-CONTROL-ERROR-REASON"
                    "SERVICE-CONTROL-CLIENT-ERROR"
                    "SERVICE-CONTROL-CLIENT-TRANSPORT-ERROR"
                    "SERVICE-CONTROL-REMOTE-ERROR"
                    "READ-SAFE-PROFILE-FILE"
                    "FORMAT-HEALTH-REPORT"
                    "FORMAT-PLUGIN-REPORT"
                    "SERVICE-READ-PROFILE-FILE"
                    "SERVICE-FORMAT-HEALTH-REPORT"
                    "SERVICE-FORMAT-PLUGIN-REPORT"))
      (multiple-value-bind (symbol status) (find-symbol name package)
        (is (eq status :external)
            "service-owned API ~A must be exported" name)
        (is (eq package (symbol-package symbol))
            "service-owned API ~A must be interned in ailh-services" name)))))
