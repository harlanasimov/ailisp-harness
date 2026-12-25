(in-package #:ailh-tests)

(in-suite :ailh-kernel-v2)

;;; child contexts, scoped services, and deterministic disposal

(defun %scoped-test-atomic-increment (atomic)
  (loop
    (let* ((current (atomic-value atomic))
           (next (1+ current)))
      (multiple-value-bind (previous success)
          (atomic-compare-and-swap atomic current next)
        (declare (ignore previous))
        (when success
          (return next))))))

(test context-parent-lookup-local-override-and-disposal
  (let* ((root (make-context))
         (child (make-context :parent root))
         (grandchild (context-child child))
         (sibling (make-context :parent root)))
    (context-set root :shared :root)
    (context-set root :root-only 1)
    (context-set child :shared :child)
    (context-set child :child-only 2)
    (is (eq root (context-parent child)))
    (is (eq child (context-parent grandchild)))
    (is (null (context-parent root)))
    (is (equal (list child sibling) (context-children root)))
    (is (equal (list grandchild) (context-children child)))
    (is (context-ancestor-p root grandchild))
    (is (context-ancestor-p child grandchild))
    (is (not (context-ancestor-p sibling grandchild)))
    (is (eq :child (context-get child :shared)))
    (is (eq :child (context-get grandchild :shared)))
    (is (eq :root (context-get root :shared)))
    (is (eq :root (context-get sibling :shared)))
    (is (= 2 (context-get grandchild :child-only)))
    (is (context-has-p child :root-only))
    (is (context-has-p grandchild :child-only))
    (is (not (context-has-p sibling :child-only)))
    (is (same-elements-p '(:shared :root-only) (context-keys root)))
    (is (same-elements-p '(:shared :child-only) (context-keys child)))
    (is (same-elements-p '(:shared :root-only :child-only)
                         (context-keys child :include-inherited t)))
    (is (context-remove child :shared))
    (is (not (context-remove child :shared)))
    (is (not (context-remove child :root-only)))
    (is (eq :root (context-get child :shared)))
    (is (eq :root (context-get grandchild :shared)))
    (is (eq :fallback (context-get sibling :missing :fallback)))
    (signals missing-context-entry (context-get sibling :missing))
    (is (eq child (context-dispose child)))
    (is (context-disposed-p child))
    (is (context-disposed-p grandchild))
    (is (equal (list sibling) (context-children root)))
    (is (eq :root (context-get root :shared)))
    (is (eq :root (context-get sibling :shared)))
    (signals context-disposed (context-set child :x 1))
    (signals context-disposed (context-get child :shared))
    (signals context-disposed (context-keys grandchild))
    (is (eq root (context-dispose root)))
    (is (context-disposed-p sibling))
    (is (null (context-children root)))
    (signals context-disposed (context-get root :shared)))
  (let* ((root (make-context))
         (events '()))
    (context-set root :value :root)
    (handler-case
        (with-context (child :parent root)
          (context-set child :value :child)
          (push (list :inside (context-get child :value)) events)
          (error "scope context failure"))
      (error (condition)
        (is (search "scope context failure" (princ-to-string condition)))))
    (is (equal '((:inside :child)) events))
    (is (eq :root (context-get root :value)))))

(test scope-child-context-service-override-and-unwind
  (let* ((root-context (make-context))
         (root-registry (make-service-registry))
         (root-scope (make-scope :name :root
                                 :context root-context
                                 :service-registry root-registry))
         (child (scope-child root-scope :name :child))
         (grandchild (scope-child child :name :grandchild))
         (sibling (scope-child root-scope :name :sibling))
         (child-registry (scope-service-registry child)))
    (is (eq root-context (scope-context root-scope)))
    (is (eq root-registry (scope-service-registry root-scope)))
    (is (eq root-context (context-parent (scope-context child))))
    (is (eq (scope-context child) (context-parent (scope-context grandchild))))
    (is (eq root-registry (service-registry-parent (scope-service-registry child))))
    (is (eq (scope-service-registry child)
            (service-registry-parent (scope-service-registry grandchild))))
    (context-set root-context :answer :root)
    (service-registry-register root-registry :svc :value :root)
    (service-registry-register
     root-registry :dependent
     :dependencies '(:svc)
     :factory (lambda (dependencies context)
                (declare (ignore context))
                (list :dependent (getf dependencies :svc))))
    (context-set (scope-context child) :answer :child)
    (is (eq :child (context-get (scope-context grandchild) :answer)))
    (is (eq :root (context-get root-context :answer)))
    (is (eq :root (context-get (scope-context sibling) :answer)))
    (is (equal '(:dependent :root)
               (service-registry-resolve child-registry :dependent)))
    (let ((definition (scope-provide-service child :svc :value :child)))
      (is (string= "1.0" (service-definition-contract-version definition)))
      (is (member :svc (service-registry-ids child-registry))))
    (is (equal '(:dependent :child)
               (service-registry-resolve child-registry :dependent)))
    (is (service-registry-unregister child-registry :svc))
    (is (equal '(:dependent :root)
               (service-registry-resolve child-registry :dependent)))
    (scope-provide-service child :svc :value :child)
    (scope-provide-service child :local/service :value :local)
    (is (equal '(:svc :local/service) (service-registry-ids child-registry)))
    (is (equal '(:svc :dependent :local/service)
               (service-registry-ids child-registry :include-inherited t)))
    (is (equal '(:svc :dependent) (service-registry-ids root-registry)))
    (is (eq :child (service-registry-resolve child-registry :svc)))
    (is (eq :child (service-registry-resolve
                    (scope-service-registry grandchild) :svc)))
    (is (eq :root (service-registry-resolve
                   (scope-service-registry sibling) :svc)))
    (is (eq :root (service-registry-resolve root-registry :svc)))
    (is (equal '(:dependent :root)
               (service-registry-resolve root-registry :dependent)))
    (is (equal '(:dependent :child)
               (service-registry-resolve child-registry :dependent)))
    (is (equal '(:dependent :root)
               (service-registry-resolve root-registry :dependent)))
    (is (equal '(:dependent :child)
               (service-registry-resolve
                (scope-service-registry grandchild) :dependent)))
    (service-registry-reset-cache root-registry)
    (is (equal '(:dependent :root)
               (service-registry-resolve root-registry :dependent)))
    (is (eq child (car (scope-children root-scope))))
    (scope-dispose child)
    (is (scope-disposed-p child))
    (is (scope-disposed-p grandchild))
    (is (context-disposed-p (scope-context child)))
    (is (context-disposed-p (scope-context grandchild)))
    (is (not (member child (scope-children root-scope) :test #'eq)))
    (is (eq :root (context-get root-context :answer)))
    (is (eq :root (service-registry-resolve root-registry :svc)))
    (is (eq :root (service-registry-resolve
                   (scope-service-registry sibling) :svc)))
    (is (null (service-registry-ids child-registry)))
    (is (eq :root (service-registry-resolve child-registry :svc)))
    (is (equal '(:svc :dependent)
               (service-registry-ids child-registry :include-inherited t)))
    (scope-dispose root-scope)
    (is (scope-disposed-p sibling))
    (is (not (context-disposed-p root-context)))
    (is (not (null (service-registry-find root-registry :svc))))
    (context-dispose root-context)))

(test scope-disposal-order-failure-cleanup-and-with-scope
  (let* ((root-context (make-context))
         (root-registry (make-service-registry))
         (root-scope (make-scope :name :root
                                 :context root-context
                                 :service-registry root-registry))
         (log '())
         (parent (scope-child root-scope :name :parent))
         (first (scope-child parent :name :first))
         (second (scope-child parent :name :second))
         (first-child (scope-child first :name :first-child)))
    (service-registry-register root-registry :svc :value :root)
    (scope-provide-service first :svc :value :first)
    (scope-provide-service first-child :svc :value :first-child)
    (scope-effect first (lambda () (push :first-1 log)))
    (scope-effect first (lambda () (push :first-2 log)))
    (scope-effect first-child (lambda () (push :first-child log)))
    (scope-effect second (lambda () (push :second log)))
    (scope-effect parent (lambda () (push :parent log)))
    (is (eq :first-child
            (service-registry-resolve
             (scope-service-registry first-child) :svc)))
    (scope-dispose parent)
    (is (equal '(:second :first-child :first-2 :first-1 :parent)
               (reverse log)))
    (is (scope-disposed-p parent))
    (is (scope-disposed-p first))
    (is (scope-disposed-p second))
    (is (scope-disposed-p first-child))
    (is (context-disposed-p (scope-context first)))
    (is (context-disposed-p (scope-context first-child)))
    (is (null (service-registry-ids (scope-service-registry first))))
    (is (null (service-registry-ids (scope-service-registry first-child))))
    (is (eq :root (service-registry-resolve root-registry :svc)))
    (is (eq :root (context-get root-context :shared :root)))
    (let* ((failing (scope-child root-scope :name :failing))
           (failing-child (scope-child failing :name :failing-child))
           (failing-registry (scope-service-registry failing))
           (failing-context (scope-context failing))
           (failing-log '()))
      (scope-provide-service failing :svc :value :failing)
      (scope-effect failing (lambda () (push :failing-ok failing-log)))
      (scope-effect failing (lambda ()
                              (push :failing-boom failing-log)
                              (error "disposal failure")))
      (scope-effect failing-child (lambda () (push :failing-child failing-log)))
      (handler-case
          (progn
            (scope-dispose failing)
            (fail "Expected SCOPE-DISPOSAL-ERROR."))
        (scope-disposal-error (condition)
          (is (not (null (scope-disposal-error-errors condition))))))
      (is (equal '(:failing-child :failing-boom :failing-ok)
                 (reverse failing-log)))
      (is (scope-disposed-p failing))
      (is (scope-disposed-p failing-child))
      (is (context-disposed-p failing-context))
      (is (context-disposed-p (scope-context failing-child)))
      (is (null (service-registry-ids failing-registry)))
      (is (not (member failing (scope-children root-scope) :test #'eq)))
      (is (eq :root (service-registry-resolve
                     (scope-service-registry failing) :svc)))
      (is (eq :root (context-get root-context :shared :root))))
    (let ((captured nil))
      (handler-case
          (with-scope (temporary :parent root-scope :name :temporary)
            (setf captured temporary)
            (scope-provide-service temporary :svc :value :temporary)
            (scope-register temporary :ns :item :value)
            (is (eq :temporary
                    (service-registry-resolve
                     (scope-service-registry temporary) :svc)))
            (error "with-scope failure"))
        (error (condition)
          (is (search "with-scope failure" (princ-to-string condition)))))
      (is (scope-disposed-p captured))
      (is (context-disposed-p (scope-context captured)))
      (is (null (service-registry-ids (scope-service-registry captured))))
      (is (not (member captured (scope-children root-scope) :test #'eq))))
    (scope-dispose root-scope)
    (context-dispose root-context)))

#+sb-thread
(test scoped-context-and-service-overrides-are-thread-safe
  (let ((platform (default-native-platform)))
    (with-platform (platform)
      (when (platform-threading-supported-p)
        (let* ((root-context (make-context))
               (root-registry (make-service-registry))
               (root-scope (make-scope :name :root
                                       :context root-context
                                       :service-registry root-registry))
               (disposed-count (make-atomic :initial-value 0))
               (thread-count 8)
               (iterations 40)
               (threads '()))
          (context-set root-context :shared :root)
          (service-registry-register root-registry :svc :value :root)
          (loop for worker below thread-count
                do (let* ((worker-id worker)
                          (thread
                            (spawn-thread
                             (lambda ()
                               (handler-case
                                   (progn
                                     (loop for iteration below iterations
                                           for value = (list worker-id iteration)
                                           do (let* ((scope
                                                       (scope-child
                                                        root-scope
                                                        :name
                                                       (format nil
                                                               "worker-~D"
                                                               worker-id)))
                                                      (context (scope-context scope))
                                                      (registry
                                                        (scope-service-registry
                                                         scope)))
                                                (unless (eq :root
                                                            (context-get
                                                             context :shared))
                                                  (error "parent context lookup failed"))
                                                (context-set context :shared value)
                                                (unless (equal value
                                                               (context-get
                                                                context :shared))
                                                  (error "local context override failed"))
                                                (unless (eq :root
                                                            (context-get
                                                             root-context :shared))
                                                  (error "parent context was mutated"))
                                                (scope-provide-service
                                                 scope :svc :value value)
                                                (unless
                                                    (equal value
                                                           (service-registry-resolve
                                                            registry :svc))
                                                  (error "local service override failed"))
                                                (unless
                                                    (eq :root
                                                        (service-registry-resolve
                                                         root-registry :svc))
                                                  (error "root service was mutated"))
                                                (scope-register scope :worker
                                                                :item value)
                                                (unless
                                                    (equal value
                                                           (scope-get scope
                                                                      :worker
                                                                      :item))
                                                  (error "scoped contribution failed"))
                                                (scope-effect
                                                 scope
                                                 (lambda ()
                                                   (%scoped-test-atomic-increment
                                                    disposed-count)))
                                                (scope-dispose scope)
                                                (unless (scope-disposed-p scope)
                                                  (error "scope was not disposed"))
                                                (unless (context-disposed-p context)
                                                  (error "child context was not disposed"))
                                                (unless
                                                    (eq :root
                                                        (service-registry-resolve
                                                         registry :svc))
                                                  (error "service override did not unwind"))
                                                (unless
                                                    (eq :root
                                                        (service-registry-resolve
                                                         root-registry :svc))
                                                  (error "root service changed after unwind"))))
                                     :ok)
                                 (error (condition)
                                   condition))))))
                     (push thread threads)))
          (dolist (thread threads)
            (let ((result (join-thread thread)))
              (is (eq :ok result) "~A" result)))
          (is (= (* thread-count iterations)
                 (atomic-value disposed-count)))
          (is (null (scope-children root-scope)))
          (is (eq :root (context-get root-context :shared)))
          (is (eq :root (service-registry-resolve root-registry :svc)))
          (is (equal '(:svc) (service-registry-ids root-registry)))
          (scope-dispose root-scope)
          (context-dispose root-context))))))

(test service-registry-is-the-only-service-source
  (let* ((context (make-context))
         (registry (make-service-registry)))
    ;; Context keys never resolve services without a bound service registry.
    (context-set context :legacy/service-value :legacy)
    (multiple-value-bind (value found-p)
        (context-resolve-service context :legacy-service)
      (is (null value))
      (is (not found-p)))
    (context-bind-service-registry context registry)
    (is (eq registry (context-service-registry context)))
    (service-registry-register registry :legacy-service :value :service)
    (multiple-value-bind (value found-p)
        (context-resolve-service context :legacy-service)
      (is (eq :service value))
      (is (not (null found-p))))
    (let* ((scope-context (make-context))
           (scope-registry (make-service-registry))
           (root-scope (make-scope :name :service-root
                                   :context scope-context
                                   :service-registry scope-registry))
           (child-scope (make-scope :parent root-scope :name :service-child)))
      (is (eq scope-registry (context-service-registry scope-context)))
      (is (eq (scope-service-registry child-scope)
              (context-service-registry (scope-context child-scope))))
      (scope-provide-service child-scope :scoped-service :value :child)
      (multiple-value-bind (value found-p)
          (context-resolve-service (scope-context child-scope)
                                   :scoped-service)
        (is (eq :child value))
        (is (not (null found-p))))
      (scope-dispose root-scope))))

(test make-kernel-adopts-context-bound-service-registry
  (let* ((context (make-context))
         (registry (make-service-registry)))
    (service-registry-register registry :bound-service :value :bound)
    (context-bind-service-registry context registry)
    (let ((kernel (make-kernel :context context)))
      (unwind-protect
           (progn
             (is (eq registry (kernel-service-registry kernel)))
             (multiple-value-bind (value found-p)
                 (context-resolve-service context :bound-service)
               (is (eq :bound value))
               (is (not (null found-p)))))
        (kernel-stop kernel)))))

(test strict-isolated-context-scope-and-service-boundaries
  (let* ((root-context (make-context))
         (root-registry (make-service-registry))
         (root-scope (make-scope :name :strict-isolation-root
                                 :context root-context
                                 :service-registry root-registry))
         (tool (make-tool-definition :id :root-tool :description "root"))
         (prompt (make-prompt-section :name :root-prompt :content "root"))
         (provider (make-fake-provider :id :root-provider))
         (skill (make-skill :id :root-skill :instructions "root")))
    (context-set root-context :shared :root)
    (service-registry-register root-registry :root-service :value :root)
    (service-registry-register
     root-registry :dependent
     :dependencies '(:root-service)
     :factory (lambda (dependencies context)
                (declare (ignore context))
                (list :dependent (getf dependencies :root-service))))
    (scope-register root-scope :tool :root-tool tool)
    (scope-register root-scope :prompt :root-prompt prompt)
    (scope-register root-scope :provider :root-provider provider)
    (scope-register root-scope :skill :root-skill skill)
    (unwind-protect
         (progn
           (let ((isolated-context
                   (make-context :parent root-context :isolated t)))
             (is (context-isolated-p isolated-context))
             (is (eq root-context (context-parent isolated-context)))
             (signals missing-context-entry (context-get isolated-context :shared))
             (is (not (context-has-p isolated-context :shared)))
             (multiple-value-bind (value found-p)
                 (context-resolve-service isolated-context :root-service)
               (is (null value))
               (is (not found-p)))
             (context-set isolated-context :shared :isolated)
             (is (eq :isolated (context-get isolated-context :shared)))
             (is (eq :root (context-get root-context :shared))))
           (let* ((isolated-registry
                    (make-service-registry :parent root-registry :isolated t))
                  (child-registry
                    (make-service-registry :parent isolated-registry)))
             (is (service-registry-isolated-p isolated-registry))
             (is (not (service-registry-isolated-p child-registry)))
             (is (null (service-registry-find isolated-registry :root-service)))
             (is (null (service-registry-ids isolated-registry
                                             :include-inherited t)))
             (service-registry-register
              isolated-registry :root-service :value :isolated)
             (is (eq :isolated
                     (service-registry-resolve isolated-registry :root-service)))
             (is (eq :isolated
                     (service-registry-resolve child-registry :root-service)))
             (is (equal '(:root-service)
                        (service-registry-ids child-registry
                                              :include-inherited t)))
             (is (eq :root
                     (service-registry-resolve root-registry :root-service)))
             (signals unknown-service
               (service-registry-resolve child-registry :dependent)))
           (let* ((isolated-scope
                    (make-scope :parent root-scope
                                :name :strict-isolation-child
                                :isolated t))
                  (nested (scope-child isolated-scope :name :nested)))
             (is (scope-isolated-p isolated-scope))
             (is (not (scope-isolated-p nested)))
             (is (eq root-scope (scope-parent isolated-scope)))
             (is (not (scope-lookup-ancestor-p root-scope isolated-scope)))
             (is (scope-lookup-ancestor-p isolated-scope nested))
             (is (null (scope-find isolated-scope :tool :root-tool)))
             (is (null (scope-find nested :tool :root-tool)))
             (scope-register isolated-scope :tool :isolated-tool tool)
             (is (eq tool (scope-find nested :tool :isolated-tool)))
             (is (null (scope-find root-scope :tool :isolated-tool)))
             (scope-dispose isolated-scope))
           (let* ((isolated-context (isolate root-context))
                  (isolated-registry
                    (context-service-registry isolated-context)))
             (is (context-isolated-p isolated-context))
             (is (eq :root (context-get isolated-context :shared)))
             (is (eq :root
                     (context-resolve-service isolated-context :root-service)))
             (is (service-registry-isolated-p isolated-registry))
             (service-registry-register
              root-registry :late-service :value :late)
             (multiple-value-bind (value found-p)
                 (context-resolve-service isolated-context :late-service)
               (is (null value))
               (is (not found-p)))
             (is (eq :root
                     (context-get (context-child isolated-context) :shared)))
             (is (null (context-service-registry
                        (context-child isolated-context :isolated t))))
             (context-dispose isolated-context))
           (let ((isolated-scope (isolate root-scope :name :isolated-snapshot)))
             (is (scope-isolated-p isolated-scope))
             (is (eq tool (scope-find isolated-scope :tool :root-tool)))
             (is (eq prompt (scope-find isolated-scope :prompt :root-prompt)))
             (is (eq provider
                     (scope-find isolated-scope :provider :root-provider)))
             (is (eq skill (scope-find isolated-scope :skill :root-skill)))
             (scope-remove root-scope :tool :root-tool)
             (is (eq tool (scope-find isolated-scope :tool :root-tool)))
             (is (null (scope-find root-scope :tool :root-tool)))
             (scope-dispose isolated-scope)))
      (scope-dispose root-scope)
      (context-dispose root-context))))

(test with-isolated-service-strict-and-snapshot-semantics
  (let* ((parent (make-context))
         (parent-registry (make-service-registry))
         (isolated-parent nil))
    (context-bind-service-registry parent parent-registry)
    (service-registry-register parent-registry :parent-service :value :parent)
    (service-registry-register parent-registry :shared :value :parent-shared)
    (with-isolated-service (isolated :shared :isolated-shared
                                     :context parent :copy-p nil)
      (setf isolated-parent isolated)
      (is (context-isolated-p isolated))
      (is (eq :isolated-shared
              (context-resolve-service isolated :shared)))
      (multiple-value-bind (value found-p)
          (context-resolve-service isolated :parent-service)
        (is (null value))
        (is (not found-p)))
      (service-registry-register
       parent-registry :late-service :value :late)
      (multiple-value-bind (value found-p)
          (context-resolve-service isolated :late-service)
        (is (null value))
        (is (not found-p))))
    (is (context-disposed-p isolated-parent))
    (is (eq :parent-shared
            (context-resolve-service parent :shared)))
    (with-isolated-service (isolated :shared :override
                                     :context parent :copy-p t)
      (is (eq :parent (context-resolve-service isolated :parent-service)))
      (is (eq :override (context-resolve-service isolated :shared)))
      (is (eq :late (context-resolve-service isolated :late-service)))
      (service-registry-register parent-registry :after :value :after)
      (multiple-value-bind (value found-p)
          (context-resolve-service isolated :after)
        (is (null value))
        (is (not found-p))))
    (is (eq :parent-shared
            (context-resolve-service parent :shared)))
    (context-dispose parent)))
