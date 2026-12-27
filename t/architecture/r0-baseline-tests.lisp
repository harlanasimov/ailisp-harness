(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defun %r0-read-file (relative)
  (uiop:read-file-string
   (merge-pathnames relative (asdf:system-source-directory "ailh"))))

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
            when (and (>= (length line) 5)
                      (string= "| RFC-" (subseq line 0 5)))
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
