(in-package #:ailh-tests)

(in-suite :ailh-orchestration)

(defmacro orchestration-with-temp-dir ((directory) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "ailisp-harness-orchestration-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree (uiop:ensure-directory-pathname (truename ,path))
                                       :validate t :if-does-not-exist :ignore))))))

(defun orchestration-test-write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defclass orchestration-echo-provider (llm-provider)
  ())

(defmethod provider-complete ((provider orchestration-echo-provider) request)
  (declare (ignore provider))
  (let ((user-message (find :user
                            (reverse (completion-request-messages request))
                            :key #'message-role)))
    (make-completion-response
     :message (make-assistant-message
               (if user-message (message-content user-message) ""))
     :finish-reason :stop
     :model (completion-request-model request))))

(defun orchestration-test-echo-context ()
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry
      :providers (list (make-instance 'orchestration-echo-provider :id :echo))))
    (install-default-model-gateway context)
    context))

(defun orchestration-test-echo-definition ()
  (make-tool-definition
   :id :echo
   :description "Echo text."
   :parameters (list (make-tool-parameter
                      :name :text
                      :type 'string
                      :required-p t))))

(defun orchestration-test-echo-executor ()
  (make-standalone-tool-executor
   :handlers
   (list :echo
         (lambda (arguments execution-context)
           (declare (ignore execution-context))
           (format nil "echo:~A" (getf arguments :text))))))

;;; Skills

(test skill-model-validation-and-registry
  (let* ((keyword-list (list :review :code))
         (metadata (list :owner "team"))
         (skill (make-skill :id :code-review
                            :name "Code Review"
                            :description "Review code changes."
                            :instructions "Check correctness and tests."
                            :keywords keyword-list
                            :metadata metadata)))
    (is (eq :code-review (skill-id skill)))
    (is (string= "Code Review" (skill-name skill)))
    (is (string= "Review code changes." (skill-description skill)))
    (is (string= "Check correctness and tests." (skill-instructions skill)))
    (is (equal '(:review :code) (skill-keywords skill)))
    (is (equal '(:owner "team") (skill-metadata skill)))
    (let ((returned-keywords (skill-keywords skill))
          (returned-metadata (skill-metadata skill)))
      (setf (car returned-keywords) :changed
            (car returned-metadata) :changed)
      (is (equal '(:review :code) (skill-keywords skill)))
      (is (equal '(:owner "team") (skill-metadata skill)))))
  (let ((minimal (make-skill :id :minimal :instructions "Do minimal work.")))
    (is (string= "MINIMAL" (skill-name minimal)))
    (is (string= "" (skill-description minimal)))
    (is (null (skill-keywords minimal)))
    (is (null (skill-metadata minimal))))
  (signals invalid-skill
    (make-skill :id nil :instructions "x"))
  (signals invalid-skill
    (make-skill :id "skill" :instructions "x"))
  (signals invalid-skill
    (make-skill :id :x :name "" :instructions "x"))
  (signals invalid-skill
    (make-skill :id :x :name 42 :instructions "x"))
  (signals invalid-skill
    (make-skill :id :x :description 42 :instructions "x"))
  (signals invalid-skill
    (make-skill :id :x :instructions nil))
  (signals invalid-skill
    (make-skill :id :x :instructions ""))
  (signals invalid-skill
    (make-skill :id :x :instructions 42))
  (signals invalid-skill
    (make-skill :id :x :instructions "x" :keywords "review"))
  (signals invalid-skill
    (make-skill :id :x :instructions "x" :keywords (list :ok nil)))
  (signals invalid-skill
    (make-skill :id :x :instructions "x" :metadata (list :odd)))
  (signals invalid-skill
    (make-skill :id :x :instructions "x" :metadata (list "key" 1)))
  (let* ((first (make-skill :id :first :instructions "First."))
         (second (make-skill :id :second :instructions "Second."))
         (registry (make-skill-registry :skills (list first second))))
    (is (eq first (skill-registry-find registry :first)))
    (is (eq second (skill-registry-find registry :second)))
    (is (null (skill-registry-find registry :missing)))
    (is (equal '(:first :second) (skill-registry-ids registry)))
    (is (equal (list first second) (skill-registry-skills registry)))
    (is (eq first (resolve-skill registry :first)))
    (handler-case
        (progn
          (skill-registry-register
           registry (make-skill :id :first :instructions "Duplicate."))
          (fail "Expected DUPLICATE-SKILL to be signaled."))
      (duplicate-skill (condition)
        (is (eq :first (duplicate-skill-id condition)))))
    (handler-case
        (progn
          (resolve-skill registry :missing)
          (fail "Expected UNKNOWN-SKILL to be signaled."))
      (unknown-skill (condition)
        (is (eq :missing (unknown-skill-id condition)))))
    (is (skill-registry-remove registry :first))
    (is (not (skill-registry-remove registry :first)))
    (is (equal '(:second) (skill-registry-ids registry)))
    (let ((skills (skill-registry-skills registry)))
      (setf (car skills) nil)
      (is (equal (list second) (skill-registry-skills registry))))
    (signals invalid-skill-selection (resolve-skill registry nil))
    (signals error (skill-registry-register registry 42))))

(test skill-selection-and-prompt-rendering
  (let* ((code-review
           (make-skill :id :code-review
                       :name "Code Review"
                       :instructions "Review carefully."
                       :keywords (list :review :code)))
         (debugging
           (make-skill :id :debug
                       :name "Debugging"
                       :instructions "Trace failures."
                       :keywords (list :debug :trace)))
         (documentation
           (make-skill :id :docs
                       :name "Documentation"
                       :instructions "Write docs."
                       :keywords (list :docs :documentation)))
         (release-notes
           (make-skill :id :release-notes
                       :instructions "Summarize release notes."))
         (common-first
           (make-skill :id :common-first
                       :name "Common First"
                       :instructions "First common."
                       :keywords (list :common)))
         (common-second
           (make-skill :id :common-second
                       :name "Common Second"
                       :instructions "Second common."
                       :keywords (list :common)))
         (registry
           (make-skill-registry
            :skills (list code-review debugging documentation release-notes
                          common-first common-second))))
    (is (eq code-review (select-skill registry "Please review this code")))
    (is (eq debugging (select-skill registry "debug the failing trace")))
    (is (eq documentation (select-skill registry "write documentation")))
    (is (eq release-notes (select-skill registry "add release-notes entries")))
    (is (null (select-skill registry "unrelated request")))
    (is (equal '(:code-review)
               (mapcar #'skill-id
                       (select-skills registry "review code" :limit 1))))
    (is (equal '(:code-review :debug)
               (mapcar #'skill-id
                       (select-skills registry "debug and review code"))))
    (is (equal '(:code-review :debug)
               (mapcar #'skill-id
                       (select-skills registry "debug and review code" :limit 2))))
    (is (equal '(:common-first :common-second)
               (mapcar #'skill-id
                       (select-skills registry "common task"))))
    (is (equal '() (select-skills registry "unrelated request")))
    (signals invalid-skill-selection (select-skills registry 42))
    (signals invalid-skill-selection (select-skills registry "x" :limit 0))
    (signals invalid-skill-selection (select-skills registry "x" :limit -1))
    (signals invalid-skill-selection (select-skills registry "x" :limit :one))
    (let ((rendered (render-skill-prompt code-review "Please review.")))
      (is (search "Skill: Code Review" rendered))
      (is (search "Review carefully." rendered))
      (is (search "Please review." rendered)))
    (signals invalid-skill-selection (render-skill-prompt code-review 42))))

(test skill-descriptor-loading-and-context
  (orchestration-with-temp-dir (directory)
    (let* ((skills-root (merge-pathnames "skills/" directory))
           (code-dir (merge-pathnames "code-review/" skills-root))
           (docs-dir (merge-pathnames "docs/" skills-root))
           (ignored-dir (merge-pathnames "ignored/" skills-root))
           (code-manifest (merge-pathnames "skill.sexp" code-dir))
           (docs-manifest (merge-pathnames "skill.sexp" docs-dir))
           (docs-instructions (orchestration-test-write-file
                               (merge-pathnames "instructions.md" docs-dir)
                               "Write clear docs.")))
      (declare (ignore docs-instructions))
      (orchestration-test-write-file
       code-manifest
       "(:id :code-review :name \"Code Review\" :description \"Review.\" :keywords (:review :code) :instructions \"Check code.\" :metadata (:owner \"team\"))")
      (orchestration-test-write-file
       docs-manifest
       "(:id :docs :description \"Write docs.\" :keywords (:docs) :instructions-file \"instructions.md\")")
      (orchestration-test-write-file
       (merge-pathnames "notes.txt" ignored-dir)
       "ignored")
      (let ((code-skill (load-skill-file code-manifest))
            (docs-skill (load-skill-file docs-manifest)))
        (is (eq :code-review (skill-id code-skill)))
        (is (string= "Code Review" (skill-name code-skill)))
        (is (string= "Check code." (skill-instructions code-skill)))
        (is (equal '(:review :code) (skill-keywords code-skill)))
        (is (equal '(:owner "team") (skill-metadata code-skill)))
        (is (eq :docs (skill-id docs-skill)))
        (is (string= "DOCS" (skill-name docs-skill)))
        (is (string= "Write clear docs." (skill-instructions docs-skill))))
      (let ((files (discover-skill-files skills-root)))
        (is (= 2 (length files)))
        (is (equal (sort (list (namestring code-manifest)
                               (namestring docs-manifest))
                         #'string<)
                   (mapcar #'namestring files))))
      (is (null (discover-skill-files (merge-pathnames "missing/" directory))))
      (signals skill-load-error (discover-skill-files 42))
      (let ((registry (load-skill-registry skills-root)))
        (is (equal '(:code-review :docs) (skill-registry-ids registry)))
        (is (string= "Write clear docs."
                     (skill-instructions (resolve-skill registry :docs)))))
      (signals duplicate-skill
        (load-skill-registry skills-root
                             :registry (load-skill-registry skills-root))))
    (let ((directory (merge-pathnames "bad/" directory)))
      (let ((file (merge-pathnames "skill.sexp" directory)))
        (orchestration-test-write-file file "(:id :x)")
        (signals invalid-skill-descriptor (load-skill-file file)))
      (let ((file (merge-pathnames "both.sexp" directory)))
        (orchestration-test-write-file
         file "(:id :x :instructions \"a\" :instructions-file \"b.md\")")
        (signals invalid-skill-descriptor (load-skill-file file)))
      (let ((file (merge-pathnames "unknown-key.sexp" directory)))
        (orchestration-test-write-file
         file "(:id :x :instructions \"a\" :unknown 1)")
        (signals invalid-skill-descriptor (load-skill-file file)))
      (let ((file (merge-pathnames "duplicate-key.sexp" directory)))
        (orchestration-test-write-file
         file "(:id :x :id :y :instructions \"a\")")
        (signals invalid-skill-descriptor (load-skill-file file)))
      (let ((file (merge-pathnames "unsafe.sexp" directory)))
        (orchestration-test-write-file
         file "(:id :x :instructions-file \"../secret.md\")")
        (signals invalid-skill-descriptor (load-skill-file file)))
      (let ((file (merge-pathnames "missing-file.sexp" directory)))
        (orchestration-test-write-file
         file "(:id :x :instructions-file \"missing.md\")")
        (signals skill-load-error (load-skill-file file)))
      (let ((file (merge-pathnames "broken.sexp" directory)))
        (orchestration-test-write-file file "(:id :x")
        (signals invalid-skill-descriptor (load-skill-file file)))
      (let ((file (merge-pathnames "trailing.sexp" directory)))
        (orchestration-test-write-file file "(:id :x :instructions \"a\") extra")
        (signals invalid-skill-descriptor (load-skill-file file)))
      (let ((file (merge-pathnames "unsafe-read.sexp" directory)))
        (orchestration-test-write-file file "#.(error \"should not run\")")
        (signals invalid-skill-descriptor (load-skill-file file)))
      (signals skill-load-error
        (load-skill-file (merge-pathnames "missing.sexp" directory))))
    (signals skill-load-error (load-skill-file 42))
    (let* ((skill (make-skill :id :context-skill :instructions "Context."))
           (registry (make-skill-registry :skills (list skill)))
           (context (make-context)))
      (signals skill-registry-missing (context-skill-registry context))
      (is (eq registry (install-skill-registry context registry)))
      (is (eq registry (context-skill-registry context)))
      (is (eq skill (resolve-skill (context-skill-registry context) :context-skill)))
      (signals error (install-skill-registry context 42)))))

;;; Workflows

(test workflow-definition-and-registry-validation
  (let* ((first (make-workflow-step
                 :id :first
                 :description "First step."
                 :prompt "Start {{input}}"
                 :metadata (list :note "one")))
         (second (make-workflow-step
                  :id :second
                  :prompt "Continue {{previous}}"
                  :skill-id :code-review
                  :max-turns 3)))
    (is (eq :first (workflow-step-id first)))
    (is (string= "First step." (workflow-step-description first)))
    (is (string= "Start {{input}}" (workflow-step-prompt first)))
    (is (null (workflow-step-skill-id first)))
    (is (null (workflow-step-max-turns first)))
    (is (equal '(:note "one") (workflow-step-metadata first)))
    (is (eq :second (workflow-step-id second)))
    (is (eq :code-review (workflow-step-skill-id second)))
    (is (= 3 (workflow-step-max-turns second)))
    (let ((metadata (workflow-step-metadata first)))
      (setf (car metadata) :changed)
      (is (equal '(:note "one") (workflow-step-metadata first)))))
  (signals invalid-workflow-step (make-workflow-step :id nil :prompt "x"))
  (signals invalid-workflow-step (make-workflow-step :id :x :prompt 42))
  (signals invalid-workflow-step (make-workflow-step :id :x :description 42 :prompt "x"))
  (signals invalid-workflow-step (make-workflow-step :id :x :skill-id "code" :prompt "x"))
  (signals invalid-workflow-step (make-workflow-step :id :x :max-turns 0 :prompt "x"))
  (signals invalid-workflow-step (make-workflow-step :id :x :max-turns :many :prompt "x"))
  (signals invalid-workflow-step
    (make-workflow-step :id :x :prompt "x" :metadata (list :odd)))
  (let* ((first (make-workflow-step :id :first :prompt "one"))
         (second (make-workflow-step :id :second :prompt "two"))
         (workflow (make-workflow :id :demo
                                  :description "Demo workflow."
                                  :steps (list first second)
                                  :max-turns 5
                                  :metadata (list :owner "team"))))
    (is (eq :demo (workflow-id workflow)))
    (is (string= "Demo workflow." (workflow-description workflow)))
    (is (= 2 (workflow-step-count workflow)))
    (is (equal (list first second) (workflow-steps workflow)))
    (is (eq first (workflow-find-step workflow :first)))
    (is (null (workflow-find-step workflow :missing)))
    (is (= 5 (workflow-max-turns workflow)))
    (is (equal '(:owner "team") (workflow-metadata workflow)))
    (let ((steps (workflow-steps workflow))
          (metadata (workflow-metadata workflow)))
      (setf (car steps) nil
            (car metadata) :changed)
      (is (equal (list first second) (workflow-steps workflow)))
      (is (equal '(:owner "team") (workflow-metadata workflow)))))
  (signals invalid-workflow
    (make-workflow :id nil :steps (list (make-workflow-step :id :a :prompt "x"))))
  (signals invalid-workflow (make-workflow :id :x :steps nil))
  (signals invalid-workflow (make-workflow :id :x :steps (list 42)))
  (signals invalid-workflow
    (make-workflow :id :x :description 42
                   :steps (list (make-workflow-step :id :a :prompt "x"))))
  (signals invalid-workflow
    (make-workflow :id :x :max-turns 0
                   :steps (list (make-workflow-step :id :a :prompt "x"))))
  (signals invalid-workflow
    (make-workflow :id :x :metadata (list :odd)
                   :steps (list (make-workflow-step :id :a :prompt "x"))))
  (handler-case
      (progn
        (make-workflow :id :x
                       :steps (list (make-workflow-step :id :a :prompt "1")
                                    (make-workflow-step :id :a :prompt "2")))
        (fail "Expected DUPLICATE-WORKFLOW-STEP to be signaled."))
    (duplicate-workflow-step (condition)
      (is (eq :a (duplicate-workflow-step-id condition)))))
  (let* ((first (make-workflow :id :first
                               :steps (list (make-workflow-step :id :a :prompt "1"))))
         (second (make-workflow :id :second
                                :steps (list (make-workflow-step :id :b :prompt "2"))))
         (registry (make-workflow-registry :workflows (list first second))))
    (is (eq first (workflow-registry-find registry :first)))
    (is (eq second (workflow-registry-find registry :second)))
    (is (null (workflow-registry-find registry :missing)))
    (is (equal '(:first :second) (workflow-registry-ids registry)))
    (is (equal (list first second) (workflow-registry-workflows registry)))
    (handler-case
        (progn
          (workflow-registry-register
           registry (make-workflow :id :first
                                   :steps (list (make-workflow-step
                                                 :id :x :prompt "x"))))
          (fail "Expected DUPLICATE-WORKFLOW to be signaled."))
      (duplicate-workflow (condition)
        (is (eq :first (duplicate-workflow-id condition)))))
    (is (workflow-registry-remove registry :first))
    (is (not (workflow-registry-remove registry :first)))
    (is (equal '(:second) (workflow-registry-ids registry)))
    (let ((workflows (workflow-registry-workflows registry)))
      (setf (car workflows) nil)
      (is (equal (list second) (workflow-registry-workflows registry))))))

(test workflow-template-rendering
  (let ((outputs (list (cons :first "out-1")
                       (cons :second "out-2"))))
    (is (string= "Hello world from previous via out-1 and out-2"
                 (render-workflow-prompt
                  "Hello {{input}} from {{previous}} via {{step:first}} and {{ step:second }}"
                  :input "world"
                  :previous "previous"
                  :outputs outputs)))
    (is (string= "plain text"
                 (render-workflow-prompt "plain text" :input "x")))
    (is (string= ""
                 (render-workflow-prompt "")))
    (signals invalid-workflow-template
      (render-workflow-prompt "{{unknown}}" :input "x"))
    (signals invalid-workflow-template
      (render-workflow-prompt "{{step:missing}}" :input "x" :outputs outputs))
    (signals invalid-workflow-template
      (render-workflow-prompt "{{}}"))
    (signals invalid-workflow-template
      (render-workflow-prompt "{{input"))
    (signals invalid-workflow-template
      (render-workflow-prompt 42))
    (signals invalid-workflow-execution
      (render-workflow-prompt "{{input}}" :input 42))
    (signals invalid-workflow-execution
      (render-workflow-prompt "{{previous}}" :previous 42))
    (signals invalid-workflow-execution
      (render-workflow-prompt "{{step:first}}" :outputs (list :first)))
    (signals invalid-workflow-execution
      (render-workflow-prompt "{{step:first}}" :outputs (list (list :first 42))))))

(test workflow-run-success-with-templates-skills-and-factory
  (let* ((context (orchestration-test-echo-context))
         (skill (make-skill
                 :id :code-review
                 :name "Code Review"
                 :instructions "Inspect carefully."
                 :keywords (list :review)))
         (skill-registry (make-skill-registry :skills (list skill)))
         (workflow
           (make-workflow
            :id :release-flow
            :description "Three step flow."
            :max-turns 5
            :steps
            (list (make-workflow-step :id :first :prompt "Start {{input}}")
                  (make-workflow-step :id :second
                                      :prompt "Use {{previous}}"
                                      :skill-id :code-review)
                  (make-workflow-step :id :third
                                      :prompt "Final {{previous}} | {{step:first}}"))))
         (factory-calls '())
         (agents '())
         (factory
           (lambda (step prompt)
             (push (list step prompt) factory-calls)
             (let ((agent (make-standalone-agent :context context
                                      :provider-id :echo
                                      :model "echo-model"
                                      :system-prompt "sys")))
               (push agent agents)
               agent)))
         (result (run-workflow workflow
                               :input "alpha"
                               :agent-factory factory
                               :skill-registry skill-registry))
         (step-results (workflow-run-result-step-results result)))
    (is (eq :release-flow (workflow-run-result-workflow-id result)))
    (is (eq :completed (workflow-run-result-stop-reason result)))
    (is (null (workflow-run-result-condition result)))
    (is (= 3 (length step-results)))
    (is (equal '(1 2 3) (mapcar #'workflow-step-result-index step-results)))
    (is (equal '(:first :second :third)
               (mapcar #'workflow-step-result-step-id step-results)))
    (is (equal '(:ok :ok :ok)
               (mapcar #'workflow-step-result-status step-results)))
    (is (equal (list "Start alpha"
                     (format nil "Skill: Code Review~%Inspect carefully.~%~%Use Start alpha")
                     (format nil "Final ~A | Start alpha"
                             (format nil "Skill: Code Review~%Inspect carefully.~%~%Use Start alpha")))
               (mapcar #'workflow-step-result-output step-results)))
    (is (equal (mapcar #'workflow-step-result-output step-results)
               (mapcar #'workflow-step-result-prompt step-results)))
    (is (string= (third (mapcar #'workflow-step-result-output step-results))
                 (workflow-run-result-final-output result)))
    (is (equal '(:third :second :first)
               (mapcar #'workflow-step-id (mapcar #'first factory-calls))))
    (is (= 3 (length agents)))
    (is (not (eq (first agents) (second agents))))
    (is (not (eq (second agents) (third agents))))
    (dolist (step-result step-results)
      (is (typep (workflow-step-result-agent-run-result step-result)
                 'agent-run-result)))
    (is (equal '(1 1 1)
               (mapcar (lambda (agent)
                         (length (agent-trace-steps (agent-trace agent))))
                       agents)))))

(test workflow-run-errors-stop-execution
  (let* ((context (orchestration-test-echo-context))
         (workflow
           (make-workflow
            :id :failing-template
            :steps
            (list (make-workflow-step :id :first :prompt "One {{input}}")
                  (make-workflow-step :id :second :prompt "Bad {{missing}}")
                  (make-workflow-step :id :third :prompt "Never"))))
         (factory-calls 0)
         (result (run-workflow workflow
                               :input "x"
                               :agent-factory
                               (lambda (step prompt)
                                 (declare (ignore step prompt))
                                 (incf factory-calls)
                                 (make-standalone-agent :context context
                                             :provider-id :echo
                                             :model "echo-model")))))
    (is (eq :error (workflow-run-result-stop-reason result)))
    (is (typep (workflow-run-result-condition result) 'invalid-workflow-template))
    (is (= 1 factory-calls))
    (let ((step-results (workflow-run-result-step-results result)))
      (is (= 2 (length step-results)))
      (is (eq :ok (workflow-step-result-status (first step-results))))
      (is (eq :error (workflow-step-result-status (second step-results))))
      (is (typep (workflow-step-result-condition (second step-results))
                 'invalid-workflow-template))
      (is (string= "One x" (workflow-run-result-final-output result)))
      (is (null (workflow-step-result-prompt (second step-results))))))
  (let* ((context (orchestration-test-echo-context))
         (workflow
           (make-workflow
            :id :skill-failure
            :steps (list (make-workflow-step :id :step
                                             :prompt "Do it"
                                             :skill-id :missing))))
         (result (run-workflow workflow
                               :agent-factory
                               (lambda (step prompt)
                                 (declare (ignore step prompt))
                                 (make-standalone-agent :context context
                                             :provider-id :echo
                                             :model "echo-model")))))
    (is (eq :error (workflow-run-result-stop-reason result)))
    (let ((condition (workflow-run-result-condition result)))
      (is (typep condition 'skill-registry-missing))
      (is (typep (workflow-step-result-condition
                  (first (workflow-run-result-step-results result)))
                 'skill-registry-missing))))
  (let* ((context (orchestration-test-echo-context))
         (skill (make-skill :id :known :instructions "Known."))
         (registry (make-skill-registry :skills (list skill)))
         (workflow
           (make-workflow
            :id :unknown-skill
            :steps (list (make-workflow-step :id :step
                                             :prompt "Do it"
                                             :skill-id :missing))))
         (result (run-workflow workflow
                               :agent-factory
                               (lambda (step prompt)
                                 (declare (ignore step prompt))
                                 (make-standalone-agent :context context
                                             :provider-id :echo
                                             :model "echo-model"))
                               :skill-registry registry)))
    (is (eq :error (workflow-run-result-stop-reason result)))
    (is (typep (workflow-run-result-condition result) 'unknown-skill))
    (is (eq :missing (unknown-skill-id (workflow-run-result-condition result)))))
  (let* ((provider (make-fake-provider
                    :id :fake
                    :responses (list (list :kind :authentication :message "bad key"))))
         (context (make-context))
         (workflow
           (make-workflow
            :id :provider-failure
            :steps (list (make-workflow-step :id :step :prompt "Do it"))))
         (result (progn
                   (install-provider-registry
                    context
                    (make-provider-registry :providers (list provider)))
                   (install-default-model-gateway context)
                   (run-workflow
                    workflow
                    :agent-factory
                    (lambda (step prompt)
                      (declare (ignore step prompt))
                      (make-standalone-agent :context context
                                  :provider-id :fake
                                  :model "test-model"))))))
    (is (eq :error (workflow-run-result-stop-reason result)))
    (is (typep (workflow-run-result-condition result) 'provider-authentication-error)))
  (let* ((context (orchestration-test-echo-context))
         (workflow
           (make-workflow
            :id :bad-factory
            :steps (list (make-workflow-step :id :step :prompt "Do it")))))
    (let ((result (run-workflow workflow
                                :agent-factory (lambda (step prompt)
                                                 (declare (ignore step prompt))
                                                 42))))
      (is (eq :error (workflow-run-result-stop-reason result)))
      (is (typep (workflow-run-result-condition result)
                 'invalid-workflow-execution)))
    (signals invalid-workflow-execution
      (run-workflow workflow :agent-factory 42))
    (signals invalid-workflow-execution
      (run-workflow workflow :agent-factory
                    (lambda (step prompt)
                      (declare (ignore step prompt))
                      (make-standalone-agent :context context
                                  :provider-id :echo
                                  :model "echo-model"))
                    :input 42))
    (signals invalid-workflow-execution
      (run-workflow workflow :agent-factory
                    (lambda (step prompt)
                      (declare (ignore step prompt))
                      (make-standalone-agent :context context
                                  :provider-id :echo
                                  :model "echo-model"))
                    :skill-registry 42))))

(test workflow-enforces-max-turns
  (let* ((definition (orchestration-test-echo-definition))
         (executor (orchestration-test-echo-executor))
         (registry (make-tool-registry :definitions (list definition)))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1"
                                               :name :echo
                                               :arguments (list :text "hi")))))))
         (context (make-context))
         (created-agents '())
         (workflow
           (make-workflow
            :id :bounded
            :max-turns 3
            :steps
            (list (make-workflow-step :id :bounded-step
                                      :prompt "Loop"
                                      :max-turns 2))))
         (result (progn
                   (install-provider-registry
                    context
                    (make-provider-registry :providers (list provider)))
                   (install-default-model-gateway context)
                   (run-workflow
                    workflow
                    :agent-factory
                    (lambda (step prompt)
                      (declare (ignore step prompt))
                      (let ((agent (make-standalone-agent
                                    :context context
                                    :provider-id :fake
                                    :model "test-model"
                                    :tool-registry registry
                                    :tool-executor executor)))
                        (push agent created-agents)
                        agent))))))
    (is (eq :completed (workflow-run-result-stop-reason result)))
    (is (= 1 (length created-agents)))
    (let* ((step-result (first (workflow-run-result-step-results result)))
           (run-result (workflow-step-result-agent-run-result step-result)))
      (is (eq :ok (workflow-step-result-status step-result)))
      (is (eq :max-turns (agent-run-result-stop-reason run-result)))
      (is (= 2 (agent-run-result-turns run-result)))
      (is (= 4 (length (agent-trace-steps
                        (agent-trace (first created-agents))))))
      (is (string= "" (workflow-step-result-output step-result))))))

;;; Subagents

(test subagent-config-validation-and-isolation
  (let ((subagent (make-standalone-subagent :id :worker
                                 :provider-id :fake
                                 :model "test-model")))
    (is (eq :worker (subagent-id subagent)))
    (is (eq :fake (subagent-provider-id subagent)))
    (is (string= "test-model" (subagent-model subagent)))
    (is (null (subagent-system-prompt subagent)))
    (is (typep (subagent-tool-registry subagent) 'tool-registry))
    (is (typep (subagent-tool-executor subagent) 'tool-executor))
    (is (= 4 (subagent-max-turns subagent)))
    (is (= 8 (subagent-max-tool-calls subagent)))
    (is (null (subagent-temperature subagent)))
    (is (null (subagent-max-tokens subagent)))
    (is (typep (subagent-retry-policy subagent) 'retry-policy))
    (is (null (subagent-timeout subagent))))
  (let ((subagent (make-standalone-subagent :id :configured
                                 :provider-id :fake
                                 :model "m"
                                 :system-prompt "sys"
                                 :max-turns 2
                                 :max-tool-calls 0
                                 :temperature 0.2
                                 :max-tokens 32
                                 :timeout 1.5)))
    (is (string= "sys" (subagent-system-prompt subagent)))
    (is (= 2 (subagent-max-turns subagent)))
    (is (= 0 (subagent-max-tool-calls subagent)))
    (is (= 0.2 (subagent-temperature subagent)))
    (is (= 32 (subagent-max-tokens subagent)))
    (is (= 1.5 (subagent-timeout subagent))))
  (let ((unlimited (make-standalone-subagent :id :unlimited
                                  :provider-id :fake
                                  :model "m"
                                  :max-tool-calls nil)))
    (is (null (subagent-max-tool-calls unlimited))))
  (signals invalid-subagent (make-standalone-subagent :id nil :provider-id :fake :model "m"))
  (signals invalid-subagent (make-standalone-subagent :id :x :provider-id nil :model "m"))
  (signals invalid-subagent (make-standalone-subagent :id :x :provider-id :fake :model ""))
  (signals invalid-subagent (make-standalone-subagent :id :x :provider-id :fake :model 42))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :system-prompt 42))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :tool-registry 42))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :tool-executor 42))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :max-turns 0))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :max-turns :many))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :max-tool-calls -1))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :max-tool-calls :many))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :temperature -0.1))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :max-tokens 0))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :retry-policy 42))
  (signals invalid-subagent
    (make-standalone-subagent :id :x :provider-id :fake :model "m" :timeout 0))
  (let* ((provider (make-instance 'orchestration-echo-provider :id :echo))
         (parent (make-context))
         (child (make-isolated-subagent-context parent)))
    (is (not (eq parent child)))
    (is (null (context-get child :ailh-orchestration-test/marker nil)))
    (context-set parent :ailh-orchestration-test/marker "parent")
    (is (null (context-get child :ailh-orchestration-test/marker nil)))
    (context-set child :ailh-orchestration-test/marker "child")
    (is (string= "parent"
                 (context-get parent :ailh-orchestration-test/marker nil)))
    (signals provider-registry-missing (context-provider-registry child))
    (install-provider-registry
     parent
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway parent)
    (let ((child-with-provider (make-isolated-subagent-context parent)))
      (is (not (eq (context-provider-registry parent)
                   (context-provider-registry child-with-provider))))
      (is (equal '(:echo)
                 (mapcar #'provider-id
                         (provider-registry-providers
                          (context-provider-registry child-with-provider))))))))

(test subagent-isolated-context-derives-scoped-model-gateway
  (let* ((provider (make-fake-provider :id :fake :responses (list "ok")))
         (parent (make-context)))
    (install-provider-registry
     parent
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway parent :name "parent-gateway")
    (let* ((parent-gateway (context-model-gateway parent))
           (child (make-isolated-subagent-context parent))
           (child-gateway (context-model-gateway child)))
      (is (not (eq parent child)))
      (is (not (eq parent-gateway child-gateway)))
      (is (eq child (ailh-llm:model-gateway-context child-gateway)))
      (is (not (eq (context-provider-registry parent)
                   (context-provider-registry child))))
      (is (eq (context-provider-registry child)
              (ailh-llm:model-gateway-provider-registry child-gateway)))))
  (let ((parent (make-context)))
    (install-provider-registry parent (make-provider-registry))
    (let ((child (make-isolated-subagent-context parent)))
      (signals model-gateway-missing (context-model-gateway child)))))

(test subagent-run-success-and-budgets
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :tool-calls
                        (list (list :id "c1"
                                    :name :echo
                                    :arguments (list :text "hi"))))
                  (list :content "done" :finish-reason :stop))))
         (parent (make-context))
         (definition (orchestration-test-echo-definition))
         (executor (orchestration-test-echo-executor))
         (registry (make-tool-registry :definitions (list definition)))
         (subagent (make-standalone-subagent :id :worker
                                  :provider-id :fake
                                  :model "test-model"
                                  :system-prompt "sys"
                                  :tool-registry registry
                                  :tool-executor executor
                                  :max-turns 4
                                  :max-tool-calls 3)))
    (install-provider-registry
     parent
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway parent)
    (let ((result (run-subagent parent subagent "do task")))
      (is (eq :worker (subagent-run-result-subagent-id result)))
      (is (string= "do task" (subagent-run-result-task result)))
      (is (eq :ok (subagent-run-result-status result)))
      (is (null (subagent-run-result-condition result)))
      (is (string= "done" (subagent-run-result-output result)))
      (is (eq :completed (subagent-run-result-stop-reason result)))
      (is (= 2 (subagent-run-result-turns result)))
      (is (= 1 (subagent-run-result-tool-call-count result)))
      (is (not (subagent-run-result-budget-exceeded-p result)))
      (is (typep (subagent-run-result-agent-run-result result) 'agent-run-result))
      (let ((context (subagent-run-result-context result)))
        (is (typep context 'context))
        (is (not (eq parent context)))
        (is (not (eq (context-provider-registry parent)
                     (context-provider-registry context)))))
      (is (typep (subagent-run-result-agent result) 'agent))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :tool-calls
                        (list (list :id "c1"
                                    :name :echo
                                    :arguments (list :text "first"))))
                  (list :tool-calls
                        (list (list :id "c2"
                                    :name :echo
                                    :arguments (list :text "second"))))
                  (list :content "finished" :finish-reason :stop))))
         (parent (make-context))
         (registry (make-tool-registry
                    :definitions (list (orchestration-test-echo-definition))))
         (subagent (make-standalone-subagent :id :budgeted
                                  :provider-id :fake
                                  :model "test-model"
                                  :tool-registry registry
                                  :tool-executor (orchestration-test-echo-executor)
                                  :max-tool-calls 1)))
    (install-provider-registry
     parent
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway parent)
    (let* ((result (run-subagent parent subagent "work"))
           (steps (agent-trace-steps
                   (agent-trace (subagent-run-result-agent result)))))
      (is (eq :ok (subagent-run-result-status result)))
      (is (string= "finished" (subagent-run-result-output result)))
      (is (= 3 (subagent-run-result-turns result)))
      (is (= 1 (subagent-run-result-tool-call-count result)))
      (is (subagent-run-result-budget-exceeded-p result))
      (is (= 5 (length steps)))
      (is (eq :ok (agent-step-status (second steps))))
      (let ((condition (agent-step-condition (fourth steps))))
        (is (eq :error (agent-step-status (fourth steps))))
        (is (typep condition 'subagent-budget-exceeded))
        (is (eq :tool-calls (subagent-budget-exceeded-kind condition)))
        (is (= 1 (subagent-budget-exceeded-limit condition)))
        (is (= 1 (subagent-budget-exceeded-used condition)))
        (is (eq :echo (subagent-budget-exceeded-tool-id condition)))))
    (is (eq :ok (subagent-run-result-status
                 (run-subagent parent subagent "again")))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :tool-calls
                        (list (list :id "c1"
                                    :name :echo
                                    :arguments (list :text "hi")))))))
         (parent (make-context))
         (registry (make-tool-registry
                    :definitions (list (orchestration-test-echo-definition))))
         (subagent (make-standalone-subagent :id :turn-budgeted
                                  :provider-id :fake
                                  :model "test-model"
                                  :tool-registry registry
                                  :tool-executor (orchestration-test-echo-executor)
                                  :max-turns 4
                                  :max-tool-calls 8)))
    (install-provider-registry
     parent
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway parent)
    (let* ((result (run-subagent parent subagent "loop" :max-turns 2))
           (steps (agent-trace-steps
                   (agent-trace (subagent-run-result-agent result)))))
      (is (eq :ok (subagent-run-result-status result)))
      (is (eq :max-turns (subagent-run-result-stop-reason result)))
      (is (= 2 (subagent-run-result-turns result)))
      (is (= 2 (subagent-run-result-tool-call-count result)))
      (is (subagent-run-result-budget-exceeded-p result))
      (is (= 4 (length steps)))))
  (let* ((provider (make-fake-provider
                    :id :fake
                    :responses (list (list :kind :authentication :message "bad key"))))
         (parent (make-context))
         (subagent (make-standalone-subagent :id :failing
                                  :provider-id :fake
                                  :model "test-model")))
    (install-provider-registry
     parent
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway parent)
    (let ((result (run-subagent parent subagent "fail")))
      (is (eq :error (subagent-run-result-status result)))
      (is (typep (subagent-run-result-condition result)
                 'provider-authentication-error))
      (is (null (subagent-run-result-output result)))
      (is (null (subagent-run-result-agent-run-result result)))
      (is (= 0 (subagent-run-result-tool-call-count result)))
      (is (null (subagent-run-result-stop-reason result))))
    (signals error (run-subagent nil subagent "task"))
    (signals error (run-subagent parent 42 "task"))
    (signals invalid-subagent-execution (run-subagent parent subagent 42))
    (signals invalid-subagent-execution
      (run-subagent parent subagent "task" :max-turns 0))
    (signals invalid-subagent-execution
      (run-subagent parent subagent "task" :max-tool-calls -1))
    (signals invalid-subagent-execution
      (run-subagent parent subagent "task" :context-factory 42))
    (let ((result (run-subagent parent subagent "task"
                                :context-factory (lambda (parent-context subagent)
                                                   (declare (ignore parent-context subagent))
                                                   42))))
      (is (eq :error (subagent-run-result-status result)))
      (is (typep (subagent-run-result-condition result)
                 'invalid-subagent-execution))
      (is (null (subagent-run-result-context result))))))

(test subagent-task-orchestration-isolates-contexts-and-budgets
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1"
                                               :name :echo
                                               :arguments (list :text "a"))))
                             (list :content "one" :finish-reason :stop)
                             (list :tool-calls
                                   (list (list :id "c2"
                                               :name :echo
                                               :arguments (list :text "b"))))
                             (list :content "two" :finish-reason :stop))))
         (parent (make-context))
         (registry (make-tool-registry
                    :definitions (list (orchestration-test-echo-definition))))
         (subagent (make-standalone-subagent :id :batch-worker
                                  :provider-id :fake
                                  :model "test-model"
                                  :tool-registry registry
                                  :tool-executor (orchestration-test-echo-executor)
                                  :max-turns 4
                                  :max-tool-calls 1)))
    (install-provider-registry
     parent
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway parent)
    (let* ((results (run-subagent-tasks parent subagent (list "first task" "second task")))
           (first (first results))
           (second (second results)))
      (is (= 2 (length results)))
      (is (equal '("one" "two")
                 (mapcar #'subagent-run-result-output results)))
      (is (equal '(:ok :ok)
                 (mapcar #'subagent-run-result-status results)))
      (is (equal '(1 1)
                 (mapcar #'subagent-run-result-tool-call-count results)))
      (is (equal '(nil nil)
                 (mapcar #'subagent-run-result-budget-exceeded-p results)))
      (let ((first-context (subagent-run-result-context first))
            (second-context (subagent-run-result-context second)))
        (is (not (eq parent first-context)))
        (is (not (eq parent second-context)))
        (is (not (eq first-context second-context)))
        (is (not (eq (context-provider-registry parent)
                     (context-provider-registry first-context))))
        (is (not (eq (context-provider-registry first-context)
                     (context-provider-registry second-context)))))))
  (signals invalid-subagent-execution
    (run-subagent-tasks (make-context)
                        (make-standalone-subagent :id :x :provider-id :fake :model "m")
                        "not-a-list"))
  (signals invalid-subagent-execution
    (run-subagent-tasks (make-context)
                        (make-standalone-subagent :id :x :provider-id :fake :model "m")
                        (list "ok" 42)))
  (is (null (run-subagent-tasks (make-context)
                                (make-standalone-subagent :id :x :provider-id :fake :model "m")
                                '()))))

(defclass orchestration-test-custom-tool-registry (tool-registry)
  ((scoped-count :initform 0
                 :accessor orchestration-test-tool-registry-scoped-count)
   (last-scoped :initform nil
                :accessor orchestration-test-tool-registry-last-scoped)))

(defmethod tool-registry-for-scope
    ((registry orchestration-test-custom-tool-registry) scope)
  (let ((result (make-instance 'orchestration-test-custom-tool-registry
                               :scope scope)))
    (dolist (definition
             (tool-registry-definitions registry :include-scoped-p nil))
      (tool-registry-register result definition))
    (incf (orchestration-test-tool-registry-scoped-count registry))
    (setf (orchestration-test-tool-registry-last-scoped registry) result)
    result))

(defclass orchestration-test-custom-provider-registry (provider-registry)
  ((scoped-count :initform 0
                 :accessor orchestration-test-provider-registry-scoped-count)
   (last-scoped :initform nil
                :accessor orchestration-test-provider-registry-last-scoped)))

(defmethod provider-registry-for-scope
    ((registry orchestration-test-custom-provider-registry) scope)
  (let ((result (make-instance 'orchestration-test-custom-provider-registry
                               :scope scope)))
    (dolist (provider (provider-registry-providers registry))
      (provider-registry-register result provider))
    (incf (orchestration-test-provider-registry-scoped-count registry))
    (setf (orchestration-test-provider-registry-last-scoped registry) result)
    result))

(defclass orchestration-test-mock-runtime ()
  ((run-calls :initform '()
              :accessor orchestration-test-mock-runtime-run-calls))
  (:documentation "Protocol-only runtime for subagent loop delegation tests."))

(defmethod agent-runtime-run ((runtime orchestration-test-mock-runtime)
                              &key max-turns hooks cancellation-token
                                (initial-turn 1))
  (declare (ignore hooks cancellation-token))
  (push (list :max-turns max-turns :initial-turn initial-turn)
        (orchestration-test-mock-runtime-run-calls runtime))
  :mock-protocol-result)

(defclass orchestration-test-mock-agent-loop (ailh-agent:agent-loop)
  ((build-calls :initform '()
                :accessor orchestration-test-mock-agent-loop-build-calls)
   (run-calls :initform '()
              :accessor orchestration-test-mock-agent-loop-run-calls)
   (last-runtime :initform nil
                 :accessor orchestration-test-mock-agent-loop-last-runtime)
   (last-scope-tool :initform nil
                    :accessor orchestration-test-mock-agent-loop-last-scope-tool)))

(defmethod ailh-agent:agent-loop-build-runtime
    ((loop orchestration-test-mock-agent-loop) &rest arguments)
  (push (copy-list arguments)
        (orchestration-test-mock-agent-loop-build-calls loop))
  (setf (orchestration-test-mock-agent-loop-last-scope-tool loop)
        (tool-registry-find (getf arguments :tool-registry) :scope-tool))
  (let ((runtime (make-instance 'orchestration-test-mock-runtime)))
    (setf (orchestration-test-mock-agent-loop-last-runtime loop) runtime)
    runtime))

(defmethod ailh-agent:agent-loop-run
    ((loop orchestration-test-mock-agent-loop) runtime
     &key max-turns hooks cancellation-token (initial-turn 1))
  (declare (ignore runtime hooks cancellation-token initial-turn))
  (push (list :max-turns max-turns)
        (orchestration-test-mock-agent-loop-run-calls loop))
  (make-instance 'agent-run-result
                 :stop-reason :completed
                 :turns 1
                 :final-message (make-assistant-message "mock loop output")
                 :last-response :mock-response))

(test subagent-run-uses-agent-loop-and-for-scope-registries
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses (list (list :content "unused" :finish-reason :stop))))
         (parent (make-context))
         (provider-registry
           (make-instance 'orchestration-test-custom-provider-registry))
         (surface (make-scope :name :subagent-surface))
         (local-tool (make-tool-definition :id :local-tool
                                           :description "Local tool."))
         (scope-tool (make-tool-definition :id :scope-tool
                                           :description "Scoped tool."))
         (tool-registry
           (make-instance 'orchestration-test-custom-tool-registry))
         (executor (orchestration-test-echo-executor))
         (loop (make-instance 'orchestration-test-mock-agent-loop))
         (subagent (make-standalone-subagent
                    :id :worker
                    :provider-id :fake
                    :model "test-model"
                    :scope surface
                    :tool-registry tool-registry
                    :tool-executor executor
                    :max-turns 3)))
    (provider-registry-register provider-registry provider)
    (install-provider-registry parent provider-registry)
    (install-default-model-gateway parent)
    (tool-registry-register tool-registry local-tool)
    (scope-register surface :tool :scope-tool scope-tool)
    (unwind-protect
         (let* ((result (run-subagent parent subagent "do task"
                                      :agent-loop loop))
                (build-args
                  (first (orchestration-test-mock-agent-loop-build-calls loop)))
                (run-scope (getf build-args :scope))
                (effective-registry (getf build-args :tool-registry))
                (child-registry
                  (context-provider-registry
                   (subagent-run-result-context result))))
           (is (eq :ok (subagent-run-result-status result)))
           (is (typep (subagent-run-result-agent result)
                      'orchestration-test-mock-runtime))
           (is (equal "mock loop output"
                      (subagent-run-result-output result)))
           (is (= 1 (length (orchestration-test-mock-agent-loop-run-calls loop))))
           (is (= 3 (getf (first (orchestration-test-mock-agent-loop-run-calls
                                  loop))
                          :max-turns)))
           (is (eq :fake (getf build-args :provider-id)))
           (is (string= "test-model" (getf build-args :model)))
           (is (eq surface (scope-parent run-scope)))
           (is (scope-isolated-p run-scope))
           (is (context-isolated-p (subagent-run-result-context result)))
           (is (= 1 (orchestration-test-tool-registry-scoped-count
                     tool-registry)))
           (is (typep effective-registry 'orchestration-test-custom-tool-registry))
           (is (eq run-scope (tool-registry-scope effective-registry)))
           (is (eq local-tool (tool-registry-find effective-registry :local-tool)))
           (is (eq scope-tool
                   (orchestration-test-mock-agent-loop-last-scope-tool loop)))
           (is (= 1 (orchestration-test-provider-registry-scoped-count
                     provider-registry)))
           (is (typep child-registry
                      'orchestration-test-custom-provider-registry))
           (is (not (eq parent child-registry)))
           (is (eq run-scope (provider-registry-scope child-registry)))
           (is (equal '(:fake)
                      (mapcar #'provider-id
                              (provider-registry-providers child-registry)))))
      (scope-dispose surface :signal-errors nil))))

(test subagent-run-tasks-forwards-custom-agent-loop
  (let* ((loop (make-instance 'orchestration-test-mock-agent-loop))
         (subagent (make-standalone-subagent
                    :id :batch
                    :provider-id :fake
                    :model "test-model")))
    (let ((results (run-subagent-tasks (make-context) subagent
                                       (list "first" "second")
                                       :agent-loop loop)))
      (is (= 2 (length results)))
      (is (equal '(:ok :ok)
                 (mapcar #'subagent-run-result-status results)))
      (is (equal '("mock loop output" "mock loop output")
                 (mapcar #'subagent-run-result-output results)))
      (is (= 2 (length (orchestration-test-mock-agent-loop-build-calls loop))))
      (is (= 2 (length (orchestration-test-mock-agent-loop-run-calls loop)))))
    (signals invalid-subagent-execution
      (run-subagent (make-context) subagent "task" :agent-loop 42))
    (signals invalid-subagent-execution
      (run-subagent (make-context) subagent "task" :agent-loop nil))))
