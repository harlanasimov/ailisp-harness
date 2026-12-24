(in-package #:ailh-tests)

(in-suite :ailh-storage-plugins)

(defun ap401-session-events ()
  (list
   (make-turn-start-event :turn 1)
   (make-message-event :message (make-user-message "ap401 prompt")
                       :delivery :normal :turn 1)
   (make-message-event :message (make-assistant-message "ap401 answer")
                       :delivery :normal :turn 1 :step 1)
   (make-turn-end-event :turn 1 :status :ok :stop-reason :completed)))

(defun ap401-build-host (directory profile &optional patches)
  (let* ((resolved
           (ailh-boot:compose-bootstrap-profile
            :profile-path profile
            :patches patches
            :base-directory directory
            :schema-domain :profile))
         (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
         (context (make-context))
         (registry (ailh-runtime:make-runtime-capability-registry))
         (sink (make-recording-diagnostics)))
    (context-set context +diagnostics-context-key+ sink)
    (ailh-runtime:install-runtime-capability-registry context registry)
    (list :resolved resolved
          :tree tree
          :context context
          :registry registry
          :sink sink
          :host (ailh-boot:make-bootstrap-host
                 :context context
                 :profile-plugin-tree tree
                 :plugin-directories nil))))

(defun ap401-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defun ap401-write-profile (directory name bundles)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file
     path
     (format nil "(:id ~S :plugin-bundles ~S)~%" name bundles))
    path))

(defun ap401-write-form (directory name text)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file path text)
    path))

(defun ap401-file-provider-patch (directory)
  (ap401-write-form
   directory "ap401-file-providers.sexp"
   (format nil "(:plugins ((:id :provider/content-memory :plugin :provider/content-file :replace t :config (:directory ~S)) (:id :provider/attachment-memory :plugin :provider/attachment-file :replace t :config (:directory ~S)) (:id :provider/session-memory :plugin :provider/session-file :replace t :config (:directory ~S)) (:id :provider/persistence-memory :plugin :provider/persistence-file :replace t :config (:directory ~S))))~%"
           (namestring (merge-pathnames "content/" directory))
           (namestring (merge-pathnames "attachments/" directory))
           (namestring (merge-pathnames "sessions/" directory))
           (namestring (merge-pathnames "persistence/" directory)))))

