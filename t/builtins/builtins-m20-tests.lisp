(in-package #:ailh-tests)

(in-suite :ailh-builtins-m20)

#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-posix))

(defvar *m20-call-counter* 0)

(defun m20-next-call-id ()
  (format nil "m20-call-~D" (incf *m20-call-counter*)))

(defun m20-write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun m20-read-file (path)
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (with-output-to-string (output)
      (loop for character = (read-char stream nil nil)
            while character
            do (write-char character output)))))

(defun m20-context-with-provider (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    context))

(defun m20-call (runtime context tool-id arguments
                 &key observer cancellation-token timeout)
  (let* ((registry (runtime-tool-registry runtime))
         (executor (runtime-tool-executor runtime))
         (definition (tool-registry-find registry tool-id)))
    (unless definition
      (error "Tool ~S is not registered in runtime." tool-id))
    (execute-tool-call
     executor
     (make-tool-call :id (m20-next-call-id)
                     :name tool-id
                     :arguments arguments)
     (make-tool-execution-context
      :context context
      :definition definition
      :observer observer
      :cancellation-token cancellation-token
      :timeout timeout))))

(defun m20-make-runtime (context workspace
                         &key (additional-roots '())
                           (sandbox-mode :workspace-write)
                           (approval-policy :ask)
                           (allow-network-p t)
                           web
                           spill-context
                           (approval-hook (make-instance 'allow-all-approver))
                           web-transport
                           web-search-function
                           mcp-servers
                           (start-managers nil))
  (let* ((profile
           (append
            (list :id "m20"
                  :workspace-root (namestring workspace)
                  :workspace-directory (namestring workspace)
                  :additional-roots (mapcar (lambda (root)
                                              (namestring root))
                                            additional-roots)
                  :sandbox-mode sandbox-mode
                  :approval-policy approval-policy
                  :allow-network-p allow-network-p
                  :mcp-servers mcp-servers)
            (when web (list :web web))
            (when spill-context (list :context spill-context))))
         (config (runtime-config-from-profile-plist
                  profile :base-directory workspace :id "m20")))
    (make-runtime :context context
                  :config config
                  :start-managers start-managers
                  :approval-hook approval-hook
                  :web-transport web-transport
                  :web-search-function web-search-function)))

(defun m20-event-types (events)
  (mapcar (lambda (event) (getf event :event)) events))

;;; M20.1 Filesystem tools: containment, symlinks, bounded output, edits

(test m20-filesystem-tools-containment-symlinks-and-edit
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (outside (merge-pathnames "outside/" directory))
           (additional (merge-pathnames "additional/" directory))
           (context (make-context))
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist outside)
      (ensure-directories-exist additional)
      (m20-write-file (merge-pathnames "hello.txt" workspace)
                      (format nil "alpha~%beta~%gamma~%delta~%"))
      (m20-write-file (merge-pathnames "sub/b.txt" workspace)
                      (format nil "Alpha beta~%second ALPHA~%"))
      (m20-write-file (merge-pathnames "sub/deep/c.lisp" workspace)
                      (format nil "(defun c () :ok)~%"))
      (m20-write-file (merge-pathnames ".hidden.txt" workspace)
                      (format nil "hidden~%"))
      (m20-write-file (merge-pathnames "secret.txt" outside)
                      (format nil "outside-secret~%"))
      (m20-write-file (merge-pathnames "allowed.txt" additional)
                      (format nil "additional-allowed~%"))
      #+sbcl
      (progn
        (sb-posix:symlink (namestring (merge-pathnames "secret.txt" outside))
                          (namestring (merge-pathnames "escape.txt" workspace)))
        (sb-posix:symlink (namestring outside)
                          (namestring (merge-pathnames "linkdir" workspace))))
      (unwind-protect
           (let* ((runtime (setf runtime
                                 (m20-make-runtime context workspace
                                                   :additional-roots (list additional))))
                  (registry (runtime-tool-registry runtime))
                  (executor (runtime-tool-executor runtime))
                  (ids (tool-registry-ids registry)))
             (dolist (tool-id '(:read :write :edit :apply_patch :glob :grep
                                :read_image :bash :web_fetch :web_search
                                :ask_user_question :read_artifact))
               (is (member tool-id ids))
               (is (not (null (tool-executor-find executor tool-id))))
               (is (not (null (tool-executor-find-permission executor tool-id)))))
             (let ((read-perm (tool-executor-find-permission executor :read))
                   (write-perm (tool-executor-find-permission executor :write))
                   (bash-perm (tool-executor-find-permission executor :bash)))
               (is (eq :low (tool-permission-risk-level read-perm)))
               (is (not (tool-permission-requires-approval-p read-perm)))
               (is (eq :medium (tool-permission-risk-level write-perm)))
               (is (eq :high (tool-permission-risk-level bash-perm)))
               (is (tool-permission-requires-approval-p bash-perm)))
             ;; Read, slicing, and byte bounds.
             (is (string= (format nil "alpha~%beta~%gamma~%delta~%")
                          (m20-call runtime context :read '(:path "hello.txt"))))
             (is (search (format nil "beta~%gamma")
                         (m20-call runtime context :read
                                   '(:path "hello.txt" :start-line 2 :max-lines 2))))
             (let ((bounded (m20-call runtime context :read
                                      (list :path "hello.txt" :max-bytes 5))))
               (is (search "[read truncated" bounded))
               (is (<= (length bounded) 120)))
             ;; Write with nested directory creation, then edit and apply_patch.
             (is (search "Wrote"
                         (m20-call runtime context :write
                                   (list :path "nested/dir/new.txt"
                                         :content (format nil "one two three~%")))))
             (is (string= (format nil "one two three~%")
                          (m20-read-file (merge-pathnames "nested/dir/new.txt"
                                                          workspace))))
             (is (search "Replaced 1"
                         (m20-call runtime context :edit
                                   '(:path "nested/dir/new.txt"
                                     :old-text "two"
                                     :new-text "TWO"))))
             (is (string= (format nil "one TWO three~%")
                          (m20-read-file (merge-pathnames "nested/dir/new.txt"
                                                          workspace))))
             (is (search "Applied 2 edits"
                         (m20-call runtime context :apply_patch
                                   (list :path "nested/dir/new.txt"
                                         :edits (list (list :old-text "one"
                                                            :new-text "1")
                                                      (list :old-text "three"
                                                            :new-text "3"))))))
             (is (string= (format nil "1 TWO 3~%")
                          (m20-read-file (merge-pathnames "nested/dir/new.txt"
                                                          workspace))))
             ;; Ambiguous edit fails and leaves the file unchanged.
             (signals error
               (m20-call runtime context :edit
                         '(:path "hello.txt" :old-text "a" :new-text "A")))
             (is (string= (format nil "alpha~%beta~%gamma~%delta~%")
                          (m20-read-file (merge-pathnames "hello.txt" workspace))))
             ;; Containment and symlink escape denials.
             (signals tool-permission-denied
               (m20-call runtime context :read
                         (list :path (namestring (merge-pathnames "secret.txt" outside)))))
             (signals tool-permission-denied
               (m20-call runtime context :read '(:path "escape.txt")))
             (signals tool-permission-denied
               (m20-call runtime context :write
                         (list :path (namestring (merge-pathnames "new.txt" outside))
                               :content "x")))
             (signals tool-permission-denied
               (m20-call runtime context :write
                         '(:path "linkdir/new.txt" :content "x")))
             (signals tool-permission-denied
               (m20-call runtime context :write
                         '(:path "escape.txt" :content "x")))
             (is (string= (format nil "additional-allowed~%")
                          (m20-call runtime context :read
                                    (list :path (namestring
                                                 (merge-pathnames "allowed.txt"
                                                                  additional))))))
             (signals tool-permission-denied
               (m20-call runtime context :write
                         (list :path (namestring (merge-pathnames "new.txt"
                                                                  additional))
                               :content "x")))
             ;; Glob and grep stay inside the workspace and skip symlinks.
             (let ((globbed (m20-call runtime context :glob '(:pattern "**/*.txt"))))
               (is (search "hello.txt" globbed))
               (is (search "sub/b.txt" globbed))
               (is (search ".hidden.txt" globbed))
               (is (not (search "secret.txt" globbed)))
               (is (not (search "escape.txt" globbed))))
             (let ((literal (m20-call runtime context :grep
                                      '(:pattern "alpha" :ignore-case t
                                        :include "*.txt"))))
               (is (search "sub/b.txt:1:" literal))
               (is (search "sub/b.txt:2:" literal))
               (is (not (search "secret.txt" literal))))
             (let ((regex (m20-call runtime context :grep
                                    '(:pattern "^second [A-Z]+$" :fixed-strings nil))))
               (is (search "sub/b.txt:2:" regex))))
        (when runtime (runtime-close runtime))))))

(test m20-filesystem-spill-and-artifact-retrieval
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (artifact-dir (merge-pathnames "artifacts/" directory))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :content ""
                          :tool-calls
                          (list (make-tool-call
                                 :id "read-large"
                                 :name :read
                                 :arguments '(:path "large.txt"))))
                    "read complete")))
           (context (m20-context-with-provider provider))
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist artifact-dir)
      (m20-write-file (merge-pathnames "large.txt" workspace)
                      (concatenate 'string
                                   "LARGE-PREFIX-"
                                   (make-string 500 :initial-element #\x)))
      (unwind-protect
           (let* ((runtime (setf runtime
                                 (m20-make-runtime
                                  context workspace
                                  :spill-context
                                  (list :spill-max-inline-bytes 200
                                        :spill-preview-bytes 32
                                        :spill-enabled t
                                        :artifact-directory
                                        (namestring artifact-dir)))))
                  (log (make-session-log))
                  (agent nil)
                  (result nil))
               (session-log-append
                log
                (make-message-event :message (make-user-message "Read large file")
                                    :delivery :normal))
               (setf agent (runtime-create-agent
                            runtime
                            :context context
                            :provider-id :fake
                            :model "test-model"
                            :event-log log
                            :max-turns 3)
                     result (run-agent agent :max-turns 3))
               (let* ((tool-result
                        (find-if (lambda (event)
                                   (typep event 'tool-result-event))
                                 (session-log-events log)))
                      (artifact-event
                        (find-if (lambda (event)
                                   (typep event 'artifact-event))
                                 (session-log-events log))))
                 (is (eq :completed (agent-run-result-stop-reason result)))
                 (is (not (null tool-result)))
                 (is (search "Oversized content spilled to artifact"
                             (tool-result-event-observation tool-result)))
                 (is (not (null artifact-event)))
                 (let* ((locator (artifact-event-locator artifact-event))
                        (retrieved (m20-call runtime context :read_artifact
                                             (list :locator locator :max-bytes 200))))
                   (is (search "LARGE-PREFIX-" retrieved))
                   (is (search "[artifact truncated" retrieved))
                   (is (not (null (probe-file
                                   (merge-pathnames
                                    (format nil "~A.content"
                                            (artifact-event-artifact-id artifact-event))
                                    artifact-dir))))))))
        (when runtime (runtime-close runtime))))))

;;; M20.2 Shell tool: policy, timeout, cancellation, output bounds, metrics

(test m20-shell-tool-policy-timeout-cancel-output-and-metrics
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (outside (merge-pathnames "outside/" directory))
           (subdir (merge-pathnames "sub/" workspace))
           (context (make-context))
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist outside)
      (ensure-directories-exist subdir)
      (unwind-protect
           (let* ((runtime (setf runtime
                                 (m20-make-runtime context workspace)))
                  (executor (runtime-tool-executor runtime))
                  (events '()))
             ;; Basic execution, clean environment, and working directory containment.
             (let ((output
                     (m20-call runtime context :bash
                               '(:command "pwd; echo \"$LANG|${HOME:-unset}\""
                                 :working-directory "sub")
                               :observer (lambda (event)
                                           (push event events)))))
               (is (search "sub" output))
               (is (search "C|unset" output)))
             (is (member :permission (m20-event-types events)))
             (is (member :sandbox (m20-event-types events)))
             (is (member :side-effect-intent (m20-event-types events)))
             (let ((output (m20-call runtime context :bash
                                     '(:command "printf \"%s|%s\" \"$FOO\" \"${LANG:-unset}\""
                                       :environment (:FOO "bar")))))
               (is (search "bar|unset" output)))
             (signals tool-permission-denied
               (m20-call runtime context :bash
                         '(:command "pwd" :working-directory "../outside")))
             ;; Approval defaults and :never policy fail closed.
             (tool-executor-set-approval-policy executor :never)
             (signals tool-approval-denied
               (m20-call runtime context :bash '(:command "echo no")))
             (tool-executor-set-approval-policy executor :ask)
             ;; Output bounds.
             (let ((output (m20-call runtime context :bash
                                     '(:command "awk 'BEGIN { for (i=0; i<500; i++) printf \"x\" }'"
                                       :max-output-bytes 64))))
               (is (search "[stdout truncated]" output))
               (is (search (make-string 64 :initial-element #\x) output))
               (is (not (search (make-string 65 :initial-element #\x) output))))
             ;; Timeout and cooperative cancellation.
             (signals tool-timeout-error
               (m20-call runtime context :bash
                         '(:command "sleep 2" :timeout 0.1)))
             (let ((start (get-internal-real-time)))
               (signals tool-execution-cancelled
                 (m20-call runtime context :bash
                           '(:command "sleep 5")
                           :cancellation-token
                           (lambda ()
                             (> (/ (float (- (get-internal-real-time) start))
                                   internal-time-units-per-second)
                                0.2))))
               (is (< (/ (float (- (get-internal-real-time) start))
                         internal-time-units-per-second)
                      2.0)))
             (let ((metrics (tool-executor-metrics executor)))
               (is (>= (getf metrics :executions) 6))
               (is (>= (getf metrics :successes) 3))
               (is (>= (getf metrics :denials) 2))
               (is (>= (getf metrics :timeouts) 1))
               (is (>= (getf metrics :cancellations) 1))))
        (when runtime (runtime-close runtime))))))

;;; M20.3 Web tools: configuration, domain policy, redirects, bounds, search

(test m20-web-config-profile-schema-and-sanitization
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (config nil))
      (ensure-directories-exist workspace)
      (setf config (runtime-config-from-profile-plist
                    (list :id "webcfg"
                          :workspace-root (namestring workspace)
                          :allow-network-p t
                          :web (list :enabled t
                                     :allowed-domains '("Example.TEST" ".other.test")
                                     :denied-domains '("bad.test")
                                     :max-redirects 2
                                     :max-bytes 1024
                                     :max-pdf-pages 7
                                     :timeout 5
                                     :search-backend :tavily
                                     :search-endpoint "https://api.example.test/search"
                                     :search-api-key-env "M20_SEARCH_KEY"
                                     :allow-private-network-p nil))
                    :base-directory directory))
      (let* ((web (runtime-config-web config))
             (effective (runtime-config-effective-plist config))
             (printed (with-standard-io-syntax
                        (let ((*print-readably* t)
                              (*package* (find-package '#:keyword)))
                          (prin1-to-string effective)))))
        (is (web-config-enabled-p web))
        (is (equal '("example.test" "other.test")
                   (web-config-allowed-domains web)))
        (is (equal '("bad.test") (web-config-denied-domains web)))
        (is (= 2 (web-config-max-redirects web)))
        (is (= 1024 (web-config-max-bytes web)))
        (is (= 7 (web-config-max-pdf-pages web)))
        (is (= 5 (web-config-timeout web)))
        (is (eq :tavily (web-config-search-backend web)))
        (is (string= "https://api.example.test/search"
                     (web-config-search-endpoint web)))
        (is (string= "M20_SEARCH_KEY" (web-config-search-api-key-env web)))
        (is (not (web-config-allow-private-network-p web)))
        (is (search ":SEARCH-API-KEY-ENV" printed))
        (is (search "M20_SEARCH_KEY" printed))
        (is (search ":WEB" printed))
        (is (not (null (getf (runtime-config-schema) :web)))))
      (let ((bad-profile (lambda (web)
                           (runtime-config-from-profile-plist
                            (list :workspace-root (namestring workspace)
                                  :web web)
                            :base-directory directory))))
        (signals invalid-runtime-config (funcall bad-profile '(:unknown 1)))
        (signals invalid-runtime-config
          (funcall bad-profile '(:max-redirects 99)))
        (signals invalid-runtime-config
          (funcall bad-profile '(:allowed-domains ("bad/domain"))))
        (signals invalid-runtime-config
          (funcall bad-profile '(:search-backend :tavily)))
        (signals invalid-runtime-config
          (funcall bad-profile '(:search-api-key-env "NOT VALID"))))
      (flet ((web-profile (web allow-network-p)
               (runtime-config-from-profile-plist
                (list :workspace-root (namestring workspace)
                      :allow-network-p allow-network-p
                      :web web)
                :base-directory directory)))
        (is (eq :none (web-config-search-backend
                       (runtime-config-web
                        (web-profile '(:enabled t :search-backend :none) t)))))
        (is (not (web-config-enabled-p
                  (runtime-config-web
                   (web-profile '(:enabled nil) nil)))))
        (handler-case
            (progn
              (web-profile '(:enabled t) t)
              (is nil "Expected missing search backend to fail."))
          (invalid-runtime-config (condition)
            (is (search "SEARCH-BACKEND"
                        (ailh-runtime:runtime-error-reason condition)))))
        (handler-case
            (progn
              (web-profile '(:enabled t :search-backend :none) nil)
              (is nil "Expected disabled network to fail."))
          (invalid-runtime-config (condition)
            (is (search "ALLOW-NETWORK-P"
                        (ailh-runtime:runtime-error-reason condition)))))
        (handler-case
            (progn
              (web-profile '(:enabled t
                             :search-backend :tavily
                             :search-endpoint "https://api.example.test/search"
                             :search-api-key-env "M20_SEARCH_KEY")
                           nil)
              (is nil "Expected tavily backend without network to fail."))
          (invalid-runtime-config (condition)
            (is (search "ALLOW-NETWORK-P"
                        (ailh-runtime:runtime-error-reason condition)))))
        (handler-case
            (progn
              (web-profile '(:enabled t) nil)
              (is nil "Expected missing network and backend to fail."))
          (invalid-runtime-config (condition)
            (let ((reason (ailh-runtime:runtime-error-reason condition)))
              (is (search "ALLOW-NETWORK-P" reason))
              (is (search "SEARCH-BACKEND" reason)))))
        (signals builtin-tool-error
          (make-web-config :search-backend :brave
                           :search-endpoint "https://api.brave.test/search"))
        (is (eq :brave
                (web-config-search-backend
                 (make-web-config :search-backend :brave
                                  :search-endpoint "https://api.brave.test/search"
                                  :search-api-key-env "M20_BRAVE_KEY"))))))))

(test m20-web-fetch-search-policy-redirects-and-bounds
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (requests '())
           (transport
             (make-function-web-transport
              (lambda (request)
                (push (web-request-url request) requests)
                (let ((url (web-request-url request)))
                  (cond
                    ((search "/redirect-bad" url)
                     (list :status 302
                           :headers '(("Location" . "https://bad.test/x"))
                           :body "" :url url))
                    ((search "/redirect-long" url)
                     (list :status 302
                           :headers '(("Location" . "https://example.test/redirect-long-2"))
                           :body "" :url url))
                    ((search "/redirect" url)
                     (list :status 302
                           :headers '(("Location" . "https://other.test/final"))
                           :body "" :url url))
                    ((search "other.test" url)
                     (list :status 200 :headers '(("Content-Type" . "text/plain"))
                           :body "other-body" :url url))
                    ((search "/big" url)
                     (list :status 200 :headers '(("Content-Type" . "text/plain"))
                           :body (make-string 200 :initial-element #\a)
                           :url url))
                    ((search "example.test" url)
                     (list :status 200 :headers '(("Content-Type" . "text/plain"))
                           :body "small-body" :url url))
                    (t (list :status 404 :body "missing" :url url)))))))
           (search-calls '())
           (web-config '(:enabled t
                          :search-backend :none
                          :allowed-domains ("example.test" "other.test")
                          :denied-domains ("bad.test")
                          :max-redirects 1
                          :max-bytes 64
                          :timeout 2))
           (runtime nil)
           (runtime-no-network nil)
           (runtime-disabled nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (progn
             (setf runtime
                   (m20-make-runtime
                    (make-context) workspace
                    :web web-config
                    :allow-network-p t
                    :web-transport transport
                    :web-search-function
                    (lambda (query limit)
                      (push (list query limit) search-calls)
                      (list (list :title "First title"
                                  :url "https://example.test/1"
                                  :snippet "first snippet"
                                  :published-date "2026-12-01"
                                  :score 0.88)
                            (list :title "Second title"
                                  :url "https://example.test/2"
                                  :snippet "second snippet")))))
             (let ((ok (m20-call runtime (runtime-context runtime) :web_fetch
                                 '(:url "https://example.test/ok"))))
               (is (search "UNTRUSTED EXTERNAL WEB CONTENT" ok))
               (is (search "extractor: raw" ok))
               (is (search "small-body" ok))
               (is (search "[END UNTRUSTED" ok)))
             (let ((big (m20-call runtime (runtime-context runtime) :web_fetch
                                  '(:url "https://example.test/big"))))
               (is (search "[web content truncated]" big))
               (is (search (make-string 64 :initial-element #\a) big))
               (is (not (search (make-string 65 :initial-element #\a) big))))
             (let ((redirected (m20-call runtime (runtime-context runtime)
                                         :web_fetch
                                         '(:url "https://example.test/redirect"))))
               (is (search "other-body" redirected))
               (is (search "https://other.test/final" redirected)))
             (signals builtin-tool-error
               (m20-call runtime (runtime-context runtime) :web_fetch
                         '(:url "https://example.test/redirect-long")))
             (signals tool-permission-denied
               (m20-call runtime (runtime-context runtime) :web_fetch
                         '(:url "https://example.test/redirect-bad")))
             (signals tool-permission-denied
               (m20-call runtime (runtime-context runtime) :web_fetch
                         '(:url "https://bad.test/nope")))
             (signals tool-permission-denied
               (m20-call runtime (runtime-context runtime) :web_fetch
                         '(:url "https://notallowed.test/nope")))
             (signals tool-permission-denied
               (m20-call runtime (runtime-context runtime) :web_fetch
                         '(:url "http://127.0.0.1/nope")))
             (let ((search-result
                     (m20-call runtime (runtime-context runtime) :web_search
                               '(:query "AAPL" :limit 1))))
               (is (search "UNTRUSTED EXTERNAL SEARCH RESULTS" search-result))
               (is (search "First title" search-result))
               (is (search "published_date: 2026-12-01" search-result))
               (is (search "score: 0.88" search-result))
               (is (not (search "Second title" search-result)))
               (is (equal '(("AAPL" 1)) (reverse search-calls))))
             ;; Sandbox network denial (runtime allow-network-p NIL).
             (setf runtime-no-network
                   (make-runtime
                    :context (make-context)
                    :config (make-runtime-config
                             :id "m20-no-network"
                             :workspace-root (namestring workspace)
                             :workspace-directory (namestring workspace)
                             :allow-network-p nil
                             :web web-config)
                    :start-managers nil
                    :approval-hook (make-instance 'allow-all-approver)
                    :web-transport transport))
             (signals sandbox-denied
               (m20-call runtime-no-network (runtime-context runtime-no-network)
                         :web_fetch '(:url "https://example.test/ok")))
             ;; Disabled web tools.
             (setf runtime-disabled
                   (m20-make-runtime
                    (make-context) workspace
                    :web '(:enabled nil)
                    :allow-network-p t
                    :web-transport transport))
             (signals tool-permission-denied
               (m20-call runtime-disabled (runtime-context runtime-disabled)
                         :web_fetch '(:url "https://example.test/ok")))
             ;; No search backend configured.
             (let ((plain-runtime
                     (m20-make-runtime (make-context) workspace
                                       :web '(:enabled t
                                              :search-backend :none
                                              :allowed-domains ("example.test"))
                                       :allow-network-p t
                                       :web-transport transport)))
               (unwind-protect
                    (handler-case
                        (progn
                          (m20-call plain-runtime (runtime-context plain-runtime)
                                    :web_search '(:query "AAPL"))
                          (is nil "Expected unconfigured search to fail."))
                      (builtin-tool-error (condition)
                        (let ((reason (builtin-tool-error-reason condition)))
                          (is (search ":SEARCH-BACKEND" reason))
                          (is (search ":MCP-SERVERS" reason)))))
                 (runtime-close plain-runtime))))
        (when runtime (runtime-close runtime))
        (when runtime-no-network (runtime-close runtime-no-network))
        (when runtime-disabled (runtime-close runtime-disabled))))))

(defun m20-web-artifact-locator (text)
  (let* ((marker "artifact: ")
         (start (search marker text)))
    (when start
      (let* ((begin (+ start (length marker)))
             (end (position #\Newline text :start begin)))
        (string-trim '(#\Space #\Tab #\Return)
                     (subseq text begin (or end (length text))))))))

(defparameter *m20-compressed-pdf-base64*
  (concatenate 'string
               "JVBERi0xLjQKMSAwIG9iago8PCAvVHlwZSAvQ2F0YWxvZyAvUGFnZXMgMiAwIFIgPj4KZW5kb2JqCjIgMCBvYmoK"
               "PDwgL1R5cGUgL1BhZ2VzIC9LaWRzIFszIDAgUl0gL0NvdW50IDEgPj4KZW5kb2JqCjMgMCBvYmoKPDwgL1R5cGUg"
               "L1BhZ2UgL1BhcmVudCAyIDAgUiAvTWVkaWFCb3ggWzAgMCA2MTIgNzkyXSAvUmVzb3VyY2VzIDw8IC9Gb250IDw8"
               "IC9GMSA0IDAgUiA+PiA+PiAvQ29udGVudHMgNSAwIFIgPj4KZW5kb2JqCjQgMCBvYmoKPDwgL1R5cGUgL0ZvbnQg"
               "L1N1YnR5cGUgL1R5cGUxIC9CYXNlRm9udCAvSGVsdmV0aWNhID4+CmVuZG9iago1IDAgb2JqCjw8IC9MZW5ndGgg"
               "ODUgL0ZpbHRlciAvRmxhdGVEZWNvZGUgPj4Kc3RyZWFtCniccwpR0HczVDA0UghJUzA3AiIDhZAUBQ3n/NyCotTi"
               "4tQUhaDUgvyiEiBVlppXmqpgYqSpEJKl4BrC5RSioBGcmpyfl6KQjFCek5mXClUBAN++HC4KZW5kc3RyZWFtCmVu"
               "ZG9iagp4cmVmCjAgNgowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMDkgMDAwMDAgbiAKMDAwMDAwMDA1OCAw"
               "MDAwMCBuIAowMDAwMDAwMTE1IDAwMDAwIG4gCjAwMDAwMDAyNDEgMDAwMDAgbiAKMDAwMDAwMDMxMSAwMDAwMCBu"
               "IAp0cmFpbGVyCjw8IC9TaXplIDYgL1Jvb3QgMSAwIFIgPj4Kc3RhcnR4cmVmCjQ2NwolJUVPRgo=")
  "Compressed sample PDF used to exercise the optional pdftotext fallback.")

(defun m20-compressed-pdf-bytes ()
  (base64-decode-string *m20-compressed-pdf-base64*))

(defparameter *m20-compressed-two-page-pdf-base64*
  (concatenate 'string
               "JVBERi0xLjQKMSAwIG9iago8PCAvVHlwZSAvQ2F0YWxvZyAvUGFnZXMgMiAwIFIgPj4KZW5kb2JqCjIgMCBvYmoK"
               "PDwgL1R5cGUgL1BhZ2VzIC9LaWRzIFszIDAgUiA0IDAgUl0gL0NvdW50IDIgPj4KZW5kb2JqCjMgMCBvYmoK"
               "PDwgL1R5cGUgL1BhZ2UgL1BhcmVudCAyIDAgUiAvTWVkaWFCb3ggWzAgMCA2MTIgNzkyXSAvUmVzb3VyY2Vz"
               "IDw8IC9Gb250IDw8IC9GMSA1IDAgUiA+PiA+PiAvQ29udGVudHMgNiAwIFIgPj4KZW5kb2JqCjQgMCBvYmoK"
               "PDwgL1R5cGUgL1BhZ2UgL1BhcmVudCAyIDAgUiAvTWVkaWFCb3ggWzAgMCA2MTIgNzkyXSAvUmVzb3VyY2Vz"
               "IDw8IC9Gb250IDw8IC9GMSA1IDAgUiA+PiA+PiAvQ29udGVudHMgNyAwIFIgPj4KZW5kb2JqCjUgMCBvYmoK"
               "PDwgL1R5cGUgL0ZvbnQgL1N1YnR5cGUgL1R5cGUxIC9CYXNlRm9udCAvSGVsdmV0aWNhID4+CmVuZG9iago2"
               "IDAgb2JqCjw8IC9MZW5ndGggNjQgL0ZpbHRlciAvRmxhdGVEZWNvZGUgPj4Kc3RyZWFtCniccwpR0HczVDA0"
               "UghJUzA3AiIDhZAUBQ3n/NyCotTi4tQUBbfMouIShYDE9FQFx5yCjERNhZAsBdcQAMdqELwKZW5kc3RyZWFt"
               "CmVuZG9iago3IDAgb2JqCjw8IC9MZW5ndGggNjQgL0ZpbHRlciAvRmxhdGVEZWNvZGUgPj4Kc3RyZWFtCnic"
               "cwpR0HczVDA0UghJUzA3AiIDhZAUBQ3n/NyCotTi4tQUheDU5Py8FIWAxPRUBafUkkRNhZAsBdcQAMavEK"
               "YKZW5kc3RyZWFtCmVuZG9iagp4cmVmCjAgOAowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMDkgMDAw"
               "MDAgbiAKMDAwMDAwMDA1OCAwMDAwMCBuIAowMDAwMDAwMTIxIDAwMDAwIG4gCjAwMDAwMDAyNDcgMDAw"
               "MDAgbiAKMDAwMDAwMDM3MyAwMDAwMCBuIAowMDAwMDAwNDQzIDAwMDAwIG4gCjAwMDAwMDA1NzggMDAw"
               "MDAgbiAKdHJhaWxlcgo8PCAvU2l6ZSA4IC9Sb290IDEgMCBSID4+CnN0YXJ0eHJlZgo3MTMKJSVFT0YK")
  "Two-page compressed sample PDF for pdftotext page-range tests.")

(defun m20-compressed-two-page-pdf-bytes ()
  (base64-decode-string *m20-compressed-two-page-pdf-base64*))

(defun m20-multipage-pdf-bytes ()
  (let* ((page-texts '("Page one alpha content"
                       "Page two beta content"
                       "Page three gamma content"
                       "Page four delta content"))
         (pdf (with-output-to-string (output)
                (write-string "%PDF-1.4" output)
                (terpri output)
                (write-string "<< /Title (Multipage Sample Report) >>" output)
                (terpri output)
                (write-string "<< /Type /Pages /Count 4 >>" output)
                (terpri output)
                (dolist (page-text page-texts)
                  (let ((stream (format nil "BT /F1 12 Tf 72 720 Td (~A) Tj ET" page-text)))
                    (write-string "<< /Length 100 >>" output)
                    (terpri output)
                    (write-string "stream" output)
                    (terpri output)
                    (write-string stream output)
                    (terpri output)
                    (write-string "endstream" output)
                    (terpri output)))
                (write-string "%%EOF" output))))
    (map '(vector (unsigned-byte 8)) #'char-code pdf)))

(defun m20-pdftotext-available-p ()
  (flet ((present-p (path)
           (and (stringp path)
                (plusp (length path))
                (probe-file path))))
    (or (present-p (uiop:getenv "AILISP_HARNESS_PDFTOTEXT"))
        (loop for directory in (uiop:split-string (or (uiop:getenv "PATH") "")
                                                   :separator '(#\:))
              for candidate = (and (plusp (length directory))
                                   (merge-pathnames
                                    "pdftotext"
                                    (uiop:ensure-directory-pathname directory)))
              when (and candidate (present-p (namestring candidate)))
                return candidate)
        (some #'present-p '("/opt/homebrew/bin/pdftotext"
                            "/usr/local/bin/pdftotext"
                            "/usr/bin/pdftotext")))))

(defun m20-sample-pdf-bytes ()
  (let* ((stream (format nil "BT /F1 12 Tf 72 720 Td (Sample PDF Report line one) Tj ET~%BT (Second line) Tj ET"))
         (pdf (concatenate 'string
                           "%PDF-1.4" (string #\Newline)
                           "<< /Title (Sample PDF Report) >>" (string #\Newline)
                           "<< /Length 100 >>" (string #\Newline)
                           "stream" (string #\Newline)
                           stream
                           (string #\Newline)
                           "endstream" (string #\Newline)
                           "%%EOF")))
    (map '(vector (unsigned-byte 8)) #'char-code pdf)))

(test m20-web-fetch-extracts-html-pdf-and-preserves-artifacts
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (html (concatenate 'string
                              "<html><head><title>Research Page &amp; Co</title>"
                              "<meta property=\"article:published_time\" content=\"2026-12-01T10:00:00Z\">"
                              "<script>window.bad = 1 < 2;</script>"
                              "<style>.hidden { display: none; }</style></head>"
                              "<body><nav>NAVIGATION SHOULD BE DROPPED</nav>"
                              "<article><h1>Quarterly Update</h1>"
                              "<p>Revenue grew with <strong>strong demand</strong> and "
                              "<a href=\"https://example.test/report\">details</a> &amp; notes.</p>"
                              "<p>This second paragraph is long enough for article extraction to keep it.</p>"
                              "<ul><li>First point</li><li>Second point</li></ul>"
                              "<pre><code>(+ 1 2)</code></pre></article>"
                              "<footer>FOOTER SHOULD BE DROPPED</footer></body></html>"))
           (pdf-bytes (m20-sample-pdf-bytes))
           (multipage-pdf-bytes (m20-multipage-pdf-bytes))
           (invalid-pdf-bytes (map '(vector (unsigned-byte 8)) #'char-code "not a pdf"))
           (transport
             (make-function-web-transport
              (lambda (request)
                (let ((url (web-request-url request)))
                  (cond
                    ((search "/html" url)
                     (list :status 200
                           :headers '(("Content-Type" . "text/html; charset=utf-8"))
                           :body html :url url))
                    ((search "/pdf" url)
                     (list :status 200
                           :headers '(("Content-Type" . "application/pdf"))
                           :body-bytes pdf-bytes :url url))
                    ((search "/compressed-pdf" url)
                     (list :status 200
                           :headers '(("Content-Type" . "application/pdf"))
                           :body-bytes (m20-compressed-pdf-bytes) :url url))
                    ((search "/compressed-pages-pdf" url)
                     (list :status 200
                           :headers '(("Content-Type" . "application/pdf"))
                           :body-bytes (m20-compressed-two-page-pdf-bytes) :url url))
                    ((search "/multipage-pdf" url)
                     (list :status 200
                           :headers '(("Content-Type" . "application/pdf"))
                           :body-bytes multipage-pdf-bytes :url url))
                    ((search "/bad-pdf" url)
                     (list :status 200
                           :headers '(("Content-Type" . "application/pdf"))
                           :body-bytes invalid-pdf-bytes :url url))
                    ((search "/binary" url)
                     (list :status 200
                           :headers '(("Content-Type" . "application/octet-stream"))
                           :body-bytes invalid-pdf-bytes :url url))
                    (t (list :status 404 :body "missing" :url url)))))))
           (runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (progn
             (setf runtime
                   (m20-make-runtime
                    (make-context) workspace
                    :web '(:enabled t
                           :search-backend :none
                           :allowed-domains ("example.test")
                           :max-bytes 65536
                           :max-pdf-pages 3
                           :timeout 2)
                    :allow-network-p t
                    :web-transport transport))
             (let* ((html-output
                      (m20-call runtime (runtime-context runtime) :web_fetch
                                '(:url "https://example.test/html")))
                    (locator (m20-web-artifact-locator html-output))
                    (stored (content-store-get (runtime-content-store runtime) locator))
                    (read-back (m20-call runtime (runtime-context runtime)
                                         :read_artifact
                                         (list :locator locator :max-bytes 8192))))
               (is (search "title: Research Page & Co" html-output))
               (is (search "published_at: 2026-12-01T10:00:00Z" html-output))
               (is (search "content-format: markdown" html-output))
               (is (search "extractor: builtin-html" html-output))
               (is (search "# Quarterly Update" html-output))
               (is (search "**strong demand**" html-output))
               (is (search "[details](https://example.test/report)" html-output))
               (is (search "& notes." html-output))
               (is (search "First point" html-output))
               (is (search "(+ 1 2)" html-output))
               (is (not (search "NAVIGATION SHOULD BE DROPPED" html-output)))
               (is (not (search "FOOTER SHOULD BE DROPPED" html-output)))
               (is (not (search "window.bad" html-output)))
               (is (not (search ".hidden" html-output)))
               (is (search "[END UNTRUSTED EXTERNAL WEB CONTENT]" html-output))
               (is (search "<article>" stored))
               (is (search "NAVIGATION SHOULD BE DROPPED" stored))
               (is (search "<article>" read-back)))
             (let* ((pdf-output
                      (m20-call runtime (runtime-context runtime) :web_fetch
                                '(:url "https://example.test/pdf")))
                    (locator (m20-web-artifact-locator pdf-output))
                    (stored (content-store-get (runtime-content-store runtime) locator)))
               (is (search "title: Sample PDF Report" pdf-output))
               (is (search "content-format: pdf-text" pdf-output))
               (is (search "extractor: builtin" pdf-output))
               (is (search "pages: 1" pdf-output))
               (is (search "total-pages: 1" pdf-output))
               (is (search "unread-pages: 0" pdf-output))
               (is (search "[page 1]" pdf-output))
               (is (search "Sample PDF Report line one" pdf-output))
               (is (search "Second line" pdf-output))
               (is (search "artifact-encoding: base64" pdf-output))
               (is (equalp pdf-bytes (base64-decode-string stored))))
             (let* ((bad-output
                      (m20-call runtime (runtime-context runtime) :web_fetch
                                '(:url "https://example.test/bad-pdf")))
                    (locator (m20-web-artifact-locator bad-output))
                    (stored (content-store-get (runtime-content-store runtime) locator)))
               (is (search "content-format: pdf-text" bad-output))
               (is (search "note: " bad-output))
               (is (search "[END UNTRUSTED EXTERNAL WEB CONTENT]" bad-output))
               (is (equalp invalid-pdf-bytes (base64-decode-string stored))))
             (let ((output
                     (m20-call runtime (runtime-context runtime) :web_fetch
                               '(:url "https://example.test/multipage-pdf"))))
               (is (search "extractor: builtin" output))
               (is (search "pages: 1-3" output))
               (is (search "pages-truncated: true" output))
               (is (search "total-pages: 4" output))
               (is (search "unread-pages: 1" output))
               (is (search "Page one alpha content" output))
               (is (search "Page three gamma content" output))
               (is (not (search "Page four delta content" output)))
               (is (search "[page 1]" output))
               (is (search "[page 3]" output))
               (is (search "PDF page limit 3 reached (document has 4 pages, 1 unread)" output)))
             (let ((output
                     (m20-call runtime (runtime-context runtime) :web_fetch
                               '(:url "https://example.test/multipage-pdf"
                                 :pdf-pages "2,4"))))
               (is (search "extractor: builtin" output))
               (is (search "pages: 2,4" output))
               (is (search "total-pages: 4" output))
               (is (search "unread-pages: 2" output))
               (is (not (search "pages-truncated: true" output)))
               (is (search "[page 2]" output))
               (is (search "Page two beta content" output))
               (is (search "[page 4]" output))
               (is (search "Page four delta content" output))
               (is (not (search "Page one alpha content" output)))
               (is (not (search "Page three gamma content" output))))
             (let ((output
                     (m20-call runtime (runtime-context runtime) :web_fetch
                               '(:url "https://example.test/multipage-pdf"
                                 :pdf-pages "1,4,9"))))
               (is (search "pages: 1,4" output))
               (is (search "missing-pages: 9" output))
               (is (search "total-pages: 4" output))
               (is (search "unread-pages: 2" output))
               (is (search "Requested PDF pages not found: 9" output))
               (is (search "Page one alpha content" output))
               (is (search "Page four delta content" output))
               (is (not (search "Page two beta content" output))))
             (signals builtin-tool-error
               (m20-call runtime (runtime-context runtime) :web_fetch
                         '(:url "https://example.test/multipage-pdf"
                           :pdf-pages "1-4")))
             (signals builtin-tool-error
               (m20-call runtime (runtime-context runtime) :web_fetch
                         '(:url "https://example.test/multipage-pdf"
                           :pdf-pages "3-1")))
             (signals builtin-tool-error
               (m20-call runtime (runtime-context runtime) :web_fetch
                         '(:url "https://example.test/multipage-pdf"
                           :max-pdf-pages 0)))
             (let ((output
                     (m20-call runtime (runtime-context runtime) :web_fetch
                               '(:url "https://example.test/multipage-pdf"
                                 :max-pdf-pages 1))))
               (is (search "pages: 1" output))
               (is (search "pages-truncated: true" output))
               (is (search "total-pages: 4" output))
               (is (search "unread-pages: 3" output))
               (is (search "Page one alpha content" output))
               (is (not (search "Page two beta content" output))))
             (when (m20-pdftotext-available-p)
               (let* ((output
                        (m20-call runtime (runtime-context runtime) :web_fetch
                                  '(:url "https://example.test/compressed-pdf")))
                      (locator (m20-web-artifact-locator output))
                      (stored (content-store-get (runtime-content-store runtime)
                                                 locator)))
                 (is (search "content-format: pdf-text" output))
                 (is (search "extractor: pdftotext" output))
                 (is (search "total-pages: 1" output))
                 (is (search "unread-pages: 0" output))
                 (is (search "Compressed Report Revenue 42" output))
                 (is (search "Second compressed line" output))
                 (is (equalp (m20-compressed-pdf-bytes)
                             (base64-decode-string stored))))
               (let ((output
                       (m20-call runtime (runtime-context runtime) :web_fetch
                                 '(:url "https://example.test/compressed-pages-pdf"
                                   :pdf-pages "2"))))
                 (is (search "extractor: pdftotext" output))
                 (is (search "pages: 2" output))
                 (is (search "total-pages: 2" output))
                 (is (search "unread-pages: 1" output))
                 (is (search "[page 2]" output))
                 (is (search "Compressed Second Page Beta" output))
                 (is (not (search "Compressed First Page Alpha" output)))))
             (let* ((binary-output
                      (m20-call runtime (runtime-context runtime) :web_fetch
                                '(:url "https://example.test/binary")))
                    (locator (m20-web-artifact-locator binary-output))
                    (stored (content-store-get (runtime-content-store runtime) locator)))
               (is (search "content-format: binary" binary-output))
               (is (search "extractor: none" binary-output))
               (is (search "no text extraction" binary-output))
               (is (equalp invalid-pdf-bytes (base64-decode-string stored)))))
        (when runtime (runtime-close runtime))))))

(test m20-web-search-tavily-brave-filters-and-metadata
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (requests '())
           (transport
             (make-function-web-transport
              (lambda (request)
                (push (list :method (web-request-method request)
                            :url (web-request-url request)
                            :headers (web-request-headers request)
                            :body (web-request-body request))
                      requests)
                (let ((url (web-request-url request)))
                  (cond
                    ((search "api.example.test" url)
                     (list :status 200
                           :headers '(("Content-Type" . "application/json"))
                           :body "{\"results\":[{\"title\":\"Tavily news\",\"url\":\"https://news.example.test/a\",\"content\":\"Tavily snippet\",\"published_date\":\"2026-12-20T08:30:00Z\",\"score\":0.93}]}"
                           :url url))
                    ((search "api.brave.test" url)
                     (list :status 200
                           :headers '(("Content-Type" . "application/json"))
                           :body "{\"web\":{\"results\":[{\"title\":\"Brave news\",\"url\":\"https://brave.example.test/b\",\"description\":\"Brave snippet\",\"page_age\":\"2026-12-19T10:00:00Z\",\"score\":0.71}]}}"
                           :url url))
                    (t (list :status 404 :body "missing" :url url)))))))
           (adapter (make-fake-runtime-adapter
                     :environment (list (cons "M20_TAVILY_KEY" "tavily-secret")
                                        (cons "M20_BRAVE_KEY" "brave-secret"))))
           (tavily-runtime nil)
           (brave-runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (ailh-platform:with-runtime-adapter (adapter)
             (setf tavily-runtime
                   (m20-make-runtime
                    (make-context) workspace
                    :allow-network-p t
                    :web '(:enabled t
                           :search-backend :tavily
                           :search-endpoint "https://api.example.test/search"
                           :search-api-key-env "M20_TAVILY_KEY")
                    :web-transport transport))
             (setf brave-runtime
                   (m20-make-runtime
                    (make-context) workspace
                    :allow-network-p t
                    :web '(:enabled t
                           :search-backend :brave
                           :search-endpoint "https://api.brave.test/search"
                           :search-api-key-env "M20_BRAVE_KEY")
                    :web-transport transport))
             (let ((result
                     (m20-call tavily-runtime (runtime-context tavily-runtime)
                               :web_search
                               '(:query "GOOGL latest earnings"
                                 :limit 3
                                 :topic :news
                                 :time-range :week
                                 :days 7
                                 :start-date "2026-12-01"
                                 :end-date "2026-12-24"
                                 :include-domains ("reuters.com" ".sec.gov")
                                 :exclude-domains ("spam.example")))))
               (is (search "UNTRUSTED EXTERNAL SEARCH RESULTS" result))
               (is (search "Tavily news" result))
               (is (search "published_date: 2026-12-20T08:30:00Z" result))
               (is (search "score: 0.93" result)))
             (let* ((request (find "api.example.test" requests
                                   :key (lambda (entry) (getf entry :url))
                                   :test #'search))
                    (decoded (json-decode (getf request :body))))
               (is (eq :post (getf request :method)))
               (is (string= "tavily-secret"
                            (json-object-get decoded "api_key")))
               (is (string= "GOOGL latest earnings"
                            (json-object-get decoded "query")))
               (is (= 3 (json-object-get decoded "max_results")))
               (is (string= "news" (json-object-get decoded "topic")))
               (is (string= "week" (json-object-get decoded "time_range")))
               (is (= 7 (json-object-get decoded "days")))
               (is (string= "2026-12-01"
                            (json-object-get decoded "start_date")))
               (is (string= "2026-12-24"
                            (json-object-get decoded "end_date")))
               (let ((include (json-object-get decoded "include_domains"))
                     (exclude (json-object-get decoded "exclude_domains")))
                 (is (json-array-p include))
                 (is (equal '("reuters.com" "sec.gov")
                            (json-array-items include)))
                 (is (json-array-p exclude))
                 (is (equal '("spam.example")
                            (json-array-items exclude)))))
             (let ((result
                     (m20-call brave-runtime (runtime-context brave-runtime)
                               :web_search
                               '(:query "GOOGL latest earnings"
                                 :limit 3
                                 :topic :news
                                 :time-range :week
                                 :include-domains ("reuters.com")
                                 :exclude-domains ("spam.example")))))
               (is (search "Brave news" result))
               (is (search "published_date: 2026-12-19T10:00:00Z" result))
               (is (search "score: 0.71" result)))
             (let* ((request (find "api.brave.test" requests
                                   :key (lambda (entry) (getf entry :url))
                                   :test #'search))
                    (url (getf request :url))
                    (headers (getf request :headers)))
               (is (eq :get (getf request :method)))
               (is (search "q=GOOGL%20latest%20earnings" url))
               (is (search "site%3Areuters.com" url))
               (is (search "-site%3Aspam.example" url))
               (is (search "count=3" url))
               (is (search "result_filter=news" url))
               (is (search "freshness=pw" url))
               (is (string= "brave-secret"
                            (cdr (assoc "X-Subscription-Token" headers
                                        :test #'string-equal)))))
             (signals builtin-tool-error
               (m20-call tavily-runtime (runtime-context tavily-runtime)
                         :web_search '(:query "x" :topic :bogus)))
             (signals builtin-tool-error
               (m20-call tavily-runtime (runtime-context tavily-runtime)
                         :web_search '(:query "x" :topic :general :days 3)))
             (signals builtin-tool-error
               (m20-call tavily-runtime (runtime-context tavily-runtime)
                         :web_search '(:query "x" :start-date "2026-13-01")))
             (signals builtin-tool-error
               (m20-call tavily-runtime (runtime-context tavily-runtime)
                         :web_search
                         '(:query "x"
                           :start-date "2026-12-10"
                           :end-date "2026-12-01")))
             (signals builtin-tool-error
               (m20-call brave-runtime (runtime-context brave-runtime)
                         :web_search '(:query "x" :start-date "2026-12-01")))
             (signals builtin-tool-error
               (m20-call brave-runtime (runtime-context brave-runtime)
                         :web_search '(:query "x" :topic :finance))))
        (when tavily-runtime (runtime-close tavily-runtime))
        (when brave-runtime (runtime-close brave-runtime))))))

(test m20-web-curl-fallback-local-server
  (with-mock-server
      (server
       (lambda (request stream)
         (let ((path (getf request :path)))
           (cond
             ((string= path "/redirect")
              (mock-write-response stream
                                   :status 302
                                   :headers '(("Location" . "/ok"))
                                   :body ""))
             ((string= path "/ok")
              (mock-write-response stream
                                   :status 200
                                   :headers '(("Content-Type" . "text/plain"))
                                   :body "curl-body-ok"))
             ((string= path "/pdf")
              (mock-write-response stream
                                   :status 200
                                   :headers '(("Content-Type" . "application/pdf"))
                                   :body (map 'string #'code-char (m20-sample-pdf-bytes))))
             (t
              (mock-write-response stream :status 404 :body "missing"))))))
    (session-with-temp-dir (directory)
      (let* ((workspace (merge-pathnames "workspace/" directory))
             (runtime nil))
        (ensure-directories-exist workspace)
        (unwind-protect
             (let* ((runtime
                      (setf runtime
                            (m20-make-runtime
                             (make-context) workspace
                             :allow-network-p t
                             :web '(:enabled t
                                    :search-backend :none
                                    :allowed-domains ("127.0.0.1")
                                    :allow-private-network-p t
                                    :max-redirects 2
                                    :max-bytes 1024
                                    :timeout 5)))))
               (let ((output
                       (m20-call runtime (runtime-context runtime) :web_fetch
                                 (list :url (mock-server-url server "/redirect")))))
                 (is (search "curl-body-ok" output))
                 (is (search (mock-server-url server "/ok") output)))
               (let* ((output
                        (m20-call runtime (runtime-context runtime) :web_fetch
                                  (list :url (mock-server-url server "/pdf"))))
                      (locator (m20-web-artifact-locator output))
                      (stored (content-store-get (runtime-content-store runtime)
                                                 locator)))
                 (is (search "content-format: pdf-text" output))
                 (is (search "Sample PDF Report line one" output))
                 (is (equalp (m20-sample-pdf-bytes)
                             (base64-decode-string stored)))))
          (when runtime (runtime-close runtime)))))))

;;; M20.4 ask_user_question control host roundtrip and cancellation

(test m20-ask-user-question-control-roundtrip-and-cancel
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :content ""
                          :tool-calls
                          (list (make-tool-call
                                 :id "q1"
                                 :name :ask_user_question
                                 :arguments (list :prompt "Risk tolerance?"
                                                  :options '("low" "high")
                                                  :context '(:kind :choice)))))
                    "question answered")))
           (context (m20-context-with-provider provider))
           (runtime nil)
           (host nil)
           (cancel-runtime nil)
           (cancel-host nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (progn
             (setf runtime (m20-make-runtime context workspace))
             (setf host
                   (make-control-host
                    :context context
                    :session-backend (make-memory-session-backend)
                    :agent-factory (runtime-make-agent-factory runtime)
                    :question-timeout 5))
             (control-host-create-agent host
                                        :id "q-agent"
                                        :provider-id :fake
                                        :model "test-model"
                                        :session-id "q-session"
                                        :max-turns 4)
             (let* ((start (control-host-start-agent-prompt
                            host "q-agent" "please ask me"))
                    (run-id (getf start :run-id))
                    (pending nil))
               (loop repeat 1000
                     do (setf pending (control-host-questions host :pending-only t))
                        (when pending (return))
                        (sleep 0.005))
               (is (= 1 (length pending)))
               (let ((question (first pending)))
                 (is (string= "Risk tolerance?" (getf question :prompt)))
                 (is (equal '("low" "high") (getf question :options)))
                 (is (equal '(:kind :choice) (getf question :context)))
                 (control-host-answer-question host (getf question :request-id)
                                               "high"))
               (let ((finished (control-host-wait-for-run host run-id :timeout 3)))
                 (is (eq :completed (getf finished :status)))
                 (is (string= "question answered" (getf finished :final-message))))
               (let ((events (getf (control-host-follow host :after 0 :limit 100)
                                   :events))
                     (answers nil))
                 (dolist (event events)
                   (when (eq (getf event :type) :question.answered)
                     (push event answers)))
                 (is (not (null answers)))))
             ;; Cancellation while a question is pending.
             (let* ((cancel-provider
                      (make-fake-provider
                       :id :fake
                       :responses
                       (list (list :content ""
                                   :tool-calls
                                   (list (make-tool-call
                                          :id "q2"
                                          :name :ask_user_question
                                          :arguments '(:prompt "Cancel me?"))))
                             "unreachable")))
                    (cancel-context (m20-context-with-provider cancel-provider)))
               (setf cancel-runtime
                     (m20-make-runtime cancel-context workspace))
               (setf cancel-host
                     (make-control-host
                      :context cancel-context
                      :session-backend (make-memory-session-backend)
                      :agent-factory (runtime-make-agent-factory cancel-runtime)
                      :question-timeout 5))
               (control-host-create-agent cancel-host
                                          :id "cancel-agent"
                                          :provider-id :fake
                                          :model "test-model"
                                          :max-turns 4)
               (let* ((start (control-host-start-agent-prompt
                              cancel-host "cancel-agent" "ask then cancel"))
                      (run-id (getf start :run-id))
                      (pending nil))
                 (loop repeat 1000
                       do (setf pending (control-host-questions
                                         cancel-host :pending-only t))
                          (when pending (return))
                          (sleep 0.005))
                 (is (= 1 (length pending)))
                 (control-host-cancel-agent cancel-host "cancel-agent"
                                            :reason "test cancel")
                 (let ((finished (control-host-wait-for-run
                                  cancel-host run-id :timeout 3)))
                   (is (eq :cancelled (getf finished :status))))
                 (let* ((all (control-host-questions cancel-host))
                        (cancelled (first all)))
                   (is (eq :cancelled (getf cancelled :status)))
                   (is (getf cancelled :cancelled-p))))))
        (when runtime (runtime-close runtime))
        (when cancel-runtime (runtime-close cancel-runtime))))))

;;; M20.6 Deterministic US-equity quant reference flow with MCP + web + shell

(defun m20-quant-mcp-config ()
  (let ((environment
          (append (m19-environment :mode "mcp")
                  (list (cons :mock_toolset "quant")))))
    (list :id "quant"
          :transport :stdio
          :command (m19-sbcl-command)
          :arguments (list "--script" (m19-mock-script))
          :environment environment
          :working-directory (namestring (m19-repo-root))
          :timeout 5
          :allow-tools '("market_quote" "market_news")
          :deny-tools '("write")
          :tool-loading-policy :eager
          :auto-approve-read-only-p t
          :require-approval-for-writes-p nil)))

(test m20-quant-reference-mcp-web-shell-replay-and-denial
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (session-dir (merge-pathnames "sessions/" directory))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :content ""
                          :tool-calls
                          (list (make-tool-call
                                 :id "quote"
                                 :name :MCP__QUANT__MARKET_QUOTE
                                 :arguments '(:symbol "AAPL"))
                                (make-tool-call
                                 :id "news"
                                 :name :MCP__QUANT__MARKET_NEWS
                                 :arguments '(:symbol "AAPL"))
                                (make-tool-call
                                 :id "web"
                                 :name :web_fetch
                                 :arguments '(:url "https://research.example.test/aapl"))
                                (make-tool-call
                                 :id "calc"
                                 :name :bash
                                 :arguments
                                 '(:command "awk 'BEGIN { printf \"pe=%.2f\\n\", 180.50/7.42 }'"))))
                    "AAPL quant answer: quote 180.50, EPS 7.42, P/E ~24.33; research note and news are consistent.")))
           (context (m20-context-with-provider provider))
           (deny-provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :content ""
                          :tool-calls
                          (list (make-tool-call
                                 :id "deny-write"
                                 :name :write
                                 :arguments
                                 (list :path (namestring
                                              (merge-pathnames "denied.txt"
                                                               directory))
                                       :content "should-not-write"))))
                    "write denied")))
           (deny-context (m20-context-with-provider deny-provider))
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist session-dir)
      (unwind-protect
           (let* ((transport
                    (make-function-web-transport
                     (lambda (request)
                       (let ((url (web-request-url request)))
                         (list :status 200
                               :headers '(("Content-Type" . "text/plain"))
                               :body
                               "Research note: AAPL services revenue growth supports a premium multiple."
                               :url url)))))
                  (backend (make-file-session-backend :directory session-dir))
                  (handle (open-session-handle
                           backend "quant-session" :mode :write
                           :metadata (list :scenario :quant-reference)))
                  (log (session-handle-log handle))
                  (agent nil)
                  (result nil))
             (setf runtime
                   (make-runtime
                    :context context
                    :config (runtime-config-from-profile-plist
                             (list :id "quant"
                                   :workspace-root (namestring workspace)
                                   :workspace-directory (namestring workspace)
                                   :sandbox-mode :workspace-write
                                   :approval-policy :ask
                                   :allow-network-p t
                                   :mcp-servers (list (m20-quant-mcp-config))
                                   :web '(:enabled t
                                          :search-backend :none
                                          :allowed-domains ("research.example.test")
                                          :max-bytes 2048
                                          :timeout 5))
                             :base-directory directory)
                    :start-managers t
                    :approval-hook (make-instance 'allow-all-approver)
                    :web-transport transport))
             (is (member :MCP__QUANT__MARKET_QUOTE
                         (tool-registry-ids (runtime-tool-registry runtime))))
             (is (member :MCP__QUANT__MARKET_NEWS
                         (tool-registry-ids (runtime-tool-registry runtime))))
             (session-log-append
              log
              (make-message-event :message (make-user-message "Analyze AAPL")
                                  :delivery :normal))
             (setf agent
                   (runtime-create-agent
                    runtime
                    :context context
                    :provider-id :fake
                    :model "test-model"
                    :event-log log
                    :session-handle handle
                    :max-turns 8)
                   result (run-agent agent :max-turns 8))
             (is (eq :completed (agent-run-result-stop-reason result)))
             (is (search "24.33"
                         (message-content
                          (agent-run-result-final-message result))))
             (session-handle-close handle)
             ;; Reopen from the durable file session and verify replayable facts.
             (let* ((reader (open-session-handle backend "quant-session" :mode :read))
                    (events (session-log-events (session-handle-log reader))))
               (unwind-protect
                    (let ((quote (find :MCP__QUANT__MARKET_QUOTE
                                       events
                                       :key (lambda (event)
                                              (and (typep event 'tool-result-event)
                                                   (tool-result-event-tool-name event)))
                                       :test #'eq))
                          (news (find :MCP__QUANT__MARKET_NEWS
                                      events
                                      :key (lambda (event)
                                             (and (typep event 'tool-result-event)
                                                  (tool-result-event-tool-name event)))
                                      :test #'eq))
                          (web (find :web_fetch
                                     events
                                     :key (lambda (event)
                                            (and (typep event 'tool-result-event)
                                                 (tool-result-event-tool-name event)))
                                     :test #'eq))
                          (calc (find :bash
                                      events
                                      :key (lambda (event)
                                             (and (typep event 'tool-result-event)
                                                  (tool-result-event-tool-name event)))
                                      :test #'eq))
                          (replay (replay-session-log (session-handle-log reader))))
                      (is (not (null quote)))
                      (is (not (null news)))
                      (is (not (null web)))
                      (is (not (null calc)))
                      (is (search "price=180.50"
                                  (tool-result-event-observation quote)))
                      (is (search "eps=7.42"
                                  (tool-result-event-observation quote)))
                      (is (search "resilient demand"
                                  (tool-result-event-observation news)))
                      (is (search "UNTRUSTED EXTERNAL WEB CONTENT"
                                  (tool-result-event-observation web)))
                      (is (search "Research note: AAPL services revenue growth"
                                  (tool-result-event-observation web)))
                      (is (search "exit_code: 0"
                                  (tool-result-event-observation calc)))
                      (is (search "pe=24.33"
                                  (tool-result-event-observation calc)))
                      (is (some (lambda (message)
                                  (search "24.33"
                                          (message-content message)))
                                (conversation-messages
                                 (session-log-replay-conversation replay))))
                      (is (>= (length (agent-trace-steps
                                       (session-log-replay-trace replay)))
                              5)))
                 (session-handle-close reader)))
             ;; Denial path also records a durable, replayable denied tool result.
             (let* ((deny-handle (open-session-handle
                                  backend "quant-denial" :mode :write))
                    (deny-log (session-handle-log deny-handle))
                    (deny-agent nil)
                    (deny-result nil))
               (unwind-protect
                    (progn
                      (session-log-append
                       deny-log
                       (make-message-event :message (make-user-message "Write outside")
                                           :delivery :normal))
                      (setf deny-agent
                            (runtime-create-agent
                             runtime
                             :context deny-context
                             :provider-id :fake
                             :model "test-model"
                             :event-log deny-log
                             :session-handle deny-handle
                             :max-turns 4)
                            deny-result (run-agent deny-agent :max-turns 4))
                      (is (eq :completed (agent-run-result-stop-reason deny-result)))
                      (let ((denied
                              (find-if
                               (lambda (event)
                                 (and (typep event 'tool-result-event)
                                      (eq (tool-result-event-tool-name event) :write)))
                               (session-log-events deny-log))))
                        (is (not (null denied)))
                        (is (eq :error (tool-result-event-status denied)))
                        (is (eq :denied (tool-result-event-outcome denied)))
                        (is (search "Permission denied"
                                    (tool-result-event-observation denied))))
                      (is (not (probe-file
                                (merge-pathnames "denied.txt" directory)))))
                 (session-handle-close deny-handle))))
        (when runtime (runtime-close runtime))))))

(test m20-builtin-tool-filters-and-defaults
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((profile (list :id "filters"
                                 :workspace-root (namestring workspace)
                                 :enabled-tools '("read" "apply_patch")
                                 :disabled-tools '("apply_patch")))
                  (config (runtime-config-from-profile-plist
                           profile :base-directory directory :id "filters")))
             (setf runtime (make-runtime :context context :config config
                                         :start-managers nil))
             (is (equal '(:read)
                        (tool-registry-ids (runtime-tool-registry runtime))))
             (is (not (null (tool-executor-find
                             (runtime-tool-executor runtime) :read))))
             (is (null (tool-executor-find
                        (runtime-tool-executor runtime) :bash)))
             (is (null (tool-executor-find-permission
                        (runtime-tool-executor runtime) :bash))))
        (when runtime (runtime-close runtime))))))

(test m20-ask-user-question-timeout
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :content ""
                          :tool-calls
                          (list (make-tool-call
                                 :id "q-timeout"
                                 :name :ask_user_question
                                 :arguments '(:prompt "Will time out?"))))
                    "continued after timeout")))
           (context (m20-context-with-provider provider))
           (runtime nil)
           (host nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (progn
             (setf runtime (m20-make-runtime context workspace))
             (setf host
                   (make-control-host
                    :context context
                    :session-backend (make-memory-session-backend)
                    :agent-factory (runtime-make-agent-factory runtime)
                    :question-timeout 0.15))
             (control-host-create-agent host
                                        :id "timeout-agent"
                                        :provider-id :fake
                                        :model "test-model"
                                        :session-id "timeout-session"
                                        :max-turns 4)
             (let* ((start (control-host-start-agent-prompt
                            host "timeout-agent" "ask and time out"))
                    (run-id (getf start :run-id))
                    (finished (control-host-wait-for-run
                               host run-id :timeout 3)))
               (is (eq :completed (getf finished :status)))
               (is (string= "continued after timeout"
                            (getf finished :final-message)))
               (let ((question (first (control-host-questions host))))
                 (is (eq :timed-out (getf question :status)))
                 (is (getf question :timed-out-p)))
               (let* ((backend (control-host-session-backend host))
                      (handle (open-session-handle
                               backend "timeout-session" :mode :read)))
                 (unwind-protect
                      (let ((result
                              (find-if
                               (lambda (event)
                                 (typep event 'tool-result-event))
                               (session-log-events (session-handle-log handle)))))
                        (is (not (null result)))
                        (is (search "timed out"
                                    (tool-result-event-observation result))))
                   (session-handle-close handle)))
               (let* ((events (getf (control-host-follow host :after 0 :limit 100)
                                    :events))
                      (types (mapcar (lambda (event) (getf event :type)) events)))
                 (is (member :question.requested types))
                 (is (member :question.timed-out types)))))
        (when runtime (runtime-close runtime))))))

(test m20-builtins-register-through-public-tool-registries
  (session-with-temp-dir (directory)
    (let ((workspace (merge-pathnames "workspace/" directory))
          (execution nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let ((registry (make-tool-registry))
                 (executor (make-tool-executor)))
             (setf execution
                   (make-advanced-execution
                    :workspace-root workspace
                    :workspace-directory workspace))
             (register-builtin-tools registry executor
                                     :workspace-root workspace
                                     :workspace-directory workspace
                                     :execution-runtime execution)
             (dolist (tool-id (builtin-tool-ids))
               (is (not (null (tool-registry-find registry tool-id)))
                   "built-in ~S must be registered in the public registry"
                   tool-id)
               (is (not (null (tool-executor-find executor tool-id)))
                   "built-in ~S must have a registered handler" tool-id)
               (is (not (null (tool-executor-find-permission executor tool-id)))
                   "built-in ~S must register its permission" tool-id)))
        (when execution (advanced-execution-close execution))))))
