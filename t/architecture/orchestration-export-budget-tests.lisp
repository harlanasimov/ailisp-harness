(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defparameter *r401-groups*
  '(("protocol" . 132)
    ("task/registry" . 120)
    ("coordination" . 138)
    ("workflow" . 106)
    ("skills" . 59)
    ("subagent" . 92)
    ("product-adapter" . 38)))

(defparameter *r401-current-export-ceiling* 482)

(defparameter *r402-moved-tool-builders*
  '("TASK-TOOL-DEFINITIONS" "MAKE-TASK-TOOL-EXECUTOR"
    "PLANNING-TOOL-DEFINITIONS" "PLANNING-TOOL-HANDLERS"
    "JOB-TOOL-DEFINITIONS" "JOB-TOOL-HANDLERS"))

(defparameter *r401-excluded-symbols*
  '("HANDOFF-REQUEST-TRANSITION"
    "TASK-TOOL-DEFINITIONS" "MAKE-TASK-TOOL-EXECUTOR"
    "PLANNING-TOOL-DEFINITIONS" "PLANNING-TOOL-HANDLERS"
    "JOB-TOOL-DEFINITIONS" "JOB-TOOL-HANDLERS"
    "COORDINATION-RUN-EXTENSION-EVENTS"
    "WORKFLOW-EXTENSION-EVENTS" "WORKFLOW-VERSION-EXTENSION-EVENTS"
    "WORKFLOW-VERSION-SIGNAL-PAYLOAD"
    "+SKILL-REGISTRY-CONTEXT-KEY+" "SKILL-CATALOG-ADD-LAYER"
    "SKILL-CATALOG-REMOVE-LAYER" "SKILL-CATALOG-LAYER-OF"
    "SKILL-CATALOG-INJECTED-P" "INVALIDATE-SKILL-CATALOG-VISIBILITY"))

(defun %r401-read-relative (relative)
  (uiop:read-file-string
   (merge-pathnames relative (asdf:system-source-directory "ailh"))))

