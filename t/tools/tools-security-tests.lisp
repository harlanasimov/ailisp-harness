(in-package #:ailh-tests)

(in-suite :ailh-tools-security)

(test tool-permission-validation-and-canonicalization
  (security-with-temp-root (root)
    (let* ((read-root (security-make-dir root "read-root/"))
           (write-root (security-make-dir root "write-root/"))
           (work-root (security-make-dir root "work/"))
           (plain-file (security-write-file (security-file root "plain.txt") "x"))
           (permission
             (make-tool-permission
              :tool-id :secure
              :filesystem-read-roots (list read-root)
              :filesystem-write-roots (list write-root)
              :process-executables (list "/bin/sh")
              :process-working-directories (list work-root)))
           (expected-read-root
             (uiop:ensure-directory-pathname (truename read-root))))
      (is (eq :secure (tool-permission-tool-id permission)))
      (is (equal (namestring expected-read-root)
                 (namestring (first (tool-permission-filesystem-read-roots permission)))))
      (is (= 1 (length (tool-permission-filesystem-write-roots permission))))
      (is (= 1 (length (tool-permission-process-executables permission))))
      (is (= 1 (length (tool-permission-process-working-directories permission))))
      (is (eq :low (tool-permission-risk-level permission)))
      (is (not (tool-permission-requires-approval-p permission)))
      (signals invalid-tool-permission (make-tool-permission :tool-id nil))
      (signals invalid-tool-permission (make-tool-permission :tool-id "secure"))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure :risk-level :extreme))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure :requires-approval-p :yes))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure :filesystem-read-roots "not-a-list"))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure
                              :filesystem-read-roots (list "relative/root/")))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure
                              :filesystem-read-roots (list (security-file root "missing/"))))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure
                              :filesystem-read-roots (list plain-file)))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure :process-executables 42))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure
                              :process-executables (list (security-file root "missing-bin"))))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure :process-executables (list read-root)))
      (signals invalid-tool-permission
        (make-tool-permission :tool-id :secure
                              :process-working-directories (list "relative/work/")))
      (let ((high (make-tool-permission :tool-id :high :risk-level :high))
            (medium (make-tool-permission :tool-id :medium :risk-level :medium))
            (explicit (make-tool-permission :tool-id :explicit :requires-approval-p t))
            (empty (make-tool-permission :tool-id :empty)))
        (is (tool-permission-requires-approval-p high))
        (is (not (tool-permission-requires-approval-p medium)))
        (is (tool-permission-requires-approval-p explicit))
        (is (not (tool-permission-requires-approval-p empty)))
        (is (null (tool-permission-filesystem-read-roots empty)))
        (is (null (tool-permission-process-executables empty)))))))

