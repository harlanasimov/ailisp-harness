;;; Generate and verify contract/event diagnostic matrices and documentation
;;; sections from event descriptors, service contracts, and package exports.

(require :asdf)

(let* ((script (or *load-truename* *compile-file-truename*))
       (root (if script
                 (uiop:pathname-parent-directory-pathname
                  (uiop:pathname-directory-pathname script))
                 (uiop:ensure-directory-pathname (truename ".")))))
  (asdf:load-asd (merge-pathnames "ailh.asd" root))
  (dolist (system '("ailh-boot" "ailh-security" "ailh-tools"
                    "ailh-agent-codec" "ailh-orchestration"
                    "ailh-workflow" "ailh-skills"))
    (asdf:load-system system)))

(defpackage #:ailh-contract-matrix
  (:use #:cl)
  (:export #:main))

(in-package #:ailh-contract-matrix)

(defparameter *service-table-start* "<!-- generated-service-contracts:start -->")
(defparameter *service-table-end* "<!-- generated-service-contracts:end -->")
(defparameter *service-summary-start* "<!-- generated-service-contract-summary:start -->")
(defparameter *service-summary-end* "<!-- generated-service-contract-summary:end -->")
(defparameter *export-package-start* "<!-- r401-package-budgets:start -->")
(defparameter *export-package-end* "<!-- r401-package-budgets:end -->")
(defparameter *export-mapping-start* "<!-- r401-mapping:start -->")
(defparameter *export-mapping-end* "<!-- r401-mapping:end -->")
(defparameter *package-deps-start* "<!-- generated-package-dependencies:start -->")
(defparameter *package-deps-end* "<!-- generated-package-dependencies:end -->")

(defun %script-root ()
  (let ((script (or *load-truename* *compile-file-truename*)))
    (if script
        (uiop:pathname-parent-directory-pathname
         (uiop:pathname-directory-pathname script))
        (uiop:ensure-directory-pathname (truename ".")))))

(defun %read-sexp-file (pathname)
  (with-open-file (stream pathname
                          :direction :input
                          :external-format :utf-8)
    (let ((*read-eval* nil)
          (*read-suppress* nil))
      (let ((form (read stream nil :eof)))
        (unless (and (consp form) (evenp (length form)))
          (error "Expected a property list in ~A." pathname))
        (unless (eq (read stream nil :eof) :eof)
          (error "Expected exactly one form in ~A." pathname))
        form))))

(defun %contract-data (root)
  (%read-sexp-file (merge-pathnames "docs/service-contracts.sexp" root)))

(defun %join (items &optional (separator ", "))
  (with-output-to-string (stream)
    (loop for item in items
          for first = t then nil
          do (unless first (write-string separator stream))
             (write-string item stream))))

(defun %display-value (value)
  (cond
    ((keywordp value) (format nil ":~(~A~)" value))
    ((symbolp value) (format nil "~(~A~)" value))
    (t (format nil "~A" value))))

(defun %code (value)
  (format nil "`~A`" (%display-value value)))

(defun %contract-provider-text (contract)
  (let ((provider (getf contract :provider-plugin))
        (providers (getf contract :provider-plugins))
        (implementations (getf contract :implementation-systems))
        (kind (getf contract :kind)))
    (let ((provider-text
            (cond
              (providers (%join (mapcar #'%code providers)))
              (provider (%code provider))
              ((eq kind :host-service) "host-provided")
              (t "—")))
          (implementation-text
            (if implementations
                (%join (mapcar #'%code implementations))
                "—")))
      (format nil "~A / ~A" provider-text implementation-text))))

(defun %contract-dependency-text (contract)
  (flet ((part (key)
           (let ((items (getf contract key)))
             (if items
                 (%join (mapcar #'%code items))
                 "—"))))
    (format nil "~A / ~A" (part :required-services) (part :optional-services))))

(defun %contract-consumer-text (contract common-events)
  (let ((consumers (getf contract :consumer-systems))
        (composition (getf contract :composition-systems))
        (events (getf contract :events)))
    (cond
      (consumers
       (format nil "~A~A"
               (%join (mapcar #'%code consumers))
               (if (loop for event in common-events
                         always (member event events :test #'eq))
                   " (`C`)"
                   "")))
      (composition
       (format nil "— (composition: ~A)"
               (%join (mapcar #'%code composition))))
      (t
       (if (eq (getf contract :kind) :reference-service)
           "reference only (`C`)"
           "provider-only replacement contract")))))

(defun %service-contract-table-lines (data)
  (let* ((common-events (getf data :common-events))
         (contracts (getf data :contracts))
         (rows '()))
    (dolist (contract contracts)
      (let* ((protected (getf contract :protected))
             (category (getf contract :category))
             (protected-text
               (if protected
                   (if category
                       (format nil "Yes (~A)" (%code category))
                       "Yes")
                   "No")))
        (push
         (format nil "| ~A | ~A ~(~A~) | ~A / ~A | ~A | ~A | ~A | ~A |"
                 (%code (getf contract :id))
                 (%code (getf contract :contract-version))
                 (getf contract :status)
                 (%code (getf contract :owner-system))
                 (%code (getf contract :interface-system))
                 (%contract-provider-text contract)
                 (%contract-dependency-text contract)
                 protected-text
                 (%contract-consumer-text contract common-events))
         rows)))
    (append
     (list
      "| Service ID | Version / status | Owner / interface system | Provider plugin / implementation systems | Required / optional services | Protected | Consumers |"
      "| --- | --- | --- | --- | --- | --- | --- |")
     (nreverse rows))))

(defun %service-summary-lines (root data)
  (let* ((contracts (getf data :contracts))
         (catalog (ailh-boot:default-core-plugin-catalog))
         (descriptors (ailh-boot:core-plugin-catalog-descriptors catalog))
         (statuses (mapcar (lambda (contract) (getf contract :status)) contracts))
         (protected-count (count-if (lambda (contract)
                                      (getf contract :protected))
                                    contracts)))
    (list
     (format nil "The core catalog contains ~D built-in descriptors and the service contract"
             (length descriptors))
     (format nil "inventory contains ~D contracts (~D active, ~D reserved, ~D planned), including"
             (length contracts)
             (count :active statuses)
             (count :reserved statuses)
             (count :planned statuses))
     (format nil "~D protected contracts. The table above and these counts are generated from"
             protected-count)
     "`docs/service-contracts.sexp` and the built-in core catalog by"
     "`scripts/contract-matrix.sh --write`. Plugin scopes dispose backend registrations"
     "and service publications on stop/rollback; health and structured diagnostics"
     "report the started service/provider identity.")))

(defun %event-schema-summary (schema)
  (if schema
      (let ((*print-pretty* nil)
            (*print-circle* nil)
            (*print-length* 12)
            (*print-level* 4))
        (format nil "~A" schema))
      "—"))

(defun %event-contract-table-lines (report)
  (let ((descriptors (getf report :descriptors))
        (rows '()))
    (dolist (entry descriptors)
      (let ((category (getf entry :category))
            (key-event-p (getf entry :key-event-p))
            (schema-p (getf entry :payload-schema-p))
            (encoder-p (getf entry :encoder-p))
            (decoder-p (getf entry :decoder-p)))
        (push
         (format nil "| ~A | ~D | ~A | ~A | ~A | ~A | ~A | ~A | ~A |"
                 (%code (getf entry :type))
                 (getf entry :version)
                 (if category (%code category) "—")
                 (if (getf entry :owner) (%code (getf entry :owner)) "—")
                 (if key-event-p "yes" "no")
                 (if (getf entry :dispatch-mode)
                     (%code (getf entry :dispatch-mode))
                     "—")
                 (if schema-p "yes" "—")
                 (if (and encoder-p decoder-p) "encode/decode" "—")
                 (cond
                   (key-event-p "schema + dispatch mode + payload")
                   (schema-p "payload schema")
                   (t "descriptor presence")))
         rows)))
    (append
     (list
      "| Event | Version | Category | Owner | Key | Dispatch mode | Payload schema | Codec | Invariants |"
      "| --- | ---: | --- | --- | --- | --- | --- | --- | --- |")
     (nreverse rows))))

(defun %key-event-schema-lines (report)
  (let ((lines '()))
    (dolist (entry (getf report :key-events))
      (setf lines
            (append lines
                    (list
                     (format nil "### ~A" (%code (getf entry :type)))
                     ""
                     (format nil "- version: ~D" (getf entry :version))
                     (format nil "- owner/category: ~A / ~A"
                             (%display-value (getf entry :owner))
                             (%display-value (getf entry :category)))
                     (format nil "- dispatch mode: ~A"
                             (if (getf entry :dispatch-mode)
                                 (%code (getf entry :dispatch-mode))
                                 "— (codec event)"))
                     (format nil "- codec: ~A"
                             (if (and (getf entry :encoder-p)
                                      (getf entry :decoder-p))
                                 "encode/decode"
                                 "—"))
                     (format nil "- payload schema: ~A"
                             (%event-schema-summary
                              (getf entry :payload-schema)))
                     ""))))
    lines))

(defun %issue-lines (issues)
  (if issues
      (mapcar (lambda (issue)
                (format nil "- `~A` ~A~@[: ~A~]"
                        (getf issue :code)
                        (or (getf issue :type)
                            (getf issue :service-id))
                        (getf issue :message)))
              issues)
      (list "- none")))

(defun %generated-contract-matrix-doc (root data)
  (declare (ignore root))
  (let* ((services (ailh-boot:bootstrap-service-contract-diagnostics))
         (events (ailh-event-registry:event-registry-contract-report
                  (ailh-event-registry:current-event-registry)))
         (all-issues (append (getf services :issues)
                             (getf events :issues))))
    (with-output-to-string (stream)
      (format stream "# Generated Contract and Event Matrix~%~%")
      (format stream "This document is generated from `docs/service-contracts.sexp`,~%")
      (format stream "the built-in core plugin catalog, and registered `ailh-event-registry` descriptors.~%")
      (format stream "Regenerate with `./scripts/contract-matrix.sh --write`; verify with `--check`.~%~%")
      (format stream "## 1. Summary~%~%")
      (format stream "| Metric | Value |~%| --- | ---: |~%")
      (format stream "| Inventory contracts | ~D |~%" (length (getf data :contracts)))
      (format stream "| Core-catalog contract entries | ~D |~%" (getf (getf services :summary) :contracts))
      (format stream "| Protected contracts | ~D |~%" (getf (getf services :summary) :protected-contracts))
      (format stream "| Event descriptors | ~D |~%" (getf (getf events :summary) :descriptors))
      (format stream "| Key events | ~D |~%" (getf (getf events :summary) :key-events))
      (format stream "| Schema-bearing descriptors | ~D |~%" (getf (getf events :summary) :schema-descriptors))
      (format stream "| Generated issues | ~D |~%~%" (length all-issues))
      (format stream "## 2. Service contract matrix~%~%")
      (format stream "| Service ID | Version | Status | Kind | Protected | Provider plugins | Required | Optional | Owner / interface | Events | Consumers |~%")
      (format stream "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |~%")
      (dolist (contract (getf data :contracts))
        (format stream "| ~A | ~A | ~A | ~A | ~A | ~A | ~A | ~A | ~A / ~A | ~A | ~A |~%"
                (%code (getf contract :id))
                (%code (getf contract :contract-version))
                (%code (getf contract :status))
                (%code (getf contract :kind))
                (if (getf contract :protected) "yes" "no")
                (let ((providers (or (getf contract :provider-plugins)
                                     (let ((provider (getf contract :provider-plugin)))
                                       (and provider (list provider)))
                                     '())))
                  (if providers
                      (%join (mapcar #'%code providers))
                      "—"))
                (let ((required (getf contract :required-services)))
                  (if required (%join (mapcar #'%code required)) "—"))
                (let ((optional (getf contract :optional-services)))
                  (if optional (%join (mapcar #'%code optional)) "—"))
                (%code (getf contract :owner-system))
                (%code (getf contract :interface-system))
                (let ((events (getf contract :events)))
                  (if events (%join (mapcar #'%code events)) "—"))
                (let ((consumers (getf contract :consumer-systems)))
                  (if consumers (%join (mapcar #'%code consumers)) "—"))))
      (format stream "~%## 3. Service contract diagnostics~%~%")
      (format stream "Runtime core-catalog diagnostics: `~A` (~D issues).~%~%"
              (if (getf services :ok) "ok" "issues")
              (length (getf services :issues)))
      (dolist (line (%issue-lines (getf services :issues)))
        (format stream "~A~%" line))
      (format stream "~%## 4. Event contract and invariant test matrix~%~%")
      (format stream "Dispatch modes declared: ~A.~%~%"
              (%join (mapcar #'%code (getf events :dispatch-modes))))
      (dolist (line (%event-contract-table-lines events))
        (format stream "~A~%" line))
      (format stream "~%## 5. Key event payload schemas and dispatch invariants~%~%")
      (dolist (line (%key-event-schema-lines events))
        (format stream "~A~%" line))
      (format stream "## 6. Event descriptor diagnostics~%~%")
      (format stream "Event contract diagnostics: `~A` (~D issues).~%~%"
              (if (getf events :ok) "ok" "issues")
              (length (getf events :issues)))
      (dolist (line (%issue-lines (getf events :issues)))
        (format stream "~A~%" line))
      (format stream "~%## 7. Verification matrix~%~%")
      (format stream "| Family | Source | Invariant | Verification |~%")
      (format stream "| --- | --- | --- | --- |~%")
      (format stream "| Service contracts | `docs/service-contracts.sexp` + core catalog | provider/version/protected/required-service parity | `bootstrap-service-contract-diagnostics`, `t/architecture/service-contract-tests.lisp`, `./scripts/check-all-plugin-boundaries.sh` |~%")
      (format stream "| Event descriptors | `ailh-event-registry` | descriptor presence, codec, schema validation | `event-registry-contract-report`, `t/foundation/event-registry-tests.lisp` |~%")
      (format stream "| Key events | `:key-event-p` descriptors | payload schema + owner/category + dispatch mode or codec | `check-event-dispatch-mode`, `validate-event-payload`, `t/architecture/contract-matrix-tests.lisp` |~%")
      (format stream "| Generated docs | `scripts/contract-matrix.lisp` | inventory/export-map/matrix counts | `./scripts/contract-matrix.sh --check` |~%"))))

(defun %replace-region (text start-marker end-marker replacement)
  (let ((start (search start-marker text)))
    (unless start
      (error "Missing region start marker ~A." start-marker))
    (let* ((body-start (+ start (length start-marker)))
           (end (search end-marker text :start2 body-start)))
      (unless end
        (error "Missing region end marker ~A." end-marker))
      (concatenate 'string
                   (subseq text 0 body-start)
                   (string #\Newline)
                   replacement
                   (unless (or (zerop (length replacement))
                               (char= (char replacement (1- (length replacement)))
                                      #\Newline))
                     (string #\Newline))
                   end-marker
                   (subseq text (+ end (length end-marker)))))))

(defun %format-lines (lines)
  (%join lines (string #\Newline)))

(defun %sync-service-inventory (root data)
  (let ((pathname (merge-pathnames "docs/service-contract-inventory.md" root)))
    (let* ((text (uiop:read-file-string pathname))
           (table (%format-lines (%service-contract-table-lines data)))
           (summary (%format-lines (%service-summary-lines root data))))
      (%replace-region
       (%replace-region text *service-table-start* *service-table-end* table)
       *service-summary-start* *service-summary-end* summary))))

(defun %package-export-count (package-name)
  (let ((package (find-package package-name)))
    (unless package
      (error "Package ~A is not loaded." package-name))
    (let ((count 0))
      (do-external-symbols (symbol package)
        (declare (ignore symbol))
        (incf count))
      count)))

(defun %sync-export-package-budgets (text counts)
  (let* ((start (search *export-package-start* text)))
    (unless start
      (error "Missing ~A." *export-package-start*))
    (let* ((body-start (+ start (length *export-package-start*)))
           (end (search *export-package-end* text :start2 body-start)))
      (unless end
        (error "Missing ~A." *export-package-end*))
      (let* ((region (subseq text body-start end))
         (lines (uiop:split-string region :separator '(#\Newline)))
         (output '()))
    (dolist (line lines)
      (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
        (if (uiop:string-prefix-p "| `" trimmed)
            (let* ((cells (mapcar (lambda (cell)
                                    (string-trim '(#\Space #\Tab #\Return) cell))
                                  (uiop:split-string trimmed :separator '(#\|))))
                   (raw-package (second cells))
                   (package-name (string-trim "`" raw-package))
                   (count (cdr (assoc package-name counts :test #'string=))))
              (push
               (if count
                   (format nil "| `~A` | ~D | ~A |"
                           package-name count (third cells))
                   line)
               output))
            (push line output))))
        (concatenate 'string
                     (subseq text 0 body-start)
                     (%format-lines (nreverse output))
                     (subseq text end))))))

(defun %count-symbols-in-block (lines)
  (let ((in-code nil)
        (count 0))
    (dolist (line lines)
      (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
        (cond
          (in-code
           (if (string= trimmed "```")
               (return count)
               (incf count (length (remove ""
                                           (uiop:split-string
                                            trimmed
                                            :separator '(#\Space #\Tab #\Return))
                                           :test #'string=)))))
          ((string= trimmed "```text")
           (setf in-code t)))))
    count))

(defun %sync-export-mapping-counters (text)
  (let ((start (search *export-mapping-start* text)))
    (unless start
      (error "Missing ~A." *export-mapping-start*))
    (let* ((body-start (+ start (length *export-mapping-start*)))
           (end (search *export-mapping-end* text :start2 body-start)))
      (unless end
        (error "Missing ~A." *export-mapping-end*))
      (let* ((region (subseq text body-start end))
             (lines (uiop:split-string region :separator '(#\Newline)))
             (output '()))
        (loop with remaining = lines
              while remaining
              for line = (pop remaining)
              do (push line output)
                 (when (uiop:string-prefix-p "Current unique exports:" line)
                   (let ((count (%count-symbols-in-block remaining)))
                     (setf (first output)
                           (format nil "Current unique exports: ~D" count)))))
        (concatenate 'string
                     (subseq text 0 body-start)
                     (%format-lines (nreverse output))
                     (subseq text end))))))

(defun %sync-export-map (root)
  (let* ((pathname (merge-pathnames "docs/orchestration-export-map.md" root))
         (text (uiop:read-file-string pathname))
         (counts
           (list
            (cons "ailh-orchestration" (%package-export-count "AILH-ORCHESTRATION"))
            (cons "ailh-workflow" (%package-export-count "AILH-WORKFLOW"))
            (cons "ailh-skills" (%package-export-count "AILH-SKILLS")))))
    (%sync-export-mapping-counters (%sync-export-package-budgets text counts))))

(defun %sync-package-dependencies (root)
  (let* ((script (namestring
                  (merge-pathnames "scripts/check-package-dependencies.sh" root)))
         (output (multiple-value-bind (output error-output code)
                     (uiop:run-program (list script)
                                       :output :string
                                       :error-output :string
                                       :ignore-error-status t)
                   (declare (ignore error-output))
                   (unless (zerop code)
                     (error "Package dependency check failed."))
                   output))
         (trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) output))
         (pathname (merge-pathnames "docs/package-dependencies.md" root))
         (text (uiop:read-file-string pathname)))
    (%replace-region text *package-deps-start* *package-deps-end* trimmed)))

(defun %write-text-file (pathname content)
  (with-open-file (stream pathname
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string content stream)))

(defun %desired-artifact-map (root)
  (let* ((data (%contract-data root))
         (matrix-pathname (merge-pathnames "docs/contract-matrix.md" root))
         (inventory-pathname
           (merge-pathnames "docs/service-contract-inventory.md" root))
         (export-pathname
           (merge-pathnames "docs/orchestration-export-map.md" root)))
    (list
     (cons matrix-pathname (%generated-contract-matrix-doc root data))
     (cons inventory-pathname (%sync-service-inventory root data))
     (cons export-pathname (%sync-export-map root))
     (cons (merge-pathnames "docs/package-dependencies.md" root)
           (%sync-package-dependencies root)))))

(defun %print-usage (&optional (stream *standard-output*))
  (format stream "Usage: scripts/contract-matrix.sh [--check|--write] [PROJECT_ROOT]~%~
Generate or verify docs/contract-matrix.md, service inventory generated sections,~%~
and orchestration export-map counters from descriptors and service contracts.~%"))

(defun main (arguments)
  (let ((mode :check)
        (root nil)
        (remaining (copy-list arguments)))
    (loop while remaining
          for argument = (pop remaining)
          do (cond
               ((member argument '("-h" "--help") :test #'string=)
                (%print-usage)
                (return-from main 0))
               ((member argument '("--check" "--write") :test #'string=)
                (setf mode (if (string= argument "--write") :write :check)))
               ((uiop:string-prefix-p "-" argument)
                (format *error-output* "ERROR: unknown argument ~S.~%" argument)
                (%print-usage *error-output*)
                (return-from main 2))
               ((null root)
                (setf root argument))
               (t
                (format *error-output* "ERROR: expected at most one PROJECT_ROOT.~%")
                (%print-usage *error-output*)
                (return-from main 2))))
    (let* ((root (if root
                     (uiop:ensure-directory-pathname (pathname root))
                     (%script-root))))
      (let ((artifacts (%desired-artifact-map root)))
        (ecase mode
          (:write
           (dolist (artifact artifacts)
             (%write-text-file (car artifact) (cdr artifact))
             (format t "Wrote ~A~%" (namestring (car artifact))))
           0)
          (:check
           (let ((drift '()))
             (dolist (artifact artifacts)
               (let* ((pathname (car artifact))
                      (desired (cdr artifact))
                      (actual (and (probe-file pathname)
                                   (uiop:read-file-string pathname))))
                 (unless (equal actual desired)
                   (push (namestring pathname) drift))))
             (if drift
                 (progn
                   (format *error-output*
                           "Contract matrix documentation drift detected in:~%")
                   (dolist (path (nreverse drift))
                     (format *error-output* "  - ~A~%" path))
                   (format *error-output*
                           "Run ./scripts/contract-matrix.sh --write to regenerate.~%")
                   1)
                 (progn
                   (format t "Contract matrix documentation check OK (~D artifacts).~%"
                           (length artifacts))
                   0)))))))))

(let ((arguments (uiop:command-line-arguments)))
  (handler-case
      (let ((exit-code (main arguments)))
        (finish-output)
        (uiop:quit exit-code))
    (error (condition)
      (format *error-output* "ERROR: ~A~%" condition)
      (finish-output *error-output*)
      (uiop:quit 1))))
