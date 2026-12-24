(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defun %service-contract-data ()
  (let ((pathname (merge-pathnames "docs/service-contracts.sexp"
                                   (asdf:system-source-directory "ailh"))))
    (with-open-file (stream pathname
                            :direction :input
                            :external-format :utf-8)
      (let ((*read-eval* nil)
            (*read-suppress* nil))
        (let ((form (read stream nil :eof)))
          (when (eq form :eof)
            (error "Service contract inventory is empty: ~A" pathname))
          (unless (eq (read stream nil :eof) :eof)
            (error "Service contract inventory must contain one form: ~A"
                   pathname))
          form)))))

(defun %service-contract-entry (id)
  (find id (getf (%service-contract-data) :contracts)
        :key (lambda (contract) (getf contract :id))
        :test #'eq))

(defun %service-contract-provider-plugins (entry)
  (or (getf entry :provider-plugins)
      (let ((provider (getf entry :provider-plugin)))
        (and provider (list provider)))))

(defun %service-contract-descriptor-declares-p (descriptor id version)
  (find-if (lambda (contract)
             (and (eq (getf contract :id) id)
                  (equal (getf contract :version) version)))
           (ailh-kernel:plugin-descriptor-service-contracts descriptor)))

(test ap3-service-contract-inventory-matches-runtime-catalog-and-protected
  (let* ((data (%service-contract-data))
         (contracts (getf data :contracts))
         (ids (mapcar (lambda (contract) (getf contract :id)) contracts)))
    (is (eq (getf data :schema) :ailh-service-contract-inventory-v1))
    (is (= 1 (getf data :schema-version)))
    (is (= (length ids) (length (remove-duplicates ids :test #'eq))))
    (dolist (contract contracts)
      (is (member (getf contract :status) '(:active :reserved :planned))
          "contract ~S has a valid status" (getf contract :id))
      (is (member (getf contract :kind)
                  '(:core-service :host-service :reference-service))
          "contract ~S has a valid kind" (getf contract :id))
      (dolist (system (list (getf contract :owner-system)
                            (getf contract :interface-system)))
        (is (find-package (string-upcase system))
            "contract ~S owner/interface system ~A must be a loaded package"
            (getf contract :id) system)))
    (let ((registry (ailh-runtime:make-runtime-capability-registry)))
      (ailh-runtime:register-default-runtime-capabilities registry)
      (dolist (id (ailh-runtime:runtime-capability-ids registry))
        (let* ((definition (ailh-runtime:runtime-capability-find registry id))
               (entry (%service-contract-entry id)))
          (is (not (null entry))
              "runtime capability ~S must have a service contract" id)
          (when entry
            (is (eq (getf entry :status) :active))
            (is (eq (getf entry :kind) :core-service))
            (is (equal (getf entry :contract-version)
                       (ailh-runtime:runtime-capability-contract-version
                        definition)))
            (is (getf entry :provider-plugin))))))
    (let ((catalog (ailh-boot:default-core-plugin-catalog)))
      (dolist (descriptor (ailh-boot:core-plugin-catalog-descriptors catalog))
        (dolist (declared
                  (ailh-kernel:plugin-descriptor-service-contracts descriptor))
          (let* ((id (getf declared :id))
                 (version (getf declared :version))
                 (entry (%service-contract-entry id)))
            (is (not (null entry))
                "descriptor ~S service contract ~S must be inventoried"
                (ailh-kernel:plugin-descriptor-id descriptor) id)
            (when entry
              (is (eq (getf entry :status) :active))
              (is (equal (getf entry :contract-version) version))
              (is (member (ailh-kernel:plugin-descriptor-id descriptor)
                          (%service-contract-provider-plugins entry)
                          :test #'eq)))))
      (dolist (entry contracts)
        (when (and (eq (getf entry :status) :active)
                   (eq (getf entry :kind) :core-service))
          (dolist (provider (%service-contract-provider-plugins entry))
            (let ((descriptor
                    (ailh-boot:core-plugin-catalog-find-descriptor
                     catalog provider)))
              (is (not (null descriptor))
                  "active core service ~S provider plugin ~S must be built in"
                  (getf entry :id) provider)
              (when descriptor
                (is (%service-contract-descriptor-declares-p
                     descriptor
                     (getf entry :id)
                     (getf entry :contract-version)))))))))
    (let ((protected-contracts (ailh-boot:protected-service-contracts)))
      (is (= 23 (length protected-contracts)))
      (dolist (protected protected-contracts)
        (let ((entry (%service-contract-entry (getf protected :id))))
          (is (not (null entry)) "protected service ~S must be inventoried"
              (getf protected :id))
          (when entry
            (is (eq (getf entry :protected) t))
            (is (equal (getf entry :contract-version)
                       (getf protected :contract-version)))
            (is (eq (getf entry :category) (getf protected :category)))
            (is (member (getf protected :permission)
                        (getf entry :permissions) :test #'eq)))))
      (is (= (count-if (lambda (contract) (getf contract :protected))
                       contracts)
             (length protected-contracts))))
    (dolist (mode '(:headless :tui :serve :control :acp :sdk))
      (loop for (id version) on (application-mode-required-services mode) by #'cddr
            do (let ((entry (%service-contract-entry id)))
                 (is (not (null entry))
                     "host service ~S must be inventoried" id)
                 (when entry
                   (is (eq (getf entry :status) :active))
                   (is (eq (getf entry :kind) :host-service))
                   (is (equal (getf entry :contract-version) version))))))
    (let ((hello (%service-contract-entry +greeting-service-id+)))
      (is (not (null hello))
          "hello/greeting reference service must be inventoried")
      (when hello
        (is (eq (getf hello :status) :active))
        (is (eq (getf hello :kind) :reference-service))
        (is (eq (getf hello :provider-plugin) :hello))
        (is (equal (getf hello :contract-version)
                   +greeting-service-contract-version+)))))))

(test ap3-service-contract-boundary-guards-and-docs
  (let ((guard-source (%m29-read-file "scripts/all-plugin-boundary-check.lisp"))
        (inventory-doc (%m29-read-file "docs/service-contract-inventory.md"))
        (system-inventory (%m29-read-file "docs/all-plugin-system-inventory.md"))
        (roadmap (%m29-read-file "docs/all-plugin-architecture-roadmap.md")))
    (dolist (token '("%validate-service-contract-inventory"
                     "docs/service-contracts.sexp"
                     ":service-contract-implementation-boundary"
                     ":service-contract-consumer-interface-boundary"
                     ":service-contract-consumer-implementation-boundary"
                     ":service-contract-consumer-is-implementation"
                     "Service contracts:"
                     "Service contract dependency cycles:"))
      (is (search token guard-source)
          "service contract guard must contain ~A" token))
    (is (search "service-contract-inventory.md" system-inventory))
    (is (search "service-contracts.sexp" inventory-doc))
    (is (search "AP3-01" inventory-doc))
    (is (search "Delivered AP3-01" roadmap))))
