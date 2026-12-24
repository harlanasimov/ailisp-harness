(in-package #:ailh-boot)

(defun %bootstrap-report-code (code)
  (if (keywordp code)
      (string-downcase (symbol-name code))
      code))

(define-condition bootstrap-error (harness-error)
  ((reason :initarg :reason :reader bootstrap-error-reason)
   (code :initarg :code :initform nil :reader bootstrap-error-code)
   (issues :initarg :issues :initform nil :reader bootstrap-error-issues))
  (:report (lambda (condition stream)
             (when (bootstrap-error-code condition)
               (format stream "[~A] "
                       (%bootstrap-report-code
                        (bootstrap-error-code condition))))
             (format stream "~A" (bootstrap-error-reason condition))))
  (:documentation "Base condition for bootstrap profile and host errors."))

(define-condition invalid-bootstrap-profile (bootstrap-error)
  ((layer :initarg :layer :initform nil
          :reader invalid-bootstrap-profile-layer)
   (key :initarg :key :initform nil
        :reader invalid-bootstrap-profile-key)
   (source :initarg :source :initform nil
           :reader invalid-bootstrap-profile-source))
  (:documentation "Signaled for malformed, unsafe, or inconsistent bootstrap profile layers."))

(define-condition bootstrap-state-error (bootstrap-error)
  ((operation :initarg :operation :initform nil
              :reader bootstrap-state-error-operation)
   (state :initarg :state :initform nil
          :reader bootstrap-state-error-state))
  (:report (lambda (condition stream)
             (format stream "Cannot perform ~S on bootstrap host in state ~S: ~A"
                     (bootstrap-state-error-operation condition)
                     (bootstrap-state-error-state condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when a bootstrap host operation is invalid for its current state."))

(define-condition bootstrap-mode-error (bootstrap-error)
  ((mode :initarg :mode :initform nil
         :reader bootstrap-mode-error-mode))
  (:report (lambda (condition stream)
             (format stream "Bootstrap host mode ~S: ~A"
                     (bootstrap-mode-error-mode condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled for invalid or unregistered bootstrap host modes."))

(define-condition bootstrap-service-error (bootstrap-error)
  ((service-id :initarg :service-id :initform nil
               :reader bootstrap-service-error-service-id)
   (required-contract-version :initarg :required-contract-version :initform nil
                              :reader bootstrap-service-error-required-contract-version)
   (available-contract-version :initarg :available-contract-version :initform nil
                               :reader bootstrap-service-error-available-contract-version)
   (mode :initarg :mode :initform nil
         :reader bootstrap-service-error-mode))
  (:report (lambda (condition stream)
             (format stream "Bootstrap host service~@[ ~S~]~@[ for mode ~S~]: ~A"
                     (bootstrap-service-error-service-id condition)
                     (bootstrap-service-error-mode condition)
                     (bootstrap-error-reason condition))
             (when (bootstrap-error-code condition)
               (format stream " [~A]"
                       (%bootstrap-report-code
                        (bootstrap-error-code condition))))
             (when (or (bootstrap-service-error-required-contract-version condition)
                       (bootstrap-service-error-available-contract-version condition))
               (format stream " (required contract ~A, available ~A)"
                       (bootstrap-service-error-required-contract-version condition)
                       (bootstrap-service-error-available-contract-version condition)))))
  (:documentation "Signaled when a bootstrap host service is missing, incompatible, or cannot be resolved."))

(define-condition core-plugin-catalog-error (bootstrap-error)
  ((plugin-id :initarg :plugin-id :initform nil
              :reader core-plugin-catalog-error-plugin-id)
   (bundle-id :initarg :bundle-id :initform nil
              :reader core-plugin-catalog-error-bundle-id))
  (:documentation "Base condition for built-in core plugin catalog and bundle errors."))

(define-condition invalid-core-plugin-catalog (core-plugin-catalog-error)
  ()
  (:documentation "Signaled for malformed, duplicate, or conflicting built-in core plugin catalog entries."))

(define-condition core-plugin-bundle-error (core-plugin-catalog-error)
  ()
  (:report (lambda (condition stream)
             (format stream "Bootstrap core plugin bundle error~@[ [~A]~]~@[ (bundle ~S)~]~@[ (plugin ~S)~]: ~A"
                     (%bootstrap-report-code (bootstrap-error-code condition))
                     (core-plugin-catalog-error-bundle-id condition)
                     (core-plugin-catalog-error-plugin-id condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when a core plugin bundle selection or assembly cannot be completed."))

(define-condition bootstrap-plugin-tree-error (bootstrap-error)
  ((row-id :initarg :row-id :initform nil
           :reader bootstrap-plugin-tree-error-row-id)
   (plugin-id :initarg :plugin-id :initform nil
              :reader bootstrap-plugin-tree-error-plugin-id))
  (:report (lambda (condition stream)
             (format stream "Bootstrap plugin tree error~@[ for row ~S~]~@[ (plugin ~S)~]: ~A"
                     (bootstrap-plugin-tree-error-row-id condition)
                     (bootstrap-plugin-tree-error-plugin-id condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when effective plugin row activation cannot resolve or load a plugin."))

(define-condition bootstrap-protected-service-error (bootstrap-error)
  ((row-id :initarg :row-id :initform nil
           :reader bootstrap-protected-service-error-row-id)
   (plugin-id :initarg :plugin-id :initform nil
              :reader bootstrap-protected-service-error-plugin-id)
   (service-id :initarg :service-id :initform nil
               :reader bootstrap-protected-service-error-service-id)
   (category :initarg :category :initform nil
             :reader bootstrap-protected-service-error-category)
   (required-permission :initarg :required-permission :initform nil
                        :reader bootstrap-protected-service-error-required-permission)
   (trusted-p :initarg :trusted-p :initform nil
              :reader bootstrap-protected-service-error-trusted-p))
  (:report (lambda (condition stream)
             (format stream "Bootstrap protected service error~@[ for row ~S~]~@[ (plugin ~S)~]: ~A"
                     (bootstrap-protected-service-error-row-id condition)
                     (bootstrap-protected-service-error-plugin-id condition)
                     (bootstrap-error-reason condition))))
  (:documentation "Signaled when an external or unauthorized plugin attempts to provide or replace a protected service."))

(define-condition bootstrap-fail-fast-error (bootstrap-error)
  ((stage :initarg :stage :initform nil
          :reader bootstrap-fail-fast-error-stage)
   (plugin-id :initarg :plugin-id :initform nil
              :reader bootstrap-fail-fast-error-plugin-id)
   (service-id :initarg :service-id :initform nil
               :reader bootstrap-fail-fast-error-service-id)
   (bundle-id :initarg :bundle-id :initform nil
              :reader bootstrap-fail-fast-error-bundle-id)
   (row-id :initarg :row-id :initform nil
           :reader bootstrap-fail-fast-error-row-id)
   (dependency :initarg :dependency :initform nil
               :reader bootstrap-fail-fast-error-dependency)
   (required-contract-version :initarg :required-contract-version :initform nil
                              :reader bootstrap-fail-fast-error-required-contract-version)
   (available-contract-version :initarg :available-contract-version :initform nil
                               :reader bootstrap-fail-fast-error-available-contract-version))
  (:report (lambda (condition stream)
             (format stream "Bootstrap fail-fast~@[ [~A]~]~@[ at ~S~]: ~A"
                     (%bootstrap-report-code (bootstrap-error-code condition))
                     (bootstrap-fail-fast-error-stage condition)
                     (bootstrap-error-reason condition))
             (dolist (issue (bootstrap-error-issues condition))
               (format stream "~%  - [~A] ~A"
                       (%bootstrap-report-code (getf issue :code))
                       (or (getf issue :message) "")))))
  (:documentation "Signaled when bootstrap diagnostics detect a fatal boot/startup problem and fail closed."))

(defun bootstrap-fail-fast-error-code (condition)
  "Return the primary diagnostic code for fail-fast CONDITION."
  (check-type condition bootstrap-fail-fast-error)
  (bootstrap-error-code condition))

(defun bootstrap-fail-fast-error-issues (condition)
  "Return the copied diagnostic issues for fail-fast CONDITION."
  (check-type condition bootstrap-fail-fast-error)
  (copy-tree (bootstrap-error-issues condition)))