(defun %r401-trim (string)
  (string-trim '(#\Space #\Tab #\Return #\Newline) string))

(defun %r401-region (text start-marker end-marker)
  (let ((start (search start-marker text)))
    (when start
      (let* ((body-start (+ start (length start-marker)))
             (end (search end-marker text :start2 body-start)))
        (when end
          (subseq text body-start end))))))

(defun %r401-parse-sections (region)
  (let ((sections '())
        (current-key nil)
        (in-code nil)
        (code-lines '())
        (count nil)
        (budget nil))
    (labels ((flush-section ()
               (when current-key
                 (let ((symbols
                         (loop for line in (reverse code-lines)
                               append (remove ""
                                              (uiop:split-string
                                               line
                                               :separator '(#\Space #\Tab #\Return #\Newline))
                                              :test #'string=))))
                   (push (list :key current-key
                               :count count
                               :budget budget
                               :symbols (mapcar #'string-upcase symbols))
                         sections)))))
      (dolist (line (uiop:split-string region :separator '(#\Newline)))
        (let ((trimmed (%r401-trim line)))
          (cond
            ((uiop:string-prefix-p "### " trimmed)
             (flush-section)
             (setf current-key
                   (string-downcase (%r401-trim (subseq trimmed 4)))
                   in-code nil
                   code-lines nil
                   count nil
                   budget nil))
            (in-code
             (if (string= trimmed "```")
                 (setf in-code nil)
                 (push trimmed code-lines)))
            ((string= trimmed "```text")
             (setf in-code t))
            (current-key
             (cond
               ((uiop:string-prefix-p "Current unique exports:" trimmed)
                (setf count
                      (parse-integer
                       (%r401-trim
                        (subseq trimmed (length "Current unique exports:"))))))
               ((uiop:string-prefix-p "Target facade budget:" trimmed)
                (setf budget
                      (parse-integer
                       (%r401-trim
                        (subseq trimmed (length "Target facade budget:")))))))))))
      (flush-section))
    (nreverse sections)))

(defun %r401-section (sections key)
  (find key sections
        :key (lambda (section) (getf section :key))
        :test #'string=))

(defun %r401-package-budgets (region)
  (loop for line in (uiop:split-string region :separator '(#\Newline))
        for trimmed = (%r401-trim line)
        when (uiop:string-prefix-p "| `" trimmed)
        collect (let* ((cells (remove ""
                                      (mapcar #'%r401-trim
                                              (uiop:split-string trimmed
                                                                 :separator '(#\|)))
                                      :test #'string=))
                       (raw-name (first cells))
                       (name (subseq raw-name 1 (1- (length raw-name)))))
                  (list name
                        (parse-integer (second cells))
                        (parse-integer (third cells))))))

(defun %r401-external-symbols (package)
  (let (names)
    (do-external-symbols (symbol package)
      (push (symbol-name symbol) names))
    (sort names #'string<)))

(defun %r401-current-external-symbols ()
  (%r401-external-symbols :ailh-orchestration))

(defun %r401-package-export-entries (relative package-name)
  (let ((*read-eval* nil)
        (*package* (find-package :cl-user)))
    (with-open-file (stream
                     (merge-pathnames relative
                                      (asdf:system-source-directory "ailh"))
                     :external-format :utf-8)
      (loop for form = (read stream nil :eof)
            until (eq form :eof)
            when (and (consp form)
                      (eq (first form) 'cl:defpackage)
                      (equal (symbol-name (second form)) package-name))
            return (loop for option in (cddr form)
                         when (and (consp option) (eq (first option) :export))
                         append (mapcar #'symbol-name (rest option)))))))

(test orchestration-export-mapping-is-exhaustive-and-disjoint
  (let ((mapping-region
          (%r401-region (%r401-read-relative "docs/orchestration-export-map.md")
                        "<!-- r401-mapping:start -->"
                        "<!-- r401-mapping:end -->")))
    (is (not (null mapping-region))
        "split plan must contain the audited export mapping")
    (let* ((sections (%r401-parse-sections (or mapping-region "")))
           (all-symbols '()))
      (is (= (length sections) (length *r401-groups*)))
      (dolist (entry *r401-groups*)
        (let* ((key (car entry))
               (expected-budget (cdr entry))
               (section (%r401-section sections key))
               (symbols (getf section :symbols)))
          (declare (ignore expected-budget))
          (is (not (null section)) "missing mapping group ~A" key)
          (is (= (getf section :count) (length symbols))
              "mapping count for ~A must match its symbol list" key)
          (is (= (length symbols) (length (remove-duplicates symbols :test #'string=)))
              "mapping group ~A must not contain duplicate symbols" key)
          (setf all-symbols (append all-symbols symbols))))
      (is (= (length all-symbols) 702))
      (is (= (length all-symbols)
             (length (remove-duplicates all-symbols :test #'string=))))
      (let* ((current (%r401-current-external-symbols))
             (entries (%r401-package-export-entries
                       "src/orchestration/package.lisp" "AILH-ORCHESTRATION"))
             (workflow-entries (%r401-package-export-entries
                                "src/workflow/package.lisp" "AILH-WORKFLOW"))
             (skills-entries (%r401-package-export-entries
                              "src/skills/package.lisp" "AILH-SKILLS"))
             (product-symbols (getf (%r401-section sections "product-adapter") :symbols))
             (workflow-symbols (getf (%r401-section sections "workflow") :symbols))
             (skills-symbols (getf (%r401-section sections "skills") :symbols))
             (moved (append product-symbols *r402-moved-tool-builders*
                            workflow-symbols skills-symbols))
             (expected-current
               (sort (remove-if (lambda (symbol)
                                  (or (member symbol moved :test #'string=)
                                      (member symbol *r401-excluded-symbols*
                                              :test #'string=)))
                                all-symbols)
                     #'string<)))
        (is (= (length current) *r401-current-export-ceiling*)
            "ailh-orchestration external symbol count changed; refresh the split plan")
        (is (<= (length current) *r401-current-export-ceiling*))
        (is (equal expected-current current)
            "current orchestration exports must equal mapping minus product, tool builders, workflow, and skills groups")
        (is (= (length entries) (length (remove-duplicates entries :test #'string=)))
            "orchestration package.lisp must not contain duplicate :export entries")
        (is (equal (sort (copy-list entries) #'string<) current)
            "orchestration package export entries must match the audited external symbols")
        (is (= (length workflow-entries)
               (length (remove-duplicates workflow-entries :test #'string=)))
            "workflow package.lisp must not contain duplicate :export entries")
        (is (equal (sort (copy-list workflow-entries) #'string<)
                   (%r401-external-symbols :ailh-workflow))
            "workflow package export entries must match its external symbols")
        (is (= (length skills-entries)
               (length (remove-duplicates skills-entries :test #'string=)))
            "skills package.lisp must not contain duplicate :export entries")
        (is (equal (sort (copy-list skills-entries) #'string<)
                   (%r401-external-symbols :ailh-skills))
            "skills package export entries must match its external symbols")))))

(test orchestration-export-facades-match-approved-budgets
  (let* ((plan (%r401-read-relative "docs/orchestration-export-map.md"))
         (mapping-region (%r401-region plan
                                       "<!-- r401-mapping:start -->"
                                       "<!-- r401-mapping:end -->"))
         (facade-region (%r401-region plan
                                       "<!-- r401-facade:start -->"
                                       "<!-- r401-facade:end -->"))
         (package-region (%r401-region plan
                                         "<!-- r401-package-budgets:start -->"
                                         "<!-- r401-package-budgets:end -->"))
         (mapping (%r401-parse-sections (or mapping-region "")))
         (facades (%r401-parse-sections (or facade-region "")))
         (all-facade-symbols '())
         (group-budgets '()))
    (is (not (null facade-region)))
    (is (not (null package-region)))
    (is (= (length facades) (length *r401-groups*)))
    (dolist (entry *r401-groups*)
      (let* ((key (car entry))
             (approved-budget (cdr entry))
             (mapping-section (%r401-section mapping key))
             (facade-section (%r401-section facades key))
             (facade-symbols (getf facade-section :symbols)))
        (is (not (null facade-section)) "missing facade group ~A" key)
        (is (= (getf facade-section :budget) approved-budget)
            "facade budget for ~A must match the approved budget" key)
        (is (= (getf facade-section :budget) (length facade-symbols))
            "facade budget for ~A must match its exported symbol list" key)
        (is (= (length facade-symbols)
               (length (remove-duplicates facade-symbols :test #'string=)))
            "facade group ~A must not contain duplicate symbols" key)
        (dolist (symbol facade-symbols)
          (is (member symbol (getf mapping-section :symbols) :test #'string=)
              "facade symbol ~A in ~A must belong to the audited mapping" symbol key))
        (push (cons key approved-budget) group-budgets)
        (setf all-facade-symbols (append all-facade-symbols facade-symbols))))
    (is (= (length all-facade-symbols)
           (length (remove-duplicates all-facade-symbols :test #'string=))))
    (is (= (length all-facade-symbols) 685))
    (dolist (symbol *r401-excluded-symbols*)
      (is (not (member symbol all-facade-symbols :test #'string=))
          "excluded symbol ~A must not be in the approved facade" symbol))
    (let ((packages (%r401-package-budgets (or package-region ""))))
      (flet ((package-row (name)
               (find name packages :key #'first :test #'string=)))
        (let ((orchestration-row (package-row "ailh-orchestration"))
              (product-row (package-row "ailh-product-adapter"))
              (workflow-row (package-row "ailh-workflow"))
              (skills-row (package-row "ailh-skills")))
          (is (not (null orchestration-row)))
          (is (not (null product-row)))
          (is (not (null workflow-row)))
          (is (not (null skills-row)))
          (is (= (second orchestration-row) 482))
          (is (= (third orchestration-row) 482))
          (is (= (third orchestration-row)
                 (+ (cdr (assoc "protocol" group-budgets :test #'string=))
                    (cdr (assoc "task/registry" group-budgets :test #'string=))
                    (cdr (assoc "coordination" group-budgets :test #'string=))
                    (cdr (assoc "subagent" group-budgets :test #'string=)))))
          (is (= (second product-row) 38))
          (is (= (third product-row)
                 (cdr (assoc "product-adapter" group-budgets :test #'string=))))
          (is (= (length (%r401-external-symbols :ailh-product-adapter)) 38))
          (is (equal
               (sort (%r401-external-symbols :ailh-product-adapter) #'string<)
               (sort (getf (%r401-section facades "product-adapter") :symbols)
                     #'string<)))
          (is (= (second workflow-row) 106))
          (is (= (third workflow-row)
                 (cdr (assoc "workflow" group-budgets :test #'string=))))
          (is (= (length (%r401-external-symbols :ailh-workflow)) 106))
          (is (equal
               (sort (%r401-external-symbols :ailh-workflow) #'string<)
               (sort (getf (%r401-section facades "workflow") :symbols)
                     #'string<)))
          (is (= (second skills-row) 59))
          (is (= (third skills-row)
                 (cdr (assoc "skills" group-budgets :test #'string=))))
          (is (= (length (%r401-external-symbols :ailh-skills)) 59))
          (is (equal
               (sort (%r401-external-symbols :ailh-skills) #'string<)
               (sort (getf (%r401-section facades "skills") :symbols)
                     #'string<))))))))

(test orchestration-export-map-is-linked-and-current
  (let ((plan (%r401-read-relative "docs/orchestration-export-map.md")))
    (dolist (token '("## 1. Module ownership"
                     "## 2. Package export budgets"
                     "## 3. Export ownership mapping"
                     "## 4. Approved facade and export budgets"
                     "<!-- r401-mapping:start -->"
                     "<!-- r401-facade:start -->"))
      (is (not (null (search token plan)))
          "orchestration export map must contain ~A" token)))
  (dolist (document '("docs/architecture.md"
                      "docs/contract-inventory.md"
                      "docs/developer-guide.md"))
    (is (not (null (search "orchestration-export-map.md"
                           (%r401-read-relative document))))
        "~A must link to the orchestration export map" document)))
