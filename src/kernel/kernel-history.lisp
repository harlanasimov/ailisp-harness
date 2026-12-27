(in-package #:ailh-kernel)

(defun %bounded-history-append (items item limit)
  "Append ITEM to ITEMS chronologically, keeping at most LIMIT newest entries."
  (let ((combined (append items (list item))))
    (if (and limit (> (length combined) limit))
        (last combined limit)
        combined)))

(defun kernel-observer-errors (kernel)
  "Return observer failures recorded by KERNEL as (OBSERVER . CONDITION) pairs.

Pairs are returned in chronological order."
  (check-type kernel kernel)
  (copy-list (%kernel-observer-errors kernel)))

(defun kernel-clear-observer-errors (kernel)
  "Clear KERNEL observer failure history and return KERNEL."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (setf (%kernel-observer-errors kernel) '()))
  kernel)

(defun kernel-clear-transactions (kernel)
  "Clear KERNEL transaction history and return KERNEL."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (setf (%kernel-transactions kernel) '()))
  kernel)

(defun kernel-cleanup-failures (kernel)
  "Return recorded cleanup failure plists for KERNEL in chronological order."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (copy-list (%kernel-cleanup-failures kernel))))

(defun kernel-clear-cleanup-failures (kernel)
  "Clear KERNEL cleanup failure history and return KERNEL."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (setf (%kernel-cleanup-failures kernel) '()))
  kernel)

(defun kernel-clear-history (kernel)
  "Clear all bounded KERNEL history lists and return KERNEL."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (setf (%kernel-observer-errors kernel) '()
          (%kernel-transactions kernel) '()
          (%kernel-cleanup-failures kernel) '()
          (%kernel-failures kernel) '()))
  (fiber-supervisor-clear-failures (kernel-fiber-supervisor kernel))
  kernel)

(defun %kernel-record-cleanup-failure (kernel plugin-id entry)
  (let ((record (append (list :plugin-id plugin-id
                              :timestamp (ailh-platform:platform-universal-time))
                        (copy-list entry))))
    (%with-kernel-operation-lock (kernel)
      (setf (%kernel-cleanup-failures kernel)
            (%bounded-history-append
             (%kernel-cleanup-failures kernel) record
             (kernel-history-limit kernel))))
    (diagnostics-emit
     (kernel-context kernel) :error
     (format nil "Kernel recorded cleanup failure for plugin ~S." plugin-id)
     :data record)
    record))

(defparameter +lifecycle-runtime-event-types+
  '((:discovered . :plugin/discovered)
    (:registered . :plugin/registered)
    (:resolved . :plugin/resolved)
    (:initialized . :plugin/initialized)
    (:activated . :plugin/activated)
    (:started . :plugin/started)
    (:deactivating . :plugin/deactivating)
    (:stopped . :plugin/stopped)
    (:unloaded . :plugin/unloaded)
    (:failed . :plugin/failed)
    (:activation-blocked . :plugin/activation-blocked)
    (:waiting . :plugin/waiting)
    (:degraded . :plugin/degraded)
    (:recovered . :plugin/recovered)
    (:upgraded . :plugin/upgraded)
    (:replaced . :plugin/replaced)
    (:health-changed . :plugin/health-changed)
    (:unregistered . :plugin/unregistered))
  "Map lifecycle observer event types to dispatched runtime event types.")

(defun %lifecycle-runtime-event-type (type)
  "Return the runtime event type keyword for lifecycle event TYPE."
  (or (cdr (assoc type +lifecycle-runtime-event-types+ :test #'eq))
      (intern (format nil "PLUGIN/~A" (symbol-name type)) :keyword)))

(defun %lifecycle-runtime-event-data (type plugin condition data)
  "Build the validated payload plist for a lifecycle runtime event."
  (list :plugin-id (plugin-id plugin)
        :plugin-version (plugin-version plugin)
        :state type
        :from-state (getf data :from-state)
        :to-state (getf data :to-state)
        :operation (getf data :operation)
        :condition condition
        :data (copy-tree data)))

(defun %publish-lifecycle-runtime-event (kernel type plugin condition data)
  "Publish lifecycle event TYPE through KERNEL's Event Dispatcher.

Publication failures are isolated and reported through diagnostics so lifecycle
progress cannot be disrupted by event authorization or observer errors."
  (let ((plugin-id (plugin-id plugin)))
    (handler-case
        (dispatch-event
         (kernel-event-bus kernel)
         (make-runtime-event
          (%lifecycle-runtime-event-type type)
          :data (%lifecycle-runtime-event-data type plugin condition data)
          :source :kernel
          :kernel kernel
          :correlation-id
          (context-correlation-id (kernel-context kernel)))
         :mode :emit
         :kernel kernel
         :diagnostics-context (kernel-context kernel))
      (error (publish-error)
        (diagnostics-emit
         (kernel-context kernel) :warn
         (format nil "Lifecycle event ~S publication for plugin ~S failed: ~A"
                 type plugin-id publish-error)
         :data (list :event-type type
                     :runtime-event-type
                     (%lifecycle-runtime-event-type type)
                     :plugin-id plugin-id
                     :condition publish-error))))
    nil))

(defun %emit-event (kernel type plugin &key condition data)
  "Emit a lifecycle EVENT to observers and diagnostics for KERNEL.

Observer errors are isolated, recorded in KERNEL, and reported through
diagnostics; they never interrupt kernel lifecycle operations."
  (let* ((plugin-id (plugin-id plugin))
         (event (make-instance 'lifecycle-event
                               :type type
                               :kernel kernel
                               :plugin plugin
                               :plugin-id plugin-id
                               :condition condition
                               :data data)))
    (dolist (observer (copy-list (%kernel-observers kernel)))
      (handler-case
          (observe-lifecycle-event observer event)
        (error (observer-error)
          (%with-kernel-operation-lock (kernel)
            (setf (%kernel-observer-errors kernel)
                  (%bounded-history-append
                   (%kernel-observer-errors kernel)
                   (cons observer observer-error)
                   (kernel-history-limit kernel))))
          (diagnostics-emit (kernel-context kernel)
                            :warn
                            (format nil "Lifecycle observer ~S failed: ~A"
                                    observer observer-error)
                            :data (list :event-type type
                                        :plugin-id plugin-id
                                        :condition observer-error)))))
    (diagnostics-emit (kernel-context kernel)
                      (if (eq type :failed) :error :info)
                      (format nil "Plugin ~S lifecycle event ~S." plugin-id type)
                      :data (list :event-type type
                                  :plugin-id plugin-id
                                  :condition condition))
    (%publish-lifecycle-runtime-event kernel type plugin condition data)
    event))
