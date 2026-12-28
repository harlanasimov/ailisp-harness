(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defun %r0-read-file (relative)
  (uiop:read-file-string
   (merge-pathnames relative (asdf:system-source-directory "ailh"))))

(defun %r0-collapsed-text (text)
  (with-output-to-string (out)
    (let ((last-space nil))
      (loop for char across text
            do (if (member char '(#\Space #\Tab #\Newline #\Return))
                   (unless last-space
                     (write-char #\Space out)
                     (setf last-space t))
                   (progn
                     (write-char char out)
                     (setf last-space nil)))))))

(test r0-target-module-map-and-naming-are-frozen
  (let ((architecture (%r0-read-file "docs/architecture.md"))
        (decisions (%r0-read-file "docs/architecture-decisions.md"))
        (dependencies (%r0-read-file "docs/package-dependencies.md")))
    (is (search "### Target refactor module map (R0)" architecture))
    (is (search "### Target concept naming (R0)" architecture))
    (dolist (token '("| `ailh-runtime` | L3 | Delete |"
                     "| `ailh-agent` | L2 | Rename, merge |"
                     "| `ailh-agent-lifecycle` | L2 | Merge, delete |"))
      (is (search token architecture)
          "R0 target module disposition missing: ~A" token))
    (dolist (name '("ailh-platform" "ailh-kernel" "ailh-foundation"
                    "ailh-agent-runtime" "ailh-workspace" "ailh-task"
                    "ailh-recovery" "ailh-capability" "ailh-identity"
                    "ailh-governance" "ailh-isolation" "ailh-memory"
                    "ailh-inference" "ailh-image" "ailh-change" "ailh-dsl"
                    "ailh-operations" "ailh-evaluation" "ailh-devtools"
                    "ailh-testing"))
      (is (search (format nil "`~A`" name) architecture)
          "R0 target module ~A must be named in architecture" name))
    (dolist (term '("fiber-supervisor" "effect-pipeline" "auth-capability"
                    "runtime-capability" "skill-bundle" "workspace-root"
                    "execution-backend" "isolation-level" "undo-record"
                    "recovery-plan" "checkpoint"))
      (is (search (format nil "`~A`" term) architecture)
          "R0 canonical name ~A must be documented" term))
    (dolist (decision '("## D31 — Freeze a compatibility-free target module map"
                        "## D32 — Freeze canonical runtime terminology"
                        "## D33 — Generate service contract artifacts from one source catalog"
                        "## D34 — Measure roadmap completion by RFC refactor acceptance"))
      (is (search decision decisions)
          "R0 architecture decision missing: ~A" decision))
    (is (search "## Target dependency directions (R0)" dependencies))
    (dolist (token '("ailh-session" "ailh-workspace" "ailh-task"
                     "ailh-content" "ailh-persistence"
                     "must not depend on `ailh-agent`"
                     "`ailh-isolation` sits below `ailh-execution-core`"
                     "`ailh-orchestration` and `ailh-workflow` both consume `ailh-task`"
                     "`ailh-security` never depends on `ailh-identity` or `ailh-governance`"
                     "`ailh-recovery` depends on `ailh-persistence`"
                     "`ailh-runtime` is deleted"
                     "`ailh-devtools`, and `ailh-testing` are L4 consumers"))
      (is (search token dependencies)
          "R0 target dependency rule missing: ~A" token))))

