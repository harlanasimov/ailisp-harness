(in-package #:lisp-harness.kernel)

(define-condition harness-error (error)
  ()
  (:documentation "Base condition for all errors signaled by the harness."))

(define-condition context-error (harness-error)
  ()
  (:documentation "Base condition for context lookup and mutation errors."))

(define-condition missing-context-entry (context-error)
  ((key :initarg :key
        :reader missing-context-entry-key))
  (:report (lambda (condition stream)
             (format stream "No entry is registered in the context for key ~S."
                     (missing-context-entry-key condition))))
  (:documentation "Signaled when CONTEXT-GET finds no entry and no default was supplied."))

(define-condition kernel-error (harness-error)
  ()
  (:documentation "Base condition for kernel lifecycle and registry errors."))

(define-condition invalid-kernel-state (kernel-error)
  ((kernel :initarg :kernel
           :reader invalid-kernel-state-kernel)
   (operation :initarg :operation
              :reader invalid-kernel-state-operation)
   (state :initarg :state
          :reader invalid-kernel-state-state))
  (:report (lambda (condition stream)
             (format stream "Cannot perform ~S on kernel in state ~S."
                     (invalid-kernel-state-operation condition)
                     (invalid-kernel-state-state condition))))
  (:documentation "Signaled when an operation is not valid for the kernel's current state."))

(define-condition duplicate-plugin (kernel-error)
  ((plugin-id :initarg :plugin-id
              :reader duplicate-plugin-id))
  (:report (lambda (condition stream)
             (format stream "A plugin with id ~S is already registered."
                     (duplicate-plugin-id condition))))
  (:documentation "Signaled when registering a plugin whose id is already taken."))

(define-condition plugin-error (harness-error)
  ((plugin :initarg :plugin
           :reader plugin-error-plugin))
  (:report (lambda (condition stream)
             (format stream "Plugin error for ~S."
                     (plugin-error-plugin condition))))
  (:documentation "Base condition for errors concerning a specific plugin."))

(define-condition invalid-plugin-status (plugin-error)
  ((status :initarg :status
           :reader invalid-plugin-status-status)
   (operation :initarg :operation
              :reader invalid-plugin-status-operation)
   (expected :initarg :expected
             :reader invalid-plugin-status-expected))
  (:report (lambda (condition stream)
             (format stream
                     "Cannot perform ~S on plugin ~S in status ~S (expected ~S)."
                     (invalid-plugin-status-operation condition)
                     (plugin-id (plugin-error-plugin condition))
                     (invalid-plugin-status-status condition)
                     (invalid-plugin-status-expected condition))))
  (:documentation "Signaled when a lifecycle operation is invalid for the plugin's status."))

(define-condition plugin-dependency-error (plugin-error)
  ((dependency :initarg :dependency
               :reader plugin-dependency-error-dependency))
  (:report (lambda (condition stream)
             (format stream "Plugin ~S depends on ~S, which is not registered."
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-dependency-error-dependency condition))))
  (:documentation "Signaled when a plugin depends on an unregistered plugin id."))

(define-condition plugin-dependency-cycle (plugin-error)
  ((plugin-ids :initarg :plugin-ids
               :reader plugin-dependency-cycle-plugin-ids))
  (:report (lambda (condition stream)
             (format stream "Plugin dependency cycle detected among: ~{~S~^, ~}."
                     (plugin-dependency-cycle-plugin-ids condition))))
  (:documentation "Signaled when registered plugins form a dependency cycle."))

(define-condition kernel-stop-error (kernel-error)
  ((errors :initarg :errors
           :reader kernel-stop-error-errors))
  (:report (lambda (condition stream)
             (format stream "~D plugin~:P failed to stop: ~{~A~^; ~}."
                     (length (kernel-stop-error-errors condition))
                     (kernel-stop-error-errors condition))))
  (:documentation "Signaled after all stop attempts finish when one or more plugins fail to stop."))
