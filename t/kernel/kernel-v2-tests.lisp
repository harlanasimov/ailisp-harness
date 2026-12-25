(in-package #:ailh-tests)

(in-suite :ailh-kernel-v2)

;;; Test plugin helpers

(defclass kernel-v2-plugin (plugin)
  ((on-initialize :initarg :on-initialize
                  :initform nil
                  :reader kernel-v2-plugin-on-initialize)
   (on-start :initarg :on-start
             :initform nil
             :reader kernel-v2-plugin-on-start)
   (on-stop :initarg :on-stop
            :initform nil
            :reader kernel-v2-plugin-on-stop)
   (events :initarg :events
           :initform nil
           :reader kernel-v2-plugin-events)))

(defun make-kernel-v2-plugin (id &key depends-on (version "0.2.0")
                                      on-initialize on-start on-stop events)
  (make-instance 'kernel-v2-plugin
                 :id id
                 :version version
                 :depends-on depends-on
                 :on-initialize on-initialize
                 :on-start on-start
                 :on-stop on-stop
                 :events events))

(defun kernel-v2-record-plugin-event (plugin event)
  (let ((events (kernel-v2-plugin-events plugin)))
    (when events
      (vector-push-extend (cons (plugin-id plugin) event) events))))

(defmethod plugin-initialize ((plugin kernel-v2-plugin) context)
  (kernel-v2-record-plugin-event plugin :initialize)
  (when (kernel-v2-plugin-on-initialize plugin)
    (funcall (kernel-v2-plugin-on-initialize plugin) plugin context))
  plugin)

(defmethod plugin-start ((plugin kernel-v2-plugin) context)
  (kernel-v2-record-plugin-event plugin :start)
  (when (kernel-v2-plugin-on-start plugin)
    (funcall (kernel-v2-plugin-on-start plugin) plugin context))
  plugin)

(defmethod plugin-stop ((plugin kernel-v2-plugin) context)
  (kernel-v2-record-plugin-event plugin :stop)
  (when (kernel-v2-plugin-on-stop plugin)
    (funcall (kernel-v2-plugin-on-stop plugin) plugin context))
  plugin)

;;; Effects

(test m14-effects-are-idempotent-and-aggregate-errors
  (let* ((calls '())
         (effect (make-effect (lambda ()
                                (push :disposed calls)
                                :result)
                              :description "demo effect"
                              :owner :owner)))
    (is (string= "demo effect" (effect-description effect)))
    (is (eq :owner (effect-owner effect)))
    (is (not (effect-disposed-p effect)))
    (is (not (effect-failed-p effect)))
    (is (eq :result (effect-dispose effect)))
    (is (effect-disposed-p effect))
    (is (null (effect-dispose effect)))
    (is (equal '(:disposed) calls)))
  (let ((effect (make-effect (lambda ()
                               (error "disposer failed")))))
    (handler-case
        (progn
          (effect-dispose effect)
          (fail "Expected effect disposer error."))
      (simple-error (condition)
        (is (typep (effect-condition effect) 'simple-error))
        (is (search "disposer failed" (princ-to-string condition)))))
    (is (effect-disposed-p effect))
    (is (effect-failed-p effect))
    (is (null (effect-dispose effect))))
  (let* ((log '())
         (first (make-effect (lambda () (push :first log))))
         (second (make-effect (lambda ()
                                (push :second log)
                                (error "second failed"))))
         (third (make-effect (lambda () (push :third log)))))
    (let ((errors (dispose-effects (list first second third))))
      (is (equal '(:third :second :first) (reverse log)))
      (is (= 1 (length errors)))
      (is (eq second (getf (first errors) :effect)))
      (is (typep (getf (first errors) :condition) 'error))
      (is (effect-failed-p second))
      (is (effect-disposed-p first))
      (is (effect-disposed-p third)))
    (is (null (dispose-effects (list first second third)))))
  (signals invalid-effect (make-effect 42))
  (signals invalid-effect (make-effect #'identity :description 42))
  (signals type-error (effect-dispose 42)))

;;; Scopes

(test m14-scope-inheritance-overrides-and-removal
  (let* ((root (make-scope :name :root))
         (left (scope-child root :name :left))
         (right (scope-child root :name :right))
         (leaf (scope-child left :name '(:leaf :nested)))
         (root-a (scope-register root :tool :a :root-a))
         (root-b (scope-register root :tool :b :root-b))
         (left-a (scope-register left :tool :a :left-a))
         (left-c (scope-register left :tool :c :left-c)))
    (declare (ignore root-a root-b left-a left-c))
    (is (eq root (scope-parent left)))
    (is (eq left (scope-parent leaf)))
    (is (scope-ancestor-p root leaf))
    (is (scope-ancestor-p root root))
    (is (not (scope-ancestor-p left right)))
    (is (scope-ancestor-p root left))
    (is (equal (list left right) (scope-children root)))
    (multiple-value-bind (value found-p) (scope-find leaf :tool :a)
      (is (not (null found-p)))
      (is (eq :left-a value)))
    (multiple-value-bind (value found-p) (scope-find right :tool :a)
      (is (not (null found-p)))
      (is (eq :root-a value)))
    (multiple-value-bind (value found-p) (scope-find right :tool :c)
      (is (not found-p))
      (is (null value)))
    (is (eq :root-b (scope-get leaf :tool :b)))
    (is (eq :fallback (scope-get leaf :tool :missing :fallback)))
    (signals missing-scope-contribution
      (scope-get leaf :tool :missing))
    (is (equal '(:a :c) (scope-keys left :tool)))
    (is (equal '(:a :b :c) (scope-keys leaf :tool :include-inherited t)))
    (is (equal '((:a . :left-a) (:b . :root-b) (:c . :left-c))
               (scope-effective-entries leaf :tool)))
    (is (equal '((:a . :root-a) (:b . :root-b))
               (scope-effective-entries right :tool)))
    (signals duplicate-scope-contribution
      (scope-register left :tool :a :duplicate))
    (let* ((first (scope-register left :tool :replace-me :one))
           (second (scope-register left :tool :replace-me :two :replace t)))
      (is (eq :two (scope-get leaf :tool :replace-me)))
      (effect-dispose first)
      (is (eq :two (scope-get leaf :tool :replace-me)))
      (is (effect-disposed-p first))
      (is (not (effect-disposed-p second)))
      (effect-dispose second)
      (is (effect-disposed-p second))
      (is (not (scope-remove left :tool :replace-me))))
    (let ((right-local (scope-register right :tool :right-only :value)))
      (declare (ignore right-local))
      (is (scope-remove right :tool :right-only))
      (is (not (scope-remove right :tool :right-only)))
      (multiple-value-bind (value found-p) (scope-find right :tool :right-only)
        (is (not found-p))
        (is (null value))))
    (is (not (scope-remove right :tool :b)))
    (multiple-value-bind (value found-p) (scope-find right :tool :b)
      (is (not (null found-p)))
      (is (eq :root-b value)))
    (is (scope-remove left :tool :a))
    (is (eq :root-a (scope-get leaf :tool :a))))
  (signals invalid-scope (make-scope :name nil))
  (signals invalid-scope (make-scope :name 42))
  (signals invalid-scope (make-scope :name ""))
  (let ((scope (make-scope :name :validation)))
    (signals invalid-scope (scope-register scope :tool nil :x))
    (signals invalid-scope (scope-register scope "tool" :x :y))
    (signals invalid-scope (scope-find scope :tool nil))
    (signals invalid-scope (scope-keys scope "tool"))))

(test m14-scope-disposal-and-with-scope
  (let* ((parent (make-scope :name :parent))
         (first (make-scope :parent parent :name :first))
         (second (make-scope :parent parent :name :second))
         (log '()))
    (scope-effect parent (lambda () (push :parent log)))
    (scope-effect first (lambda () (push :first log)))
    (scope-effect second (lambda () (push :second log)))
    (is (null (scope-dispose parent)))
    (is (equal '(:second :first :parent) (reverse log)))
    (is (scope-disposed-p parent))
    (is (scope-disposed-p first))
    (is (scope-disposed-p second))
    (is (null (scope-children parent)))
    (is (null (scope-dispose parent)))
    (signals scope-disposed (scope-register parent :tool :x :y))
    (signals scope-disposed (scope-child parent :name :nope))
    (signals scope-disposed (make-scope :parent parent :name :nope))
    (signals scope-disposed (scope-find parent :tool :x))
    (signals scope-disposed (scope-effect parent #'identity)))
  (let* ((scope (make-scope :name :errors))
         (log '()))
    (scope-effect scope (lambda () (push :after log)))
    (scope-effect scope (lambda () (error "disposal boom")))
    (handler-case
        (progn
          (scope-dispose scope)
          (fail "Expected SCOPE-DISPOSAL-ERROR."))
      (scope-disposal-error (condition)
        (is (eq scope (scope-disposal-error-scope condition)))
        (let ((errors (scope-disposal-error-errors condition)))
          (is (= 1 (length errors)))
          (is (typep (getf (first errors) :condition) 'error)))))
    (is (equal '(:after) log))
    (is (scope-disposed-p scope)))
  (let* ((scope (make-scope :name :quiet-errors))
         (errors (progn
                   (scope-effect scope (lambda () (error "quiet boom")))
                   (scope-dispose scope :signal-errors nil))))
    (is (scope-disposed-p scope))
    (is (= 1 (length errors)))
    (is (typep (getf (first errors) :condition) 'error)))
  (let ((captured nil))
    (handler-case
        (with-scope (scope :name :temporary)
          (setf captured scope)
          (scope-effect scope (lambda () nil))
          (error "body failed"))
      (simple-error () nil))
    (is (not (null captured)))
    (is (scope-disposed-p captured))))

;;; Services

(test m14-service-registry-resolution-and-scopes
  (let* ((registry (make-service-registry))
         (singleton-calls 0)
         (transient-calls 0)
         (base-effect (service-registry-register
                       registry :base
                       :value 10
                       :owner :owner))
         (twice-effect (service-registry-register
                        registry :twice
                        :dependencies '(:base)
                        :owner :owner
                        :factory (lambda (deps context)
                                   (declare (ignore context))
                                   (incf singleton-calls)
                                   (* 2 (getf deps :base)))))
         (transient-effect (service-registry-register
                            registry :counter
                            :scope :transient
                            :factory (lambda (deps context)
                                       (declare (ignore deps context))
                                       (incf transient-calls))))
         (injected-effect (service-registry-register
                           registry :injected
                           :dependencies '(:base)
                           :inject '(:n :base)
                           :factory (lambda (deps context)
                                      (declare (ignore context))
                                      (format nil "n=~A" (getf deps :n)))))
         (nil-effect (service-registry-register registry :nothing :value nil)))
    (declare (ignore twice-effect transient-effect injected-effect nil-effect))
    (is (equal '(:base :twice :counter :injected :nothing)
               (service-registry-ids registry)))
    (is (= 20 (service-registry-resolve registry :twice)))
    (is (= 20 (service-registry-resolve registry :twice)))
    (is (= 1 singleton-calls))
    (is (= 1 (service-registry-resolve registry :counter)))
    (is (= 2 (service-registry-resolve registry :counter)))
    (is (= 2 transient-calls))
    (is (string= "n=10" (service-registry-resolve registry :injected)))
    (is (null (service-registry-resolve registry :nothing)))
    (is (equal '(:base 10 :twice 20)
               (service-inject registry '(:base :twice))))
    (let ((definition (service-registry-find registry :twice)))
      (is (eq :twice (service-definition-id definition)))
      (is (equal '(:base) (service-definition-dependencies definition)))
      (is (equal '(:base :base) (service-definition-inject definition)))
      (is (eq :singleton (service-definition-scope definition)))
      (is (not (service-definition-value-supplied-p definition)))
      (is (eq :owner (service-definition-owner definition))))
    (is (service-definition-value-supplied-p
         (service-registry-find registry :base)))
    (is (service-registry-unregister registry :injected))
    (is (null (service-registry-find registry :injected)))
    (is (null (service-registry-unregister registry :missing)))
    (effect-dispose base-effect)
    (is (null (service-registry-find registry :base)))
    (is (effect-disposed-p base-effect))
    (service-registry-reset-cache registry)
    (signals missing-service-dependency
      (service-registry-resolve registry :twice))
    (is (= 1 singleton-calls)))
  (let* ((registry (make-service-registry))
         (calls 0)
         (effect (service-registry-register
                  registry :value
                  :factory (lambda (deps context)
                             (declare (ignore deps context))
                             (incf calls)))))
    (is (= 1 (service-registry-resolve registry :value)))
    (is (= 1 (service-registry-resolve registry :value)))
    (service-registry-reset-cache registry)
    (is (= 2 (service-registry-resolve registry :value)))
    (effect-dispose effect)
    (is (null (service-registry-find registry :value))))
  (let* ((registry (make-service-registry))
         (effect (service-registry-register
                  registry :bad-factory
                  :factory (lambda (deps context)
                             (declare (ignore deps context))
                             (error "factory boom")))))
    (declare (ignore effect))
    (handler-case
        (progn
          (service-registry-resolve registry :bad-factory)
          (fail "Expected SERVICE-FACTORY-ERROR."))
      (service-factory-error (condition)
        (is (eq :bad-factory (service-factory-error-service-id condition)))
        (is (typep (service-factory-error-cause condition) 'simple-error)))))
  (let* ((registry (make-service-registry))
         (needs-missing (service-registry-register
                         registry :needs-missing
                         :dependencies '(:missing)
                         :value 1))
         (cycle-a (service-registry-register
                   registry :cycle-a
                   :dependencies '(:cycle-b)
                   :value 1))
         (cycle-b (service-registry-register
                   registry :cycle-b
                   :dependencies '(:cycle-a)
                   :value 2)))
    (declare (ignore needs-missing cycle-a cycle-b))
    (handler-case
        (progn
          (service-registry-resolve registry :needs-missing)
          (fail "Expected MISSING-SERVICE-DEPENDENCY."))
      (missing-service-dependency (condition)
        (is (eq :needs-missing
                (missing-service-dependency-service-id condition)))
        (is (eq :missing (missing-service-dependency-dependency condition)))))
    (handler-case
        (progn
          (service-registry-resolve registry :cycle-a)
          (fail "Expected SERVICE-DEPENDENCY-CYCLE."))
      (service-dependency-cycle (condition)
        (is (equal '(:cycle-a :cycle-b :cycle-a)
                   (service-dependency-cycle-service-ids condition)))))
    (signals unknown-service
      (service-registry-resolve registry :absent)))
  (let ((registry (make-service-registry)))
    (is (typep (service-registry-register registry :base :value 1) 'effect))
    (signals duplicate-service
      (service-registry-register registry :base :value 2))
    (signals unknown-service
      (service-registry-resolve registry :unknown))
    (signals invalid-service-definition
      (service-registry-register registry nil :value 1))
    (signals invalid-service-definition
      (service-registry-register registry :x))
    (signals invalid-service-definition
      (service-registry-register registry :x :factory #'identity :value 1))
    (signals invalid-service-definition
      (service-registry-register registry :x :value 1 :scope :request))
    (signals invalid-service-definition
      (service-registry-register registry :x :factory 42))
    (signals invalid-service-definition
      (service-registry-register registry :x :dependencies 42 :value 1))
    (signals invalid-service-definition
      (service-registry-register registry :x :dependencies '(:a)
                                 :inject '(:key :not-a-dep)
                                 :value 1))
    (signals invalid-service-definition
      (service-registry-register registry :x :dependencies '(:a)
                                 :inject '(:key :a :key :a)
                                 :value 1))
    (signals invalid-service-definition
      (service-inject registry :not-a-list))))

;;; Typed events

(test m14-event-registry-emit-once-and-scoping
  (let* ((registry (make-event-registry))
         (log '())
         (first (event-registry-register
                 registry :demo
                 (lambda (context)
                   (push :low log)
                   (is (string= "hello" (getf (runtime-event-data
                                               (event-context-event context))
                                              :message)))
                   :low)))
         (second (event-registry-register
                  registry :demo
                  (lambda (context)
                    (declare (ignore context))
                    (push :high log)
                    (error "listener boom"))
                  :priority 10
                  :once-p t))
         (third (event-registry-register
                 registry :demo
                 (lambda (context)
                   (declare (ignore context))
                   (push :last log)
                   :last)))
         (event (make-runtime-event :demo
                                    :data (list :message "hello")
                                    :source :test)))
    (is (eq :demo (runtime-event-type event)))
    (is (eq :test (runtime-event-source event)))
    (let ((copy (runtime-event-data event)))
      (setf (getf copy :message) "mutated")
      (is (string= "hello" (getf (runtime-event-data event) :message))))
    (is (= 3 (event-registry-listener-count registry)))
    (let ((listeners (event-registry-listeners registry :type :demo)))
      (is (= 3 (length listeners)))
      (is (typep (first listeners) 'event-listener))
      (is (= 10 (event-listener-priority (first listeners))))
      (is (= 0 (event-listener-priority (second listeners))))
      (is (= 0 (event-listener-priority (third listeners))))
      (let ((context (dispatch-event registry event :mode :emit)))
        (is (equal '(:high :low :last) (reverse log)))
        (is (equal '(nil :low :last) (event-context-results context)))
        (is (= 1 (length (event-context-errors context))))
        (let ((error-entry (first (event-context-errors context))))
          (is (eq (first listeners) (getf error-entry :listener)))
          (is (typep (getf error-entry :condition) 'simple-error)))
        (is (not (event-context-stopped-p context)))
        (is (equal '(:message "hello") (event-context-value context)))))
    (is (= 2 (event-registry-listener-count registry)))
    (is (effect-disposed-p second))
    (setf log nil)
    (let ((context (dispatch-event registry event :mode :emit)))
      (is (equal '(:low :last) (reverse log)))
      (is (equal '(:low :last) (event-context-results context)))
      (is (equal :explicit
                 (event-context-value
                  (dispatch-event registry event
                                  :mode :emit
                                  :value :explicit)))))
    (effect-dispose first)
    (is (= 1 (event-registry-listener-count registry)))
    (effect-dispose first)
    (is (null (effect-dispose first)))
    (is (equal '(:last)
               (event-context-results
                (dispatch-event registry event :mode :emit))))
    (effect-dispose third)
    (is (= 0 (event-registry-listener-count registry)))
    (let ((context (dispatch-event registry event :mode :emit)))
      (is (null (event-context-results context)))))
  (let* ((root (make-scope :name :root))
         (child (scope-child root :name :child))
         (sibling (scope-child root :name :sibling))
         (registry (make-event-registry))
         (log '()))
    (event-registry-register
     registry :scoped
     (lambda (context)
       (declare (ignore context))
       (push :root log)
       :root)
     :scope root)
    (event-registry-register
     registry :scoped
     (lambda (context)
       (declare (ignore context))
       (push :child log)
       :child)
     :scope child)
    (let ((event (make-runtime-event :scoped)))
      (is (null (event-context-results
                 (dispatch-event registry event :mode :emit))))
      (is (null log))
      (is (equal '(:root)
                 (event-context-results
                  (dispatch-event registry event :mode :emit :scope root))))
      (is (equal '(:root :child)
                 (event-context-results
                  (dispatch-event registry event :mode :emit :scope child))))
      (is (equal '(:root)
                 (event-context-results
                  (dispatch-event registry event :mode :emit :scope sibling))))
      (is (eq child
              (event-context-scope
               (dispatch-event registry event :mode :emit :scope child))))
      (is (= 2 (event-registry-listener-count registry)))
      (scope-dispose child)
      (is (= 1 (event-registry-listener-count registry)))
      (setf log nil)
      (is (equal '(:root)
                 (event-context-results
                  (dispatch-event registry event :mode :emit :scope child))))
      (scope-dispose root)
      (is (= 0 (event-registry-listener-count registry)))))
  (let ((registry (make-event-registry)))
    (signals invalid-event
      (event-registry-register registry nil #'identity))
    (signals invalid-event-handler
      (event-registry-register registry :demo nil))
    (signals invalid-event-handler
      (event-registry-register registry :demo #'identity :priority "high"))
    (signals invalid-event-handler
      (event-registry-register registry :demo #'identity :once-p :yes))
    (signals type-error
      (event-registry-register registry :demo #'identity :scope 42))
    (signals invalid-event (make-runtime-event nil))
    (signals invalid-event (make-runtime-event :demo :data '(:odd)))
    (signals invalid-event
      (dispatch-event registry (make-runtime-event :demo) :mode :bogus))
    (signals type-error
      (dispatch-event 42 (make-runtime-event :demo)))))

(test m14-event-dispatch-modes-and-errors
  (let* ((registry (make-event-registry))
         (log '()))
    (event-registry-register
     registry :error
     (lambda (context next)
       (declare (ignore context next))
       (push :first log)
       (error "cascade boom")))
    (event-registry-register
     registry :error
     (lambda (context next)
       (declare (ignore context))
       (push :second log)
       (funcall next)))
    (signals simple-error
      (dispatch-event registry
                      (make-runtime-event :error)
                      :mode :cascade
                      :value :start))
    (is (equal '(:first) (reverse log))))
  (let* ((registry (make-event-registry))
         (log '()))
    (event-registry-register
     registry :serial
     (lambda (context)
       (declare (ignore context))
       (push :one log)
       :one))
    (event-registry-register
     registry :serial
     (lambda (context)
       (declare (ignore context))
       (push :two log)
       nil))
    (event-registry-register
     registry :serial
     (lambda (context)
       (declare (ignore context))
       (push :three log)
       :three))
    (let ((context (dispatch-event registry
                                   (make-runtime-event :serial)
                                   :mode :serial)))
      (is (equal '(:one :two :three) (reverse log)))
      (is (eq :three (event-context-value context)))
      (is (not (event-context-stopped-p context)))
      (is (equal '(:one nil :three) (event-context-results context)))))
  (let* ((registry (make-event-registry))
         (log '()))
    (event-registry-register
     registry :bail
     (lambda (context)
       (declare (ignore context))
       (push :first log)
       :winner))
    (event-registry-register
     registry :bail
     (lambda (context)
       (declare (ignore context))
       (push :second log)
       :loser))
    (let ((context (dispatch-event registry
                                   (make-runtime-event :bail)
                                   :mode :bail)))
      (is (equal '(:first) log))
      (is (eq :winner (event-context-value context)))
      (is (event-context-stopped-p context))
      (is (equal '(:winner) (event-context-results context)))))
  (let* ((registry (make-event-registry))
         (log '()))
    (event-registry-register
     registry :stop
     (lambda (context)
       (push :first log)
       (event-context-stop context :stopped)
       nil))
    (event-registry-register
     registry :stop
     (lambda (context)
       (declare (ignore context))
       (push :second log)))
    (let ((context (dispatch-event registry
                                   (make-runtime-event :stop)
                                   :mode :serial)))
      (is (equal '(:first) log))
      (is (eq :stopped (event-context-value context)))
      (is (event-context-stopped-p context))))
  (let* ((registry (make-event-registry)))
    (event-registry-register
     registry :parallel
     (lambda (context)
       (declare (ignore context))
       :first))
    (event-registry-register
     registry :parallel
     (lambda (context)
       (declare (ignore context))
       (error "parallel boom")))
    (event-registry-register
     registry :parallel
     (lambda (context)
       (declare (ignore context))
       :third))
    (let ((listeners (event-registry-listeners registry :type :parallel))
          (context (dispatch-event registry
                                   (make-runtime-event :parallel)
                                   :mode :parallel)))
      (is (= 3 (length listeners)))
      (is (equal '(:first nil :third) (event-context-results context)))
      (is (= 1 (length (event-context-errors context))))
      (is (eq (second listeners)
              (getf (first (event-context-errors context)) :listener)))
      (is (not (event-context-stopped-p context))))))

(test m14-event-cascade-next-continuation-semantics
  (let* ((registry (make-event-registry))
         (log '()))
    (event-registry-register
     registry :chain
     (lambda (context next)
       (declare (ignore context))
       (push :outer-before log)
       (let ((result (funcall next)))
         (push :outer-after log)
         (format nil "outer(~A)" result))))
    (event-registry-register
     registry :chain
     (lambda (context next)
       (push :inner-before log)
       (setf (event-context-value context) :updated)
       (let ((result (funcall next)))
         (push :inner-after log)
         (concatenate 'string "inner:" result))))
    (let ((context (dispatch-event
                    registry
                    (make-runtime-event :chain)
                    :mode :cascade
                    :value :initial
                    :continuation
                    (lambda ()
                      (push :terminal log)
                      "terminal"))))
      (is (equal (list :outer-before :inner-before
                       :terminal :inner-after :outer-after)
                 (reverse log)))
      (is (equal "outer(inner:terminal)"
                 (event-context-value context)))
      (is (equal '("outer(inner:terminal)" "inner:terminal")
                 (event-context-results context)))
      (is (not (event-context-stopped-p context)))))
  (let* ((registry (make-event-registry))
         (log '())
         (terminal-called-p nil))
    (event-registry-register
     registry :short
     (lambda (context next)
       (declare (ignore context next))
       (push :short log)
       "short-result"))
    (event-registry-register
     registry :short
     (lambda (context next)
       (declare (ignore context))
       (push :never log)
       (funcall next)))
    (let ((context (dispatch-event
                    registry
                    (make-runtime-event :short)
                    :mode :cascade
                    :continuation
                    (lambda ()
                      (setf terminal-called-p t)
                      :terminal))))
      (is (equal '(:short) (reverse log)))
      (is (not terminal-called-p))
      (is (equal "short-result" (event-context-value context)))
      (is (equal '("short-result") (event-context-results context)))))
  (let* ((registry (make-event-registry))
         (terminal-called-p nil))
    (is (equal
         "wrapped:base"
         (event-context-value
          (progn
            (event-registry-register
             registry :alias
             (lambda (context next)
               (declare (ignore context))
               (format nil "wrapped:~A" (funcall next))))
            (dispatch-event
             registry
             (make-runtime-event :alias)
             :mode :waterfall
             :continuation (lambda ()
                             (setf terminal-called-p t)
                             "base"))))))
    (is-true terminal-called-p))
  (let* ((registry (make-event-registry))
         (terminal-calls 0))
    (event-registry-register
     registry :double-next
     (lambda (context next)
       (declare (ignore context))
       (funcall next)
       (funcall next)))
    (signals invalid-event-handler
      (dispatch-event registry
                      (make-runtime-event :double-next)
                      :mode :cascade
                      :continuation (lambda ()
                                      (incf terminal-calls)
                                      :terminal)))
    (is (= 1 terminal-calls)))
  (let* ((registry (make-event-registry))
         (terminal-called-p nil))
    (event-registry-register
     registry :once-cascade
     (lambda (context next)
       (declare (ignore context))
       (funcall next))
     :once-p t)
    (dispatch-event registry
                    (make-runtime-event :once-cascade)
                    :mode :cascade
                    :continuation (lambda ()
                                    (setf terminal-called-p t)
                                    :ok))
    (is-true terminal-called-p)
    (is (= 0 (event-registry-listener-count registry)))))

;;; Scoped registries and agents

(test m14-scoped-tool-provider-skill-and-prompt-registries
  (let* ((root (make-scope :name :root))
         (scope-a (scope-child root :name :agent-a))
         (scope-b (scope-child root :name :agent-b))
         (registry-a (make-tool-registry :scope scope-a))
         (registry-b (make-tool-registry :scope scope-b))
         (base (make-tool-definition :id :base :description "base"))
         (root-shared (make-tool-definition :id :shared :description "root"))
         (a-shared (make-tool-definition :id :shared :description "a"))
         (a-only (make-tool-definition :id :only-a :description "a-only"))
         (b-shared (make-tool-definition :id :shared :description "b"))
         (b-only (make-tool-definition :id :only-b :description "b-only")))
    (is (eq scope-a (tool-registry-scope registry-a)))
    (let ((base-effect (tool-registry-register registry-a base :scope root))
          (root-shared-effect (tool-registry-register registry-a root-shared :scope root))
          (a-shared-effect (tool-registry-register registry-a a-shared :scope scope-a))
          (a-only-effect (tool-registry-register registry-a a-only :scope scope-a))
          (b-shared-effect (tool-registry-register registry-b b-shared :scope scope-b))
          (b-only-effect (tool-registry-register registry-b b-only :scope scope-b)))
      (is (equal '(:base :shared :only-a) (tool-registry-ids registry-a)))
      (is (equal '(:base :shared :only-b) (tool-registry-ids registry-b)))
      (is (eq a-shared (tool-registry-find registry-a :shared)))
      (is (eq b-shared (tool-registry-find registry-b :shared)))
      (is (eq a-only (tool-registry-find registry-a :only-a)))
      (is (null (tool-registry-find registry-b :only-a)))
      (effect-dispose a-shared-effect)
      (is (eq root-shared (tool-registry-find registry-a :shared)))
      (is (eq b-shared (tool-registry-find registry-b :shared)))
      (effect-dispose b-only-effect)
      (is (null (tool-registry-find registry-b :only-b)))
      (is (eq a-only (tool-registry-find registry-a :only-a)))
      (effect-dispose base-effect)
      (effect-dispose root-shared-effect)
      (effect-dispose a-only-effect)
      (effect-dispose b-shared-effect)))
  (let ((registry (make-tool-registry))
        (definition (make-tool-definition :id :local :description "local")))
    (is (eq definition (tool-registry-register registry definition)))
    (signals duplicate-tool (tool-registry-register registry definition))
    (signals invalid-tool-definition (make-tool-registry :scope 42))
    (let ((bad-scope (make-scope :name :bad-tool-scope)))
      (scope-register bad-scope :tool :bad 42)
      (signals invalid-tool-definition
        (tool-registry-find (make-tool-registry :scope bad-scope) :bad)))
    (let ((scope (make-scope :name :attach)))
      (is (eq registry (tool-registry-attach-scope registry scope)))
      (signals invalid-tool-definition
        (tool-registry-attach-scope registry scope))))
  (let* ((root (make-scope :name :provider-root))
         (scope-a (scope-child root :name :provider-a))
         (scope-b (scope-child root :name :provider-b))
         (base-a (make-fake-provider :id :base))
         (base-b (make-fake-provider :id :base))
         (root-shared (make-fake-provider :id :shared))
         (a-shared (make-fake-provider :id :shared))
         (b-shared (make-fake-provider :id :shared))
         (registry-a (make-provider-registry
                      :scope scope-a
                      :providers (list base-a)))
         (registry-b (make-provider-registry
                      :scope scope-b
                      :providers (list base-b))))
    (is (eq scope-a (provider-registry-scope registry-a)))
    (let ((root-effect (provider-registry-register
                        registry-a root-shared :scope root))
          (a-effect (provider-registry-register
                     registry-a a-shared :scope scope-a))
          (b-effect (provider-registry-register
                     registry-b b-shared :scope scope-b)))
      (is (equal '(:base :shared) (provider-registry-ids registry-a)))
      (is (eq a-shared (provider-registry-find registry-a :shared)))
      (is (eq b-shared (provider-registry-find registry-b :shared)))
      (is (eq base-a (provider-registry-find registry-a :base)))
      (effect-dispose a-effect)
      (is (eq root-shared (provider-registry-find registry-a :shared)))
      (is (eq b-shared (provider-registry-find registry-b :shared)))
      (effect-dispose root-effect)
      (is (null (provider-registry-find registry-a :shared)))
      (effect-dispose b-effect))
    (signals provider-error (make-provider-registry :scope 42))
    (let ((unattached (make-provider-registry)))
      (is (eq unattached (provider-registry-attach-scope unattached scope-a)))
      (signals provider-error
        (provider-registry-attach-scope unattached scope-a)))
    (let ((bad-scope (make-scope :name :bad-provider-scope)))
      (scope-register bad-scope :provider :bad 42)
      (signals provider-error
        (provider-registry-find
         (make-provider-registry :scope bad-scope)
         :bad))))
  (let* ((root (make-scope :name :skill-root))
         (scope-a (scope-child root :name :skill-a))
         (base (make-skill :id :base :instructions "Base."))
         (root-shared (make-skill :id :shared :instructions "Root."))
         (a-shared (make-skill :id :shared :instructions "A."))
         (a-only (make-skill :id :only-a :instructions "Only A."))
         (registry (make-skill-registry :scope scope-a :skills (list base))))
    (is (eq scope-a (skill-registry-scope registry)))
    (let ((root-effect (skill-registry-register registry root-shared :scope root))
          (a-effect (skill-registry-register registry a-shared :scope scope-a))
          (only-effect (skill-registry-register registry a-only :scope scope-a)))
      (is (equal '(:base :shared :only-a) (skill-registry-ids registry)))
      (is (eq a-shared (skill-registry-find registry :shared)))
      (is (eq a-shared (resolve-skill registry :shared)))
      (effect-dispose a-effect)
      (is (eq root-shared (skill-registry-find registry :shared)))
      (effect-dispose only-effect)
      (is (equal '(:base :shared) (skill-registry-ids registry)))
      (effect-dispose root-effect)
      (is (null (skill-registry-find registry :shared))))
    (signals duplicate-skill
      (skill-registry-register registry base))
    (signals invalid-skill (make-skill-registry :scope 42))
    (let ((unattached (make-skill-registry)))
      (is (eq unattached (skill-registry-attach-scope unattached scope-a)))
      (signals invalid-skill (skill-registry-attach-scope unattached scope-a)))
    (let ((bad-scope (make-scope :name :bad-skill-scope)))
      (scope-register bad-scope :skill :bad 42)
      (signals invalid-skill
        (skill-registry-find
         (make-skill-registry :scope bad-scope)
         :bad))))
  (let* ((root (make-scope :name :prompt-root))
         (scope-a (scope-child root :name :prompt-a))
         (base (make-prompt-section :name :base :content "Base."))
         (root-shared (make-prompt-section :name :shared :content "Root."))
         (a-shared (make-prompt-section :name :shared :content "A."))
         (a-extra (make-prompt-section :name :extra :content "Extra."))
         (registry (make-prompt-section-registry
                    :scope scope-a
                    :sections (list base))))
    (is (eq scope-a (prompt-registry-scope registry)))
    (let ((root-effect (prompt-registry-register registry root-shared :scope root))
          (a-effect (prompt-registry-register registry a-shared :scope scope-a))
          (extra-effect (prompt-registry-register registry a-extra :scope scope-a)))
      (is (equal '(:base :shared :extra)
                 (mapcar #'prompt-section-name (prompt-registry-sections registry))))
      (is (string= "A." (prompt-section-content
                         (prompt-registry-find registry :shared))))
      (effect-dispose a-effect)
      (is (string= "Root." (prompt-section-content
                            (prompt-registry-find registry :shared))))
      (is (equal '(:base :shared :extra)
                 (mapcar #'prompt-section-name (prompt-registry-sections registry))))
      (effect-dispose extra-effect)
      (is (equal '(:base :shared)
                 (mapcar #'prompt-section-name (prompt-registry-sections registry))))
      (effect-dispose root-effect)
      (is (null (prompt-registry-find registry :shared))))
    (signals duplicate-prompt-section
      (prompt-registry-register registry base))
    (signals invalid-prompt-registry
      (make-prompt-section-registry :scope 42))
    (let ((unattached (make-prompt-section-registry)))
      (is (eq unattached (prompt-registry-attach-scope unattached scope-a)))
      (signals invalid-prompt-registry
        (prompt-registry-attach-scope unattached scope-a)))
    (let ((bad-scope (make-scope :name :bad-prompt-scope)))
      (scope-register bad-scope :prompt :bad 42)
      (signals invalid-prompt-registry
        (prompt-registry-find
         (make-prompt-section-registry :scope bad-scope)
         :bad)))))

(test m14-agents-and-subagents-honor-scopes
  (let* ((scope (make-scope :name :agent-scope))
         (context (make-context))
         (definition (make-tool-definition :id :scoped :description "scoped"))
         (effect (scope-register scope :tool :scoped definition)))
    (let ((agent (make-standalone-agent :context context
                             :provider-id :fake
                             :model "test-model"
                             :scope scope)))
      (is (eq scope (agent-scope agent)))
      (is (eq scope (tool-registry-scope (agent-tool-registry agent))))
      (is (eq definition
              (tool-registry-find (agent-tool-registry agent) :scoped)))
      (effect-dispose effect)
      (is (null (tool-registry-find (agent-tool-registry agent) :scoped))))
    (let* ((local (make-tool-definition :id :local :description "local"))
           (registry (make-tool-registry :definitions (list local)))
           (agent (progn
                    (tool-registry-attach-scope registry scope)
                    (make-standalone-agent :context context
                                :provider-id :fake
                                :model "test-model"
                                :scope scope
                                :tool-registry registry))))
      (is (eq registry (agent-tool-registry agent)))
      (is (equal '(:local) (tool-registry-ids (agent-tool-registry agent)))))
    (scope-dispose scope)
    (signals invalid-agent-configuration
      (make-standalone-agent :context context
                  :provider-id :fake
                  :model "test-model"
                  :scope scope))
    (signals invalid-agent-configuration
      (make-standalone-agent :context context
                  :provider-id :fake
                  :model "test-model"
                  :scope 42)))
  (let* ((scope (make-scope :name :orchestrator))
         (context (make-context))
         (provider (make-fake-provider :id :fake :responses (list "done"))))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (let ((subagent (make-standalone-subagent :id :worker
                                   :provider-id :fake
                                   :model "test-model"
                                   :scope scope)))
      (is (eq scope (subagent-scope subagent)))
      (is (eq scope (tool-registry-scope (subagent-tool-registry subagent))))
      (let* ((result (run-subagent context subagent "hello"))
             (agent (subagent-run-result-agent result))
             (run-scope (agent-scope agent)))
        (is (eq :ok (subagent-run-result-status result)))
        (is (string= "done" (subagent-run-result-output result)))
        (is (typep run-scope 'scope))
        (is (not (eq scope run-scope)))
        (is (eq scope (scope-parent run-scope)))
        (is (scope-disposed-p run-scope))
        (is (not (member run-scope (scope-children scope) :test #'eq))))
      (is (not (scope-disposed-p scope)))
      (scope-dispose scope)
      (signals invalid-subagent
        (make-standalone-subagent :id :worker
                       :provider-id :fake
                       :model "test-model"
                       :scope scope))
      (let ((unscoped (make-standalone-subagent :id :unscoped
                                     :provider-id :fake
                                     :model "test-model")))
        (is (null (subagent-scope unscoped)))
        (is (typep (subagent-tool-registry unscoped) 'tool-registry))))))

;;; Plugin contributions, lifecycle, and transactions

(test m14-plugin-effect-service-and-listener-lifecycle
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (log '())
         (captured-scope nil)
         (plugin
           (make-kernel-v2-plugin
            :contrib
            :on-start
            (lambda (plugin context)
              (declare (ignore plugin))
              (is (eq kernel (current-kernel)))
              (is (eq :contrib (current-plugin-id)))
              (let ((plugin-scope (current-plugin-scope)))
                (setf captured-scope plugin-scope)
                (is (typep plugin-scope 'scope))
                (is (eq plugin-scope (kernel-plugin-scope kernel :contrib)))
                (plugin-register-effect (lambda () (push :effect log))
                                        :description "plugin effect")
                (plugin-provide-service :answer :value 42)
                (plugin-contribute
                 :tool :plugin-tool
                 (make-tool-definition :id :plugin-tool :description "Plugin."))
                (plugin-listen-event
                 :ping
                 (lambda (event-context)
                   (declare (ignore event-context))
                   (push :ping log)
                   :pong)))
              (context-set context :plugin-key :value))
            :on-stop
            (lambda (plugin context)
              (declare (ignore plugin context))
              (push :stopped log)))))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (eq :started (plugin-status plugin)))
    (is (eq :value (context-get context :plugin-key)))
    (is (= 42 (service-registry-resolve (kernel-service-registry kernel) :answer)))
    (is (equal '(:pong)
               (event-context-results (kernel-dispatch-event kernel :ping))))
    (is (member :ping log))
    (multiple-value-bind (tool found-p)
        (scope-find captured-scope :tool :plugin-tool)
      (is (not (null found-p)))
      (is (eq :plugin-tool (tool-definition-id tool))))
    (kernel-stop kernel)
    (is (eq :stopped (plugin-status plugin)))
    (is (member :effect log))
    (is (eq :stopped (kernel-state kernel)))
    (is (null (kernel-plugin-scope kernel :contrib)))
    (is (scope-disposed-p captured-scope))
    (is (null (service-registry-find (kernel-service-registry kernel) :answer)))
    (is (= 0 (event-registry-listener-count (kernel-event-registry kernel))))
    (signals invalid-scope (plugin-register-effect #'identity))
    (signals invalid-scope (plugin-contribute :tool :x :y))
    (signals invalid-service-definition (plugin-provide-service :x :value 1))
    (signals invalid-event-handler (plugin-listen-event :x #'identity)))
  (let* ((kernel (make-kernel))
         (effect-ran nil)
         (plugin
           (make-kernel-v2-plugin
            :bad
            :on-start
            (lambda (plugin context)
              (declare (ignore plugin context))
              (plugin-register-effect (lambda () (setf effect-ran t)))
              (plugin-provide-service :bad-svc :value 1)
              (plugin-listen-event :bad-event
                                   (lambda (event-context)
                                     (declare (ignore event-context))
                                     nil))
              (error "synthetic start failure")))))
    (kernel-register-plugin kernel plugin)
    (signals simple-error (kernel-start kernel))
    (is (not (null effect-ran)))
    (is (eq :failed (plugin-status plugin)))
    (is (eq :stopped (kernel-state kernel)))
    (is (null (kernel-plugin-scope kernel :bad)))
    (is (null (service-registry-find (kernel-service-registry kernel) :bad-svc)))
    (is (= 0 (event-registry-listener-count (kernel-event-registry kernel)))))
  (let* ((kernel (make-kernel))
         (effect-ran nil)
         (plugin
           (make-kernel-v2-plugin
            :bad-init
            :on-initialize
            (lambda (plugin context)
              (declare (ignore plugin context))
              (plugin-register-effect (lambda () (setf effect-ran t)))
              (error "synthetic initialize failure")))))
    (kernel-register-plugin kernel plugin)
    (signals simple-error (kernel-start kernel))
    (is (not (null effect-ran)))
    (is (eq :failed (plugin-status plugin)))
    (is (null (kernel-plugin-scope kernel :bad-init)))))

(test m14-effect-fibers-own-registration-effects
  (let* ((scope (make-scope :name :fiber-owner))
         (disposed nil)
         (fiber (make-effect-fiber :scope scope :id :fiber-test :kind :plugin))
         (effect (make-effect (lambda () (setf disposed t))
                              :description "fiber effect")))
    (is (eq scope (effect-fiber-scope fiber)))
    (is (eq :fiber-test (effect-fiber-id fiber)))
    (is (eq :plugin (effect-fiber-kind fiber)))
    (effect-fiber-own fiber effect)
    (effect-fiber-own fiber effect)
    (is (eq :fiber-test (effect-owner effect)))
    (is (= 1 (length (scope-owned-effects scope))))
    (let ((summary (first (scope-effect-summaries scope))))
      (is (equal "fiber effect" (getf summary :description)))
      (is (eq :fiber-test (getf summary :owner)))
      (is (not (getf summary :disposed-p)))
      (is (not (getf summary :failed-p))))
    (effect-dispose effect)
    (is (not (null disposed)))
    (is (null (scope-owned-effects scope :include-disposed nil)))
    (is (getf (first (scope-effect-summaries scope)) :disposed-p)))
  (let* ((root (make-scope :name :fiber-root))
         (child (make-scope :parent root :name :fiber-child))
         (captured-effect nil))
    (with-effect-fiber (fiber child :id :cross-scope :kind :plugin)
      (is (eq fiber (current-effect-fiber)))
      (is (eq :cross-scope (effect-fiber-id fiber)))
      (setf captured-effect
            (scope-register root :test :cross-scope-item :value)))
    (is (eq :cross-scope (effect-owner captured-effect)))
    (is (= 1 (length (scope-owned-effects root))))
    (is (= 1 (length (scope-owned-effects child))))
    (scope-dispose child)
    (multiple-value-bind (value found-p)
        (scope-find root :test :cross-scope-item)
      (declare (ignore value))
      (is (not found-p)))
    (scope-dispose root)))

(test m14-plugin-registrations-share-effect-ownership-and-reporting
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (tool-registry (make-tool-registry))
         (tool-executor (make-tool-executor))
         (definition (make-tool-definition
                      :id :fiber-tool
                      :description "Tool registered through an effect fiber."))
         (handler (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    :ok))
         (permission (make-tool-permission :tool-id :fiber-tool))
         (plugin
           (make-kernel-v2-plugin
            :fiber-owner
            :on-start
            (lambda (plugin context)
              (declare (ignore plugin))
              (let ((fiber (current-effect-fiber)))
                (is (not (null fiber)))
                (is (eq :fiber-owner (effect-fiber-id fiber)))
                (is (eq :plugin (effect-fiber-kind fiber))))
              (context-set context :fiber-override :overridden)
              (context-set context :fiber-new :new)
              (service-registry-register (kernel-service-registry kernel)
                                         :fiber-service
                                         :value :available)
              (context-install-service context
                                       :fiber-context-service
                                       :context-service)
              (event-registry-register (kernel-event-registry kernel)
                                       :fiber-event
                                       (lambda (event-context)
                                         (declare (ignore event-context))
                                         nil))
              (tool-registry-register tool-registry definition)
              (tool-executor-register tool-executor :fiber-tool handler)
              (tool-executor-register-permission tool-executor permission)
              (scope-register (kernel-root-scope kernel)
                              :test :fiber-contribution :contributed)))))
    (context-set context :fiber-override :original)
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (eq :overridden (context-get context :fiber-override)))
    (is (eq :new (context-get context :fiber-new)))
    (is (eq :available
            (service-registry-resolve (kernel-service-registry kernel)
                                      :fiber-service)))
    (is (eq :context-service
            (context-resolve-service context :fiber-context-service)))
    (is (= 1 (event-registry-listener-count (kernel-event-registry kernel))))
    (is (eq definition (tool-registry-find tool-registry :fiber-tool)))
    (is (eq handler (tool-executor-find tool-executor :fiber-tool)))
    (is (eq permission
            (tool-executor-find-permission tool-executor :fiber-tool)))
    (multiple-value-bind (value found-p)
        (scope-find (kernel-root-scope kernel) :test :fiber-contribution)
      (is (not (null found-p)))
      (is (eq :contributed value)))
    (let* ((info (make-plugin-info plugin kernel))
           (effects (plugin-info-owned-effects info))
           (descriptions (mapcar (lambda (entry)
                                   (getf entry :description))
                                 effects)))
      (is (= 9 (length effects)))
      (is-true (every (lambda (entry)
                   (and (eq :fiber-owner (getf entry :owner))
                        (not (getf entry :disposed-p))))
                 effects))
      (is-true (some (lambda (description)
                  (search "CONTEXT KEY :FIBER-OVERRIDE"
                          (string-upcase description)))
                descriptions))
      (is-true (some (lambda (description)
                  (search "SERVICE :FIBER-SERVICE"
                          (string-upcase description)))
                descriptions))
      (is-true (some (lambda (description)
                  (search "SERVICE :FIBER-CONTEXT-SERVICE"
                          (string-upcase description)))
                descriptions))
      (is-true (some (lambda (description)
                  (search "EVENT LISTENER :FIBER-EVENT"
                          (string-upcase description)))
                descriptions))
      (is-true (some (lambda (description)
                  (search "TOOL DEFINITION :FIBER-TOOL"
                          (string-upcase description)))
                descriptions))
      (is-true (some (lambda (description)
                  (search "TOOL HANDLER :FIBER-TOOL"
                          (string-upcase description)))
                descriptions))
      (is-true (some (lambda (description)
                  (search "TOOL PERMISSION :FIBER-TOOL"
                          (string-upcase description)))
                descriptions))
      (is-true (some (lambda (description)
                  (search "SCOPE CONTRIBUTION :TEST/:FIBER-CONTRIBUTION"
                          (string-upcase description)))
                descriptions))
      (is (equal effects (kernel-plugin-owned-effects kernel :fiber-owner))))
    (kernel-stop kernel)
    (is (eq :original (context-get context :fiber-override)))
    (is (not (context-has-p context :fiber-new)))
    (is (null (service-registry-find (kernel-service-registry kernel)
                                     :fiber-service)))
    (is (null (service-registry-find (kernel-service-registry kernel)
                                     :fiber-context-service)))
    (is (= 0 (event-registry-listener-count (kernel-event-registry kernel))))
    (is (null (tool-registry-find tool-registry :fiber-tool)))
    (is (null (tool-executor-find tool-executor :fiber-tool)))
    (is (null (tool-executor-find-permission tool-executor :fiber-tool)))
    (multiple-value-bind (value found-p)
        (scope-find (kernel-root-scope kernel) :test :fiber-contribution)
      (declare (ignore value))
      (is (not found-p)))))

(test m14-plugin-owns-local-provider-prompt-and-skill-registrations
  (let* ((kernel (make-kernel :context (make-context)))
         (provider-registry (make-provider-registry))
         (prompt-registry (make-prompt-section-registry))
         (skill-registry (make-skill-registry))
         (provider (make-fake-provider :id :local-provider
                                       :responses (list "ok")))
         (prompt (make-prompt-section :name :local-prompt :content "Prompt."))
         (skill (make-skill :id :local-skill :instructions "Skill."))
         (plugin
           (make-kernel-v2-plugin
            :local-owner
            :on-start
            (lambda (plugin context)
              (declare (ignore plugin context))
              (provider-registry-register provider-registry provider)
              (prompt-registry-register prompt-registry prompt)
              (skill-registry-register skill-registry skill)))))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (eq provider
            (provider-registry-find provider-registry :local-provider)))
    (is (eq prompt
            (prompt-registry-find prompt-registry :local-prompt)))
    (is (eq skill
            (skill-registry-find skill-registry :local-skill)))
    (let* ((info (make-plugin-info plugin kernel))
           (effects (plugin-info-owned-effects info))
           (descriptions (mapcar (lambda (entry)
                                   (getf entry :description))
                                 effects)))
      (is (= 3 (length effects)))
      (is-true (every (lambda (entry)
                        (and (eq :local-owner (getf entry :owner))
                             (not (getf entry :disposed-p))))
                      effects))
      (is-true (some (lambda (description)
                       (search "PROVIDER :LOCAL-PROVIDER"
                               (string-upcase description)))
                     descriptions))
      (is-true (some (lambda (description)
                       (search "PROMPT SECTION :LOCAL-PROMPT"
                               (string-upcase description)))
                     descriptions))
      (is-true (some (lambda (description)
                       (search "SKILL :LOCAL-SKILL"
                               (string-upcase description)))
                     descriptions))
      (is (equal effects
                 (kernel-plugin-owned-effects kernel :local-owner))))
    (is (eq plugin (kernel-unload-plugin kernel :local-owner)))
    (is (null (provider-registry-find provider-registry :local-provider)))
    (is (null (prompt-registry-find prompt-registry :local-prompt)))
    (is (null (skill-registry-find skill-registry :local-skill)))
    (let* ((transaction (car (last (kernel-transactions kernel))))
           (effects (plugin-transaction-owned-effects transaction)))
      (is (eq :unload (plugin-transaction-operation transaction)))
      (is (eq :committed (plugin-transaction-status transaction)))
      (is (= 3 (length effects)))
      (is-true (every (lambda (entry) (getf entry :disposed-p)) effects)))
    (kernel-stop kernel)))

(test m14-plugin-transaction-report-lists-owned-effects
  (let* ((plane (make-control-plane))
         (context (make-context))
         (kernel (make-kernel :context context))
         (old
           (make-kernel-v2-plugin
            :owner
            :on-start
            (lambda (plugin context)
              (declare (ignore plugin))
              (context-set context :owner-key :old)
              (plugin-register-effect
               (lambda ()
                 (declare (ignore)))
               :description "old explicit effect"))))
         (new
           (make-kernel-v2-plugin
            :owner
            :on-start
            (lambda (plugin context)
              (declare (ignore plugin))
              (context-set context :owner-key :new)
              (plugin-register-effect
               (lambda ()
                 (declare (ignore)))
               :description "new explicit effect")))))
    (control-kernel-register plane :main kernel)
    (kernel-register-plugin kernel old)
    (kernel-start kernel)
    (is (= 2 (length (plugin-info-owned-effects (make-plugin-info old kernel)))))
    (let* ((plugins (plugins-data plane :main))
           (entry (find :owner plugins
                        :key (lambda (plugin) (getf plugin :id)))))
      (is (not (null entry)))
      (is (= 2 (length (getf entry :owned-effects)))))
    (kernel-replace-plugin kernel :owner new)
    (let* ((transaction (car (last (kernel-transactions kernel))))
           (effects (plugin-transaction-owned-effects transaction))
           (descriptions (mapcar (lambda (entry)
                                   (getf entry :description))
                                 effects)))
      (is (eq :replace (plugin-transaction-operation transaction)))
      (is (eq :committed (plugin-transaction-status transaction)))
      (is (= 4 (length effects)))
      (is-true (some (lambda (description)
                  (search "old explicit effect" description))
                descriptions))
      (is-true (some (lambda (description)
                  (search "new explicit effect" description))
                descriptions))
      (is-true (some (lambda (entry) (getf entry :disposed-p)) effects))
      (is-true (some (lambda (entry) (not (getf entry :disposed-p))) effects)))
    (let* ((transactions (kernel-transactions-data plane :main))
           (reported (car (last transactions))))
      (is (eq :replace (getf reported :operation)))
      (is (= 4 (length (getf reported :owned-effects)))))
    (is (eq :new (context-get context :owner-key)))
    (is (eq new (kernel-unload-plugin kernel :owner)))
    (let* ((transaction (car (last (kernel-transactions kernel))))
           (effects (plugin-transaction-owned-effects transaction)))
      (is (eq :unload (plugin-transaction-operation transaction)))
      (is (eq :committed (plugin-transaction-status transaction)))
      (is (= 2 (length effects)))
      (is-true (every (lambda (entry) (getf entry :disposed-p)) effects)))
    (let* ((transactions (kernel-transactions-data plane :main))
           (reported (car (last transactions))))
      (is (eq :unload (getf reported :operation)))
      (is (= 2 (length (getf reported :owned-effects)))))
    (is (not (context-has-p context :owner-key)))))

(test m14-transactional-unload-and-replace
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (kernel (make-kernel :context context))
         (log '()))
    (context-set context +diagnostics-context-key+ sink)
    (let ((plugin
            (make-kernel-v2-plugin
             :svc
             :on-start
             (lambda (plugin context)
               (declare (ignore plugin context))
               (plugin-register-effect (lambda () (push :disposed log)))
               (plugin-provide-service :svc :value :ok)
               (plugin-listen-event :evt
                                    (lambda (event-context)
                                      (declare (ignore event-context))
                                      :handled))))))
      (kernel-register-plugin kernel plugin)
      (kernel-start kernel)
      (is (eq :ok (service-registry-resolve (kernel-service-registry kernel) :svc)))
      (is (= 1 (event-registry-listener-count (kernel-event-registry kernel))))
      (is (eq plugin (kernel-unload-plugin kernel :svc)))
      (is (eq :unregistered (plugin-status plugin)))
      (is (member :disposed log))
      (is (null (service-registry-find (kernel-service-registry kernel) :svc)))
      (is (= 0 (event-registry-listener-count (kernel-event-registry kernel))))
      (is (kernel-running-p kernel))
      (let ((transaction (car (last (kernel-transactions kernel)))))
        (is (eq :unload (plugin-transaction-operation transaction)))
        (is (eq :svc (plugin-transaction-plugin-id transaction)))
        (is (eq :committed (plugin-transaction-status transaction))))))
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (kernel (make-kernel :context context))
         (log '())
         (plugin
           (make-kernel-v2-plugin
            :sticky
            :on-start
            (lambda (plugin context)
              (declare (ignore plugin))
              (plugin-register-effect (lambda () (push :disposed log)))
              (plugin-provide-service :sticky :value :kept)
              (plugin-listen-event :evt
                                   (lambda (event-context)
                                     (declare (ignore event-context))
                                     :kept))
              (context-set context :sticky-key :kept))
            :on-stop
            (lambda (plugin context)
              (declare (ignore plugin context))
              (push :stop-failed log)
              (error "synthetic stop failure")))))
    (context-set context +diagnostics-context-key+ sink)
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (handler-case
        (progn
          (kernel-unload-plugin kernel :sticky)
          (fail "Expected PLUGIN-UNLOAD-ERROR."))
      (plugin-unload-error (condition)
        (is (eq :unload (plugin-transaction-error-operation condition)))
        (is (eq :sticky (plugin-transaction-error-plugin-id condition)))
        (is (typep (plugin-transaction-error-cause condition) 'simple-error))
        (is (null (plugin-transaction-error-rollback-errors condition)))))
    (is (eq plugin (kernel-find-plugin kernel :sticky)))
    (is (eq :started (plugin-status plugin)))
    (is (kernel-running-p kernel))
    (is (eq :kept (context-get context :sticky-key)))
    (is (eq :kept (service-registry-resolve (kernel-service-registry kernel) :sticky)))
    (is (= 1 (event-registry-listener-count (kernel-event-registry kernel))))
    (is (member :stop-failed log))
    (is (not (member :disposed log)))
    (let ((transaction (car (last (kernel-transactions kernel)))))
      (is (eq :unload (plugin-transaction-operation transaction)))
      (is (eq :failed (plugin-transaction-status transaction))))
    (is (some (lambda (entry)
                (and (eq :error (getf entry :level))
                     (search "UNLOAD FAILED"
                             (string-upcase (getf entry :message)))))
              (recording-diagnostics-entries sink))))
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (log '())
         (old-scope nil)
         (old (make-kernel-v2-plugin
               :alpha
               :on-start
               (lambda (plugin context)
                 (declare (ignore plugin))
                 (setf old-scope (current-plugin-scope))
                 (push :old-start log)
                 (plugin-register-effect (lambda () (push :old-dispose log)))
                 (plugin-provide-service :share :value :old)
                 (plugin-listen-event :ev
                                      (lambda (event-context)
                                        (declare (ignore event-context))
                                        :old))
                 (context-set context :owner :old))))
         (new (make-kernel-v2-plugin
               :alpha
               :on-start
               (lambda (plugin context)
                 (declare (ignore plugin))
                 (push :new-start log)
                 (plugin-register-effect (lambda () (push :new-dispose log)))
                 (plugin-provide-service :share :value :new)
                 (plugin-listen-event :ev
                                      (lambda (event-context)
                                        (declare (ignore event-context))
                                        :new))
                 (context-set context :owner :new)))))
    (kernel-register-plugin kernel old)
    (kernel-start kernel)
    (is (eq :old (service-registry-resolve (kernel-service-registry kernel) :share)))
    (is (equal '(:old)
               (event-context-results (kernel-dispatch-event kernel :ev))))
    (is (eq new (kernel-replace-plugin kernel :alpha new)))
    (is (eq :unregistered (plugin-status old)))
    (is (eq :started (plugin-status new)))
    (is (eq new (kernel-find-plugin kernel :alpha)))
    (is (eq :new (context-get context :owner)))
    (is (scope-disposed-p old-scope))
    (is (not (eq old-scope (kernel-plugin-scope kernel :alpha))))
    (is (eq :new (service-registry-resolve (kernel-service-registry kernel) :share)))
    (is (equal '(:new)
               (event-context-results (kernel-dispatch-event kernel :ev))))
    (is (member :old-dispose log))
    (let ((transaction (car (last (kernel-transactions kernel)))))
      (is (eq :replace (plugin-transaction-operation transaction)))
      (is (eq :committed (plugin-transaction-status transaction))))
    (is (kernel-running-p kernel)))
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (log '())
         (old-starts 0)
         (old (make-kernel-v2-plugin
               :alpha
               :on-start
               (lambda (plugin context)
                 (declare (ignore plugin))
                 (incf old-starts)
                 (push :old-start log)
                 (plugin-register-effect (lambda () (push :old-dispose log)))
                 (plugin-provide-service :share :value :old)
                 (plugin-listen-event :ev
                                      (lambda (event-context)
                                        (declare (ignore event-context))
                                        :old))
                 (context-set context :owner :old))))
         (new (make-kernel-v2-plugin
               :alpha
               :on-start
               (lambda (plugin context)
                 (declare (ignore plugin))
                 (push :new-start log)
                 (plugin-register-effect (lambda () (push :new-dispose log)))
                 (plugin-provide-service :share :value :new)
                 (plugin-listen-event :ev
                                      (lambda (event-context)
                                        (declare (ignore event-context))
                                        :new))
                 (context-set context :new-only :leaked)
                 (context-set context :owner :new)
                 (error "new start failure")))))
    (kernel-register-plugin kernel old)
    (kernel-start kernel)
    (handler-case
        (progn
          (kernel-replace-plugin kernel :alpha new)
          (fail "Expected PLUGIN-REPLACE-ERROR."))
      (plugin-replace-error (condition)
        (is (eq :replace (plugin-transaction-error-operation condition)))
        (is (eq :alpha (plugin-transaction-error-plugin-id condition)))
        (is (typep (plugin-transaction-error-cause condition) 'simple-error))
        (is (search "new start failure"
                    (princ-to-string (plugin-transaction-error-cause condition))))
        (is (null (plugin-transaction-error-rollback-errors condition)))))
    (is (kernel-running-p kernel))
    (is (eq :started (plugin-status old)))
    (is (eq :failed (plugin-status new)))
    (is (eq old (kernel-find-plugin kernel :alpha)))
    (is (not (member new (kernel-plugins kernel) :test #'eq)))
    (is (= 2 old-starts))
    (is (eq :old (context-get context :owner)))
    (is (not (context-has-p context :new-only)))
    (is (eq :old (service-registry-resolve (kernel-service-registry kernel) :share)))
    (is (equal '(:old)
               (event-context-results (kernel-dispatch-event kernel :ev))))
    (is (member :new-dispose log))
    (is (member :old-dispose log))
    (let ((transaction (car (last (kernel-transactions kernel)))))
      (is (eq :replace (plugin-transaction-operation transaction)))
      (is (eq :rolled-back (plugin-transaction-status transaction)))
      (is (typep (plugin-transaction-condition transaction) 'simple-error)))
    (kernel-stop kernel))
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (old-starts 0)
         (old (make-kernel-v2-plugin
               :alpha
               :on-start
               (lambda (plugin context)
                 (declare (ignore plugin context))
                 (incf old-starts)
                 (when (> old-starts 1)
                   (error "old restart failure"))
                 (plugin-provide-service :old :value :ok))))
         (new (make-kernel-v2-plugin
               :alpha
               :on-start
               (lambda (plugin context)
                 (declare (ignore plugin context))
                 (error "new failure")))))
    (kernel-register-plugin kernel old)
    (kernel-start kernel)
    (handler-case
        (progn
          (kernel-replace-plugin kernel :alpha new)
          (fail "Expected PLUGIN-REPLACE-ERROR."))
      (plugin-replace-error (condition)
        (is (= 1 (length (plugin-transaction-error-rollback-errors condition))))
        (is (typep (first (plugin-transaction-error-rollback-errors condition))
                   'simple-error))))
    (is (eq :failed (plugin-status old)))
    (is (eq old (kernel-find-plugin kernel :alpha)))
    (let ((transaction (car (last (kernel-transactions kernel)))))
      (is (eq :rollback-failed (plugin-transaction-status transaction)))
      (is (= 1 (length (plugin-transaction-rollback-errors transaction)))))))

;;; Minimal kernel configuration protocol and control introspection

(defclass kernel-v2-test-configuration ()
  ((layers :initarg :layers
           :initform nil
           :accessor kernel-v2-test-configuration-layers)
   (effective :initarg :effective
              :initform nil
              :accessor kernel-v2-test-configuration-effective)
   (schema :initarg :schema
           :initform nil
           :accessor kernel-v2-test-configuration-schema)
   (dump-error :initarg :dump-error
               :initform nil
               :accessor kernel-v2-test-configuration-dump-error))
  (:documentation "Test double implementing the minimal kernel configuration protocol."))

(defmethod ailh-kernel:kernel-configuration-p ((config kernel-v2-test-configuration))
  (declare (ignore config))
  t)

(defmethod ailh-kernel:kernel-configuration-dump ((config kernel-v2-test-configuration))
  (let ((error-value (kernel-v2-test-configuration-dump-error config)))
    (when error-value
      (error error-value)))
  (list :layers (copy-tree (kernel-v2-test-configuration-layers config))
        :effective (copy-tree (kernel-v2-test-configuration-effective config))
        :schema (copy-tree (kernel-v2-test-configuration-schema config))))

(test m14-kernel-config-protocol
  (is (kernel-configuration-p nil))
  (is (not (kernel-configuration-p 42)))
  (signals invalid-kernel-configuration (make-kernel :config 42))
  (let* ((schema (list (list :key :token :type "STRING" :type-spec 'string
                             :required-p t :default-supplied-p nil :default nil)
                       (list :key :port :type "INTEGER" :type-spec 'integer
                             :required-p nil :default-supplied-p t :default 7)))
         (layers (list (list :name :project :priority 30
                             :values (list :token "abc" :port 9))))
         (config (make-instance 'kernel-v2-test-configuration
                                :layers layers
                                :effective (list :token "abc" :port 9)
                                :schema schema))
         (kernel (make-kernel :config config)))
    (is (eq config (kernel-config kernel)))
    (is (equal (list :token "abc" :port 9)
               (kernel-effective-config kernel)))
    (is (eq config (kernel-config kernel)))
    (let ((copy (kernel-effective-config kernel)))
      (setf (getf copy :token) "mutated")
      (is (equal (list :token "abc" :port 9)
                 (kernel-effective-config kernel))))
    (is (equal (list :layers layers
                     :effective (list :token "abc" :port 9)
                     :schema schema)
               (kernel-configuration-dump (kernel-config kernel))))
    (is (eq kernel (kernel-start kernel)))
    (kernel-stop kernel)))

(test m14-kernel-config-startup-diagnostics
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (config (make-instance 'kernel-v2-test-configuration
                                :dump-error "configuration rejected"))
         (kernel (make-kernel :context context :config config)))
    (context-set context +diagnostics-context-key+ sink)
    (signals simple-error (kernel-start kernel))
    (is (eq :created (kernel-state kernel)))
    (is (some (lambda (entry)
                (and (eq :error (getf entry :level))
                     (search "VALIDATION FAILED"
                             (string-upcase (getf entry :message)))))
              (recording-diagnostics-entries sink)))
    (setf (kernel-v2-test-configuration-dump-error config) nil)
    (setf (kernel-v2-test-configuration-layers config)
          (list (list :name :project :priority 30 :values (list :token "abc"))))
    (setf (kernel-v2-test-configuration-effective config)
          (list :token "abc" :port 7))
    (is (eq kernel (kernel-start kernel)))
    (is (eq :running (kernel-state kernel)))
    (is (equal (list :token "abc" :port 7)
               (kernel-effective-config kernel)))
    (let ((entries (recording-diagnostics-entries sink)))
      (is (some (lambda (entry)
                  (and (eq :info (getf entry :level))
                       (search "CONFIGURATION RESOLVED"
                               (string-upcase (getf entry :message)))
                       (equal '(:project)
                              (getf (getf entry :data) :layer-names))
                       (member :token
                               (getf (getf entry :data) :effective-keys))
                       (member :port
                               (getf (getf entry :data) :effective-keys))))
                entries)))))

(test m14-control-plane-config-services-and-transactions
  (let* ((plane (make-control-plane))
         (schema (list (list :key :token :type "STRING" :type-spec 'string
                             :required-p t :default-supplied-p nil :default nil)
                       (list :key :port :type "INTEGER" :type-spec 'integer
                             :required-p nil :default-supplied-p t :default 8080)))
         (config (make-instance 'kernel-v2-test-configuration
                                :layers (list (list :name :project :priority 30
                                                    :values (list :token "abc" :port 9000))
                                              (list :name :local :priority 40
                                                    :values (list :port 9001)))
                                :effective (list :token "abc" :port 9001)
                                :schema schema))
         (kernel (make-kernel :config config))
         (registry (kernel-service-registry kernel)))
    (control-kernel-register plane :main kernel)
    (let ((data (kernel-config-data plane :main)))
      (is (eq :main (getf data :kernel-id)))
      (is (equal '(:project :local)
                 (mapcar (lambda (layer) (getf layer :name))
                         (getf data :layers))))
      (is (string= "abc" (getf (getf data :effective) :token)))
      (is (= 9001 (getf (getf data :effective) :port)))
      (is (= 2 (length (getf data :schema)))))
    (let ((schema-data (kernel-config-schema-data plane :main)))
      (is (= 2 (length schema-data)))
      (is (eq :token (getf (first schema-data) :key)))
      (is (eq 'string (getf (first schema-data) :type-spec))))
    (let ((rendered (render-kernel-config plane :main))
          (schema-rendered (render-kernel-config-schema plane :main)))
      (is (search "Configuration for kernel :MAIN" rendered))
      (is (search "Effective:" rendered))
      (is (search "Layers (2)" rendered))
      (is (search "TOKEN" schema-rendered)))
    (let ((effect (service-registry-register registry :base
                                             :value 1
                                             :owner :plugin))
          (derived-effect (service-registry-register
                           registry :derived
                           :dependencies '(:base)
                           :inject '(:x :base)
                           :factory (lambda (deps context)
                                      (declare (ignore context))
                                      (+ (getf deps :x) 1))
                           :scope :transient
                           :owner :plugin)))
      (declare (ignore effect derived-effect))
      (let ((services (kernel-services-data plane :main)))
        (is (= 2 (length services)))
        (let ((base (first services))
              (derived (second services)))
          (is (eq :base (getf base :id)))
          (is (eq :plugin (getf base :owner)))
          (is (eq t (getf base :value-supplied-p)))
          (is (equal '(:base) (getf derived :dependencies)))
          (is (equal '(:x :base) (getf derived :inject)))
          (is (eq :transient (getf derived :scope)))))
      (let ((rendered (render-kernel-services plane :main)))
        (is (search "Services (2)" rendered))
        (is (search ":DERIVED" rendered))
        (is (search "scope=:TRANSIENT" rendered))))
    (let ((plugin (make-kernel-v2-plugin :temp)))
      (kernel-register-plugin kernel plugin)
      (kernel-unload-plugin kernel :temp))
    (let ((transactions (kernel-transactions-data plane :main)))
      (is (= 1 (length transactions)))
      (is (eq :unload (getf (first transactions) :operation)))
      (is (eq :temp (getf (first transactions) :plugin-id)))
      (is (eq :committed (getf (first transactions) :status))))
    (let ((rendered (render-kernel-transactions plane :main)))
      (is (search "Plugin transactions (1)" rendered))
      (is (search ":TEMP" rendered))
      (is (search ":COMMITTED" rendered)))))
