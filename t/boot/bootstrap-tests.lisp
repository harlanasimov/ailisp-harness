(in-package #:ailh-tests)

(in-suite :ailh-boot)

(test bootstrap-profile-resolves-layers-bundles-patches-and-errors
  (m24-with-temp-dir (directory)
    (let* ((parent (merge-pathnames "base.sexp" directory))
           (child (merge-pathnames "profile.sexp" directory))
           (patch (merge-pathnames "patch.sexp" directory))
           (unsafe (merge-pathnames "unsafe.sexp" directory))
           (invalid (merge-pathnames "invalid.sexp" directory)))
      (m24-write-file
       parent
       "(:id \"parent\" :max-turns 8 :approval-policy :ask :context (:context-window 4096))")
      (m24-write-file
       child
       "(:id \"boot\" :extends \"base.sexp\" :composition :tui :max-turns 12 :disabled-bundles (:lsp))")
      (m24-write-file patch "(:max-turns 20 :allow-network-p t)")
      (m24-write-file unsafe "(:id #.(error \"boom\"))")
      (m24-write-file invalid "(:unknown-key 1)")
      (let* ((resolved
               (ailh-boot:compose-bootstrap-profile
                :profile-path child
                :patches (list patch)
                :base-directory directory
                :default-bundles '(:builtin-tools :mcp)
                :schema-domain :profile))
             (effective (ailh-boot:bootstrap-profile-effective resolved))
             (layers (ailh-boot:bootstrap-profile-layers resolved))
             (dump (ailh-boot:bootstrap-profile-dump resolved)))
        (is (ailh-boot:bootstrap-profile-p resolved))
        (is (eq :tui (ailh-boot:bootstrap-profile-name resolved)))
        (is (string= "boot" (getf effective :id)))
        (is (= 20 (getf effective :max-turns)))
        (is (getf effective :allow-network-p))
        (is (equal '(:builtin-tools :mcp) (getf effective :bundles)))
        (is (equal '(:lsp) (getf effective :disabled-bundles)))
        (is (equal '(:defaults :composition :profile-parent-1 :profile
                     :patch-overlay-1)
                   (mapcar #'ailh-config:config-layer-name layers)))
        (is (equal (list (namestring (truename patch)))
                   (getf dump :patches)))
        (is (= 5 (length (getf dump :layers)))))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :profile-path unsafe :base-directory directory
         :schema-domain :profile))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :profile-path invalid :base-directory directory
         :schema-domain :profile))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :composition :missing :base-directory directory
         :schema-domain :profile)))))

(test bootstrap-host-creates-kernel-catalog-boots-and-shuts-down-plugin-tree
  (let* ((directory (asdf:system-relative-pathname "ailh" "examples/plugins/"))
         (host (ailh-boot:make-bootstrap-host
                :plugin-directories (list directory))))
    (is (typep host 'ailh-boot:bootstrap-host))
    (is (typep (ailh-boot:bootstrap-host-context host) 'context))
    (is (typep (ailh-boot:bootstrap-host-kernel host) 'kernel))
    (is (typep (ailh-boot:bootstrap-host-catalog host) 'ailh-kernel:plugin-catalog))
    (is (eq :created (ailh-boot:bootstrap-host-state host)))
    (ailh-boot:bootstrap-load-plugins host)
    (is (eq :plugins-loaded (ailh-boot:bootstrap-host-state host)))
    (let ((tree (ailh-boot:bootstrap-plugin-tree host)))
      (is (find :hello (getf tree :catalog)
                :key (lambda (entry) (getf entry :id))))
      (is (find :hello (getf tree :plugins)
                :key (lambda (entry) (getf entry :id)))))
    (ailh-boot:bootstrap-start host)
    (is (eq :started (ailh-boot:bootstrap-host-state host)))
    (is (eq :running (kernel-state (ailh-boot:bootstrap-host-kernel host))))
    (let* ((tree (ailh-boot:bootstrap-plugin-tree host))
           (hello (find :hello (getf tree :plugins)
                        :key (lambda (entry) (getf entry :id)))))
      (is (equal '(:hello) (getf tree :start-order)))
      (is (eq :started (getf hello :status)))
      (let ((health (ailh-boot:bootstrap-host-health host)))
        (is (eq :started (getf health :bootstrap-state)))
        (is (getf (getf health :kernel-health) :ok))))
    (ailh-boot:bootstrap-shutdown host)
    (is (ailh-boot:bootstrap-shutdown-p host))
    (is (eq :shutdown (ailh-boot:bootstrap-host-state host)))
    (is (eq :stopped (kernel-state (ailh-boot:bootstrap-host-kernel host))))
    (is (eq host (ailh-boot:bootstrap-shutdown host)))
    (signals ailh-boot:bootstrap-state-error
      (ailh-boot:bootstrap-start host))
    (signals ailh-boot:bootstrap-state-error
      (ailh-boot:bootstrap-load-plugins host))))

(test bootstrap-host-launches-registered-modes-with-history-and-rollback
  (let* ((host (ailh-boot:make-bootstrap-host))
         (calls '()))
    (ailh-boot:bootstrap-register-mode
     host :tui
     (lambda (host arguments)
       (push (list :tui host arguments) calls)
       :tui-result))
    (is (ailh-boot:bootstrap-mode-registered-p host :tui))
    (is (eq :tui-result
            (ailh-boot:bootstrap-launch-mode host :tui
                                            :arguments '(:width 80))))
    (is (eq :tui (ailh-boot:bootstrap-host-mode host)))
    (is (equal '(:tui) (ailh-boot:bootstrap-host-mode-history host)))
    (is (eq host (second (first calls))))
    (signals ailh-boot:bootstrap-mode-error
      (ailh-boot:bootstrap-launch-mode host :missing))
    (signals ailh-boot:bootstrap-mode-error
      (ailh-boot:bootstrap-register-mode
       host :tui (lambda (host arguments)
                   (declare (ignore host arguments)))))
    (ailh-boot:bootstrap-register-mode
     host :tui
     (lambda (host arguments)
       (declare (ignore host arguments))
       :replacement)
     :replace t)
    (is (eq :replacement
            (ailh-boot:bootstrap-launch-mode host :tui)))
    (let ((previous (ailh-boot:bootstrap-host-mode host)))
      (signals error
        (ailh-boot:bootstrap-launch-mode
         host :failing
         :launcher (lambda (host arguments)
                     (declare (ignore host arguments))
                     (error "mode failed"))))
      (is (eq previous (ailh-boot:bootstrap-host-mode host))))
    (is (ailh-boot:bootstrap-unregister-mode host :tui))
    (is (not (ailh-boot:bootstrap-mode-registered-p host :tui)))
    (ailh-boot:bootstrap-shutdown host)
    (signals ailh-boot:bootstrap-state-error
      (ailh-boot:bootstrap-launch-mode
       host :tui
       :launcher (lambda (host arguments)
                   (declare (ignore host arguments))
                   :never)))))

(test bootstrap-profile-integration-and-service-mode-launch
  (let* ((profile (make-headless-profile :id "boot-integration"))
         (host (ailh-services:headless-profile-bootstrap-host profile))
         (service (ailh-services:make-profile-application-service profile)))
    (is (typep host 'ailh-boot:bootstrap-host))
    (is (eq (headless-profile-context profile)
            (ailh-boot:bootstrap-host-context host)))
    (is (eq (headless-profile-kernel profile)
            (ailh-boot:bootstrap-host-kernel host)))
    (is (eq host (ailh-services:application-service-bootstrap-host service)))
    (is (eq :headless-result
            (ailh-services:application-service-launch-mode
             service :headless
             :launcher (lambda (boot-host arguments)
                         (declare (ignore boot-host arguments))
                         :headless-result))))
    (is (eq :headless (ailh-boot:bootstrap-host-mode host)))
    (is (equal '(:headless)
               (ailh-boot:bootstrap-host-mode-history host)))
    (ignore-errors (runtime-close (headless-profile-runtime profile)))))
