(in-package #:ailh-tests)

(defun m19-repo-root ()
  (asdf:system-source-directory "ailh"))

(defun m19-mock-script ()
  (namestring (merge-pathnames "t/support/mock-integration-server.lisp"
                               (m19-repo-root))))

(defun m19-sbcl-command ()
  (let* ((argv (first sb-ext:*posix-argv*))
         (probe (and argv (probe-file argv))))
    (if probe
        (namestring (truename probe))
        (error "SBCL executable not found in *POSIX-ARGV*."))))

(defun m19-environment (&key (mode "mcp") (behavior ""))
  (append (list (cons :lang "C")
                (cons :mock_mode mode)
                (cons :mock_behavior behavior)
                (cons :path "/usr/bin:/bin"))
          (let ((home (sb-ext:posix-getenv "HOME")))
            (when home (list (cons :home home))))
          (let ((sbcl-home (sb-ext:posix-getenv "SBCL_HOME")))
            (when sbcl-home (list (cons :sbcl_home sbcl-home))))))

(defun m19-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun m19-cli-run (arguments &key input profile)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (ailh-cli:run-cli
                 arguments
                 :input (or input (make-string-input-stream ""))
                 :output output
                 :error-output error-output
                 :profile profile)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun m19-write-profile (pathname plist)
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

(defun m19-mcp-config-plist (&key (id "mock") (behavior "") (timeout 5)
                                  (allow-tools '("echo" "add"))
                                  (deny-tools '("write"))
                                  (loading-policy :eager))
  (list :id id
        :transport :stdio
        :command (m19-sbcl-command)
        :arguments (list "--script" (m19-mock-script))
        :environment (m19-environment :mode "mcp" :behavior behavior)
        :working-directory (namestring (m19-repo-root))
        :timeout timeout
        :allow-tools allow-tools
        :deny-tools deny-tools
        :tool-loading-policy loading-policy))

(defun m19-lsp-config-plist (&key (id "mocklsp") workspace (behavior "") (timeout 5))
  (list :id id
        :command (m19-sbcl-command)
        :arguments (list "--script" (m19-mock-script))
        :environment (m19-environment :mode "lsp" :behavior behavior)
        :working-directory (namestring (m19-repo-root))
        :workspace-roots (list (namestring workspace))
        :timeout timeout))

(defun m19-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    context))

(defun m19-tool-call-response (calls)
  (list :content "" :tool-calls calls))