(test approval-hook-types-and-permission-registry
  (let ((allow (make-instance 'allow-all-approver))
        (deny (make-instance 'deny-all-approver))
        (p1 (make-tool-permission :tool-id :one))
        (p2 (make-tool-permission :tool-id :two)))
    (is (typep allow 'approval-hook))
    (is (typep deny 'approval-hook))
    (is (eq t (request-tool-approval allow nil)))
    (multiple-value-bind (approved reason) (request-tool-approval deny nil)
      (is (null approved))
      (is (string= "Denied by the deny-all approver." reason)))
    (let ((hook (make-function-approval-hook
                 (lambda (request)
                   (declare (ignore request))
                   (values t "approved")))))
      (is (typep hook 'function-approval-hook))
      (is (functionp (function-approval-hook-function hook)))
      (multiple-value-bind (approved reason) (request-tool-approval hook nil)
        (is (eq t approved))
        (is (string= "approved" reason))))
    (is (typep (make-function-approval-hook 'identity) 'function-approval-hook))
    (signals invalid-tool-approval-hook (make-function-approval-hook 42))
    (signals invalid-tool-approval-hook (make-function-approval-hook nil))
    (signals invalid-tool-approval-hook (make-standalone-tool-executor :approval-hook 42))
    (let ((executor (make-standalone-tool-executor :permissions (list p1 p2)
                                        :approval-hook allow)))
      (is (eq p1 (tool-executor-find-permission executor :one)))
      (is (eq p2 (tool-executor-find-permission executor :two)))
      (is (null (tool-executor-find-permission executor :missing)))
      (is (equal (list p1 p2) (tool-executor-permissions executor)))
      (is (eq allow (tool-executor-approval-hook executor)))
      (is (eq deny (tool-executor-set-approval-hook executor deny)))
      (is (eq deny (tool-executor-approval-hook executor)))
      (is (typep (tool-executor-set-approval-hook executor #'identity)
                 'function-approval-hook))
      (is (null (tool-executor-set-approval-hook executor nil)))
      (is (null (tool-executor-approval-hook executor)))
      (handler-case
          (progn
            (tool-executor-register-permission executor p1)
            (fail "Expected DUPLICATE-TOOL-PERMISSION to be signaled."))
        (duplicate-tool-permission (condition)
          (is (eq :one (duplicate-tool-permission-id condition)))))
      (is (tool-executor-remove-permission executor :one))
      (is (not (tool-executor-remove-permission executor :one)))
      (is (equal (list p2) (tool-executor-permissions executor)))
      (is (null (tool-executor-find-permission executor :one)))
      (let ((p3 (make-tool-permission :tool-id :three)))
        (is (eq p3 (tool-executor-register-permission executor p3)))
        (is (eq p3 (tool-executor-find-permission executor :three)))))
    (let* ((call (make-tool-call :id "c1" :name :one))
           (definition (make-tool-definition :id :one))
           (permission (make-tool-permission :tool-id :one))
           (request (make-approval-request :tool-call call
                                           :definition definition
                                           :permission permission
                                           :arguments (list :x 1)
                                           :execution-context nil)))
      (is (eq call (approval-request-tool-call request)))
      (is (eq definition (approval-request-definition request)))
      (is (eq permission (approval-request-permission request)))
      (is (equal (list :x 1) (approval-request-arguments request)))
      (is (null (approval-request-execution-context request)))
      (signals error (make-approval-request :tool-call nil
                                            :definition definition
                                            :permission permission))
      (signals error (make-approval-request :tool-call call
                                            :definition 42
                                            :permission permission))
      (signals error (make-approval-request :tool-call call
                                            :definition definition
                                            :permission nil)))))

(test execute-tool-call-enforces-permissions-and-approval
  (let* ((definition
           (make-tool-definition
            :id :secure-echo
            :description "Secure echo."
            :parameters (list (make-tool-parameter :name :text :type 'string :required-p t)
                              (make-tool-parameter :name :repeat :type 'integer :default 1))))
         (permission (make-tool-permission :tool-id :secure-echo :risk-level :high))
         (call (make-tool-call :id "c1" :name :secure-echo
                               :arguments (list :text "hi")))
         (captured nil)
         (captured-active nil))
    (let* ((seen nil)
           (executor
             (make-standalone-tool-executor
              :handlers
              (list :secure-echo
                    (lambda (arguments execution-context)
                      (setf seen (list arguments
                                       (tool-execution-context-permission execution-context)))
                      (getf arguments :text)))
              :permissions (list permission))))
      (let ((execution-context (make-tool-execution-context :definition definition)))
        (handler-case
            (progn
              (execute-tool-call executor call execution-context)
              (fail "Expected TOOL-APPROVAL-DENIED without an approval hook."))
          (tool-approval-denied (condition)
            (is (eq :secure-echo (tool-approval-denied-tool-id condition)))
            (is (search "no approval hook"
                        (string-downcase (tool-approval-denied-reason condition))))))
        (is (null seen))
        (is (null (tool-execution-context-permission execution-context)))
        (tool-executor-set-approval-hook executor (make-instance 'deny-all-approver))
        (handler-case
            (progn
              (execute-tool-call executor call execution-context)
              (fail "Expected TOOL-APPROVAL-DENIED from deny-all approver."))
          (tool-approval-denied (condition)
            (is (string= "Denied by the deny-all approver."
                         (tool-approval-denied-reason condition)))))
        (is (null seen))
        (is (null (tool-execution-context-permission execution-context)))
        (locally
          (tool-executor-set-approval-hook
           executor
           (lambda (request)
             (setf captured request
                   captured-active
                   (tool-execution-context-permission
                    (approval-request-execution-context request)))
             (values nil "needs review")))
          (handler-case
              (progn
                (execute-tool-call executor call execution-context)
                (fail "Expected TOOL-APPROVAL-DENIED from function approver."))
            (tool-approval-denied (condition)
              (is (string= "needs review"
                           (tool-approval-denied-reason condition)))))
          (is (typep captured 'approval-request))
          (is (eq call (approval-request-tool-call captured)))
          (is (eq definition (approval-request-definition captured)))
          (is (eq permission (approval-request-permission captured)))
          (is (equal '(:text "hi" :repeat 1)
                     (approval-request-arguments captured)))
          (is (eq execution-context
                  (approval-request-execution-context captured)))
          (is (eq permission captured-active))
          (is (null (tool-execution-context-permission execution-context))))
        (tool-executor-set-approval-hook
         executor
         (lambda (request)
           (setf captured-active
                 (tool-execution-context-permission
                  (approval-request-execution-context request)))
           t))
        (is (string= "hi" (execute-tool-call executor call execution-context)))
        (is (eq permission captured-active))
        (is (equal '(:text "hi" :repeat 1) (first seen)))
        (is (eq permission (second seen)))
        (is (null (tool-execution-context-permission execution-context)))))
    (let* ((low (make-tool-permission :tool-id :secure-echo :risk-level :low))
           (seen-permission nil)
           (hook-calls 0)
           (executor
             (make-standalone-tool-executor
              :handlers
              (list :secure-echo
                    (lambda (arguments execution-context)
                      (declare (ignore arguments))
                      (setf seen-permission
                            (tool-execution-context-permission execution-context))
                      "done"))
              :permissions (list low)
              :approval-hook (lambda (request)
                               (declare (ignore request))
                               (incf hook-calls)
                               nil)))
           (execution-context (make-tool-execution-context :definition definition)))
      (is (string= "done" (execute-tool-call executor call execution-context)))
      (is (eq low seen-permission))
      (is (= 0 hook-calls))))
  (let* ((definition
           (make-tool-definition
            :id :secure-echo
            :description "Secure echo."
            :parameters (list (make-tool-parameter :name :text :type 'string :required-p t))))
         (permission (make-tool-permission :tool-id :secure-echo :risk-level :high))
         (hook-calls 0)
         (handler-calls 0)
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :secure-echo
                  (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    (incf handler-calls)
                    "should not run"))
            :permissions (list permission)
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (incf hook-calls)
                             t)))
         (execution-context (make-tool-execution-context :definition definition))
         (bad-call (make-tool-call :id "bad" :name :secure-echo
                                   :arguments (list :text 42))))
    (signals invalid-tool-arguments
      (execute-tool-call executor bad-call execution-context))
    (is (= 0 hook-calls))
    (is (= 0 handler-calls))
    (is (null (tool-execution-context-permission execution-context))))
  (let* ((definition (make-tool-definition :id :boom :description "Fail."))
         (permission (make-tool-permission :tool-id :boom))
         (previous (make-tool-permission :tool-id :previous))
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :boom
                  (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    (error "boom")))
            :permissions (list permission)))
         (execution-context (make-tool-execution-context
                             :definition definition
                             :permission previous)))
    (signals error
      (execute-tool-call executor
                         (make-tool-call :id "b1" :name :boom)
                         execution-context))
    (is (eq previous (tool-execution-context-permission execution-context))))
  (signals error
    (make-tool-execution-context :permission 42)))

(test filesystem-boundary-enforces-roots-and-symlinks
  (security-with-temp-root (root)
    (let* ((read-root (security-make-dir root "read-root/"))
           (write-root (security-make-dir root "write-root/"))
           (outside (security-make-dir root "outside/"))
           (read-file (security-write-file (security-file read-root "note.txt") "hello"))
           (outside-file (security-write-file (security-file outside "secret.txt") "secret"))
           (existing-write (security-write-file (security-file write-root "existing.txt") "old"))
           (permission (make-tool-permission
                        :tool-id :fs
                        :filesystem-read-roots (list read-root)
                        :filesystem-write-roots (list write-root)))
           (context (make-tool-execution-context
                     :permission permission
                     :security-manager (default-security-manager))))
      (is (string= "hello" (read-tool-file context (namestring read-file))))
      (is (string= "hello" (read-tool-file context read-file)))
      (handler-case
          (progn
            (read-tool-file context (namestring outside-file))
            (fail "Expected TOOL-PERMISSION-DENIED for outside read."))
        (tool-permission-denied (condition)
          (is (eq :fs (tool-permission-denied-tool-id condition)))
          (is (eq :filesystem-read (tool-permission-denied-operation condition)))
          (is (string= (namestring outside-file)
                       (tool-permission-denied-target condition)))
          (is (search "outside"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (read-tool-file context "relative.txt")
            (fail "Expected TOOL-PERMISSION-DENIED for relative read."))
        (tool-permission-denied (condition)
          (is (eq :filesystem-read (tool-permission-denied-operation condition)))
          (is (search "absolute"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (let ((traversal (format nil "~A../outside/secret.txt"
                               (namestring read-root))))
        (handler-case
            (progn
              (read-tool-file context traversal)
              (fail "Expected TOOL-PERMISSION-DENIED for traversal read."))
          (tool-permission-denied (condition)
            (is (search "outside"
                        (string-downcase (tool-permission-denied-reason condition)))))))
      (let ((missing (security-file read-root "missing.txt")))
        (handler-case
            (progn
              (read-tool-file context missing)
              (fail "Expected TOOL-PERMISSION-DENIED for missing read."))
          (tool-permission-denied (condition)
            (is (search "does not exist"
                        (string-downcase (tool-permission-denied-reason condition)))))))
      (let ((nul-path (format nil "~A~C" (namestring read-file) #\Null)))
        (handler-case
            (progn
              (read-tool-file context nul-path)
              (fail "Expected TOOL-PERMISSION-DENIED for NUL path."))
          (tool-permission-denied (condition)
            (is (search "nul"
                        (string-downcase (tool-permission-denied-reason condition)))))))
      (handler-case
          (progn
            (read-tool-file context (namestring read-root))
            (fail "Expected TOOL-PERMISSION-DENIED for directory read."))
        (tool-permission-denied (condition)
          (is (search "regular file"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (read-tool-file (make-tool-execution-context
                                :security-manager (default-security-manager))
                             (namestring read-file))
            (fail "Expected TOOL-PERMISSION-DENIED without active permission."))
        (tool-permission-denied (condition)
          (is (null (tool-permission-denied-tool-id condition)))
          (is (search "no tool permission"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (let* ((new-file (security-file write-root "new.txt"))
             (canonical (write-tool-file context (namestring new-file) "data")))
        (is (string= "data" (security-read-file new-file)))
        (is (string= "new.txt" (file-namestring canonical))))
      (signals error
        (write-tool-file context existing-write "updated" :if-exists :error))
      (is (string= "old" (security-read-file existing-write)))
      (write-tool-file context existing-write "updated" :if-exists :supersede)
      (is (string= "updated" (security-read-file existing-write)))
      (write-tool-file context existing-write "!" :if-exists :append)
      (is (string= "updated!" (security-read-file existing-write)))
      (signals error (write-tool-file context existing-write 42))
      (signals error (write-tool-file context existing-write "x" :if-exists :bogus))
      (let ((outside-new (security-file outside "new.txt")))
        (handler-case
            (progn
              (write-tool-file context outside-new "bad")
              (fail "Expected TOOL-PERMISSION-DENIED for outside write."))
          (tool-permission-denied (condition)
            (is (eq :filesystem-write (tool-permission-denied-operation condition)))
            (is (search "outside"
                        (string-downcase (tool-permission-denied-reason condition))))))
        (is (not (probe-file outside-new))))
      (handler-case
          (progn
            (write-tool-file context (security-file read-root "no-write.txt") "bad")
            (fail "Expected TOOL-PERMISSION-DENIED for read-only root write."))
        (tool-permission-denied (condition)
          (is (eq :filesystem-write (tool-permission-denied-operation condition)))
          (is (search "outside"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (write-tool-file context "relative-write.txt" "bad")
            (fail "Expected TOOL-PERMISSION-DENIED for relative write."))
        (tool-permission-denied (condition)
          (is (eq :filesystem-write (tool-permission-denied-operation condition)))
          (is (search "absolute"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (let ((missing-parent (merge-pathnames "missing-parent/x.txt" write-root)))
        (handler-case
            (progn
              (write-tool-file context missing-parent "bad")
              (fail "Expected TOOL-PERMISSION-DENIED for missing parent."))
          (tool-permission-denied (condition)
            (is (search "parent"
                        (string-downcase (tool-permission-denied-reason condition)))))))
      (handler-case
          (progn
            (write-tool-file context (namestring write-root) "bad")
            (fail "Expected TOOL-PERMISSION-DENIED for directory write."))
        (tool-permission-denied (condition)
          (is (search "name a file"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (let ((read-link (security-file read-root "link-secret.txt"))
            (dir-link (security-file write-root "link-outside")))
        (security-make-symlink outside-file read-link)
        (security-make-symlink outside dir-link)
        (unwind-protect
             (progn
               (handler-case
                   (progn
                     (read-tool-file context read-link)
                     (fail "Expected TOOL-PERMISSION-DENIED for symlink read."))
                 (tool-permission-denied (condition)
                   (is (eq :filesystem-read
                           (tool-permission-denied-operation condition)))
                   (is (search "outside"
                               (string-downcase
                                (tool-permission-denied-reason condition))))))
               (let ((escape-target
                       (merge-pathnames "escaped.txt"
                                        (uiop:ensure-directory-pathname dir-link))))
                 (handler-case
                     (progn
                       (write-tool-file context escape-target "bad")
                       (fail "Expected TOOL-PERMISSION-DENIED for symlink write."))
                   (tool-permission-denied (condition)
                     (is (eq :filesystem-write
                             (tool-permission-denied-operation condition)))
                     (is (search "outside"
                                 (string-downcase
                                  (tool-permission-denied-reason condition))))))))
          (ignore-errors (delete-file read-link))
          (ignore-errors (delete-file dir-link)))))))

(test execute-tool-call-binds-permission-for-boundaries
  (security-with-temp-root (root)
    (let* ((read-root (security-make-dir root "read-root/"))
           (outside (security-make-dir root "outside/"))
           (read-file (security-write-file (security-file read-root "note.txt") "hello"))
           (outside-file (security-write-file (security-file outside "secret.txt") "secret"))
           (permission (make-tool-permission
                        :tool-id :reader
                        :filesystem-read-roots (list read-root)))
           (definition
             (make-tool-definition
              :id :reader
              :description "Read a file."
              :parameters (list (make-tool-parameter :name :path
                                                     :type 'string
                                                     :required-p t))))
           (executor
             (make-standalone-tool-executor
              :handlers
              (list :reader
                    (lambda (arguments execution-context)
                      (read-tool-file execution-context (getf arguments :path))))
              :permissions (list permission)))
           (execution-context (make-tool-execution-context :definition definition)))
      (is (string= "hello"
                   (execute-tool-call
                    executor
                    (make-tool-call :id "c1" :name :reader
                                    :arguments (list :path (namestring read-file)))
                    execution-context)))
      (is (null (tool-execution-context-permission execution-context)))
      (handler-case
          (progn
            (execute-tool-call
             executor
             (make-tool-call :id "c2" :name :reader
                             :arguments (list :path (namestring outside-file)))
             execution-context)
            (fail "Expected TOOL-PERMISSION-DENIED for outside read via executor."))
        (tool-permission-denied (condition)
          (is (eq :reader (tool-permission-denied-tool-id condition)))
          (is (eq :filesystem-read (tool-permission-denied-operation condition)))))
      (is (null (tool-execution-context-permission execution-context))))))

(test process-boundary-enforces-allowlists-and-clean-environment
  (security-with-temp-root (root)
    (let* ((work-root (security-make-dir root "work/"))
           (outside (security-make-dir root "outside/"))
           (not-allowed (security-write-file (security-file root "not-allowed") "#!/bin/sh\n"))
           (permission
             (make-tool-permission
              :tool-id :proc
              :process-executables (list "/bin/echo" "/bin/sh")
              :process-working-directories (list work-root)))
           (context (make-tool-execution-context
                     :permission permission
                     :security-manager (default-security-manager)))
           (echo-result (run-tool-process context "/bin/echo" (list "hello" "world")
                                          :directory work-root)))
      (is (typep echo-result 'tool-process-result))
      (is (= 0 (tool-process-result-exit-code echo-result)))
      (is (string= "hello world"
                   (security-trim-newlines (tool-process-result-stdout echo-result))))
      (is (string= "" (tool-process-result-stderr echo-result)))
      (let ((literal-result (run-tool-process context "/bin/echo" (list "$HOME")
                                              :directory work-root)))
        (is (string= "$HOME"
                     (security-trim-newlines (tool-process-result-stdout literal-result)))))
      (let ((failure-result
              (run-tool-process context "/bin/sh"
                                (list "-c" "echo out; echo err >&2; exit 3")
                                :directory work-root)))
        (is (= 3 (tool-process-result-exit-code failure-result)))
        (is (string= "out"
                     (security-trim-newlines (tool-process-result-stdout failure-result))))
        (is (string= "err"
                     (security-trim-newlines (tool-process-result-stderr failure-result)))))
      (let ((clean-env-result
              (run-tool-process context "/bin/sh"
                                (list "-c"
                                      "printf '%s|%s' \"${HOME-unset}\" \"$LANG\"")
                                :directory work-root)))
        (is (string= "unset|C" (tool-process-result-stdout clean-env-result))))
      (let ((custom-env-result
              (run-tool-process context "/bin/sh"
                                (list "-c" "printf '%s' \"$FOO\"")
                                :directory work-root
                                :environment (list (cons :foo "bar")))))
        (is (string= "bar" (tool-process-result-stdout custom-env-result))))
      (handler-case
          (progn
            (run-tool-process context not-allowed nil :directory work-root)
            (fail "Expected TOOL-PERMISSION-DENIED for non-allowlisted program."))
        (tool-permission-denied (condition)
          (is (eq :proc (tool-permission-denied-tool-id condition)))
          (is (eq :process (tool-permission-denied-operation condition)))
          (is (string= (namestring not-allowed)
                       (namestring (tool-permission-denied-target condition))))
          (is (search "allowlist"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "relative-program" nil :directory work-root)
            (fail "Expected TOOL-PERMISSION-DENIED for relative program."))
        (tool-permission-denied (condition)
          (is (search "absolute"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context (security-file work-root "missing-program")
                              nil :directory work-root)
            (fail "Expected TOOL-PERMISSION-DENIED for missing program."))
        (tool-permission-denied (condition)
          (is (search "does not exist"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context (namestring work-root) nil :directory work-root)
            (fail "Expected TOOL-PERMISSION-DENIED for directory program."))
        (tool-permission-denied (condition)
          (is (search "regular file"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (run-tool-process (make-tool-execution-context
                                 :security-manager (default-security-manager))
                               "/bin/echo" nil
                              :directory work-root)
            (fail "Expected TOOL-PERMISSION-DENIED without active permission."))
        (tool-permission-denied (condition)
          (is (null (tool-permission-denied-tool-id condition)))
          (is (eq :process (tool-permission-denied-operation condition)))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" nil :directory nil)
            (fail "Expected TOOL-PERMISSION-DENIED for missing working directory."))
        (tool-permission-denied (condition)
          (is (search "working directory"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" nil :directory "relative-work/")
            (fail "Expected TOOL-PERMISSION-DENIED for relative working directory."))
        (tool-permission-denied (condition)
          (is (search "absolute"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" nil
                              :directory (security-file work-root "missing-dir/"))
            (fail "Expected TOOL-PERMISSION-DENIED for missing working directory."))
        (tool-permission-denied (condition)
          (is (search "does not exist"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" nil :directory outside)
            (fail "Expected TOOL-PERMISSION-DENIED for outside working directory."))
        (tool-permission-denied (condition)
          (is (search "working directories"
                      (string-downcase (tool-permission-denied-reason condition))))))
      (let ((link-dir (security-file work-root "link-outside")))
        (security-make-symlink outside link-dir)
        (unwind-protect
             (handler-case
                 (progn
                   (run-tool-process context "/bin/echo" nil
                                     :directory (uiop:ensure-directory-pathname link-dir))
                   (fail "Expected TOOL-PERMISSION-DENIED for symlinked working directory."))
               (tool-permission-denied (condition)
                 (is (search "working directories"
                             (string-downcase
                              (tool-permission-denied-reason condition))))))
          (ignore-errors (delete-file link-dir))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" "not-a-list" :directory work-root)
            (fail "Expected TOOL-PROCESS-ERROR for non-list arguments."))
        (tool-process-error (condition)
          (is (eq :proc (tool-process-error-tool-id condition)))
          (is (search "arguments"
                      (string-downcase (tool-process-error-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" (list "ok" 42) :directory work-root)
            (fail "Expected TOOL-PROCESS-ERROR for non-string argument."))
        (tool-process-error (condition)
          (is (search "arguments"
                      (string-downcase (tool-process-error-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo"
                              (list (format nil "a~Cb" #\Null))
                              :directory work-root)
            (fail "Expected TOOL-PROCESS-ERROR for NUL argument."))
        (tool-process-error (condition)
          (is (search "arguments"
                      (string-downcase (tool-process-error-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" nil
                              :directory work-root
                              :environment "not-an-alist")
            (fail "Expected TOOL-PROCESS-ERROR for invalid environment."))
        (tool-process-error (condition)
          (is (search "environment"
                      (string-downcase (tool-process-error-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" nil
                              :directory work-root
                              :environment (list (list "FOO" "bar")))
            (fail "Expected TOOL-PROCESS-ERROR for non-keyword environment key."))
        (tool-process-error (condition)
          (is (search "environment"
                      (string-downcase (tool-process-error-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" nil
                              :directory work-root
                              :environment (list (cons :foo 42)))
            (fail "Expected TOOL-PROCESS-ERROR for non-string environment value."))
        (tool-process-error (condition)
          (is (search "environment"
                      (string-downcase (tool-process-error-reason condition))))))
      (handler-case
          (progn
            (run-tool-process context "/bin/echo" nil
                              :directory work-root
                              :environment (list (cons :foo (format nil "a~Cb" #\Null))))
            (fail "Expected TOOL-PROCESS-ERROR for NUL environment value."))
        (tool-process-error (condition)
          (is (search "environment"
                      (string-downcase (tool-process-error-reason condition))))))
      (let ((result (make-instance 'tool-process-result :exit-code 0)))
        (is (= 0 (tool-process-result-exit-code result)))
        (is (string= "" (tool-process-result-stdout result)))
        (is (string= "" (tool-process-result-stderr result)))))))

(test agent-records-permission-denied-tool-step
  (security-with-temp-root (root)
    (let* ((read-root (security-make-dir root "read-root/"))
           (read-file (security-write-file (security-file read-root "note.txt") "hello"))
           (permission (make-tool-permission
                        :tool-id :read-note
                        :filesystem-read-roots (list read-root)
                        :risk-level :high))
           (definition
             (make-tool-definition
              :id :read-note
              :description "Read a note."
              :parameters (list (make-tool-parameter :name :path
                                                     :type 'string
                                                     :required-p t))))
           (executor
             (make-standalone-tool-executor
              :handlers
              (list :read-note
                    (lambda (arguments execution-context)
                      (read-tool-file execution-context (getf arguments :path))))
              :permissions (list permission)))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "c1"
                                      :name :read-note
                                      :arguments (list :path (namestring read-file)))))
                    "recovered")))
           (context (security-provider-context provider))
           (conversation (make-conversation
                          :messages (list (make-user-message "read it"))))
           (agent (make-standalone-agent :context context
                              :provider-id :fake
                              :model "test-model"
                              :conversation conversation
                              :tool-registry (make-tool-registry :definitions (list definition))
                              :tool-executor executor))
           (result (run-agent agent)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (= 2 (agent-run-result-turns result)))
      (is (string= "recovered" (message-content (agent-run-result-final-message result))))
      (let* ((messages (conversation-messages conversation))
             (observation (third messages)))
        (is (eq :tool (message-role observation)))
        (is (search "Tool error:" (message-content observation)))
        (is (string= "c1" (message-tool-call-id observation))))
      (let ((tool-step (second (agent-trace-steps (agent-trace agent)))))
        (is (typep tool-step 'tool-step))
        (is (eq :error (agent-step-status tool-step)))
        (is (typep (agent-step-condition tool-step) 'tool-approval-denied))))))

(test agent-records-boundary-denial-tool-step
  (security-with-temp-root (root)
    (let* ((read-root (security-make-dir root "read-root/"))
           (outside (security-make-dir root "outside/"))
           (outside-file (security-write-file (security-file outside "secret.txt") "secret"))
           (permission (make-tool-permission
                        :tool-id :read-note
                        :filesystem-read-roots (list read-root)))
           (definition
             (make-tool-definition
              :id :read-note
              :description "Read a note."
              :parameters (list (make-tool-parameter :name :path
                                                     :type 'string
                                                     :required-p t))))
           (executor
             (make-standalone-tool-executor
              :handlers
              (list :read-note
                    (lambda (arguments execution-context)
                      (read-tool-file execution-context (getf arguments :path))))
              :permissions (list permission)))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "c1"
                                      :name :read-note
                                      :arguments (list :path (namestring outside-file)))))
                    "recovered")))
           (context (security-provider-context provider))
           (conversation (make-conversation
                          :messages (list (make-user-message "read it"))))
           (agent (make-standalone-agent :context context
                              :provider-id :fake
                              :model "test-model"
                              :conversation conversation
                              :tool-registry (make-tool-registry :definitions (list definition))
                              :tool-executor executor))
           (result (run-agent agent)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (string= "recovered" (message-content (agent-run-result-final-message result))))
      (let ((tool-step (second (agent-trace-steps (agent-trace agent)))))
        (is (eq :error (agent-step-status tool-step)))
        (is (typep (agent-step-condition tool-step) 'tool-permission-denied))
        (is (eq :read-note
                (tool-permission-denied-tool-id (agent-step-condition tool-step))))
        (is (eq :filesystem-read
                (tool-permission-denied-operation (agent-step-condition tool-step))))))))

(test tool-question-event-chain-intercepts-question-requests
  (let* ((registry (make-event-registry))
         (provider-calls 0)
         (permission (make-tool-permission :tool-id :question-chain))
         (handler
           (lambda (arguments execution-context)
             (declare (ignore arguments))
             (request-user-question
              (tool-execution-context-question-hook execution-context)
              (make-question-request
               :definition (tool-execution-context-definition execution-context)
               :permission permission
               :prompt "Question?"
               :execution-context execution-context))))
         (executor
           (make-standalone-tool-executor
            :event-registry registry
            :handlers (list :question-chain handler)
            :permissions (list permission)
            :question-hook
            (lambda (request)
              (declare (ignore request))
              (incf provider-calls)
              "provider-answer")))
         (definition (make-tool-definition
                      :id :question-chain
                      :description "Question chain test.")))
    (event-registry-register
     registry
     +tool-question-event-type+
     (lambda (context next)
       (is (typep (event-context-value context) 'question-request))
       (format nil "chained[~A]" (funcall next))))
    (is (string= "chained[provider-answer]"
                 (execute-tool-call
                  executor
                  (make-tool-call :id "question-1"
                                  :name :question-chain
                                  :arguments '())
                  (make-tool-execution-context :definition definition))))
    (is (= 1 provider-calls)))
  (let* ((registry (make-event-registry))
         (provider-calls 0)
         (permission (make-tool-permission :tool-id :question-short))
         (handler
           (lambda (arguments execution-context)
             (declare (ignore arguments))
             (request-user-question
              (tool-execution-context-question-hook execution-context)
              (make-question-request
               :permission permission
               :prompt "Question?"
               :execution-context execution-context))))
         (executor
           (make-standalone-tool-executor
            :event-registry registry
            :handlers (list :question-short handler)
            :permissions (list permission)
            :question-hook
            (lambda (request)
              (declare (ignore request))
              (incf provider-calls)
              "provider-answer")))
         (definition (make-tool-definition
                      :id :question-short
                      :description "Question short-circuit test.")))
    (event-registry-register
     registry
     +tool-question-event-type+
     (lambda (context next)
       (declare (ignore context next))
       "middleware-answer"))
    (is (string= "middleware-answer"
                 (execute-tool-call
                  executor
                  (make-tool-call :id "question-2"
                                  :name :question-short
                                  :arguments '())
                  (make-tool-execution-context :definition definition))))
    (is (= 0 provider-calls))))
