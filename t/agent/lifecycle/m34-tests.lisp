(in-package #:ailh-tests)

(in-suite :ailh-m34)

(defclass m34-lifecycle-plugin (plugin)
  ((events :initform '() :accessor m34-lifecycle-plugin-events)
   (health :initarg :health :initform :healthy
           :accessor m34-lifecycle-plugin-health)
   (fail-migration-p :initarg :fail-migration-p :initform nil
                     :reader m34-lifecycle-plugin-fail-migration-p)
   (contract-version :initarg :contract-version :initform "2.0"
                     :reader m34-lifecycle-plugin-contract-version)))

(defun make-m34-lifecycle-plugin (id &key (version "0.2.0")
                                           required-dependencies
                                           kernel-min-version kernel-max-version
                                           (health :healthy)
                                           fail-migration-p
                                           (contract-version "2.0"))
  (make-instance 'm34-lifecycle-plugin
                 :id id
                 :name (format nil "M34 lifecycle ~A" id)
                 :version version
                 :required-dependencies required-dependencies
                 :kernel-min-version kernel-min-version
                 :kernel-max-version kernel-max-version
                 :health health
                 :fail-migration-p fail-migration-p
                 :contract-version contract-version))

(defmethod plugin-resolve ((plugin m34-lifecycle-plugin) resolver)
  (declare (ignore resolver))
  (push :resolve (m34-lifecycle-plugin-events plugin))
  t)

(defmethod plugin-initialize ((plugin m34-lifecycle-plugin) context)
  (declare (ignore context))
  (push :initialize (m34-lifecycle-plugin-events plugin))
  plugin)

(defmethod plugin-activate ((plugin m34-lifecycle-plugin) context)
  (push :start (m34-lifecycle-plugin-events plugin))
  (plugin-provide-service :m34-service
                          :contract-version (m34-lifecycle-plugin-contract-version plugin)
                          :value (list :plugin (plugin-id plugin)))
  plugin)

(defmethod plugin-stop ((plugin m34-lifecycle-plugin) context)
  (declare (ignore context))
  (push :stop (m34-lifecycle-plugin-events plugin))
  plugin)

(defmethod plugin-unload ((plugin m34-lifecycle-plugin) context)
  (declare (ignore context))
  (push :dispose (m34-lifecycle-plugin-events plugin))
  plugin)

(defmethod plugin-health ((plugin m34-lifecycle-plugin) context)
  (declare (ignore context))
  (push :health (m34-lifecycle-plugin-events plugin))
  (m34-lifecycle-plugin-health plugin))

(defmethod plugin-migrate ((plugin m34-lifecycle-plugin) from-version context)
  (declare (ignore context))
  (push (list :migrate from-version) (m34-lifecycle-plugin-events plugin))
  (when (m34-lifecycle-plugin-fail-migration-p plugin)
    (error "migration failed"))
  t)

(defmethod plugin-upgrade-instance ((plugin m34-lifecycle-plugin) from-version context)
  (push (list :upgrade from-version) (m34-lifecycle-plugin-events plugin))
  (plugin-migrate plugin from-version context)
  plugin)

(test m34-plugin-manifest-schema-compatibility-and-lifecycle
  ;; Manifest schema validation, compatibility, and bundle reports.
  (session-with-temp-dir (directory)
    (let* ((bundle-dir (merge-pathnames "manifest-bundle/" directory))
           (manifest (merge-pathnames "plugin.sexp" bundle-dir)))
      (ensure-directories-exist bundle-dir)
      (m24-write-file
       manifest
       "(:id :m34-manifest :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :description \"M34 manifest\" :version \"1.2.0\" :kernel-compatibility (:min-version \"0.2.0\" :max-version \"9.0.0\") :manifest-version 2 :dependencies (:required ((:id :core :min-version \"0.2.0\" :max-version \"2.0.0\")) :optional (:extra)) :lifecycle nil :provides (:services ((:id :agent-runtime :version \"1.0\")) :events nil) :consumes (:services nil :events nil) :configuration nil :capabilities nil :permissions nil)")
      (let ((descriptor (load-plugin-descriptor manifest)))
        (is (eq :m34-manifest (plugin-descriptor-id descriptor)))
        (is (string= "1.2.0" (plugin-descriptor-version descriptor)))
        (is (string= "0.2.0" (plugin-descriptor-kernel-min-version descriptor)))
        (is (string= "9.0.0" (plugin-descriptor-kernel-max-version descriptor)))
        (is (= 2 (plugin-descriptor-manifest-version descriptor)))
        (is (equal '(:core) (plugin-descriptor-required-dependencies descriptor)))
        (is (equal '(:extra) (plugin-descriptor-optional-dependencies descriptor)))
        (is (= 1 (length (plugin-descriptor-dependency-requirements descriptor))))
        (is (equal '((:id :agent-runtime :version "1.0"))
                   (plugin-descriptor-provided-services descriptor)))
        (let ((report (plugin-descriptor-compatibility-report descriptor)))
          (is (getf report :ok))
          (is (null (getf report :issues))))
        (let ((bundle (plugin-bundle-report descriptor)))
          (is (getf bundle :ok))
          (is (getf bundle :manifest-present-p)))
        (is (eq descriptor (validate-plugin-bundle descriptor)))
        (is (getf (validate-plugin-descriptor-compatibility descriptor) :ok)))
      ;; Incompatible runtime bounds and manifest versions.
      (let ((too-new (make-plugin-descriptor
                      :id :too-new :system "s" :factory "f"
                      :kernel-min-version "9.0.0" :source manifest)))
        (is (not (getf (plugin-descriptor-compatibility-report too-new) :ok)))
        (signals plugin-compatibility-error
          (validate-plugin-descriptor-compatibility too-new)))
      (let ((too-old (make-plugin-descriptor
                      :id :too-old :system "s" :factory "f"
                      :kernel-max-version "0.0.1" :source manifest)))
        (signals plugin-compatibility-error
          (validate-plugin-descriptor-compatibility too-old)))
      (let ((future (make-plugin-descriptor
                     :id :future :system "s" :factory "f"
                     :manifest-version 99 :source manifest)))
        (is (not (getf (plugin-descriptor-compatibility-report future) :ok)))
        (signals plugin-compatibility-error
          (validate-plugin-descriptor-compatibility future)))
      (let ((missing-bundle (make-plugin-descriptor
                             :id :missing-bundle :system "s" :factory "f"
                             :source (merge-pathnames "missing/plugin.sexp"
                                                      directory))))
        (is (not (getf (plugin-bundle-report missing-bundle) :ok)))
        (signals plugin-compatibility-error
          (validate-plugin-bundle missing-bundle)))
      ;; Malformed manifests are rejected with INVALID-PLUGIN-DESCRIPTOR.
      (flet ((bad-manifest (content)
               (let ((path (merge-pathnames "bad.sexp" directory)))
                 (m24-write-file path content)
                 (signals invalid-plugin-descriptor
                   (load-plugin-descriptor path)))))
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :version \"x.y\")")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :kernel-compatibility (:min-version \"2.0.0\" :max-version \"1.0.0\"))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :dependencies (:required 42))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :dependencies (:required ((:id :core :min-version \"1.0.0\" :max-version \"0.5.0\"))))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :provides (:services ((:id :svc))))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :provides (:services ((:id :svc :version 1))))")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :manifest-version 0)")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :unknown-key t)")
        (bad-manifest "(:id :x :system \"s\" :factory \"f\" :depends-on (:core))"))
      ;; Catalog load rejects an incompatible descriptor before loading.
      (let* ((descriptor (make-plugin-descriptor
                          :id :incompatible-load
                          :system "ailh-plugin-hello"
                          :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
                          :kernel-min-version "9.0.0"))
             (catalog (make-plugin-catalog :descriptors (list descriptor))))
        (signals plugin-compatibility-error
          (catalog-load-plugin catalog :incompatible-load)))))
  ;; Explicit plugin lifecycle operations.
  (let* ((kernel (make-kernel))
         (plugin (make-m34-lifecycle-plugin :m34-lifecycle :version "0.2.0"))
         (plan nil))
    (is (eq plugin (kernel-register-plugin kernel plugin)))
    (is (eq :registered (plugin-state plugin)))
    (setf plan (kernel-resolve-plugin kernel plugin))
    (is (getf plan :ok))
    (is (eq :resolved (plugin-state plugin)))
    (is (equal '(:resolve) (m34-lifecycle-plugin-events plugin)))
    (is (eq kernel (kernel-start kernel)))
    (is (eq :activated (plugin-state plugin)))
    (let ((service (service-registry-find (kernel-service-registry kernel)
                                          :m34-service)))
      (is (not (null service)))
      (is (string= "2.0" (service-definition-contract-version service)))
      (is (equal (list :plugin :m34-lifecycle)
                 (service-definition-value service))))
    (let ((health (kernel-health-check kernel :m34-lifecycle)))
      (is (getf health :ok))
      (is (eq :healthy (getf (first (getf health :plugins)) :health))))
    (setf (m34-lifecycle-plugin-health plugin) :degraded)
    (let ((health (kernel-health-check kernel)))
      (is (not (getf health :ok)))
      (is (eq :degraded (getf (first (getf health :plugins)) :health))))
    ;; Dependency protection prevents disposing a required plugin early.
    (let ((dependent (make-m34-lifecycle-plugin :m34-dependent
                                               :required-dependencies '(:m34-lifecycle))))
      (kernel-register-plugin kernel dependent)
      (signals plugin-has-dependents
        (kernel-unload-plugin kernel :m34-lifecycle))
      (kernel-unload-plugin kernel :m34-dependent))
    (is (eq plugin (kernel-unload-plugin kernel :m34-lifecycle)))
    (is (eq :unloaded (plugin-state plugin)))
    (is (null (kernel-find-plugin kernel :m34-lifecycle)))
    (is (member :stop (m34-lifecycle-plugin-events plugin)))
    (is (member :dispose (m34-lifecycle-plugin-events plugin)))
    (is (null (service-registry-find (kernel-service-registry kernel)
                                     :m34-service))))
  ;; Kernel health isolates plugin errors and runtime incompatibility.
  (let* ((kernel (make-kernel))
         (bad (make-m34-lifecycle-plugin :m34-bad :health :unhealthy)))
    (kernel-register-plugin kernel bad)
    (kernel-start kernel)
    (is (not (getf (kernel-health-check kernel :m34-bad) :ok)))
    (let ((incompatible (make-m34-lifecycle-plugin :m34-incompatible
                                                  :kernel-min-version "9.0.0")))
      (kernel-register-plugin kernel incompatible)
      (signals plugin-compatibility-error
        (kernel-resolve-plugin kernel incompatible))
      (is (eq :failed (plugin-state incompatible)))))
  ;; Upgrade with migration and transactional replacement.
  (let* ((kernel (make-kernel))
         (old (make-m34-lifecycle-plugin :m34-upgrade :version "0.2.0"))
         (new (make-m34-lifecycle-plugin :m34-upgrade :version "0.3.0"))
         (downgrade (make-m34-lifecycle-plugin :m34-upgrade :version "0.0.5"))
         (broken (make-m34-lifecycle-plugin :m34-upgrade :version "0.3.0"
                                           :fail-migration-p t)))
    (kernel-register-plugin kernel old)
    (kernel-start kernel)
    (is (eq :activated (plugin-state old)))
    (signals plugin-upgrade-error
      (kernel-upgrade-plugin kernel :m34-upgrade downgrade))
    (signals plugin-upgrade-error
      (kernel-upgrade-plugin kernel :m34-upgrade broken))
    (is (eq old (kernel-find-plugin kernel :m34-upgrade)))
    (is (eq :activated (plugin-state old)))
    (is (eq new (kernel-upgrade-plugin kernel :m34-upgrade new
                                                        :from-version "0.2.0")))
    (is (eq new (kernel-find-plugin kernel :m34-upgrade)))
    (is (eq :activated (plugin-state new)))
    (is (eq :unloaded (plugin-state old)))
    (is (member '(:upgrade "0.2.0") (m34-lifecycle-plugin-events new) :test #'equal))
    (is (member '(:migrate "0.2.0") (m34-lifecycle-plugin-events new) :test #'equal))
    (is (null (find :failed (kernel-plugins kernel))))))

(test m34-store-upgrade-and-descriptor-metadata
  ;; Management store upgrade and descriptor metadata in WHY.
  (session-with-temp-dir (directory)
    (let* ((store (make-plugin-store :directory (merge-pathnames "store/" directory)))
           (v1-dir (merge-pathnames "v1/" directory))
           (v2-dir (merge-pathnames "v2/" directory)))
      (ensure-directories-exist v1-dir)
      (ensure-directories-exist v2-dir)
      (m24-write-file
       (merge-pathnames "plugin.sexp" v1-dir)
       "(:id :m34-store :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :description \"Store plugin\" :version \"0.2.0\")")
      (m24-write-file
       (merge-pathnames "plugin.sexp" v2-dir)
       "(:id :m34-store :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :description \"Store plugin\" :version \"0.3.0\")")
      (let ((descriptor (plugin-install store v1-dir)))
        (is (string= "0.2.0" (plugin-descriptor-version descriptor)))
        (let ((why (plugin-why store :m34-store)))
          (is (string= "0.2.0" (getf why :descriptor-version)))
          (is (getf (getf why :compatibility) :ok))
          (is (getf (getf why :bundle) :ok))))
      (let ((result (plugin-store-upgrade store :m34-store v2-dir)))
        (is (getf result :upgraded-p))
        (is (string= "0.2.0" (getf result :from-version)))
        (is (string= "0.3.0" (getf result :to-version)))
        (is (string= "0.3.0"
                     (plugin-descriptor-version
                      (plugin-store-find-descriptor store :m34-store)))))
      (signals plugin-store-error
        (plugin-store-upgrade store :m34-store v1-dir))
      (is (string= "0.3.0"
                   (plugin-descriptor-version
                    (plugin-store-find-descriptor store :m34-store)))))))
