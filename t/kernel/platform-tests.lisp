(in-package #:ailh-tests)

(in-suite :ailh-platform)

(test fake-clock-deadline-sleeper-and-timeout-fixtures
  (let* ((platform (make-fake-platform :now 10.0d0 :universal-time 1000))
         (clock (ailh-platform:platform-clock platform)))
    (with-platform (platform)
      (is (= 10.0d0 (platform-now)))
      (is (= 1000 (platform-universal-time)))
      (let ((deadline (make-platform-deadline 2.5)))
        (is (not (deadline-expired-p deadline)))
        (is (= 2.5d0 (deadline-remaining deadline)))
        (platform-sleep 2.0d0)
        (is (= 12.0d0 (platform-now)))
        (is (= 1002 (platform-universal-time)))
        (is (equal (list 2.0d0) (fake-clock-sleeps clock)))
        (is (not (deadline-expired-p deadline)))
        (is (= 0.5d0 (deadline-remaining deadline)))
        (platform-sleep 0.5d0)
        (is (deadline-expired-p deadline))
        (is (= 0.0d0 (deadline-remaining deadline)))
        (fake-clock-advance clock 5.0d0)
        (is (= 17.5d0 (fake-clock-now clock)))
        (is (= 17.5d0 (platform-now)))))
    (setf (fake-platform-timeout-function platform)
          (lambda (timeout function)
            (declare (ignore function))
            (error 'platform-timeout :timeout-seconds timeout)))
    (with-platform (platform)
      (signals platform-timeout
        (call-with-platform-timeout 0.25 (lambda () :unreachable)))
      (signals invalid-platform-argument
        (call-with-platform-timeout 0 (lambda () :unreachable)))
      (is (eq :ok (call-with-platform-timeout nil (lambda () :ok)))))
    (setf (fake-platform-timeout-function platform) nil)
    (with-platform (platform)
      (is (eq :ok (call-with-platform-timeout 0.25 (lambda () :ok)))))))

(test platform-locks-atomics-and-cancellation-tokens
  (let ((platform (make-fake-platform)))
    (with-platform (platform)
      (let ((lock (make-lock :name "test-lock")))
        (is (eq :locked (with-lock (lock) :locked))))
      (let ((cell (make-atomic :initial-value 1)))
        (is (= 1 (atomic-value cell)))
        (setf (atomic-value cell) 2)
        (is (= 2 (atomic-value cell)))
        (is (= 2 (atomic-swap cell 3)))
        (is (= 3 (atomic-value cell)))
        (multiple-value-bind (old swapped-p) (atomic-compare-and-swap cell 3 4)
          (is (= 3 old))
          (is (not (null swapped-p)))
          (is (= 4 (atomic-value cell))))
        (multiple-value-bind (old swapped-p) (atomic-compare-and-swap cell 3 5)
          (is (= 4 old))
          (is (null swapped-p))
          (is (= 4 (atomic-value cell)))))
      (let ((token (make-cancellation-token)))
        (is (not (cancellation-token-cancelled-p token)))
        (is (null (cancellation-token-reason token)))
        (cancel-cancellation-token token "stop")
        (is (cancellation-token-cancelled-p token))
        (is (string= "stop" (cancellation-token-reason token)))
        (cancel-cancellation-token token)
        (is (string= "stop" (cancellation-token-reason token)))
        (signals invalid-platform-argument
          (cancel-cancellation-token token 42))))))

(test deterministic-manual-scheduler-fixture
  (let* ((platform (make-fake-platform))
         (scheduler (with-platform (platform) (make-scheduler :name "manual"))))
    (with-platform (platform)
      (is (not (platform-threading-supported-p)))
      (let* ((order '())
             (first-task
               (scheduler-submit scheduler
                                 (lambda () (setf order (append order '(:first))) 1)))
             (second-task
               (scheduler-submit scheduler
                                 (lambda () (setf order (append order '(:second))) 2)))
             (error-task
               (scheduler-submit scheduler
                                 (lambda () (error "scheduled failure")))))
        (is (= 3 (scheduler-pending-count scheduler)))
        (is (= 0 (scheduler-worker-count scheduler)))
        (is (not (scheduler-task-completed-p first-task)))
        (is (eq first-task (scheduler-run-once scheduler)))
        (is (scheduler-task-completed-p first-task))
        (is (= 1 (scheduler-task-result first-task)))
        (is (= 2 (scheduler-pending-count scheduler)))
        (is (= 2 (scheduler-drain scheduler)))
        (is (= 0 (scheduler-pending-count scheduler)))
        (is (equal '(:first :second) order))
        (is (= 2 (scheduler-task-result second-task)))
        (is (typep (scheduler-task-error error-task) 'error))
        (signals error (scheduler-task-result error-task))
        (is (eq :wait (progn (scheduler-wait scheduler) :wait)))
        (scheduler-stop scheduler)
        (is (scheduler-stopped-p scheduler))
        (signals platform-unavailable
          (scheduler-submit scheduler (lambda () :late)))))))

(test native-workers-locks-atomics-and-scheduler
  (let ((platform (default-native-platform)))
    (with-platform (platform)
      (when (platform-threading-supported-p)
        (let ((counter (make-atomic :initial-value 0))
              (lock (make-lock :name "m30-test"))
              (threads '()))
          (loop repeat 8
                do (push (spawn-thread
                          (lambda ()
                            (loop repeat 25
                                  do (with-lock (lock)
                                       (setf (atomic-value counter)
                                             (1+ (atomic-value counter)))))
                            :done))
                         threads))
          (dolist (thread threads)
            (is (eq :done (join-thread thread))))
          (is (= 200 (atomic-value counter))))
        (let* ((scheduler (make-scheduler :name "native-test"))
               (task (scheduler-submit scheduler (lambda () 42))))
          (is (= 1 (scheduler-worker-count scheduler)))
          (scheduler-wait scheduler)
          (is (scheduler-task-completed-p task))
          (is (= 42 (scheduler-task-result task)))
          (scheduler-stop scheduler)
          (is (scheduler-stopped-p scheduler)))))))

(test native-runtime-adapter-compatibility
  (is (keywordp (ailh-platform:runtime-implementation-name)))
  #+sbcl
  (is (eq :sbcl (ailh-platform:runtime-implementation-name)))
  #-sbcl
  (is (eq :portable (ailh-platform:runtime-implementation-name)))
  (is (eq (not (null (ailh-platform:runtime-threading-supported-p)))
          (not (null (platform-threading-supported-p (default-native-platform))))))
  #+sbcl
  (is (ailh-platform:host-program-supported-p))
  (let* ((text "héllo 世界")
         (octets (ailh-platform:utf8-string-to-octets text)))
    (is (= 13 (length octets)))
    (is (= 13 (ailh-platform:utf8-octet-length text)))
    (is (string= text (ailh-platform:utf8-octets-to-string octets))))
  (is (ailh-platform:finite-real-number-p 42))
  (is (ailh-platform:finite-real-number-p 1/2))
  (is (ailh-platform:finite-real-number-p 1.5d0))
  (is (not (ailh-platform:finite-real-number-p "1.5")))
  (is (equal (ailh-platform:environment-variable "PATH")
             (uiop:getenv "PATH")))
  (is (listp (ailh-platform:command-line-arguments)))
  (is (every #'stringp (ailh-platform:command-line-arguments)))
  (let ((runtime (ailh-platform:runtime-executable-pathname))
        (core (ailh-platform:runtime-core-pathname)))
    (is (or (null runtime) (pathnamep runtime)))
    (is (or (null core) (pathnamep core))))
  (is (eq :ok (ailh-platform:call-with-runtime-timeout nil (lambda () :ok))))
  (signals platform-timeout
    (ailh-platform:call-with-runtime-timeout 0.05 (lambda () (sleep 0.5))))
  (signals invalid-platform-argument
    (ailh-platform:call-with-runtime-timeout 0 (lambda () :ok)))
  (let ((attempts 0))
    (is (eq :completed
            (handler-bind ((platform-timeout
                            (lambda (condition)
                              (declare (ignore condition))
                              (invoke-restart :continue-without-timeout))))
              (ailh-platform:call-with-runtime-timeout
               0.05
               (lambda ()
                 (incf attempts)
                 (if (= attempts 1) (sleep 0.5) :completed))))))
    (is (= 2 attempts)))
  (is (eq :ok (ailh-platform:call-with-interrupt-handler
               :sigint (lambda (&rest arguments) (declare (ignore arguments)) nil)
               (lambda () :ok))))
  (let ((process (ailh-platform:run-host-program "/bin/sh" '("-c" "exit 0")
                                                  :wait t :search nil)))
    (unwind-protect
         (progn
           (is (integerp (ailh-platform:host-process-pid process)))
           (is (eql 0 (ailh-platform:host-process-exit-code process)))
           (is (not (ailh-platform:host-process-alive-p process))))
      (ignore-errors (ailh-platform:host-process-close process))))
  (let ((process (ailh-platform:run-host-program "/bin/cat" nil
                                                  :wait nil :search nil
                                                  :input :stream :output :stream
                                                  :error :output)))
    (unwind-protect
         (let ((input (ailh-platform:host-process-input process))
               (output (ailh-platform:host-process-output process)))
           (write-line "hello" input)
           (finish-output input)
           (is (ailh-platform:host-process-alive-p process))
           (let ((fd (ailh-platform:stream-file-descriptor output)))
             (is (integerp fd))
             (is (loop repeat 50
                       when (ailh-platform:wait-until-file-descriptor-usable
                             fd :input 0.05)
                         return t)))
           (is (string= "hello" (read-line output)))
           (is (ailh-platform:platform-process-alive-p
                (default-native-platform)
                (ailh-platform:host-process-pid process)))
           (ailh-platform:host-process-kill process :term)
           (ailh-platform:host-process-wait process 0.5)
           (is (not (ailh-platform:host-process-alive-p process))))
      (ignore-errors (ailh-platform:host-process-close process))))
  (let* ((root (merge-pathnames
                (format nil "ailh-platform-adapter-~D-~D/"
                        (get-universal-time) (random 1000000000))
                (uiop:temporary-directory)))
         (directory (merge-pathnames "private/" root))
         (file (merge-pathnames "file.txt" directory)))
    (unwind-protect
         (progn
           (ensure-directories-exist root)
           (ailh-platform:platform-make-private-directory
            (default-native-platform) directory)
           (is (eq :directory
                   (ailh-platform:platform-file-kind
                    (default-native-platform) directory)))
           (with-open-file (stream file
                                   :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create)
             (write-string "x" stream))
           (ailh-platform:platform-set-private-file-mode
            (default-native-platform) file)
           (is (eq :regular
                   (ailh-platform:platform-file-kind
                    (default-native-platform) file)))
           (ailh-platform:platform-sync-file (default-native-platform) file)
           (ailh-platform:platform-sync-directory
            (default-native-platform) directory)
           (delete-file file)
           (ailh-platform:platform-remove-directory
            (default-native-platform) directory)
           (is (null (ailh-platform:platform-file-kind
                      (default-native-platform) directory))))
      (when (probe-file root)
        (ignore-errors
          (uiop:delete-directory-tree
           (uiop:ensure-directory-pathname root)
           :validate t :if-does-not-exist :ignore))))))

(test fake-runtime-adapter-records-operations-and-allows-overrides
  (let* ((adapter (ailh-platform:make-fake-runtime-adapter
                   :implementation-name :test
                   :environment '(("AILH_MOCK" . "mock-value"))))
         (platform (default-native-platform))
         (token (make-string-output-stream))
         (started nil))
    (setf (ailh-platform:fake-runtime-adapter-override
           adapter :call-with-timeout)
          (lambda (timeout function)
            (declare (ignore function))
            (error 'platform-timeout :timeout-seconds timeout)))
    (setf (ailh-platform:fake-runtime-adapter-override
           adapter :kill-pid)
          (lambda (pid signal)
            (and (= pid 42) (eq signal :term))))
    (setf (ailh-platform:fake-runtime-adapter-override
           adapter :pid-alive-p)
          (lambda (pid)
            (= pid 42)))
    (setf (ailh-platform:fake-runtime-adapter-override
           adapter :run-program)
          (lambda (program arguments options)
            (setf started (list program arguments options))
            :fake-program))
    (setf (ailh-platform:fake-runtime-adapter-override
           adapter :file-kind)
          (lambda (path)
            (if (search "regular" (namestring path)) :regular nil)))
    (setf (ailh-platform:fake-runtime-adapter-override
           adapter :finite-float-p)
          (lambda (value)
            (declare (ignore value))
            nil))
    (ailh-platform:with-runtime-adapter (adapter)
      (is (eq :test (ailh-platform:runtime-implementation-name)))
      (is (null (ailh-platform:host-program-supported-p)))
      (is (string= "mock-value"
                   (ailh-platform:environment-variable "AILH_MOCK")))
      (is (null (ailh-platform:environment-variable "AILH_MISSING")))
      (is (string= "ok"
                   (ailh-platform:utf8-octets-to-string
                    (ailh-platform:utf8-string-to-octets "ok"))))
      (is (not (ailh-platform:finite-real-number-p 2.5d0)))
      (is (ailh-platform:finite-real-number-p 2))
      (signals platform-timeout
        (ailh-platform:call-with-runtime-timeout 0.25 (lambda () :unreachable)))
      (is (eq :fake-program
              (ailh-platform:run-host-program "program" '("arg")
                                              :wait nil :input :stream)))
      (is (equal (list "program" '("arg")
                       (list :wait nil :search nil :input :stream
                             :output nil :error nil :directory nil
                             :environment nil :pty nil :external-format nil))
                 started))
      (is (ailh-platform:platform-process-alive-p platform 42))
      (is (ailh-platform:platform-process-kill platform 42 :term))
      (is (null (ailh-platform:platform-process-kill platform 41 :term)))
      (is (eq :regular
              (ailh-platform:platform-file-kind platform "/tmp/regular-file")))
      (is (eq :synced
              (progn
                (ailh-platform:platform-sync-file platform "/tmp/any")
                :synced)))
      (let ((lock (make-lock :name "mock-lock" :platform platform)))
        (is (eq :locked (with-lock (lock) :locked))))
      (is (eq :ok
              (ailh-platform:call-with-interrupt-handler
               :sigint (lambda (&rest arguments) (declare (ignore arguments)) nil)
               (lambda () :ok))))
      (is (null (ailh-platform:host-process-input :fake-handle)))
      (is (null (ailh-platform:host-process-output :fake-handle)))
      (is (null (ailh-platform:host-process-pty :fake-handle)))
      (is (null (ailh-platform:host-process-wait :fake-handle 0.1)))
      (is (null (ailh-platform:stream-file-descriptor token)))
      (is (null (ailh-platform:wait-until-file-descriptor-usable 7 :input 0.1)))
      (is (null (ailh-platform:save-runtime-image "/tmp/fake-image"
                                                  :executable t))))
    (let ((calls (ailh-platform:fake-runtime-adapter-calls adapter)))
      (is (every (lambda (entry)
                   (and (consp entry) (keywordp (car entry))))
                 calls))
      (is (find :call-with-timeout calls :key #'car))
      (is (find :kill-pid calls :key #'car))
      (is (find :pid-alive-p calls :key #'car))
      (is (find :run-program calls :key #'car))
      (is (find :file-kind calls :key #'car))
      (is (find :string-to-octets calls :key #'car))
      (is (find :octets-to-string calls :key #'car))
      (is (find :finite-float-p calls :key #'car))
      (is (find :save-image calls :key #'car))
      (is (find :make-mutex calls :key #'car))
      (is (find :call-with-mutex calls :key #'car))
      (is (find :sync-file calls :key #'car))
      (is (find :call-with-interrupt-handler calls :key #'car))
      (is (find :wait-until-fd-usable calls :key #'car)))
    (ailh-platform:fake-runtime-adapter-clear-calls adapter)
    (is (null (ailh-platform:fake-runtime-adapter-calls adapter)))
    (setf (ailh-platform:fake-runtime-adapter-override adapter :file-kind) nil)
    (is (null (ailh-platform:fake-runtime-adapter-override adapter :file-kind)))))

(defun %platform-trim-directory-name (pathname)
  (string-right-trim "/" (namestring pathname)))

(test xdg-base-directories-follow-environment-and-defaults
  (flet ((check-defaults (environment)
           (let ((adapter (ailh-platform:make-fake-runtime-adapter
                           :environment environment)))
             (ailh-platform:with-runtime-adapter (adapter)
               (is (string= "/home/xdg-user/.config"
                            (%platform-trim-directory-name
                             (ailh-platform:xdg-config-home))))
               (is (string= "/home/xdg-user/.local/share"
                            (%platform-trim-directory-name
                             (ailh-platform:xdg-data-home))))
               (is (string= "/home/xdg-user/.local/state"
                            (%platform-trim-directory-name
                             (ailh-platform:xdg-state-home))))
               (is (string= "/home/xdg-user/.cache"
                            (%platform-trim-directory-name
                             (ailh-platform:xdg-cache-home))))
               (is (string= "/home/xdg-user/.config/ailisp-harness/skills"
                            (%platform-trim-directory-name
                             (merge-pathnames
                              "skills/"
                              (ailh-platform:xdg-config-directory
                               "ailisp-harness")))))
               (is (string= "/home/xdg-user/.local/share/ailisp-harness/plugins"
                            (%platform-trim-directory-name
                             (merge-pathnames
                              "plugins/"
                              (ailh-platform:xdg-data-directory
                               "ailisp-harness")))))
               (is (null (ailh-platform:xdg-runtime-directory)))))))
    (check-defaults '(("HOME" . "/home/xdg-user")))
    (check-defaults '(("HOME" . "/home/xdg-user")
                      ("XDG_CONFIG_HOME" . "")
                      ("XDG_DATA_HOME" . "relative/data")
                      ("XDG_STATE_HOME" . "relative/state")
                      ("XDG_CACHE_HOME" . "relative/cache")
                      ("XDG_RUNTIME_DIR" . "relative/run"))))
  (let ((adapter (ailh-platform:make-fake-runtime-adapter
                  :environment '(("HOME" . "/home/xdg-user")
                                 ("XDG_CONFIG_HOME" . "/tmp/xdg/config")
                                 ("XDG_DATA_HOME" . "/tmp/xdg/data/")
                                 ("XDG_STATE_HOME" . "/tmp/xdg/state")
                                 ("XDG_CACHE_HOME" . "/tmp/xdg/cache")
                                 ("XDG_RUNTIME_DIR" . "/tmp/xdg/run")))))
    (ailh-platform:with-runtime-adapter (adapter)
      (is (string= "/tmp/xdg/config"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-config-home))))
      (is (string= "/tmp/xdg/data"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-data-home))))
      (is (string= "/tmp/xdg/state"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-state-home))))
      (is (string= "/tmp/xdg/cache"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-cache-home))))
      (is (string= "/tmp/xdg/run"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-runtime-directory))))
      (is (string= "/tmp/xdg/config/ailisp-harness"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-config-directory "ailisp-harness"))))
      (is (string= "/tmp/xdg/data/ailisp-harness"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-data-directory "ailisp-harness"))))
      (is (string= "/tmp/xdg/state/ailisp-harness"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-state-directory "ailisp-harness"))))
      (is (string= "/tmp/xdg/cache/ailisp-harness"
                   (%platform-trim-directory-name
                    (ailh-platform:xdg-cache-directory "ailisp-harness"))))))
  (let ((adapter (ailh-platform:make-fake-runtime-adapter
                  :environment '(("HOME" . "/home/xdg-user")))))
    (ailh-platform:with-runtime-adapter (adapter)
      (dolist (name '("" "." ".." "../escape" "a/b" "a\\b"))
        (signals invalid-platform-argument
          (ailh-platform:xdg-config-directory name))))))

(test user-application-directories-prefer-home-default-and-support-xdg
  (let* ((root (merge-pathnames
                (format nil "ailh-user-dirs-~D-~D/"
                        (get-universal-time) (random 1000000000))
                (uiop:temporary-directory)))
         (home (merge-pathnames "home/" root))
         (legacy (merge-pathnames ".ailisp-harness/" home))
         (xdg-config (merge-pathnames "xdg-config/" root))
         (xdg-data (merge-pathnames "xdg-data/" root))
         (xdg-config-app (merge-pathnames "ailisp-harness/" xdg-config))
         (xdg-data-app (merge-pathnames "ailisp-harness/" xdg-data))
         (xdg-default-config-app
           (merge-pathnames ".config/ailisp-harness/" home)))
    (unwind-protect
         (progn
           (ensure-directories-exist home)
           (let ((adapter (ailh-platform:make-fake-runtime-adapter
                           :environment
                           (list (cons "HOME" (namestring home))))))
             (ailh-platform:with-runtime-adapter (adapter)
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-config-directory "ailisp-harness"))))
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-data-directory "ailisp-harness"))))
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-state-directory "ailisp-harness"))))
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-cache-directory "ailisp-harness"))))
               (is (equal (list legacy)
                          (ailh-platform:user-config-directories "ailisp-harness")))))
           (ensure-directories-exist xdg-default-config-app)
           (let ((adapter (ailh-platform:make-fake-runtime-adapter
                           :environment
                           (list (cons "HOME" (namestring home))))))
             (ailh-platform:with-runtime-adapter (adapter)
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-config-directory "ailisp-harness"))))
               (is (equal (list xdg-default-config-app)
                          (ailh-platform:user-config-directories "ailisp-harness")))))
           (ensure-directories-exist legacy)
           (let ((adapter (ailh-platform:make-fake-runtime-adapter
                           :environment
                           (list (cons "HOME" (namestring home))))))
             (ailh-platform:with-runtime-adapter (adapter)
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-config-directory "ailisp-harness"))))
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-data-directory "ailisp-harness"))))
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-state-directory "ailisp-harness"))))
               (is (string= (namestring legacy)
                            (namestring
                             (ailh-platform:user-cache-directory "ailisp-harness"))))
               (is (equal (list legacy xdg-default-config-app)
                          (ailh-platform:user-config-directories "ailisp-harness")))))
           (ensure-directories-exist xdg-config-app)
           (ensure-directories-exist xdg-data-app)
           (let ((adapter (ailh-platform:make-fake-runtime-adapter
                           :environment
                           (list (cons "HOME" (namestring home))
                                 (cons "XDG_CONFIG_HOME" (namestring xdg-config))
                                 (cons "XDG_DATA_HOME" (namestring xdg-data))))))
             (ailh-platform:with-runtime-adapter (adapter)
               (is (string= (namestring xdg-config-app)
                            (namestring
                             (ailh-platform:user-config-directory "ailisp-harness"))))
               (is (string= (namestring xdg-data-app)
                            (namestring
                             (ailh-platform:user-data-directory "ailisp-harness"))))
               (is (equal (list xdg-config-app legacy)
                          (ailh-platform:user-config-directories "ailisp-harness")))
               (is (equal (list xdg-data-app legacy)
                          (ailh-platform:user-data-directories "ailisp-harness"))))))
      (when (probe-file root)
        (ignore-errors
          (uiop:delete-directory-tree
           (uiop:ensure-directory-pathname root)
           :validate t :if-does-not-exist :ignore))))))
