(in-package #:ailh-tests)

(in-suite :ailh-orchestration)

(defmacro rfc0022-with-temp-dir ((directory) &body body)
  (let ((path (gensym "PATH")))
    `(let* ((,path (merge-pathnames
                    (format nil "ailisp-rfc0022-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname
                     (uiop:temporary-directory)))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname
                               (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,path))
            :validate t :if-does-not-exist :ignore))))))

(defun rfc0022-write-file (path content)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (write-string content stream))
  path)

(defun rfc0022-skill-descriptor (id version &key (tools nil) (category :research))
  (format nil "~S"
          (append (list :id id :version version :description "Research topic."
                        :category category :instructions "Verify sources."
                        :tools tools
                        :constraints (list :require-source-verification t))
                  (when (eq id :web-research)
                    (list :tags '(:research :verification))))))

(defun rfc0022-package (id version &key (skill-id :web-research)
                                        (skill-version "1.0.0")
                                        (publisher-id "org.example")
                                        (dependencies nil)
                                        (security nil)
                                        (extra-files nil))
  (let* ((skill-path (if skill-id
                         (format nil "skills/~A/skill.sexp"
                                 (string-downcase (symbol-name skill-id)))
                         "README.txt"))
         (files
           (append
            (when skill-id
              (list (cons skill-path
                          (rfc0022-skill-descriptor
                           skill-id skill-version
                           :tools '(web-search)))))
            extra-files))
         (contents (mapcar #'car files))
         (manifest
           (ailh-skills:make-skill-package-manifest
            :package-id id :version version :publisher-id publisher-id
            :skills (when skill-id (list skill-id))
            :contents contents
            :dependencies dependencies
            :security security))
         (package (ailh-skills:make-skill-package
                   :manifest manifest :files files)))
    (ailh-skills:sign-skill-package package "publisher-secret" :key-id "k1")))

(defun rfc0022-marketplace (&key (packages nil))
  (ailh-skills:make-marketplace
   :name "private-test-marketplace" :kind :private
   :publishers
   (list (ailh-skills:make-capability-publisher
          :id "org.example" :name "Example Org"
          :keys '((:key-id "k1" :key "publisher-secret"))
          :trust-level :publisher-verified))
   :packages packages))

(test rfc0022-skill-model-lifecycle-and-versioning
  (let* ((skill (ailh-skills:define-skill web-research
                  (:version "1.2.0")
                  (:description "Research topics using reliable sources")
                  (:category :research :information-retrieval)
                  (:inputs ((topic :type string :required t)
                            (depth :type keyword :default :normal)))
                  (:outputs ((report :type artifact-reference)))
                  (:instructions "Identify authoritative sources."
                                 "Verify important claims.")
                  (:tools (web-search document-fetch))
                  (:workflow research-and-verify)
                  (:constraints (:require-source-verification t))
                  (:metadata (:owner "team"))))
         (v2 (ailh-skills:make-skill :id :web-research :version "1.3.0"
                                     :category :research
                                     :instructions "Updated instructions."))
         (registry (ailh-skills:make-skill-registry :skills (list skill))))
    (is (string= "1.2.0" (ailh-skills:skill-version skill)))
    (is (eq :active (ailh-skills:skill-status skill)))
    (is (eq :research (ailh-skills:skill-category skill)))
    (is (member :information-retrieval (ailh-skills:skill-categories skill)))
    (is (string= "topic" (string-downcase
                          (symbol-name (getf (first (ailh-skills:skill-input-schema
                                                     skill)) :name)))))
    (is (equal '(:web-search :document-fetch)
               (ailh-skills:skill-tool-references skill)))
    (is (equal '(:research-and-verify)
               (ailh-skills:skill-workflow-references skill)))
    (is (getf (ailh-skills:skill-constraints skill)
              :require-source-verification))
    (is (search "Verify important claims." (ailh-skills:skill-instructions skill)))
    (signals ailh-skills:duplicate-skill
      (ailh-skills:skill-registry-register
       registry (ailh-skills:make-skill :id :web-research
                                        :version "1.2.0"
                                        :instructions "Duplicate.")))
    (ailh-skills:skill-registry-register registry v2)
    (is (eq v2 (ailh-skills:skill-registry-find registry :web-research)))
    (is (eq skill (ailh-skills:skill-registry-find
                   registry :web-research :version "1.2.0")))
    (is (= 1 (length (ailh-skills:list-skills registry :category :research))))
    (let ((lifecycle (ailh-skills:make-skill
                      :id :lifecycle-skill :version "1.0.0"
                      :status :registered :instructions "Lifecycle.")))
      (let ((lifecycle-registry
              (ailh-skills:make-skill-registry :skills (list lifecycle))))
        (ailh-skills:activate-skill lifecycle-registry lifecycle)
        (is (eq :active (ailh-skills:skill-status lifecycle)))
        (ailh-skills:deactivate-skill lifecycle-registry lifecycle :reason "paused")
        (is (eq :disabled (ailh-skills:skill-status lifecycle)))
        (signals ailh-skills:invalid-skill
          (ailh-skills:revoke-skill lifecycle-registry :lifecycle-skill))
        (ailh-skills:revoke-skill lifecycle-registry :lifecycle-skill
                                  :reason "security advisory")
        (is (eq :revoked (ailh-skills:skill-status lifecycle)))
        (is (string= "security advisory"
                     (ailh-skills:skill-status-reason lifecycle)))))
  (is (ailh-skills:version-satisfies-p "1.4.2" "^1.2.0"))
  (is (not (ailh-skills:version-satisfies-p "2.0.0" "^1.2.0")))
  (is (ailh-skills:version-satisfies-p "1.5.0" ">=1.0.0 <2.0.0"))
  (is (eq :less (ailh-skills:version-compare "1.2.0" "1.3.0")))
  (is (string= "2CF24DBA5FB0A30E26E83B2AC5B9E29E1B161E5C1FA7425E73043362938B9824"
               (string-upcase (ailh-skills:sha256-hex "hello"))))))

(test rfc0022-skill-discovery-selection-and-context
  (let* ((research (ailh-skills:define-skill web-research
                     (:description "Research reliable sources")
                     (:category :research)
                     (:tags (:research :sources))
                     (:instructions "Verify claims carefully.")
                     (:tools (web-search))))
         (debug (ailh-skills:make-skill
                 :id :debug-skill :version "1.0.0"
                 :description "Debug failures"
                 :category :debugging
                 :keywords '(:debug :trace)
                 :instructions "Trace failures."
                 :tools '(:read-file)))
         (incompatible (ailh-skills:make-skill
                        :id :legacy-skill :version "1.0.0"
                        :instructions "Legacy."
                        :requirements '(:runtime ">=99.0.0")))
         (registry (ailh-skills:make-skill-registry
                    :skills (list research debug incompatible)))
         (request (ailh-skills:make-skill-selection-request
                   :query "research" :required-tools '(:web-search)
                   :available-tools '(:web-search)
                   :available-workflows '(:research-and-verify)))
         (fit (ailh-skills:evaluate-skill-fit nil research request))
         (compat (ailh-skills:validate-skill-compatibility
                  nil incompatible '(:runtime-version "0.6.0")))
         (requirements (ailh-skills:resolve-skill-requirements
                        nil research '(:available-tools (:other-tool)))))
    (is (ailh-skills:skill-selection-result-compatible-p fit))
    (is (ailh-skills:skill-selection-result-requirements-met-p fit))
    (is (plusp (ailh-skills:skill-selection-result-score fit)))
    (is (eq :web-research
            (ailh-skills:skill-selection-result-skill-id fit)))
    (is (not (getf compat :compatible-p)))
    (is (not (getf requirements :feasible-p)))
    (is (equal '(:web-search) (getf requirements :missing-tools)))
    (let ((results (ailh-skills:discover-skills
                    registry
                    (ailh-skills:make-skill-discovery-request
                     :query "research"
                     :available-tools '(:web-search)
                     :runtime-version "0.6.0"))))
      (is (= 1 (length results)))
      (is (eq :web-research
              (ailh-skills:skill-selection-result-skill-id (first results))))
      (is (eq debug
              (ailh-skills:skill-selection-result-skill
               (first (ailh-skills:discover-skills
                       registry
                       (ailh-skills:make-skill-discovery-request
                        :query "debug")))))))
    (let ((catalog (ailh-skills:make-skill-catalog)))
      (ailh-skills:skill-registry-register
       (ailh-skills:skill-catalog-registry catalog) research)
      (multiple-value-bind (results status)
          (ailh-skills:skill-catalog-select
           catalog
           (ailh-skills:make-skill-selection-request
            :query "research" :available-tools '(:web-search))
           nil)
        (is (eq :ok status))
        (is (= 1 (length results))))
      (multiple-value-bind (results status)
          (ailh-skills:skill-catalog-select
           catalog (ailh-skills:make-skill-selection-request :query "unrelated")
           nil)
        (is (null results))
        (is (eq :no-compatible-capability status)))
      (let ((context (ailh-skills:skill-catalog-load
                      catalog :web-research :budget 20
                      :context '(:available-tools (:web-search)))))
        (is (typep context 'ailh-skills:skill-context))
        (is (ailh-skills:skill-context-untrusted-p context))
        (is (ailh-skills:skill-context-truncated-p context))
        (is (<= (length (ailh-skills:skill-context-instructions context))
                (+ 20 40)))
        (is (search "[UNTRUSTED-SKILL-CONTENT]"
                    (ailh-skills:render-skill-context context)))
        (is (search "[skill-source:"
                    (ailh-skills:render-skill-context context))))
      (signals ailh-skills:skill-requirements-unmet
        (ailh-skills:skill-catalog-load
         catalog :web-research :context '(:available-tools (:other-tool))))
      (let ((inactive (ailh-skills:make-skill
                       :id :inactive-skill :status :disabled
                       :instructions "Disabled.")))
        (ailh-skills:skill-registry-register
         (ailh-skills:skill-catalog-registry catalog) inactive)
        (signals ailh-skills:skill-not-active
          (ailh-skills:skill-catalog-load catalog :inactive-skill))))))

(test rfc0022-capability-composition-and-lock
  (let* ((bundle (ailh-skills:define-capability-bundle software-research
                  (:version "1.0.0")
                  (:skills web-research source-verification)
                  (:tools web-search document-fetch)
                  (:workflows research-and-verify)
                  (:constraints (:max-concurrency 3)
                                (:require-human-review :before-publication))))
         (requirement (ailh-skills:make-capability-requirement
                       :id :network :kind :capability
                       :permissions '(:network-access)
                       :capabilities '(:public-web)))
         (composition
           (ailh-skills:compose-capabilities
            nil (list bundle requirement)
            (list :composition-id :software-research-composition
                  :version "1.0.0")))
         (validation (ailh-skills:validate-capability-composition nil composition nil))
         (lock (ailh-skills:resolve-capability-dependencies nil composition nil)))
    (is (equal '(:web-research :source-verification)
               (ailh-skills:bundle-skills bundle)))
    (is (= 3 (getf (ailh-skills:bundle-constraints bundle) :max-concurrency)))
    (is (getf validation :valid-p))
    (is (typep lock 'ailh-skills:capability-dependency-lock))
    (is (stringp (ailh-skills:capability-lock-hash lock)))
    (is (member :network
                (mapcar #'ailh-skills:capability-requirement-id
                        (ailh-skills:capability-composition-requirements
                         composition))))
    (let ((built (ailh-skills:build-capability-bundle
                  nil composition (list :available-skills
                                        '(:web-research :source-verification)
                                        :available-tools
                                        '(:web-search :document-fetch)
                                        :available-workflows
                                        '(:research-and-verify)
                                        :available-capabilities '(:public-web)
                                        :delegated-permissions '(:network-access)
                                        :delegated-capabilities '(:public-web)))))
      (is (eq :software-research-composition
              (ailh-skills:bundle-id built)))
      (is (stringp (getf (ailh-skills:bundle-metadata built)
                         :dependency-lock))))
    (let ((expansion (ailh-skills:validate-capability-composition
                      nil composition
                      (list :delegated-permissions '(:filesystem-read)
                            :delegated-capabilities '(:public-web)))))
      (is (not (getf expansion :valid-p)))
      (is (getf expansion :permission-expansion-p)))
    (let ((graph (ailh-skills:make-capability-graph)))
      (ailh-skills:capability-graph-add-node graph '(:id :a))
      (ailh-skills:capability-graph-add-node graph '(:id :b))
      (ailh-skills:capability-graph-add-edge graph '(:from :a :to :b))
      (is (not (ailh-skills:capability-graph-circular-p graph)))
      (ailh-skills:capability-graph-add-edge graph '(:from :b :to :a))
      (is (ailh-skills:capability-graph-circular-p graph)))
    (signals ailh-skills:capability-permission-expansion
      (ailh-skills:build-capability-bundle
       nil composition (list :delegated-permissions nil
                             :delegated-capabilities nil)))
    (signals ailh-skills:capability-dependency-conflict
      (ailh-skills:compose-capabilities
       nil
       (list (list :kind :tool :id :web-search :version "1.0.0")
             (list :kind :tool :id :web-search :version "2.0.0"))))
    (let* ((first (ailh-skills:capability-dependency-lock-data lock))
           (second (ailh-skills:capability-dependency-lock-data
                    (ailh-skills:resolve-capability-dependencies
                     nil composition nil))))
      (is (equal first second)))))

(test rfc0022-package-integrity-signing-marketplace
  (rfc0022-with-temp-dir (directory)
    (let* ((package (rfc0022-package "org.example.web-research" "1.2.0"))
           (manifest (ailh-skills:skill-package-manifest package)))
      (is (ailh-skills:skill-package-integrity-valid-p package))
      (is (string= "org.example.web-research"
                   (ailh-skills:package-manifest-id manifest)))
      (is (equal '(:web-research)
                 (mapcar #'ailh-skills:skill-id
                         (list (ailh-skills:make-skill
                                :id :web-research
                                :instructions "x")))))
      (signals ailh-skills:package-signature-invalid
        (ailh-skills:verify-package-signature
         (ailh-skills:make-skill-package
          :manifest manifest
          :files (ailh-skills:skill-package-files package))))
      (signals ailh-skills:package-integrity-failed
        (ailh-skills:verify-skill-package-integrity
         (ailh-skills:make-skill-package
          :manifest manifest
          :files (ailh-skills:skill-package-files package)
          :content-hash "0000000000000000000000000000000000000000000000000000000000000000"
          :manifest-hash (ailh-skills:skill-package-manifest-hash package)))
        )
      (let ((marketplace (rfc0022-marketplace)))
        (let ((entry (ailh-skills:publish-package marketplace package)))
          (is (member (ailh-skills:marketplace-entry-trust-level entry)
                      '(:publisher-verified :reviewed)))
          (is (eq entry (ailh-skills:find-marketplace-package
                         marketplace "org.example.web-research"
                         :version "^1.0.0")))
          (is (= 1 (length (ailh-skills:search-marketplace
                            marketplace :query "research"))))
          (let ((downloaded (ailh-skills:download-package
                             marketplace "org.example.web-research")))
            (is (eq package downloaded))))
        (signals ailh-skills:invalid-skill-package
          (ailh-skills:publish-package
           marketplace
           (rfc0022-package "org.example.web-research" "1.2.0"
                            :skill-version "1.2.0")))
        (ailh-skills:revoke-package marketplace "org.example.web-research"
                                    :version "1.2.0" :reason "malicious update")
        (is (ailh-skills:marketplace-package-revoked-p
             marketplace "org.example.web-research" :version "1.2.0"))
        (signals ailh-skills:package-revoked
          (ailh-skills:download-package
           marketplace "org.example.web-research" :version "1.2.0"))))
    ;; Path traversal and local package loading.
    (let* ((root (merge-pathnames "pkg/" directory))
           (descriptor-path (merge-pathnames
                             "skills/web-research/skill.sexp" root)))
      (rfc0022-write-file
       (merge-pathnames "package.sexp" root)
       (format nil "~S"
               (list :id "org.example.local" :version "1.0.0"
                     :publisher-id "org.example"
                     :skills '(:web-research)
                     :contents '("skills/web-research/skill.sexp"))))
      (rfc0022-write-file descriptor-path
                          (rfc0022-skill-descriptor :web-research "1.0.0"))
      (let ((loaded (ailh-skills:load-skill-package-directory root)))
        (is (string= "org.example.local"
                     (ailh-skills:package-manifest-id
                      (ailh-skills:skill-package-manifest loaded))))
        (is (ailh-skills:skill-package-integrity-valid-p loaded)))
      (let ((bad-root (merge-pathnames "bad/" directory)))
        (rfc0022-write-file
         (merge-pathnames "package.sexp" bad-root)
         (format nil "~S"
                 (list :id "org.example.bad" :version "1.0.0"
                       :contents '("../outside.txt"))))
        (signals ailh-skills:invalid-skill-package
          (ailh-skills:load-skill-package-directory bad-root))))
    (let* ((market-root (merge-pathnames "market/" directory))
           (pkg-root (merge-pathnames "pkg/" market-root)))
      (rfc0022-write-file
       (merge-pathnames "package.sexp" pkg-root)
       (format nil "~S"
               (list :id "org.example.market" :version "1.0.0"
                     :publisher-id "org.example"
                     :skills '(:web-research)
                     :contents '("skills/web-research/skill.sexp"))))
      (rfc0022-write-file
       (merge-pathnames "skills/web-research/skill.sexp" pkg-root)
       (rfc0022-skill-descriptor :web-research "1.0.0"))
      (rfc0022-write-file
       (merge-pathnames "marketplace.sexp" market-root)
       (format nil "~S"
               (list :publishers
                     (list (list :id "org.example"
                                 :keys '((:key-id "k1" :key "publisher-secret"))
                                 :trust-level :publisher-verified))
                     :packages '("pkg"))))
      (let ((marketplace (ailh-skills:load-marketplace-directory market-root)))
        (is (= 1 (length (ailh-skills:marketplace-entries marketplace))))
        (is (string= "org.example.market"
                     (ailh-skills:marketplace-entry-package-id
                      (first (ailh-skills:search-marketplace
                              marketplace :query "market")))))))))

(test rfc0022-package-manager-guarded-lifecycle
  (let* ((package (rfc0022-package "org.example.web-research" "1.2.0"))
         (marketplace (rfc0022-marketplace :packages (list package)))
         (skill-registry (ailh-skills:make-skill-registry))
         (tool-registry (make-tool-registry))
         (tool-file (format nil "~S"
                            (list :id :web-search :version "1.0.0"
                                  :description "Search.")))
         (tool-package
           (rfc0022-package
            "org.example.tool" "1.0.0" :skill-id nil
            :extra-files (list (cons "tools/web-search.sexp" tool-file))))
         (artifact-service
           (ailh-content:make-artifact-service
            :content-store (ailh-content:make-memory-content-store)))
         (events '())
         (packager
           (ailh-skills:make-skill-packager
            :marketplace marketplace
            :registry skill-registry
            :tool-registry tool-registry
            :artifact-service artifact-service
            :event-sink (lambda (event-type data)
                          (push (list event-type data) events)))))
    (ailh-skills:publish-package marketplace tool-package)
    (let ((installation
            (ailh-skills:skill-packager-install packager package)))
      (is (eq :registered (ailh-skills:installation-status installation)))
      (is (eq :web-research
              (ailh-skills:skill-id
               (ailh-skills:skill-registry-find skill-registry :web-research))))
      (is (stringp (ailh-skills:installation-artifact-reference installation)))
      (is (member :skill/package-installed events :key #'first :test #'eq))
      (is (eq installation
              (ailh-skills:install-package packager package)))
      (ailh-skills:activate-package packager installation)
      (is (eq :activated (ailh-skills:installation-status installation)))
      (let ((tool-installation
              (ailh-skills:skill-packager-install packager tool-package)))
        (is (eq :web-search
                (ailh-tools:tool-definition-id
                 (ailh-tools:tool-registry-find tool-registry :web-search))))
        (ailh-skills:uninstall-package
         packager "org.example.tool" :version "1.0.0")
        (is (eq :uninstalled
                (ailh-skills:installation-status tool-installation)))
        (is (null (ailh-tools:tool-registry-find tool-registry :web-search))))
      (ailh-skills:skill-packager-uninstall
       packager "org.example.web-research")
      (is (eq :uninstalled (ailh-skills:installation-status installation)))
      (is (null (ailh-skills:skill-registry-find skill-registry
                                                 :web-research))))
    ;; Unsigned package is denied by default.
    (let* ((unsigned-package
             (let* ((base (rfc0022-package "org.example.unsigned" "1.0.0"))
                    (manifest (ailh-skills:skill-package-manifest base)))
               (ailh-skills:make-skill-package
                :manifest manifest
                :files (ailh-skills:skill-package-files base))))
           (unsigned-market (rfc0022-marketplace
                             :packages (list unsigned-package)))
           (unsigned-packager (ailh-skills:make-skill-packager
                               :marketplace unsigned-market
                               :registry (ailh-skills:make-skill-registry))))
      (signals ailh-skills:package-signature-invalid
        (ailh-skills:install-package unsigned-packager unsigned-package)))
    ;; Executable package requires explicit approval (fail closed).
    (let* ((executable
             (rfc0022-package
              "org.example.executable" "1.0.0"
              :skill-id :exec-skill
              :security '(:executable-p t)
              :extra-files (list (cons "scripts/run.sh" "#!/bin/sh\necho hi\n"))))
           (exec-market (rfc0022-marketplace :packages (list executable)))
           (exec-registry (ailh-skills:make-skill-registry))
           (exec-packager (ailh-skills:make-skill-packager
                           :marketplace exec-market :registry exec-registry)))
      (signals ailh-skills:package-authorization-denied
        (ailh-skills:install-package exec-packager executable))
      (is (eq :registered
              (ailh-skills:installation-status
               (ailh-skills:install-package exec-packager executable
                                            :approval t))))
      (is (not (null (ailh-skills:skill-registry-find
                      exec-registry :exec-skill))))
      (signals ailh-skills:package-authorization-denied
        (ailh-skills:install-package
         (ailh-skills:make-skill-packager
          :marketplace exec-market :registry (ailh-skills:make-skill-registry)
          :authorization-hook (lambda (request context)
                                (declare (ignore request context)) nil))
         executable :approval t)))
    ;; Dependency conflict blocks uninstall; update retains old version.
    (let* ((base (rfc0022-package "org.example.base" "1.0.0"
                                   :skill-id :base-skill))
           (app (rfc0022-package
                 "org.example.app" "1.0.0" :skill-id :app-skill
                 :dependencies (list :plugins
                                     (list (list "org.example.base"
                                                 "^1.0.0")))))
           (newer (rfc0022-package "org.example.base" "1.0.1"
                                   :skill-id :base-skill
                                   :skill-version "1.0.1"))
           (market (rfc0022-marketplace
                    :packages (list base app)))
           (registry (ailh-skills:make-skill-registry))
           (pkgr (ailh-skills:make-skill-packager
                  :marketplace market :registry registry)))
      (let ((base-installation (ailh-skills:install-package pkgr base))
            (app-installation (ailh-skills:install-package pkgr app)))
        (declare (ignore app-installation))
        (signals ailh-skills:package-dependency-conflict
          (ailh-skills:uninstall-package
           pkgr "org.example.base" :version "1.0.0"))
        (ailh-skills:publish-package market newer)
        (let ((updated (ailh-skills:update-package
                        pkgr "org.example.base" :version "1.0.1")))
          (is (string= "1.0.1" (ailh-skills:installation-version updated)))
          (is (eq :registered (ailh-skills:installation-status updated)))
          (is (eq :superseded
                  (ailh-skills:installation-status base-installation)))
          (is (not (null (ailh-skills:skill-registry-find
                          registry :base-skill :version "1.0.1")))))))))

(test rfc0022-dsl-persistence-and-data-roundtrips
  (let* ((skill (ailh-skills:define-skill data-skill
                  (:version "1.1.0")
                  (:description "Data skill")
                  (:instructions "Use data carefully.")
                  (:requirements (:runtime ">=0.1.0"))
                  (:package-id "org.example.data")))
         (roundtrip (ailh-skills:skill-from-data
                     (ailh-skills:skill-to-data skill)))
         (bundle (ailh-skills:define-capability-bundle data-bundle
                   (:version "1.0.0")
                   (:skills data-skill)
                   (:constraints (:max-concurrency 1))))
         (bundle-roundtrip (ailh-skills:capability-bundle-from-data
                            (ailh-skills:capability-bundle-data bundle)))
         (manifest (ailh-skills:define-skill-package data-package
                     (:id "org.example.data")
                     (:version "1.1.0")
                     (:publisher "org.example")
                     (:skills data-skill)
                     (:dependencies
                      (:plugins ("ailh-harness.web-provider" "^1.0.0")))
                     (:tests data-skill-test-suite))))
    (is (string= "1.1.0" (ailh-skills:skill-version roundtrip)))
    (is (equal (ailh-skills:skill-requirements skill)
               (ailh-skills:skill-requirements roundtrip)))
    (is (string= "org.example.data" (ailh-skills:skill-package-id roundtrip)))
    (is (string= "data-bundle" (string-downcase
                                (symbol-name (ailh-skills:bundle-id
                                              bundle-roundtrip)))))
    (is (= 1 (getf (ailh-skills:bundle-constraints bundle-roundtrip)
                   :max-concurrency)))
    (is (string= "org.example.data"
                 (ailh-skills:package-manifest-id manifest)))
    (is (string= "org.example"
                 (ailh-skills:package-manifest-publisher-id manifest)))
    (is (equal '(:data-skill) (ailh-skills:package-manifest-skills manifest)))
    (is (equal '("DATA-SKILL-TEST-SUITE")
               (mapcar #'symbol-name
                       (ailh-skills:package-manifest-tests manifest))))
    (is (= 1 (length (ailh-skills:package-manifest-dependency-entries
                      manifest))))
    (is (string= "org.example.data"
                 (ailh-skills:package-manifest-id
                  (ailh-skills:package-manifest-from-data
                   (ailh-skills:package-manifest-data manifest)))))
    (let* ((package (rfc0022-package "org.example.roundtrip" "1.0.0"))
           (package-roundtrip
             (ailh-skills:skill-package-from-data
              (ailh-skills:skill-package-data package))))
      (is (string= (ailh-skills:skill-package-content-hash package)
                   (ailh-skills:skill-package-content-hash package-roundtrip)))
      (is (ailh-skills:skill-package-integrity-valid-p package-roundtrip))
      (is (string= (ailh-skills:package-signature-value
                    (ailh-skills:skill-package-signature package))
                   (ailh-skills:package-signature-value
                    (ailh-skills:skill-package-signature
                     package-roundtrip)))))))