(test storage-core-plugin-catalog-and-config-validation
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog))
         (base (ailh-boot:core-plugin-bundle-assembly catalog :bundles '(:core-base)))
         (storage (ailh-boot:core-plugin-bundle-assembly catalog
                                                         :bundles '(:core-storage))))
    (is (= 40 (length descriptor-ids)))
    (dolist (id '(:core/content-store :provider/content-memory
                  :provider/content-file :core/attachment-store
                  :provider/attachment-memory :provider/attachment-file
                  :core/session :provider/session-memory
                  :provider/session-file :core/persistence
                  :provider/persistence-memory :provider/persistence-file))
      (is (member id descriptor-ids :test #'eq)))
    (is (member :core-storage
                (ailh-boot:core-plugin-catalog-bundle-ids catalog)
                :test #'eq))
    (is (equal '(:provider/content-memory
                 :provider/attachment-memory
                 :provider/session-memory
                 :provider/persistence-memory)
               (remove-if-not
                (lambda (id)
                  (member id '(:provider/content-memory
                               :provider/attachment-memory
                               :provider/session-memory
                               :provider/persistence-memory)
                          :test #'eq))
                (getf base :plugin-ids))))
    (is (member :core/session (getf storage :plugin-ids) :test #'eq))
    (is (member :core/persistence (getf storage :plugin-ids) :test #'eq))
    (let ((session-core
            (ailh-boot:core-plugin-catalog-find-descriptor catalog :core/session))
          (persistence-core
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/persistence))
          (session-file
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :provider/session-file)))
      (is (member :session-persistence
                  (ailh-kernel:plugin-descriptor-permissions session-core)
                  :test #'eq))
      (is (member :session-persistence
                  (ailh-kernel:plugin-descriptor-permissions persistence-core)
                  :test #'eq))
      (is (equal '((:id :session-backend-provider :contract-version "1.0"))
                 (ailh-kernel:plugin-descriptor-required-service-injections
                  session-core)))
      (is (equal '((:id :persistence-backend-provider :contract-version "1.0"))
                 (ailh-kernel:plugin-descriptor-required-service-injections
                  persistence-core)))
      (is (member :session-persistence
                  (ailh-kernel:plugin-descriptor-permissions session-file)
                  :test #'eq)))
    (signals invalid-plugin-config-value
      (ailh-content:make-content-file-backend-plugin :directory 42))
    (signals invalid-plugin-config-value
      (ailh-content:make-attachment-file-backend-plugin :directory 42))
    (signals invalid-plugin-config-value
      (ailh-session:make-session-file-backend-plugin :directory 42))
    (signals invalid-plugin-config-value
      (ailh-persistence:make-persistence-file-backend-plugin :directory 42)))
  (dolist (factory (list #'ailh-content:make-content-file-backend-plugin
                         #'ailh-content:make-attachment-file-backend-plugin
                         #'ailh-session:make-session-file-backend-plugin
                         #'ailh-persistence:make-persistence-file-backend-plugin))
    (let ((kernel (make-kernel))
          (plugin (funcall factory)))
      (kernel-register-plugin kernel plugin)
      (handler-case
          (progn
            (kernel-start kernel)
            (fail "Expected missing directory failure."))
        (error () t)))))

(test storage-core-plugins-memory-services-lifecycle-and-operations
  (m24-with-temp-dir (directory)
    (let* ((profile (ap401-write-profile directory "ap401-memory.sexp" '(:core-base)))
           (host nil))
      (unwind-protect
           (let* ((fixture (ap401-build-host directory profile))
                  (context (getf fixture :context))
                  (registry (getf fixture :registry))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host)))
                  (report
                    (ailh-boot:bootstrap-activate-plugin-tree host :start t)))
             (is (getf report :ok))
             (dolist (id '(:core/content-store :provider/content-memory
                           :core/attachment-store :provider/attachment-memory
                           :core/session :provider/session-memory
                           :core/persistence :provider/persistence-memory))
               (is (member id (getf report :loaded-plugin-ids) :test #'eq)))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (kernel-service-registry kernel))
                    (content (service-registry-resolve services :content-store))
                    (attachments
                      (service-registry-resolve services :attachment-store))
                    (session-backend
                      (service-registry-resolve services :session-backend))
                    (session-service
                      (service-registry-resolve services :session-persistence))
                    (persistence
                      (service-registry-resolve services :persistence-service)))
               (is (typep content 'ailh-content:memory-content-store))
               (is (eq content (context-get
                                context
                                ailh-content:+content-store-context-key+)))
               (is (eq content (ailh-runtime:runtime-capability-resolve
                                registry :content-store)))
               (is (typep attachments 'ailh-content:attachment-store))
               (is (eq attachments
                       (context-get
                        context
                        ailh-content:+attachment-store-context-key+)))
               (is (eq attachments (ailh-runtime:runtime-capability-resolve
                                    registry :attachment-store)))
               (is (typep session-backend 'ailh-session:memory-session-backend))
               (is (eq session-backend
                       (context-get context
                                    ailh-session:+session-backend-context-key+)))
               (is (typep session-service 'ailh-session:session-service))
               (is (eq session-backend
                       (ailh-session:session-service-backend session-service)))
               (is (eq session-service
                       (context-get context
                                    ailh-session:+session-service-context-key+)))
               (is (typep persistence 'ailh-persistence:persistence-service))
               (is (eq persistence (context-persistence-service context)))
               (is (eq persistence
                       (context-get context +persistence-service-context-key+)))
               (is (eq :memory
                       (getf (ailh-session:session-service-report
                              session-service)
                             :backend-kind)))
               (let ((artifact (content-store-put content "ap401 artifact"
                                                  :kind :artifact)))
                 (is (content-store-exists-p content artifact))
                 (is (string= "ap401 artifact" (content-store-get content artifact)))
                 (is (content-store-delete content artifact))
                 (is (not (content-store-exists-p content artifact))))
               (let* ((bytes (make-array 3 :element-type '(unsigned-byte 8)
                                           :initial-contents '(1 2 3)))
                      (attachment (attachment-store-ingest-bytes
                                   attachments bytes :kind :file :name "a.bin")))
                 (is (attachment-store-exists-p attachments
                                                (attachment-locator attachment)))
                 (is (equalp bytes
                             (attachment-store-get attachments
                                                   (attachment-locator attachment))))
                 (is (= 1 (getf (ailh-content:attachment-store-summary attachments)
                                :count))))
               (let ((handle
                       (ailh-session:session-service-open-handle
                        session-service "ap401-session"
                        :mode :write
                        :metadata (list :title "AP4-01 session")
                        :recover nil)))
                 (unwind-protect
                      (progn
                        (session-handle-append-events
                         handle (ap401-session-events))
                        (session-handle-flush handle))
                   (session-handle-close handle)))
               (is (equal '("ap401-session")
                          (mapcar (lambda (entry) (getf entry :id))
                                  (ailh-session:session-service-query
                                   session-service :id "ap401-session"))))
               (let ((projection
                       (ailh-session:session-service-project
                        session-service "ap401-session")))
                 (is (= 2 (getf projection :message-count))))
               (let* ((replay
                        (ailh-session:session-service-replay-log
                         session-service "ap401-session"))
                      (export-data
                        (ailh-session:session-service-export-data
                         session-service "ap401-session"))
                      (markdown
                        (ailh-session:session-service-export-markdown
                         session-service "ap401-session")))
                 (is (= 2 (conversation-length
                           (session-log-replay-conversation replay))))
                 (is (string= "ap401-session" (getf export-data :id)))
                 (is (= 4 (getf export-data :event-count)))
                 (is (search "AP4-01 session" markdown)))
               (let ((fork (ailh-session:session-service-fork
                            session-service
                            "ap401-session"
                            "ap401-session-fork"
                            :cut-sequence 2
                            :metadata (list :note "forked"))))
                 (unwind-protect
                      (progn
                        (is (string= "ap401-session-fork"
                                     (session-handle-id fork)))
                        (is (equal (list :forked-from "ap401-session"
                                         :fork-sequence 2)
                                   (session-lineage fork))))
                   (session-handle-close fork)))
               (let ((repository
                       (persistence-service-state-repository persistence)))
                 (repository-save
                  repository
                  (make-persistent-record
                   :id "ap401-record" :kind :task
                   :payload (list :status :pending :title "ap401")))
                 (is (repository-exists-p repository "ap401-record"))
                 (is (equal '(:status :pending :title "ap401")
                            (persistent-record-payload
                             (repository-get repository "ap401-record")))))
               (let ((checkpoint
                       (create-checkpoint
                        (ailh-persistence:persistence-service-checkpoint-store persistence)
                        (list :run-id "ap401-run" :event-position 1
                              :payload (list :step 1))
                        :reason "ap401 checkpoint")))
                 (is (not (null checkpoint)))
                 (is (equal "ap401-run" (checkpoint-run-id checkpoint))))
               (is (ap304-diagnostics-data-p sink :service-id :content-store))
               (is (ap304-diagnostics-data-p sink :service-id :attachment-store))
               (is (ap304-diagnostics-data-p sink :service-id :session-persistence))
               (is (ap304-diagnostics-data-p sink :service-id :persistence-service))
               (let ((health (ailh-boot:bootstrap-host-health host)))
                 (is (getf health :ok))
                 (dolist (plugin-health
                          (getf (getf health :kernel-health) :plugins))
                   (is (eq :healthy (getf plugin-health :health))))))
             (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (let ((services (kernel-service-registry kernel)))
                 (dolist (id '(:content-store :content-store-backend
                               :attachment-store :attachment-store-backend
                               :session-persistence :session-backend
                               :session-backend-provider
                               :persistence-service :persistence-backend-provider))
                   (is (null (service-registry-find services id)))))
               (is (not (context-has-p
                         context
                         ailh-content:+content-store-context-key+)))
               (is (not (context-has-p
                         context
                         ailh-content:+attachment-store-context-key+)))
               (is (not (context-has-p
                         context
                         ailh-session:+session-backend-context-key+)))
               (is (not (context-has-p
                         context
                         ailh-session:+session-service-context-key+)))
               (is (not (context-has-p
                         context
                         +persistence-service-context-key+)))
               (is (null (ailh-runtime:runtime-capability-find
                          registry :content-store)))
               (is (null (ailh-runtime:runtime-capability-find
                          registry :attachment-store)))))
        (ap401-shutdown-host host)))))

(test storage-profile-patch-selects-file-providers-and-persists-data
  (m24-with-temp-dir (directory)
    (let* ((profile
             (ap401-write-profile directory "ap401-file.sexp"
                                  '(:core-base)))
           (patch (ap401-file-provider-patch directory))
           (host nil)
           (artifact-id nil)
           (attachment-id nil))
      (unwind-protect
           (progn
             (let* ((fixture (ap401-build-host directory profile (list patch)))
                    (context (getf fixture :context))
                    (registry (getf fixture :registry))
                    (host (setf host (getf fixture :host)))
                    (report
                      (ailh-boot:bootstrap-activate-plugin-tree host :start t)))
               (is (getf report :ok))
               (dolist (id '(:provider/content-file :provider/attachment-file
                             :provider/session-file :provider/persistence-file))
                 (is (member id (getf report :loaded-plugin-ids) :test #'eq)))
               (dolist (id '(:provider/content-memory
                             :provider/attachment-memory
                             :provider/session-memory
                             :provider/persistence-memory))
                 (is (not (member id (getf report :loaded-plugin-ids)
                                  :test #'eq))))
               (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                      (services (kernel-service-registry kernel))
                      (content (service-registry-resolve services :content-store))
                      (attachments
                        (service-registry-resolve services :attachment-store))
                      (session-backend
                        (service-registry-resolve services :session-backend))
                      (session-service
                        (service-registry-resolve services :session-persistence))
                      (persistence
                        (service-registry-resolve services :persistence-service)))
                 (is (typep content 'ailh-content:file-content-store))
                 (is (string= (namestring
                               (uiop:ensure-directory-pathname
                                (truename (merge-pathnames "content/" directory))))
                              (namestring
                               (ailh-content:file-content-store-directory content))))
                 (is (typep attachments 'ailh-content:attachment-store))
                 (is (string= (namestring
                               (uiop:ensure-directory-pathname
                                (truename (merge-pathnames "attachments/" directory))))
                              (namestring (ailh-content:attachment-store-directory attachments))))
                 (is (typep session-backend 'ailh-session:file-session-backend))
                 (is (string= (namestring
                               (uiop:ensure-directory-pathname
                                (truename (merge-pathnames "sessions/" directory))))
                              (namestring
                               (ailh-session:file-session-backend-directory session-backend))))
                 (is (typep session-service 'ailh-session:session-service))
                 (is (eq session-backend
                         (ailh-session:session-service-backend session-service)))
                 (is (typep persistence 'ailh-persistence:persistence-service))
                 (let ((stored
                         (content-store-put content "persisted content")))
                   (setf artifact-id (artifact-id stored))
                   (is (string= "persisted content"
                                (content-store-get content stored))))
                 (let* ((bytes (make-array 4 :element-type '(unsigned-byte 8)
                                             :initial-contents '(9 8 7 6)))
                        (attachment
                          (attachment-store-ingest-bytes
                           attachments bytes :kind :file :name "persisted.bin")))
                   (setf attachment-id (attachment-id attachment)))
                 (let ((handle
                         (ailh-session:session-service-open-handle
                          session-service "ap401-persisted"
                          :mode :write
                          :metadata (list :title "Persisted session")
                          :recover nil)))
                   (unwind-protect
                        (progn
                          (session-handle-append-events
                           handle (ap401-session-events))
                          (session-handle-flush handle))
                     (session-handle-close handle)))
                 (repository-save
                  (persistence-service-state-repository persistence)
                  (make-persistent-record
                   :id "ap401-persisted-record" :kind :task
                   :payload (list :status :pending :title "persisted")))
                 (is (eq content
                         (context-get context
                                      ailh-content:+content-store-context-key+)))
                 (is (eq attachments
                         (context-get context
                                      ailh-content:+attachment-store-context-key+)))
                 (is (eq session-service
                         (context-get context
                                      ailh-session:+session-service-context-key+)))
                 (is (eq persistence (context-persistence-service context)))
                 (is (eq content (ailh-runtime:runtime-capability-resolve
                                  registry :content-store)))
                 (is (eq attachments (ailh-runtime:runtime-capability-resolve
                                      registry :attachment-store)))
                 (is (eq :file
                         (getf (ailh-session:session-service-report
                                session-service)
                               :backend-kind)))
                 (let ((report (ailh-persistence:persistence-service-report
                                persistence)))
                   (is (eq 'ailh-persistence:file-checkpoint-store
                           (getf report :checkpoint-store-type)))
                   (is (eq 'ailh-persistence:file-state-repository
                           (getf report :state-repository-type)))
                   (is (eq 'ailh-persistence:file-outbox-store
                           (getf report :outbox-type)))
                   (is (eq 'ailh-persistence:file-inbox-store
                           (getf report :inbox-type)))
                   (is (eq 'ailh-persistence:file-idempotency-store
                           (getf report :idempotency-store-type)))))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil))
             ;; Reopen a fresh host against the same file-backed providers.
             (let* ((fixture (ap401-build-host directory profile (list patch)))
                    (context (getf fixture :context))
                    (host (setf host (getf fixture :host)))
                    (kernel (ailh-boot:bootstrap-host-kernel host)))
               (ailh-boot:bootstrap-activate-plugin-tree host :start t)
               (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                      (services (kernel-service-registry kernel))
                      (content (service-registry-resolve services :content-store))
                      (attachments
                        (service-registry-resolve services :attachment-store))
                      (session-service
                        (service-registry-resolve services :session-persistence))
                      (persistence
                        (service-registry-resolve services :persistence-service)))
                 (is (string= "persisted content"
                              (content-store-get content artifact-id)))
                 (is (attachment-store-exists-p attachments attachment-id))
                 (is (equal '("ap401-persisted")
                            (mapcar (lambda (entry) (getf entry :id))
                                    (ailh-session:session-service-query
                                     session-service :id "ap401-persisted"))))
                 (is (equal "Persisted session"
                            (getf (first (ailh-session:session-service-query
                                          session-service :id "ap401-persisted"))
                                  :title)))
                 (is (repository-exists-p
                      (persistence-service-state-repository persistence)
                      "ap401-persisted-record")))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (ap304-assert-clean-services
                kernel context (getf fixture :registry))))
        (ap401-shutdown-host host)))))

(test storage-disabled-backend-provider-fails-closed-with-cleanup
  (m24-with-temp-dir (directory)
    (let* ((profile (ap401-write-profile directory "ap401-disabled.sexp"
                                        '(:core-storage)))
           (patch (ap401-write-form
                   directory "ap401-disable-content-provider.sexp"
                   "(:plugins ((:id :provider/content-memory :disabled t)))"))
           (fixture (ap401-build-host directory profile (list patch)))
           (context (getf fixture :context))
           (registry (getf fixture :registry))
           (host (getf fixture :host))
           (condition-seen nil))
      (unwind-protect
           (progn
             (handler-case
                 (progn
                   (ailh-boot:bootstrap-activate-plugin-tree host :start t)
                   (fail "Expected bootstrap fail-fast error."))
               (ailh-boot:bootstrap-fail-fast-error (condition)
                 (setf condition-seen t)
                 (is (eq :bootstrap/disabled-required-plugin
                         (ailh-boot:bootstrap-fail-fast-error-code condition)))
                 (is (some (lambda (issue)
                             (and (eq :provider/content-memory
                                      (getf issue :dependency))
                                  (eq :content-store-backend
                                      (getf issue :service-id))))
                           (ailh-boot:bootstrap-fail-fast-error-issues condition)))))
             (is (not (null condition-seen)))
             (is (eq :failed (ailh-boot:bootstrap-host-state host)))
             (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
               (is (not (kernel-running-p kernel)))
               (is (null (service-registry-find
                          (kernel-service-registry kernel) :content-store)))
               (is (null (service-registry-find
                          (kernel-service-registry kernel)
                          :content-store-backend)))
               (ap304-assert-clean-services kernel context registry)))
        (ap401-shutdown-host host)))))
