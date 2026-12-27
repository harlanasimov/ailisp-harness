(in-package #:ailh-tests)

(in-suite :ailh-performance-caching)

(test service-resolution-caches-invalidate-on-replacement-and-disposal
  (let* ((root (make-service-registry))
         (child (make-service-registry :parent root))
         (calls 0)
         (root-effect
           (service-registry-register
            root :perf/cached
            :factory (lambda (deps context)
                       (declare (ignore deps context))
                       (incf calls)
                       :root-value)))
         (scoped-root-effect nil)
         (root-scope nil)
         (child-scope nil))
    (unwind-protect
         (progn
           ;; Repeated child resolves hit the singleton/effective-definition caches.
           (is (eq :root-value (service-registry-resolve child :perf/cached)))
           (is (= 1 calls))
           (is (eq :root-value (service-registry-resolve child :perf/cached)))
           (is (= 1 calls))
           ;; Cached absence is invalidated when a parent definition appears and disappears.
           (is (null (service-registry-find child :perf/late)))
           (let ((late-effect (service-registry-register root :perf/late :value :late)))
             (is (eq :late (service-registry-resolve child :perf/late)))
             (scope-resource-dispose late-effect)
             (is (null (service-registry-find child :perf/late))))
           ;; Child overlay shadows the parent and removal restores parent lookup.
           (let ((override (service-registry-register child :perf/cached :value :override)))
             (is (eq :override (service-registry-resolve child :perf/cached)))
             (is (eq :root-value (service-registry-resolve root :perf/cached)))
             (scope-resource-dispose override)
             (is (eq :root-value (service-registry-resolve child :perf/cached))))
           ;; Parent replacement invalidates child effective lookup and singleton caches.
           (scope-resource-dispose root-effect)
           (setf root-effect nil)
           (is (null (service-registry-find child :perf/cached)))
           (let ((calls-before calls)
                 (replacement
                   (service-registry-register
                    root :perf/cached
                    :factory (lambda (deps context)
                               (declare (ignore deps context))
                               (incf calls)
                               :replaced))))
             (is (eq :replaced (service-registry-resolve child :perf/cached)))
             (is (= (1+ calls-before) calls))
             (is (eq :replaced (service-registry-resolve child :perf/cached)))
             (is (= (1+ calls-before) calls))
             (scope-resource-dispose replacement))
           ;; Explicit reset-cache with include-inherited recomputes singleton.
           (let* ((reset-calls 0)
                  (reset-effect
                   (service-registry-register
                    child :perf/reset
                    :factory (lambda (deps context)
                               (declare (ignore deps context))
                               (incf reset-calls)
                               :value))))
             (is (eq :value (service-registry-resolve child :perf/reset)))
             (is (eq :value (service-registry-resolve child :perf/reset)))
             (is (= 1 reset-calls))
             (service-registry-reset-cache child :include-inherited t)
             (is (eq :value (service-registry-resolve child :perf/reset)))
             (is (= 2 reset-calls))
             (scope-resource-dispose reset-effect))
           ;; Scope overlay cache tracks scoped contributions and scope disposal.
           (setf scoped-root-effect
                 (service-registry-register root :perf/cached :value :root-final)
                 root-scope (make-scope :name :perf-root
                                        :service-registry root)
                 child-scope (make-scope :parent root-scope
                                         :name :perf-child))
           (let ((overlay (scope-service-registry child-scope)))
             (is (eq :root-final (service-registry-resolve overlay :perf/cached)))
             (scope-provide-service child-scope :perf/cached :value :scoped)
             (is (eq :scoped (service-registry-resolve overlay :perf/cached)))
             (is (eq :root-final (service-registry-resolve root :perf/cached)))
             (scope-dispose child-scope)
             (setf child-scope nil)
             (is (eq :root-final (service-registry-resolve overlay :perf/cached)))
             ;; Detached overlays bypass lookup caching, so parent replacement
             ;; remains visible instead of returning a stale definition.
             (scope-resource-dispose scoped-root-effect)
             (setf scoped-root-effect nil)
             (let ((replacement
                     (service-registry-register root :perf/cached
                                                :value :root-after)))
               (is (eq :root-after
                       (service-registry-resolve overlay :perf/cached)))
               (scope-resource-dispose replacement))))
      (when child-scope
        (ignore-errors (scope-dispose child-scope :signal-errors nil)))
      (when root-scope
        (ignore-errors (scope-dispose root-scope :signal-errors nil)))
      (when scoped-root-effect
        (ignore-errors (scope-resource-dispose scoped-root-effect)))
      (when root-effect
        (ignore-errors (scope-resource-dispose root-effect))))))

(test prompt-registry-scoped-sections-and-rendering-preserve-order
  (let* ((scope (make-scope :name :perf-prompt-scope))
         (registry
           (make-prompt-section-registry
            :scope scope
            :sections
            (list
             (make-prompt-section :name :perf-a :content "A1")
             (make-prompt-section :name :perf-b :content "B1")))))
    (unwind-protect
         (progn
           (prompt-registry-register
            registry
            (make-prompt-section :name :perf-a :content "A2")
            :scope scope :replace t)
           (prompt-registry-register
            registry
            (make-prompt-section :name :perf-c :content "C1")
            :scope scope)
           (is (equal '(:perf-a :perf-b :perf-c)
                      (mapcar #'prompt-section-name
                              (prompt-registry-sections registry))))
           (is (equal '(:perf-a :perf-b)
                      (mapcar #'prompt-section-name
                              (prompt-registry-sections
                               registry :include-scoped-p nil))))
           (let* ((snapshot (render-prompt-snapshot registry))
                  (text (prompt-snapshot-text snapshot)))
             (is (search "A2" text))
             (is (search "B1" text))
             (is (search "C1" text))
             (is (= 3 (length (prompt-snapshot-sections snapshot))))
             (is (string= (prompt-snapshot-digest snapshot)
                          (prompt-snapshot-digest
                           (render-prompt-snapshot registry)))))
           (scope-dispose scope)
           (is (equal '(:perf-a :perf-b)
                      (mapcar #'prompt-section-name
                              (prompt-registry-sections registry))))
           (is (search "A1"
                       (prompt-snapshot-text
                        (render-prompt-snapshot registry)))))
      (when (not (scope-disposed-p scope))
        (ignore-errors (scope-dispose scope :signal-errors nil))))))
