(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.cli)

(defmacro cli-with-temp-dir ((path) &body body)
  (let ((base (gensym "BASE"))
        (raw (gensym "RAW")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "lisp-harness-cli-~D-~D/"
                           (get-universal-time) (random 1000000))
                   (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,raw)
       (unwind-protect
            (let ((,path (uiop:ensure-directory-pathname (truename ,raw))))
              ,@body)
         (when (probe-file ,raw)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,raw))
            :validate t :if-does-not-exist :ignore))))))

(defun cli-run (arguments &key input profile)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (lisp-harness.cli:run-cli
                 arguments
                 :input (or input (make-string-input-stream ""))
                 :output output
                 :error-output error-output
                 :profile profile)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun cli-write-profile (pathname plist)
  (with-open-file (stream pathname :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*package* (find-package '#:keyword)))
        (prin1 plist stream)
        (terpri stream))))
  pathname)

(test cli-help-version-usage-and-profile-validation
  (multiple-value-bind (code output error)
      (cli-run '("help"))
    (is (zerop code))
    (is (search "Usage:" output))
    (is (string= "" error)))
  (multiple-value-bind (code output)
      (cli-run '("version"))
    (is (zerop code))
    (is (search "lisp-harness" output))
    (is (search "control protocol v1" output)))
  (multiple-value-bind (code output error)
      (cli-run '("unknown-command"))
    (declare (ignore output))
    (is (= lisp-harness.cli:+exit-usage+ code))
    (is (search "Unknown command" error)))
  (multiple-value-bind (code output error)
      (cli-run '("--wat" "help"))
    (declare (ignore output))
    (is (= lisp-harness.cli:+exit-usage+ code))
    (is (search "Unknown CLI option" error)))
  (multiple-value-bind (code output error)
      (cli-run '("--profile" "/definitely/missing/profile.sexp" "snapshot"))
    (declare (ignore output))
    (is (= lisp-harness.cli:+exit-config+ code))
    (is (plusp (length error))))
  (cli-with-temp-dir (directory)
    (let ((profile (merge-pathnames "bad-profile.sexp" directory)))
      (cli-write-profile profile '(:id "bad" :unknown-key 1))
      (multiple-value-bind (code output error)
          (cli-run (list "--profile" (namestring profile) "snapshot"))
        (declare (ignore output))
        (is (= lisp-harness.cli:+exit-config+ code))
        (is (search "Unknown profile key" error))))))

(test cli-profile-sessions-config-schema-diagnostics-and-serve
  (cli-with-temp-dir (directory)
    (let* ((session-dir (merge-pathnames "sessions/" directory))
           (plugin-dir (merge-pathnames "plugins/" (uiop:getcwd)))
           (profile (merge-pathnames "profile.sexp" directory))
           (profile-args (list "--profile" (namestring profile))))
      (cli-write-profile
       profile
       (list :id "smoke"
             :session-directory (namestring session-dir)
             :plugin-directory (namestring plugin-dir)
             :start-plugins t
             :max-turns 4))
      (multiple-value-bind (code output error)
          (cli-run (append '( "sessions" "create" "s1"
                              "--metadata" "owner=team")
                           profile-args))
        (is (zerop code) "create failed: ~A" error)
        (is (search "s1" output))
        (is (search "team" output)))
      (multiple-value-bind (code output)
          (cli-run (append '("sessions" "list") profile-args))
        (is (zerop code))
        (is (search "s1" output)))
      (multiple-value-bind (code output)
          (cli-run (append '("sessions" "query" "--metadata" "owner=team")
                           profile-args))
        (is (zerop code))
        (is (search "s1" output)))
      (multiple-value-bind (code output)
          (cli-run (append '("sessions" "query" "--metadata" "owner=other")
                           profile-args))
        (is (zerop code))
        (is (string= "" output)))
      (multiple-value-bind (code output error)
          (cli-run (append '("sessions" "resume" "s1") profile-args))
        (is (zerop code) "resume failed: ~A" error)
        (is (search "RESUMED-P" output)))
      (multiple-value-bind (code output error)
          (cli-run (append '("config" "dump") profile-args))
        (is (zerop code) "config failed: ~A" error)
        (is (search "KERNEL-ID" output)))
      (multiple-value-bind (code output error)
          (cli-run (append '("schema" "dump") profile-args))
        (is (zerop code) "schema failed: ~A" error)
        (is (plusp (length output))))
      (multiple-value-bind (code output error)
          (cli-run (append '("diagnostics") profile-args))
        (is (zerop code) "diagnostics failed: ~A" error)
        (is (search "ISSUES" output)))
      (let* ((ping-line
               (lisp-harness.control:encode-control-message
                (lisp-harness.control:make-control-request
                 :ping :token "serve-token" :id "serve-1")))
             (input (make-string-input-stream (format nil "~A~%" ping-line))))
        (multiple-value-bind (code output error)
            (cli-run (append '("serve" "--auth-token" "serve-token") profile-args)
                     :input input)
          (is (zerop code) "serve failed: ~A" error)
          (let ((response
                  (lisp-harness.control:decode-control-message
                   (string-trim '(#\Newline #\Return) output))))
            (is (eq t (getf response :ok)))
            (is (eq t (getf (getf response :result) :pong))))))
      (multiple-value-bind (code output error)
          (cli-run (append '("serve") profile-args))
        (declare (ignore output))
        (is (= lisp-harness.cli:+exit-usage+ code))
        (is (search "serve requires" error)))
      (multiple-value-bind (code output error)
          (cli-run (append '("sessions" "delete" "s1") profile-args))
        (is (zerop code) "delete failed: ~A" error)
        (is (search "DELETED-P" output)))
      (multiple-value-bind (code output error)
          (cli-run (append '("sessions" "resume" "s1") profile-args))
        (declare (ignore output))
        (is (= lisp-harness.cli:+exit-not-found+ code))
        (is (plusp (length error)))))))

(test cli-run-and-chat-headless-modes
  (let* ((provider (make-fake-provider
                    :id :fake
                    :responses '("answer one" "answer two")))
         (context (let ((context (make-context)))
                    (install-provider-registry
                     context
                     (make-provider-registry :providers (list provider)))
                    context))
         (backend (make-memory-session-backend))
         (profile (lisp-harness.cli:make-headless-profile
                   :id "test"
                   :context context
                   :session-backend backend
                   :provider-id :fake
                   :model "test-model"
                   :max-turns 4)))
    (multiple-value-bind (code output error)
        (cli-run '("run" "hello" "harness") :profile profile)
      (is (zerop code) "run failed: ~A" error)
      (is (string= "answer one" (string-trim '(#\Newline) output))))
    (let* ((input (make-string-input-stream (format nil "hi~%:quit~%")))
           (code 0)
           (output nil)
           (error nil))
      (multiple-value-setq (code output error)
        (cli-run '("chat") :profile profile :input input))
      (is (zerop code) "chat failed: ~A" error)
      (is (string= "answer two" (string-trim '(#\Newline) output))))
    (is (= 2 (length (session-backend-ids backend))))
    (let ((ids (session-backend-ids backend)))
      (is (every (lambda (id) (search "cli-" id)) ids)))))