(test r0-roadmap-status-measures-refactor-acceptance
  (let ((roadmap (%r0-read-file "docs/roadmap.md")))
    (is (search "whether work is refactored to the new RFC architecture and"
                roadmap))
    (is (search "**Refactored**" roadmap))
    (is (search "**Partial**" roadmap))
    (is (search "**Baseline**" roadmap))
    (is (search "**Planned**" roadmap))
    (is (search "The former **Complete** status is retired" roadmap))
    (is (search "## RFC refactor status" roadmap))
    (is (not (search "| Complete |" roadmap)))
    (is (search "### M36 — Core runtime contract convergence (refactored)" roadmap))
    (with-input-from-string (stream roadmap)
      (loop for line = (read-line stream nil nil)
            while line
            when (and (>= (length line) 6)
                      (string= "| RFC-" (subseq line 0 6)))
              do (let* ((parts (uiop:split-string line :separator '(#\|)))
                        (status (string-trim " " (fourth parts))))
                   (is (member status '("Refactored" "Partial" "Baseline" "Planned")
                               :test #'string=)
                       "RFC roadmap row has non-refactor status ~S: ~A"
                       status line))))
    (dolist (heading '("### M36" "### M37" "### M38" "### M39" "### M40"
                       "### M41" "### M42" "### M43" "### M44" "### M45"
                       "### M46" "### M47" "### M48"))
      (is (search heading roadmap)))
    (dolist (status '("(baseline)" "(refactored)" "(planned)"))
      (is (search status roadmap)
          "milestone headings must use refactor status ~A" status))))

(test r0-waterfall-compatibility-alias-is-removed
  (is (not (member :waterfall ailh-kernel:+event-dispatch-modes+)))
  (is (not (ailh-kernel:event-dispatch-mode-p :waterfall)))
  (is (ailh-kernel:event-dispatch-mode-p :cascade))
  (dolist (relative '("src/kernel/typed-events.lisp"
                      "src/kernel/kernel-events.lisp"
                      "src/foundation/event-catalog/registry.lisp"))
    (is (not (search ":waterfall" (string-downcase (%r0-read-file relative))))
        "waterfall compatibility alias must be removed from ~A" relative))
  (is (not (search "`:waterfall`" (%r0-read-file "docs/developer-guide.md")))))

(test r0-service-contract-artifact-is-generated-from-source
  (let* ((pathname (merge-pathnames "docs/service-contracts.sexp"
                                    (asdf:system-source-directory "ailh")))
         (text (uiop:read-file-string pathname)))
    (is (search "Generated by scripts/contract-matrix.sh --write. Do not edit by hand."
                text))
    (is (search "Canonical source: src/boot/service-contract-catalog*.lisp"
                text))
    (with-open-file (stream pathname
                            :direction :input
                            :external-format :utf-8)
      (let ((*read-eval* nil)
            (*read-suppress* nil))
        (let ((form (read stream nil :eof)))
          (is (equal form (ailh-boot:service-contract-inventory-data))))))
    (let ((script (%r0-read-file "scripts/contract-matrix.lisp"))
          (inventory (%r0-read-file "docs/service-contract-inventory.md")))
      (is (not (search "%read-sexp-file" script)))
      (is (search "ailh-boot:service-contract-inventory-data" script))
      (is (search "src/boot/service-contract-catalog-core.lisp" inventory))
      (is (search "generated" inventory)))))

(defun %r0-rfc-pathnames ()
  (sort (copy-list
         (uiop:directory-files
          (merge-pathnames "docs/rfcs/" (asdf:system-source-directory "ailh"))
          "RFC-*.md"))
        #'string< :key #'namestring))

(defun %r0-rfc-number (pathname)
  (let* ((name (file-namestring pathname))
         (number (parse-integer name :start 4 :end 8 :junk-allowed t)))
    (or number
        (error "RFC filename must start with RFC-NNNN-: ~A" name))))

(defun %r0-rfc-header-lines (pathname)
  (with-open-file (stream pathname :direction :input :external-format :utf-8)
    (loop repeat 60
          for line = (read-line stream nil nil)
          while line
          collect line)))

(defun %r0-rfc-metadata (pathname)
  (let ((rows '()))
    (dolist (line (rest (%r0-rfc-header-lines pathname)) (nreverse rows))
      (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
        (when (and (>= (length trimmed) 2)
                   (char= #\| (char trimmed 0))
                   (char= #\| (char trimmed (1- (length trimmed))))
                   (not (string= trimmed "| --- | --- |")))
          (let* ((parts (uiop:split-string trimmed :separator '(#\|)))
                 (key (string-trim '(#\Space #\Tab) (or (nth 1 parts) "")))
                 (value (string-trim '(#\Space #\Tab) (or (nth 2 parts) ""))))
            (unless (or (string= key "")
                        (string= key "Field")
                        (string= key "Attribute")
                        (every (lambda (c) (or (char= c #\-) (char= c #\:) (char= c #\Space)))
                               key))
              (push (cons key value) rows))))))))

(defun %r0-rfc-metadata-value (metadata key)
  (cdr (assoc key metadata :test #'string=)))

(defun %r0-rfc-h1-title (pathname)
  (let ((h1 (first (%r0-rfc-header-lines pathname))))
    (let ((colon (position #\: h1)))
      (if colon
          (string-trim '(#\Space #\Tab) (subseq h1 (1+ colon)))
          (string-trim '(#\Space #\Tab) (string-left-trim "# " h1))))))

(defun %r0-parse-rfc-list (value)
  (if (string= value "None")
      '()
      (handler-case
          (loop for item in (uiop:split-string value :separator '(#\,))
                collect (let ((trimmed (string-trim '(#\Space #\Tab) item)))
                          (unless (and (= (length trimmed) 8)
                                       (string= "RFC-" (subseq trimmed 0 4)))
                            (error "Invalid RFC reference: ~A" trimmed))
                          (parse-integer trimmed :start 4 :end 8)))
        (error () :invalid))))

(defun %r0-semver-p (value)
  (let ((parts (uiop:split-string value :separator '(#\.))))
    (and (= 3 (length parts))
         (every (lambda (part)
                  (and (> (length part) 0)
                       (every (lambda (c) (digit-char-p c)) part)))
                parts))))

(defun %r0-rfc-dependency-line-p (line)
  (let ((normalized (string-downcase
                     (string-trim '(#\Space #\Tab #\Return) line))))
    (or (and (search "- **depends on" normalized) t)
        (and (search "- **dependencies" normalized) t)
        (and (search "| depends on |" normalized) t)
        (and (search "| dependencies |" normalized) t)
        (and (search "| dependent specifications |" normalized) t))))

(defun %r0-rfc-dependency-range-line-p (line)
  (let ((normalized (string-downcase line)))
    (some (lambda (needle)
            (and (search needle normalized) t))
          '(" through " " to rfc-" "~" "–rfc-" "– rfc-" "—rfc-" "— rfc-" "- rfc-"))))

(defun %r0-rfc-numbers-in-line (line)
  (let ((result '())
        (start 0))
    (loop
      (let ((position (search "RFC-" line :start2 start)))
        (unless position (return))
        (let ((end (+ position 8)))
          (when (<= end (length line))
            (let ((number (handler-case
                              (parse-integer line :start (+ position 4) :end end
                                                  :junk-allowed t)
                            (error () nil))))
              (when number (push number result)))))
        (setf start (+ position 4))))
    (sort (remove-duplicates result) #'<)))

(defun %r0-rfc-dependency-lines (pathname)
  (remove-if-not #'%r0-rfc-dependency-line-p
                 (%r0-rfc-header-lines pathname)))

(defun %r0-rfc-dependency-cycle (graph)
  (labels ((visit (node path)
             (dolist (dependency (cdr (assoc node graph)))
               (when (member dependency path :test #'=)
                 (return-from visit (reverse (cons dependency path))))
               (let ((cycle (visit dependency (cons node path))))
                 (when cycle
                   (return-from visit cycle))))
             nil))
    (dolist (entry graph)
      (let ((cycle (visit (car entry) (list (car entry)))))
        (when cycle (return-from %r0-rfc-dependency-cycle cycle))))))

(test rfc-dependency-declarations-are-explicit-and-acyclic
  (let* ((files (%r0-rfc-pathnames))
         (graph
           (loop for file in files
                 for number = (%r0-rfc-number file)
                 for dependency-lines = (%r0-rfc-dependency-lines file)
                 for dependencies = (remove-duplicates
                                     (loop for line in dependency-lines
                                           append (%r0-rfc-numbers-in-line line)))
                 do (progn
                      (when (>= number 6)
                        (is (not (null dependency-lines))
                            "RFC-~4,'0D must declare explicit dependencies" number))
                      (is (not (member number dependencies))
                          "RFC-~4,'0D must not depend on itself" number)
                      (dolist (line dependency-lines)
                        (is (not (%r0-rfc-dependency-range-line-p line))
                            "RFC-~4,'0D dependency declaration must not use a range: ~A"
                            number line))
                      (dolist (dependency dependencies)
                        (is (member dependency (mapcar #'%r0-rfc-number files))
                            "RFC-~4,'0D references missing RFC-~4,'0D"
                            number dependency)))
                 collect (cons number dependencies)))
         (deps-of (lambda (number)
                    (cdr (assoc number graph)))))
    (is (null (%r0-rfc-dependency-cycle graph))
        "RFC dependency graph must be acyclic: ~S"
        (%r0-rfc-dependency-cycle graph))
    (dolist (number '(2 3 4 5))
      (is (null (funcall deps-of number))
          "Kernel contract RFC-~4,'0D must not depend on upper RFCs" number))
    (is (every (lambda (dependency) (<= dependency 6))
               (funcall deps-of 7))
        "RFC-0007 (Run execution substrate) may only depend on RFC-0001–RFC-0006")
    (is (every (lambda (dependency) (<= dependency 5))
               (funcall deps-of 8))
        "RFC-0008 (plugin packaging) may only depend on RFC-0001–RFC-0005")
    (dolist (dependency '(2 3 4 5 8))
      (is (member dependency (funcall deps-of 6))
          "RFC-0006 must declare direct dependency RFC-~4,'0D" dependency))
    (dolist (dependency '(2 3 4 5 7))
      (is (member dependency (funcall deps-of 10))
          "RFC-0010 must declare direct dependency RFC-~4,'0D" dependency))
    (dolist (dependency '(6 9 12 23 24))
      (is (member dependency (funcall deps-of 27))
          "RFC-0027 must declare direct dependency RFC-~4,'0D" dependency))
    (dolist (dependency '(9 15 23 24))
      (is (member dependency (funcall deps-of 28))
          "RFC-0028 must declare direct dependency RFC-~4,'0D" dependency))
    (is (member 12 (funcall deps-of 30))
        "RFC-0030 must declare direct dependency RFC-0012")
    (is (%r0-rfc-dependency-range-line-p "RFC-0001 to RFC-0016"))
    (is (%r0-rfc-dependency-range-line-p "RFC-0001 ~ RFC-0018"))
    (is (not (%r0-rfc-dependency-range-line-p
              "RFC-0001 — AILisp Harness Architecture")))))

(defun %r0-all-rfc-texts ()
  (loop for path in (%r0-rfc-pathnames)
        collect (cons (file-namestring path) (uiop:read-file-string path))))

(defun %r0-lisp-source-files ()
  (labels ((walk (directory)
             (append (uiop:directory-files directory "*.lisp")
                     (loop for subdirectory in (uiop:subdirectories directory)
                           append (walk subdirectory)))))
    (walk (merge-pathnames "src/" (asdf:system-source-directory "ailh")))))

(test rfc-kernel-immutability-boundary-is-enforced
  (let ((rfc-0025 (uiop:read-file-string
                   (merge-pathnames "docs/rfcs/RFC-0025-lisp-live-programming.md"
                                    (asdf:system-source-directory "ailh"))))
        (rfc-0026 (uiop:read-file-string
                   (merge-pathnames "docs/rfcs/RFC-0026-self-modification.md"
                                    (asdf:system-source-directory "ailh"))))
        (rfc-0030 (uiop:read-file-string
                   (merge-pathnames "docs/rfcs/RFC-0030-runtime-isolation.md"
                                    (asdf:system-source-directory "ailh"))))
        (architecture (%r0-read-file "docs/architecture.md"))
        (decisions (%r0-read-file "docs/architecture-decisions.md")))
    (dolist (text (list rfc-0025 rfc-0030 architecture))
      (is (search "Kernel code and definitions are immutable in a running Image"
                  text)))
    (is (search "Kernel code and Kernel definitions are immutable in a running Image"
                rfc-0026))
    (is (search "Kernel Immutability" rfc-0026))
    (is (search "Capability/runtime layers MUST NOT expose or invoke Kernel mutation APIs"
                rfc-0026))
    (is (search "Capability/runtime layers MUST NOT expose Kernel mutation APIs"
                rfc-0030))
    (is (search "## D46 — Freeze Kernel runtime immutability" decisions))
    (dolist (entry (%r0-all-rfc-texts))
      (dolist (banned '("Kernel modifications require elevated authorization"
                        "Only authorized components may modify Kernel definitions"
                        "Kernel modification MUST follow RFC-0026"
                        "Proposing changes to Kernel-level code"
                        "Kernel modifications receive stronger protection"
                        "Kernel changes, security boundaries"))
        (is (not (search banned (cdr entry)))
            "RFC ~A still contains obsolete Kernel mutation policy: ~A"
            (car entry) banned)))))

(test capability-runtime-layers-expose-no-kernel-mutation-api
  (let ((forbidden-tokens '("KERNEL-MUTATE"
                            "KERNEL-MUTATION"
                            "KERNEL-REDEFINE"
                            "KERNEL-HOT-UPDATE"
                            "KERNEL-PATCH"
                            "MODIFY-KERNEL"
                            "REDEFINE-KERNEL"
                            "REPLACE-KERNEL-DEFINITION"
                            "HOT-UPDATE-KERNEL"
                            "UPDATE-KERNEL-DEFINITION")))
    (do-external-symbols (symbol :ailh-kernel)
      (dolist (token forbidden-tokens)
        (is (not (search token (symbol-name symbol)))
            "ailh-kernel exposes forbidden Kernel mutation API ~A: ~A"
            token (symbol-name symbol))))
    (dolist (file (%r0-lisp-source-files))
      (let ((text (string-upcase (uiop:read-file-string file))))
        (dolist (token forbidden-tokens)
          (is (not (search token text))
              "Source ~A exposes/uses forbidden Kernel mutation API ~A"
              file token))))))

(test rfc-ownership-boundaries-are-single-source
  (let ((rfc-0004 (%r0-read-file "docs/rfcs/RFC-0004-service-event.md"))
        (rfc-0005 (%r0-read-file "docs/rfcs/RFC-0005-profiles-bundles.md"))
        (rfc-0015 (%r0-read-file "docs/rfcs/RFC-0015-persistence-event-recovery.md"))
        (rfc-0016 (%r0-read-file "docs/rfcs/RFC-0016-lisp-image-lifecycle.md"))
        (rfc-0025 (%r0-read-file "docs/rfcs/RFC-0025-lisp-live-programming.md"))
        (rfc-0028 (%r0-read-file "docs/rfcs/RFC-0028-checkpoint-undo-recovery.md"))
        (rfc-0029 (%r0-read-file "docs/rfcs/RFC-0029-discovery-composition.md"))
        (architecture (%r0-read-file "docs/architecture.md"))
        (decisions (%r0-read-file "docs/architecture-decisions.md"))
        (module-map (%r0-read-file "docs/future-module-map.md"))
        (roadmap (%r0-read-file "docs/roadmap.md")))
    (is (search "sole lower-layer Service Registry and Event System" rfc-0004))
    (is (search "sole authority for Profiles, Bundles, Composition Manager, Composition Plan, Composition Lock Manifest"
                rfc-0005))
    (is (search "plugin-layer Capability Catalog" rfc-0029))
    (is (search "**RFC-0004** is the sole lower-layer Service Registry" rfc-0029))
    (is (search "**RFC-0005** is the sole authority for Profiles" rfc-0029))
    (is (search "**RFC-0029** defines only" rfc-0029))
    (dolist (banned '("Requested → Discovering → Resolving"
                      "(create-composition ...)"
                      "(resolve-composition ...)"
                      "(validate-composition ...)"
                      "(activate-composition ...)"
                      "(deactivate-composition ...)"
                      "(composition-status ...)"
                      "Capability Registry"
                      "## 8. Dynamic Composition Lifecycle"))
      (is (not (search banned rfc-0029))
          "RFC-0029 must not define a competing registry/composition API: ~A"
          banned))
    (is (search "RFC-0015 owns only the persistence substrate" rfc-0015))
    (is (search "MUST NOT define a second Recovery Manager" rfc-0015))
    (dolist (banned '("## 9. Checkpoint Architecture"
                      "## 11. Runtime Recovery"
                      "### 11.2 Recovery Manager"
                      "### 11.3 Recovery Lifecycle"
                      "### 11.7 Recovery Checkpoint Selection"
                      "(defclass recovery-manager"
                      "(defgeneric recover-agent-run"
                      "(defgeneric run-recovery-cycle"
                      "(defgeneric create-checkpoint"
                      "(defgeneric restore-checkpoint"))
      (is (not (search banned rfc-0015))
          "RFC-0015 must not define recovery/checkpoint semantics: ~A" banned))
    (is (search "RFC-0015 owns the persistence substrate" rfc-0028))
    (is (search "This RFC owns execution semantics" rfc-0028))
    (is (search "competing Recovery Manager" rfc-0028))
    (is (search "RFC-0025 is the sole normative owner" rfc-0016))
    (is (search "RFC-0016 MUST NOT redefine an Image Manager" rfc-0016))
    (dolist (banned '("### 5.1 Image Lifecycle"
                      "### 11.1 Live Programming Model"
                      "### 10.2 Class Evolution"
                      "defclass image-manager"
                      "Image Lifecycle API"))
      (is (not (search banned rfc-0016))
          "RFC-0016 must not redefine image/live-programming lifecycle: ~A"
          banned))
    (is (search "RFC-0025 is the sole normative owner" rfc-0025))
    (is (search "RFC-0016 is the companion development-environment/REPL integration"
                rfc-0025))
    (is (search "## D47 — Consolidate capability, recovery, and image/live-programming ownership"
                decisions))
    (is (search "Single ownership boundaries are enforced" architecture))
    (is (search "RFC-0025 owns Lisp Image/Live Programming/Introspection"
                architecture))
    (is (search "M42 / RFC-0016** Development environment and REPL integration"
                module-map))
    (is (search "M42 / RFC-0025** Lisp image, live programming, and runtime introspection"
                module-map))
    (is (search "| RFC-0015 | Persistence and event sourcing substrate |"
                roadmap))
    (is (search "| RFC-0029 | Capability discovery and resolution |"
                roadmap))))

(test rfc-capability-domain-and-catalog-ownership-are-separated
  (let ((rfc-0022 (%r0-read-file "docs/rfcs/RFC-0022-skills-tool-marketplace.md"))
        (rfc-0029 (%r0-read-file "docs/rfcs/RFC-0029-discovery-composition.md"))
        (decisions (%r0-read-file "docs/architecture-decisions.md"))
        (glossary (%r0-read-file "docs/rfcs/glossary.md"))
        (module-map (%r0-read-file "docs/future-module-map.md")))
    (is (search "RFC-0022 owns the Agent-facing Skills" rfc-0022))
    (is (search "Generic runtime capability metadata, catalog queries, and provider candidate resolution are owned by RFC-0029"
                rfc-0022))
    (is (search "RFC-0004 is the sole Service Registry and Event System" rfc-0022))
    (is (search "RFC-0005 is the sole Profile/Bundle/Composition Manager" rfc-0022))
    (is (search "RFC-0008 owns plugin packaging, manifests, and Plugin Manager implementation" rfc-0022))
    (is (search "RFC-0003 owns plugin lifecycle semantics and the Effect pipeline" rfc-0022))
    (is (search "MUST NOT create a second generic capability registry" rfc-0022))
    (is (search "Agent-facing Skill Capability Bundle" rfc-0022))
    (is (search "Authorization Capability (`auth-capability`)" rfc-0022))
    (is (search "Authorization Feasibility Analysis" rfc-0022))
    (is (search "**RFC-0022** owns the Agent-facing Skills, Tools, Tool Providers" rfc-0029))
    (is (search "RFC-0029 does not depend on RFC-0022" rfc-0029))
    (let* ((file (find 29 (%r0-rfc-pathnames) :key #'%r0-rfc-number))
           (deps (remove-duplicates
                  (loop for line in (%r0-rfc-dependency-lines file)
                        append (%r0-rfc-numbers-in-line line)))))
      (is (not (member 22 deps))
          "RFC-0029 is the lower generic capability layer and must not depend on RFC-0022"))
    (dolist (banned '("| Composition Engine |"
                      "## 22.4 Composition Engine"
                      "## 12.4 Capability Resolution"
                      "| Capability Registry  Bundle Registry |"))
      (is (not (search banned rfc-0022))
          "RFC-0022 must not duplicate RFC-0029/RFC-0005 capability/composition ownership: ~A"
          banned))
    (is (search "## D50 — Split Agent-facing capability domain from generic capability discovery"
                decisions))
    (is (search "RFC-0022 Agent-facing installable skill distribution unit" glossary))
    (is (search "generic capability metadata/catalog/query/resolution comes from RFC-0029"
                module-map))))

(test rfc-metadata-schema-is-valid-and-synchronized
  (let* ((files (%r0-rfc-pathnames))
         (readme (%r0-read-file "docs/rfcs/README.md"))
         (roadmap (%r0-read-file "docs/roadmap.md"))
         (roadmap-statuses (make-hash-table))
         (metadata-by-number (make-hash-table))
         (valid-statuses '("Draft" "Proposed" "Accepted" "Superseded"))
         (valid-implementations '("Planned" "Partial" "Baseline" "Refactored"))
         (required-keys '("RFC" "Title" "Status" "Implementation"
                          "Category" "Version" "Depends On" "Related RFCs")))
    (with-input-from-string (stream roadmap)
      (loop for line = (read-line stream nil nil)
            while line
            when (and (>= (length line) 6)
                      (string= "| RFC-" (subseq line 0 6)))
              do (let* ((parts (uiop:split-string line :separator '(#\|)))
                        (rfc-id (string-trim '(#\Space #\Tab) (nth 1 parts)))
                        (number (parse-integer rfc-id :start 4 :end 8))
                        (status (string-trim '(#\Space #\Tab) (nth 3 parts))))
                   (setf (gethash number roadmap-statuses) status))))
    (dolist (file files)
      (let* ((number (%r0-rfc-number file))
             (metadata (%r0-rfc-metadata file))
             (keys (mapcar #'car metadata)))
        (setf (gethash number metadata-by-number) metadata)
        (dolist (key required-keys)
          (is (= 1 (count key keys :test #'string=))
              "RFC-~4,'0D metadata table must contain exactly one ~A field"
              number key))
        (is (string= (format nil "~4,'0D" number)
                     (%r0-rfc-metadata-value metadata "RFC"))
            "RFC-~4,'0D RFC metadata field must match filename" number)
        (is (string= (%r0-rfc-h1-title file)
                     (%r0-rfc-metadata-value metadata "Title"))
            "RFC-~4,'0D Title metadata must match H1 heading" number)
        (let ((status (%r0-rfc-metadata-value metadata "Status"))
              (implementation (%r0-rfc-metadata-value metadata "Implementation")))
          (is (member status valid-statuses :test #'string=)
              "RFC-~4,'0D has invalid design status ~S" number status)
          (is (member implementation valid-implementations :test #'string=)
              "RFC-~4,'0D has invalid implementation status ~S" number implementation)
          (is (equal implementation (gethash number roadmap-statuses))
              "RFC-~4,'0D Implementation metadata must match roadmap status" number))
        (is (%r0-semver-p (%r0-rfc-metadata-value metadata "Version"))
            "RFC-~4,'0D Version metadata must be semver MAJOR.MINOR.PATCH"
            number)
        (dolist (field '("Depends On" "Related RFCs"))
          (let ((numbers (%r0-parse-rfc-list
                          (%r0-rfc-metadata-value metadata field))))
            (is (listp numbers)
                "RFC-~4,'0D ~A must be None or a comma-separated RFC list"
                number field)
            (when (listp numbers)
              (is (= (length numbers) (length (remove-duplicates numbers)))
                  "RFC-~4,'0D ~A contains duplicate RFC references" number field)
              (dolist (dependency numbers)
                (is (member dependency (mapcar #'%r0-rfc-number files))
                    "RFC-~4,'0D ~A references missing RFC-~4,'0D"
                    number field dependency)
                (is (/= dependency number)
                    "RFC-~4,'0D ~A must not reference itself" number field)))))
        (let ((deps (%r0-parse-rfc-list
                     (%r0-rfc-metadata-value metadata "Depends On")))
              (related (%r0-parse-rfc-list
                        (%r0-rfc-metadata-value metadata "Related RFCs"))))
          (when (and (listp deps) (listp related))
            (is (null (intersection deps related))
                "RFC-~4,'0D Related RFCs must not duplicate direct dependencies"
                number)))))
    (with-input-from-string (stream readme)
      (loop for line = (read-line stream nil nil)
            while line
            when (and (>= (length line) 6)
                      (string= "| RFC-" (subseq line 0 6)))
              do (let* ((parts (uiop:split-string line :separator '(#\|)))
                        (rfc-id (string-trim '(#\Space #\Tab) (nth 1 parts)))
                        (number (parse-integer rfc-id :start 4 :end 8))
                        (status (string-trim '(#\Space #\Tab) (nth 4 parts)))
                        (implementation (string-trim '(#\Space #\Tab) (nth 5 parts)))
                        (metadata (gethash number metadata-by-number)))
                   (is (not (null metadata)) "README lists unknown RFC-~4,'0D" number)
                   (when metadata
                     (is (string= status
                                  (%r0-rfc-metadata-value metadata "Status"))
                         "README Status for RFC-~4,'0D must match metadata" number)
                     (is (string= implementation
                                  (%r0-rfc-metadata-value metadata "Implementation"))
                         "README Implementation for RFC-~4,'0D must match metadata"
                         number)))))))

(test plugin-lifecycle-authority-is-rfc-0003
  (let ((rfc-0003 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0003-plugin-lifecycle.md")))
        (rfc-0008 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0008-plugin-lifecycle.md")))
        (rfc-0012 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0012-execution-isolation.md")))
        (rfc-0013 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0013-memory-knowledge.md")))
        (architecture (%r0-collapsed-text (%r0-read-file "docs/architecture.md")))
        (decisions (%r0-collapsed-text (%r0-read-file "docs/architecture-decisions.md")))
        (glossary (%r0-collapsed-text (%r0-read-file "docs/rfcs/glossary.md")))
        (readme (%r0-collapsed-text (%r0-read-file "docs/rfcs/README.md")))
        (module-map (%r0-collapsed-text (%r0-read-file "docs/future-module-map.md")))
        (roadmap (%r0-collapsed-text (%r0-read-file "docs/roadmap.md"))))
    (is (search "**Lifecycle semantics authority:** RFC-0003 is the sole normative owner of plugin lifecycle"
                rfc-0003))
    (is (search "RFC-0008 owns plugin packaging, manifest v2, and Plugin Manager implementation details"
                rfc-0003))
    (is (search "Plugin lifecycle states, legal transitions, lifecycle operation semantics"
                rfc-0008))
    (is (search "owned exclusively by RFC-0003" rfc-0008))
    (is (not (search "### 9.1 States" rfc-0008))
        "RFC-0008 must not restate lifecycle states")
    (is (not (search "### 9.2 Operations" rfc-0008))
        "RFC-0008 must not restate lifecycle operations")
    (is (not (search "Discovered
    |
Registered" rfc-0008))
        "RFC-0008 must not duplicate the plugin lifecycle state diagram")
    (is (not (search "| Lifecycle | Discovered ->" rfc-0008))
        "RFC-0008 must delegate lifecycle state model to RFC-0003")
    (is (search "Plugin Lifecycle (RFC-0003):" rfc-0012))
    (is (search "RFC-0003 plugin lifecycle" rfc-0013))
    (is (search "RFC-0003 owns plugin lifecycle" architecture))
    (is (search "RFC-0008 owns plugin packaging" architecture))
    (is (search "RFC-0003 is the sole plugin" roadmap))
    (is (search "## D51 — Enforce RFC metadata schema, lifecycle authority, and stable baseline gate"
                decisions))
    (is (search "RFC-0003 is the sole normative owner of plugin lifecycle" decisions))
    (is (search "RFC-0003 is the sole semantic authority" glossary))
    (is (search "RFC-0003 is the sole plugin lifecycle semantics authority" readme))
    (is (search "sole normative owner of plugin lifecycle" module-map))))

(test rfc-stable-baseline-and-kernel-change-gate-are-frozen
  (let ((architecture (%r0-collapsed-text (%r0-read-file "docs/architecture.md")))
        (roadmap (%r0-collapsed-text (%r0-read-file "docs/roadmap.md")))
        (decisions (%r0-collapsed-text (%r0-read-file "docs/architecture-decisions.md")))
        (readme (%r0-collapsed-text (%r0-read-file "docs/rfcs/README.md"))))
    (dolist (text (list architecture roadmap decisions readme))
      (is (search "RFC-0007 Run execution substrate" text))
      (is (search "RFC-0009" text))
      (is (search "RFC-0010" text))
      (is (search "explicit ADR" text))
      (is (search "two independent upper-layer consumers" text))
      (is (search "versioned compatibility/migration plan" text)))
    (dolist (number '(2 3 4 5 8))
      (let* ((file (find number (%r0-rfc-pathnames) :key #'%r0-rfc-number))
             (metadata (%r0-rfc-metadata file)))
        (is (string= "Accepted" (%r0-rfc-metadata-value metadata "Status"))
            "Baseline RFC-~4,'0D must have Accepted design status" number)
        (is (string= "Refactored" (%r0-rfc-metadata-value metadata "Implementation"))
            "Baseline RFC-~4,'0D must have Refactored implementation status" number)))
    (is (search "Stable baseline and implementation gate" roadmap))
    (is (search "frozen Kernel/Plugin/Service/Event/Composition baseline"
                architecture))))

(test runtime-lifecycle-ownership-is-host-owned
  (let ((rfc-0001 (%r0-read-file "docs/rfcs/RFC-0001-ailisp-harness-architecture.md"))
        (rfc-0002 (%r0-read-file "docs/rfcs/RFC-0002-minimal-kernel-runtime.md"))
        (rfc-0005 (%r0-read-file "docs/rfcs/RFC-0005-profiles-bundles.md"))
        (rfc-0016 (%r0-read-file "docs/rfcs/RFC-0016-lisp-image-lifecycle.md"))
        (rfc-0017 (%r0-read-file "docs/rfcs/RFC-0017-observability-tracing-evaluation-quality.md"))
        (rfc-0018 (%r0-read-file "docs/rfcs/RFC-0018-deployment-operations-ha.md"))
        (architecture (%r0-read-file "docs/architecture.md"))
        (decisions (%r0-read-file "docs/architecture-decisions.md"))
        (glossary (%r0-read-file "docs/rfcs/glossary.md"))
        (module-map (%r0-read-file "docs/future-module-map.md"))
        (roadmap (%r0-read-file "docs/roadmap.md"))
        (dependencies (%r0-read-file "docs/package-dependencies.md")))
    (is (search "## D48 — Keep Runtime instance lifecycle in host/operations, not Kernel"
                decisions))
    (is (search "Runtime instance lifecycle is host orchestration, not a Kernel component"
                architecture))
    (is (search "Runtime instance lifecycle is host orchestration, not a Kernel component"
                rfc-0018))
    (is (search "Runtime instance lifecycle orchestration belongs to the bootstrap/application host"
                rfc-0002))
    (is (search "Kernel exposes single-Kernel start/stop plus Context/Scope/Fiber/Effect/Service/Event/Plugin mechanisms"
                rfc-0002))
    (is (search "MUST NOT define a Runtime Manager or runtime lease/fencing, worker registry, or scheduler-recovery primitives"
                rfc-0002))
    (is (search "Composition and activation occur inside a host-owned Runtime instance"
                rfc-0005))
    (is (search "Runtime instance lifecycle/start/stop/drain/shutdown APIs belong to the bootstrap/application host"
                rfc-0016))
    (is (search "There is no Kernel Runtime Manager" rfc-0017))
    (is (search "Ownership boundary:** Runtime Lease/Fencing is not a Kernel primitive"
                rfc-0018))
    (is (search "Scheduler recovery does not add Kernel lease, scheduling, or worker-registry primitives"
                rfc-0018))
    (is (search "Worker Registry and Worker lifecycle coordination belong to future `ailh-operations`"
                rfc-0018))
    (is (search "RFC-0028 owns Recovery Manager semantics" rfc-0018))
    (is (search "**Runtime (Runtime Instance)**" glossary))
    (is (search "Bootstrap / Application Host" glossary))
    (is (search "Kernel MUST NOT expose Runtime Manager" module-map))
    (is (search "Kernel MUST NOT add runtime lease, fencing, scheduler, or worker-registry primitives"
                module-map))
    (is (search "Runtime lifecycle/operations boundary:" dependencies))
    (is (search "P0-4 boundary freeze: Runtime instance lifecycle is host" roadmap))
    (is (search "Runtime instance" rfc-0001))
    (dolist (entry (%r0-all-rfc-texts))
      (dolist (banned '("(defun create-runtime"
                        "(defun start-runtime"
                        "(defun stop-runtime"
                        "(defun dispose-runtime"
                        "(defgeneric create-runtime"
                        "(defgeneric start-runtime"
                        "(defgeneric stop-runtime"
                        "(defgeneric dispose-runtime"
                        "(defclass runtime-manager"
                        "## 6.2 Runtime Lifecycle"
                        "### 14.3 Recovery Manager"))
        (is (not (search banned (cdr entry)))
            "RFC ~A still defines a duplicate Runtime Manager/lifecycle contract: ~A"
            (car entry) banned)))
    (do-external-symbols (symbol :ailh-kernel)
      (dolist (token '("RUNTIME-MANAGER"
                       "CREATE-RUNTIME"
                       "START-RUNTIME"
                       "STOP-RUNTIME"
                       "DISPOSE-RUNTIME"
                       "RUNTIME-LEASE"
                       "RUNTIME-EPOCH"
                       "WORKER-REGISTRY"
                       "SCHEDULER-RECOVERY"))
        (is (not (search token (symbol-name symbol)))
            "ailh-kernel exposes forbidden Runtime lifecycle/operations API ~A: ~A"
            token (symbol-name symbol))))
    (dolist (file (%r0-lisp-source-files))
      (when (search "/KERNEL/" (string-upcase (namestring file)))
        (let ((text (string-upcase (uiop:read-file-string file))))
          (dolist (token '("RUNTIME-MANAGER"
                           "CREATE-RUNTIME"
                           "START-RUNTIME"
                           "STOP-RUNTIME"
                           "DISPOSE-RUNTIME"
                           "RUNTIME-LEASE"
                           "RUNTIME-EPOCH"
                           "WORKER-REGISTRY"
                           "SCHEDULER-RECOVERY"))
            (is (not (search token text))
                "Kernel source ~A exposes/uses Runtime lifecycle/operations primitive ~A"
                file token)))))))

(defun %r0-doc-markdown-pathnames ()
  (labels ((walk (directory)
             (append (uiop:directory-files directory "*.md")
                     (loop for subdirectory in (uiop:subdirectories directory)
                           append (walk subdirectory)))))
    (sort (walk (merge-pathnames "docs/"
                                 (asdf:system-source-directory "ailh")))
          #'string< :key #'namestring)))

(test docs-use-canonical-profile-and-manifest-v2
  (let ((rfc-0005 (%r0-read-file "docs/rfcs/RFC-0005-profiles-bundles.md"))
        (rfc-0008 (%r0-read-file "docs/rfcs/RFC-0008-plugin-lifecycle.md"))
        (rfc-readme (%r0-read-file "docs/rfcs/README.md"))
        (glossary (%r0-read-file "docs/rfcs/glossary.md")))
    (dolist (token '(":configuration" ":bundles" ":plugins" ":extends" ":patches" ":governance"))
      (is (search token rfc-0005)
          "Canonical RFC-0005 profile section/key missing: ~A" token))
    (dolist (text (list rfc-0005 rfc-readme glossary))
      (dolist (token '(":configuration" ":bundles" ":plugins"))
        (is (search token text)
            "Canonical profile section ~A must be documented" token)))
    (is (search ":manifest-version 2" rfc-0008))
    (is (search "canonical manifest v2" glossary))
    (dolist (path (%r0-doc-markdown-pathnames))
      (let ((text (uiop:read-file-string path)))
        (dolist (banned '(":plugin-bundles"
                          ":core-plugin-bundles"
                          ":manifest-version 1"
                          "manifest-version 1"))
          (is (not (search banned text))
              "Documentation ~A still uses legacy profile/plugin contract keyword ~A"
              (file-namestring path) banned))))
    (dolist (relative '("docs/rfcs/RFC-0012-execution-isolation.md"
                        "docs/rfcs/RFC-0013-memory-knowledge.md"))
      (let ((text (%r0-read-file relative)))
        (dolist (banned '("INSTALLED" "DISPOSED"))
          (is (not (search banned text))
              "~A still uses legacy plugin lifecycle state ~A"
              relative banned))))))

(test rfc-plugin-lifecycle-and-agent-contracts-are-current
  (let ((rfc-0011 (%r0-read-file "docs/rfcs/RFC-0011-orchestration-coordination.md"))
        (rfc-0012 (%r0-read-file "docs/rfcs/RFC-0012-execution-isolation.md"))
        (rfc-0013 (%r0-read-file "docs/rfcs/RFC-0013-memory-knowledge.md")))
    (is (search "Plugin Lifecycle (RFC-0003):" rfc-0012))
    (dolist (state '("DISCOVERED" "REGISTERED" "RESOLVED" "INITIALIZED"
                     "ACTIVATED" "DEACTIVATING" "STOPPED" "UNLOADED"))
      (is (search state rfc-0012)
          "RFC-0012 backend plugin lifecycle must use canonical state ~A" state))
    (is (search "### 17.4 Plugin Lifecycle" rfc-0013))
    (dolist (state '("Discovered" "Registered" "Resolved" "Initialized"
                     "Activated" "Deactivating" "Stopped" "Unloaded" "Failed"))
      (is (search state rfc-0013)
          "RFC-0013 memory plugin lifecycle must use canonical state ~A" state))
    (is (search ":core/agent-registry" rfc-0011))
    (is (search ":core/run-manager" rfc-0011))
    (is (search ":core/agent-loop" rfc-0011))
    (is (not (search ":core/agent-manager" rfc-0011))
        "RFC-0011 must not reference the retired :core/agent-manager contract")
    (dolist (entry (%r0-all-rfc-texts))
      (is (not (search "INSTALLED" (cdr entry)))
          "RFC ~A still uses legacy plugin lifecycle state INSTALLED" (car entry))
      (is (not (search ":core/agent-manager" (cdr entry)))
          "RFC ~A still references retired :core/agent-manager" (car entry)))))

(test rfc-agent-api-contracts-use-definition-registry-and-run-manager
  (let ((rfc-0014 (%r0-read-file "docs/rfcs/RFC-0014-dsl-native-programming.md"))
        (rfc-0016 (%r0-read-file "docs/rfcs/RFC-0016-lisp-image-lifecycle.md"))
        (rfc-0020 (%r0-read-file "docs/rfcs/RFC-0020-testing-simulation-reliability.md"))
        (glossary (%r0-read-file "docs/rfcs/glossary.md")))
    (dolist (token '(":agent-registry" ":run-manager" ":agent-loop"
                     "register-agent-definition" "run-manager-create-run"))
      (is (search token rfc-0014)
          "RFC-0014 must use RFC-0007/RFC-0009 agent contracts: ~A" token))
    (dolist (token '(":agent-registry" ":run-manager"))
      (is (search token rfc-0016)
          "RFC-0016 must delegate agent definition/run contracts: ~A" token))
    (dolist (token '("run-manager-create-run" "agent-definition"
                     "run-state" "run-recovery"))
      (is (search token rfc-0020)
          "RFC-0020 must use Run Manager/Run state contracts: ~A" token))
    (dolist (text (list rfc-0014 rfc-0016 rfc-0020))
      (dolist (banned '("make-agent-instance" "initialize-agent" "agent-state"
                        "agent-instance" "run-agent"))
        (is (not (search banned text))
            "RFC still uses legacy Agent Instance/State API ~A" banned)))
    (is (not (search "Agent Instance" glossary)))
    (is (not (search "Agent State Machine" glossary)))
    (is (search "Run State Machine / Task State Machine" glossary))
    (dolist (entry (%r0-all-rfc-texts))
      (dolist (banned '("make-agent-instance" "initialize-agent"))
        (is (not (search banned (cdr entry)))
            "RFC ~A still uses legacy Agent API ~A" (car entry) banned)))))

(test rfc-dependencies-declare-direct-contracts-only
  (let ((expected '((9 . (1 2 3 4 5 6 7 8))
                    (10 . (2 3 4 5 7))
                    (12 . (1 3 4 5 6 8 9 23))
                    (14 . (3 4 5 6 7 8 9 12 15 23))
                    (15 . (2 3 4 5 8))
                    (16 . (2 3 4 5 7 8 9 12 14 15 23 24 25))
                    (17 . (4 6 7 8 9 11 12 14 15 23 28))
                    (18 . (2 5 7 8 9 10 12 15 16 17 25 28))
                    (19 . (6 7 8 9 10 12 14 15 16 17 18 23 25 28))
                    (20 . (7 8 9 11 12 14 15 17 18 23 28))
                    (21 . (5 7 8 9 10 11 14 15 17 23 28))
                    (22 . (3 4 5 8 9 12 14 15 21 23 29))
                    (23 . (2 3 4 5 8 9 10 15))
                    (24 . (3 4 5 7 8 9 10 14 15 23))
                    (26 . (2 3 7 8 12 14 15 23 24 25))
                    (27 . (2 3 4 6 7 9 10 12 23 24))
                    (28 . (2 3 7 9 10 12 15 23 24 25))
                    (29 . (2 3 4 5 8 23 24))
                    (30 . (2 3 5 7 8 10 12 23 24 25 28 29)))))
    (dolist (entry expected)
      (let* ((number (car entry))
             (file (find number (%r0-rfc-pathnames)
                         :key #'%r0-rfc-number))
             (deps (remove-duplicates
                    (loop for line in (%r0-rfc-dependency-lines file)
                          append (%r0-rfc-numbers-in-line line)))))
        (is (equal (sort (copy-list deps) #'<)
                   (sort (copy-list (cdr entry)) #'<))
            "RFC-~4,'0D must declare only direct contract dependencies; got ~S"
            number deps)))))

(test postgresql-is-default-replaceable-persistence-provider
  (let ((rfc-0015 (%r0-read-file "docs/rfcs/RFC-0015-persistence-event-recovery.md"))
        (rfc-0018 (%r0-read-file "docs/rfcs/RFC-0018-deployment-operations-ha.md"))
        (architecture (%r0-read-file "docs/architecture.md"))
        (decisions (%r0-read-file "docs/architecture-decisions.md"))
        (backends (%r0-read-file "docs/persistence-backends.md"))
        (glossary (%r0-read-file "docs/rfcs/glossary.md")))
    (is (search "PostgreSQL is the initial default backend provider for the persistence"
                architecture))
    (is (search "not a Kernel dependency" architecture))
    (is (search "not a durable event source" architecture))
    (is (search "## D49 — Treat PostgreSQL as a replaceable persistence provider, not a Kernel dependency"
                decisions))
    (is (search "PostgreSQL is the initial default backend provider for the persistence service"
                rfc-0018))
    (is (search "PostgreSQL is the initial default provider and is not a Kernel dependency"
                rfc-0015))
    (is (search "in-memory Event Bus is not a durable event source" rfc-0015))
    (is (search "the Event Bus is not a durable event source" rfc-0018))
    (is (search "default backend provider for the persistence service" backends))
    (is (search "not a durable event source" backends))
    (is (search "PostgreSQL is the initial default backend provider (replaceable, not a Kernel dependency)"
                glossary))
    (is (search "not a durable event source" glossary))
    (dolist (entry (%r0-all-rfc-texts))
      (dolist (banned '("- **Persistence:** PostgreSQL"
                        "- **Persistence**: PostgreSQL"
                        "- **Primary Database:** PostgreSQL"
                        "- **Primary Database**: PostgreSQL"
                        "PostgreSQL is the core persistence infrastructure"
                        "PostgreSQL is responsible for core persistent facts."
                        "PostgreSQL is the authoritative store."
                        "PostgreSQL is the persistent source of truth."
                        "PostgreSQL Is the Persistence Authority"
                        "PostgreSQL as Source of Truth"
                        "PostgreSQL stores the authoritative persistent state"
                        "PostgreSQL provides the persistent Task Queue"
                        "PostgreSQL is the initial authoritative persistence database"))
        (is (not (search banned (cdr entry)))
            "RFC ~A still binds persistence authority to PostgreSQL: ~A"
            (car entry) banned)))))


(test rfc-security-ownership-is-rfc-0023
  (let ((rfc-0012 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0012-execution-isolation.md")))
        (rfc-0023 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0023-identity-authorization-trust.md")))
        (rfc-0024 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0024-governance-oversight-policy.md")))
        (rfc-0030 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0030-runtime-isolation.md")))
        (architecture (%r0-collapsed-text (%r0-read-file "docs/architecture.md")))
        (decisions (%r0-collapsed-text (%r0-read-file "docs/architecture-decisions.md")))
        (glossary (%r0-collapsed-text (%r0-read-file "docs/rfcs/glossary.md"))))
    (is (search "RFC-0023 is the sole normative owner of identity, Principal" rfc-0023))
    (is (search "`auth-capability` issuance/validation/delegation/revocation" rfc-0023))
    (is (search "RFC-0023 is the sole normative owner of identity, Principal" rfc-0012))
    (is (search "MUST NOT define a second Capability Model" rfc-0012))
    (is (search "RFC-0023 is the sole owner of Identity, Authorization" rfc-0030))
    (is (search "RFC-0012 and RFC-0030 MUST NOT define a second authorization engine" rfc-0023))
    (is (search "RFC-0024 owns governance, risk, approval, and policy lifecycle" rfc-0030))
    (is (search "Agent Governance, Human Oversight and Policy Lifecycle Management" rfc-0024))
    (is (search "Sole RFC-0023 coordination entry point" glossary))
    (is (search "RFC-0023 owns identity, authorization, auth-capability, trust, tenant, and the Security Manager coordination entry point" architecture))
    (is (search "RFC-0023 owns identity/authorization/auth-capability/Trust/Tenant and the Security Manager coordination entry point" decisions))
    (is (search "## D52 — Repair cross-RFC ownership, dependency order, and legacy terminology" decisions))
    (dolist (entry (list (cons "RFC-0012" rfc-0012)
                         (cons "RFC-0030" rfc-0030)))
      (dolist (banned '("(defgeneric issue-capability"
                        "(defgeneric grant-capability"
                        "(defgeneric revoke-capability"
                        "(defgeneric authorize-execution"
                        "(defgeneric issue-auth-capability"
                        "(defgeneric grant-auth-capability"
                        "(defgeneric revoke-auth-capability"))
        (is (not (search banned (cdr entry)))
            "~A must not define duplicate authorization/capability APIs: ~A"
            (car entry) banned)))))

(test rfc-run-agent-task-ownership-and-terminology-are-current
  (let ((rfc-0001 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0001-ailisp-harness-architecture.md")))
        (rfc-0007 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0007-agent-runtime-lifecycle.md")))
        (rfc-0009 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0009-runtime-context.md")))
        (rfc-0010 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0010-session-workspace-task.md")))
        (rfc-0011 (%r0-read-file "docs/rfcs/RFC-0011-orchestration-coordination.md"))
        (rfc-0015 (%r0-read-file "docs/rfcs/RFC-0015-persistence-event-recovery.md"))
        (rfc-0028 (%r0-read-file "docs/rfcs/RFC-0028-checkpoint-undo-recovery.md"))
        (glossary (%r0-read-file "docs/rfcs/glossary.md")))
    (is (search "there is no separate mutable Agent Instance state" rfc-0001))
    (is (search ":run-manager" rfc-0007))
    (is (search "Agent Definition" rfc-0009))
    (is (search "Task" rfc-0010))
    (is (search "Task Entity Ownership (RFC-0010)" rfc-0011))
    (is (not (search "## 8.2 Task State Machine" rfc-0011)))
    (is (search "MUST NOT define a parallel `agent-task` class" rfc-0011))
    (is (search "There is no `register-agent-instance` API" rfc-0011))
    (is (search "Run-bound Steps (RFC-0007)" rfc-0015))
    (is (not (search "CREATE TABLE agent_turns" rfc-0015)))
    (is (search "| Run / Context State |" rfc-0028))
    (is (search "Execution Step / Step" glossary))
    (is (not (search "composed of turns" glossary)))
    (dolist (entry (%r0-all-rfc-texts))
      (dolist (banned '("Agent Turn"
                        "agent-turn"
                        "agent_turn"
                        "agent_turns_total"
                        "Turn 1"
                        "Turn 2"
                        "Multi-turn"
                        "defgeneric register-agent-instance"
                        "defgeneric find-agent-instance"
                        "defgeneric make-agent-instance"
                        "defgeneric initialize-agent"
                        "defclass agent-task"))
        (is (not (search banned (cdr entry)))
            "RFC ~A still exposes legacy Agent/Turn/Task model ~A"
            (car entry) banned)))))

(test rfc-ownership-boundaries-and-formats-are-converged
  (let ((rfc-0002 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0002-minimal-kernel-runtime.md")))
        (rfc-0005 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0005-profiles-bundles.md")))
        (rfc-0014 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0014-dsl-native-programming.md")))
        (rfc-0015 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0015-persistence-event-recovery.md")))
        (rfc-0026 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0026-self-modification.md")))
        (rfc-0028 (%r0-collapsed-text (%r0-read-file "docs/rfcs/RFC-0028-checkpoint-undo-recovery.md")))
        (glossary (%r0-collapsed-text (%r0-read-file "docs/rfcs/glossary.md")))
        (readme (%r0-collapsed-text (%r0-read-file "docs/rfcs/README.md"))))
    (is (search "Plugin Lifecycle (RFC-0003 Authority)" rfc-0002))
    (is (search "MUST NOT define a parallel plugin state model" rfc-0002))
    (is (search "Plugin Manager implemented by RFC-0008 using lifecycle semantics owned by RFC-0003" rfc-0005))
    (is (search "Live Programming validation, atomic activation, and rollback are owned by RFC-0025" rfc-0014))
    (is (search "RFC-0015 MUST NOT define a competing Recovery Manager" rfc-0015))
    (is (search "Change Recovery Manager" rfc-0026))
    (is (search "The Recovery Manager defined by this RFC" rfc-0028))
    (is (search "owned by the RFC-0004 Event System" glossary))
    (is (search "Plugin Packaging and Plugin Manager" readme))
    (is (search "Persistence Schema (Default Provider Example)" rfc-0015))
    (dolist (entry (%r0-all-rfc-texts))
      (dolist (banned '("RFC-0001 Event Bus"
                        "Plugin Lifecycle of RFC-0008"
                        "lifecycle defined in RFC-0008"
                        "Recovery Manager of RFC-0015"
                        "RFC-0015 is responsible for Persistence"
                        "## 22.1 PostgreSQL Schema"
                        "### 19.2 PostgreSQL Tables"
                        "Suggested PostgreSQL Tables"
                        "## 19.1 PostgreSQL Tables"
                        "PostgreSQL durable Workflow Engine"))
        (is (not (search banned (cdr entry)))
            "RFC ~A still has stale ownership/provider wording ~A"
            (car entry) banned)))))
